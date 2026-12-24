defmodule Orac.House.Appliance do
  @moduledoc """
  A television, an Apple TV or a Roku in a room that has no Harmony Hub.

  Home Assistant has a part of its own for each of these kinds. An appliance has two entities there,
  with the same name: its `remote` takes the keys, and its `media_player` says whether it is on.

  With no hub, the app works out by itself what one push has to do. This is what each kind does, from
  the source of Home Assistant 2026.12.3 and the pages of the makers. A real Roku, a real Apple
  TV and the sound of a real old Samsung TV did it too. A new Samsung TV is not tried yet in a room with no hub.

  - **An Apple TV** takes keys while Home Assistant is connected to it, also while it sleeps. When it
    wakes, it turns the television on and switches it to itself, over HDMI, and its "off" turns the
    television off. In the first seconds after that "off" it takes no wake: it sleeps on, and no error comes
    back. `wakes/1` is for that. The connection can wake it too. So a setting there, "Do not turn device on
    when starting Home Assistant", leaves it alone until something asks for it, and the first push does that.
  - It has the volume keys, and no mute, and it does not report the level. But it says to Home Assistant
    whether it can change the volume. As long as it does not say so, those keys go nowhere, and no error comes
    back. That can happen although its own remote changes the volume of the television. The setting `volume: false`
    takes the two keys away.
  - **A Roku** is awake while it has power. On its home screen it says "idle" or "on". Any key turns the
    television on and switches it to the Roku, over HDMI, if "1-Touch Play" is on. An old
    television can miss that.
  - **A Samsung TV** says every 10 seconds whether it is on. For 35 seconds after an "off", Home
    Assistant says that it is off, whatever it does. Home Assistant drops the keys for a television
    that is off, with no error. It can turn one on only if somebody made an automation for that, and
    the report on the television then says so. It can be "unavailable" while it is off, so one that does
    not answer counts as off.
  - **An old Samsung TV**, eg one from 2011, has an older link to Home Assistant. The app uses
    it for the sound of the room, and its own page has the keys for its menus and its inputs too. It comes on and
    goes off with its player, over HDMI, and the app sends it nothing for that. It reports no level, and it does
    not say whether it is mute. While it is off, it is "unavailable". Home Assistant looks every 10 seconds, so
    its keys can come that much later than the picture.
  """

  alias Orac.{HomeAssistant, House.Key}

  @enforce_keys [:kind, :name, :remote, :player]
  defstruct [:kind, :name, :remote, :player, :input, volume?: true]

  @typedoc """
  One appliance. `input` is the key that switches the television to it, or `nil` where the television
  follows by itself. `volume?` says whether its own keys for the sound do anything.
  """
  @type t :: %__MODULE__{
          kind: Key.kind(),
          name: String.t(),
          remote: String.t(),
          player: String.t(),
          input: Key.t() | nil,
          volume?: boolean()
        }

  @typedoc """
  What has to be so before an action can go out: this entity has one of these states, or this
  television is off and Home Assistant can turn it on. An entity that does not answer has the state
  `"unavailable"`.
  """
  @type condition ::
          {entity :: String.t(), states :: [String.t()]}
          | {:can_turn_on, television :: String.t()}

  @typedoc """
  A part of a push: an action and its condition. When the condition does not hold at the push, the
  action waits for it (`waits?`), or nobody needs it.
  """
  @type step :: %{condition: condition(), action: HomeAssistant.action(), waits?: boolean()}

  @typedoc """
  The wakes that a push can send after its first one. `left` is how many there are. One of them goes out only
  while `condition` holds. They are all over as soon as `over` holds once: then the player was seen awake, or it
  went away. `awake` is what the player says when one of them has woken it.
  """
  @type wakes :: %{
          condition: condition(),
          action: HomeAssistant.action(),
          over: condition(),
          left: non_neg_integer(),
          awake: condition()
        }

  @awake ~w(on idle playing paused buffering)

  # An Apple TV took no wake 3.6 seconds after its "off", and it took one after 17 seconds. The wakes go
  # out 6 seconds apart. So the last one is late enough, also for a push right behind the "off".
  @more_wakes 3

  @doc "An appliance from the list of rooms in `config/config.exs`."
  @spec new(keyword()) :: t()
  def new(appliance) do
    %__MODULE__{
      kind: Keyword.fetch!(appliance, :kind),
      name: Keyword.fetch!(appliance, :name),
      remote: "remote." <> Keyword.fetch!(appliance, :id),
      player: player("remote." <> Keyword.fetch!(appliance, :id)),
      input: appliance[:input],
      volume?: Keyword.get(appliance, :volume, true)
    }
  end

  @doc "The `media_player` of the device with this remote."
  @spec player(remote :: String.t()) :: String.t()
  def player("remote." <> id), do: "media_player." <> id

  @doc "Whether a person watches it: a push starts it, and its keys are those of the remote."
  @spec player?(t()) :: boolean()
  def player?(%{kind: kind}), do: kind in [:apple_tv, :roku]

  @doc "Whether it is a television that the app turns on and off with the room."
  @spec television?(t()) :: boolean()
  def television?(%{kind: kind}), do: kind == :samsung_tv

  @doc "Whether a push turns it off. A Roku stays awake, and an old Samsung TV goes off with its player."
  @spec turns_off?(t()) :: boolean()
  def turns_off?(%{kind: kind}), do: kind in [:apple_tv, :samsung_tv]

  @doc """
  Whether it gets one key at a time, as `Orac.House.Line` says. Home Assistant sends the keys for a Samsung
  TV side by side, and it is done with each one only 1 second later. So none of them waits there, and a person
  would wait for each one here. An old one is done with a key at once, and two keys at the same moment can end
  with an error, although both arrive.
  """
  @spec one_at_a_time?(t()) :: boolean()
  def one_at_a_time?(%{kind: kind}), do: kind != :samsung_tv

  @doc "What its report says while it is on, or awake."
  @spec awake(t()) :: condition()
  def awake(%{player: player}), do: {player, @awake}

  @doc "What its report says while it is on, and nothing plays on it."
  @spec idle(t()) :: condition()
  def idle(%{player: player}), do: {player, ["idle"]}

  @doc "What its report says while it is off, or asleep."
  @spec asleep(t()) :: condition()
  def asleep(%{kind: kind, player: player}) when kind in [:samsung_tv, :old_samsung_tv],
    do: {player, ["off", "unavailable"]}

  def asleep(%{player: player}), do: {player, ["off"]}

  @doc "What has to be so before one of its keys can go out."
  @spec takes_keys(t()) :: condition()
  def takes_keys(%{kind: kind, player: player}) when kind in [:samsung_tv, :old_samsung_tv],
    do: {player, ["on"]}

  def takes_keys(%{kind: :apple_tv, remote: remote}), do: {remote, ["on"]}
  def takes_keys(%{kind: :roku, remote: remote}), do: {remote, ["on", "off"]}

  @doc "What each of its keys sends, and when that key works."
  @spec keys(t()) :: %{Key.t() => {:if, condition(), HomeAssistant.action()}}
  def keys(appliance) do
    named =
      for key <- Key.all(),
          appliance.volume? or key not in Key.sound(),
          name = Key.own_name(appliance.kind, key),
          into: %{},
          do: {key, {:if, takes_keys(appliance), press(appliance, name)}}

    Map.merge(named, power(appliance))
  end

  @doc "The steps of a push that starts to watch this player, on this television if there is one."
  @spec watch(t(), t() | nil) :: [step()]
  def watch(player, nil), do: connection(player) ++ [wake(player)]

  def watch(player, television) do
    {:if, can_turn_on, turn_on} = keys(television).power_on
    turn_on = %{condition: can_turn_on, action: turn_on, waits?: false}
    connection(player) ++ [wake(player), turn_on | choose_input(player, television)]
  end

  @doc """
  The step that connects Home Assistant to an Apple TV, by its remote there. That remote is off until then. It
  sends no wake, and a second one changes nothing.
  """
  @spec connect(remote :: String.t()) :: step()
  def connect(remote) do
    action = %{service: "remote.turn_on", entity: remote, data: %{}}
    %{condition: {remote, ["off"]}, action: action, waits?: false}
  end

  @doc """
  The wakes that a push can send after its first one, or `nil` for a player that gets no more than one.

  An Apple TV can sleep on after a wake, and then a later one helps. A Roku does not sleep. The key that a push
  sends there opens its home screen, so a second one could take away what a person has chosen by then.
  """
  @spec wakes(t()) :: wakes() | nil
  def wakes(%{kind: :apple_tv} = player) do
    %{condition: takes_keys, action: wake} = wake(player)

    %{
      condition: takes_keys,
      action: wake,
      over: {player.player, ["unavailable" | @awake]},
      left: @more_wakes,
      awake: awake(player)
    }
  end

  def wakes(_player), do: nil

  @doc "The step that turns it off. It goes out only to an appliance that is on."
  @spec off(t()) :: step()
  def off(appliance) do
    {:if, _takes_keys, turn_off} = keys(appliance).power_off
    %{condition: awake(appliance), action: turn_off, waits?: false}
  end

  defp connection(%{kind: :apple_tv, remote: remote}), do: [connect(remote)]
  defp connection(_player), do: []

  # A player can be away for a while, eg a Roku that gets its power from the television.
  defp wake(player) do
    {:if, takes_keys, wake} = keys(player)[wake_key(player)]
    %{condition: takes_keys, action: wake, waits?: true}
  end

  defp wake_key(%{kind: :apple_tv}), do: :power_on
  defp wake_key(%{kind: :roku}), do: :home

  defp choose_input(%{input: nil}, _television), do: []

  defp choose_input(%{input: input}, television) do
    {:if, takes_keys, choose} = Map.fetch!(keys(television), input)
    [%{condition: takes_keys, action: choose, waits?: true}]
  end

  defp power(%{kind: kind}) when kind in [:roku, :old_samsung_tv], do: %{}

  defp power(%{kind: :apple_tv} = player) do
    %{
      power_on: {:if, takes_keys(player), press(player, "wakeup")},
      power_off: {:if, takes_keys(player), press(player, "suspend")}
    }
  end

  # Its key for off is one key for on and off, so it may go only to a television that is on.
  defp power(%{kind: :samsung_tv, player: player} = television) do
    %{
      power_on:
        {:if, {:can_turn_on, player},
         %{service: "media_player.turn_on", entity: player, data: %{}}},
      power_off:
        {:if, takes_keys(television),
         %{service: "media_player.turn_off", entity: player, data: %{}}}
    }
  end

  # Home Assistant waits 0.4 seconds after each command, unless the call says not to.
  defp press(%{remote: remote}, name) do
    data = %{command: name, delay_secs: 0}
    %{service: "remote.send_command", entity: remote, data: data}
  end
end
