defmodule Orac.Files.Text do
  @moduledoc """
  Reads the simple part of YAML that the files of a house use.

  A line is a word, a colon, a space and a value. A word with no value has lines of its own under it: more words, or a
  list, where each line starts with a dash. Every value is text, also `on`, `Off` and `2`. A value stays on its line.

  A reader for all of YAML stops at the first mistake, or it takes a wrong line for a part of the next one. This one looks
  at each line by itself, so a wrong line costs only itself and what is under it. All that it takes is YAML, so any other
  program that reads YAML can read these files too. But such a program can take `2` for a number and `Off` for a no, and here
  both are text.
  """

  alias Orac.Files.{Fix, Word}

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
  A line that nobody can read. `said` says what to write. `about` is the text of the line, or the word of the line that it
  is under. So a caller can see what is lost.
  """
  @type wrong :: %{number: pos_integer(), about: String.t(), said: Fix.said()}

  # A plain value cannot start with one of these. YAML has a special meaning for them, eg an anchor, an alias or a tag.
  @special ~w(& * ! { } ] , % @ `)

  @ends ["\r\n", "\n", "\r"]
  @no_colon "a colon is missing. A line is a word, a colon, a space and a value"
  @take_out "take this line out"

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
      _needs_marks -> "#{word}: #{quoted(value)}\n"
    end
  end

  @doc "A value in quotation marks, as `read/1` takes it in. In the single ones, a backslash has no meaning."
  @spec quoted(value :: String.t()) :: String.t()
  def quoted(value) do
    if value =~ ~r/["\\]/,
      do: "'#{String.replace(value, "'", "''")}'",
      else: "\"#{value}\""
  end

  @doc """
  The lines of a text, each with its number.

  Some characters look like a space, and some do not show at all. They come along from a web page or another program. A
  person cannot find them, so the first kind counts as a space, and the second one for nothing. A letter such as `ü` can
  also be two characters, eg in a name from the Finder of a Mac. Here it is always one.
  """
  @spec lines(String.t()) :: [{String.t(), pos_integer()}]
  def lines(text), do: text |> visible() |> String.split(@ends) |> Enum.with_index(1)

  @doc "The line with this number, as `lines/1` gives it."
  @spec at(text :: String.t(), number :: pos_integer()) :: String.t()
  def at(text, number), do: text |> String.split(@ends) |> Enum.at(number - 1) |> visible()

  defp visible(text) do
    text
    |> String.replace(["\uFEFF", "\u200B", "\u2060"], "")
    |> String.replace("\u00A0", " ")
    |> String.normalize(:nfc)
  end

  @doc "The text with this line at its end."
  @spec add_line(text :: String.t(), line :: String.t()) :: String.t()
  def add_line(text, line) do
    text = if text == "" or String.ends_with?(text, ["\n", "\r"]), do: text, else: text <> "\n"
    with_ends_of(text <> line <> "\n", text)
  end

  @doc "The text with this line on top. In YAML, a file can begin with `---`, and that stays above it."
  @spec add_first(text :: String.t(), line :: String.t()) :: String.t()
  def add_first(text, line) do
    lines = with_their_ends(text)
    first = Enum.find_index(lines, &(String.trim(visible(&1)) == "---"))
    {start, rest} = Enum.split(lines, if(first, do: first + 1, else: 0))
    with_ends_of(add_line(Enum.join(start), line) <> Enum.join(rest), text)
  end

  @doc "The text without the line with this number, as `lines/1` counts them."
  @spec without_line(text :: String.t(), number :: pos_integer()) :: String.t()
  def without_line(text, number),
    do: text |> with_their_ends() |> List.delete_at(number - 1) |> Enum.join()

  @doc "The text with another line in the place of the one with this number, as `lines/1` counts them."
  @spec with_line(text :: String.t(), number :: pos_integer(), line :: String.t()) :: String.t()
  def with_line(text, number, line) do
    text
    |> with_their_ends()
    |> List.update_at(number - 1, &String.replace(&1, ~r/\A[^\r\n]*/, fn _old -> line end))
    |> Enum.join()
  end

  # Each line with the signs that end it.
  defp with_their_ends(text),
    do: for([line] <- Regex.scan(~r/[^\r\n]*(?:\r\n|\r|\n|\z)/, text), do: line)

  @doc "The text with the ends of the lines that the other text has. An editor on Windows writes two signs there."
  @spec with_ends_of(text :: String.t(), other :: String.t()) :: String.t()
  def with_ends_of(text, other) do
    ending = if String.contains?(other, "\r\n"), do: "\r\n", else: "\n"
    String.replace(text, @ends, ending)
  end

  # What one line is, with no look at the others: where it starts, and its word and value, or what is wrong with it.
  defp look({text, number}) do
    line = String.trim(text)
    start = text |> String.trim_trailing() |> String.replace_suffix(line, "")
    item? = String.starts_with?(line, "-") and line != "---"
    look = %{number: number, indent: byte_size(start), item?: item?, about: line}

    case {line, String.trim_trailing(text) =~ "\t"} do
      {"", _tab?} -> []
      {"#" <> _note, _tab?} -> []
      {_line, true} -> [Map.put(look, :error, no_tabs(start, line))]
      {_line, false} -> [Map.merge(look, word_and_value(start, line))]
    end
  end

  # It looks like spaces, and it means something else in YAML.
  defp no_tabs(start, line) do
    start = String.replace(start, "\t", "  ")
    line = String.replace(line, ~r/\s*\t\s*/u, " ")
    with_right("use spaces in place of the tab", start, line)
  end

  defp word_and_value(start, line) do
    case parts(line) do
      {:ok, word, value} -> %{word: word, plain: Word.plain(word || ""), value: value}
      {:error, {text, {:line, right}}} -> %{error: with_right(text, start, right)}
      {:error, text} -> %{error: text}
    end
  end

  # The message with the whole right line, if the line is right then. It can have several mistakes, eg a tab and no space after
  # its colon, and the right line has none of them.
  defp with_right(text, start, line) do
    case parts(line) do
      {:ok, _word, _value} -> {text, {:line, start <> line}}
      {:error, {_text, {:line, right}}} -> with_right(text, start, right)
      {:error, _text} -> text
    end
  end

  @doc """
  The word and the value of one line, with no look at the others. A line of a list can be a value alone, and a line that has
  more lines under it is a word alone.
  """
  @spec parts(line :: String.t()) ::
          {:ok, word :: String.t() | nil, value :: String.t() | nil} | {:error, Fix.said()}
  def parts(line), do: line |> String.trim() |> trimmed()

  defp trimmed("---"), do: {:error, @take_out}
  defp trimmed("-"), do: {:error, "write a value after the dash"}

  defp trimmed("- " <> item) do
    case String.trim_leading(item) do
      "#" <> _note -> trimmed("-")
      item -> item |> item() |> in_line(&("- " <> &1))
    end
  end

  defp trimmed("-" <> item),
    do: {:error, {"put a space after the dash, like this: - #{item}", {:line, "- " <> item}}}

  defp trimmed(line) do
    with {:ok, nil, _value} <- item(line), do: {:error, @no_colon}
  end

  # `put` puts the right part into the line, in the place of the wrong one.
  defp in_line({:error, {text, {:line, part}}}, put), do: {:error, {text, {:line, put.(part)}}}
  defp in_line(result, _put), do: result

  # A word and its value, or only a value. A colon counts when a space or the end of the line is behind it.
  defp item(text) do
    case Regex.run(~r/^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|(?:(?! #).)*?) *:(?: +(.*))?$/u, text) do
      [_all, word | value] ->
        value = Enum.join(value)
        in_front = &String.replace_prefix(text, word, &1)
        behind = &String.replace_suffix(text, value, &1)

        with {:ok, word} <- word |> word() |> in_line(in_front),
             {:ok, value} <- value |> value(word <> ": ") |> in_line(behind),
             do: {:ok, word, value}

      nil ->
        only_a_value(text)
    end
  end

  defp word(""), do: {:error, "write a word in front of the colon"}
  defp word(text), do: value(text, "")

  defp only_a_value(text) do
    case Regex.run(~r/^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|(?!["'])(?:(?! #)[^:])*):(.+)$/u, text) do
      [_all, "", _value] ->
        word("")

      [_all, word, value] ->
        right = "#{word}: #{value}"
        {:error, {"put a space after the colon, like this: #{right}", {:line, right}}}

      nil ->
        with {:ok, value} <- value(text, ""), do: {:ok, nil, value}
    end
  end

  # A value as text, with no quotation marks and no note behind it. `start` is what stands in front of it.
  defp value("", _start), do: {:ok, nil}
  defp value("#" <> _note, _start), do: {:ok, nil}

  defp value("\"" <> _rest = text, start) do
    case Regex.run(~r/^"((?:[^"\\]|\\["\\])*)"(?: +#.*)?$/u, text) do
      [_all, value] -> value |> String.replace(~r/\\(["\\])/, "\\1") |> inside()
      nil -> close(text, start)
    end
  end

  defp value("'" <> _rest = text, start) do
    case Regex.run(~r/^'((?:[^']|'')*)'(?: +#.*)?$/u, text) do
      [_all, value] -> value |> String.replace("''", "'") |> inside()
      nil -> close(text, start)
    end
  end

  defp value("[" <> list, start) do
    [inside | rest] = String.split(list, "]", parts: 2)
    note = Regex.run(~r/ +#.*/u, Enum.join(rest)) || []

    case String.trim(inside) do
      "" -> {:ok, nil}
      words -> {:error, so("leave the brackets out", start, words, note)}
    end
  end

  defp value(<<sign, _rest::binary>>, _start) when sign in ~c"|>",
    do: {:error, "a value stays on its line. Write it after the colon"}

  defp value(text, start) do
    [value | note] = String.split(text, ~r/(?= +#)/, parts: 2)

    if String.starts_with?(value, @special ++ ["- ", "? "]) or value =~ ~r/:( |$)/,
      do: {:error, so("put the value in quotation marks", start, quoted(value), note)},
      else: {:ok, value}
  end

  defp so(text, start, value, note),
    do: {"#{text}, like this: #{start}#{value}", {:line, Enum.join([value | note])}}

  defp inside(value) do
    if String.trim(value) == "",
      do: {:error, "write something between the quotation marks"},
      else: {:ok, value}
  end

  defp close(text, start) do
    with {:ok, value} <- text |> String.replace(~r/^["']|["']$/, "") |> inside(),
         do: {:error, so("close the quotation marks", start, quoted(value), [])}
  end

  # Puts a line under the one that it belongs to. `lost` is where the last wrong line starts, because what is under that
  # one is lost with it.
  defp place(look, state) do
    cond do
      under?(look, state.lost) ->
        state

      look[:error] == @take_out and state == %{lines: [], wrong: [], lost: nil} ->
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

  defp top(%{error: said} = look, state), do: wrong(look, state, look.about, said)

  defp top(look, state) do
    case twice(look, state.lines) do
      nil -> %{state | lines: [line(look) | state.lines]}
      text -> wrong(look, state, look.word, text)
    end
  end

  defp below(look, %{lines: []} = state),
    do: wrong(look, state, look.about, look[:error] || to_the_left(look))

  defp below(look, %{lines: [%{value: value} = above | _lines]} = state) when is_binary(value) do
    said =
      case look do
        %{word: "" <> _word} ->
          to_the_left(look)

        %{error: said} when said != @no_colon ->
          said

        _only_a_value ->
          "a value stays on its line. Write this after #{above.word}: #{value}"
      end

    wrong(look, state, look.about, said)
  end

  defp below(look, %{lines: [above | lines]} = state) do
    case look[:error] || misplaced(look, above.value) do
      nil ->
        %{state | lines: [%{above | value: [line(look) | above.value]} | lines]}

      text ->
        wrong(look, %{state | lines: [%{above | wrong?: true} | lines]}, above.word, text)
    end
  end

  defp to_the_left(%{item?: true}),
    do: "write the word of this list on a line above it, eg start:"

  defp to_the_left(%{about: line}), do: {"start this line at the left edge", {:line, line}}

  defp misplaced(%{value: nil} = look, _lines), do: "write a value after #{look.word}:"
  defp misplaced(_look, []), do: nil

  defp misplaced(look, [last | _lines] = lines) do
    text =
      cond do
        look.indent != last.indent -> "start this line right under line #{last.number}"
        look.item? and not last.item? -> "take the dash out, as in line #{last.number}"
        last.item? and not look.item? -> "start this line with a dash, as line #{last.number}"
        true -> nil
      end

    cond do
      text -> with_right(text, String.duplicate(" ", last.indent), like(look, last))
      look.item? -> nil
      true -> twice(look, lines)
    end
  end

  # The text of the line with a dash or with none, as the other one has it.
  defp like(%{item?: same?, about: line}, %{item?: same?}), do: line
  defp like(%{about: "-" <> line}, _with_none), do: String.trim_leading(line)
  defp like(%{about: line}, _with_a_dash), do: "- " <> line

  defp twice(look, lines) do
    case Enum.find(lines, &(&1.plain == look.plain)) do
      nil -> nil
      first -> "#{look.word} is in line #{first.number} already. Take one of the two out"
    end
  end

  defp wrong(look, state, about, said) do
    wrong = %{number: look.number, about: about, said: said}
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
