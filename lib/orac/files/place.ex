defmodule Orac.Files.Place do
  @moduledoc """
  A room, or a whole house, as its files describe it.

  - `rooms`: the rooms of a house, in the order for a screen. A room has none.
  - `area`: the area of a room in Home Assistant, by its name, or `nil` when the folder has that name.
  - `show?`: whether a person sees the room and the things in it. A group can still have one of them, if it names it.
  - `home_assistant`: the address of the Home Assistant of a house, or `nil` when no file says it.
  - `devices` and `activities`: what is in the room, or what is for the whole house. The devices are in the order of a
    standard panel. All the lights of a room are a group with the id `lights`.
  - `off`: the id of the tile that turns the room off, or `nil` where there is nothing to turn off.
  - `rows` and `standard`: the rows of its panel, and the standard ones, for `Orac.House.Panel.new/3`.
  """

  alias Orac.Files.{Activity, Device, Index, Panel, Source, Word}

  @enforce_keys [:id, :folder, :name]
  defstruct [
    :id,
    :folder,
    :name,
    :area,
    :home_assistant,
    :off,
    show?: true,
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
          show?: boolean(),
          home_assistant: String.t() | nil,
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

  @doc "The room with what is in it. The first row of its standard panel is its row among all rooms."
  @spec furnish(t(), [Device.t()], [Activity.t()]) :: t()
  def furnish(room, devices, activities) do
    room = fill(room, devices, activities)
    off = if goes_off?(room), do: room.id <> "/off"
    lights = for %{id: id} <- room.devices, id == room.id <> "/lights", do: id
    first = ids(room.activities) ++ List.wrap(off) ++ lights
    %{room | off: off, standard: [tiles(first), [:rest]]}
  end

  @doc "The house with its rooms, and with what is for all of it."
  @spec build(t(), [t()], [Device.t()], [Activity.t()]) :: t()
  def build(house, rooms, devices, activities) do
    house = fill(house, devices, activities)
    standard = [tiles(ids(house.devices) ++ ids(house.activities))]
    %{house | rooms: Enum.sort_by(rooms, &Word.plain(&1.name)), standard: standard}
  end

  defp fill(place, devices, activities) do
    devices = Enum.sort_by(devices, &{order(&1), Word.plain(&1.name)})
    %{place | devices: devices, activities: Enum.sort_by(activities, &Word.plain(&1.name))}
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
  defp goes_off?(%{activities: []}), do: false

  defp goes_off?(room) do
    Enum.any?(room.activities, & &1.hub) or
      Enum.any?(room.devices, fn device ->
        (Device.is?(device, "tv") or Device.is?(device, "player")) and
          Enum.any?(device.type.keys, &(&1.key == :power_off))
      end)
  end

  defp ids(things), do: Enum.map(things, & &1.id)
  defp tiles(ids), do: for(id <- ids, do: {:tile, id, nil})

  @doc """
  The words that the panel of the place can have. `things` are the devices and the activities of the whole house.

  A thing of this place goes by its name, and one of another place by its path. The folders that Orac keeps for itself can
  be there or not, as in `Orac.Files.Index`.
  """
  @spec words(t(), [Index.thing()]) :: Panel.parts()
  def words(place, things) do
    {here, others} = Enum.split_with(things, &(&1.folder == place.id))
    file = &String.replace_prefix(file(&1), place.id <> "/", "")

    of_here =
      for one <- here, word <- names(one) ++ [file.(one)], do: {word, {:tile, one.id, nil}}

    off =
      if place.off || could_go_off?(place, here),
        do: [{"Off", {:tile, place.id <> "/off", nil}}],
        else: []

    of_rooms = for room <- place.rooms, word <- names(room), do: {word, {:room, room.id}}

    of_others =
      for one <- others,
          path <- [one.id, file(one)],
          do: {Index.path(path, place.id), {:tile, one.id, nil}}

    of_here ++ off ++ of_rooms ++ of_others
  end

  # A room whose activity has a mistake has no Off for now. A person reads about the mistake, and not about the Off too.
  defp could_go_off?(%{folder: ""}, _here), do: false
  defp could_go_off?(_room, here), do: Enum.any?(here, &is_map_key(&1, :lost?))

  # The path of its file, also when that one has a mistake.
  defp file(%Activity{id: id}), do: Source.path(:activity, id)
  defp file(%Device{id: id}), do: Source.path(:device, id)
  defp file(%{lost?: true, kind: kind, id: id}), do: Source.path(kind, id)

  @doc "The words for a thing on a panel: its name, and the name of its file in two forms."
  @spec names(Index.thing()) :: [String.t()]
  def names(%{id: id, name: name}) do
    file = Path.basename(id)
    Enum.uniq([name, Word.title(file), file])
  end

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
