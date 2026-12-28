defmodule Orac.House.Plan do
  @moduledoc """
  What a room has, and what each push and each key does there.

  A plan comes from the files of the house, as `Orac.Files` reads them. It has the TVs, the players and the speakers of the
  room, and its activities. `Orac.House.Tiles` says what a push does, and `Orac.House.Controls` what a key does. For the
  lights, the plugs and the groups, `Orac.House.OnOff` says both. A camera (`Orac.House.Camera`) has a tile and nothing more.

  What belongs to the whole house is in a plan of its own, which comes first.

  The files can name a thing that Home Assistant does not have, or not yet. So `all/1` makes the plans from the files alone,
  and `only/3` keeps in a plan only what is there now. `Orac.House.State` asks for that at each look. A plan does not know
  what is on, and no push changes it.
  """

  alias Orac.Files.{Place, Type}
  alias Orac.HomeAssistant
  alias Orac.HomeAssistant.Inventory
  alias Orac.House.{Appliance, Camera, Controls, Key, Keyboard, OnOff, Panel, Tiles}

  @enforce_keys [:id, :name, :place]
  defstruct [
    :id,
    :name,
    :place,
    :level,
    :lights,
    house?: false,
    things: [],
    on_off: [],
    cameras: [],
    rooms: [],
    hubs: [],
    speakers: [],
    answers: [],
    entities: [],
    voice: [],
    silent: [],
    player_keys: [],
    tiles: [],
    activities: [],
    devices: [],
    panel: %Panel{rows: []}
  ]

  @typedoc """
  A room.

  - `place`: what its files say.
  - `house?`: whether it is the whole house.
  - `things`: its TVs, players and speakers, and those of each other room that it needs, eg for the sound.
  - `on_off`: its lights, its plugs and its groups, and those of another room that its activities turn on or off.
  - `cameras`: its cameras.
  - `rooms`: the rooms that its activities turn off. They have no such rooms themselves.
  - `hubs`: the hubs that reach something here.
  - `speakers`: what reports on the speakers among them.
  - `answers`: what answers for the room. One of them is enough. It is empty for a room with no TV, player or speaker.
    Whatever goes on and off answers for itself.
  - `entities`: every entity of Home Assistant that the room needs.
  - `voice`: what says whether a voice device of the room listens, and `silent`: the players that Orac mutes then, as
    `Orac.House.Silence` says.
  - `player_keys`: each key that a player here takes itself, as `Orac.House.Appliance.player_keys/1` says, with that player.
  - `activities`: the keys of each activity, by the id of its tile. The one that says the most about the room comes first.
  - `devices`: the keys of each device, all that goes on and off, and the cameras, in the order for a screen. A thing that
    nobody sees is not here.
  - `lights`: the id of the group with all its lights.
  - `level`: what reports the level of the sound while nothing runs.
  """
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          place: Place.t(),
          house?: boolean(),
          things: [Appliance.t()],
          on_off: [OnOff.t()],
          cameras: [Camera.t()],
          rooms: [t()],
          hubs: [String.t()],
          speakers: [String.t()],
          answers: [String.t()],
          entities: [String.t()],
          voice: [String.t()],
          silent: [String.t()],
          player_keys: [{player :: String.t(), Key.t()}],
          tiles: [Tiles.t()],
          activities: [Controls.t()],
          devices: [Controls.t() | OnOff.t() | Camera.t()],
          lights: String.t() | nil,
          level: String.t() | nil,
          panel: Panel.t()
        }

  @doc """
  The plan of each room of a house, in the order for a screen. The one for the whole house comes first, if anything is in it.
  """
  @spec all(Place.t()) :: [t()]
  def all(house) do
    devices = Enum.flat_map(house.rooms ++ [house], & &1.devices)
    things = for device <- devices, Appliance.one?(device), do: Appliance.new(device)
    on_off = OnOff.all(devices)
    cameras = Camera.all(devices)
    empty? = house.devices == [] and house.activities == []
    places = if empty?, do: house.rooms, else: [house | house.rooms]

    plans =
      for place <- places do
        named = named(place)
        mine = Enum.filter(on_off, &(&1.folder == place.id or &1.id in named))
        cameras = Enum.filter(cameras, &(&1.folder == place.id))
        build(place, used(place, things), mine, cameras, [])
      end

    # A room that turns another one off needs the whole plan of that one.
    for plan <- plans do
      named = named(plan.place)
      rooms = Enum.filter(plans, &(&1.id in named))

      if rooms == [],
        do: plan,
        else: build(plan.place, plan.things, plan.on_off, plan.cameras, rooms)
    end
  end

  @doc """
  The same plans with the voice devices of the house. Orac never mutes the player of one of them, also when that player has a file.
  With `without: Mute` or `ask: Mute` in the file of a speaker, Orac leaves that one alone too.
  """
  @spec with_voice([t()], [Inventory.voice_device()]) :: [t()]
  def with_voice(plans, devices) do
    players = Enum.flat_map(devices, & &1.speakers)

    for %{id: id} = plan <- plans do
      case for(%{room: ^id, satellite: satellite} <- devices, do: satellite) do
        [] -> %{plan | voice: [], silent: []}
        voice -> %{plan | voice: voice, silent: sounds(plan) -- players}
      end
    end
  end

  # What gives the sound of a room, and has a Mute with no question before it. The sound of an activity can come from another room. A
  # thing that a person hides can be a second one for the same television, and with two words for one Mute, the sound could stay on.
  defp sounds(%{id: id, things: things, activities: activities}) do
    of_activities =
      for %{level: "" <> player, uses: %{mute: _key}, asks: asks} <- activities,
          :mute not in asks,
          do: player

    of_things =
      for %{device: %{folder: ^id, show?: true}} = thing <- things,
          %{player: "" <> player, device: %{type: type}} = sound <- [
            Controls.sound(thing, things)
          ],
          is_map_key(Appliance.uses(sound), :mute) and not Type.asks_first?(type, :mute),
          do: player

    Enum.uniq(of_activities ++ of_things)
  end

  @doc """
  What the files have, and Orac does not use yet: things of other types, eg a blind, and the steps of an activity for them.
  """
  @spec not_yet(Place.t()) :: [String.t()]
  def not_yet(house) do
    places = [house | house.rooms]
    devices = Enum.flat_map(places, & &1.devices)
    used = ids(OnOff.all(devices)) ++ ids(Camera.all(devices))

    away =
      for %{id: id} = one <- devices, not Appliance.one?(one), id not in used, do: id

    steps =
      for place <- places,
          activity <- place.activities,
          %{thing: id} <- activity.start ++ activity.stop,
          id in away,
          do: "the step for #{id} in #{activity.id}"

    away ++ steps
  end

  @doc """
  The devices that a person finds on no page, because the panel of their room names other ones and has no line with `...`. One
  that is in a group stands on the page of that group.
  """
  @spec on_no_page([t()]) :: [device_id :: String.t()]
  def on_no_page(plans) do
    shown = tiles_on_a_page(plans)

    in_groups =
      for %{devices: devices} <- plans,
          %OnOff{group?: true} = group <- devices,
          group.id in shown,
          id <- OnOff.on_its_page(group),
          do: id

    for plan <- plans,
        %{id: id} <- plan.devices,
        id != plan.lights,
        id not in shown and id not in in_groups,
        do: id
  end

  @doc "The ids of the tiles that the panels of these rooms have."
  @spec tiles_on_a_page([t()]) :: [String.t()]
  def tiles_on_a_page(plans),
    do: for(plan <- plans, {:tile, id, _word} <- List.flatten(plan.panel.rows), do: id)

  @doc """
  The ids of all that these rooms can have a tile for. An activity that can do nothing has none, and neither has a thing that a
  person hides.
  """
  @spec with_a_tile([t()]) :: [String.t()]
  def with_a_tile(plans), do: Enum.flat_map(plans, &(ids(&1.tiles) ++ ids(&1.devices)))

  # The devices that a room can need: its own, and those of each other room that a line here names, eg for the sound.
  defp used(place, things) do
    remotes = for %{remote: id} <- place.activities, do: id
    in_rooms([place.id | folders(named(place) ++ remotes, things)], things)
  end

  # What the steps of its activities are for. Below `stop:` stands no room.
  defp named(%{activities: activities}) do
    for %{start: start, stop: stop} <- activities,
        %{thing: id} <- start ++ stop,
        uniq: true,
        do: id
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

  A player can take only some of the keys for what plays, eg no Skip. The room does not have the others then.

  Home Assistant can turn some TVs on only with an automation that a person writes. Without that, the activity of such a TV
  would fail. Beside a player, the room does not have it then.
  """
  @spec only(t(), (entity :: String.t() -> boolean()), Appliance.can_take?()) :: t()
  def only(plan, there?, can_take? \\ fn _player, _key -> true end) do
    if Enum.all?(plan.entities, there?) and
         Enum.all?(plan.player_keys, fn {player, key} -> can_take?.(player, key) end) and
         Enum.all?([plan | plan.rooms], fn %{place: place, things: things} ->
           Enum.all?(place.activities, &can_start?(&1, things, can_take?))
         end) do
      plan
    else
      things = for one <- plan.things, one = Appliance.only(one, there?, can_take?), do: one
      on_off = for one <- plan.on_off, one = OnOff.only(one, there?), do: one
      cameras = Enum.filter(plan.cameras, &there?.(&1.entity))
      rooms = Enum.map(plan.rooms, &only(&1, there?, can_take?))
      activities = Enum.filter(plan.place.activities, &can_start?(&1, things, can_take?))
      build(%{plan.place | activities: activities}, things, on_off, cameras, rooms)
    end
  end

  defp can_start?(%{beside_a_player?: true, remote: tv}, things, can_take?),
    do: Enum.any?(things, &(&1.device.id == tv and Appliance.comes_on?(&1, can_take?)))

  defp can_start?(_another, _things, _can_take?), do: true

  @doc "The rooms that a person sees, so without those that a file hides."
  @spec in_sight([t()]) :: [t()]
  def in_sight(plans), do: Enum.filter(plans, & &1.place.show?)

  @doc """
  The plan with no camera, eg for Claude. When its panel names only cameras in a row, that row goes, and only the first one stays, as
  `Orac.House.Panel.room/3` says.
  """
  @spec without_cameras(t()) :: t()
  def without_cameras(plan),
    do: build(plan.place, plan.things, plan.on_off, [], plan.rooms)

  defp build(place, things, on_off, cameras, rooms) do
    here = Enum.filter(things, &(&1.device.folder == place.id))
    tiles = Tiles.all(place, things, on_off, rooms)
    sound = here |> first_with_sound() |> sound(things)
    activities = activities(place, tiles, sound, things)
    devices = devices(place, here, things, on_off ++ cameras)
    panel = Panel.room(place.rows, place.standard, ids(tiles) ++ ids(devices))
    hubs = hubs(place, here)

    %__MODULE__{
      id: place.id,
      name: place.name,
      place: place,
      # Only a house is in no other folder.
      house?: place.folder == "",
      things: things,
      on_off: on_off,
      cameras: cameras,
      rooms: rooms,
      hubs: hubs,
      speakers: for(one <- things, Appliance.is?(one, "speaker"), one.player, do: one.player),
      answers: answers(hubs, here),
      entities:
        Enum.uniq(
          hubs ++
            Enum.flat_map(things, &Appliance.entities/1) ++
            Enum.flat_map(on_off, &OnOff.entities/1) ++
            Enum.map(cameras, & &1.entity) ++
            Enum.flat_map(rooms, & &1.entities)
        ),
      player_keys:
        Enum.uniq(
          for(one <- things, key <- Appliance.player_keys(one), do: {one.player, key}) ++
            Enum.flat_map(rooms, & &1.player_keys)
        ),
      tiles: in_order(tiles, panel),
      activities: activities,
      devices: in_order(devices, panel),
      lights: if(place.lights in ids(devices), do: place.lights),
      level: sound && sound.player,
      panel: panel
    }
  end

  # In the order of the files, which is the one of a standard panel. `others` are not for the picture or the sound of a room.
  defp devices(place, here, things, others) do
    for %{id: id, show?: true} <- place.devices,
        one = Enum.find(here, &(&1.device.id == id)) || Enum.find(others, &(&1.id == id)) do
      if is_struct(one, Appliance),
        do: Controls.of_device(one, place.activities, things),
        else: one
    end
  end

  # The sound of the room while nothing runs.
  defp first_with_sound(here) do
    Enum.find_value(["tv", "speaker"], fn kind -> Enum.find(here, &Appliance.is?(&1, kind)) end)
  end

  defp sound(nil, _things), do: nil
  defp sound(one, things), do: Controls.sound(one, things)

  # Several activities with steps can count as on at the same time, eg one for a TV alone and one for the TV and its player.
  # The one with the most conditions fits best, and then the one that does the least beside that. One that only turns things
  # off never runs, and neither does one for the whole house: each room there has a remote of its own.
  defp activities(%{folder: ""}, _tiles, _sound, _things), do: []

  defp activities(place, tiles, sound, things) do
    for %{runs?: true} = tile <- Enum.sort_by(tiles, &{rank(&1.on), length(&1.parts)}),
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

  @doc "The device with this id. It is not one that goes on and off, as `on_off/2` gives it, and no camera, because that has no key."
  @spec device(t(), String.t()) :: {:ok, Controls.t()} | {:error, :unknown_device}
  def device(plan, id),
    do: find(for(%Controls{} = one <- plan.devices, do: one), id, :unknown_device)

  @doc "The light, the plug or the group with this id, or `nil` when it is none, or when nobody sees it."
  @spec on_off(t(), id :: String.t() | :activity) :: OnOff.t() | nil
  def on_off(plan, id), do: Enum.find(plan.devices, &match?(%OnOff{id: ^id}, &1))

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

  @typedoc """
  The name of a room or of a thing, and whether a person sees that one. With `false`, its file says `show: no`, or that of its room. A
  person can hear or read such a name, eg when the thing does not answer. Claude never gets it.
  """
  @type name :: {String.t(), show? :: boolean()}

  @doc "The name of the device that an action goes to, or `nil` when it is none of the house."
  @spec name_of(t(), HomeAssistant.action()) :: name() | nil
  def name_of(plan, action) do
    Enum.find_value(
      things(plan),
      &if(Appliance.takes?(&1, action), do: {&1.device.name, &1.device.show?})
    ) ||
      Enum.find_value(
        Enum.flat_map([plan | plan.rooms], & &1.on_off),
        &OnOff.name_of(&1, action.entity)
      )
  end

  # Also those of the rooms that a push here turns off.
  defp things(plan), do: Enum.flat_map([plan | plan.rooms], & &1.things)

  @doc "What reports on the device that takes its commands by this remote, or `nil`."
  @spec player(t(), remote :: String.t()) :: String.t() | nil
  def player(plan, remote), do: Enum.find_value(things(plan), &(&1.remote == remote && &1.player))

  @doc "Whether an action is a key or a text for a device that gets one at a time, as `Orac.House.Line` says."
  @spec one_at_a_time?(t(), HomeAssistant.action()) :: boolean()
  def one_at_a_time?(plan, %{service: service, entity: entity} = action) do
    (service == "remote.send_command" or Keyboard.types?(action)) and
      Enum.any?(
        things(plan),
        &(&1.remote == entity and not &1.device.type.keys_at_once?)
      )
  end

  @doc "Whether an action is what a key for a number sends, on any device of the room."
  @spec number?(t(), HomeAssistant.action()) :: boolean()
  def number?(plan, action), do: Enum.any?(things(plan), &Appliance.number?(&1, action))

  @doc "Whether an action is a wake for a player that can sleep on, as `Orac.House.Appliance.wakes/1` says."
  @spec wakes?(t(), HomeAssistant.action()) :: boolean()
  def wakes?(plan, action), do: Enum.any?(plan.tiles, &match?(%{wakes: %{action: ^action}}, &1))
end
