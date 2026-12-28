defmodule Orac.Files.Device do
  @moduledoc """
  A device as its file describes it.

  - `name`: its name in its room, eg `"Light"` for the `"Hall Light"` in the hall.
  - `full_name`: its name for a page that does not show it in its room. What Orac makes by itself has none, eg all lights of a
    room.
  - `type`: what it can do, as `Orac.Files.Type` says, with the lines of its own file on top.
  - `named?`: whether the file says what the thing is. A plug or a switch can wait for that, because nobody but a person
    knows what is in it. Its type is then `switch`.
  - `outlet?`: whether it works all the same, because Home Assistant calls it an outlet. It can be a freezer, so its Off
    asks first, unless its file has `ask: no`.
  - `entities`: what it is in Home Assistant. A group has none, and neither has a thing that only its hub reaches.
  - `hub`: the entity of its hub, and the hub's name for the thing.
  - `sound`: the device that its sound comes from.
  - `tv`: the TV that a player plays on, the first one of its room.
  - `input`: the key that switches that TV to it.
  - `seen_by`: the speaker that shows if this TV is on.
  - `members`: the devices of a group.
  - `show?`: whether a person sees it. One that nobody sees can still have a time after which it goes off.
  - `rows` and `standard`: the rows of its panel, and those of its type, for `Orac.House.Panel.new/3`.

  Another device stands here by its id.

  It is made in two steps, because a line can name a thing of a later file. `new/5` reads one file alone. `join/3` then adds
  what the other files bring: `sound`, `seen_by`, `input`, `members`, and the `tv` of the room, which no line names. Between
  the two, `Orac.Files` hides each thing of a hidden room, so that a group with `all` leaves it out. Only the group with the
  lights of a room has no file (`lights/3`).
  """

  alias Orac.Files.{Catalog, Entities, Fields, Index, Place, Source, Type, Word}
  alias Orac.House.{Key, Panel}

  @enforce_keys [:id, :folder, :name, :type]
  defstruct [
    :id,
    :folder,
    :name,
    :type,
    full_name: nil,
    named?: true,
    outlet?: false,
    entities: [],
    hub: nil,
    sound: nil,
    tv: nil,
    input: nil,
    seen_by: nil,
    members: [],
    show?: true,
    rows: [],
    standard: []
  ]

  @type t :: %__MODULE__{
          id: String.t(),
          folder: String.t(),
          name: String.t(),
          type: Type.t(),
          full_name: String.t() | nil,
          named?: boolean(),
          outlet?: boolean(),
          entities: [String.t()],
          hub: Entities.hub() | nil,
          sound: String.t() | nil,
          tv: String.t() | nil,
          input: Key.t() | String.t() | nil,
          seen_by: String.t() | nil,
          members: [String.t()],
          show?: boolean(),
          rows: [[Panel.draft()]],
          standard: [[Panel.draft()]]
        }

  # The type that has the commands of a hub.
  @hub "harmony"

  @doc "Whether the thing is one of this type. So a `samsung-tv` is a `tv` too."
  @spec is?(t(), String.t()) :: boolean()
  def is?(device, type), do: type in device.type.is

  @doc "Whether it has a remote of its own, as `Orac.House.Panel.remote?/1` says. A `samsung-tv` has one, and a plain `tv` has none."
  @spec remote?(t()) :: boolean()
  def remote?(device), do: Panel.remote?(for %{key: key} <- device.type.keys, do: key)

  @doc """
  The device of one file, with no look at the other files, and what is wrong in it. `prefixes` are
  those of its room, as `Orac.Files.Place` has them, and none for a thing of the whole house.

  In place of the device comes the one of `Orac.Files.Index.lost/2` when a line that it needs is wrong or missing, or nobody
  can read its file.
  """
  @spec new(
          Source.t(),
          Fields.t() | :lost,
          prefixes :: [String.t()],
          Catalog.t(),
          Entities.known()
        ) :: {t() | Index.thing(), [Fields.wrong()]}
  def new(source, :lost, prefixes, _catalog, {names, _named}),
    do: {lost(source, prefixes, names), []}

  def new(source, fields, prefixes, catalog, {names, _named} = known) do
    entities = for {entity, _line} <- fields[:entity] || [], do: entity
    gone = Enum.flat_map(fields[:entity] || [], &Entities.check(&1, known))

    with {:ok, type, named?} <- type(fields, catalog),
         {:ok, hub, no_hub} <- Entities.hub(fields, known),
         :ok <- way(type, entities, hub, fields),
         {:ok, type} <- through(type, hub, entities, fields, catalog),
         way = if(hub, do: :by_hub, else: :command),
         {%Type{} = type, wrong} <- Type.extend(type, fields, way) do
      {name, full_name} = names(source, fields, prefixes, names)

      device = %__MODULE__{
        id: source.id,
        folder: source.folder,
        name: name,
        full_name: full_name,
        type: type,
        named?: named?,
        entities: entities,
        hub: hub,
        show?: Fields.show?(fields)
      }

      no_time = Type.no_time(type, fields[:off_after])
      {device, gone ++ no_hub ++ wrong ++ no_time ++ no_type(fields[:all], catalog)}
    else
      {:error, wrong} -> {lost(source, prefixes, names), List.wrap(wrong)}
      {:lost, wrong} -> {lost(source, prefixes, names), wrong}
    end
  end

  defp lost(source, prefixes, names) do
    fields = Fields.readable(:device, source.text)
    {name, _full_name} = names(source, fields, prefixes, names)
    Index.lost(source, name)
  end

  defp type(%{type: name}, catalog), do: type(name, true, catalog)

  defp type(%{entity: [{"switch." <> _id, line} | _more]}, catalog),
    do: type({"switch", line}, false, catalog)

  defp type(fields, _catalog) do
    type =
      if match?(%{entity: [{"camera." <> _id, _line} | _more]}, fields),
        do: "camera",
        else: "light"

    {:error, {nil, "write what it is, eg type: #{type}"}}
  end

  defp type({name, line}, named?, catalog) do
    case Catalog.type(catalog, name) do
      {:ok, type} -> {:ok, type, named?}
      {:error, text} -> {:error, {line, text}}
    end
  end

  @doc """
  The words that the panel of the device can have. That of a group also has its things, which go by their names or, as in the
  file of the group, by their paths. `devices` are those of the whole house.

  Nobody knows what a lost device is, so it can be in each group. Its words come last, and take none from another thing.
  """
  @spec words(t(), devices :: [Index.thing()]) :: Orac.Files.Panel.parts()
  def words(device, devices) do
    things = Enum.filter(devices, &(&1.id in device.members))
    lost = for %{lost?: true} = one <- devices, is?(device, "group"), do: one

    Place.names(things) ++
      Type.words(device.type) ++
      paths(things, device) ++ Place.names(lost) ++ paths(lost, device)
  end

  defp paths(things, %{folder: folder}),
    do: for(%{id: id} <- things, do: {Index.path(id, folder), {:tile, id, nil}})

  @doc "A device that waits for its type works as an outlet when each entity of it is one of these."
  @spec outlet(t(), outlets :: [String.t()]) :: t()
  def outlet(%__MODULE__{named?: false, entities: entities, type: type} = device, outlets) do
    if entities -- outlets == [],
      do: %{device | outlet?: true, type: %{type | ask: asks_as_outlet(type)}},
      else: device
  end

  def outlet(device, _outlets), do: device

  defp asks_as_outlet(%{never_asks?: true}), do: []
  defp asks_as_outlet(%{ask: ask}), do: Enum.uniq([:power_off | ask])

  defp no_type(nil, _catalog), do: []

  defp no_type(name, catalog) do
    case type(name, true, catalog) do
      {:ok, _type, _named?} -> []
      {:error, wrong} -> [wrong]
    end
  end

  # A thing needs one way to it. The way to a group is its devices.
  defp way(type, entities, hub, fields) do
    case {"group" in type.is, entities != [] or hub != nil} do
      {true, true} ->
        {:error, {nil, "a group names its devices, and no entity and no hub"}}

      {true, false} when not is_map_key(fields, :all) and not is_map_key(fields, :devices) ->
        {:error, {nil, "write what is in the group, eg devices: lamp, christmas-tree"}}

      {true, false} ->
        :ok

      {false, way?} ->
        if "picture" in type.can,
          do: way_to_picture(Type.a(type), fields),
          else: if(way?, do: :ok, else: {:error, {nil, no_entity("light.living_room_lamp")}})
    end
  end

  # Only Home Assistant has the picture of a camera. One with two pictures is two cameras there.
  defp way_to_picture(a_camera, %{hub: {_entity, line}}),
    do: {:error, {line, "#{a_camera} has no hub, so take out hub: and hub name:"}}

  defp way_to_picture(a_camera, %{entity: [_one, {_another, line} | _more]}),
    do: {:error, {line, "#{a_camera} has one entity, so take the others out"}}

  defp way_to_picture(_a_camera, %{entity: [{"camera." <> _id, _line}]}), do: :ok

  defp way_to_picture(_a_camera, %{entity: [{_entity, line}]}),
    do: {:error, {line, "write the entity ID of a camera, eg camera.front_door"}}

  defp way_to_picture(_a_camera, _fields), do: {:error, {nil, no_entity("camera.front_door")}}

  defp no_entity(example), do: "write its entity ID, eg entity: #{example}"

  defp through(type, nil, _entities, _fields, _catalog), do: {:ok, type}

  defp through(type, _hub, entities, %{hub: {_entity, line}}, catalog) do
    with {:ok, hub, _named?} <- type({@hub, line}, true, catalog),
         do: {:ok, Type.through_hub(type, hub, entities != [])}
  end

  # Its name in its room, and all of its name. What a person wrote stays as it is. Home Assistant and a hub often put the
  # name of the room first, and in that room nobody needs it. A thing can also have the name of its room alone.
  defp names(_source, %{name: {name, _line}}, _prefixes, _names), do: {name, name}

  defp names(source, fields, prefixes, names) do
    known = known_name(fields, names)

    name =
      case Word.in_room(known, prefixes) do
        "" -> Word.title(source.name)
        name -> name
      end

    {name, Word.in_full(known, name)}
  end

  # Each bulb of a chandelier has a name of its own, so the name of its file is the better one. The file of a player can name
  # its remote too, and both are one thing.
  defp known_name(fields, names) do
    entities = for {entity, _line} <- fields[:entity] || [], do: entity
    players = Enum.filter(entities, &String.starts_with?(&1, "media_player."))

    case {if(players == [], do: entities, else: players), fields} do
      {[entity], _fields} when is_map_key(names, entity) -> names[entity]
      {_several_or_unknown, %{hub_name: {name, _line}}} -> name
      {_several_or_unknown, _no_hub} -> ""
    end
  end

  @doc "The device with the others that its file names, and what is wrong with these names."
  @spec join(t(), Fields.t(), [Index.thing()]) :: {t(), [Fields.wrong()]}
  def join(device, fields, things) do
    {sound, wrong_sound} = with_volume(fields[:sound], things, device)
    {seen_by, wrong_seen_by} = with_volume(fields[:seen_by], things, device)
    others = Enum.reject(things, &(&1.id == device.id))
    tv = tv(others, device.folder)
    {input, wrong_input} = input(fields[:input], tv)
    {members, wrong_members} = members(is?(device, "group"), fields, things, device)

    device = %{
      device
      | sound: sound,
        tv: plays_on(device, tv),
        seen_by: seen_by,
        input: input,
        members: members
    }

    {device, wrong_sound ++ wrong_seen_by ++ wrong_input ++ wrong_members}
  end

  # A type of a person's own can make a TV that is a player too. That one plays on itself.
  defp plays_on(device, %__MODULE__{id: tv}),
    do: if(is?(device, "player") and not is?(device, "tv"), do: tv)

  defp plays_on(_device, _none_or_nobody_can_read_it), do: nil

  defp with_volume(nil, _things, _device), do: {nil, []}

  defp with_volume({text, line}, things, device) do
    case Index.find(things, text, device.folder) do
      {:ok, %{lost?: true}} ->
        {nil, []}

      {:ok, %{type: %{blocks: blocks}, id: id}} ->
        if(:volume in blocks, do: {id, []}, else: {nil, [{line, "#{text} has no volume"}]})

      {:error, text} ->
        {nil, [{line, text}]}
    end
  end

  @doc """
  The first TV of the room or the house with this id, or `nil`. A lost device can be the TV. So it comes when there is no
  other one.
  """
  @spec tv([Index.thing()], folder :: String.t()) :: Index.thing() | nil
  def tv(things, folder) do
    here = for %{folder: ^folder} = one <- things, do: one

    Enum.find(here, &(is_struct(&1, __MODULE__) and is?(&1, "tv"))) ||
      Enum.find(here, &match?(%{lost?: true, kind: :device}, &1))
  end

  @doc "The key for the input in this line, and what is wrong with it. `tv` is what `tv/2` gives."
  @spec input(Fields.value() | nil, tv :: Index.thing() | nil) ::
          {Key.t() | String.t() | nil, [Fields.wrong()]}
  def input(nil, _tv), do: {nil, []}
  def input(_line, %{lost?: true}), do: {nil, []}
  def input({_word, line}, nil), do: {nil, [{line, "there is no tv in this room"}]}

  def input({word, line}, tv) do
    case Type.input(tv.type, word) do
      {:ok, input} -> {input, []}
      {:error, text} -> {nil, [{line, text}]}
    end
  end

  # Everything of one type, and then the devices by name. A hidden thing is in a group only when the group names it.
  defp members(true, fields, things, device) do
    all =
      for {type, _line} <- List.wrap(fields[:all]),
          %__MODULE__{show?: true} = one <- things,
          in?(one, device.folder) and is?(one, Word.slug(type)) and not is?(one, "group"),
          do: one.id

    {named, wrong} =
      Enum.flat_map_reduce(fields[:devices] || [], [], fn {text, line}, wrong ->
        case Index.find(things, text, device.folder) do
          {:ok, %{lost?: true}} ->
            {[], wrong}

          {:ok, %{type: %{is: is}, id: id}} ->
            if("group" in is,
              do: {[], wrong ++ [{line, "#{text} is a group. Name its devices here"}]},
              else: {[id], wrong}
            )

          {:error, text} ->
            {[], wrong ++ [{line, text}]}
        end
      end)

    {Enum.uniq(all ++ named), wrong}
  end

  defp members(false, fields, _things, _device) do
    lines =
      for {_value, line} <- List.wrap(fields[:all]) ++ (fields[:devices] || []),
          uniq: true,
          do: line

    {[], for(line <- lines, do: {line, "only a group has this line. Write type: group for one"})}
  end

  # With `all`, a group in a room holds things of that room. One of the whole house holds things of all rooms.
  defp in?(one, folder),
    do: one.folder == folder or String.starts_with?(one.folder, folder <> "/")

  @doc """
  For each room, the group with all its lights that a person sees. `taken` has the ids that files have, because a person can
  have a group of their own with this name. Then that one counts.

  A lost device can be the only light of its room. So the group of that room is lost too, and so is each one when a person's
  own type for a group has a mistake.
  """
  @spec lights([Index.thing()], taken :: [String.t()], Catalog.t()) :: [t() | Index.thing()]
  def lights(devices, taken, catalog) do
    type = Catalog.type(catalog, "group")

    for {folder, devices} <- Enum.group_by(devices, & &1.folder),
        folder =~ "/",
        id = Word.lights(folder),
        id not in taken,
        lights = for(%{show?: true} = one <- devices, is?(one, "light"), do: one.id),
        lights != [] or Enum.any?(devices, &match?(%{lost?: true}, &1)) do
      case {lights, type} do
        {[_ | _], {:ok, type}} ->
          %__MODULE__{id: id, folder: folder, name: "Lights", type: type, members: lights}

        _no_light_or_no_type ->
          Index.lost(%{kind: :device, id: id, folder: folder}, "Lights")
      end
    end
  end
end
