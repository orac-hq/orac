defmodule Orac.Files.Example do
  @moduledoc """
  The text that a new file starts with.

  It names what is there now, and it has no mistake. So a person moves words and takes some out, and types little.

  - The panel of a thing, a room or the house has what a page shows of it now, word by word. Most keys of a TV stay in
    `Inputs` and in `...`, because there are many of them.
  - The panel of a type has what its things have now, if they have no panel of their own.
  - A group has the lamps and the plugs of its room, and one for the whole house has those of all rooms. A push turns all of
    them on. So a thing that asks first is not there, eg a freezer. One that Orac turns off by itself after a time, eg a
    blanket, is there only if there is nothing else.
  - An activity has the first player of the room and its TV, or the TV alone, and the steps that turn them on and off, as Orac
    does it by itself. In a room with a hub, the steps for off are not there, because the hub does the Off. One for the whole
    house turns off what plays in each room, and the lights there.
  """

  alias Orac.Files
  alias Orac.Files.{Activity, Catalog, Device, Panel, Place, Source, Standard, Text, Type}
  alias Orac.House
  alias Orac.House.{Camera, Controls, OnOff, Plan}

  @typedoc """
  What the file is for: the panel of a thing, a room or the house, the panel of a type, or a new group or activity in a room
  or in the house.
  """
  @type what ::
          {:panel, id :: String.t()}
          | {:type_panel, type :: String.t()}
          | {:group, place_id :: String.t()}
          | {:activity, place_id :: String.t()}

  @doc """
  The text for a camera with these entity IDs. A file has one picture, so the others stand below it in notes. Then a person can take
  another one.
  """
  @spec camera([entity :: String.t(), ...]) :: String.t()
  def camera([entity | others]) do
    notes = for other <- others, do: "# " <> Text.line("entity", other)
    Enum.join(["type: camera\n", Text.line("entity", entity) | notes])
  end

  @doc """
  The text, or `nil` when there is nothing for such a file, or when it is there already. A plug has no panel, and a room with
  no TV and no player gets no activity. `house` is what `Orac.Files.read/5` makes of the files.
  """
  @spec text(what(), Files.files(), house :: Place.t()) :: String.t() | nil
  def text(what, files, house) do
    {sources, _lost, _mistakes} = Source.all(files)
    with "" <- new(what, sources, house), do: nil
  end

  defp new({:type_panel, type}, sources, _house) do
    by_orac = Standard.sources()
    {catalog, _wrong} = Catalog.read(sources, by_orac)

    with nil <- panel(sources, :type_panel, type),
         {:ok, type} <- Catalog.type(catalog, type),
         "" <> with_panel <- Catalog.with_panel(catalog, type) do
      panel(sources ++ by_orac, :type_panel, with_panel).text
    else
      _there_already_or_none -> ""
    end
  end

  defp new({:panel, id}, sources, house) do
    places = [house | house.rooms]
    devices = Enum.flat_map(places, & &1.devices)
    activities = Enum.flat_map(places, & &1.activities)
    thing = Enum.find(places ++ devices ++ activities, &(&1.id == id))

    if thing != nil and no_panel?(thing, sources),
      do: thing |> rows(Plan.all(house)) |> Panel.text(words(thing, devices, activities)),
      else: ""
  end

  defp new({:group, id}, _sources, house) do
    here =
      for %{group?: false, named?: true, show?: true} = one <-
            OnOff.all(Enum.flat_map([house | house.rooms], & &1.devices)),
          id in [one.folder, house.id],
          not Enum.any?(one.parts, & &1.asks?),
          do: one

    things = with [] <- Enum.reject(here, & &1.type.off_after), do: here
    if things == [], do: "", else: "type: group\n" <> Text.line("devices", names(things, id))
  end

  defp new({:activity, id}, _sources, %{id: id, rooms: rooms}) do
    steps =
      for %{show?: true} = room <- rooms,
          off <- [room.off && room.id, room.lights],
          off != nil do
        "  - " <> Text.line(String.replace_prefix(off, id <> "/", ""), "Off")
      end

    list("start", steps)
  end

  defp new({:activity, id}, _sources, house) do
    case Enum.find(house.rooms, &(&1.id == id)) do
      nil -> ""
      room -> activity(room, Enum.filter(room.devices, & &1.show?))
    end
  end

  defp panel(sources, kind, id), do: Enum.find(sources, &(&1.kind == kind and &1.id == id))

  # What Orac makes by itself has no file, eg the group with all lights of a room. A panel stands beside the file of its thing.
  defp no_panel?(%Place{id: id}, sources), do: panel(sources, :panel, id) == nil

  defp no_panel?(%kind{id: id}, sources) do
    {thing, panel} =
      if kind == Activity, do: {:activity, :activity_panel}, else: {:device, :panel}

    panel(sources, thing, id) != nil and panel(sources, panel, id) == nil
  end

  # `lamp` for a thing of the room, and `loft/lamp` in a group for the whole house.
  defp names(things, id),
    do: Enum.map_join(things, ", ", &String.replace_prefix(&1.id, id <> "/", ""))

  # ---- The panel of something that is there

  defp words(%Place{} = place, devices, activities), do: Place.words(place, devices ++ activities)
  defp words(%Device{} = device, devices, _activities), do: Device.words(device, devices)
  defp words(%Activity{} = activity, devices, _activities), do: Activity.words(activity, devices)

  defp rows(%Place{} = place, plans) do
    rows =
      case Enum.find(plans, &(&1.id == place.id)) do
        %{panel: %{rows: rows}} when place.show? -> rows
        _nobody_sees_it_or_it_is_empty -> []
      end

    # The panel of the house also says in which order the rooms are. What somebody adds later for the whole house stands on the
    # page Rooms too, with all the others.
    rooms = for %{show?: true, id: id} <- place.rooms, do: [{:room, id}]

    cond do
      rows == [] -> rooms
      place.folder == "" -> [Enum.concat(rows) ++ [:rest] | rooms]
      true -> rows ++ [[:rest]]
    end
  end

  # The standard rows with only what the thing can have. One that is on no page has none, and neither has a camera.
  defp rows(thing, plans) do
    case Enum.find(Enum.flat_map(plans, &(&1.devices ++ &1.activities)), &(&1.id == thing.id)) do
      nil -> []
      %Camera{} -> []
      %OnOff{} = shown -> only(thing.standard, all_parts(shown), [])
      %Controls{panel: %{rows: rows}} -> only(thing.standard, List.flatten(rows), inputs(thing))
    end
  end

  defp all_parts(shown) do
    keys = OnOff.can(shown)

    for(key <- keys, do: {:key, key, nil}) ++
      for(block <- OnOff.blocks(keys), do: {:block, block}) ++
      for id <- OnOff.on_its_page(shown), do: {:tile, id, nil}
  end

  defp inputs(%Device{type: type}), do: Type.inputs(type)
  defp inputs(%Activity{}), do: []

  defp only(rows, there, inputs) do
    keys = for {:key, key, _word} <- there, do: key
    tiles = for {:tile, _id, _word} = tile <- there, do: tile

    there? = fn
      {:key, key, _word} -> key in keys
      {:block, :inputs} -> Enum.any?(inputs, &(&1 in keys))
      part -> part in there
    end

    for row <- rows do
      Enum.flat_map(row, fn
        :rest ->
          tiles ++ [:rest]

        # A thing with no arrows has other parts in this place.
        {:block, :remote} = remote ->
          if there?.(remote),
            do: [remote],
            else: Enum.filter(House.Panel.in_place_of_remote(rows), there?)

        part ->
          Enum.filter([part], there?)
      end)
    end
  end

  # ---- An activity

  defp activity(room, devices) do
    player? = &(Device.is?(&1, "player") and :remote in &1.type.blocks)
    tv? = &(Device.is?(&1, "tv") and word(&1, :power_on) != nil)

    case Enum.find(devices, player?) || Enum.find(devices, tv?) do
      nil -> ""
      one -> activity(room, one, Enum.find(devices, &(&1.id == one.tv)))
    end
  end

  # `one` gets the keys of the remote. `tv` is the one that a player plays on.
  defp activity(room, one, tv) do
    remote =
      if :remote in one.type.blocks, do: Text.line("remote", names([one], room.id)), else: ""

    # The hub of a room does the Off.
    stop =
      if Enum.any?(room.activities, & &1.hub),
        do: [],
        else: for(off <- Place.turned_off([one | List.wrap(tv)], []), do: {off, :power_off})

    start = Activity.known_way(one, tv, one.input)
    remote <> list("start", steps(start)) <> list("stop", steps(stop))
  end

  defp steps(steps) do
    for {device, key} <- steps,
        word = word(device, key),
        do: "  - " <> Text.line(Path.basename(device.id), word)
  end

  defp word(%{type: %{keys: keys}}, key),
    do:
      Enum.find_value(keys, fn %{words: [word | _others]} = one -> if one.key == key, do: word end)

  defp list(_word, []), do: ""
  defp list(word, steps), do: "#{word}:\n#{steps}"
end
