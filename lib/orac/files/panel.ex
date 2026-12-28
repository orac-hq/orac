defmodule Orac.Files.Panel do
  @moduledoc """
  Reads the file of a panel, eg `lamp.orac`, and writes the first text of one.

  A line is a row, and a comma puts two things beside each other. Each word is one that a person sees, or the name of a file,
  eg `loft/lamp`. Three dots are the rest: everything that no line names. `[PlayStation](HDMI 2)` gives a thing a word of its
  own. A line that starts with `#` is a note. But a `#` behind a word is a part of the word, because this is the one kind of
  file that is not YAML.

  `read/1` gives the words in their rows, and `parts/3` says what each of them stands for. What a word can stand for depends
  on whose panel it is, so the caller brings the words that count, eg from `Orac.Files.Place.words/2` or
  `Orac.Files.Type.words/1`. Of two that are the same, the first one counts.

  `text/2` and `word/2` go the other way. They are for the text that a new panel begins with, and for the word that `Show it`
  adds on the page `Files`.
  """

  alias Orac.Files.{Fix, Text, Word}
  alias Orac.House.{Key, Panel}

  @typedoc "A word of the file, the word that a person sees in its place, if there is another one, and its line."
  @type word :: %{word: String.t(), own: String.t() | nil, line: pos_integer()}

  @typedoc "The words that a panel can have, each with the part that it stands for."
  @type parts :: [{word :: String.t(), Panel.draft()}]

  # A program for text on a Mac makes one character of three dots.
  @rest ["...", "…"]

  @blocks [
    remote: "Remote",
    volume: "Volume",
    brightness: "Brightness",
    speed: "Speed",
    temperature: "Temperature",
    position: "Position",
    colours: "Colours",
    inputs: "Inputs",
    modes: "Modes"
  ]

  # Nothing has modes yet.
  @to_come :modes

  @doc "The words for the blocks, as `Orac.House.Panel` names them, and for all inputs and all modes."
  @spec blocks() :: [{atom(), String.t()}]
  def blocks, do: @blocks

  @doc """
  Whether anything has this block today. The guide has only the words for these, and so has each hint. A file with the other word is no
  mistake, and nothing comes of it.
  """
  @spec in_use?(atom()) :: boolean()
  def in_use?(block), do: block != @to_come

  @doc """
  The words that each panel of a device, a type or an activity can have: each block, and each key of `Orac.House.Key`. The panel
  of a room or of the house has none of them.
  """
  @spec words() :: parts()
  def words do
    blocks = for {block, word} <- @blocks, do: {word, {:block, block}}
    keys = for key <- Key.all(), do: {Key.label(key), {:key, key, nil}}
    blocks ++ keys
  end

  @doc "The rows of the file."
  @spec read(String.t()) :: [[word()]]
  def read(text) do
    text
    |> Text.lines()
    |> Enum.reject(fn {row, _line} -> row =~ ~r/^\s*(#|$)/ end)
    |> Enum.map(fn {row, line} ->
      for word <- split(row), word = String.trim(word), word != "", do: own_word(word, line)
    end)
  end

  # A comma inside brackets is a part of the word.
  defp split(row) do
    {word, words, _open} =
      for sign <- String.graphemes(row), reduce: {"", [], 0} do
        {word, words, 0} when sign == "," -> {"", [word | words], 0}
        {word, words, open} when sign in ["[", "("] -> {word <> sign, words, open + 1}
        {word, words, open} when sign in ["]", ")"] -> {word <> sign, words, max(open - 1, 0)}
        {word, words, open} -> {word <> sign, words, open}
      end

    Enum.reverse([word | words])
  end

  defp own_word(text, line) do
    case Regex.run(~r/^\[([^\]]+)\] ?\((.+)\)$/u, text) do
      [_all, own, word] -> %{word: String.trim(word), own: String.trim(own), line: line}
      nil -> %{word: text, own: nil, line: line}
    end
  end

  @doc """
  The parts that the rows stand for, and what is wrong with a word that stands for none.

  `whose` starts the message, eg `"a light"`. Such a word stays in its place, as `Orac.House.Panel` says.
  """
  @spec parts([[word()]], parts(), whose :: String.t()) ::
          {[[Panel.draft()]], [Orac.Files.Fields.wrong()]}
  def parts(rows, words, whose) do
    known = for {word, part} <- Enum.reverse(words), into: %{}, do: {Word.plain(word), part}

    Enum.map_reduce(rows, [], fn row, wrong ->
      Enum.map_reduce(row, wrong, fn word, wrong ->
        case part(word, known) do
          {:ok, part} -> {part, wrong}
          {:error, text} -> {{:unknown, word.own || word.word}, wrong ++ [{word.line, text}]}
          :unknown -> {{:unknown, word.own || word.word}, wrong ++ [unknown(word, words, whose)]}
        end
      end)
    end)
  end

  @doc """
  The text of a file with these rows, so that `read/1` and `parts/3` give the same rows again. A part that none of these words
  stands for is left out, and so is a row with nothing in it.
  """
  @spec text([[Panel.draft() | {:room, String.t()}]], parts()) :: String.t()
  def text(rows, words) do
    for row <- rows,
        [_ | _] = row <- [Enum.flat_map(row, &List.wrap(word(&1, words)))],
        into: "",
        do: Enum.join(row, ", ") <> "\n"
  end

  @doc """
  The word for this part, eg for the tile of a lamp, or `nil`.

  Two things can have the same name, and a name can hold a comma. So it is the first word that a panel reads as this part and
  as nothing else.
  """
  @spec word(Panel.draft() | {:room, String.t()}, parts()) :: String.t() | nil
  def word(:rest, _words), do: hd(@rest)

  def word({kind, id, "" <> own}, words) when kind in [:key, :tile] do
    with "" <> word <- word({kind, id, nil}, words), do: "[#{own}](#{word})"
  end

  def word(part, words) do
    Enum.find_value(words, fn {word, its_part} ->
      if its_part == part and match?({[[^part]], []}, word |> read() |> parts(words, "a panel")),
        do: word
    end)
  end

  defp part(%{word: word, own: nil}, _known) when word in @rest, do: {:ok, :rest}

  defp part(%{word: word, own: own}, _known)
       when word == "" or own == "" or binary_part(word, 0, 1) == "[",
       do: {:error, "write a word of your own like this: [PlayStation](HDMI 2)"}

  defp part(%{word: word, own: own}, known) do
    case {known[Word.plain(word)], own} do
      {nil, _own} ->
        :unknown

      {part, nil} ->
        {:ok, part}

      {{:key, key, _word}, own} ->
        {:ok, {:key, key, own}}

      {{:tile, id, _word}, own} ->
        {:ok, {:tile, id, own}}

      {{block_or_room, _name}, _own} when block_or_room in [:block, :room] ->
        {:error, "#{word} keeps its own words, so write only: #{word}"}
    end
  end

  defp unknown(%{word: word, line: line}, words, whose) do
    good = for {word, part} <- words, part != {:block, @to_come}, do: word
    {line, Fix.near("#{whose} has no #{word}", word, good)}
  end
end
