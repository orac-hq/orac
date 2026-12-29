defmodule Orac.HouseCase do
  @moduledoc """
  A house for a test. It comes from files, as a person writes them.

  The Den has a Harmony Hub, and this hub has only a few keys, so that a test can name them all. The Snug has no hub. The
  Barn has only things that go on and off.

  `start_house/2` starts a house of its own for the test. The test is its link to Home Assistant and
  its clock: `sent/0` gives the actions of the house, `say/2` says what Home Assistant would say, and
  `pass/2` lets time pass. Nothing else moves that clock, so a busy machine changes no result.

  Home Assistant is done with each action at once. With the link `{Orac.HouseCase, {answers, test}}`, it is
  different:

  - `:by_hand`: it says nothing until the test does;
  - `:says_so`: each thing also does at once what it hears, and says so. The house has that before anybody can look at it;
  - `{:done, time}`: it is done with each action after that time, in milliseconds;
  - `{:refused, time}`: each action ends with an error after that time, eg because a device hangs.
  """

  use ExUnit.CaseTemplate

  alias Orac.{Files, House, TestClock}
  alias Orac.House.{Plan, Server, Since, State, TypedText}

  @remote "remote.den"
  @speaker "media_player.den"

  @hub """
  can: power, keys, channels, inputs, volume, mute
  hold: 0.2 seconds
  keys:
    Up: DirectionUp
    OK: Select
    Back: Back
    Channel up: ChannelUp
    Play: Play
    Pause: Pause
    Volume up: VolumeUp
    Volume down: VolumeDown
    Mute: Mute
    Power: PowerToggle
    On: PowerOn
    Off: PowerOff
    Sleep: Sleep
  inputs:
    HDMI 1: InputHdmi1
  """

  # What a person puts into the Den. Two of its keys have other names in the hub.
  @den %{
    television: """
    type: tv
    hub: remote.den
    hub name: Television
    sound: speaker
    without: OK, Play, Pause
    keys:
      Back: Return
    """,
    box: """
    type: player
    hub: remote.den
    hub name: Box
    without: On, Off, Sleep, Up, OK, Back
    """,
    player: """
    type: apple-tv
    hub: remote.den
    hub name: Player
    input: HDMI 1
    without: Power, On, Off, Sleep
    keys:
      OK: OK
    """,
    speaker: """
    type: speaker
    entity: media_player.den
    """
  }

  @activities %{
    watch_films: """
    hub: remote.den
    hub name: Watch Films
    remote: player
    """,
    watch_tv: """
    hub: remote.den
    hub name: Watch TV
    remote: television
    """
  }

  # What a person puts into the Snug, by the kind of the device: the name of the file, and its type.
  @snug %{
    samsung_tv: {"television", "type: samsung-tv"},
    old_samsung_tv: {"old-television", "type: old-samsung-tv\nwithout: On, Off"},
    apple_tv: {"apple-tv", "type: apple-tv"},
    chromecast: {"chromecast", "type: player"},
    roku: {"roku", "type: roku"}
  }

  # What a person puts into the Barn. Nobody has said yet what is in the last one.
  @barn %{
    "reading-lamp.device" => "type: light\nentity: light.barn_reading_lamp",
    "ceiling.device" => "type: light\nentity: light.barn_ceiling",
    "stairs.device" => "type: light\nentity: light.barn_stairs",
    "christmas-tree.device" => "type: light\nentity: switch.barn_christmas_tree",
    "coffee-machine.device" => "type: switch\nentity: switch.barn_coffee_machine",
    "freezer.device" => "type: switch\nentity: switch.barn_freezer\nask: Off",
    "evening.device" => "type: group\ndevices: reading-lamp, coffee-machine, freezer",
    "gate.device" => "entity: switch.barn_gate"
  }

  # What the lights of the Barn can do, in the words of Home Assistant.
  @lights %{
    "light.barn_reading_lamp" => ["color_temp", "xy"],
    "light.barn_ceiling" => ["brightness"],
    "light.barn_stairs" => ["onoff"]
  }

  using do
    quote do
      import Orac.HouseCase

      alias Orac.House
    end
  end

  def remote, do: @remote
  def speaker, do: @speaker

  @doc """
  The plan of each room that these files describe. A mistake in one of them ends the test.

  Orac reads files once in a while, and a test asks for the same room again and again. So this keeps each answer.
  """
  def plans(files) do
    key = {__MODULE__, files}
    with nil <- :persistent_term.get(key, nil), do: read(key, files)
  end

  defp read(key, files) do
    {[house], mistakes} = Files.read(files)
    if mistakes != [], do: raise(Enum.map_join(mistakes, "\n", &Files.Mistake.message/1))
    plans = Plan.all(house)
    :persistent_term.put(key, plans)
    plans
  end

  @doc "The plan of each room of the made-up house, with which the app starts."
  def made_up do
    {:ok, files} = :orac |> Application.app_dir("priv/made-up-house") |> Files.Folder.read()
    plans(files)
  end

  @doc """
  The Den. `more` has more lines for a file of it, eg `television: "seen by: speaker"` or `watch_films: "before off: Back"`.
  """
  def den(more \\ []) do
    devices = for {name, text} <- @den, do: {"#{name}.device", text <> lines(more[name])}

    activities =
      for {name, text} <- @activities,
          do: {"activities/#{name}.activity", text <> lines(more[name])}

    files =
      for {file, text} <- devices ++ activities, into: %{}, do: {"home/The Den/" <> file, text}

    [den] = files |> Map.put("meta/types/harmony.device", @hub) |> plans()
    den
  end

  @doc """
  A room with no hub, that can have these kinds of device. An Apple TV there is `remote.snug_apple_tv`
  and `media_player.snug_apple_tv`. `more` has more lines for the file of a kind, eg `apple_tv: "input: HDMI"`.
  """
  def snug(kinds \\ [:samsung_tv, :apple_tv, :roku], more \\ []) do
    files =
      for kind <- kinds, {name, text} = @snug[kind], into: %{} do
        entity = "entity: media_player.snug_#{kind}"
        {"home/The Snug/#{name}.device", Enum.join([text, entity, lines(more[kind])], "\n")}
      end

    [snug] = plans(files)
    snug
  end

  @doc """
  The Barn, as the plans of a house with this one room. It has a light for each thing that a light can do, a Christmas tree
  in a plug, a coffee machine, a freezer that asks before its Off, and a group. `more` has more files, by their path.
  """
  def barn(more \\ %{}) do
    files = for {file, text} <- @barn, into: %{}, do: {"home/The Barn/" <> file, text}
    files |> Map.merge(more) |> plans()
  end

  @doc """
  What each thing in the Barn says while it is off. `on` has what those that are on say more, by their entity, eg
  `%{"light.barn_ceiling" => %{"brightness" => 153}}`.
  """
  def barn_reports(on \\ %{}) do
    entities =
      for {_file, text} <- @barn, "entity: " <> entity <- String.split(text, "\n"), do: entity

    Map.new(entities, fn entity ->
      if says = on[entity],
        do: {entity, switched(entity, "on", says)},
        else: {entity, switched(entity, "off")}
    end)
  end

  @doc "What a light or a plug says of itself. `says` is what it says beside that, eg its level."
  def switched(entity, on_or_off, says \\ %{}) do
    can = if ways = @lights[entity], do: %{"supported_color_modes" => ways}, else: %{}
    %{state: on_or_off, attributes: Map.merge(can, says)}
  end

  @doc "What Home Assistant says of a thing while it does not reach it."
  def away, do: %{state: "unavailable", attributes: %{}}

  defp lines(nil), do: ""
  defp lines(text), do: text

  @doc """
  What `Orac.House.State` knows when Home Assistant has said this of its things, eg `%{"light.loft" => "on"}`. A thing says its state, or
  a whole report with `state` and `attributes`.
  """
  def house_that_heard(says) do
    for {entity, says} <- says, reduce: %State{linked?: true} do
      house ->
        report = if is_map(says), do: says, else: %{state: says, attributes: %{}}
        {_actions, house} = State.hear(house, entity, report)
        house
    end
  end

  @doc "The rooms of these plans, when each thing in them says this. With a function, it says what that gives for its entity."
  def rooms_that_say(plans, says) when is_function(says, 1) do
    entities = Enum.flat_map(plans, & &1.entities)
    house = house_that_heard(for entity <- entities, do: {entity, says.(entity)})
    for plan <- plans, do: State.room(house, plan)
  end

  def rooms_that_say(plans, says), do: rooms_that_say(plans, fn _entity -> says end)

  @doc "How a typed text goes to the device of this kind in the Snug."
  def way(kind) do
    [%{keyboard: way}] = snug([kind]).activities
    way
  end

  @doc "A text, as a person typed it."
  def typed(text) do
    {:ok, typed} = TypedText.new(text)
    typed
  end

  @doc """
  What Home Assistant says of a device in the Snug, by its entities. `state` is the one of its
  `media_player`, eg `"idle"`.
  """
  def snug_reports(kind, state, attributes \\ %{})

  # It has no remote in Home Assistant.
  def snug_reports(:chromecast, state, attributes),
    do: [{"media_player.snug_chromecast", %{state: state, attributes: attributes}}]

  def snug_reports(kind, state, attributes) do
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
  `:den` has more lines for the files of the Den, `:rooms` has more rooms, and `:voice` has the voice devices, as
  `Orac.TestPuck.device/1` gives them. `:speaker` is the first word of the speaker. `:answers` says what becomes of each
  action, eg `:by_hand`. `:now` is the moment at which its clock begins, and `:since` keeps since when each thing is on or
  muted.
  """
  def start_house(name, opts \\ []) do
    test = self()
    link = if opts[:answers], do: {opts[:answers], test}, else: test
    plans = [den(Keyword.get(opts, :den, [])) | Keyword.get(opts, :rooms, [])]

    start_supervised!(
      {Server,
       name: name,
       plans: Plan.with_voice(plans, Keyword.get(opts, :voice, [])),
       link: {__MODULE__, link},
       timing: Keyword.get(opts, :timing, []),
       since: opts[:since],
       clock: TestClock.new(:house),
       now: TestClock.now(:house, Keyword.get(opts, :now, ~U[2026-02-03 19:00:00Z]))}
    )

    say(name, {:state, speaker(), Keyword.get(opts, :speaker, speaker_report(30))})
    say(name, {:state, remote(), hub_report(Keyword.get(opts, :activity, "PowerOff"))})
    say(name, :up)
    name
  end

  @doc """
  Orac ends, and it starts again with what it wrote down: since when each thing is on, and what is muted. It gives the name of that book,
  for the option `:since` of the next house. The test needs a folder of its own.
  """
  def since_again(%{module: module, tmp_dir: folder}) do
    for process <- [Server, Since], do: stop_supervised(process)
    name = Module.concat(module, Since)
    start_supervised!({Since, name: name, file: Path.join(folder, "on_since.json")})
    name
  end

  @doc "What the clock of the house shows at this moment. The computer of a test can have any time zone."
  def by_the_clock(moment) do
    moment
    |> DateTime.to_naive()
    |> NaiveDateTime.to_erl()
    |> :calendar.universal_time_to_local_time()
    |> NaiveDateTime.from_erl!()
  end

  @doc "Tells the house what Home Assistant says."
  def say(house, event), do: send(house, {:home_assistant, event})

  # The house itself calls this. An answer that takes a time comes when the test lets that time pass.
  @doc false
  def send_action({answers, test}, action) do
    send(test, {:action, action})

    case answers do
      :by_hand -> :ok
      :says_so -> says_so(action)
      {:done, time} -> say_later(test, {:done, action}, time)
      {:refused, time} -> say_later(test, {:refused, action, "Timeout communicating"}, time)
    end
  end

  def send_action(test, action) do
    say(self(), {:done, action})
    send_action({:by_hand, test}, action)
  end

  defp says_so(%{entity: entity, service: service} = action) do
    way = if service =~ "turn_off", do: "off", else: "on"
    say(self(), {:done, action})
    say(self(), {:state, entity, switched(entity, way)})
    :ok
  end

  defp say_later(test, event, time),
    do: TestClock.later(test, :house, {:home_assistant, event}, time)

  # And this, when the files of the house change.
  @doc false
  def follow({_answers, test}, plans), do: follow(test, plans)

  def follow(test, plans) do
    send(test, {:follow, plans})
    :ok
  end

  @doc "The actions that the house sent since the last time that the test asked, in order."
  def sent do
    receive do
      {:action, action} -> [action | sent()]
    after
      0 -> []
    end
  end

  @doc "Each action as its entity, and what this one gets: the command of a remote, or else the service."
  def what_each_gets(actions),
    do: for(action <- actions, do: {action.entity, action.data[:command] || action.service})

  @doc """
  What the house told this test that a device did not take, since the last time that the test asked: the target
  and the key of a press, or `:push` with the room and the tile, and then the name of the device.
  """
  def not_taken do
    receive do
      {:not_taken, target, key, device} -> [{target, key, device} | not_taken()]
      {:push_not_taken, room, tile, device} -> [{:push, room, tile, device} | not_taken()]
    after
      0 -> []
    end
  end

  @doc "What a link says next of the areas and the things of Home Assistant, when this test is its house."
  def inventory do
    assert_receive {:home_assistant, {:inventory, inventory}}
    inventory
  end

  @doc "Drops the rooms that the house has told this test until now."
  def forget_rooms do
    receive do
      {:rooms, _rooms} -> forget_rooms()
    after
      0 -> :ok
    end
  end

  @doc "Lets this many milliseconds pass for the house."
  def pass(house, time), do: TestClock.pass(:house, house, time, fn -> House.rooms(house) end)

  @doc """
  The log of the tests has only warnings. Until the end of this test, it has more of `module`. Only one file of tests can do
  that for a module, because two of them run at the same time.
  """
  def log_from(module, level) do
    Logger.put_module_level(module, level)
    on_exit(fn -> Logger.delete_module_level(module) end)
  end

  @doc "The same for all modules at once. Only a file of tests that runs alone can do that."
  def log_from(level) do
    before = Logger.level()
    on_exit(fn -> Logger.configure(level: before) end)
    Logger.configure(level: level)
  end

  @doc "The state of each tile of a room, by the last part of its id."
  def tiles(room), do: Map.new(room.tiles, &{Path.basename(&1.id), &1.state})
end
