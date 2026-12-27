defmodule Orac.Files.Place do
  @moduledoc """
  A room, or a whole house, as its files describe it.

  `Orac.Files` makes both, one step after the other: `furnish/3` puts the things into a room, `build/4` puts the rooms into
  the house, and `arrange/2` puts them into the order of its panel. Nothing here knows what Home Assistant says.
  `Orac.House.Plan` takes a place, and says what a push and a key do there.

  - `folder`: the id of the house that a room is in. It is `""` for a house, and that is how the code tells the two apart.
  - `rooms`: the rooms of a house, in the order for a screen. A room has none.
  - `area`: the area in Home Assistant that the file of a room names, or `nil` when it names none.
  - `prefixes`: what the names of its things can begin with in Home Assistant. That is the name of the room, and the one of
    its area.
  - `show?`: whether a person sees the room and the things in it. A group can still have one of them, if it names it.
  - `home_assistant`: the address of the Home Assistant of a house, or `nil` when no file says it.
  - `devices` and `activities`: what is in the room, or what is for the whole house. The devices are in the order of a
    standard panel.
  - `lights`: the id of the group `Lights`, or `nil` where there is none. In a room, it has all the lights there.
  - `off`: the id of the tile that turns the room off. It is `nil` for a house, and for a room in which no activity plays
    something that can go off. Lamps alone bring no such tile.
  - `rows` and `standard`: the rows of its panel, and the standard ones, for `Orac.House.Panel.room/3`.
  """

  alias Orac.Files.{Activity, Device, Index, Panel, Source, Word}

  @enforce_keys [:id, :folder, :name]
  defstruct [
    :id,
    :folder,
    :name,
    :area,
    :home_assistant,
    :lights,
    :off,
    show?: true,
    prefixes: [],
    rooms: [],
    devices: [],
    activities: [],
    rows: [],
    standard: []
  ]

  @type t :: %__MODULE__{
          id: String.t(),
          folder: String.t(),
          name: String.t(),
          area: String.t() | nil,
          prefixes: [String.t()],
          show?: boolean(),
          home_assistant: String.t() | nil,
          lights: String.t() | nil,
          off: String.t() | nil,
          rooms: [t()],
          devices: [Device.t()],
          activities: [Activity.t()],
          rows: [[Orac.House.Panel.draft()]],
          standard: [[Orac.House.Panel.draft()]]
        }

  # The first types of all others, in the order for a screen. A type that is not here comes before the TVs.
  @first ~w(group light switch thermostat fan blind scene door lock vacuum)
  @last ~w(tv player speaker)

  @doc """
  What the Off of a room turns off, among these devices that have such a key: its TVs, and then its players, and each one once. A
  speaker or a receiver goes on to play. But where the room has none of these and no hub, it is each one that an activity there
  names.
  """
  @spec turned_off([Device.t()], [Activity.t()]) :: [Device.t()]
  def turned_off(devices, activities) do
    seen =
      for kind <- ["tv", "player"],
          one <- devices,
          Device.is?(one, kind),
          uniq: true,
          do: one

    if seen != [] or Enum.any?(activities, & &1.hub) do
      seen
    else
      named = Enum.flat_map(activities, &[&1.remote | for(%{thing: id} <- &1.start, do: id)])
      for %{id: id} = one <- devices, Device.is?(one, "speaker"), id in named, do: one
    end
  end

  @doc "The room with what is in it. The first row of its standard panel is its row among all rooms."
  @spec furnish(t(), [Device.t()], [Activity.t()]) :: t()
  def furnish(room, devices, activities) do
    room = fill(room, devices, activities)
    off = if goes_off?(room), do: Word.off(room.id)
    first = ids(room.activities) ++ List.wrap(off) ++ List.wrap(room.lights)
    %{room | off: off, standard: [tiles(first), [:rest]]}
  end

  @doc "The house with its rooms, and with what is for all of it."
  @spec build(t(), [t()], [Device.t()], [Activity.t()]) :: t()
  def build(house, rooms, devices, activities) do
    house = fill(house, devices, activities)
    standard = [tiles(ids(house.devices) ++ ids(house.activities))]
    %{house | rooms: Enum.sort_by(rooms, &Word.in_order(&1.name)), standard: standard}
  end

  defp fill(place, devices, activities) do
    devices = Enum.sort_by(devices, &{order(&1), Word.in_order(&1.name)})
    activities = Enum.sort_by(activities, &Word.in_order(&1.name))
    lights = Enum.find(ids(devices), &(&1 == Word.lights(place.id)))
    %{place | devices: devices, activities: activities, lights: lights}
  end

  defp order(device) do
    type = List.last(device.type.is)
    first = Enum.find_index(@first, &(&1 == type))
    last = Enum.find_index(@last, &(&1 == type))

    cond do
      first -> {0, first}
      last -> {2, last}
      true -> {1, type}
    end
  end

  # An activity makes a room go on. A lamp does not, because it has a tile of its own.
  defp goes_off?(room) do
    with_off =
      Enum.filter(room.devices, &Enum.any?(&1.type.keys, fn key -> key.key == :power_off end))

    case Enum.filter(room.activities, &Activity.plays?/1) do
      [] -> false
      activities -> Enum.any?(activities, & &1.hub) or turned_off(with_off, activities) != []
    end
  end

  defp ids(things), do: Enum.map(things, & &1.id)
  defp tiles(ids), do: for(id <- ids, do: {:tile, id, nil})

  @doc """
  The words that the panel of the place can have. `things` are the devices and the activities of the whole house, in any
  order.

  A thing of this place goes by its name, and one of another place by its path. The folders that Orac keeps for itself can
  be there or not, as in `Orac.Files.Index`.
  """
  @spec words(t(), [Index.thing()]) :: Panel.parts()
  def words(place, things) do
    {here, others} = Enum.split_with(things, &(&1.folder == place.id))

    files =
      for one <- here,
          do: {String.replace_prefix(file(one), place.id <> "/", ""), {:tile, one.id, nil}}

    off =
      if place.off || could_go_off?(place, here),
        do: [{"Off", {:tile, Word.off(place.id), nil}}],
        else: []

    of_others =
      for one <- others,
          path <- [one.id, file(one)],
          do: {Index.path(path, place.id), {:tile, one.id, nil}}

    names(here ++ place.rooms) ++ files ++ off ++ of_others
  end

  # A room whose activity has a mistake has no Off for now. A person reads about the mistake, and not about the Off too.
  defp could_go_off?(%{folder: ""}, _here), do: false
  defp could_go_off?(_room, here), do: Enum.any?(here, &is_map_key(&1, :lost?))

  # The path of its file, also when that one has a mistake.
  defp file(%Activity{id: id}), do: Source.path(:activity, id)
  defp file(%Device{id: id}), do: Source.path(:device, id)
  defp file(%{lost?: true, kind: kind, id: id}), do: Source.path(kind, id)

  @doc """
  The words for these things and rooms on a panel: the name of each, and the name of its file in two forms.

  As in `Orac.Files.Index`, the name of a file comes first. So `Lights` is the group with all lights of a room, also when a
  lamp there has that name, and the lamp goes by its file. Of two things with the same name, the first file has the word.
  """
  @spec names([Index.thing() | t()]) :: Panel.parts()
  def names(things) do
    things = Enum.sort_by(things, & &1.id)

    files =
      for %{id: id} <- Enum.reverse(things),
          word <- by_file(id),
          into: %{},
          do: {Word.plain(word), id}

    for %{id: id, name: name} = one <- things,
        word <- Enum.uniq([name | by_file(id)]),
        Map.get(files, Word.plain(word), id) == id,
        do: {word, part(one)}
  end

  defp by_file(id) do
    name = Path.basename(id)
    [Word.title(name), name]
  end

  defp part(%__MODULE__{id: id}), do: {:room, id}
  defp part(%{id: id}), do: {:tile, id, nil}

  @doc """
  The house with these rows for its panel. They can name rooms too, and then these rooms come first. A person who names only
  rooms wants another order of them, so the house then keeps its standard rows.
  """
  @spec arrange(t(), [[Orac.House.Panel.draft() | {:room, String.t()}]]) :: t()
  def arrange(house, rows) do
    first = for {:room, id} <- List.flatten(rows), do: id
    place = &(Enum.find_index(first, fn id -> id == &1.id end) || length(first))

    rows =
      for row <- rows, tiles = Enum.reject(row, &match?({:room, _id}, &1)), tiles != [], do: tiles

    rows = if rows == [], do: house.standard, else: rows
    %{house | rooms: Enum.sort_by(house.rooms, place), rows: rows}
  end
end
