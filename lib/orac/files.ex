defmodule Orac.Files do
  @moduledoc """
  Reads the files of a house.

  A person has a small text file for each thing, eg `home/living-room/lamp.device`. `read/2` takes the text of all of them,
  and gives the houses that they describe, and each mistake with its file, its line and what to write there. It has no
  side effect, and it does not read the disk. So a test can give it any files. `Orac.Files.Folder` reads the disk, and
  `Orac.Files.Server` looks there again and again.

  A mistake costs as little as possible. A wrong line is left out, and the rest of the file counts. A device is missing
  only when nobody can read a line that it needs, as `Orac.Files.Fields` says.
  """

  alias Orac.Files.{Activity, Areas, Catalog, Device, Entities, Fields, Fix, Index, InputNames}
  alias Orac.Files.{Mistake, Panel, Place, Source, Standard, Type, Word}

  @typedoc "The text of each file by its path, or the reason why nobody can read it."
  @type files :: %{(path :: String.t()) => String.t() | {:error, File.posix()}}

  @doc """
  The houses that these files describe, and every mistake in them, in the order of the files.

  `names` has the entities of Home Assistant, each with its name, and `areas` has its areas. With `nil`, nobody checks
  whether an entity or an area is there. `outlets` has the entities that Home Assistant calls an outlet. `inputs` has the
  inputs of the LG TVs, as far as Home Assistant knows them.
  """
  @spec read(
          files(),
          Entities.names(),
          Areas.areas(),
          outlets :: [String.t()],
          InputNames.inputs()
        ) :: {[Place.t()], [Mistake.t()]}
  def read(files, names \\ nil, areas \\ nil, outlets \\ [], inputs \\ %{}) do
    {sources, misplaced, mistakes} = Source.all(files)
    {catalog, wrong_types} = Catalog.read(sources, Standard.sources())

    read =
      for(source <- sources, lines?(source), do: {source, Fields.read(source.kind, source.text)}) ++
        for(source <- misplaced, do: {source, {:lost, []}})

    unreadable = for {source, {_fields, wrong}} <- read, one <- wrong, do: {source, one}

    {rooms, houses} = places(sources, read, areas)

    taken =
      for room <- rooms,
          area = Areas.find(room.area || Path.basename(room.id), areas),
          do: area

    wrong_areas =
      for {%{kind: :room} = source, {%{area: area}, _wrong}} <- read,
          one <- Areas.check(area, areas, taken),
          do: {source, one}

    known = {names, for({_path, text} <- files, entity <- Entities.named(text), do: entity)}
    {devices, wrong_devices} = devices(read, rooms, catalog, {known, outlets})
    {activities, wrong_activities} = activities(read, devices, rooms, known)

    panels = panels(sources, :panel)
    of_activities = panels(sources, :activity_panel)
    {devices, wrong_device_panels} = each(devices, &device_panel(&1, panels, devices, catalog))

    {activities, wrong_activity_panels} =
      each(activities, &activity_panel(&1, of_activities, devices))

    {houses, wrong_place_panels} = each(houses, &house(&1, rooms, devices ++ activities, panels))

    alone =
      alone(panels, devices ++ rooms ++ houses, {:activity, activities}) ++
        alone(of_activities, activities, {:device, devices})

    wrong =
      Enum.concat([
        wrong_types,
        unreadable,
        wrong_areas,
        wrong_devices,
        wrong_activities,
        no_off(read, houses, devices ++ activities),
        InputNames.check(read, devices ++ rooms, inputs),
        wrong_device_panels,
        wrong_activity_panels,
        wrong_place_panels,
        alone
      ])

    {houses, mistakes(mistakes ++ Enum.map(wrong, &mistake/1))}
  end

  defp lines?(source), do: source.kind in [:device, :activity, :room, :location]

  defp mistake({source, {line, {text, change}}}),
    do: %{mistake({source, {line, text}}) | fix: Fix.line(source, line, change)}

  defp mistake({source, {line, text}}),
    do: %Mistake{location: source.location, file: source.file, line: line, text: text}

  # What a file misses can stand in a line that nobody can read. So a person first reads about that line.
  defp mistakes(mistakes) do
    with_line = for %{line: line} = one when line != nil <- mistakes, do: {one.location, one.file}

    mistakes
    |> Enum.reject(&(&1.line == nil and {&1.location, &1.file} in with_line))
    |> Enum.sort_by(&{&1.location, &1.file, &1.line})
  end

  # Changes each value, and collects what is wrong.
  defp each(values, change) do
    {values, wrong} = values |> Enum.map(change) |> Enum.unzip()
    {values, Enum.concat(wrong)}
  end

  defp devices(read, rooms, catalog, {known, outlets}) do
    hidden = for %{show?: false, id: id} <- rooms, do: id
    prefixes = Map.new(rooms, &{&1.id, &1.prefixes})

    {found, wrong} =
      each(for({%{kind: :device}, _read} = one <- read, do: one), fn
        {source, {:lost, _wrong}} ->
          {{source, %{}, lost(source)}, []}

        {source, {fields, _wrong}} ->
          of_the_room = Map.get(prefixes, source.folder, [])
          {device, wrong} = Device.new(source, fields, of_the_room, catalog, known)

          device =
            device |> or_lost(source) |> Device.outlet(outlets) |> hide(source.folder in hidden)

          {{source, fields, device}, for(one <- wrong, do: {source, one})}
      end)

    things = for {_source, _fields, thing} <- found, do: thing

    {devices, wrong_names} =
      each(found, fn
        {source, fields, %Device{} = device} ->
          {device, wrong} = Device.join(device, fields, things)
          {device, for(one <- wrong, do: {source, one})}

        {_source, _fields, lost} ->
          {lost, []}
      end)

    taken = for {source, _read} <- read, do: source.id
    lights = Device.lights(for(%Device{} = one <- devices, do: one), taken, catalog)
    {devices ++ lights, wrong ++ wrong_names}
  end

  defp hide(%Device{} = device, true), do: %{device | show?: false}
  defp hide(device, _in_a_hidden_room?), do: device

  # A thing whose own file has a mistake stays here with this mark. So a line that names it is not wrong too, and a person
  # reads about each mistake once.
  defp lost(%{kind: kind, id: id, folder: folder, name: name}),
    do: %{kind: kind, id: id, folder: folder, name: Word.title(name), lost?: true}

  defp or_lost(:lost, source), do: lost(source)
  defp or_lost(thing, _source), do: thing

  # The rooms and the houses, with nothing in them. Each folder is one.
  defp places(sources, read, areas) do
    fields =
      for {%{kind: kind, id: id}, {%{} = fields, _wrong}} <- read,
          kind in [:room, :location],
          into: %{} do
        {id, fields}
      end

    folders = for %{folders: folders, location: "" <> _name} <- sources, uniq: true, do: folders

    rooms =
      for [location, room] <- folders, house = Word.slug(location) do
        place(house <> "/" <> Word.slug(room), house, room, fields, areas)
      end

    houses =
      for [location | _room] <- folders,
          do: place(Word.slug(location), "", location, fields, nil)

    {Enum.uniq_by(rooms, & &1.id), Enum.uniq_by(houses, & &1.id)}
  end

  # A room has the name of its area, as Home Assistant has it now, unless its file has another one.
  defp place(id, folder, name, fields, areas) do
    fields = fields[id] || %{}
    {area, _line} = fields[:area] || {nil, nil}
    {address, _line} = fields[:home_assistant] || {nil, nil}
    there = Areas.find(area || name, areas) || %{name: area || Word.title(name)}
    {name, _line} = fields[:name] || {there.name, nil}
    show? = not match?(%{show: {false, _line}}, fields)

    %Place{
      id: id,
      folder: folder,
      name: name,
      prefixes: [name, there.name],
      area: area,
      show?: show?,
      home_assistant: address
    }
  end

  # The activities of the files, then one for each player that needs no file for it. A thing behind a hub does need one,
  # because the hub has the steps. A TV brings one too, but not beside a player or a hub, because it is there for those.
  # Without a key for on, it could never start.
  defp activities(read, devices, rooms, known) do
    {found, wrong} =
      each(for({%{kind: :activity}, _read} = one <- read, do: one), fn
        {source, {:lost, _wrong}} ->
          {lost(source), []}

        {source, {fields, _wrong}} ->
          {activity, wrong} = Activity.new(source, fields, devices ++ rooms, known)
          {or_lost(activity, source), for(one <- wrong, do: {source, one})}
      end)

    with_a_hub = for %Activity{hub: %{}, folder: folder} <- found, uniq: true, do: folder
    taken = for {source, _read} <- read, do: source.id

    in_a_room =
      for %Device{hub: nil, show?: true, folder: folder} = device <- devices,
          Enum.any?(rooms, &(&1.id == folder)),
          do: device

    players = Enum.filter(in_a_room, &Device.is?(&1, "player"))

    tvs =
      for device <- in_a_room,
          Device.is?(device, "tv"),
          Enum.any?(device.type.keys, &(&1.key == :power_on)),
          device.folder not in with_a_hub,
          not Enum.any?(players, &(&1.folder == device.folder)),
          do: device

    by_themselves =
      for device <- players ++ tvs,
          activity = Activity.watch(device),
          activity.id not in taken,
          do: activity

    {found ++ by_themselves, wrong}
  end

  # The steps of the activities that count on the Off of a room, where that room has none, or another one. In a room with a
  # mistake, a person first reads about that one.
  defp no_off(read, houses, things) do
    rooms = for house <- houses, room <- house.rooms, do: room
    lost = for %{lost?: true, folder: folder} <- things, do: folder
    whole = Enum.reject(rooms, &(&1.id in lost))
    devices = for %Device{} = device <- things, do: device

    for {%{kind: :activity} = source, {%{} = fields, _wrong}} <- read,
        wrong <-
          rooms_with_no_off(fields[:start], whole, devices ++ rooms, source.folder) ++
            never_ends(fields[:stop], source, whole),
        do: {source, wrong}
  end

  defp rooms_with_no_off(steps, whole, things, folder) do
    for {{text, word}, line} <- steps || [],
        Word.plain(word) == "off",
        {:ok, %Place{off: nil} = room} <- [Index.find(things, text, folder)],
        room in whole do
      lights = room.id <> "/lights"

      if Enum.any?(room.devices, &(&1.id == lights)) do
        path = Index.path(lights, folder)
        said = "#{text} has no Off, so name its lights, like this: - #{path}: Off"
        {line, {said, {:word, text, path}}}
      else
        {line, "#{text} has no Off, so take this line out"}
      end
    end
  end

  defp never_ends([{_step, line} | _more], %{id: id}, rooms) do
    for %{activities: activities} = room <- rooms,
        %{id: ^id, stop: [_ | _]} = activity <- activities,
        why <- List.wrap(no_end(activity, room)),
        do: {line, "#{why}, so take out stop: and the steps below it"}
  end

  defp never_ends(_no_steps, _source, _rooms), do: []

  defp no_end(_activity, %{off: nil}), do: "this room has no Off"

  defp no_end(%{hub: nil}, %{activities: activities}) do
    if Enum.any?(activities, & &1.hub), do: "the Off of the hub turns this room off"
  end

  defp no_end(_of_the_hub, _room), do: nil

  # ---- The panels

  defp panels(sources, kind),
    do: for(%{kind: ^kind} = source <- sources, into: %{}, do: {source.id, source})

  defp device_panel(%Device{} = device, panels, devices, catalog) do
    words = Device.words(device, for(%Device{} = one <- devices, do: one))
    device = %{device | standard: Catalog.standard(catalog, device.type)}
    rows(device, panels, words, Type.a(device.type))
  end

  defp device_panel(lost, _panels, _devices, _catalog), do: {lost, []}

  defp activity_panel(%Activity{} = activity, panels, devices) do
    words = Activity.words(activity, for(%Device{} = one <- devices, do: one))
    rows(activity, panels, words, "this activity")
  end

  defp activity_panel(lost, _panels, _devices), do: {lost, []}

  # The thing with the rows of its own panel, or with the standard ones.
  defp rows(thing, panels, words, whose) do
    case panels[thing.id] do
      nil ->
        {%{thing | rows: thing.standard}, []}

      source ->
        {rows, wrong} = source.text |> Panel.read() |> Panel.parts(words, whose)
        {%{thing | rows: rows}, for(one <- wrong, do: {source, one})}
    end
  end

  # A house with its rooms, and the panel of each.
  defp house(house, rooms, things, panels) do
    things = for one <- things, String.starts_with?(one.id, house.id <> "/"), do: one
    devices = fn folder -> for %Device{folder: ^folder} = one <- things, do: one end
    activities = fn folder -> for %Activity{folder: ^folder} = one <- things, do: one end

    {rooms, wrong_rooms} =
      each(for(room <- rooms, room.folder == house.id, do: room), fn room ->
        room = Place.furnish(room, devices.(room.id), activities.(room.id))
        rows(room, panels, Place.words(room, things), "this room")
      end)

    house = Place.build(house, rooms, devices.(house.id), activities.(house.id))
    {house, wrong} = rows(house, panels, Place.words(house, things), "this house")
    {Place.arrange(house, house.rows), wrong_rooms ++ wrong}
  end

  # The panels of something that is not there, and those of a thing of the other kind, which has another folder.
  defp alone(panels, things, {kind, others}) do
    ids = for thing <- things, do: thing.id
    others = for other <- others, do: other.id

    for {id, source} <- panels, id not in ids do
      alike = for other <- ids, Path.dirname(other) == source.folder, do: Path.basename(other)

      said =
        if id in others,
          do: "put this file into the folder #{Source.folder(kind, id)}",
          else: Fix.near("there is no #{source.name} beside this panel", source.name, alike)

      {source, {nil, said}}
    end
  end
end
