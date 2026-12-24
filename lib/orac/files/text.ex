defmodule Orac.Files.Text do
  @moduledoc """
  Reads the simple part of YAML that the files of a house use.

  A line is a word, a colon, a space and a value. A word with no value has lines of its own under it: more words, or a
  list, where each line starts with a dash. Every value is text, also `on`, `Off` and `2`. A value stays on its line.

  A reader for all of YAML stops at the first mistake, or it takes a wrong line for a part of the next one. This one looks
  at each line by itself, so a wrong line costs only itself and what is under it. All that it takes is YAML, with the same
  meaning. So any other program that reads YAML can read these files too.
  """

  alias Orac.Files.Word

  @typedoc """
  A line. `word` is `nil` for a line of a list that is only a value. `value` has the lines under this one when it has no
  value of its own. `item?` says whether the line starts with a dash.
  """
  @type line :: %{
          number: pos_integer(),
          word: String.t() | nil,
          value: String.t() | [line()],
          item?: boolean()
        }

  @typedoc """
  A line that nobody can read. `text` says what to write. `about` is the text of the line, or the word of the line that it
  is under. So a caller can see what is lost.
  """
  @type wrong :: %{number: pos_integer(), about: String.t(), text: String.t()}

  # A plain value cannot start with one of these. YAML has a special meaning for them, eg an anchor, an alias or a tag.
  @special ~w(& * ! { } ] , % @ `)

  @doc "The lines of a text, and the wrong ones."
  @spec read(String.t()) :: {[line()], [wrong()]}
  def read(text) do
    state =
      text
      |> lines()
      |> Enum.flat_map(&look/1)
      |> Enum.reduce(%{lines: [], wrong: [], lost: nil}, &place/2)

    {finish(state.lines), Enum.reverse(state.wrong)}
  end

  @doc "A line with this word and this value, as `read/1` takes it in. It has quotation marks only where it needs them."
  @spec line(word :: String.t(), value :: String.t()) :: String.t()
  def line(word, value) do
    # A name from another program can have a line break in it.
    value = value |> String.replace(~r/\s+/u, " ") |> String.trim()
    plain = "#{word}: #{value}\n"

    case read(plain) do
      {[%{value: ^value}], []} -> plain
      _needs_marks -> "#{word}: \"#{String.replace(value, ~r/["\\]/, "\\\\\\0")}\"\n"
    end
  end

  @doc """
  The lines of a text, each with its number.

  Some characters look like a space, and some do not show at all. They come along from a web page or another program. A
  person cannot find them, so the first kind counts as a space, and the second one for nothing. A letter such as `ü` can
  also be two characters, eg in a name from the Finder of a Mac. Here it is always one.
  """
  @spec lines(String.t()) :: [{String.t(), pos_integer()}]
  def lines(text) do
    text
    |> String.replace(["\uFEFF", "\u200B", "\u2060"], "")
    |> String.replace("\u00A0", " ")
    |> String.normalize(:nfc)
    |> String.split(["\r\n", "\n", "\r"])
    |> Enum.with_index(1)
  end

  @doc "The text with this line at its end."
  @spec add_line(text :: String.t(), line :: String.t()) :: String.t()
  def add_line(text, line) do
    text = if text == "" or String.ends_with?(text, ["\n", "\r"]), do: text, else: text <> "\n"
    with_ends_of(text <> line <> "\n", text)
  end

  @doc "The text without the line with this number, as `lines/1` counts them."
  @spec without_line(text :: String.t(), number :: pos_integer()) :: String.t()
  def without_line(text, number) do
    ~r/[^\r\n]*(?:\r\n|\r|\n|\z)/
    |> Regex.scan(text)
    |> List.delete_at(number - 1)
    |> Enum.join()
  end

  @doc "The text with the ends of the lines that the other text has. An editor on Windows writes two signs there."
  @spec with_ends_of(text :: String.t(), other :: String.t()) :: String.t()
  def with_ends_of(text, other) do
    ending = if String.contains?(other, "\r\n"), do: "\r\n", else: "\n"
    String.replace(text, ["\r\n", "\n", "\r"], ending)
  end

  # What one line is, with no look at the others: where it starts, and its word and value, or what is wrong with it.
  defp look({text, number}) do
    line = String.trim(text)
    indent = byte_size(text) - byte_size(String.trim_leading(text))
    item? = String.starts_with?(line, "-") and line != "---"
    look = %{number: number, indent: indent, item?: item?, about: line}

    case {line, String.trim_trailing(text) =~ "\t"} do
      {"", _tab?} -> []
      {"#" <> _note, _tab?} -> []
      # It looks like spaces, and it means something else in YAML.
      {_line, true} -> [Map.put(look, :error, "use spaces in place of the tab")]
      {_line, false} -> [Map.merge(look, parts(line))]
    end
  end

  defp parts(line) do
    case word_and_value(line) do
      {:ok, word, value} -> %{word: word, plain: Word.plain(word || ""), value: value}
      {:error, text} -> %{error: text}
    end
  end

  defp word_and_value("---"), do: {:error, "take this line out"}
  defp word_and_value("-"), do: {:error, "write a value after the dash"}

  defp word_and_value("- " <> item) do
    case String.trim_leading(item) do
      "#" <> _note -> word_and_value("-")
      item -> item(item)
    end
  end

  defp word_and_value("-" <> item), do: {:error, "put a space after the dash, so: - #{item}"}

  defp word_and_value(line) do
    with {:ok, nil, _value} <- item(line),
         do: {:error, "a colon is missing. A line is a word, a colon, a space and a value"}
  end

  # A word and its value, or only a value. A colon counts when a space or the end of the line is behind it.
  defp item(text) do
    case Regex.run(~r/^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|(?:(?! #).)*?) *:(?: +(.*))?$/u, text) do
      [_all, word | value] ->
        with {:ok, word} <- word(word),
             {:ok, value} <- value(Enum.join(value), word <> ": "),
             do: {:ok, word, value}

      nil ->
        only_a_value(text)
    end
  end

  defp word(""), do: {:error, "write a word in front of the colon"}
  defp word(text), do: value(text, "")

  defp only_a_value(text) do
    case {String.split(text, ":", parts: 2), String.first(text)} do
      {[word, value], start} when start not in ["\"", "'"] ->
        {:error, "put a space after the colon, so: #{word}: #{value}"}

      _no_colon ->
        with {:ok, value} <- value(text, ""), do: {:ok, nil, value}
    end
  end

  # A value as text, with no quotation marks and no note behind it. `start` is what stands in front of it.
  defp value("", _start), do: {:ok, nil}
  defp value("#" <> _note, _start), do: {:ok, nil}

  defp value("\"" <> _rest = text, start) do
    case Regex.run(~r/^"((?:[^"\\]|\\["\\])*)"(?: +#.*)?$/u, text) do
      [_all, value] -> value |> String.replace(~r/\\(["\\])/, "\\1") |> inside()
      nil -> {:error, "close the quotation marks, so: #{start}#{quoted(text)}"}
    end
  end

  defp value("'" <> _rest = text, start) do
    case Regex.run(~r/^'((?:[^']|'')*)'(?: +#.*)?$/u, text) do
      [_all, value] -> value |> String.replace("''", "'") |> inside()
      nil -> {:error, "close the quotation marks, so: #{start}#{quoted(text)}"}
    end
  end

  defp value("[" <> list, start),
    do: {:error, "leave the brackets out, so: #{start}#{list |> String.split("]") |> hd()}"}

  defp value(<<sign, _rest::binary>>, _start) when sign in ~c"|>",
    do: {:error, "a value stays on its line. Write it after the colon"}

  defp value(text, start) do
    [value | _note] = String.split(text, ~r/ +#/, parts: 2)

    if String.starts_with?(value, @special ++ ["- ", "? "]) or value =~ ~r/:( |$)/,
      do: {:error, "put the value in quotation marks, so: #{start}#{quoted(value)}"},
      else: {:ok, value}
  end

  defp inside(value) do
    if String.trim(value) == "",
      do: {:error, "write something between the quotation marks"},
      else: {:ok, value}
  end

  defp quoted(value) do
    value = String.replace(value, ~r/^["']|["']$/, "")
    if value =~ "\"", do: "'#{value}'", else: "\"#{value}\""
  end

  # Puts a line under the one that it belongs to. `lost` is where the last wrong line starts, because what is under that
  # one is lost with it.
  defp place(look, state) do
    cond do
      under?(look, state.lost) ->
        state

      look[:error] == "take this line out" and state == %{lines: [], wrong: [], lost: nil} ->
        state

      look.indent == 0 and not look.item? ->
        top(look, %{state | lost: nil})

      true ->
        below(look, %{state | lost: nil})
    end
  end

  defp under?(_look, nil), do: false
  defp under?(look, lost) when look.indent > lost.indent, do: true
  defp under?(look, lost), do: look.indent == lost.indent and look.item? and not lost.item?

  defp top(%{error: text} = look, state), do: wrong(look, state, look.about, text)

  defp top(look, state) do
    case twice(look, state.lines) do
      nil -> %{state | lines: [line(look) | state.lines]}
      text -> wrong(look, state, look.word, text)
    end
  end

  defp below(look, %{lines: []} = state),
    do: wrong(look, state, look.about, look[:error] || "start this line at the left edge")

  defp below(look, %{lines: [%{value: value} = above | _lines]} = state) when is_binary(value) do
    text =
      if look[:word],
        do: "start this line at the left edge",
        else: "a value stays on its line. Write this after #{above.word}: #{value}"

    wrong(look, state, look.about, text)
  end

  defp below(look, %{lines: [above | lines]} = state) do
    case look[:error] || misplaced(look, above.value) do
      nil ->
        %{state | lines: [%{above | value: [line(look) | above.value]} | lines]}

      text ->
        wrong(look, %{state | lines: [%{above | wrong?: true} | lines]}, above.word, text)
    end
  end

  defp misplaced(%{value: nil} = look, _lines), do: "write a value after #{look.word}:"
  defp misplaced(_look, []), do: nil

  defp misplaced(look, [last | _lines] = lines) do
    cond do
      look.indent != last.indent -> "start this line right under line #{last.number}"
      look.item? and not last.item? -> "take the dash out, as in line #{last.number}"
      last.item? and not look.item? -> "start this line with a dash, as line #{last.number}"
      look.item? -> nil
      true -> twice(look, lines)
    end
  end

  defp twice(look, lines) do
    case Enum.find(lines, &(&1.plain == look.plain)) do
      nil -> nil
      first -> "#{look.word} is in line #{first.number} already. Take one of the two out"
    end
  end

  defp wrong(look, state, about, text) do
    wrong = %{number: look.number, about: about, text: text}
    %{state | wrong: [wrong | state.wrong], lost: Map.take(look, [:indent, :item?])}
  end

  defp line(look),
    do:
      %{look | value: look.value || []}
      |> Map.take([:number, :word, :plain, :value, :item?, :indent])
      |> Map.put(:wrong?, false)

  # A word with only wrong lines under it goes away with them, because nothing is left to say about it.
  defp finish(lines) do
    for %{value: value} = line <- Enum.reverse(lines), value != [] or not line.wrong? do
      value = if is_list(value), do: finish(value), else: value
      %{number: line.number, word: line.word, value: value, item?: line.item?}
    end
  end
end
