defmodule Orac.House.Plan do
  @moduledoc """
  What a room has, and what each push and each key does there.

  A plan comes from the files of the house, as `Orac.Files` reads them. It has the TVs, the players and the speakers of the
  room, and its activities. `Orac.House.Tiles` says what a push does, and `Orac.House.Controls` what a key does.
  """

  alias Orac.Files.{Device, Place}
  alias Orac.HomeAssistant
  alias Orac.House.{Appliance, Controls, Keyboard, Panel, Tiles}

  @enforce_keys [:id, :name, :place]
  defstruct [
    :id,
    :name,
    :place,
    :level,
    things: [],
    hubs: [],
    speakers: [],
    answers: [],
    entities: [],
    tiles: [],
    activities: [],
    devices: [],
    panel: %Panel{rows: []}
  ]

  @typedoc """
  A room.

  - `place`: what its files say.
  - `things`: its devices, and those of each other room that it needs, eg for the sound.
  - `hubs`: the hubs that reach something here.
  - `speakers`: what reports on the speakers among them.
  - `answers`: what answers for the room. One of them is enough. It is empty for a room with nothing in it.
  - `entities`: every entity of Home Assistant that the room needs.
  - `activities`: the keys of each activity, by the id of its tile. The one that says the most about the room comes first.
  - `devices`: the keys of each device.
  - `level`: what reports the level of the sound while nothing runs.
  """
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          place: Place.t(),
          things: [Appliance.t()],
          hubs: [String.t()],
          speakers: [String.t()],
          answers: [String.t()],
          entities: [String.t()],
          tiles: [Tiles.t()],
          activities: [Controls.t()],
          devices: [Controls.t()],
          level: String.t() | nil,
          panel: Panel.t()
        }

  @doc "The plan of each room of a house, in the order for a screen."
  @spec all(Place.t()) :: [t()]
  def all(house) do
    things =
      for place <- house.rooms ++ [house],
          device <- place.devices,
          Appliance.one?(device),
          do: Appliance.new(device)

    Enum.map(house.rooms, &build(&1, used(&1, things)))
  end

  @doc """
  What the files have, and Orac does not use yet: things of other types, eg a lamp, activities for the whole house, and
  the steps of an activity for a room or for such a thing.
  """
  @spec not_yet(Place.t()) :: [String.t()]
  def not_yet(house) do
    others =
      for place <- [house | house.rooms],
          device <- place.devices,
          not Appliance.one?(device) and not Device.is?(device, "group"),
          do: device.id

    of_the_house = for %{id: id} <- house.activities, do: id
    away = others ++ for(room <- house.rooms, do: room.id)

    steps =
      for room <- house.rooms,
          activity <- room.activities,
          %{thing: id} <- activity.start ++ activity.stop,
          id in away,
          do: "the step for #{id} in #{activity.id}"

    others ++ of_the_house ++ steps
  end

  # The devices that a room can need: its own, and those of each other room that a line here names, eg for the sound.
  defp used(place, things) do
    steps = Enum.flat_map(place.activities, &(&1.start ++ &1.stop))
    named = for(%{thing: id} <- steps, do: id) ++ for(%{remote: id} <- place.activities, do: id)
    in_rooms([place.id | folders(named, things)], things)
  end

  defp in_rooms(folders, things) do
    used = Enum.filter(things, &(&1.device.folder in folders))
    named = for %{device: device} <- used, id <- [device.sound, device.seen_by], do: id

    case folders(named, things) -- folders do
      [] -> used
      more -> in_rooms(folders ++ more, things)
    end
  end

  defp folders(ids, things),
    do: for(%{device: %{id: id, folder: folder}} <- things, id in ids, uniq: true, do: folder)

  @doc """
  The plan with only what is there.

  A file can be there before somebody sets up its device in Home Assistant. The room does not have that device then. A
  device behind a hub is always there, because a hub says nothing about its devices.
  """
  @spec only(t(), (entity :: String.t() -> boolean())) :: t()
  def only(plan, there?) do
    if Enum.all?(plan.entities, there?),
      do: plan,
      else: build(plan.place, for(one <- plan.things, one = Appliance.only(one, there?), do: one))
  end

  defp build(place, things) do
    here = Enum.filter(things, &(&1.device.folder == place.id))
    tiles = Tiles.all(place, things)
    sound = here |> first_with_sound() |> sound(things)
    activities = activities(place, tiles, sound, things)
    shown = for %{device: %{show?: true}} = one <- here, do: one
    devices = Enum.map(shown, &Controls.of_device(&1, place.activities, things))
    panel = Panel.room(place.rows, place.standard, ids(tiles) ++ ids(devices))

    hubs = hubs(place, here)

    %__MODULE__{
      id: place.id,
      name: place.name,
      place: place,
      things: things,
      hubs: hubs,
      speakers: for(one <- things, Appliance.is?(one, "speaker"), one.player, do: one.player),
      answers: answers(hubs, here),
      entities: Enum.uniq(hubs ++ Enum.flat_map(things, &Appliance.entities/1)),
      tiles: in_order(tiles, panel),
      activities: activities,
      devices: in_order(devices, panel),
      level: sound && sound.player,
      panel: panel
    }
  end

  # The sound of the room while nothing runs.
  defp first_with_sound(here) do
    Enum.find_value(["tv", "speaker"], fn kind -> Enum.find(here, &Appliance.is?(&1, kind)) end)
  end

  defp sound(nil, _things), do: nil
  defp sound(one, things), do: Controls.sound(one, things)

  # Several activities with steps can count as on at the same time, eg one for a TV alone and one for the TV and its player.
  # The one with the most conditions fits best. One that only turns things off never runs.
  defp activities(place, tiles, sound, things) do
    for %{turns_off?: false} = tile <- Enum.sort_by(tiles, &rank(&1.on)),
        activity = Enum.find(place.activities, &(&1.id == tile.id)) do
      appliance = Enum.find(things, &(&1.device.id == activity.remote))
      Controls.of_activity(activity, appliance, sound, things)
    end
  end

  defp rank({:activity, _of_a_hub}), do: {0, 0}
  defp rank({:all, conditions}), do: {1, -length(conditions)}
  defp rank(nil), do: {2, 0}

  defp hubs(place, here) do
    of_activities = for %{hub: %{entity: hub}} <- place.activities, do: hub
    of_devices = for %{device: %{hub: %{entity: hub}}} <- here, do: hub
    Enum.uniq(of_activities ++ of_devices)
  end

  # A speaker can answer while nothing else in the room does. So it counts only where it is alone.
  defp answers(hubs, here) do
    {speakers, others} = Enum.split_with(here, &Appliance.is?(&1, "speaker"))
    alone = for %{device: %{hub: nil}, player: "" <> player} <- others, do: player

    case hubs ++ alone do
      [] -> for %{player: "" <> player} <- speakers, do: player
      answers -> answers
    end
  end

  # A screen that draws no panel shows the tiles and the devices in the same order.
  defp in_order(things, panel) do
    order = for {:tile, id, _word} <- List.flatten(panel.rows), do: id
    Enum.sort_by(things, fn %{id: id} -> Enum.find_index(order, &(&1 == id)) end)
  end

  defp ids(things), do: Enum.map(things, & &1.id)

  @doc "The tile with this id."
  @spec tile(t(), String.t()) :: {:ok, Tiles.t()} | {:error, :unknown_tile}
  def tile(plan, id), do: find(plan.tiles, id, :unknown_tile)

  @doc "The device with this id."
  @spec device(t(), String.t()) :: {:ok, Controls.t()} | {:error, :unknown_device}
  def device(plan, id), do: find(plan.devices, id, :unknown_device)

  defp find(things, id, unknown) do
    case Enum.find(things, &(&1.id == id)) do
      nil -> {:error, unknown}
      thing -> {:ok, thing}
    end
  end

  @doc "What a key of an activity or of a device does."
  @spec key(Controls.t(), String.t() | atom()) :: {:ok, term()} | {:error, :no_such_key}
  def key(%{uses: uses}, key) do
    case uses do
      %{^key => use} -> {:ok, use}
      _other_keys -> {:error, :no_such_key}
    end
  end

  @doc "The name of the device that an action goes to, or `nil` when it is none of the house."
  @spec name_of(t(), HomeAssistant.action()) :: String.t() | nil
  def name_of(plan, action) do
    Enum.find_value(plan.things, &if(Appliance.takes?(&1, action), do: &1.device.name))
  end

  @doc "What reports on the device that takes its commands by this remote, or `nil`."
  @spec player(t(), remote :: String.t()) :: String.t() | nil
  def player(plan, remote), do: Enum.find_value(plan.things, &(&1.remote == remote && &1.player))

  @doc "Whether an action is a key or a text for a device that gets one at a time, as `Orac.House.Line` says."
  @spec one_at_a_time?(t(), HomeAssistant.action()) :: boolean()
  def one_at_a_time?(plan, %{service: service, entity: entity} = action) do
    (service == "remote.send_command" or Keyboard.types?(action)) and
      Enum.any?(
        plan.things,
        &(&1.remote == entity and not &1.device.type.keys_at_once?)
      )
  end

  @doc "Whether an action is a wake for a player that can sleep on, as `Orac.House.Appliance.wakes/1` says."
  @spec wakes?(t(), HomeAssistant.action()) :: boolean()
  def wakes?(plan, action), do: Enum.any?(plan.tiles, &match?(%{wakes: %{action: ^action}}, &1))
end
