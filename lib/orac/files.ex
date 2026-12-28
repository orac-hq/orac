defmodule Orac.Files do
  @moduledoc """
  Reads the files of a house.

  A person has a small text file for each thing, eg `home/living-room/lamp.device`. `read/5` takes the text of all of them,
  and gives the houses that they describe, and each mistake with its file, its line and what to write there. It has no side
  effect, and it does not read the disk. So a test can give it any files. `Orac.Files.Folder` reads the disk, and
  `Orac.Files.Server` looks there again and again.

  A mistake costs as little as possible. A wrong line is left out, and the rest of the file counts. A device is lost only when
  a line that it needs is wrong or missing, as `Orac.Files.Fields` says.

  `read/5` begins with what needs nothing else, and ends with what needs all of it: the types, the lines of each file, the
  rooms and the houses, the devices, the activities, and the panels. A lost thing still counts for the lines that name it. So
  one bad file gives one mistake, and not one more in each file that speaks of it.
  """

  alias Orac.Files.{Activity, Areas, Catalog, Device, Entities, Fields, Fix, Index, InputNames}
  alias Orac.Files.{Mistake, Panel, Place, Source, Standard, Type, Word}

  @typedoc "The text of each file by its path, or the reason why nobody can read it."
  @type files :: %{(path :: String.t()) => String.t() | {:error, File.posix()}}

  @doc """
  The houses that these files describe, and every mistake in them, in the order of the files.

  `names` has the entities of Home Assistant, each with its name, and `areas` has its areas, each with its room. With `nil`,
  nobody checks whether an entity or an area is there. `outlets` has the entities that Home Assistant calls an outlet. `inputs`
  has the inputs of the LG TVs, as far as Home Assistant knows them.
  """
  @spec read(
          files(),
          Entities.names(),
          Areas.areas(),
          outlets :: [String.t()],
          InputNames.inputs()
        ) :: {[Place.t()], [Mistake.t()]}
  def read(files, names \\ nil, areas \\ nil, outlets \\ [], inputs \\ %{}) do
    {sources, lost, mistakes} = Source.all(files)
    {catalog, wrong_types} = Catalog.read(sources, Standard.sources(), lost)

    read =
      for(source <- sources, lines?(source), do: {source, Fields.read(source.kind, source.text)}) ++
        for(source <- lost, lines?(source), do: {source, {:lost, []}})

    unreadable = for {source, {_fields, wrong}} <- read, one <- wrong, do: {source, one}

    {rooms, houses} = places(sources, read, areas)

    # A room with only lost files is there for the lines that name it, and for nothing else. Such a file brings no house,
    # because Orac runs the first one.
    {of_lost_files, _no_houses} = places(lost, read, areas)
    there = for %{id: id} <- rooms ++ houses, do: id

    lost_rooms =
      for %{id: id, folder: house} = room <- of_lost_files,
          id not in there and house in there,
          do: room

    wrong_areas =
      for {%{kind: :room, id: id} = source, {%{area: area}, _wrong}} <- read,
          others = for(%{id: other} <- rooms, other != id, do: other),
          one <- Areas.check(area, areas, others),
          do: {source, one}

    known = {names, for({_path, text} <- files, entity <- Entities.named(text), do: entity)}
    {devices, wrong_devices} = devices(read, rooms, catalog, {known, outlets})

    {activities, wrong_activities} =
      activities(read, devices, rooms ++ Enum.map(lost_rooms, &lost/1), known)

    panels = panels(sources, :panel)
    of_activities = panels(sources, :activity_panel)
    {devices, wrong_device_panels} = each(devices, &device_panel(&1, panels, devices, catalog))

    {activities, wrong_activity_panels} =
      each(activities, &activity_panel(&1, of_activities, devices))

    {houses, wrong_place_panels} =
      each(houses, &house(&1, rooms, lost_rooms, devices ++ activities, panels))

    alone =
      alone(panels, devices ++ rooms ++ houses, {:activity, activities}) ++
        alone(of_activities, activities, {:device, devices})

    no_off = no_off(read, houses, devices ++ activities)

    wrong =
      Enum.concat([
        wrong_types,
        unreadable,
        wrong_areas,
        wrong_devices,
        Enum.reject(wrong_activities, &same_line?(&1, no_off)),
        no_off,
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
      each(for({%{kind: :device}, _read} = one <- read, do: one), fn {source, {fields, _wrong}} ->
        of_the_room = Map.get(prefixes, source.folder, [])
        {device, wrong} = Device.new(source, fields, of_the_room, catalog, known)
        device = device |> Device.outlet(outlets) |> hide(source.folder in hidden)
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

    lights = Device.lights(devices, taken(read), catalog)
    {with_own(devices, lights), wrong ++ wrong_names}
  end

  # The ids that files have. While nobody can read a file, the thing that Orac makes by itself with this id counts.
  defp taken(read), do: for({%{readable?: true, id: id}, _read} <- read, do: id)

  # What Orac makes by itself takes the place of a thing whose file nobody can read.
  defp with_own(things, own) do
    ids = for %{id: id} <- own, do: id
    Enum.reject(things, &(&1.id in ids)) ++ own
  end

  defp hide(%Device{} = device, true), do: %{device | show?: false}
  defp hide(device, _in_a_hidden_room?), do: device

  defp lost(%Place{id: id, folder: folder, name: name}),
    do: Index.lost(%{kind: :room, id: id, folder: folder}, name)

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
    there = Areas.of_room(id, area || name, areas) || %{name: area || Word.title(name)}
    {name, _line} = fields[:name] || {there.name, nil}

    %Place{
      id: id,
      folder: folder,
      name: name,
      prefixes: [name, there.name],
      area: area,
      show?: Fields.show?(fields),
      home_assistant: address
    }
  end

  # The activities of the files, then one for each player that needs no file for it. A thing behind a hub does need one,
  # because the hub has the steps. A TV brings one too, but not beside a hub, because it is there for that one. Without a key for
  # on, it could never start. A lost device can be a player or a TV, so it brings a lost one.
  defp activities(read, devices, rooms, known) do
    {found, wrong} =
      each(for({%{kind: :activity}, _read} = one <- read, do: one), fn {source, {fields, _wrong}} ->
        {activity, wrong} = Activity.new(source, fields, devices ++ rooms, known)
        {activity, for(one <- wrong, do: {source, one})}
      end)

    with_a_hub = for %Activity{hub: %{}, folder: folder} <- found, uniq: true, do: folder
    taken = taken(read)

    in_a_room =
      for %{folder: folder} = one <- devices, Enum.any?(rooms, &(&1.id == folder)), do: one

    # The lights of a room can be lost too, and they are no player.
    lost = for %{lost?: true} = one <- in_a_room, one.id != Word.lights(one.folder), do: one
    without_a_hub = for %Device{hub: nil, show?: true} = one <- in_a_room, do: one
    players = Enum.filter(without_a_hub, &Device.is?(&1, "player"))

    by_players =
      for device <- players ++ lost,
          activity = Activity.watch(device),
          activity.id not in taken,
          do: activity

    with_a_player = for %{folder: folder} <- players, uniq: true, do: folder

    by_tvs =
      for device <- without_a_hub -- players,
          Device.is?(device, "tv"),
          Enum.any?(device.type.keys, &(&1.key == :power_on)),
          device.folder not in with_a_hub,
          activity = %{Activity.watch(device) | beside_a_player?: device.folder in with_a_player},
          activity.id not in taken,
          not activity.beside_a_player? or
            (watched_alone?(device) and
               not Enum.any?(found ++ by_players, &stands_for?(&1, activity))),
          do: activity

    {with_own(found, by_players ++ by_tvs), wrong}
  end

  # Whether a TV beside a player brings an activity too. With a remote of its own, a person can watch a channel on it. A Philips TV
  # brings none: as long as it is in the network, Home Assistant says that it can turn it on. Some time after its Off, it cannot.
  defp watched_alone?(tv), do: Device.remote?(tv) and not Device.is?(tv, "philips-tv")

  # Whether a room with this activity needs none for the TV too, because it has the same remote, or the same name for people.
  defp stands_for?(%{folder: folder} = one, %{folder: folder, remote: tv, name: name}),
    do: match?(%{remote: ^tv}, one) or Word.plain(one.name) == Word.plain(name)

  defp stands_for?(_in_another_room, _of_a_tv), do: false

  # The steps of the activities that count on the Off of a room, where that room has none, or another one. In a room with a
  # mistake, a person first reads about that one.
  defp no_off(read, houses, things) do
    rooms = for house <- houses, room <- house.rooms, do: room
    lost = for thing <- things, mistake_in?(thing), do: thing.folder
    whole = Enum.reject(rooms, &(&1.id in lost))
    devices = for %Device{} = device <- things, do: device

    for {%{kind: :activity} = source, {%{} = fields, _wrong}} <- read,
        wrong <-
          rooms_with_no_off(fields[:start], whole, devices ++ rooms, source.folder) ++
            never_ends(fields[:stop], source, whole),
        do: {source, wrong}
  end

  # The Off of a room comes from what its activities start. With a typo in one of these lines, nobody knows yet what that is.
  defp mistake_in?(%Activity{} = activity), do: activity.remote_lost? or activity.step_lost?
  defp mistake_in?(thing), do: match?(%{lost?: true}, thing)

  # What `no_off/3` says of a line is enough: for a step with a room, it also says how to turn the lights there off.
  defp same_line?({source, {line, _said}}, others),
    do: Enum.any?(others, &match?({^source, {^line, _its_said}}, &1))

  defp rooms_with_no_off(steps, whole, things, folder) do
    for {{text, word}, line} <- steps || [],
        Word.off?(word),
        {:ok, %Place{off: nil} = room} <- [Index.find(things, text, folder)],
        room in whole do
      if room.lights do
        path = Index.path(room.lights, folder)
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
    words = Device.words(device, devices)
    device = %{device | standard: Catalog.standard(catalog, device.type)}
    rows(device, panels, words, Type.a(device.type))
  end

  defp device_panel(lost, _panels, _devices, _catalog), do: {lost, []}

  defp activity_panel(%Activity{} = activity, panels, devices) do
    words = Activity.words(activity, for(%Device{} = one <- devices, do: one))
    {activity, wrong} = rows(activity, panels, words, "this activity")
    # Nobody knows the keys of a lost device.
    {activity, if(activity.remote_lost?, do: [], else: wrong)}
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

  # A house with its rooms, and the panel of each. The panel of the house can name a lost room too.
  defp house(house, rooms, lost_rooms, things, panels) do
    things = for one <- things, String.starts_with?(one.id, house.id <> "/"), do: one
    devices = fn folder -> for %Device{folder: ^folder} = one <- things, do: one end
    activities = fn folder -> for %Activity{folder: ^folder} = one <- things, do: one end

    {rooms, wrong_rooms} =
      each(for(room <- rooms, room.folder == house.id, do: room), fn room ->
        room = Place.furnish(room, devices.(room.id), activities.(room.id))
        rows(room, panels, Place.words(room, things), "this room")
      end)

    house = Place.build(house, rooms, devices.(house.id), activities.(house.id))
    lost_rooms = for room <- lost_rooms, room.folder == house.id, do: room
    words = Place.words(%{house | rooms: house.rooms ++ lost_rooms}, things)
    {house, wrong} = rows(house, panels, words, "this house")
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
