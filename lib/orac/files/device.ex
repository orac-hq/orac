defmodule Orac.Files.Device do
  @moduledoc """
  A device as its file describes it.

  - `type`: what it can do, as `Orac.Files.Type` says, with the lines of its own file on top.
  - `named?`: whether the file says what the thing is. A plug or a switch can wait for that, because nobody but a person
    knows what is in it. Its type is then `switch`.
  - `entities`: what it is in Home Assistant. A group has none, and neither has a thing that only its hub reaches.
  - `hub`: the entity of its hub, and the hub's name for the thing.
  - `sound`: the device that its sound comes from.
  - `input`: the key that switches the TV of its room to it.
  - `seen_by`: the speaker that shows if this TV is on.
  - `members`: the devices of a group.
  - `show?`: whether a person sees it. One that nobody sees can still have a time after which it goes off.
  - `rows` and `standard`: the rows of its panel, and those of its type, for `Orac.House.Panel.new/3`.

  Another device stands here by its id.
  """

  alias Orac.Files.{Catalog, Entities, Fields, Index, Source, Type, Word}
  alias Orac.House.{Key, Panel}

  @enforce_keys [:id, :folder, :name, :type]
  defstruct [
    :id,
    :folder,
    :name,
    :type,
    named?: true,
    entities: [],
    hub: nil,
    sound: nil,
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
          named?: boolean(),
          entities: [String.t()],
          hub: Entities.hub() | nil,
          sound: String.t() | nil,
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

  @doc """
  The device of one file, with no look at the other files, and what is wrong in it.

  In place of the device comes `:lost` when a line is wrong that it needs.
  """
  @spec new(Source.t(), Fields.t(), Catalog.t(), Entities.names()) ::
          {t() | :lost, [Fields.wrong()]}
  def new(source, fields, catalog, names) do
    with {:ok, type, named?} <- type(fields, catalog),
         {:ok, entities, gone} <- entities(fields[:entity] || [], names),
         {:ok, hub} <- Entities.hub(fields, names),
         :ok <- way(type, entities, hub, fields),
         {:ok, type} <- through(type, hub, entities, fields, catalog),
         way = if(hub, do: :by_hub, else: :command),
         {%Type{} = type, wrong} <- Type.extend(type, fields, way) do
      device = %__MODULE__{
        id: source.id,
        folder: source.folder,
        name: name(source, fields, hub, names),
        type: type,
        named?: named?,
        entities: entities,
        hub: hub,
        show?: not match?(%{show: {false, _line}}, fields)
      }

      {device, gone ++ wrong ++ no_type(fields[:all], catalog)}
    else
      {:error, wrong} -> {:lost, List.wrap(wrong)}
      {:lost, wrong} -> {:lost, wrong}
    end
  end

  defp type(%{type: name}, catalog), do: type(name, true, catalog)

  defp type(%{entity: [{"switch." <> _id, line} | _more]}, catalog),
    do: type({"switch", line}, false, catalog)

  defp type(_fields, _catalog), do: {:error, {nil, "write what it is, eg type: light"}}

  defp type({name, line}, named?, catalog) do
    case Catalog.type(catalog, name) do
      {:ok, type} -> {:ok, type, named?}
      {:error, text} -> {:error, {line, text}}
    end
  end

  defp no_type(nil, _catalog), do: []

  defp no_type(name, catalog) do
    case type(name, true, catalog) do
      {:ok, _type, _named?} -> []
      {:error, wrong} -> [wrong]
    end
  end

  # One bulb of a chandelier can be away while the others work.
  defp entities(values, names) do
    named = for {entity, _line} <- values, do: entity

    checked =
      for {entity, _line} = value <- values, do: {entity, Entities.check(value, names, named)}

    gone = for {_entity, {:error, wrong}} <- checked, do: wrong
    there = for {entity, :ok} <- checked, do: entity
    if there == [] and gone != [], do: {:error, gone}, else: {:ok, there, gone}
  end

  # A thing needs one way to it. The way to a group is its devices.
  defp way(type, entities, hub, fields) do
    case {"group" in type.is, entities != [] or hub != nil} do
      {true, true} ->
        {:error, {nil, "a group names its devices, and no entity and no hub"}}

      {true, false} when not is_map_key(fields, :all) and not is_map_key(fields, :devices) ->
        {:error, {nil, "write what is in the group, eg devices: lamp, christmas-tree"}}

      {false, false} ->
        {:error, {nil, "write its entity ID, eg entity: light.living_room_lamp"}}

      _one_way ->
        :ok
    end
  end

  defp through(type, nil, _entities, _fields, _catalog), do: {:ok, type}

  defp through(type, _hub, entities, %{hub: {_entity, line}}, catalog) do
    with {:ok, hub, _named?} <- type({@hub, line}, true, catalog),
         do: {:ok, Type.through_hub(type, hub, entities != [])}
  end

  # Each bulb of a chandelier has a name of its own, so the name of its file is the better one.
  defp name(_source, %{name: {name, _line}}, _hub, _names), do: name

  defp name(_source, %{entity: [{entity, _line}]}, _hub, names) when is_map_key(names, entity),
    do: names[entity]

  defp name(_source, _fields, %{name: name}, _names), do: name
  defp name(source, _fields, nil, _names), do: Word.title(source.name)

  @doc "The device with the others that its file names, and what is wrong with these names."
  @spec join(t(), Fields.t(), [Index.thing()]) :: {t(), [Fields.wrong()]}
  def join(device, fields, things) do
    {sound, wrong_sound} = with_volume(fields[:sound], things, device)
    {seen_by, wrong_seen_by} = with_volume(fields[:seen_by], things, device)
    {input, wrong_input} = input(fields[:input], things, device)
    {members, wrong_members} = members(is?(device, "group"), fields, things, device)
    device = %{device | sound: sound, seen_by: seen_by, input: input, members: members}
    {device, wrong_sound ++ wrong_seen_by ++ wrong_input ++ wrong_members}
  end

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

  defp input(nil, _things, _device), do: {nil, []}

  defp input({word, line}, things, device) do
    tv =
      Enum.find(
        things,
        &(is_struct(&1, __MODULE__) and &1.folder == device.folder and &1.id != device.id and
            is?(&1, "tv"))
      )

    case tv && Type.input(tv.type, word) do
      {:ok, input} -> {input, []}
      {:error, text} -> {nil, [{line, text}]}
      nil -> {nil, [{line, "there is no tv in this room"}]}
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

  # A group in a room holds things of that room. One of the whole house holds things of all rooms.
  defp in?(one, folder),
    do: one.folder == folder or String.starts_with?(one.folder, folder <> "/")

  @doc """
  The group with all the lights of each room. `taken` has the ids that files have, because a person can have a group of
  their own with this name. Then that one counts.
  """
  @spec lights([t()], taken :: [String.t()], Catalog.t()) :: [t()]
  def lights(devices, taken, catalog) do
    lights = for %{show?: true} = one <- devices, is?(one, "light"), do: one

    with {:ok, group} <- Catalog.type(catalog, "group") do
      for {folder, lights} <- Enum.group_by(lights, & &1.folder),
          folder =~ "/",
          id = folder <> "/lights",
          id not in taken do
        %__MODULE__{
          id: id,
          folder: folder,
          name: "Lights",
          type: group,
          members: Enum.map(lights, & &1.id)
        }
      end
    else
      {:error, _own_mistake} -> []
    end
  end
end
