defmodule Orac.Files.Fix do
  @moduledoc """
  The right line in the place of a wrong one, where Orac knows it.

  A message says what is wrong in a line, and what to write. Sometimes Orac knows the whole right line too. One word is near
  the one that should be there, eg `typ` for `type`. Or only the form of the line is wrong, eg with no space after its colon.
  Such a message brings its change along, and `line/3` makes the right line from it.

  Where a message shows an example, eg `90 minutes`, only the person knows what the line should say. So it has no change.
  """

  alias Orac.Files.{Panel, Source, Text, Word}

  @typedoc "What puts a line right: another word in the place of one of its words, or another whole line."
  @type change :: {:word, word :: String.t(), right :: String.t()} | {:line, String.t()}

  @typedoc "What is wrong and what to write, with the change if Orac knows it."
  @type said :: String.t() | {String.t(), change()}

  @panels [:panel, :activity_panel, :type_panel]

  @doc """
  The message about a word that nobody knows. Its end asks for the one of `words` that the person probably meant, eg
  `"there is no type swich. Is it switch?"`. It stays as it is when no word is near.
  """
  @spec near(text :: String.t(), word :: String.t(), words :: [String.t()]) :: said()
  def near(text, word, words), do: is_it(text, word, Word.near(word, words))

  @doc "The same message for the one word that it should be, or for none."
  @spec is_it(text :: String.t(), word :: String.t(), right :: String.t() | nil) :: said()
  def is_it(text, _word, nil), do: text
  def is_it(text, word, right), do: {"#{text}. Is it #{right}?", {:word, word, right}}

  @doc """
  The whole line that is right in the place of the one with this number, or `nil`.

  With another word, everything else in the line stays as it is, also its note. It is `nil` when that cannot be, eg because the
  wrong word stands there twice.
  """
  @spec line(Source.t(), number :: pos_integer() | nil, change()) :: String.t() | nil
  def line(_source, nil, _change), do: nil
  def line(_source, _number, {:line, line}), do: line

  def line(%{kind: kind, text: text}, number, {:word, word, right}) do
    line = Text.at(text, number)
    words = words(kind, line)

    case for {^word, place} <- Enum.with_index(words), do: place do
      [place] ->
        wanted = List.replace_at(words, place, right)
        line |> with_word(word, right) |> Enum.find(&(words(kind, &1) == wanted))

      _none_or_several ->
        nil
    end
  end

  # The words of one line, as Orac reads them.
  defp words(kind, line) when kind in @panels,
    do: for(row <- Panel.read(line), %{own: own, word: word} <- row, one <- [own, word], do: one)

  defp words(_kind, line) do
    case Text.parts(line) do
      {:ok, word, nil} -> [word]
      {:ok, word, value} -> [word | value |> String.split(",") |> Enum.map(&String.trim/1)]
      {:error, _said} -> []
    end
  end

  # The line with the right word in each place where the letters of the wrong one stand, also in marks if it needs them.
  defp with_word(line, word, right) do
    for {start, length} <- :binary.matches(line, word), right <- [right, Text.quoted(right)] do
      <<before::binary-size(^start), _word::binary-size(^length), rest::binary>> = line
      before <> right <> rest
    end
  end
end
