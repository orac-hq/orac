defmodule Orac.Files.Follow do
  @moduledoc """
  What Orac writes into the folder of a house by itself, so that the files have what Home Assistant has.

  - Each area is a room, also one with nothing in it.
  - Each thing in an area has a file, as `Orac.Files.FirstFile` says. It has one as soon as any file names it. So the five
    bulbs of a chandelier in one file get no others, and a file that a person deleted comes back.

  Orac writes over no file, and it changes no line of a person.

  `steps/2` only says what to do, and `Orac.Files.Server` does it.
  """

  alias Orac.Files
  alias Orac.Files.{Areas, Catalog, Entities, Fields, FirstFile, Source, Standard, Text}
  alias Orac.Files.{Type, Word}
  alias Orac.HomeAssistant.Inventory

  # The name of a house that has no folder yet.
  @house "home"

  @typep step :: {:create, path :: String.t(), text :: String.t()}

  # The room of an area. `path` is its folder, and `name` the name of that one. `file?` says whether the room has a file of
  # its own, and `empty?` whether nothing in its folder counts yet. Then Orac does not have the room.
  @typep room :: %{
           id: String.t(),
           path: String.t(),
           name: String.t(),
           file?: boolean(),
           empty?: boolean()
         }

  @doc """
  The new files for what Home Assistant has and no file names.

  There is none while nobody can read one of the files, because that one can name the thing.
  """
  @spec steps(Files.files(), Inventory.t()) :: [step()]
  def steps(files, inventory) do
    if Enum.all?(files, fn {_path, text} -> is_binary(text) and String.valid?(text) end),
      do: new_files(files, inventory),
      else: []
  end

  defp new_files(files, inventory) do
    {sources, misplaced, _mistakes} = Source.all(files)
    named = for {path, text} <- files, do: {path, Entities.named(text)}

    taken =
      for %{kind: kind, id: id} <- sources ++ misplaced, kind in [:device, :activity], do: id

    # Orac runs the first house.
    house = Enum.find_value(sources, @house, &List.first(&1.folders))
    folders = folders(house, sources, named, inventory.things)
    rooms = rooms(house, folders, taken, inventory.areas)

    devices = devices(rooms, inventory.things, types(sources), named, taken)
    of_rooms(rooms, devices) ++ devices
  end

  # ---- The rooms

  # The folder of each room that the house has. On some disks, `Loft` and `loft` are two folders, and they are one room.
  defp folders(house, sources, named, things) do
    lines = for %{kind: :room} = source <- sources, into: %{}, do: {source.id, area(source)}
    areas = for %{area: "" <> area} = thing <- things, into: %{}, do: {thing.entity, area}
    there = for source <- sources, uniq: true, do: source.folder

    in_rooms =
      for {path, entities} <- named,
          {location, room} <- [Source.room(path)],
          Word.slug(location) == Word.slug(house) do
        id = Word.slug(location) <> "/" <> Word.slug(room)
        {id, {location <> "/" <> room, for(one <- entities, area = areas[one], do: area)}}
      end

    for {id, parts} <- Enum.group_by(in_rooms, &elem(&1, 0), &elem(&1, 1)) do
      [{path, _things} | _more] = parts

      %{
        id: id,
        path: path,
        name: Path.basename(path),
        file?: is_map_key(lines, id),
        empty?: id not in there,
        area: lines[id],
        things: Enum.flat_map(parts, &elem(&1, 1))
      }
    end
  end

  defp area(source) do
    case Fields.read(:room, source.text) do
      {%{area: {area, _line}}, _wrong} -> area
      _no_such_line -> nil
    end
  end

  # Each area and its room. An area with no folder gets a new one. `ids` has the devices and the activities, because a thing
  # of the whole house and a room cannot have the same id.
  @spec rooms(String.t(), [Areas.folder()], [String.t()], [Inventory.area()]) :: [
          {Inventory.area(), room()}
        ]
  defp rooms(house, folders, ids, areas) do
    found = Areas.folders(folders, areas)

    taken =
      for id <- ids ++ Enum.map(folders, & &1.id), [_house, name] <- [Path.split(id)], do: name

    {rooms, _taken} =
      Enum.map_reduce(areas, taken, fn area, taken ->
        if folder = found[area.id] do
          {{area, folder}, taken}
        else
          name = Areas.new_folder(area, taken)
          id = Word.slug(house) <> "/" <> name
          room = %{id: id, path: "#{house}/#{name}", name: name, file?: false, empty?: true}
          {{area, room}, [name | taken]}
        end
      end)

    rooms
  end

  # A room needs no file of its own when its folder has the name of the area, and something is in it.
  defp of_rooms(rooms, devices) do
    with_a_device = for {:create, path, _text} <- devices, do: Path.dirname(path)

    for {area, room} <- rooms,
        not room.file?,
        Word.slug(room.name) != Word.slug(area.name) or
          (room.empty? and room.path not in with_a_device),
        do: {:create, "#{room.path}/#{room.name}.room", Text.line("area", area.name)}
  end

  # ---- The things

  # Those of a person come first.
  defp types(sources) do
    {%{types: types}, _wrong} = Catalog.read(sources, Standard.sources())
    own = for %{kind: :type, id: id} <- sources, do: id
    Enum.sort_by(for({_id, %Type{} = type} <- types, do: type), &{&1.id not in own, &1.id})
  end

  defp devices(rooms, things, types, named, taken) do
    rooms = Map.new(rooms, fn {area, room} -> {area.id, {area.name, room}} end)

    {files, _taken} =
      things
      |> with_no_file(types, named)
      |> Enum.map_reduce(taken, fn thing, taken ->
        {area, room} = rooms[thing.area]
        type = FirstFile.type(thing, types)
        here = for id <- taken, Path.dirname(id) == room.id, do: Path.basename(id)
        folder = %{area: area, folder: Path.basename(room.id)}
        name = FirstFile.name(thing, type, folder, here)

        beside = for one <- things, one.device != nil and one.device == thing.device, do: one
        text = FirstFile.text(thing, type, beside)
        {{:create, "#{room.path}/#{name}.device", text}, ["#{room.id}/#{name}" | taken]}
      end)

    files
  end

  # The things that get a file. The order is always the same, and so each gets the same name every time.
  defp with_no_file(things, types, named) do
    named = for {_path, entities} <- named, entity <- entities, into: MapSet.new(), do: entity
    there = for thing <- things, thing.entity in named, into: MapSet.new(), do: box(thing)
    fits? = fn thing -> Enum.any?(types, &Type.fits?(&1, thing.integration)) end

    things
    |> Enum.filter(&(FirstFile.one?(&1) and &1.entity not in named and box(&1) not in there))
    |> Enum.sort_by(&{not fits?.(&1), &1.entity})
    |> Enum.uniq_by(&box/1)
    |> Enum.sort_by(& &1.entity)
  end

  # A TV can have several players in Home Assistant, eg one from its maker and one for DLNA. A person sees one TV. But a
  # receiver can have one in another room, for the speakers there.
  defp box(%{device: device, area: area, entity: entity} = thing) do
    if device != nil and Inventory.kind(thing) in ["media_player", "remote"],
      do: {device, area},
      else: entity
  end
end
