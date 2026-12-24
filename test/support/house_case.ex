defmodule Orac.HouseCase do
  @moduledoc """
  A house for a test: the Den, whose hub has the kinds of key that real hubs have. The Snug is a room
  with no hub.

  `start_house/2` starts a house of its own for the test. The test is its link to Home Assistant and
  its clock: `sent/0` gives the actions of the house, `say/2` says what Home Assistant would say, and
  `pass/2` lets time pass. Nothing else moves that clock, so a busy machine changes no result.

  Home Assistant is done with each action at once. With the link `{Orac.HouseCase, {answers, test}}`, it is
  different:

  - `:by_hand`: it says nothing until the test does;
  - `{:done, time}`: it is done with each action after that time, in milliseconds;
  - `{:refused, time}`: each action ends with an error after that time, eg because a device hangs.
  """

  use ExUnit.CaseTemplate

  alias Orac.{House, House.Plan, House.Server, TestClock}

  @remote "remote.den"
  @speaker "media_player.den"

  @hub %{
    "name" => "Den Hub",
    "activities" => [
      %{
        "name" => "Watch Films",
        "television" => "Television",
        "input" => "InputHdmi1",
        "keys" => %{
          "DirectionUp" => %{"device" => "Player", "command" => "DirectionUp"},
          "Select" => %{"device" => "Player", "command" => "OK"},
          "Back" => %{"device" => "Player", "command" => "Back"},
          "Play" => %{"device" => "Player", "command" => "Play"},
          "Pause" => %{"device" => "Player", "command" => "Pause"},
          "VolumeUp" => %{"device" => "Speaker", "command" => "VolumeUp"},
          "VolumeDown" => %{"device" => "Speaker", "command" => "VolumeDown"},
          "Mute" => %{"device" => "Speaker", "command" => "Mute"}
        }
      },
      %{
        "name" => "Watch TV",
        "television" => "Television",
        "input" => nil,
        "keys" => %{
          "DirectionUp" => %{"device" => "Television", "command" => "DirectionUp"},
          "Return" => %{"device" => "Television", "command" => "Return"},
          "ChannelUp" => %{"device" => "Television", "command" => "ChannelUp"}
        }
      }
    ],
    "devices" =>
      for {name, type, keys} <- [
            {"Player", "AppleTV", ~w(DirectionUp Select Play Pause Pair)},
            {"Box", "PVR", ~w(Play Pause PowerToggle)},
            {"Speaker", "Amplifier", ~w(VolumeUp VolumeDown Mute)},
            {"Television", "Television",
             ~w(DirectionUp VolumeUp PowerOn PowerOff PowerToggle Sleep InputHdmi1 Factory)}
          ] do
        keys = Map.new(keys, &{&1, %{"device" => name, "command" => &1}})
        %{"name" => name, "type" => type, "keys" => keys}
      end
  }

  @room [
    name: "The Den",
    hub: "Den Hub",
    remote: @remote,
    speaker: @speaker,
    tiles: [
      [name: "Lamp", entity: "light.den", push: "light.toggle", on: "on"],
      [name: "Good Night", entity: "scene.night", push: "scene.turn_on"]
    ]
  ]

  using do
    quote do
      import Orac.HouseCase

      alias Orac.House
    end
  end

  def remote, do: @remote
  def speaker, do: @speaker
  def den(more \\ []), do: Plan.build(@room ++ more, @hub)

  @doc """
  A room with no hub, that can have these kinds of device. An Apple TV there is `remote.snug_apple_tv`
  and `media_player.snug_apple_tv`. `more` has more settings for a kind.
  """
  def snug(kinds \\ [:samsung_tv, :apple_tv, :roku], more \\ []) do
    names = %{
      samsung_tv: "Television",
      old_samsung_tv: "Old Television",
      apple_tv: "Apple TV",
      roku: "Roku"
    }

    devices =
      for kind <- kinds,
          do: [kind: kind, name: names[kind], id: "snug_#{kind}"] ++ Keyword.get(more, kind, [])

    Plan.build([name: "The Snug", devices: devices], nil)
  end

  @doc """
  What Home Assistant says of a device in the Snug, by its entities. `state` is the one of its
  `media_player`, eg `"idle"`.
  """
  def snug_reports(kind, state, attributes \\ %{}) do
    [
      {"remote.snug_#{kind}", %{state: remote_state(kind, state), attributes: %{}}},
      {"media_player.snug_#{kind}", %{state: state, attributes: attributes}}
    ]
  end

  # The remote of an Apple TV is on while Home Assistant is connected to it, also while it sleeps.
  defp remote_state(_kind, "unavailable"), do: "unavailable"
  defp remote_state(:apple_tv, _state), do: "on"
  defp remote_state(_television_or_roku, "off"), do: "off"
  defp remote_state(_television_or_roku, _awake), do: "on"

  @doc "What the hub of the den reports. `starting` is the activity that is on its way."
  def hub_report(current, starting \\ nil) do
    on_or_off = if current == "PowerOff", do: "off", else: "on"

    %{
      state: on_or_off,
      attributes: %{"current_activity" => current, "activity_starting" => starting}
    }
  end

  @doc "What the speaker of the den reports."
  def speaker_report(level, muted? \\ false),
    do: %{
      state: "idle",
      attributes: %{"volume_level" => level / 100, "is_volume_muted" => muted?}
    }

  @doc "What the speaker of the den reports while it plays the sound of the television."
  def television_report(level, muted? \\ false) do
    report = speaker_report(level, muted?)
    %{report | state: "playing", attributes: Map.put(report.attributes, "source", "TV")}
  end

  @doc """
  Starts a house in which `activity` runs in the Den, with the test as its link and its clock. The option
  `:den` has more settings for the Den, and `:rooms` has more rooms. `:answers` says what becomes of each
  action, eg `:by_hand`.
  """
  def start_house(name, opts \\ []) do
    test = self()
    link = if opts[:answers], do: {opts[:answers], test}, else: test

    start_supervised!(
      {Server,
       name: name,
       plans: [den(Keyword.get(opts, :den, [])) | Keyword.get(opts, :rooms, [])],
       link: {__MODULE__, link},
       timing: Keyword.get(opts, :timing, []),
       clock: TestClock.new(:house)}
    )

    say(name, {:state, speaker(), speaker_report(30)})
    say(name, {:state, remote(), hub_report(Keyword.get(opts, :activity, "PowerOff"))})
    say(name, :up)
    name
  end

  @doc "Tells the house what Home Assistant says."
  def say(house, event), do: send(house, {:home_assistant, event})

  # The house itself calls this. An answer that takes a time comes when the test lets that time pass.
  @doc false
  def send_action({answers, test}, action) do
    send(test, {:action, action})

    case answers do
      :by_hand -> :ok
      {:done, time} -> say_later(test, {:done, action}, time)
      {:refused, time} -> say_later(test, {:refused, action, "Timeout communicating"}, time)
    end
  end

  def send_action(test, action) do
    say(self(), {:done, action})
    send_action({:by_hand, test}, action)
  end

  defp say_later(test, event, time),
    do: TestClock.later(test, :house, {:home_assistant, event}, time)

  @doc "The actions that the house sent since the last time that the test asked, in order."
  def sent do
    receive do
      {:action, action} -> [action | sent()]
    after
      0 -> []
    end
  end

  @doc """
  What the house told this test that a device did not take, since the last time that the test asked: the target
  and the key of a press, or the room and the tile of a push, and the name of the device.
  """
  def not_taken do
    receive do
      {:not_taken, target, what, device} -> [{target, what, device} | not_taken()]
    after
      0 -> []
    end
  end

  @doc "Lets this many milliseconds pass for the house."
  def pass(house, time), do: TestClock.pass(:house, house, time, fn -> House.rooms(house) end)

  @doc "The state of each tile of a room, by the id of the tile."
  def tiles(room), do: Map.new(room.tiles, &{&1.id, &1.state})
end
