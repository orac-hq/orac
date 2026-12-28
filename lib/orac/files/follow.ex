defmodule Orac.Files.Follow do
  @moduledoc """
  What Orac does in the files of a house by itself, so that they follow Home Assistant.

  - A thing gets a file when it has an area there and no file names it, as `Orac.Files.FirstFile` says. A TV that is there
    twice gets one, as `Orac.Files.SameBox` says.
  - When it gets another area, its file goes to that room. One that a person has put into some other room stays there.
  - Each area is a room. One gets a file of its own when its folder has another name than the area, or when nothing is in it.

  A file counts as soon as it names the thing in any line but a note, also with a mistake. So a thing that a person has placed
  never comes a second time.

  Orac changes and deletes only files that it wrote itself, and that nobody has changed since. It writes the new entity ID of
  a thing and the new name of an area into them, and the better one of a TV that is there twice. One goes away when somebody
  hides, disables or removes its thing in Home Assistant, or removes its area there. It also goes when a person names the
  thing in another file of the room, or when the better one of two has a file already, and nobody misses the other one. And the
  file of a room goes when a person gives its area another folder. What is only missing there costs no file.

  All of this is a list of steps. Nothing here reads or writes the disk.

  When a person has put a file into some other room, Orac and Home Assistant have the thing in two rooms.
  `differences/3` finds these, and a person says which room is right.
  """

  alias Orac.Files

  alias Orac.Files.{
    Areas,
    Catalog,
    Entities,
    Fields,
    FirstFile,
    Folder,
    Memory,
    Mistake,
    SameBox,
    Source,
    Standard,
    Step,
    Text,
    Type,
    Word
  }

  alias Orac.HomeAssistant.Inventory

  # The folder of the house when there is none yet.
  @house "home"

  @typedoc "The room of an area: its id, and its folder as it is on the disk, or as it is going to be."
  @type room :: %{id: String.t(), path: String.t()}

  @typedoc """
  The file of a thing that is in another room in Home Assistant. `room` is the id of the room of the file. `there` is the one
  of the area.
  """
  @type difference :: %{
          path: String.t(),
          id: String.t(),
          room: String.t(),
          there: String.t(),
          area: Inventory.area()
        }

  @typedoc """
  What Home Assistant has to change so that it has some things in a room, as `Orac.HomeAssistant.Registry.move/4` takes it.

  - `things`: what goes there.
  - `others`: everything that has to stay where it is.
  - `area`: the area that is this room, or `nil` when there is none yet.
  """
  @type change :: %{
          things: [Inventory.thing()],
          others: [Inventory.thing()],
          area: Inventory.area() | nil
        }

  @typedoc """
  A thing that no file names. `type` is the one that its file is going to have, or `nil` when only a person can say what the
  thing is. `is` has this type, and those that it builds on. `room` is the room of its area, or `nil` when it is in none.
  """
  @type new_thing :: %{
          thing: Inventory.thing(),
          name: String.t(),
          full_name: String.t(),
          type: String.t() | nil,
          is: [String.t()],
          room: String.t() | nil
        }

  @typedoc "A camera that no file names. `entities` has each picture that it has for a person, and the best one for a file comes first."
  @type new_camera :: %{name: String.t(), entities: [entity :: String.t(), ...]}

  @typedoc "One picture of such a camera, with the id of the room of its area, or `nil` when it is in none."
  @type new_picture :: {Inventory.thing(), room_id :: String.t() | nil}

  # What each part of the plan needs to know. `rooms` has the room of each area, in the order of Home Assistant. `things` has
  # each thing by its entity ID, also by the one that a file still has for it.
  @typep about :: %{
           inventory: Inventory.t(),
           memory: Memory.t(),
           rooms: [{Inventory.area(), room()}],
           things: %{(entity :: String.t()) => Inventory.thing()}
         }

  @doc """
  What Orac does now, one step after the other.

  It is nothing while nobody can read one of the files, because that one can name anything.
  """
  @spec steps(Files.files(), Inventory.t(), Memory.t()) :: [Step.t()]
  def steps(files, inventory, memory \\ %Memory{}) do
    if readable?(files) do
      # A file can go because of the room that it comes to.
      parts = [
        &new_ids/2,
        &better/2,
        &leave/2,
        &move/2,
        &leave/2,
        &write_things/2,
        &write_rooms/2
      ]

      {steps, _files, _about} =
        for part <- parts, reduce: {[], files, about(files, inventory, memory)} do
          {steps, files, about} ->
            more = part.(files, about)
            memory = Enum.reduce(more, about.memory, &Memory.after_step/2)
            {steps ++ more, Enum.reduce(more, files, &Step.files/2), %{about | memory: memory}}
        end

      steps
    else
      []
    end
  end

  @doc """
  What to remember for the next time. `files` are those after the steps, and `done` has each step with its answer.

  A move that did not work comes again the next time. Where nobody lets Orac write, that is true only for a file of its own.
  """
  @spec remember(Files.files(), Inventory.t(), Memory.t(), done :: [{Step.t(), Step.answer()}]) ::
          Memory.t()
  def remember(files, inventory, memory, done) do
    if readable?(files) do
      about = about(files, inventory, memory)
      sources = sources(files)
      there = for {_path, source} <- sources, into: MapSet.new(), do: source.folder
      gone = Map.filter(memory.rooms, fn {_area, room} -> room in there end)

      %Memory{
        own: own(files, memory, done),
        rooms: for({area, room} <- about.rooms, into: gone, do: {area.id, room.id}),
        things: things_of_files(sources, about, done)
      }
    else
      memory
    end
  end

  @doc "Whether somebody can read each of these files. If not, `steps/3` and `remember/4` do nothing."
  @spec readable?(Files.files()) :: boolean()
  def readable?(files),
    do: Enum.all?(files, fn {_path, text} -> is_binary(text) and String.valid?(text) end)

  @doc "Each file in a room whose things are in one other room in Home Assistant."
  @spec differences(Files.files(), Inventory.t(), Memory.t()) :: [difference()]
  def differences(files, inventory, memory) do
    about = about(files, inventory, memory)

    for {path, source} <- sources(files), {area, room} <- [other_room(source, about)] do
      %{path: path, id: source.id, room: source.folder, there: room.id, area: area}
    end
  end

  @doc "The steps that bring one of these files to the room that its things have in Home Assistant, with its panel."
  @spec to_its_area(Files.files(), Inventory.t(), Memory.t(), path :: String.t()) :: [Step.t()]
  def to_its_area(files, inventory, memory, path) do
    about = about(files, inventory, memory)
    moves(files, fn {one, source} -> if one == path, do: other_room(source, about) end)
  end

  @doc "What Home Assistant has to change so that it has the things of one of these files in the room of the file."
  @spec to_its_file(Files.files(), Inventory.t(), Memory.t(), path :: String.t()) :: change()
  def to_its_file(files, inventory, memory, path) do
    about = about(files, inventory, memory)

    {[{_path, %{folder: folder}}] = this_one, others} =
      Enum.split_with(sources(files), fn {one, _source} -> one == path end)

    %{
      things: named(this_one, about),
      others: named(others, about),
      area: area_of(folder, about)
    }
  end

  @doc """
  Each thing that no file names, and that gets one by itself as `Orac.Files.FirstFile` says, eg a lamp or a TV. One in an area
  gets its file with the next `steps/3`. One in no area waits for a person to say where it is.

  As with `steps/3`, it is nothing while nobody can read one of the files.
  """
  @spec new_things(Files.files(), Inventory.t(), Memory.t()) :: [new_thing()]
  def new_things(files, inventory, memory) do
    about = about(files, inventory, memory)

    # Most of the time there is none, and then nobody has to read the types.
    with true <- readable?(files),
         [_ | _] = things <- with_no_file(files, about, &FirstFile.sometime?/1) do
      types = types(files)
      for thing <- one_of_each_box(things, types), do: new_thing(thing, types, about)
    else
      _nobody_knows_or_none -> []
    end
  end

  @doc """
  Each picture of a camera that no file names. Only a person writes the file of a camera, because they decide which one the app shows. So a
  camera waits for that.

  As with `new_things/3`, it is nothing while nobody can read one of the files.
  """
  @spec new_cameras(Files.files(), Inventory.t(), Memory.t()) :: [new_picture()]
  def new_cameras(files, inventory, memory) do
    # Most homes have no camera, and then nobody has to read the files.
    if Enum.any?(inventory.things, &camera?/1),
      do: new_cameras(files, about(files, inventory, memory)),
      else: []
  end

  defp new_cameras(files, about) do
    if readable?(files) do
      named = entities_in(files, about)
      cameras = Enum.filter(about.inventory.things, &camera?/1)
      done = for one <- cameras, one.entity in named, into: MapSet.new(), do: device(one)

      for %{used?: true, name: "" <> _name} = one <- cameras,
          device(one) not in done,
          do: {one, room_id(one, about)}
    else
      []
    end
  end

  defp camera?(thing), do: Inventory.kind(thing) == "camera"
  defp device(%{device: device, entity: entity}), do: device || entity

  defp room_id(%{area: area}, about) do
    with {_area, room} <- there(area, about), do: room.id
  end

  @doc """
  The next of these cameras for this room, or `nil`.

  A camera belongs to the room of its area. One in no area can go into each room, and it comes after those of the room. Many cameras have an
  entity for each of their streams, eg a small and a sharp one. A file with one of them is enough for the whole camera. One
  whose name says no stream comes first, and then the sharp one.

  Its name is the whole one of the device, eg `Loft Door`. Those of the entities say the stream, eg `Low resolution`.
  """
  @spec new_camera(Files.files(), Inventory.t(), Memory.t(), room :: Files.Place.t()) ::
          new_camera() | nil
  def new_camera(files, inventory, memory, room) do
    about = about(files, inventory, memory)
    all = new_cameras(files, about)

    case for(id <- [room.id, nil], {one, ^id} <- all, do: one) do
      [first | _others] = new ->
        # One with no name of its own is the whole camera, and not a stream of it.
        streams = Enum.filter(new, &(device(&1) == device(first)))
        entities = for one <- Enum.sort_by(streams, &{not &1.main?, &1.lesser?}), do: one.entity
        names = [room.name | for({area, %{id: id}} <- about.rooms, id == room.id, do: area.name)]
        %{name: first |> name_of_a_camera(names) |> next_free(room.id, files), entities: entities}

      [] ->
        nil
    end
  end

  # A name with nothing but that of its room says nothing of a camera.
  defp name_of_a_camera(%{device_name: device, name: name}, rooms) do
    name = device || name
    if name |> Word.in_room(rooms) |> Word.slug() == "", do: "Camera", else: name
  end

  # The same name with a number when the room has it already, eg `Camera 2`.
  defp next_free(name, room, files) do
    slug = Word.slug(name)
    free = FirstFile.free(slug, Path.basename(room), names_in(room, Source.taken(files)))
    name <> (free |> String.replace_prefix(slug, "") |> String.replace("-", " "))
  end

  defp new_thing(%{name: name} = thing, types, about) do
    {rooms, room} =
      case there(thing.area, about) do
        {area, room} -> {[area.name], room.id}
        nil -> {[], nil}
      end

    short = Word.in_room(name, rooms)
    type = FirstFile.type(thing, types)

    %{
      thing: thing,
      name: if(short == "", do: name, else: short),
      full_name: Word.in_full(name, short),
      type: type,
      is: FirstFile.is(type, types),
      room: room
    }
  end

  @doc """
  What Home Assistant has to change so that it has these things of `new_things/3` in the room with this id. It is `nil` for a
  room that is not there yet.

  A part of another kind goes along, eg the light of a TV. But of several plugs or lights, each one can be for another room,
  as far as Home Assistant lets it go alone.
  """
  @spec to_room(
          Files.files(),
          Inventory.t(),
          Memory.t(),
          entities :: [String.t()],
          room_id :: String.t() | nil
        ) :: change()
  def to_room(files, inventory, memory, entities, room) do
    about = about(files, inventory, memory)
    new = with_no_file(files, about, &FirstFile.no_room?/1)
    boxes = boxes(entities, about)
    {things, others} = Enum.split_with(new, &(box(&1) in boxes))
    kinds = for thing <- things, do: {thing.device, Inventory.kind(thing)}
    alike = Enum.filter(others, &({&1.device, Inventory.kind(&1)} in kinds))
    %{things: things, others: named(sources(files), about) ++ alike, area: area_of(room, about)}
  end

  @doc """
  The new files for these things of `new_things/3`, when they belong to the whole house and to no room. Home Assistant has
  no area for that.
  """
  @spec for_the_house(Files.files(), Inventory.t(), Memory.t(), entities :: [String.t()]) ::
          [Step.t()]
  def for_the_house(files, inventory, memory, entities) do
    about = about(files, inventory, memory)
    house = house(files)
    rooms = for {_area, room} <- about.rooms, do: room.id
    folders = for {_path, source} <- sources(files), do: source.folder
    things = for thing <- inventory.things, thing.entity in entities, do: thing
    taken = rooms ++ folders ++ Source.taken(files)
    first_files(things, types(files), taken, about, fn _thing -> {%{name: ""}, house} end)
  end

  @doc "The house that Orac runs: its id, and the name of its folder. With no file yet, it is `home`."
  @spec house(Files.files()) :: room()
  def house(files) do
    {sources, _lost, _mistakes} = Source.all(files)
    house_of(sources)
  end

  # Orac runs the first house.
  defp house_of(sources) do
    path = Enum.find_value(sources, @house, &List.first(&1.folders))
    %{id: Word.slug(path), path: path}
  end

  @doc "The room of each area, in the order of Home Assistant. An area with no folder gets a new one."
  @spec rooms(Files.files(), Inventory.t(), Memory.t()) :: [{Inventory.area(), room()}]
  def rooms(files, inventory, memory) do
    {sources, _lost, _mistakes} = Source.all(files)
    house = house_of(sources)
    folders = folders(house, files, sources, inventory.things, memory)
    found = Areas.folders(folders, inventory.areas)

    # A thing of the whole house and a room cannot have the same id.
    names = names_in(house.id, Enum.map(folders, & &1.id) ++ Source.taken(files))

    {rooms, _names} =
      Enum.map_reduce(inventory.areas, names, fn area, names ->
        if folder = found[area.id] do
          {{area, Map.take(folder, [:id, :path])}, names}
        else
          name = Areas.new_folder(area, names)
          {{area, %{id: "#{house.id}/#{name}", path: "#{house.path}/#{name}"}}, [name | names]}
        end
      end)

    rooms
  end

  @doc "The id of the room that a thing is in by its area, or `nil`. No file has to name it, eg for a voice device."
  @spec room_of(Files.files(), Inventory.t(), Memory.t(), entity :: String.t()) ::
          String.t() | nil
  def room_of(files, inventory, memory, entity) do
    with %{area: "" <> area} <- Enum.find(inventory.things, &(&1.entity == entity)),
         about = about(files, inventory, memory),
         {_area, room} <- there(area, about) do
      room.id
    else
      _nobody_knows -> nil
    end
  end

  defp named(sources, about) do
    for {_path, %{kind: :device} = source} <- sources,
        entity <- entities(source),
        thing = about.things[entity],
        do: thing
  end

  # Somebody can have changed a file meanwhile.
  defp own(files, memory, done) do
    %{own: own} =
      for {step, :ok} <- done, reduce: memory, do: (memory -> Memory.after_step(step, memory))

    Map.filter(own, fn {path, mark} -> files[path] != nil and Folder.mark(files[path]) == mark end)
  end

  defp things_of_files(sources, %{memory: memory} = about, done) do
    again = for {{:move, from, _to}, {:error, reason}} <- done, reason != :read_only, do: from
    ids = Map.new(memory.things, fn {id, %{entity: entity}} -> {entity, id} end)

    for {path, %{kind: :device} = source} <- sources, entity <- entities(source), into: %{} do
      thing = about.things[entity] || %{id: ids[entity], area: nil}
      before = memory.things[thing.id]
      area = if path in again, do: before[:area], else: thing.area || before[:area]
      {thing.id, %{entity: entity, area: area}}
    end
    |> Map.delete(nil)
  end

  # ---- What the parts share

  @spec about(Files.files(), Inventory.t(), Memory.t()) :: about()
  defp about(files, inventory, memory) do
    by_id = Map.new(inventory.things, &{&1.id, &1})

    before =
      for {id, %{entity: entity}} <- memory.things,
          thing = by_id[id],
          into: %{},
          do: {entity, thing}

    # An entity ID that is there now means that thing, also when another one had it before.
    now = Map.new(inventory.things, &{&1.entity, &1})

    %{
      inventory: inventory,
      memory: memory,
      rooms: rooms(files, inventory, memory),
      things: Map.merge(before, now)
    }
  end

  # Each file that counts, with its path.
  defp sources(files) do
    {sources, _lost, _mistakes} = Source.all(files)
    for source <- sources, do: {Source.path(source), source}
  end

  # What the line `entity` of a device names.
  defp entities(source) do
    case Fields.read(:device, source.text) do
      {%{entity: entities}, _wrong} -> for {entity, _line} <- entities, do: entity
      _no_such_line -> []
    end
  end

  # The things that a device is for a person. A player can name its remote too, and only the player counts then.
  defp things(source, about) do
    things = for entity <- entities(source), thing = about.things[entity], do: thing
    for thing <- things, Inventory.kind(thing) == Inventory.kind(hd(things)), do: thing
  end

  defp own?({path, source}, about), do: Memory.own?(about.memory, path, source.text)

  # ---- Another entity ID

  defp new_ids(files, about) do
    for {path, %{kind: :device} = source} = file <- sources(files),
        own?(file, about),
        text = Enum.reduce(entities(source), source.text, &new_id(&1, &2, about)),
        text != source.text,
        do: {:change, path, text, Folder.mark(source.text)}
  end

  defp new_id(entity, text, about) do
    case about.things[entity] do
      %{entity: new} -> String.replace(text, ~r/\b#{Regex.escape(entity)}\b/, new)
      nil -> text
    end
  end

  # ---- A TV that is there twice

  # Google Cast can be there before the integration of the maker. Then the file gets the better one, and it keeps its name. So
  # each line that names it still counts.
  defp better(files, about) do
    there = Enum.filter(about.inventory.things, &FirstFile.one?/1)

    found =
      for {path, %{kind: :device} = source} = file <- sources(files),
          own?(file, about),
          thing <- source |> things(about) |> Enum.take(1),
          better = better_one(thing, there, about),
          do: {path, source, thing, better}

    {steps, _files} =
      for {path, source, thing, better} <- found, reduce: {[], files} do
        {steps, files} ->
          mark = Folder.mark(source.text)
          others = files |> Map.delete(path) |> entities_in(about) |> boxes(about)

          step =
            if box(better) in others,
              do: {:delete, path, mark},
              else: {:change, path, first_text(better, types(files), about), mark}

          later = Step.files(step, files)

          if missed?({thing, files}, {better, later}, about),
            do: {steps, files},
            else: {steps ++ [step], later}
      end

    steps
  end

  # Whether a person would miss the old one. They have hidden the better one, or another file needs the old one: with the better one, a
  # line in it is wrong, or a panel loses a key.
  defp missed?({old, files}, {better, later}, about) do
    {seen, keys, wrong} = with_these(files, about)
    {seen_later, keys_later, wrong_later} = with_these(later, about)

    (box(old) in seen and box(better) not in seen_later) or
      keys -- keys_later != [] or wrong_later -- wrong != []
  end

  # What a person sees with these files, the keys that they have named in a panel, and each line that is wrong.
  defp with_these(files, about) do
    {houses, mistakes} = Files.read(files)
    places = for house <- houses, place <- [house | house.rooms], do: place
    devices = Enum.flat_map(places, & &1.devices)

    seen =
      for %{show?: true, entities: entities} <- devices,
          entity <- entities,
          do: now(entity, about)

    keys = keys_in_panels(devices, Enum.flat_map(places, & &1.activities))
    {boxes(seen, about), keys, for(one <- mistakes, do: {Mistake.path(one), one.line})}
  end

  # A panel leaves out a key that its device does not have, and nothing says so. The panel of an activity has the keys of its remote.
  defp keys_in_panels(devices, activities) do
    there = for device <- devices, %{key: key} <- device.type.keys, do: {device.id, key}

    for %{id: id, rows: rows, standard: standard} = thing <- devices ++ activities,
        rows != standard,
        {:key, key, _word} <- List.flatten(rows),
        {Map.get(thing, :remote, id), key} in there,
        do: {id, key}
  end

  defp better_one(%{area: area} = thing, others, about) do
    with {%{name: name}, _room} <- there(area, about), do: SameBox.better(thing, others, name)
  end

  # ---- Files that go away

  defp leave(files, about) do
    sources = sources(files)

    for {path, source} = file <- sources,
        own?(file, about),
        goes?(source, about) or named_beside?(file, sources, about),
        do: {:delete, path, Folder.mark(source.text)}
  end

  defp goes?(%{kind: :device} = source, about) do
    case things(source, about) do
      [] ->
        entities = entities(source)
        gone? = entities -- about.inventory.removed == []
        entities != [] and (gone? or removed?(source.folder, about))

      things ->
        nowhere? = Enum.all?(things, &(&1.area == nil))
        not Enum.any?(things, & &1.used?) or (nowhere? and removed?(source.folder, about))
    end
  end

  # A person can also give an area another folder.
  defp goes?(%{kind: :room, folder: room}, about) do
    there = for {area, _room} <- about.rooms, do: area.id
    removed?(room, about) or was_one_of?(room, there, about)
  end

  defp goes?(_no_file_of_orac, _about), do: false

  # Whether the area of this room is one that a person has removed in Home Assistant.
  defp removed?(room, about), do: was_one_of?(room, about.inventory.removed, about)

  # Whether this room was one of these areas, and is no area now.
  defp was_one_of?(room, areas, about) do
    Enum.any?(areas, &(about.memory.rooms[&1] == room)) and
      not Enum.any?(about.rooms, fn {_area, one} -> one.id == room end)
  end

  # A person can make one device of several lamps, eg a chandelier.
  defp named_beside?({_path, %{kind: :device} = source}, sources, about) do
    others =
      for {_path, %{kind: :device, folder: folder}} = {_, other} = file <- sources,
          folder == source.folder,
          not own?(file, about),
          entity <- entities(other),
          do: entity

    entities(source) != [] and entities(source) -- others == []
  end

  defp named_beside?(_no_device, _sources, _about), do: false

  # ---- Another room

  defp move(files, about), do: moves(files, &new_room(&1, about))

  # `where` gives the area of a file and its room, if the file goes there.
  defp moves(files, where) do
    sources = sources(files)
    panels = for {path, %{kind: :panel, id: id}} <- sources, do: {id, path}

    {moves, _taken} =
      Enum.flat_map_reduce(sources, Source.taken(files), fn {path, source} = file, taken ->
        case where.(file) do
          nil ->
            {[], taken}

          {_area, room} ->
            # A panel that is there with no thing would stop the one of this thing.
            panel = for {id, path} <- panels, id == source.id, do: path
            alone = if panel == [], do: [], else: for({id, _path} <- panels, do: id)
            name = name_in(room, source, alone ++ taken)

            moves =
              for from <- [path | panel],
                  do: {:move, from, "#{room.path}/#{name}#{Path.extname(from)}"}

            {moves, ["#{room.id}/#{Word.slug(name)}" | taken]}
        end
      end)

    moves
  end

  # A file of Orac is always in the room of its thing. That of a person goes there only when the thing got this room in Home
  # Assistant since the last time, and the file is still in the one before.
  defp new_room({_path, source} = file, about) do
    with {%{id: area}, _room} = there <- other_room(source, about),
         things = for(%{area: ^area} = thing <- things(source, about), do: thing),
         true <- own?(file, about) or Enum.any?(things, &came_from?(&1, source.folder, about)) do
      there
    else
      _it_stays -> nil
    end
  end

  # The area that the things of a file are in, and its room, when that is not the one of the file.
  defp other_room(%{kind: :device, folders: [_house, _room]} = source, about) do
    with [area] <- for(%{area: "" <> area} <- things(source, about), uniq: true, do: area),
         {_area, %{id: id}} = there when id != source.folder <- there(area, about) do
      there
    else
      _the_same_or_several -> nil
    end
  end

  defp other_room(_no_device_of_a_room, _about), do: nil

  defp came_from?(thing, folder, about) do
    case about.memory.things[thing.id] do
      %{area: "" <> area} when area != thing.area ->
        folder == about.memory.rooms[area] or match?({_area, %{id: ^folder}}, there(area, about))

      _new_or_in_the_same_area ->
        false
    end
  end

  defp there(area, about), do: Enum.find(about.rooms, fn {%{id: id}, _room} -> id == area end)

  defp area_of(room, about),
    do: Enum.find_value(about.rooms, fn {area, %{id: id}} -> if id == room, do: area end)

  # The file keeps its name, unless there is one with it already.
  defp name_in(room, source, taken) do
    slug = Word.slug(source.name)
    free = FirstFile.free(slug, Path.basename(room.id), names_in(room.id, taken))
    if free == slug, do: source.name, else: free
  end

  # ---- The rooms

  # The folder of each room that the house has. On some disks, `Loft` and `loft` are two folders, and they are one room.
  defp folders(house, files, sources, things, memory) do
    said =
      for %{kind: :room} = source <- sources, into: %{}, do: {source.id, said(source, memory)}

    areas = for %{area: "" <> area} = thing <- things, into: %{}, do: {thing.entity, area}

    in_rooms =
      for {path, text} <- files,
          {location, room} <- [Source.room(path)],
          Word.slug(location) == house.id do
        here = for entity <- Entities.named(text), area = areas[entity], do: area
        {Word.slug(location) <> "/" <> Word.slug(room), {location <> "/" <> room, here}}
      end

    for {id, parts} <- Enum.group_by(in_rooms, &elem(&1, 0), &elem(&1, 1)) do
      [{path, _things} | _more] = parts

      Map.merge(said[id] || %{area: nil, called: nil}, %{
        id: id,
        path: path,
        name: Path.basename(path),
        before: for({area, ^id} <- memory.rooms, do: area),
        things: Enum.flat_map(parts, &elem(&1, 1))
      })
    end
  end

  # The area and the name that a person has written into the file of the room. A line `area` of Orac itself has only the name
  # that the area had at that time.
  defp said(source, memory) do
    if Memory.own?(memory, Source.path(source), source.text) do
      %{area: nil, called: nil}
    else
      {fields, _wrong} = Fields.read(:room, source.text)
      %{area: word(fields, :area), called: word(fields, :name)}
    end
  end

  defp word(%{} = fields, name), do: with({word, _line} <- fields[name], do: word)
  defp word(:lost, _name), do: nil

  # A room needs no file of its own when its folder has the name of the area, and something is in it.
  defp write_rooms(files, about) do
    sources = sources(files)
    there = for {_path, source} <- sources, into: MapSet.new(), do: source.folder
    of_rooms = for {_path, %{kind: :room, id: id}} = file <- sources, into: %{}, do: {id, file}

    for {area, room} <- about.rooms,
        step <- write_room(of_rooms[room.id], area, room, room.id in there, about),
        do: step
  end

  defp write_room(nil, area, room, something?, _about) do
    name = Path.basename(room.path)

    if something? and Word.slug(name) == Word.slug(area.name),
      do: [],
      else: [{:create, "#{room.path}/#{name}.room", Text.line("area", area.name)}]
  end

  defp write_room({path, source} = file, area, _room, _something?, about) do
    text = Text.line("area", area.name)

    if own?(file, about) and text != source.text,
      do: [{:change, path, text, Folder.mark(source.text)}],
      else: []
  end

  # ---- The things

  # Most of the time there is nothing to write. Then nobody has to read the types.
  defp write_things(files, about) do
    case with_no_file(files, about, &FirstFile.one?/1) do
      [] ->
        []

      things ->
        types = types(files)
        there = Map.new(about.rooms, fn {%{id: id}, _room} = there -> {id, there} end)

        things
        |> one_of_each_box(types)
        |> first_files(types, Source.taken(files), about, &there[&1.area])
    end
  end

  # `where` gives the area of a thing and its room. In the place of a room it can also be the house.
  defp first_files(things, types, taken, about, where) do
    {steps, _taken} =
      Enum.map_reduce(things, taken, fn thing, taken ->
        {area, %{id: folder, path: path}} = where.(thing)
        type = FirstFile.type(thing, types)
        room = %{area: area.name, folder: Path.basename(folder)}
        id = "#{folder}/#{FirstFile.name(thing, type, room, names_in(folder, taken))}"
        file = :device |> Source.path(id) |> String.replace_prefix(folder, path)
        {{:create, file <> ".device", first_text(thing, types, about)}, [id | taken]}
      end)

    steps
  end

  defp first_text(thing, types, about) do
    beside = for one <- about.inventory.things, one.device && one.device == thing.device, do: one
    FirstFile.text(thing, types, beside)
  end

  # Those of a person come first.
  defp types(files) do
    {sources, _lost, _mistakes} = Source.all(files)
    {%{types: types}, _wrong} = Catalog.read(sources, Standard.sources())
    own = for %{kind: :type, id: id} <- sources, do: id
    Enum.sort_by(for({_id, %Type{} = type} <- types, do: type), &{&1.id not in own, &1.id})
  end

  # The things of this kind that no file has.
  defp with_no_file(files, about, wanted?) do
    named = entities_in(files, about)
    boxes = boxes(named, about)
    things = about.inventory.things

    # One with a file can still be on its way after a start of Home Assistant.
    there? = &(FirstFile.sometime?(&1) or &1.entity in named)
    there = Enum.filter(things, there?)

    things
    |> Enum.filter(&(wanted?.(&1) and &1.entity not in named and box(&1) not in boxes))
    |> Enum.reject(&(better_one(&1, there, about) || twice?(&1, there, about)))
  end

  defp twice?(%{area: nil} = thing, others, %{inventory: %{areas: areas}}),
    do: SameBox.twice?(thing, others, for(%{name: name} <- areas, do: name))

  defp twice?(_in_an_area, _others, _about), do: false

  # The order is always the same, and so each thing gets the same name every time.
  defp one_of_each_box(things, types) do
    fits? = fn thing -> Enum.any?(types, &Type.fits?(&1, thing.integration)) end

    things
    |> Enum.sort_by(&{not fits?.(&1), &1.entity})
    |> Enum.uniq_by(&box/1)
    |> Enum.sort_by(& &1.entity)
  end

  # The entity ID of each thing that a file names, as Home Assistant has it now.
  defp entities_in(files, about) do
    for {_path, text} <- files,
        entity <- Entities.named(text),
        into: MapSet.new(),
        do: now(entity, about)
  end

  defp now(entity, about), do: (about.things[entity] || %{entity: entity}).entity

  defp boxes(entities, about) do
    for thing <- about.inventory.things,
        thing.entity in entities,
        into: MapSet.new(),
        do: box(thing)
  end

  # A TV can have several players in Home Assistant, eg one from its maker and one for DLNA. A person sees one TV. But a
  # receiver can have one in another room, for the speakers there.
  defp box(%{device: device, area: area, entity: entity} = thing) do
    if device != nil and Inventory.kind(thing) in ["media_player", "remote"],
      do: {device, area},
      else: entity
  end

  # The names that are taken in this room or in this house.
  defp names_in(folder, ids),
    do: for(id <- ids, Path.dirname(id) == folder, do: Path.basename(id))
end
