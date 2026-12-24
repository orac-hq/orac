defmodule Orac.House.Plan do
  @moduledoc """
  What a room has, and what each push and each key does there.

  A plan comes from two places. `priv/harmony.json` holds what the Harmony Hubs say: the activities,
  the devices, and the device and the command behind each key. The list of rooms in
  `config/config.exs` ties a hub to its room and to its names in Home Assistant, gives a device a
  plain name, and can add tiles that no hub knows.

  A room with no hub has no activities of its own, so the app makes them: one for each player of the
  room, eg `Watch Roku`, and one push to turn the room off. `Orac.House.Appliance` says how.
  """

  alias Orac.{Harmony, HomeAssistant, House.Appliance, House.Key, House.Keyboard}

  @enforce_keys [:id, :name]
  defstruct [
    :id,
    :name,
    :remote,
    :speaker,
    entities: [],
    tiles: [],
    keys: %{},
    keyboards: %{},
    devices: [],
    appliances: [],
    one_at_a_time: []
  ]

  @typedoc """
  An activity of a hub, or the one that turns its room off. A push on it is one action. While the hub
  does that already, a push sends `power` instead: the key for on, or for off, of the television.
  `before` has the key that goes out some seconds before that action, by the activity that runs.
  `afterwards` goes out some seconds after the hub is done with a push. `television` is for a television
  that missed the keys of the hub. `connect` has a step for each device that takes keys of the activity by a
  remote of its own.
  """
  @type activity_tile :: %{
          id: String.t(),
          name: String.t(),
          entity: String.t(),
          on: {:activity, String.t()},
          action: HomeAssistant.action(),
          before: %{optional(activity :: String.t()) => HomeAssistant.action()},
          power: [HomeAssistant.action()],
          afterwards: [HomeAssistant.action()],
          television: television() | nil,
          connect: [Appliance.step()]
        }

  @typedoc """
  What turns on the television of an activity when it missed the keys of the hub: its key for on, and the key
  for the input of the activity, if there is one. `left` is how many times the app sends the key for on by itself.
  `speaker` turns to the television as soon as that comes on. Nothing else shows it. So a room has this only
  if the list of rooms says that its speaker does that.

  `toggle` is the one key for on and off, for a television that can sleep through its key for on. It is `nil` if the
  list of rooms does not say that. It is `nil` too in a push after which that key must not go out.
  """
  @type television :: %{
          speaker: String.t(),
          on: HomeAssistant.action(),
          input: [HomeAssistant.action()],
          left: integer(),
          toggle: HomeAssistant.action() | nil
        }

  @typedoc "A tile that no hub knows. A push on it is one action, for the entity behind it."
  @type other_tile :: %{
          id: String.t(),
          name: String.t(),
          entity: String.t(),
          on: {:state, String.t()} | nil,
          action: HomeAssistant.action()
        }

  @typedoc """
  A tile of a room with no hub. A push on it has `steps`, and the whole room answers it, so `entity` is
  the id of the room. `again` has the states of the tile in which a push sends the steps once more,
  each with the conditions for that. `wakes` has the wakes that can follow, for a player that sleeps on.
  """
  @type step_tile :: %{
          id: String.t(),
          name: String.t(),
          entity: String.t(),
          on: {:all, [Appliance.condition()]},
          steps: [Appliance.step()],
          again: %{optional(:changing | :on) => [Appliance.condition()]},
          wakes: Appliance.wakes() | nil
        }

  @typedoc """
  A tile. `on` says when it is on: while that activity runs, while the entity has that state, while
  all of those conditions hold, or `nil` for a tile that has no state.
  """
  @type tile :: activity_tile() | other_tile() | step_tile()

  @typedoc """
  What a key does. It is an action for the hub, or it depends on the moment:

  - `:speaker`, for the volume and the mute. They go straight to the speaker, and what they send
    depends on the level that it has.
  - `:play_or_pause`, for the one key that takes turns between `:play` and `:pause`.
  - `{:direct, action, otherwise}`, for a device that has a remote of its own in Home Assistant. The
    action goes there while that remote is on, which means that it is connected.
  - `{:if, condition, action}`, for a room with no hub. The key works while the condition holds.
  - `{:push, tile}`, for the key for on of a player there. It does what the tile with that id does.
  """
  @type key_use ::
          HomeAssistant.action()
          | :speaker
          | :play_or_pause
          | {:direct, HomeAssistant.action(), key_use()}
          | {:if, Appliance.condition(), HomeAssistant.action()}
          | {:push, tile :: String.t()}

  @type keys :: %{Key.t() => key_use()}

  @typedoc """
  A device of the room, and what each of its keys does. `asleep` is what its report says while it is off, or
  `nil` for a device behind a hub, because a hub does not report on its devices.
  """
  @type device :: %{
          id: String.t(),
          name: String.t(),
          keys: keys(),
          asleep: Appliance.condition() | nil
        }

  @typedoc """
  A room. `remote` is the one of its hub, or `nil` for a room with no hub, which has `appliances`.
  `speaker` reports the level of the sound. `keys` has the keys of each activity, by its name. `keyboards` has how a
  text goes to an activity, by its name, for those whose device takes one. `one_at_a_time` has the remotes that get
  one key at a time.
  """
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          remote: String.t() | nil,
          speaker: String.t() | nil,
          entities: [String.t()],
          tiles: [tile()],
          keys: %{String.t() => keys()},
          keyboards: %{String.t() => Keyboard.t()},
          devices: [device()],
          appliances: [Appliance.t()],
          one_at_a_time: [String.t()]
        }

  # What a hub calls each type of device, in the order that a screen lists them.
  @types ["Television", "PVR", "MediaPlayer", "AppleTV"]

  # The hubs list each Sonos player as an amplifier, also one of another room.
  @speaker_type "Amplifier"

  @speaker_keys Key.sound()

  # How many times a television gets its key for on by itself, at most, when it missed the keys of the hub.
  @times_on 2

  # How long a hub holds each key, in seconds. It is longer than the slowest answer of a hub on the Wi-Fi,
  # so the press and the release reach the hub one after the other.
  @hub_hold 0.2

  @doc "Builds the plan of each room, from the file about the hubs and the list of rooms."
  @spec load!(Path.t(), [keyword()]) :: [t()]
  def load!(path, rooms) do
    %{"hubs" => hubs} = path |> File.read!() |> Jason.decode!()
    hubs = Map.new(hubs, &{&1["name"], &1})
    Enum.map(rooms, &build(&1, &1[:hub] && Map.fetch!(hubs, &1[:hub])))
  end

  @doc "Builds the plan of one room, from its hub, or from its own devices if it has no hub."
  @spec build(keyword(), map() | nil) :: t()
  def build(room, nil) do
    with_appliances(
      %__MODULE__{id: slug(room[:name]), name: room[:name]},
      room |> Keyword.get(:devices, []) |> Enum.map(&Appliance.new/1)
    )
  end

  def build(room, hub) do
    tiles =
      Enum.map(hub["activities"], &activity_tile(&1, hub, room)) ++
        [off_tile(hub, room)] ++ Enum.map(room[:tiles] || [], &other_tile/1)

    direct = Map.values(room[:direct] || %{})
    keyboards = keyboards(hub, room)

    %__MODULE__{
      id: slug(room[:name]),
      name: room[:name],
      remote: room[:remote],
      speaker: room[:speaker],
      entities:
        Enum.uniq(
          [room[:remote], room[:speaker]] ++
            direct ++ Enum.map(tiles, & &1.entity) ++ sensors(keyboards)
        ),
      tiles: tiles,
      keys: Map.new(hub["activities"], &{&1["name"], activity_keys(&1, room)}),
      keyboards: keyboards,
      devices: devices(hub, room),
      one_at_a_time: direct
    }
  end

  @doc """
  The plan with only what is there, for a room with no hub.

  Such a room can be in the list of rooms before somebody sets up its devices in Home Assistant. It
  has no tiles and no devices then. When some of them are there, it has what those can do.
  """
  @spec only(t(), (entity :: String.t() -> boolean())) :: t()
  def only(%{remote: nil} = plan, there?),
    do: with_appliances(plan, Enum.filter(plan.appliances, &there?.(&1.player)))

  def only(plan, _there?), do: plan

  @doc "The tile with this id."
  @spec tile(t(), String.t()) :: {:ok, tile()} | {:error, :unknown_tile}
  def tile(plan, id) do
    case Enum.find(plan.tiles, &(&1.id == id)) do
      nil -> {:error, :unknown_tile}
      tile -> {:ok, tile}
    end
  end

  @doc "The device with this id."
  @spec device(t(), String.t()) :: {:ok, device()} | {:error, :unknown_device}
  def device(plan, id) do
    case Enum.find(plan.devices, &(&1.id == id)) do
      nil -> {:error, :unknown_device}
      device -> {:ok, device}
    end
  end

  @doc "The name of the device that an action goes to, or `nil` when it is none of this room."
  @spec name_of(t(), HomeAssistant.action()) :: String.t() | nil
  def name_of(plan, action) do
    device = Enum.find(plan.devices, &goes_to?(&1, plan, action))
    device && device.name
  end

  @doc "How a text goes to this activity, if its device takes one."
  @spec keyboard(t(), activity :: String.t()) :: {:ok, Keyboard.t()} | {:error, :no_such_key}
  def keyboard(plan, activity) do
    case plan.keyboards do
      %{^activity => keyboard} -> {:ok, keyboard}
      _other_activities -> {:error, :no_such_key}
    end
  end

  @doc "Whether an action is a key or a text for a device that gets one at a time, as `Orac.House.Line` says."
  @spec one_at_a_time?(t(), HomeAssistant.action()) :: boolean()
  def one_at_a_time?(plan, %{service: service, entity: entity} = action) do
    entity in plan.one_at_a_time and
      (service == "remote.send_command" or Keyboard.types?(action))
  end

  @doc "Whether an action is a wake for a player that can sleep on, as `Orac.House.Appliance.wakes/1` says."
  @spec wakes?(t(), HomeAssistant.action()) :: boolean()
  def wakes?(plan, action), do: Enum.any?(plan.tiles, &match?(%{wakes: %{action: ^action}}, &1))

  @doc "What a key does, among the keys of an activity or of a device."
  @spec key(keys(), Key.t()) :: {:ok, key_use()} | {:error, :no_such_key}
  def key(keys, key) do
    case keys do
      %{^key => use} -> {:ok, use}
      _other_keys -> {:error, :no_such_key}
    end
  end

  # In a room with a hub, every device has the keys of the speaker. Only the speaker itself has no other.
  defp goes_to?(%{keys: keys}, plan, action) do
    if keys == speaker_keys(),
      do: action.entity == plan.speaker,
      else: Enum.any?(keys, fn {_key, use} -> sends_there?(use, action) end)
  end

  defp sends_there?({:direct, direct, by_the_hub}, action),
    do: sends_there?(direct, action) or sends_there?(by_the_hub, action)

  defp sends_there?({:if, _condition, use}, action), do: sends_there?(use, action)

  # A hub has several devices behind it, and the action names one.
  defp sends_there?(%{entity: entity, data: data}, action),
    do: {entity, data[:device]} == {action.entity, action.data[:device]}

  defp sends_there?(_speaker_or_a_turn_or_a_push, _action), do: false

  defp activity_tile(%{"name" => name} = activity, hub, room) do
    %{
      id: slug(name),
      name: name,
      entity: room[:remote],
      on: {:activity, name},
      action: action("remote.turn_on", room[:remote], %{activity: name}),
      before: %{},
      power: power("PowerOn", [activity], hub, room),
      afterwards: [],
      television: television(activity, hub, room),
      connect: connect(activity, room)
    }
  end

  defp connect(activity, room),
    do: for({_device, remote} <- direct_devices(activity, room), do: Appliance.connect(remote))

  # The devices with keys of the activity that have a remote of their own.
  defp direct_devices(activity, room) do
    devices = for {_key, %{"device" => device}} <- activity["keys"], uniq: true, do: device
    for {device, remote} <- room[:direct] || %{}, device in devices, do: {device, remote}
  end

  # A hub sends no text, so only a device with a remote of its own takes one.
  defp keyboards(hub, room) do
    for %{"name" => name} = activity <- hub["activities"],
        {device, remote} <- direct_devices(activity, room),
        into: %{},
        do: {name, Keyboard.apple_tv(room[:names][device] || device, remote)}
  end

  defp sensors(keyboards),
    do: for({_activity, %{sensor: sensor}} <- keyboards, sensor != nil, do: sensor)

  # When a television went off by itself, the hub's own "off" turns it on: the hub sends the one key for on
  # and off first, and the key for off comes while the television still starts. So that key goes out again.
  defp off_tile(hub, room) do
    off = power("PowerOff", hub["activities"], hub, room)

    %{
      id: "off",
      name: "Off",
      entity: room[:remote],
      on: {:activity, Harmony.power_off()},
      action: action("remote.turn_off", room[:remote], %{}),
      before: before_off(hub, room),
      power: off,
      afterwards: off,
      television: nil,
      connect: []
    }
  end

  # The key goes through the hub, also for a device with a remote of its own.
  defp before_off(hub, room) do
    activities = Map.new(hub["activities"], &{&1["name"], &1["keys"]})
    by_the_hub = Keyword.delete(room, :direct)

    Map.new(room[:before_off] || %{}, fn {activity, key} ->
      keys = activities |> Map.fetch!(activity) |> hub_keys([key], by_the_hub)
      {activity, Map.fetch!(keys, key)}
    end)
  end

  # A hub does not see a person who turns the television off or on with another remote. So a push on
  # what the hub does already sends this key to the television of those activities. That changes
  # nothing if the television agrees with the hub. One with a single key for on and off never gets it.
  defp power(key, activities, hub, room) do
    televisions = Enum.map(activities, & &1["television"])

    for %{"name" => name, "keys" => %{"PowerOn" => _, "PowerOff" => _} = keys} <- hub["devices"],
        name in televisions,
        do: hub_command(room, name, Map.fetch!(keys, key)["command"])
  end

  defp television(activity, hub, room) do
    case room[:speaker_follows_television] && power("PowerOn", [activity], hub, room) do
      [on] ->
        %{
          speaker: room[:speaker],
          on: on,
          input: input(activity, hub, room),
          left: @times_on,
          toggle: toggle(activity, hub, room)
        }

      _nothing_shows_it_or_no_key_for_on ->
        nil
    end
  end

  # This key can turn the television off. So only a room whose setting names it has it.
  defp toggle(activity, hub, room) do
    if room[:wakes_by_toggle] do
      [toggle] = power("PowerToggle", [activity], hub, room)
      toggle
    end
  end

  defp input(%{"television" => name, "input" => key}, hub, room) when key != nil do
    for %{"name" => ^name, "keys" => %{^key => %{"command" => command}}} <- hub["devices"],
        do: hub_command(room, name, command)
  end

  defp input(_activity, _hub, _room), do: []

  defp other_tile(tile) do
    %{
      id: slug(tile[:name]),
      name: tile[:name],
      entity: tile[:entity],
      on: tile[:on] && {:state, tile[:on]},
      action: action(tile[:push], tile[:entity], %{})
    }
  end

  # In an activity, the volume goes to the speaker of the room.
  defp activity_keys(activity, room) do
    activity["keys"]
    |> hub_keys(Key.remote(), room)
    |> Map.new(fn
      {key, _by_the_hub} when key in @speaker_keys -> {key, :speaker}
      another_key -> another_key
    end)
  end

  # None of the speakers comes from the hub. The app talks to the speaker of the room itself, because
  # it sends exact levels. Every other device has the volume of that speaker too: nobody hears the sound of
  # the television itself.
  defp devices(hub, room) do
    others = Enum.reject(hub["devices"], &(&1["type"] == @speaker_type))

    speaker = %{
      id: "speaker",
      name: "Speaker",
      keys: speaker_keys(),
      asleep: nil
    }

    Enum.map(Enum.sort_by(others, &place(&1["type"])), &hub_device(&1, room)) ++ [speaker]
  end

  defp place(type), do: Enum.find_index(@types, &(&1 == type)) || length(@types)

  defp hub_device(%{"name" => name} = device, room) do
    name = room[:names][name] || name

    %{
      id: slug(name),
      name: name,
      keys:
        device["keys"] |> hub_keys(Key.all(), room) |> plain_power() |> Map.merge(speaker_keys()),
      asleep: nil
    }
  end

  defp speaker_keys, do: Map.new(@speaker_keys, &{&1, :speaker})

  # With a key for on and a key for off, a person knows what a press does. The third key, which does
  # one or the other, then only adds a doubt.
  defp plain_power(%{power_on: _on, power_off: _off} = keys), do: Map.delete(keys, :power)
  defp plain_power(keys), do: keys

  defp hub_keys(by_name, keys, room) do
    add_play_pause(
      for key <- keys,
          command = Enum.find_value(Key.hub_names(key), &by_name[&1]),
          into: %{},
          do: {key, key_use(key, command, room)}
    )
  end

  defp add_play_pause(%{play: {:direct, %{entity: remote}, _hub}, pause: _pause} = keys),
    do: Map.put(keys, :play_pause, direct(:play_pause, remote, :play_or_pause))

  defp add_play_pause(%{play: _play, pause: _pause} = keys),
    do: Map.put_new(keys, :play_pause, :play_or_pause)

  defp add_play_pause(keys), do: keys

  defp key_use(key, %{"device" => device, "command" => command}, room) do
    direct(key, room[:direct][device], hub_command(room, device, command))
  end

  defp direct(_key, nil, otherwise), do: otherwise

  defp direct(key, remote, otherwise) do
    case Key.own_name(:apple_tv, key) do
      nil -> otherwise
      name -> {:direct, send_command(remote, %{command: name}), otherwise}
    end
  end

  # A hub can miss a key that goes up as soon as it goes down. Home Assistant sends one like that, unless
  # the call says how long to hold the key.
  defp hub_command(room, device, command) do
    send_command(room[:remote], %{device: device, command: command, hold_secs: @hub_hold})
  end

  # Home Assistant waits 0.4 seconds after each command, unless the call says not to.
  defp send_command(remote, command),
    do: action("remote.send_command", remote, Map.put(command, :delay_secs, 0))

  defp action(service, entity, data), do: %{service: service, entity: entity, data: data}

  # The televisions come first: a screen lists them first, and the one that the app turns off is the first to go
  # off. The sound of the room is a television's, also of one that the app does not turn on and off.
  defp with_appliances(plan, appliances) do
    {players, televisions} = Enum.split_with(appliances, &Appliance.player?/1)
    television = Enum.find(televisions, &Appliance.television?/1)
    speaker = television || List.first(televisions)
    appliances = televisions ++ players
    keyboards = Map.new(players, &{watch(&1), Keyboard.new(&1)})

    %{
      plan
      | speaker: speaker && speaker.player,
        entities: Enum.flat_map(appliances, &[&1.remote, &1.player]) ++ sensors(keyboards),
        tiles:
          Enum.map(players, &watch_tile(&1, television, plan)) ++
            room_off_tiles(players, Enum.filter(appliances, &Appliance.turns_off?/1), plan),
        keys: Map.new(players, &{watch(&1), watch_keys(&1, speaker)}),
        keyboards: keyboards,
        devices: Enum.map(appliances, &appliance_device(&1, speaker)),
        appliances: appliances,
        one_at_a_time: for(one <- appliances, Appliance.one_at_a_time?(one), do: one.remote)
    }
  end

  defp watch(player), do: "Watch " <> player.name

  # A second push is what a person does when nothing happens, so it goes out while the activity is on
  # its way. An activity that is on can still show something else: the app does not see which input the
  # television has. So a push also goes out then, unless something plays that it would stop. With no
  # television there, the app does not even see whether it is on, and each push goes out.
  defp watch_tile(player, television, plan) do
    %{
      id: slug(watch(player)),
      name: watch(player),
      entity: plan.id,
      on: {:all, Enum.map([player | List.wrap(television)], &Appliance.awake/1)},
      steps: Appliance.watch(player, television),
      again: %{changing: [], on: if(television, do: [Appliance.idle(player)], else: [])},
      wakes: Appliance.wakes(player)
    }
  end

  # The room is off while its television is, or else while its player sleeps. A player can still be
  # awake then, and one more push sends it to sleep. A push that is on its way never goes out twice: the
  # second one could turn a television on.
  defp room_off_tiles([_ | _] = _players, [first | _] = turn_off, plan) do
    [
      %{
        id: "off",
        name: "Off",
        entity: plan.id,
        on: {:all, [Appliance.asleep(first)]},
        steps: Enum.map(turn_off, &Appliance.off/1),
        again: %{on: []},
        wakes: nil
      }
    ]
  end

  defp room_off_tiles(_players, _turn_off, _plan), do: []

  defp watch_keys(player, speaker),
    do: player |> appliance_keys(speaker) |> Map.take(Key.remote())

  defp appliance_device(appliance, speaker) do
    %{
      id: slug(appliance.name),
      name: appliance.name,
      keys: appliance |> appliance_keys(speaker) |> add_play_pause() |> start_by_tile(appliance),
      asleep: Appliance.asleep(appliance)
    }
  end

  # A player can sleep on after one wake, and only a push sends more of them. The television of the room has a key
  # for on of its own.
  defp start_by_tile(%{power_on: _one_wake} = keys, appliance) do
    if Appliance.player?(appliance),
      do: %{keys | power_on: {:push, slug(watch(appliance))}},
      else: keys
  end

  defp start_by_tile(keys, _appliance), do: keys

  # The sound is the television's, so each device of the room has its volume and its mute. When Home Assistant
  # does not have the television, a player keeps the volume keys that are its own, if it has any.
  defp appliance_keys(appliance, nil), do: Appliance.keys(appliance)

  defp appliance_keys(appliance, speaker) do
    sound = speaker |> Appliance.keys() |> Map.take(@speaker_keys)
    appliance |> Appliance.keys() |> Map.merge(sound)
  end

  defp slug(name), do: name |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "_")
end
