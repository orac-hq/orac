defmodule Orac.Chat.Order.Names do
  @moduledoc """
  What a person can call the rooms and the things of their house, and which things they mean then.

  A name counts only when all of it is said, eg "the reading lamp". What a thing is counts too, eg "the lamp". Then the room says which
  one it is: the room that the person names, else their own one, else the only one with such a thing. When it can be more than
  one, it is none. But "the light" and "the lamp" mean each one in the room.
  """

  alias Orac.Chat.Order.{Lengths, Words}
  alias Orac.Chat.Sentence
  alias Orac.Files.Type
  alias Orac.House.{Key, Room}

  # These say where on their own, eg in "Turn the lights on outside". Each other room needs an "in" there.
  @says_where ~w(inside outside indoor outdoor upstair downstair)

  # Nobody has one of these names. Each other room with one word for its name, eg `Tom`, can be a person too.
  @no_person ~w(attic balcony barn basement bathroom bedroom cabin cellar conservatory corridor den garage garden gym hall hallway hut
                kitchen landing library loft nursery office pantry patio playroom porch shed snug stair studio study terrace toilet
                workshop)

  # What a thing is names it too. People have more than one word for some of them.
  @kinds ~w(light tv speaker heater blanket)
  @other_words %{
    "lamp" => "light",
    "telly" => "tv",
    "television" => "tv",
    "heating" => "heater"
  }

  # People leave these words out of the name of an activity, eg "the Apple TV" for "Watch Apple TV".
  @articles ~w(the a an my our)
  @left_out @articles ++ ~w(to watch listen play)

  # The whole name of a thing can be one of these, eg "Right" for a lamp beside a bed. Then it needs what it is beside it, eg
  # "the right lamp".
  @everyday ~w(1 2 afternoon all back both cool day down evening everything fine first good great it last left morning nice night off ok
               on other out please right second sure switch that up week)

  @enforce_keys [:rooms, :here, :phrases, :longest]
  defstruct [:rooms, :here, :phrases, :longest]

  @typedoc """
  Words as this module compares them: in small letters, with no article and no ending, and with "light" for each lamp. Each number is in
  digits, so "plug four" is the `Plug 4`.
  """
  @type words :: [String.t()]

  @typedoc """
  A device, or a tile that starts something.

  - `name`: its name, and `kinds` says what it is, eg `["light", "group"]`. A light with that word in its name is also a `"lamp"`.
    `members` are the ids of the devices in a group.
  - `plays?`: whether it shows or plays something, and `paused?` whether that is paused now.
  - `alone?`: whether its name alone is an order, eg `Good Night`. "Apple TV" is none for `Watch Apple TV`.
  """
  @type thing :: %{
          id: String.t(),
          name: words(),
          kinds: [String.t()],
          members: [String.t()],
          tile?: boolean(),
          plays?: boolean(),
          paused?: boolean(),
          alone?: boolean()
        }

  @typedoc """
  - `:room`: a room, by its id. It is `:sure`, eg "living room" or "kitchen", or only `:perhaps`, when these words can be a person too, eg
    "Tom", or "kids" for the `Kids Room`. `:at` is a room whose name says where on its own, eg "outside".
  - `:name`: the name of a thing. `:kind` is what a thing is.
  - `:alone`: the name of an activity that is an everyday phrase, eg "Good night". It counts only when a person says nothing
    else, or only a verb with it.
  """
  @type piece ::
          {:room, id :: String.t(), :sure | :perhaps}
          | {:at, id :: String.t()}
          | {:name | :alone, words()}
          | {:kind, String.t(), plural? :: boolean()}

  @typedoc """
  What a person says of a thing: its name, what it is, or both, eg "the ceiling light". With no name at all, `:paused` is each thing
  that is paused, eg for "Go on". `:plays` is the same for "Play", and with nothing paused, it is each thing that can play something.
  """
  @type what :: {words() | nil, kind :: String.t() | nil} | :paused | :plays

  @typedoc "Where it is: in the room with this id, in the one of the person, in each one, or `nil` when they have not said it."
  @type place :: String.t() | :here | :house | nil

  @type t :: %__MODULE__{
          rooms: [
            %{id: String.t(), house?: boolean(), things: [thing()], plays: String.t() | nil}
          ],
          here: String.t() | nil,
          phrases: %{words() => piece()},
          longest: pos_integer()
        }

  @doc "The names in these rooms, for a person in the room `here`."
  @spec new([Room.t()], here :: String.t() | nil) :: t()
  def new(rooms, here) do
    in_rooms =
      for room <- rooms do
        %{
          id: room.id,
          house?: room.house?,
          things: things(room),
          plays: room.remote && room.remote.id
        }
      end

    phrases = phrases(rooms, Enum.flat_map(in_rooms, & &1.things))
    longest = phrases |> Map.keys() |> Enum.map(&longest/1) |> Enum.max()
    %__MODULE__{rooms: in_rooms, here: here, phrases: phrases, longest: longest}
  end

  # "Plug 25" has two words, and "plug twenty-five" has three.
  defp longest(name), do: length(name) + Enum.count(name, &number?/1)
  defp number?(word), do: word =~ ~r/\A\d+\z/

  defp things(room) do
    devices =
      for %{id: id, name: name, is: is, members: members, plays: plays} <- room.devices do
        lamp = if "light" in is and name =~ ~r/\blamp/i, do: ["lamp"], else: []

        kinds =
          Enum.take(Enum.filter(is, &(&1 in @kinds)), 1) ++
            Enum.filter(is, &(&1 == "group")) ++ lamp

        plays? = Type.plays?(is)

        %{
          id: id,
          name: words(name),
          kinds: kinds,
          members: members,
          tile?: false,
          plays?: plays?,
          paused?: plays == :paused,
          alone?: false
        }
      end

    # A tile with the name "Off" has no name here, so no order is for it. "Turn off the TV" is not one for all of the room.
    tiles =
      for %{id: id, name: name} <- room.tiles,
          name != Key.label(:power_off),
          whole = words(name),
          short = whole -- @left_out,
          do: %{tile(id) | name: short, alone?: short == whole}

    devices ++ tiles
  end

  defp tile(id) do
    %{
      id: id,
      name: [],
      kinds: [],
      members: [],
      tile?: true,
      plays?: true,
      paused?: false,
      alone?: false
    }
  end

  defp phrases(rooms, things) do
    rooms = for %{house?: false} = room <- rooms, do: room

    # "The guest lights" are in the guest room. But "in the morning" is not in the morning room. And "Anna's" is short for "Anna's Room",
    # with its "s", because "Anna" is a person.
    in_short =
      for room <- rooms,
          name = in_digits(room.name) -- @articles,
          List.last(name) == "room",
          short = name -- ["room"],
          not everyday?(short),
          do: {short, {:room, room.id, :perhaps}}

    rooms = for room <- rooms, name = words(room.name), do: {name, as_room(name, room.id)}
    kinds = for kind <- @kinds, do: {[kind], {:kind, kind, false}}
    kinds_of_groups = [{["group"], {:kind, "group", false}}]

    # When two have the same words, the later one counts.
    (only_ones(in_short) ++
       Enum.flat_map(things, &name/1) ++ only_ones(rooms) ++ kinds_of_groups ++ kinds)
    |> Enum.reject(fn {words, _piece} -> words == [] end)
    |> Map.new()
  end

  defp as_room([name], id) when name in @says_where, do: {:at, id}
  defp as_room([name], id) when name not in @no_person, do: {:room, id, :perhaps}
  defp as_room(_name, id), do: {:room, id, :sure}

  defp only_ones(rooms),
    do: for({_words, [room]} <- Enum.group_by(rooms, &elem(&1, 0)), do: room)

  # An activity `Wake Me` has no name here, because "Wake me at seven" is for an alarm.
  defp name(%{name: name, kinds: kinds, tile?: tile?}) do
    cond do
      not everyday?(name) -> [{name, {:name, name}}]
      tile? and Words.piece(name) != :alarm -> [{name, {:alone, name}}]
      true -> for kind <- kinds, do: {name ++ [kind], {:name, name}}
    end
  end

  defp everyday?(name), do: Enum.all?(name, &(&1 in @everyday)) or Words.piece(name) != nil

  @doc "The piece for exactly these words of a sentence, or `nil`."
  @spec piece(t(), [String.t()]) :: piece() | nil
  def piece(names, said) do
    said = Lengths.digits(said)

    case names.phrases[said] || names.phrases[Enum.map(said, &one_word/1)] do
      {:kind, _light, _plural?} when said == ["lamp"] -> {:kind, "lamp", false}
      {:kind, kind, _plural?} -> {:kind, kind, List.last(said) =~ ~r/s\z/}
      piece -> piece
    end
  end

  @doc "Whether a room or a thing has one of these words in its name, eg `\"kids\"` in a house with a `Kids Room`."
  @spec in_a_name?(t(), [String.t()]) :: boolean()
  def in_a_name?(names, said) do
    said = Enum.map(said, &one_word/1)
    Enum.any?(names.phrases, fn {name, _piece} -> Enum.any?(name, &(one_word(&1) in said)) end)
  end

  @doc "The room whose name these words begin with, by its id, and the words behind it. It is `nil` when there is none."
  @spec room(t(), [String.t()]) :: {id :: String.t(), [String.t()]} | nil
  def room(names, said) do
    said = Enum.drop_while(said, &(&1 in Words.left_out()))

    Enum.find_value(names.longest..1//-1, fn count ->
      case piece(names, Enum.take(said, count)) do
        {:room, id, _sure?} -> {id, Enum.drop(said, count)}
        _no_room -> nil
      end
    end)
  end

  @doc "The words of a name or of a text."
  @spec words(String.t()) :: words()
  def words(text), do: for(word <- in_digits(text), word not in @articles, do: one_word(word))

  defp in_digits(text), do: text |> Sentence.words() |> Lengths.digits()

  # "The lights" are each light.
  defp one_word(word) do
    word = String.trim_trailing(word, "s")
    Map.get(@other_words, word, word)
  end

  @doc """
  Whether the words of a text have this name, or say what the thing is, eg "the heater" for a `Fan Heater`. A name can be only everyday
  words, eg "All right". Then it says nothing here. The name of a room says nothing of a thing either. So "the living room" is
  no name for the lamp `Living Room`, and in "the living room lamp", only "lamp" says something of it.
  """
  @spec said?(name :: String.t(), said :: words(), rooms :: [words()]) :: boolean()
  def said?(name, said, rooms) do
    name = words(name) -- @left_out
    beside = Enum.reduce(rooms, said, &without(&2, &1))

    Enum.any?(Enum.take(name, -1), &(&1 in @kinds and &1 in beside)) or
      (all_in?(name, said) and Enum.any?(name, &(&1 in beside)) and
         not Enum.all?(name, &(&1 in @everyday)))
  end

  # The words of a room go only when all of them stand side by side.
  defp without([], _room), do: []
  defp without(said, []), do: said

  defp without([word | others] = said, room) do
    if List.starts_with?(said, room),
      do: said |> Enum.drop(length(room)) |> without(room),
      else: [word | without(others, room)]
  end

  # "One of the plugs" and "plug 4 at 1" do not say the `Plug 1`. So a name with a number needs its words side by side.
  defp all_in?(name, said) do
    said = without_number(said, name)

    if Enum.any?(name, &number?/1),
      do: name in Enum.chunk_every(said, length(name), 1, :discard),
      else: Enum.all?(name, &(&1 in said))
  end

  @doc "Whether these words are only this name or a part of it, eg \"the heater\" for a `Fan Heater`."
  @spec only?(name :: String.t(), said :: words()) :: boolean()
  def only?(name, said) do
    name = words(name)
    without_number(said, name) -- name == []
  end

  # "Plug number four" is the `Plug 4`. But a thing can also have the name `Number 4`.
  defp without_number(said, name),
    do: if("number" in name, do: said, else: Enum.reject(said, &(&1 == "number")))

  # ---- Which things a person means

  @doc """
  The things that a person means, or `[]` when nobody can be sure. `many` is what they say of the number: `:all`, `:both`, `:some` for
  "the heaters", or `nil`.
  """
  @spec which(t(), what(), many :: :all | :both | :some | nil, place()) :: [thing()]
  def which(names, what, many, place) do
    there =
      for room <- names.rooms,
          things = in_room(room, what, many),
          things != [],
          do: {room, things}

    case {place, many} do
      {:house, _many} -> all(there)
      {:here, _many} -> of_room(there, names.here)
      {nil, _many} when what in [:paused, :plays] -> of_room(there, names.here)
      {nil, :all} -> all(there)
      {nil, :both} -> Enum.find([of_room(there, names.here), all(there)], [], &two?/1)
      {nil, _one_or_some} -> nearest(there, what, many, names.here)
      {id, _many} -> of_room(there, id)
    end
  end

  @doc "The rooms with such a thing, by their ids. What belongs to the whole house counts only where no room has one."
  @spec rooms_with(t(), what()) :: [id :: String.t()]
  def rooms_with(names, what) do
    there = for room <- names.rooms, in_room(room, what, :some) != [], do: room
    {house, rooms} = Enum.split_with(there, & &1.house?)
    for %{id: id} <- if(rooms == [], do: house, else: rooms), do: id
  end

  defp all(there), do: Enum.flat_map(there, fn {_room, things} -> things end)

  defp of_room(there, id),
    do: Enum.find_value(there, [], fn {room, things} -> room.id == id && things end)

  defp two?(things), do: Enum.count(things, &(not (&1.tile? or "group" in &1.kinds))) == 2

  # What belongs to no room is as near as the person's own one, when they say its name. But "the blanket" is not the group "Blankets".
  defp nearest(there, what, many, here) do
    by_name? =
      &(named?(&1, what) and
          not (many == nil and match?({nil, _kind}, what) and "group" in &1.kinds))

    case {of_room(there, here), there} do
      {[], [{_the_only_room, things}]} ->
        things

      {[], _none_or_more} ->
        []

      {things, _there} ->
        things ++ for({%{house?: true}, others} <- there, one <- others, by_name?.(one), do: one)
    end
  end

  defp in_room(room, :paused, _many),
    do: room.things |> Enum.filter(& &1.paused?) |> with_what_runs(room)

  defp in_room(room, :plays, many) do
    with [] <- in_room(room, :paused, many),
         do: room.things |> Enum.filter(&(&1.plays? and not &1.tile?)) |> with_what_runs(room)
  end

  # "The lamp" is one with that word in its name, when there is any. Else it is a light.
  defp in_room(room, {name, "lamp"}, many) do
    lamps =
      for thing <- room.things,
          name == nil and "lamp" in thing.kinds and all_there?(thing, room),
          do: thing

    if lamps == [], do: in_room(room, {name, "light"}, many), else: lamps
  end

  # "The light" is no group with a lamp in another room. Its name is for that lamp too, eg "the lights" for a group `Lights`.
  defp in_room(room, {nil, kind} = what, many) do
    things =
      for thing <- room.things,
          all_there?(thing, room) or (many != nil and named?(thing, what)),
          do: thing

    {named, others} = Enum.split_with(things, &named?(&1, what))
    alike = Enum.filter(others, &(kind in &1.kinds))

    found =
      cond do
        # "The light" is each light of a room, and also all of them together.
        kind == "light" or many != nil -> named ++ alike
        Enum.any?(named, &(not &1.tile?)) -> named
        match?([_only_one], alike) -> named ++ alike
        true -> named
      end

    with_what_runs(found, room)
  end

  defp in_room(%{things: things} = room, {_name, kind} = what, _many) do
    found = Enum.filter(things, &(named?(&1, what) and (kind == nil or kind in &1.kinds)))
    with_what_runs(found, room)
  end

  defp all_there?(%{members: members}, room),
    do: members -- Enum.map(room.things, & &1.id) == []

  # "The TV" is also what runs on it.
  defp with_what_runs(found, %{plays: id}) do
    if id != nil and Enum.any?(found, &(&1.plays? and not &1.tile?)),
      do: found ++ [tile(id)],
      else: found
  end

  defp named?(thing, {nil, kind}), do: thing.name == [kind]
  defp named?(thing, {name, _kind}), do: thing.name == name
end
