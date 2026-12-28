defmodule Orac.House.Appliance do
  @moduledoc """
  A TV, a player or a speaker, and what it does with a key.

  There are two ways to such a device, and it can have both:

  - Its own way. Home Assistant has a `remote` for it, which takes the commands, and a `media_player`, which says whether
    the device is on. An LG TV has no `remote`, and its `media_player` takes the commands.
  - The way through a Harmony Hub. The hub has a command for each key, and it reports nothing about the device.

  The file of a type has these commands. It also says how such a device behaves, eg `connect first` for an Apple TV. A key
  with no command is an action of Home Assistant, eg the Off of a Samsung TV, or the Pause of a Sonos, as
  `Orac.House.PlayKeys` says. So a new make needs only a file, and no code, when Home Assistant has a `remote` for it. An LG
  TV takes its keys in another way, and the code for that is here.

  These rules are the same for every make:

  - Home Assistant drops the keys for a TV that is off, with no error. So a TV takes keys only while it is awake. A player
    takes them while Home Assistant reaches its remote.
  - Home Assistant can turn a TV on only if the TV says so in its report.
  - A TV can be "unavailable" while it is off, so one that does not answer counts as off.
  - A hub can miss a key that goes up at once. So it holds each key as long as the file of its type says.
  - A hub turns its devices on and off in its activities. So these keys go through the hub also for a device with a way of
    its own.
  """

  alias Orac.{Files.Device, Files.Type, HomeAssistant, House.Key, House.PlayKeys}

  @enforce_keys [:device]
  defstruct [:device, :player, :remote, :sensor]

  @typedoc """
  A device, and its entities in Home Assistant. `player` says whether it is on, and `remote` takes its commands. `sensor`
  says whether an app there has a text field open. Each one is `nil` where there is none.
  """
  @type t :: %__MODULE__{
          device: Device.t(),
          player: String.t() | nil,
          remote: String.t() | nil,
          sensor: String.t() | nil
        }

  @typedoc """
  What has to be so before an action can go out. An entity that does not answer has the state `"unavailable"`.

  - `{entity, states}`: this entity has one of these states.
  - `{:can_turn_on, player}`: this device is off, and Home Assistant can turn it on.
  - `{:has_input, on, name}`: this TV is on, and it has an input or an app with this name.
  - `{:takes, on, numbers}`: this player has one of these states, and it says that it takes the keys with these numbers.
  """
  @type condition ::
          {entity :: String.t(), states :: [String.t()]}
          | {:can_turn_on, player :: String.t()}
          | {:has_input, on :: {player :: String.t(), states :: [String.t()]}, name :: String.t()}
          | {:takes, on :: {player :: String.t(), states :: [String.t()]}, PlayKeys.numbers()}

  @typedoc """
  A part of a push: an action and its condition. When the condition does not hold at the push, the
  action waits for it (`waits?`), or nobody needs it.
  """
  @type step :: %{condition: condition(), action: HomeAssistant.action(), waits?: boolean()}

  @typedoc """
  What a key does. An action alone goes through a hub. The others depend on the moment:

  - `{:if, condition, action}`: the key works while the condition holds.
  - `{:speaker, player}`: a key for the sound. What it sends depends on the level that this `media_player` reports.
  - `{:direct, use, other}`: the first way while that one works, or else the other one. As a rule, these are the own way of
    the device and the one through its hub.
  - `:play_or_pause`: the one key that takes turns between `:play` and `:pause`.
  """
  @type use ::
          HomeAssistant.action()
          | {:if, condition(), HomeAssistant.action()}
          | {:speaker, player :: String.t()}
          | {:direct, use(), use()}
          | :play_or_pause

  @type uses :: %{(Key.t() | String.t()) => use()}

  @typedoc """
  The wakes that a push can send after its first one. `left` is how many there are. One of them goes out only
  while `condition` holds. They are all over as soon as `over` holds once: then the player was seen awake, or it
  went away. `awake` is what the player says when one of them has woken it.
  """
  @type wakes :: %{
          condition: condition(),
          action: HomeAssistant.action(),
          over: condition(),
          left: pos_integer(),
          awake: condition()
        }

  @power Key.power()
  @awake ~w(on idle playing paused buffering)
  @reached ~w(on off)
  @playing Key.playing()
  @sound Key.sound()

  # Many TVs come on with one of these too.
  @wake_a_tv Key.numbers() ++ Key.inputs() ++ [:channel_up, :channel_down]

  @doc "Whether a device of the files is one of these."
  @spec one?(Device.t()) :: boolean()
  def one?(%{type: %{is: is}}), do: Type.plays?(is)

  @doc "Whether it is of this type, eg `\"tv\"`."
  @spec is?(t(), String.t()) :: boolean()
  def is?(%{device: device}, type), do: Device.is?(device, type)

  @doc """
  The device with every entity that Orac needs of it.

  Its file can name only one of them. The others then have the same name, as Home Assistant gives them to a new device.
  """
  @spec new(Device.t()) :: t()
  def new(%{entities: []} = device), do: %__MODULE__{device: device}

  def new(%{entities: entities, type: type} = device) do
    named = fn kind -> Enum.find(entities, &String.starts_with?(&1, kind <> ".")) end
    {player, remote} = pair(named.("media_player"), named.("remote"), hd(entities))

    sensor =
      if Device.is?(device, "apple-tv"), do: named.("binary_sensor") || text_field(remote)

    # Without a command, nothing goes to its remote.
    remote = if Type.remote?(type), do: remote
    %__MODULE__{device: device, player: player, remote: remote, sensor: sensor}
  end

  defp pair(nil, "remote." <> id = remote, _first), do: {"media_player." <> id, remote}
  defp pair("media_player." <> id = player, nil, _first), do: {player, "remote." <> id}
  defp pair(nil, nil, first), do: {first, nil}
  defp pair(player, remote, _first), do: {player, remote}

  @doc """
  The sensor that says whether an app of an Apple TV has a text field open. It has this name on a new one with this remote.
  """
  @spec text_field(remote :: String.t() | nil) :: String.t() | nil
  def text_field("remote." <> id), do: "binary_sensor.#{id}_keyboard_focus"
  def text_field(nil), do: nil

  @doc "The TV that this player plays on, or `nil` when that one is not among `things`."
  @spec tv(t(), things :: [t()]) :: t() | nil
  def tv(%{device: %{tv: id}}, things), do: id && Enum.find(things, &(&1.device.id == id))

  @doc "What Home Assistant has for this device. Its hub is there too."
  @spec entities(t()) :: [String.t()]
  def entities(%{device: %{hub: hub}} = appliance),
    do: Enum.filter([hub && hub.entity | own_entities(appliance)], & &1)

  defp own_entities(%{player: player, remote: remote, sensor: sensor}),
    do: [player, remote, sensor]

  @doc "What answers for the device: its hub, its player and its remote. One of them is enough."
  @spec answers(t()) :: [entity :: String.t()]
  def answers(appliance), do: entities(%{appliance | sensor: nil})

  @doc """
  The device with only those of its entities that are there, and with only those keys of `player_keys/1` that its player can
  take. It is `nil` when no way to it is left.
  """
  @spec only(t(), there? :: (entity :: String.t() -> boolean()), can_take?()) :: t() | nil
  def only(%{device: %{hub: hub}} = appliance, there?, can_take?) do
    [player, remote, sensor] =
      for entity <- own_entities(appliance), do: if(entity != nil and there?.(entity), do: entity)

    if player || remote || hub,
      do: with_keys(%{appliance | player: player, remote: remote, sensor: sensor}, can_take?)
  end

  defp with_keys(%{player: player} = appliance, can_take?) do
    never = for key <- player_keys(appliance), not can_take?.(player, key), do: key
    keep = &Enum.reject(&1, fn %{key: key} -> key in never end)
    update_in(appliance.device.type.keys, keep)
  end

  @doc "Whether something can turn it on: a command of its own, or Home Assistant."
  @spec comes_on?(t(), can_take?()) :: boolean()
  def comes_on?(appliance, can_take?) do
    case uses(appliance) do
      %{power_on: {:if, {:can_turn_on, player}, _action}} -> can_take?.(player, :power_on)
      %{power_on: _a_command} -> true
      _no_way -> false
    end
  end

  @typedoc """
  Whether a player can take a key, now or at another moment. For `:power_on`, it is whether Home Assistant can turn it on.
  """
  @type can_take? :: (player :: String.t(), Key.t() -> boolean())

  @doc """
  Play, Pause, Stop and Skip, as far as they go to the player of this device itself. It has none of these keys when they go
  to its remote or through its hub.
  """
  @spec player_keys(t()) :: [Key.t()]
  def player_keys(%{player: "media_player." <> _, device: %{type: %{keys: keys}}}),
    do: for(%{key: key, command: nil, by_hub: nil} when key in @playing <- keys, do: key)

  def player_keys(_with_no_player), do: []

  @doc "What its report says while it is on, or awake. It is `nil` for a device with no report."
  @spec awake(t()) :: condition() | nil
  def awake(%{player: nil}), do: nil
  def awake(%{player: player}), do: {player, @awake}

  @doc "Whether a TV or a player that says this is on."
  @spec awake?(says :: String.t()) :: boolean()
  def awake?(says), do: says in @awake

  @doc "What its report says while it is on, and nothing plays on it."
  @spec idle(t()) :: condition() | nil
  def idle(%{player: nil}), do: nil
  def idle(%{player: player}), do: {player, ["idle"]}

  @doc "What its report says while it is off, or asleep."
  @spec asleep(t()) :: condition() | nil
  def asleep(%{player: nil}), do: nil

  def asleep(%{player: player} = appliance),
    do: {player, if(is?(appliance, "tv"), do: ["off", "unavailable"], else: ["off"])}

  @doc "What has to be so before one of its own commands can go out."
  @spec takes_keys(t()) :: condition()
  def takes_keys(appliance) do
    if is?(appliance, "tv") and appliance.player != nil,
      do: awake(appliance),
      else: reached(appliance)
  end

  # Home Assistant reaches most remotes also while the device sleeps. That of an Apple TV is off as long as Home Assistant
  # is not connected to it.
  defp reached(%{remote: remote, device: %{type: type}}),
    do: {remote, if(type.connect_first?, do: ["on"], else: @reached)}

  @doc "What each of its keys does. A key with no way to the device is not there."
  @spec uses(t()) :: uses()
  def uses(%{device: %{type: %{keys: keys, left_out: left_out}}} = appliance) do
    uses = for %{key: key} = one <- keys, use = way(appliance, one), into: %{}, do: {key, use}
    if :play_pause in left_out, do: uses, else: add_play_pause(uses)
  end

  defp way(appliance, %{key: key} = one) do
    case {own(appliance, one), through_hub(appliance, one)} do
      {own, nil} -> own
      {own, by_hub} when own == nil or key in @power -> by_hub
      {own, by_hub} -> {:direct, own, by_hub}
    end
  end

  defp own(%{remote: "" <> _} = appliance, %{key: key, command: "" <> command}) do
    # These two keys are for a device that is off.
    condition =
      if key in [:power, :power_on], do: reached(appliance), else: takes_keys(appliance)

    {:if, condition, press(appliance.remote, command)}
  end

  defp own(%{player: "media_player." <> _ = player} = appliance, %{key: key, command: nil} = one)
       when key in @playing do
    # A TV that is off takes no key at all.
    off = if is?(appliance, "tv"), do: [], else: ["off"]
    if one.by_hub == nil, do: PlayKeys.use_for(key, player, @awake, off)
  end

  defp own(%{player: "" <> _} = appliance, %{key: key, command: nil}), do: action(appliance, key)

  # An LG TV hears nothing while it is off. So no command can turn it on, and a key for both would only turn it off.
  defp own(%{player: "media_player." <> _} = appliance, %{key: key} = one)
       when key not in [:power, :power_on] do
    if is?(appliance, "lg-tv"), do: press_on_lg(appliance, one)
  end

  defp own(_no_way, _key), do: nil

  # Home Assistant takes an input only by the very name that the TV has for it. Its apps are in the same list.
  defp press_on_lg(%{player: player} = tv, %{input?: true, command: name}) do
    action = %{service: "media_player.select_source", entity: player, data: %{source: name}}
    {:if, {:has_input, awake(tv), name}, action}
  end

  defp press_on_lg(%{player: player} = tv, %{command: button}),
    do: {:if, awake(tv), %{service: "webostv.button", entity: player, data: %{button: button}}}

  # What Home Assistant can do with a device that has no command for it.
  defp action(%{player: player}, :power_on),
    do: {:if, can_turn_on(player), call(player, "turn_on")}

  defp action(%{player: player} = appliance, :power_off),
    do: {:if, awake(appliance), call(player, "turn_off")}

  defp action(%{player: "media_player." <> _ = player}, key) when key in @sound,
    do: {:speaker, player}

  defp action(_appliance, _key), do: nil

  # Only a `media_player` says whether Home Assistant can turn it on.
  defp can_turn_on("media_player." <> _ = player), do: {:can_turn_on, player}
  defp can_turn_on(entity), do: {entity, ["off"]}

  defp call(entity, service) do
    [domain, _id] = String.split(entity, ".", parts: 2)
    %{service: "#{domain}.#{service}", entity: entity, data: %{}}
  end

  @doc "What sends this key through the hub of the device, or `nil`."
  @spec by_hub(t(), Key.t() | String.t()) :: HomeAssistant.action() | nil
  def by_hub(%{device: %{type: %{keys: keys}}} = appliance, key) do
    one = Enum.find(keys, &(&1.key == key))
    one && through_hub(appliance, one)
  end

  defp through_hub(%{device: %{hub: %{} = hub, type: type}}, %{by_hub: "" <> command}) do
    hold = if type.hold, do: %{hold_secs: type.hold}, else: %{}
    press(hub.entity, command, Map.put(hold, :device, hub.name))
  end

  defp through_hub(_no_hub, _or_no_command), do: nil

  # Home Assistant waits 0.4 seconds after each command, unless the call says not to.
  defp press(remote, command, more \\ %{}) do
    data = Map.merge(more, %{command: command, delay_secs: 0})
    %{service: "remote.send_command", entity: remote, data: data}
  end

  # No hub has one key for play and pause, and neither has a Samsung TV. So the core takes turns there.
  defp add_play_pause(%{play: {:if, _condition, _own}, pause: _, play_pause: _} = uses), do: uses

  defp add_play_pause(%{play: _by_hub_too, pause: _, play_pause: own} = uses),
    do: %{uses | play_pause: {:direct, own, :play_or_pause}}

  defp add_play_pause(%{play: _, pause: _} = uses),
    do: Map.put(uses, :play_pause, :play_or_pause)

  defp add_play_pause(uses), do: uses

  @doc "Whether this action goes to the device."
  @spec takes?(t(), HomeAssistant.action()) :: boolean()
  def takes?(%{device: %{hub: hub}} = appliance, %{entity: entity, data: data}) do
    entity in own_entities(appliance) or
      (hub != nil and hub == %{entity: entity, name: data[:device]})
  end

  @doc "Whether this action is what one of its keys for a number sends."
  @spec number?(t(), HomeAssistant.action()) :: boolean()
  def number?(appliance, action) do
    uses = appliance |> uses() |> Map.take(Key.numbers())
    Enum.any?(uses, fn {_key, use} -> sends?(use, action) end)
  end

  @doc "Whether this action is what its On or its Off sends."
  @spec turns(t(), HomeAssistant.action()) :: :power_on | :power_off | nil
  def turns(appliance, action),
    do: Enum.find([:power_on, :power_off], &sends?(uses(appliance)[&1], action))

  defp sends?({:direct, use, other}, action), do: sends?(use, action) or sends?(other, action)
  defp sends?({:if, _condition, use}, action), do: use == action
  defp sends?(use, action), do: use == action

  @doc """
  The steps of a push for one key of this device, eg the On of a player. There are none for a key that it does not have.

  A step for a device that is on already, or off already, is one that nobody needs. Every other step waits until the device
  takes the key.
  """
  @spec steps(t(), Key.t() | String.t()) :: [step()]
  def steps(appliance, :power_off) do
    for %{condition: condition} = step <- step(uses(appliance)[:power_off], false),
        do: %{step | condition: awake(appliance) || condition}
  end

  def steps(appliance, key) do
    # Nobody needs a Pause or a Stop where nothing plays.
    ends? = key in [:pause, :stop] and key in player_keys(appliance)

    if turns_on?(appliance, key),
      do: connect(appliance) ++ wake(appliance),
      else: step(uses(appliance)[key], not ends?)
  end

  @doc "Whether this key turns the device on, or wakes it."
  @spec turns_on?(t(), Key.t() | String.t()) :: boolean()
  def turns_on?(appliance, key), do: key in [:power_on, key_for_on(appliance)]

  @doc """
  Which of these keys can turn the device on. A player hears each key in its sleep, and its TV comes on with it. But the keys for
  the sound go to that TV or to a speaker, and they wake nothing. Many TVs come on with a number, a channel or an input, and a
  speaker that is off can take a Play.
  """
  @spec wake_keys(t(), [Key.t() | String.t()]) :: [Key.t() | String.t()]
  def wake_keys(%{device: %{type: type}} = appliance, keys) do
    cond do
      is?(appliance, "player") -> Enum.reject(keys, &(&1 in @sound or Type.turns_off?(type, &1)))
      is?(appliance, "tv") -> Enum.filter(keys, &(turns_on?(appliance, &1) or &1 in @wake_a_tv))
      true -> Enum.filter(keys, &(turns_on?(appliance, &1) or &1 in [:play, :play_pause]))
    end
  end

  @doc """
  What has to be so while the device is on, and the TV that it plays on too. It is `nil` when nobody knows that. A player with no
  Off is awake as long as it has power, eg a Roku, so its own report says nothing of its TV.
  """
  @spec on(t(), things :: [t()]) :: [condition()] | nil
  def on(appliance, things) do
    own = awake(appliance)
    tells? = not is?(appliance, "player") or is_map_key(uses(appliance), :power_off)

    case tv_on(appliance, things) do
      [] -> if own != nil and tells?, do: [own]
      of_tv -> List.wrap(own) ++ of_tv
    end
  end

  @doc "What has to be so while the TV of this player is on. It is empty when nobody knows that."
  @spec tv_on(t(), things :: [t()]) :: [condition()]
  def tv_on(player, things) do
    tv = tv(player, things)
    List.wrap(tv && awake(tv))
  end

  @doc "Whether it has a key that turns it on, or one that turns it off."
  @spec goes_on_or_off?(t()) :: boolean()
  def goes_on_or_off?(appliance) do
    uses = uses(appliance)
    Enum.any?([key_for_on(appliance), :power_off], &is_map_key(uses, &1))
  end

  # `wakes by` says which key does it, if On does not. For a TV with `seen by`, that key is only the last way.
  defp key_for_on(%{device: %{seen_by: nil, type: %{wakes_by: key}}}) when key != nil, do: key
  defp key_for_on(_appliance), do: :power_on

  # A player can be away for a while, eg a Roku that gets its power from the TV. A TV that cannot come on now is on
  # already, or its player turns it on.
  defp wake(appliance) do
    case key_for_on(appliance) do
      :power -> turn_over(appliance)
      key -> step(uses(appliance)[key], is?(appliance, "player"))
    end
  end

  # The one key for on and off turns off a device that is on. So it needs a report that says that the device is off.
  defp turn_over(appliance) do
    with {_player, _states} = asleep <- asleep(appliance),
         [%{action: action}] <- step(uses(appliance)[:power], false) do
      [%{condition: asleep, action: action, waits?: false}]
    else
      _no_report_or_no_key -> []
    end
  end

  defp step({:if, condition, action}, waits?),
    do: [%{condition: condition, action: action, waits?: waits?}]

  defp step({:direct, own, _by_hub}, waits?), do: step(own, waits?)

  defp step(%{entity: hub} = by_hub, waits?),
    do: [%{condition: {hub, @reached}, action: by_hub, waits?: waits?}]

  # The volume of a speaker has no step, because nobody knows from which level it goes on.
  defp step(_sound_or_a_turn_or_no_key, _waits?), do: []

  @doc """
  The step that connects Home Assistant to a device that takes no key before that, eg an Apple TV. Its remote is off until
  then. It sends no wake, and a second one changes nothing.
  """
  @spec connect(t()) :: [step()]
  def connect(%{remote: "" <> _ = remote, device: %{type: %{connect_first?: true}}}),
    do: [%{condition: {remote, ["off"]}, action: call(remote, "turn_on"), waits?: false}]

  def connect(_appliance), do: []

  @doc """
  The wakes that a push can send after its first one, or `nil` for a device that gets no more than one.

  An Apple TV can sleep on after a wake, and then a later one helps. A Roku does not sleep. The key that a push
  sends there opens its home screen, so a second one could take away what a person has chosen by then.
  """
  @spec wakes(t()) :: wakes() | nil
  def wakes(%{player: "" <> _ = player, device: %{type: %{more_wakes: more}}} = appliance)
      when more > 0 do
    case wake(appliance) do
      [%{condition: condition, action: wake}] ->
        %{
          condition: condition,
          action: wake,
          over: {player, ["unavailable" | @awake]},
          left: more,
          awake: awake(appliance)
        }

      [] ->
        nil
    end
  end

  def wakes(_appliance), do: nil
end
