defmodule Orac.Files.Word do
  @moduledoc """
  Compares the words that a person writes in the files, and makes ids and names from them.

  Capitals, spaces and the kind of apostrophe make no difference. When nobody knows a word, `near/2` finds the one that the
  person probably meant.

  `slug/1` makes each part of an id from the name of a folder or a file, as `Orac.Files.Source` says. The cookies of the
  browsers and the keys on the Lock Screen of a phone keep such an id. So with another `slug/1`, they would not find their
  room or their thing any more. The names that Orac makes by itself come from here too: `title/1` makes one from the name of a
  file, and `in_room/2` takes the name of the room out.
  """

  # In a name that Orac makes from the name of a file, these have capitals.
  @capitals ~w(tv dvd pc)

  # In each room, the tile that turns it off and the group with its lights have these names.
  @off "off"
  @lights "lights"
  @kept [@off, @lights]

  # How many digits each number has in `in_order/1`, with zeros in front of it. A longer one stays as it is.
  @digits 20

  @doc "The word as Orac compares it, eg `\"hdmi 1\"` for `\"HDMI  1\"`."
  @spec plain(String.t()) :: String.t()
  def plain(word) do
    word
    |> String.downcase()
    |> String.replace("’", "'")
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end

  @doc """
  What puts names in the order in which a person looks for them, eg `Enum.sort_by(names, &Word.in_order/1)`. They go by their
  letters, and a number in them goes by its size. So `Lamp 2` comes before `Lamp 10`.
  """
  @spec in_order(String.t()) :: {String.t(), plain :: String.t()}
  def in_order(name) do
    plain = plain(name)
    {String.replace(plain, ~r/[0-9]+/, &String.pad_leading(&1, @digits, "0")), plain}
  end

  @doc """
  The name of a file or a folder as a part of an id, eg `"guest-room"` for `"Guest Room"`.

  Letters of every language stay, each with its marks, eg the vowels of Hindi. macOS can store `ü` as two characters, and here it
  is always one.
  """
  @spec slug(String.t()) :: String.t()
  def slug(name) do
    # A mark can also belong to a picture, and then nobody sees it.
    name
    |> String.normalize(:nfc)
    |> String.downcase()
    |> String.replace(~r/(?:[^\p{L}\p{M}\p{N}]|(?<![\p{L}\p{M}])\p{M}+)+/u, "-")
    |> String.trim("-")
  end

  @doc """
  What counts of a name when Orac looks for the thing that has it: only letters and digits, as in `slug/1`. So `Den 1` is
  `Den-1`. But a name can have none, eg a picture of a sofa, and then all of it counts.
  """
  @spec signs(String.t()) :: String.t()
  def signs(name) do
    case slug(name) do
      "" -> plain(name)
      slug -> slug
    end
  end

  @doc "The name of a file as a person reads it, eg `\"Watch Apple TV\"` for `\"watch-apple-tv\"`."
  @spec title(String.t()) :: String.t()
  def title(name) do
    name = String.normalize(name, :nfc)

    if name == slug(name),
      do: name |> String.split("-") |> Enum.map_join(" ", &capital/1),
      else: name
  end

  defp capital(word) when word in @capitals, do: String.upcase(word)
  defp capital(word), do: String.capitalize(word)

  @doc """
  The name of a thing without that of its room, eg `"Lamp"` for `"Loft lamp"` in the loft. It is empty for a thing that has
  the name of its room alone, also when one of the two is a single word, eg `"Livingroom"`.
  """
  @spec without_room(String.t(), room :: String.t()) :: String.t()
  def without_room(name, room) do
    [letters, of_the_room] =
      for word <- [name, room], do: word |> slug() |> String.replace("-", "")

    cond do
      letters != "" and letters == of_the_room ->
        ""

      String.starts_with?(String.downcase(name) <> " ", String.downcase(room) <> " ") ->
        name |> String.slice(String.length(room)..-1//1) |> String.trim() |> with_a_capital()

      true ->
        name
    end
  end

  # Behind the name of a room, many names go on with a small letter. A word with a capital in it stays as it is, eg `iPad`.
  defp with_a_capital(name) do
    [word | _more] = String.split(name, " ", parts: 2)
    {letter, rest} = String.split_at(name, 1)
    if word == String.downcase(word), do: String.capitalize(letter) <> rest, else: name
  end

  @doc """
  The name that a thing shows in its room. It is empty for a thing that has the name of its room alone.

  `rooms` has each name of that room. With none, the thing belongs to the whole house, and its name stays as it is. A thing
  never gets one of the names that Orac keeps for itself in a room. So a thing with the name `Kitchen Lights` has all of it
  there, and one that is only `Lights` has the name of the room in front.
  """
  @spec in_room(String.t(), rooms :: [String.t()]) :: String.t()
  def in_room(name, []), do: name

  def in_room(name, [room | _others] = rooms) do
    [name | Enum.map(rooms, &without_room(name, &1))]
    |> Enum.reject(&(slug(&1) in @kept))
    |> Enum.min_by(&String.length/1, fn -> "#{room} #{name}" end)
  end

  @doc """
  The name of a thing for a page that does not show it in its room, eg `"Hall Light"` for one that is `"Light"` in the hall.
  `name` is all of its name, and `in_room` is what `in_room/2` makes of that.
  """
  @spec in_full(name :: String.t(), in_room :: String.t()) :: String.t()
  def in_full(name, in_room), do: Enum.max_by([name, in_room], &String.length/1)

  @doc "The names that Orac keeps for itself in each room, as parts of an id."
  @spec kept() :: [String.t()]
  def kept, do: @kept

  @doc "The id of the tile that turns this room off. A house has no such tile, so it is `nil` there."
  @spec off(place :: String.t()) :: String.t() | nil
  def off(place), do: if(place =~ "/", do: "#{place}/#{@off}")

  @doc "Whether a person means the Off of a room with this word."
  @spec off?(String.t()) :: boolean()
  def off?(word), do: plain(word) == @off

  @doc "The id of the group with all the lights of this room."
  @spec lights(place :: String.t()) :: String.t()
  def lights(place), do: "#{place}/#{@lights}"

  @doc """
  Whether Orac makes such a name itself, and so in English: `Off`, `Lights`, the `Home` of a house that nobody has named, or eg
  `Watch Apple TV`.
  """
  @spec own?(String.t()) :: boolean()
  def own?("Watch " <> _device), do: true
  def own?(name), do: slug(name) in ["home" | @kept]

  @doc "This name for a file, or the same one with a number, eg `\"lamp-2\"`, when it is taken."
  @spec free(String.t(), taken :: [String.t()]) :: String.t()
  def free(name, taken) do
    with_numbers = Stream.map(Stream.iterate(2, &(&1 + 1)), &"#{name}-#{&1}")
    if name in taken, do: Enum.find(with_numbers, &(&1 not in taken)), else: name
  end

  @doc """
  The one of these words that this one probably should be, or `nil` when none is near.

  A word is near when few letters differ, or when it goes on after this one, as `HDMI 1` does after `HDMI`. Of two that are
  as near, it is the one with the same start. So `Of` is `Off`, and not `On`.
  """
  @spec near(String.t(), [String.t()]) :: String.t() | nil
  def near(word, words) do
    plain = plain(word)

    near =
      for other <- words, distance = how_near(plain, plain(other)) do
        {distance, -:binary.longest_common_prefix([plain, plain(other)]), other}
      end

    near |> Enum.min_by(&Tuple.delete_at(&1, 2), fn -> {0, 0, nil} end) |> elem(2)
  end

  # How many letters differ, or `nil` when that is too much.
  defp how_near(word, other) do
    more = String.length(other) - String.length(word)
    most = div(String.length(word), 5) + 1

    cond do
      String.length(word) > 2 and String.starts_with?(other, word) -> more
      abs(more) > most -> nil
      true -> Enum.find([distance(word, other)], &(&1 <= most))
    end
  end

  # How many letters differ. Two letters that changed places count as one. A row of the table has the distance from the
  # first letters of `from` to each start of `to`, and each row comes from the two before it.
  defp distance(from, to) do
    to = String.graphemes(to)
    first = Enum.to_list(0..length(to))

    {row, _row_before, _letter} =
      from
      |> String.graphemes()
      |> Enum.reduce({first, first, nil}, fn letter, {row, before, previous} ->
        left = hd(row) + 1
        {[left | row(to, row, [nil | before], left, {previous, letter}, nil)], row, letter}
      end)

    List.last(row)
  end

  defp row([], _row, _before, _left, _letters, _other_before), do: []

  defp row([other | to], [diagonal, up | row], [earlier | before], left, letters, other_before) do
    {previous, letter} = letters
    changed = if letter == other, do: diagonal, else: diagonal + 1
    swapped = if previous == other and letter == other_before, do: earlier + 1, else: changed
    cell = Enum.min([up + 1, left + 1, changed, swapped])
    [cell | row(to, [up | row], before, cell, letters, other)]
  end
end
