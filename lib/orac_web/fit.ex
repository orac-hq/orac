defmodule OracWeb.Fit do
  @moduledoc """
  How a long name fits onto a tile.

  A person gives a thing the name that they like. The narrowest tile, on a phone, has two lines with room for about eight
  letters each. A longer name gets smaller letters there, and three lines before they would be too small.

  Only the browser knows how wide a tile is, and this module knows where a name can break. So it says how long the longest line
  is, and the style sheet makes the letters as large as that allows (`.long-name` in app.css). That needs no script, so nothing
  moves while a page opens.
  """

  # How wide the letters are in the font of the tiles, in hundredths of their size. A letter with an accent is as wide as the
  # letter without it.
  @widths for {letters, width} <- [
                {" ", 25},
                {"Iijl,'’", 28},
                {".:;!", 30},
                {"r()/", 40},
                {"-f1t", 45},
                {"\"sz", 52},
                {"vEFL7", 55},
                {"aekxcT2Z&?", 58},
                {"oPJS3589", 61},
                {"hnuyVY69+", 62},
                {"bdgpqACKRX4#", 64},
                {"BGHDNUOQ0", 67},
                {"w%", 78},
                {"m", 85},
                {"MW", 90}
              ],
              letter <- String.graphemes(letters),
              into: %{},
              do: {letter, width}

  # The room in a line of the narrowest tile, in the same measure: of one with only a name, of one with an arrow or a switch, of
  # an empty room in the settings, and of an answer on a card. The narrowest of the last two are on the handheld.
  @rooms %{name: 444, arrow: 744, switch: 416, setting: 620, answer: 600}

  # The mark of what is on, beside a name. A switch says that itself, and an answer is not on.
  @marks %{name: 131, arrow: 131, switch: 0, setting: 0, answer: 0}

  # The smallest letters, as a part of the normal ones.
  @smallest 3 / 5

  # With more signs than this, no name fits, not even with the smallest letters. So the rest makes no difference.
  @most 80

  # What a line can leave empty when a word breaks, with the hyphen. The browser breaks a word between two syllables, and this
  # module does not know where these are. No word of 122 needed more, in 19 languages.
  @hyphen 180

  @typedoc """
  The longest line of a name in two lines and in three, as a multiple of the size of its letters. The mark of what is on stands
  beside the first line, or beside the last one if the first word leaves no room for it. Only a word that is too long for the
  smallest letters breaks, eg "Weihnachtsbaumbeleuchtung".
  """
  @type t :: %{two: float(), three: float(), mark: :first | :last, breaks?: boolean()}

  @doc "What a long name needs on a tile, or `nil` for a name that fits onto each tile of that kind as it is."
  @spec name(String.t(), :name | :arrow | :switch | :setting | :answer) :: t() | nil
  def name(name, tile) do
    %{^tile => room} = @rooms
    %{^tile => mark} = @marks

    words =
      name |> String.slice(0, @most) |> String.split() |> Enum.map(&word(&1, room / @smallest))

    pieces = Enum.flat_map(words, fn {_kind, pieces} -> pieces end)
    breaks? = List.keymember?(words, :breaks, 0)
    first? = line(Enum.take(pieces, 1)) + mark <= room
    marks = if first?, do: {mark, 0}, else: {0, mark}
    two = longest(pieces, 2, marks)
    hyphen = if breaks?, do: @hyphen, else: 0

    if two > room or breaks? or not first?,
      do: %{
        two: (two + hyphen) / 100,
        three: (longest(pieces, 3, marks) + hyphen) / 100,
        mark: if(first?, do: :first, else: :last),
        breaks?: breaks?
      }
  end

  # A word as the pieces that a line can end after, each with the space before it and its width. Mostly that is the word itself.
  # Chinese and Japanese have no spaces, and there it is each sign.
  defp word(word, widest) do
    signs = word |> String.normalize(:nfd) |> String.graphemes() |> Enum.map(&sign/1)
    width = Enum.sum(signs)

    cond do
      word =~ ~r/[\p{Han}\p{Hiragana}\p{Katakana}]/u -> {:signs, pieces(signs)}
      width > widest -> {:breaks, pieces(signs)}
      true -> {:whole, pieces([width])}
    end
  end

  defp pieces([first | others]), do: [{@widths[" "], first} | Enum.map(others, &{0, &1})]

  # Another font draws what this one does not have. From there on, the signs are as wide as they are high, eg in Chinese and in
  # Korean, and a picture is too.
  defp sign(<<sign::utf8, _its_accent::binary>>) when sign >= 0x1100, do: 100
  defp sign(<<sign::utf8, _its_accent::binary>>), do: Map.get(@widths, <<sign::utf8>>, 70)

  # Of all ways to break the name, the one whose longest line is the shortest. `first` and `last` are what stands beside the first
  # line and the last one. After a single long word, the mark has a line of its own.
  defp longest(pieces, 1, {first, last}), do: line(pieces) + first + last

  defp longest(pieces, _lines, {first, last}) when length(pieces) < 2,
    do: max(line(pieces) + first, last)

  defp longest(pieces, lines, {first, last}) do
    1..(length(pieces) - 1)
    |> Enum.map(fn count ->
      {line, rest} = Enum.split(pieces, count)
      max(line(line) + first, longest(rest, lines - 1, {0, last}))
    end)
    |> Enum.min()
  end

  defp line([]), do: 0

  defp line([{_space, width} | others]),
    do: width + Enum.sum_by(others, fn {space, width} -> space + width end)
end
