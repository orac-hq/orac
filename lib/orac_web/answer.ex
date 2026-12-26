defmodule OracWeb.Answer do
  @moduledoc """
  The parts of an answer in the chat: its paragraphs, its lists, the words in bold, and its links.

  They stand in the text as Markdown has them. The page knows no other signs, so all else stays as it came. A text can have
  words from the web in it, and those can hold code. So nothing of it is ever a part of the page itself: a script, a picture
  and a link that is not https are plain text. So is an address when a person cannot read its site as a browser does.

  It works while the text still grows. A sign that has no end yet is plain text until then. Only a line that begins in bold is so
  from its first word, because a person can stop an answer there.
  """

  @type words ::
          String.t() | {:bold, [words()]} | {:link, name :: String.t(), address :: String.t()}

  @typedoc """
  - `:paragraph`: its words, with the ends of its lines.
  - `:marks` and `:numbers`: the points of a list. Each one has the mark that it came with, eg `"-"` or `"2."`.
  """
  @type block ::
          {:paragraph, [words()]} | {:marks | :numbers, [{mark :: String.t(), [words()]}]}

  @spec blocks(String.t()) :: [block()]
  def blocks(text) do
    text
    |> close()
    |> String.split("\n")
    |> Enum.map(&line/1)
    |> Enum.reduce([], &add/2)
    |> Enum.reject(&(&1 == :gap))
    |> Enum.map(&read/1)
    |> Enum.reverse()
  end

  defp close(text) do
    if text =~ ~r/(?:^|\n)\s*(?:[-–•]\s+|\d{1,2}[.)]\s+)?\*\*[^\s*][^\n*]*\*?$/u,
      do: String.replace(text, ~r/\s*\*?$/, "") <> "**",
      else: text
  end

  defp line(line) do
    case Regex.run(~r/^\s*(?:([-–•*])|(\d{1,2}[.)]))(?:\s+(.*))?$/u, line) do
      [_all, "", mark | text] -> {:point, :numbers, {mark, Enum.join(text)}}
      [_all, mark | text] -> {:point, :marks, {mark, Enum.join(text)}}
      nil -> if String.trim(line) == "", do: :gap, else: line
    end
  end

  # The last block comes first, and so does the last line of each. A gap ends a paragraph, but a list goes on after it.
  defp add(:gap, [:gap | _] = blocks), do: blocks
  defp add(:gap, blocks), do: [:gap | blocks]

  defp add({:point, kind, point}, [:gap, {kind, points} | blocks]),
    do: [{kind, [point | points]} | blocks]

  defp add({:point, kind, point}, [{kind, points} | blocks]),
    do: [{kind, [point | points]} | blocks]

  defp add({:point, kind, point}, blocks), do: [{kind, [point]} | blocks]

  # The next line of a point begins further in.
  defp add(" " <> more, [{kind, [{mark, text} | points]} | blocks])
       when kind in [:marks, :numbers],
       do: [{kind, [{mark, "#{text} #{String.trim(more)}"} | points]} | blocks]

  defp add(line, [{:paragraph, lines} | blocks]), do: [{:paragraph, [line | lines]} | blocks]
  defp add(line, blocks), do: [{:paragraph, [line]} | blocks]

  defp read({:paragraph, lines}),
    do: {:paragraph, lines |> Enum.reverse() |> Enum.join("\n") |> words()}

  defp read({kind, points}),
    do: {kind, for({mark, text} <- Enum.reverse(points), do: {mark, words(text)})}

  # A site has small letters without accents, as a browser shows it, and nothing stands before it. After it, an address can
  # have a pair of brackets in it, and the full stop at its end belongs to the sentence. It has no backslash, because a browser
  # takes that for a slash. A picture is a sign too, because else its address would be a link.
  defp signs do
    ~r"""
    (?(DEFINE)
      (?<site> (?> [a-z\d] (?: [a-z\d._-]* [a-z\d] )? ) (?: :\d+ )? (?! [.:]* [\p{L}\p{M}\p{N}\p{Cf}@\\%_-] ) )
      (?<pair> \( [^\s\p{C}()<>*\\]* \) )
      (?<rest> [/?\#] (?: [^\s\p{C}()<>*\\] | (?&pair) )* (?: [^\s\p{C}()<>*\\.,:;!?'"’”] | (?&pair) ) | / )
      (?<address> https:// (?&site) (?&rest)? )
    )
    !\[ [^\]\n]* \] \( [^)\n]* \)
    | \[ [^\]\n]+ \] \( (?&address) \)
    | \*\* [^\s*] (?: [^\n]*? [^\s*] )?? \*\*
    | (?&address)
    """ux
  end

  # A split gives a text and a sign by turns, and a text comes first.
  defp words(text) do
    signs()
    |> Regex.split(text, include_captures: true)
    |> Enum.chunk_every(2)
    |> Enum.flat_map(fn [text | sign] -> [text | Enum.map(sign, &sign/1)] end)
    |> Enum.reject(&(&1 == ""))
  end

  defp sign("![" <> _ = picture), do: picture
  defp sign("**" <> bold), do: {:bold, bold |> String.trim_trailing("**") |> words()}

  # A name can look like the address of another site. Then the link has its own address as its name.
  defp sign("[" <> link) do
    [name, address] = String.split(link, "](", parts: 2)
    address = String.slice(address, 0..-2//1)
    {:link, if(name =~ ~r/\w\.[a-z]{2}/i, do: address, else: name), address}
  end

  defp sign(address), do: {:link, address, address}
end
