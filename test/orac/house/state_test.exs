defmodule Orac.House.StateTest do
  use Orac.HouseCase, async: true

  alias Orac.House.{Device, Key, Panel, Plan, Room, State, TypedText}

  describe "the room" do
    test "success: a screen shows the activity that starts, then runs, with its keys" do
      starting = heard(hub_report("Watch Films", "Watch Films"))
      running = hear(starting, remote(), hub_report("Watch Films"))

      assert %{name: "Watch Films", state: :changing, keys: early} = room(starting).remote
      assert early == [:volume_up, :volume_down, :mute]

      assert %{name: "Watch Films", state: :on, keys: keys} = room(running).remote

      assert keys == [
               :up,
               :ok,
               :back,
               :volume_up,
               :volume_down,
               :mute,
               :play,
               :pause,
               :play_pause
             ]

      assert %{"watch-films" => :on, "watch-tv" => :off, "off" => :off} = tiles(room(running))
    end

    test "success: a room that is off has its off tile on, and no remote" do
      room = room(heard(hub_report("PowerOff")))
      assert %Room{answering?: true, remote: nil} = room
      assert %{"off" => :on, "watch-films" => :off, "watch-tv" => :off} = tiles(room)
    end

    test "invariant: the remote has the same name as the tile that is on" do
      room = room(running("Watch Films"))
      assert [%{name: name}] = Enum.filter(room.tiles, &(&1.state == :on))
      assert room.remote.name == name
    end

    test "invariant: a hub that goes away leaves the last known activity on the screen" do
      gone =
        hear(running("Watch Films"), remote(), %{state: "unavailable", attributes: %{}})

      assert %Room{answering?: false, remote: %{name: "Watch Films", state: :on}} = room(gone)
    end

    test "failure: a hub that Home Assistant has no more does the same" do
      gone = miss(running("Watch Films"), remote())
      assert %Room{answering?: false, remote: %{name: "Watch Films", state: :on}} = room(gone)
    end

    test "failure: a room whose hub never came does not answer, and nothing runs there" do
      missing = miss(%State{linked?: true}, remote())
      assert %Room{answering?: false, remote: nil, volume: nil} = room(missing)
    end

    # Each integration of Home Assistant writes there what it wants.
    test "invariant: a report with something else in it than usual stops no room" do
      usual = %{
        "supported_features" => 152_449,
        "source_list" => ["HDMI 1"],
        "volume_level" => 0.3,
        "is_volume_muted" => false,
        "media_title" => "A film",
        "supported_color_modes" => ["color_temp", "hs"],
        "color_mode" => "hs",
        "brightness" => 128,
        "color_temp_kelvin" => 3000,
        "min_color_temp_kelvin" => 2000,
        "max_color_temp_kelvin" => 6500,
        "hs_color" => [30, 60]
      }

      # One of them is odd, or all are, or only the two ends of a scale.
      odd = fn names, value -> Map.merge(usual, Map.new(names, &{&1, value})) end
      ends = ["min_color_temp_kelvin", "max_color_temp_kelvin"]
      which = [Map.keys(usual), ends | for(name <- Map.keys(usual), do: [name])]
      plans = [hd(barn()), snug([:samsung_tv]), snug([:chromecast])]

      for names <- which,
          value <- [nil, 1.0e300, "2000", [], ["a", 7], %{}, true],
          says <- ["on", "off"],
          plan <- plans do
        report = %{state: says, attributes: odd.(names, value)}
        state = Enum.reduce(plan.entities, %State{linked?: true}, &hear(&2, &1, report))
        assert State.room(state, plan).name == plan.name
      end
    end

    test "success: each device says what it is, and what its type builds on" do
      devices = room(running("Watch Films")).devices
      assert Map.new(devices, &{&1.name, &1.is})["Player"] == ["apple-tv", "player"]
      assert Map.new(devices, &{&1.name, &1.is})["Television"] == ["tv"]
    end

    # So a page that shows a device does not have to know its kind.
    test "invariant: what a hub reaches answers as long as the hub does, and a speaker answers for itself" do
      away = %{state: "unavailable", attributes: %{}}
      answers = running("Watch Films")
      gone = miss(answers, remote())
      silent = hear(gone, speaker(), away)

      for {house, states} <- [
            {answers, %{"Television" => nil, "Player" => nil, "Speaker" => nil}},
            {hear(answers, speaker(), away),
             %{"Television" => nil, "Player" => nil, "Speaker" => :no_answer}},
            {gone, %{"Television" => :no_answer, "Player" => :no_answer, "Speaker" => nil}},
            {silent,
             %{"Television" => :no_answer, "Player" => :no_answer, "Speaker" => :no_answer}}
          ] do
        assert states == Map.new(room(house).devices, &{&1.name, &1.state}) |> Map.delete("Box")
      end
    end

    # A page can then say which of the two is away.
    test "success: a room whose hub is away still says that Home Assistant answers" do
      gone = miss(running("Watch Films"), remote())
      assert %Room{answering?: false, linked?: true} = room(gone)
      assert %Room{answering?: false, linked?: false} = room(%{gone | linked?: false})
    end

    test "success: the volume is what the speaker says" do
      assert room(running("Watch Films", speaker_report(29, true))).volume == %{
               level: 29,
               muted?: true
             }
    end

    test "invariant: a key is on the screen when a press of it is accepted, and only then" do
      quiet = running("Watch Films")
      {:ok, _actions, pushed} = State.push(quiet, den(), "home/the-den/watch-tv")
      turning_off = heard(hub_report("PowerOff", "PowerOff"))
      silent = running("Watch TV", %{state: "unavailable", attributes: %{}})
      gone = hear(quiet, remote(), %{state: "unavailable", attributes: %{}})
      unlinked = %{quiet | linked?: false}
      {[_key], off_waits} = push_off()

      for state <- [quiet, pushed, turning_off, off_waits, silent, gone, unlinked, %State{}],
          {of, shown} <- shown_keys(room(state)) do
        accepted = Enum.filter(Key.all(), &match?({:ok, _, _}, State.key(state, den(), of, &1)))
        assert {of, accepted} == {of, shown}
      end
    end

    test "failure: a speaker that never answered, or that went away, has no volume and no keys" do
      away = %{state: "unavailable", attributes: %{}}
      never = running("Watch Films", away)
      gone = hear(running("Watch Films"), speaker(), away)

      for silent <- [room(never), room(gone)] do
        assert %Room{volume: nil, remote: %{keys: [:up, :ok, :back, :play, :pause, :play_pause]}} =
                 silent

        assert %{keys: [], volume: nil} = device(silent, "home/the-den/speaker")
      end
    end

    test "success: a device shows the keys that it has, also while the room is off" do
      sound = [:volume_up, :volume_down, :mute]
      keys = [:up, :back] ++ sound ++ [:channel_up, :power_on, :power_off, :sleep, :input_hdmi_1]

      assert device(room(heard(hub_report("PowerOff"))), "home/the-den/television") == %Device{
               id: "home/the-den/television",
               name: "Television",
               is: ["tv"],
               has: keys,
               keys: keys,
               asks: [],
               claude_asks: [:power_off, :sleep],
               starts: [:channel_up, :power_on, :input_hdmi_1],
               off?: false,
               volume: %{level: 30, muted?: false},
               panel: %Panel{
                 rows: [
                   [
                     {:key, :power_on, "On"},
                     {:key, :power_off, "Off"},
                     {:key, :sleep, "Sleep"},
                     {:key, :input_hdmi_1, "HDMI 1"}
                   ],
                   [{:block, :remote}]
                 ]
               }
             }
    end

    test "invariant: each thing has a panel, also while the room is off and while an activity starts" do
      off = room(heard(hub_report("PowerOff")))
      starting = room(heard(hub_report("Watch TV", "Watch TV")))

      assert device(off, "home/the-den/speaker").panel == %Panel{rows: [[{:block, :volume}]]}
      assert starting.remote.panel == %Panel{rows: [[{:block, :remote}]]}

      for room <- [off, starting] do
        assert [first, others] = room.panel.rows
        assert first == for(%{id: id} <- room.tiles, do: {:tile, id, nil})
        assert others == for(%{id: id} <- room.devices, do: {:tile, id, nil})
      end
    end

    # So each key of the remote keeps its place and its button.
    test "invariant: an activity has the same keys, also while it starts" do
      starting = room(heard(hub_report("Watch TV", "Watch TV"))).remote
      running = room(running("Watch TV")).remote
      assert starting.has == running.has
      assert :up in starting.has and :up not in starting.keys
    end

    test "invariant: a device has the same keys, also while they do not work" do
      off = room(heard(hub_report("PowerOff")))
      starting = room(heard(hub_report("Watch TV", "Watch TV")))
      silent = room(running("Watch TV", %{state: "unavailable", attributes: %{}}))

      for %{id: id, has: has} <- off.devices, room <- [starting, silent] do
        assert %{has: ^has} = device(room, id)
      end

      assert %{keys: [:volume_up, :volume_down, :mute]} =
               device(starting, "home/the-den/television")

      assert %{has: [:volume_up, :volume_down, :mute], keys: []} =
               device(silent, "home/the-den/speaker")
    end

    test "success: the speaker is a device too, with the volume of the room" do
      room = room(heard(hub_report("PowerOff"), speaker_report(29, true)))

      assert %{keys: [:volume_up, :volume_down, :mute], volume: volume} =
               device(room, "home/the-den/speaker")

      assert volume == %{level: 29, muted?: true}
    end
  end

  describe "a push" do
    test "success: a tile changes until the hub answers, and the other activity goes off" do
      assert {:ok, [%{service: "remote.turn_on", data: %{activity: "Watch TV"}}], asked} =
               State.push(running("Watch Films"), den(), "home/the-den/watch-tv")

      assert %{"watch-tv" => :changing, "watch-films" => :off} = tiles(room(asked))
    end

    test "success: a push on the activity that runs turns its television on, and no more" do
      state = running("Watch Films")
      assert {:ok, [action], ^state} = State.push(state, den(), "home/the-den/watch-films")
      assert %{data: %{device: "Television", command: "PowerOn"}} = action
    end

    test "success: a push on off in a room that is off turns its television off, and no more" do
      state = heard(hub_report("PowerOff"))
      assert {:ok, [action], pushed} = State.push(state, den(), "home/the-den/off")
      assert %{pushed | off: state.off} == state
      assert %{data: %{device: "Television", command: "PowerOff"}} = action
    end

    test "success: some time after the hub's own off, the television gets its key for off again" do
      off = turned_off()
      assert %{"off" => :on} = tiles(room(off))
      assert {[again], state} = State.give_up(off, remote())
      assert %{data: %{device: "Television", command: "PowerOff"}} = again
      assert state == running("PowerOff")
    end

    test "invariant: what happens next in the room takes that key back" do
      {:ok, [_turn_on], pushed} = State.push(turned_off(), den(), "home/the-den/watch-tv")

      {:ok, [_action], used} =
        State.key(turned_off(), den(), "home/the-den/television", :power_on)

      by_a_harmony_remote =
        turned_off()
        |> hear(remote(), hub_report("Watch TV", "Watch TV"))
        |> hear(remote(), hub_report("Watch TV"))

      for state <- [pushed, used, by_a_harmony_remote],
          do: assert({[], _state} = State.give_up(state, remote()))
    end

    test "failure: that key goes out only when the hub is there at that moment" do
      away = hear(turned_off(), remote(), away())
      back = hear(away, remote(), hub_report("PowerOff"))
      assert {[], _state} = State.give_up(away, remote())
      assert {[_again], _state} = State.give_up(back, remote())
    end

    test "invariant: only a push on off in the app has something to send afterwards" do
      {:ok, [_turn_on], pushed} =
        State.push(running("Watch Films"), den(), "home/the-den/watch-tv")

      assert hear(pushed, remote(), hub_report("Watch TV")) == running("Watch TV")

      by_a_harmony_remote = hear(starting("PowerOff"), remote(), hub_report("PowerOff"))
      assert by_a_harmony_remote == running("PowerOff")
    end

    test "success: a push while another activity starts goes out at the end of that start" do
      asked = pushed(starting("Watch Films"), "home/the-den/watch-tv")
      {[turn_on], films_run} = State.hear(asked, remote(), hub_report("Watch Films"))
      tv_starts = hear(films_run, remote(), hub_report("Watch TV", "Watch TV"))
      tv_runs = hear(tv_starts, remote(), hub_report("Watch TV"))

      assert %{service: "remote.turn_on", data: %{activity: "Watch TV"}} = turn_on
      states = Enum.map([asked, films_run, tv_starts, tv_runs], &tiles(room(&1)))
      assert Enum.map(states, & &1["watch-tv"]) == [:changing, :changing, :changing, :on]
      assert Enum.map(states, & &1["watch-films"]) == [:off, :off, :off, :off]
    end

    test "success: the second of two quick pushes waits before the hub says anything" do
      {:ok, [_turn_on], first} =
        State.push(heard(hub_report("PowerOff")), den(), "home/the-den/watch-films")

      films_start =
        first
        |> pushed("home/the-den/watch-tv")
        |> hear(remote(), hub_report("Watch Films", "Watch Films"))

      assert %{"watch-tv" => :changing, "watch-films" => :off} = tiles(room(films_start))
    end

    test "invariant: of the pushes that wait for a hub, only the newest goes out" do
      asked =
        "Watch Films"
        |> starting()
        |> pushed("home/the-den/watch-tv")
        |> pushed("home/the-den/off")

      {actions, state} = State.hear(asked, remote(), hub_report("Watch Films"))

      assert [%{service: "remote.turn_off"}] = actions
      assert %{"off" => :changing, "watch-tv" => :off, "watch-films" => :off} = tiles(room(state))
    end

    test "success: a push on the activity that starts takes back the push that waits" do
      starting = starting("Watch Films")
      tv_waits = pushed(starting, "home/the-den/watch-tv")
      assert State.push(tv_waits, den(), "home/the-den/watch-films") == {:ok, [], starting}
    end

    test "success: it does so also before the hub names that activity" do
      {:ok, [_turn_on], sent} = State.push(running("Watch TV"), den(), "home/the-den/watch-films")
      off_waits = pushed(sent, "home/the-den/off")
      assert State.push(off_waits, den(), "home/the-den/watch-films") == {:ok, [], sent}
    end

    test "success: a push that waits needs nothing more when a Harmony remote did the same" do
      tv_runs =
        "Watch Films"
        |> starting()
        |> pushed("home/the-den/watch-tv")
        |> hear(remote(), hub_report("Watch TV", "Watch TV"))
        |> hear(remote(), hub_report("Watch TV"))

      assert tv_runs == running("Watch TV")
    end

    test "success: when somebody takes an activity out of the files, a push on it ends" do
      without_tv =
        update_in(den().tiles, &Enum.reject(&1, fn tile -> tile.name == "Watch TV" end))

      {:ok, [_turn_on], sent} = State.push(running("Watch Films"), den(), "home/the-den/watch-tv")
      waits = pushed(starting("Watch Films"), "home/the-den/watch-tv")

      assert State.keep(sent, [without_tv]) == running("Watch Films")
      assert State.keep(waits, [without_tv]) == starting("Watch Films")
      assert for(state <- [sent, waits], do: State.keep(state, [den()])) == [sent, waits]
    end

    test "failure: a push that nobody answers shows on its tile, and the old activity stays" do
      {:ok, _actions, asked} = State.push(running("Watch Films"), den(), "home/the-den/watch-tv")
      assert %{"watch-tv" => :failed, "watch-films" => :on} = tiles(room(given_up(asked)))
    end

    test "failure: a start that never ends counts as over, and the push behind it gets its turn" do
      asked = pushed(starting("Watch Films"), "home/the-den/watch-tv")
      {[turn_on], sent} = State.give_up(asked, remote())

      assert %{service: "remote.turn_on", data: %{activity: "Watch TV"}} = turn_on
      assert %{"watch-tv" => :changing, "watch-films" => :off} = tiles(room(sent))
      assert %{"watch-tv" => :failed, "watch-films" => :on} = tiles(room(given_up(sent)))
    end

    test "failure: a push that the hub never answers makes way for the one behind it" do
      {:ok, [_turn_on], sent} = State.push(running("Watch Films"), den(), "home/the-den/watch-tv")
      {actions, state} = sent |> pushed("home/the-den/off") |> State.give_up(remote())

      assert [%{service: "remote.turn_off"}] = actions
      assert %{"off" => :changing, "watch-tv" => :off} = tiles(room(state))
    end

    test "failure: a push that Home Assistant refuses makes way for the one behind it" do
      {:ok, [turn_on], sent} = State.push(running("Watch Films"), den(), "home/the-den/watch-tv")
      {actions, state} = sent |> pushed("home/the-den/off") |> State.refuse(turn_on)

      assert [%{service: "remote.turn_off"}] = actions
      assert %{"off" => :changing, "watch-tv" => :off} = tiles(room(state))
    end

    test "success: a push back to what still runs needs nothing after a push that failed" do
      {:ok, [turn_on], sent} = State.push(running("Watch Films"), den(), "home/the-den/watch-tv")
      films_wait = pushed(sent, "home/the-den/watch-films")
      assert State.refuse(films_wait, turn_on) == {[], running("Watch Films")}
      assert State.give_up(films_wait, remote()) == {[], running("Watch Films")}
    end

    test "success: a push that waits goes out when its hub was away and is back" do
      away =
        "Watch Films" |> starting() |> pushed("home/the-den/watch-tv") |> hear(remote(), away())

      {actions, _state} = State.hear(away, remote(), hub_report("Watch Films"))
      assert [%{service: "remote.turn_on", data: %{activity: "Watch TV"}}] = actions
    end

    test "failure: a push that waits for a hub that stays away fails, and never goes out" do
      away =
        "Watch Films" |> starting() |> pushed("home/the-den/watch-tv") |> hear(remote(), away())

      the_start_is_over = given_up(away)
      failed = given_up(the_start_is_over)

      assert %{"watch-tv" => :changing} = tiles(room(the_start_is_over))
      assert %{"watch-tv" => :failed} = tiles(room(failed))
      assert {[], _state} = State.hear(failed, remote(), hub_report("Watch Films"))
    end

    test "success: another activity that starts clears the failure" do
      {:ok, _actions, asked} = State.push(running("Watch Films"), den(), "home/the-den/watch-tv")

      off = asked |> given_up() |> hear(remote(), hub_report("PowerOff", "PowerOff"))

      assert %{"watch-tv" => :off, "off" => :changing} = tiles(room(off))
    end

    test "success: an activity that starts after all clears the failure" do
      {:ok, _actions, asked} = State.push(running("Watch Films"), den(), "home/the-den/watch-tv")

      late = asked |> given_up() |> hear(remote(), hub_report("Watch TV", "Watch TV"))

      assert %{"watch-tv" => :changing, "watch-films" => :off} = tiles(room(late))
    end

    test "failure: a room that does not answer refuses a push" do
      assert State.push(%State{}, den(), "home/the-den/watch-tv") == {:error, :no_answer}
    end

    test "failure: a tile that the room does not have is refused" do
      assert State.push(running("Watch Films"), den(), "watch_paint") == {:error, :unknown_tile}
    end
  end

  describe "a hub that says late that its activity runs" do
    test "success: the activity counts as started some time after Home Assistant is done" do
      assert %{"watch-films" => :changing} = tiles(room(done_with("home/the-den/watch-films")))
      assert room(late("home/the-den/watch-films")) == room(running("Watch Films"))
    end

    test "invariant: until then it is on its way, and the hub takes no key" do
      assert room(done_with("home/the-den/watch-films")) == room(starting("Watch Films"))
      assert State.key(done_with("home/the-den/watch-films"), den(), :up) == {:error, :changing}
    end

    test "success: nothing is left of it when the hub has said it, in time or late" do
      for state <- [done_with("home/the-den/watch-films"), late("home/the-den/watch-films")],
          do: assert(hear(state, remote(), hub_report("Watch Films")) == running("Watch Films"))
    end

    test "invariant: the time for it does nothing when the hub has said it in that time" do
      in_time =
        "home/the-den/watch-films" |> done_with() |> hear(remote(), hub_report("Watch Films"))

      assert State.give_up(in_time, {:last_word, remote()}) == {[], in_time}
    end

    test "invariant: a push on another activity, or on off, waits until the hub has said it" do
      for {tile, service} <- [
            {"home/the-den/watch-tv", "remote.turn_on"},
            {"home/the-den/off", "remote.turn_off"}
          ] do
        waits = pushed(late("home/the-den/watch-films"), tile)
        pushed = Path.basename(tile)
        assert %{^pushed => :changing, "watch-films" => :off} = tiles(room(waits))
        assert {[action], _state} = State.hear(waits, remote(), hub_report("Watch Films"))
        assert action.service == service
      end
    end

    test "invariant: that push has no time of its own, only the one for the whole start" do
      late = late("home/the-den/watch-films")
      waits = pushed(late, "home/the-den/watch-tv")
      assert State.waits(waits) == State.waits(late)
      assert {[%{data: %{activity: "Watch TV"}}], _state} = State.give_up(waits, remote())
    end

    test "invariant: while a push waits, the hub takes no key, from each page" do
      waits = pushed(late("home/the-den/watch-films"), "home/the-den/watch-tv")

      for {of, key} <- [
            {:activity, :up},
            {"home/the-den/player", :ok},
            {"home/the-den/television", :power_on}
          ],
          do: assert(State.key(waits, den(), of, key) == {:error, :changing})
    end

    test "success: a push on the activity that runs takes that one back" do
      late = late("home/the-den/watch-films")

      assert late
             |> pushed("home/the-den/watch-tv")
             |> State.push(den(), "home/the-den/watch-films") == {:ok, [], late}
    end

    test "success: a push on it turns its television on, as when the hub has said it" do
      late = late("home/the-den/watch-films")

      assert {:ok, [%{data: %{command: "PowerOn"}}], ^late} =
               State.push(late, den(), "home/the-den/watch-films")
    end

    test "invariant: a hub that says once more that it starts it changes nothing" do
      {:ok, [_pause], paused} = State.key(late("home/the-den/watch-films"), den(), :pause)

      for state <- [
            done_with("home/the-den/watch-films"),
            late("home/the-den/watch-films"),
            paused
          ],
          do: assert(hear(state, remote(), hub_report("Watch Films", "Watch Films")) == state)
    end

    test "invariant: another activity from a Harmony remote is a new start" do
      report = hub_report("Watch TV", "Watch TV")

      for state <- [done_with("home/the-den/watch-films"), late("home/the-den/watch-films")],
          do: assert(hear(state, remote(), report) == starting("Watch TV"))
    end

    test "invariant: a hub that goes away and is back has still to say it" do
      for state <- [done_with("home/the-den/watch-films"), late("home/the-den/watch-films")] do
        back =
          state
          |> hear(remote(), away())
          |> hear(remote(), hub_report("Watch Films", "Watch Films"))

        assert back == state
      end
    end

    test "failure: a start that never ends counts as over for good after its own time" do
      for state <- [done_with("home/the-den/watch-films"), late("home/the-den/watch-films")],
          do: assert(State.give_up(state, remote()) == {[], running("Watch Films")})
    end

    test "invariant: Home Assistant is done with something else, so that says nothing" do
      {:ok, %{action: films}} = Plan.tile(den(), "home/the-den/watch-films")
      {:ok, %{action: off}} = Plan.tile(den(), "home/the-den/off")
      {:ok, [key], _state} = State.key(running("Watch Films"), den(), :up)

      for {state, action} <- [
            {running("Watch Films"), films},
            {starting("Watch TV"), films},
            {starting("Watch Films"), key},
            {starting("PowerOff"), off}
          ],
          do: assert(State.done(state, action) == state)
    end

    test "invariant: the app sends no key by itself before the hub has said it" do
      for plan <- [follows(), toggles()] do
        late = late("home/the-den/watch-films", running("PowerOff"), plan)
        assert {{:sign, _tile}, "Watch Films"} = State.waits(late)[remote()]
        assert all_that_follows(late) == all_that_follows(started())
      end
    end

    test "invariant: a key for the television ends that, as it does later" do
      late = late("home/the-den/watch-films", running("PowerOff"), follows())
      {:ok, [_action], used} = State.key(late, follows(), "home/the-den/television", :up)
      assert all_that_follows(used) == {[], running("Watch Films")}
    end
  end

  describe "a push after which the television stays off" do
    test "success: with no sign from the speaker, the television gets its key for on" do
      assert {["PowerOn"], _state} = time_over(started())
    end

    test "invariant: it gets that key twice at most, and then nothing" do
      assert all_that_follows(started()) == {["PowerOn", "PowerOn"], running("Watch Films")}
    end

    test "success: when it comes on by one of them, the key for its input follows, and that is all" do
      for times <- 1..2 do
        assert {["InputHdmi1"], last} = times |> turned_on() |> television_on() |> time_over()
        assert last == running("Watch Films", television_report(30))
      end
    end

    test "success: with no key for its input, nothing follows" do
      {["PowerOn"], state} = time_over(started(running("PowerOff"), "home/the-den/watch-tv"))
      assert {[], last} = state |> television_on() |> time_over()
      assert last == running("Watch TV", television_report(30))
    end

    test "invariant: a television that comes on by the hub gets nothing, whenever that is" do
      {:ok, [_turn_on], pushed} =
        State.push(running("PowerOff"), follows(), "home/the-den/watch-films")

      starting = hear(pushed, remote(), hub_report("Watch Films", "Watch Films"))

      on =
        for state <- [television_on(pushed), television_on(starting)],
            do: hear(state, remote(), hub_report("Watch Films"))

      for state <- [television_on(started()) | on],
          do: assert(state == running("Watch Films", television_report(30)))
    end

    test "invariant: while the speaker still shows it from before, it gets the key for on once" do
      off = running("PowerOff", television_report(30))
      assert {["PowerOn"], last} = time_over(started(off))
      assert last == running("Watch Films", television_report(30))
    end

    test "invariant: a report that it still shows it is no sign that it came on" do
      state = started(running("PowerOff", television_report(30)))
      assert {["PowerOn"], _last} = state |> hear(speaker(), television_report(20)) |> time_over()
    end

    test "invariant: the speaker of another room is no sign either" do
      for state <- [started(), turned_on(1)] do
        another = hear(state, "media_player.attic", speaker_report(30))
        another = hear(another, "media_player.attic", television_report(30))
        assert {["PowerOn"], _state} = time_over(another)
      end
    end

    test "failure: so it does while the speaker is away" do
      assert {["PowerOn"], last} = started() |> hear(speaker(), away()) |> time_over()
      assert State.waits(last) == %{}
    end

    test "invariant: from another activity, a television that plays gets nothing" do
      plays = running("Watch TV", television_report(30))
      assert started(plays) == running("Watch Films", television_report(30))
    end

    test "success: from another activity, one that the speaker does not show gets the keys" do
      assert {["PowerOn"], _state} = time_over(started(running("Watch TV")))
    end

    test "invariant: whatever happens next in the room ends it, at each moment" do
      for state <- at_each_moment() ++ around_the_toggle() do
        {:ok, [%{service: "remote.turn_off"}], off} =
          State.push(state, follows(), "home/the-den/off")

        {:ok, [%{service: "remote.turn_on"}], another} =
          State.push(state, follows(), "home/the-den/watch-tv")

        by_a_harmony_remote =
          state
          |> hear(remote(), hub_report("Watch TV", "Watch TV"))
          |> hear(remote(), hub_report("Watch TV"))

        for next <- [off, another, by_a_harmony_remote],
            do: assert({[], _state} = time_over(next))
      end
    end

    test "invariant: a key for that television ends it, from each page" do
      for state <- at_each_moment() ++ around_the_toggle(),
          {of, key} <- [{"home/the-den/television", :power_off}, {"home/the-den/television", :up}] do
        {:ok, [_action], used} = State.key(state, follows(), of, key)
        assert State.waits(used) == %{}
      end

      by_its_own_activity = started(running("PowerOff"), "home/the-den/watch-tv")
      {:ok, [_action], used} = State.key(by_its_own_activity, follows(), :up)
      assert State.waits(used) == %{}
    end

    test "invariant: the keys for another device leave it as it is" do
      for state <- at_each_moment() do
        {:ok, [_to_the_player], used} = State.key(state, follows(), :ok)
        {:ok, [_to_the_box], used} = State.key(used, follows(), "home/the-den/box", :pause)
        {sent, _state} = time_over(state)
        assert {^sent, _state} = time_over(used)
      end
    end

    test "invariant: a break in the link to Home Assistant ends it, also when it is short" do
      for state <- at_each_moment() ++ around_the_toggle() do
        {[], broken} = State.link(state, false)
        {[], back} = State.link(broken, true)
        assert State.waits(back) == %{}
      end
    end

    test "invariant: so does a break during the start" do
      {:ok, [_turn_on], pushed} =
        State.push(running("PowerOff"), follows(), "home/the-den/watch-films")

      {[], back} = State.link(pushed, true)
      assert back |> hear(remote(), hub_report("Watch Films")) |> State.waits() == %{}
    end

    test "failure: nothing goes out while the hub is away, or later" do
      for state <- at_each_moment() ++ around_the_toggle() do
        assert {[], last} = state |> hear(remote(), away()) |> time_over()
        assert {[], _state} = last |> hear(remote(), hub_report("Watch Films")) |> time_over()
      end
    end

    test "invariant: an activity that a Harmony remote starts gets nothing" do
      started =
        running("PowerOff")
        |> hear(remote(), hub_report("Watch Films", "Watch Films"))
        |> hear(remote(), hub_report("Watch Films"))

      assert State.waits(started) == %{}
    end

    test "invariant: another report of the speaker is no sign of it" do
      state = turned_on(1)
      assert state |> hear(speaker(), speaker_report(20)) |> State.waits() == State.waits(state)
    end

    test "success: the tile shows what the hub does, and the keys of the room work" do
      for state <- at_each_moment() do
        assert %{"watch-films" => :on} = tiles(State.room(state, follows()))
        assert {:ok, [_action], _state} = State.key(state, follows(), :ok)
      end
    end
  end

  describe "a push on the activity that runs, with a speaker that shows the television" do
    test "success: the keys for on and for the input go out at once" do
      for speaker <- [speaker_report(30), television_report(30)],
          do: assert({["PowerOn", "InputHdmi1"], _state} = push(running("Watch Films", speaker)))
    end

    test "invariant: nothing follows when the television plays" do
      {_sent, state} = push(running("Watch Films", television_report(30)))
      assert State.waits(state) == %{}
    end

    test "success: with no sign, it goes on as the first push, with two keys for on in all" do
      {_sent, state} = push(running("Watch Films"))
      assert all_that_follows(state) == {["PowerOn"], running("Watch Films")}
    end

    test "invariant: during the first push, it is the next key for on, and never one less" do
      for {before, then_come} <- [{0, 1}, {1, 0}, {2, 0}] do
        {["PowerOn", "InputHdmi1"], state} =
          push(if(before == 0, do: started(), else: turned_on(before)))

        {sent, _last} = all_that_follows(state)
        assert {before, sent} == {before, List.duplicate("PowerOn", then_come)}
      end
    end

    test "failure: while the speaker is away, nothing follows, also not from the first push" do
      for state <- [started(), turned_on(1), running("Watch Films")] do
        {["PowerOn", "InputHdmi1"], state} = state |> hear(speaker(), away()) |> push()
        assert State.waits(state) == %{}
      end
    end

    test "success: when the television comes on, it gets the key for its input again" do
      {_sent, state} = push(running("Watch Films"))
      assert {["InputHdmi1"], _state} = state |> television_on() |> time_over()
    end

    test "invariant: it does not take back the key for the input that is still to come" do
      {["PowerOn", "InputHdmi1"], state} = 1 |> turned_on() |> television_on() |> push()
      assert {["InputHdmi1"], _state} = time_over(state)
    end
  end

  describe "a television that sleeps through its key for on" do
    test "success: after a long time off, its one key for on and off is the last one, and goes out once" do
      assert all_that_follows(started(long_off(), "home/the-den/watch-films", toggles())) ==
               {["PowerOn", "PowerOn", "PowerToggle"], running("Watch Films")}
    end

    test "success: when it comes on by that key, the key for its input follows, and that is all" do
      {["PowerToggle"], state} = time_over(asleep())
      assert {["InputHdmi1"], last} = state |> television_on() |> time_over()
      assert last == running("Watch Films", television_report(30))
    end

    test "invariant: when it comes on before that key, the key does not go out" do
      for state <- [asleep(), started(long_off(), "home/the-den/watch-films", toggles())] do
        {sent, _last} = state |> television_on() |> all_that_follows()
        refute "PowerToggle" in sent
      end
    end

    test "invariant: a room that is off for a short time only does not get it" do
      assert {[], last} = time_over(asleep(running("PowerOff")))
      assert last == running("Watch Films")
    end

    test "invariant: a room that is not off does not get it" do
      runs = hear(long_off(), remote(), hub_report("Watch TV"))
      assert {[], _last} = time_over(asleep(runs))
    end

    test "invariant: from when somebody turns something off there, the room is off for a short time" do
      {:ok, [_off], by_the_tile} = State.push(long_off(), toggles(), "home/the-den/off")

      by_a_key =
        for {of, key} <- [
              {"home/the-den/television", :power_off},
              {"home/the-den/television", :sleep},
              {"home/the-den/box", :power},
              {"home/the-den/box", "Good night"}
            ] do
          {:ok, [_action], state} = State.key(long_off(), toggles(), of, key)
          state
        end

      for state <- [by_the_tile | by_a_key], do: assert({[], _last} = time_over(asleep(state)))
    end

    test "invariant: each of those is a new time to wait for" do
      {waits, _state} =
        Enum.map_reduce(1..5, running("PowerOff"), fn _time, state ->
          {:ok, [_off], next} = State.push(state, toggles(), "home/the-den/off")
          {State.waits(state), next}
        end)

      assert waits == Enum.uniq(waits)
    end

    test "success: a key that turns nothing off leaves the room as long off as it was" do
      {:ok, [_action], state} =
        State.key(long_off(), toggles(), "home/the-den/speaker", :volume_up)

      assert {["PowerToggle"], _state} = time_over(asleep(state))
    end

    test "invariant: what the app did not see does not count as off" do
      off = hub_report("PowerOff")
      {[], no_link} = State.link(long_off(), false)
      {[], link_again} = no_link |> hear(remote(), off) |> State.link(true)
      hub_again = long_off() |> hear(remote(), away()) |> hear(remote(), off)
      hub_found = long_off() |> miss(remote()) |> hear(remote(), off)

      for state <- [link_again, hub_again, hub_found],
          do: assert({[], _last} = time_over(asleep(state)))
    end

    test "success: another word of the hub that it is off changes nothing" do
      state = hear(long_off(), remote(), hub_report("PowerOff"))
      assert {["PowerToggle"], _state} = time_over(asleep(state))
    end

    test "invariant: after somebody uses the room, only the keys for on go out" do
      for state <- since_the_push(), use <- uses() do
        {sent, _last} = all_that_follows(use.(state))
        {without, _last} = all_that_follows(state)
        assert sent == without -- ["PowerToggle"]
      end
    end

    test "success: what somebody used before the push does not count" do
      [use | _more] = uses()
      off = hub_report("PowerOff")
      state = asleep() |> use.() |> hear(remote(), off) |> long_off()
      assert {["PowerToggle"], _state} = time_over(asleep(state))
    end

    test "invariant: the end of the short time says nothing about a room that is on" do
      runs = running("Watch TV")
      assert State.give_up(runs, {:off, remote()}) == {[], runs}
    end

    test "invariant: so it is after a push on another activity that the person takes back" do
      {:ok, [_turn_on], pushed} = State.push(long_off(), toggles(), "home/the-den/watch-films")
      starting = hear(pushed, remote(), hub_report("Watch Films", "Watch Films"))

      for state <- [pushed, starting] do
        {:ok, [], another} = State.push(state, toggles(), "home/the-den/watch-tv")
        {:ok, [], back} = State.push(another, toggles(), "home/the-den/watch-films")
        {sent, _last} = back |> hear(remote(), hub_report("Watch Films")) |> all_that_follows()
        assert sent == ["PowerOn", "PowerOn"]
      end
    end

    test "invariant: a push that waited for the hub does not get it" do
      {:ok, [_turn_on], films} = State.push(long_off(), toggles(), "home/the-den/watch-films")
      {:ok, [], both} = State.push(films, toggles(), "home/the-den/watch-tv")
      {[%{data: %{activity: "Watch TV"}}], tv} = State.give_up(both, remote())
      assert {["PowerOn", "PowerOn"], _last} = all_that_follows(tv, "Watch TV")
    end

    test "success: a second push on the same tile keeps it, at each moment, and it still goes out once" do
      for state <- since_the_push() do
        {:ok, _actions, state} = State.push(state, toggles(), "home/the-den/watch-films")
        {sent, _last} = state |> hear(remote(), hub_report("Watch Films")) |> all_that_follows()
        assert Enum.count(sent, &(&1 == "PowerToggle")) == 1
        assert List.last(sent) == "PowerToggle"
      end
    end

    test "invariant: each second push is a new time to wait for, so that no key comes right behind it" do
      {waits, _state} =
        Enum.map_reduce(1..5, asleep(), fn _time, state ->
          {["PowerOn", "InputHdmi1"], next} = push(state)
          {State.waits(state), next}
        end)

      assert waits == Enum.uniq(waits)
    end

    test "invariant: right after that key, a push on the same tile sends nothing" do
      {["PowerToggle"], state} = time_over(asleep())
      assert State.push(state, toggles(), "home/the-den/watch-films") == {:ok, [], state}
    end

    test "invariant: a later push on the tile that runs never sends it" do
      {_sent, ended} = all_that_follows(asleep())

      for state <- [ended, running("Watch Films")] do
        {:ok, _actions, state} = State.push(state, toggles(), "home/the-den/watch-films")
        assert {["PowerOn"], _last} = all_that_follows(state)
      end
    end

    test "invariant: with a hub that says late that the activity runs, nobody can hold it back sooner" do
      done = done_with("home/the-den/watch-films", long_off(), toggles())
      refute is_map_key(State.waits(done), {:last_word, remote()})
      assert State.key(done, toggles(), :ok) == {:error, :changing}

      assert all_that_follows(done) ==
               {["PowerOn", "PowerOn", "PowerToggle"], running("Watch Films")}
    end

    test "success: with the sign that its television came on, that activity counts as started" do
      on = "home/the-den/watch-films" |> done_with(long_off(), toggles()) |> television_on()
      assert {[], late} = State.give_up(on, {:last_word, remote()})
      assert {:ok, [_action], _state} = State.key(late, toggles(), :ok)
    end

    test "failure: while the speaker is away, it does not go out" do
      for state <- since_the_push() do
        {sent, _last} = state |> hear(speaker(), away()) |> all_that_follows()
        refute "PowerToggle" in sent
      end
    end

    test "invariant: a speaker that still shows the television gets it nothing but one key for on" do
      state = long_off(running("PowerOff", television_report(30)))
      {sent, _last} = all_that_follows(started(state, "home/the-den/watch-films", toggles()))
      assert sent == ["PowerOn"]
    end
  end

  describe "a push on off in an activity that needs a key before it" do
    test "success: the key goes out, and the tile shows at once that the room goes off" do
      {[key], waiting} = push_off()
      assert %{entity: "remote.den", data: %{device: "Player", command: "Back"}} = key

      assert %{"off" => :changing, "watch-films" => :off, "watch-tv" => :off} =
               tiles(room(waiting))

      assert room(waiting).remote == nil
    end

    test "success: the hub's own off follows, and then the rest is as for every off" do
      {_key, waiting} = push_off()
      {[off], sent} = State.give_up(waiting, remote())
      assert %{service: "remote.turn_off", entity: "remote.den"} = off
      assert %{"off" => :changing} = tiles(room(sent))

      done =
        sent
        |> hear(remote(), hub_report("PowerOff", "PowerOff"))
        |> hear(remote(), hub_report("PowerOff"))

      assert done == turned_off()
    end

    test "invariant: a second push on off changes nothing" do
      {_key, waiting} = push_off()
      assert State.push(waiting, needs_key(), "home/the-den/off") == {:ok, [], waiting}
    end

    test "success: a push on the activity that runs takes the off back, and sends nothing" do
      {_key, waiting} = push_off()

      assert State.push(waiting, needs_key(), "home/the-den/watch-films") ==
               {:ok, [], running("Watch Films")}
    end

    test "success: a push on another activity takes the place of the off, and goes out at once" do
      {_key, waiting} = push_off()
      {:ok, actions, state} = State.push(waiting, needs_key(), "home/the-den/watch-tv")

      assert [%{service: "remote.turn_on", data: %{activity: "Watch TV"}}] = actions
      assert %{"watch-tv" => :changing, "off" => :off} = tiles(room(state))
      assert hear(state, remote(), hub_report("Watch TV")) == running("Watch TV")
    end

    test "success: an off that waits for the start of that activity sends the key at its end" do
      {:ok, [], asked} = State.push(starting("Watch Films"), needs_key(), "home/the-den/off")
      assert State.hear(asked, remote(), hub_report("Watch Films")) == push_off()
    end

    test "invariant: in the other activities the off goes out at once" do
      assert {:ok, [%{service: "remote.turn_off"}], _state} =
               State.push(running("Watch TV"), needs_key(), "home/the-den/off")
    end

    test "invariant: what a person starts with a Harmony remote in that time takes the off back" do
      {_key, waiting} = push_off()

      for name <- ["Watch TV", "PowerOff"], report = hub_report("Watch Films", name) do
        state = hear(waiting, remote(), report)
        assert state == hear(running("Watch Films"), remote(), report)
      end
    end

    test "invariant: a hub that says the same again leaves the off as it is" do
      {_key, waiting} = push_off()
      assert hear(waiting, remote(), hub_report("Watch Films")) == waiting
    end

    test "invariant: until the hub is done, it takes no key" do
      {_key, waiting} = push_off()

      assert State.key(waiting, needs_key(), "home/the-den/television", :up) ==
               {:error, :changing}
    end

    test "failure: the off goes out also when Home Assistant refuses the key" do
      {[key], waiting} = push_off()
      assert State.refuse(waiting, key) == {[], waiting}
    end

    test "failure: when the hub is away at that moment, the off waits for it, without the key" do
      {_key, waiting} = push_off()
      asked = waiting |> hear(remote(), away()) |> given_up()
      assert %{"off" => :changing} = tiles(room(asked))
      {actions, _state} = State.hear(asked, remote(), hub_report("Watch Films"))
      assert [%{service: "remote.turn_off"}] = actions
    end

    test "failure: when the hub stays away, the tile says so, and the off never goes out" do
      {_key, waiting} = push_off()
      failed = waiting |> hear(remote(), away()) |> given_up() |> given_up()
      assert %{"off" => :failed} = tiles(room(failed))
      assert {[], _state} = State.hear(failed, remote(), hub_report("Watch Films"))
    end
  end

  describe "a push on an activity with keys for an Apple TV that has a remote of its own" do
    @connect %{service: "remote.turn_on", entity: "remote.player", data: %{}}

    test "success: while the two are apart, it connects them first, also when the activity runs already" do
      for state <- [running("PowerOff"), starting("Watch Films"), running("Watch Films")] do
        {:ok, actions, pushed} =
          State.push(player(state, "off"), direct(), "home/the-den/watch-films")

        {:ok, others, the_same} =
          State.push(player(state, "on"), direct(), "home/the-den/watch-films")

        assert actions == [@connect | others]
        assert player(pushed, "on") == the_same
      end
    end

    test "invariant: a push that waits for its hub connects at once, and not again later" do
      busy = player(starting("Watch TV"), "off")
      {:ok, [@connect], waits} = State.push(busy, direct(), "home/the-den/watch-films")

      assert {[%{data: %{activity: "Watch Films"}}], _sent} =
               State.hear(waits, remote(), hub_report("Watch TV"))
    end

    test "invariant: it does not do so when they are connected, or when that one is away or not there" do
      films = running("Watch Films")

      for state <- [films, player(films, "on"), player(films, "unavailable")] do
        {:ok, actions, _pushed} = State.push(state, direct(), "home/the-den/watch-films")
        refute @connect in actions
      end
    end

    test "invariant: no push on another activity does it, and no push on off" do
      for tile <- ["home/the-den/watch-tv", "home/the-den/off"] do
        {:ok, actions, _pushed} =
          State.push(player(running("Watch Films"), "off"), direct(), tile)

        refute @connect in actions
      end
    end

    test "failure: when Home Assistant refuses that, the activity starts all the same" do
      {:ok, [@connect, _turn_on], pushed} =
        State.push(player(running("PowerOff"), "off"), direct(), "home/the-den/watch-films")

      assert State.refuse(pushed, @connect) == {[], pushed}
    end
  end

  describe "a key" do
    test "failure: no key works while the room is off" do
      assert State.key(heard(hub_report("PowerOff")), den(), :ok) == {:error, :nothing_runs}
    end

    test "failure: the hub takes no key from the push of an activity to the end of its start" do
      {:ok, _actions, pushed} = State.push(running("Watch TV"), den(), "home/the-den/watch-films")
      starting = hear(pushed, remote(), hub_report("Watch Films", "Watch Films"))
      running = hear(starting, remote(), hub_report("Watch Films"))

      assert State.key(pushed, den(), :up) == {:error, :changing}
      assert State.key(starting, den(), :up) == {:error, :changing}

      assert {:ok, [%{data: %{command: "DirectionUp"}}], ^running} =
               State.key(running, den(), :up)
    end

    test "success: a key that does not go through the hub works during a start" do
      starting =
        "Watch Films"
        |> hub_report("Watch Films")
        |> heard()
        |> player("on")

      assert {:ok, [%{entity: "remote.player"}], _state} = State.key(starting, direct(), :back)

      assert {:ok, [%{entity: "media_player.den"}], _state} =
               State.key(starting, direct(), :volume_up)
    end

    test "success: the keys come back when a start never ends" do
      over = given_up(starting("Watch Films"))
      assert room(over) == room(running("Watch Films"))
    end

    test "success: the volume goes to the speaker, as a level" do
      assert {:ok,
              [%{service: "media_player.volume_set", entity: "media_player.den", data: data}],
              _state} =
               State.key(running("Watch Films"), den(), :volume_up)

      assert data == %{volume_level: 0.32}
    end

    test "invariant: each press moves the level, also before the speaker reports the last one" do
      assert levels(running("Watch Films"), [:volume_up, :volume_up, :volume_up, :volume_down]) ==
               [0.32, 0.34, 0.36, 0.34]
    end

    test "invariant: the level stays near the last report of a speaker that hangs" do
      presses = List.duplicate(:volume_up, 50)
      assert running("Watch Films") |> levels(presses) |> Enum.max() == 0.4
    end

    test "invariant: the level stays between 0 and 100" do
      assert levels(running("Watch Films", speaker_report(99)), [:volume_up]) == [1.0]
      assert levels(running("Watch Films", speaker_report(1)), [:volume_down]) == [0.0]
    end

    test "success: mute turns the sound off, then on" do
      {:ok, [off], _state} = State.key(running("Watch Films"), den(), :mute)

      {:ok, [on], _state} =
        State.key(running("Watch Films", speaker_report(30, true)), den(), :mute)

      assert [%{is_volume_muted: true}, %{is_volume_muted: false}] = [off.data, on.data]
    end

    test "success: one key takes turns between pause and play, pause first" do
      presses = [:play_pause, :play_pause, :play_pause]
      assert commands(running("Watch Films"), presses) == ["Pause", "Play", "Pause"]
    end

    test "success: the turns follow a play or a pause that has its own key" do
      assert commands(running("Watch Films"), [:pause, :play_pause]) == ["Pause", "Play"]
      assert commands(running("Watch Films"), [:play, :play_pause]) == ["Play", "Pause"]
    end

    test "success: the turns begin again when an activity starts" do
      {:ok, [_pause], paused} = State.key(running("Watch Films"), den(), :play_pause)

      again =
        paused
        |> hear(remote(), hub_report("Watch Films", "Watch Films"))
        |> hear(remote(), hub_report("Watch Films"))

      assert commands(again, [:play_pause]) == ["Pause"]
    end

    test "success: a connected device takes its keys straight, with its own play and pause" do
      connected = player(running("Watch Films"), "on")

      assert commands(connected, [:back, :play_pause, :play_pause], direct()) ==
               ["menu", "play_pause", "play_pause"]
    end

    test "failure: the hub takes the keys while that device is not connected" do
      lost = player(running("Watch Films"), "off")

      assert commands(lost, [:back, :play_pause, :play_pause], direct()) ==
               ["Back", "Pause", "Play"]
    end

    test "failure: the hub takes them too when that device was there and went away" do
      away = "Watch Films" |> running() |> player("on") |> player("unavailable")
      assert commands(away, [:back], direct()) == ["Back"]
    end

    test "failure: a volume key is refused while the speaker does not answer" do
      state = running("Watch Films", %{state: "unavailable", attributes: %{}})
      assert State.key(state, den(), :volume_up) == {:error, :no_answer}
    end
  end

  describe "a key of a device" do
    test "success: it goes to that device, also while the room is off" do
      assert {:ok, [%{data: %{device: "Television", command: "PowerOn"}}], _state} =
               State.key(
                 heard(hub_report("PowerOff")),
                 den(),
                 "home/the-den/television",
                 :power_on
               )
    end

    test "invariant: it leaves what runs as it is" do
      before = running("Watch Films")
      {:ok, [_action], state} = State.key(before, den(), "home/the-den/television", :power_off)
      assert room(state) == room(before)
    end

    test "success: the level of the speaker goes on from what the activity asked for" do
      {:ok, [_action], state} = State.key(running("Watch Films"), den(), :volume_up)
      {:ok, [action], _state} = State.key(state, den(), "home/the-den/speaker", :volume_up)
      assert %{entity: "media_player.den", data: %{volume_level: 0.34}} = action
    end

    test "success: the volume of a television is the one of the speaker, also while the room is off" do
      off = heard(hub_report("PowerOff"))
      {:ok, [action], _state} = State.key(off, den(), "home/the-den/television", :volume_down)
      assert %{service: "media_player.volume_set", entity: "media_player.den"} = action
      assert action.data == %{volume_level: 0.28}
    end

    test "success: the turns of play and pause belong to the device, not to the page" do
      {:ok, [_pause], paused} = State.key(running("Watch Films"), den(), :play_pause)

      turns =
        for id <- ["home/the-den/player", "home/the-den/box"] do
          {:ok, [action], _state} = State.key(paused, den(), id, :play_pause)
          action.data
        end

      assert [%{device: "Player", command: "Play"}, %{device: "Box", command: "Pause"}] = turns
    end

    test "failure: the hub takes none while it turns the room off, but the speaker does" do
      turning_off = heard(hub_report("PowerOff", "PowerOff"))

      assert State.key(turning_off, den(), "home/the-den/television", :power_on) ==
               {:error, :changing}

      assert {:ok, [_action], _state} =
               State.key(turning_off, den(), "home/the-den/speaker", :mute)
    end

    test "failure: a room that does not answer refuses it" do
      assert State.key(%State{}, den(), "home/the-den/television", :power_on) ==
               {:error, :no_answer}
    end

    test "failure: a device that the room does not have is refused" do
      state = running("Watch Films")

      assert State.key(state, den(), "home/the-den/projector", :power_on) ==
               {:error, :unknown_device}
    end

    test "failure: a key that the device does not have is refused" do
      state = running("Watch Films")

      assert State.key(state, den(), "home/the-den/television", :digit_1) ==
               {:error, :no_such_key}
    end
  end

  # A speaker goes to 0 by itself when its television starts, and it comes back to its level in steps.
  describe "a typed text" do
    test "success: it goes to a device that has a remote of its own, also while its activity starts" do
      for state <- [running("Watch Films"), starting("Watch Films")] do
        open = text_field(state, "on")

        assert State.room(open, direct()).remote.text ==
                 %{device: "Player", field: :open}

        assert {:ok, %{entity: "remote.player", data: %{text: %{text: "the news"}}}, ^open} =
                 type(open, direct())
      end
    end

    test "failure: a device that only the hub reaches takes none, and neither does another activity" do
      for {activity, plan} <- [{"Watch Films", den()}, {"Watch TV", direct()}] do
        state = activity |> running() |> text_field("on")
        assert State.room(state, plan).remote.text == nil
        assert type(state, plan) == {:error, :no_such_key}
      end
    end

    test "success: a house has something for a text also while nothing runs there" do
      state = "PowerOff" |> running() |> text_field("off")
      assert State.takes_texts?(state, [den(), direct()])
    end

    test "failure: it has nothing while only a hub reaches the device, or before Home Assistant has it" do
      state = running("Watch Films")

      for {state, plan} <- [{text_field(state, "on"), den()}, {state, direct()}],
          do: refute(State.takes_texts?(state, [plan]))
    end

    test "failure: a room that a file hides has nothing for a text either" do
      state = "Watch Films" |> running() |> text_field("on")
      refute State.takes_texts?(state, [put_in(direct().place.show?, false)])
    end
  end

  describe "a volume key while the speaker starts to play its television" do
    test "success: it counts from the level before the start, at each moment of it" do
      for said <- [[], [0], [0, 1], [0, 1, 10], [0, 1, 10, 19, 29]] do
        assert levels(television_starts(said), [:volume_up, :volume_up]) == [0.32, 0.34]
        assert levels(television_starts(said), [:volume_down, :volume_down]) == [0.28, 0.26]
      end
    end

    test "success: it goes on from what a key asked for before the start" do
      {:ok, [_action], asked} = State.key(running("Watch Films"), den(), :volume_up)
      assert levels(television_starts([0], asked), [:volume_up]) == [0.34]
    end

    test "success: the room and its devices keep that level on the screen, at each moment of it" do
      for said <- [[], [0], [0, 1], [0, 1, 10], [0, 1, 10, 19, 29]] do
        room = room(television_starts(said))
        assert room.volume == %{level: 30, muted?: false}
        assert device(room, "home/the-den/speaker").volume == room.volume
        assert device(room, "home/the-den/television").volume == room.volume
      end
    end

    test "success: the screen shows a mute at once" do
      muted = hear(television_starts([0]), speaker(), television_report(0, true))
      assert room(muted).volume == %{level: 30, muted?: true}
    end

    test "success: the start is over when the speaker has the level that a key asked for" do
      {:ok, [_action], quieter} = State.key(television_starts([0]), den(), :volume_down)
      over = hear(quieter, speaker(), television_report(28))
      assert levels(over, [:volume_down]) == [0.26]
    end

    test "invariant: it is over when somebody else changes the level, up or down" do
      assert levels(television_starts([0, 1, 40]), [:volume_up]) == [0.42]
      assert levels(television_starts([0, 1, 10, 4]), [:volume_up]) == [0.06]
      assert levels(television_starts([0, 1, 10, 19, 29, 30, 5]), [:volume_up]) == [0.07]
    end

    test "invariant: the level stays near the one before the start, however often a person presses" do
      presses = List.duplicate(:volume_up, 50)
      assert television_starts([0]) |> levels(presses) |> Enum.max() == 0.4
    end

    test "failure: a speaker that says nothing more counts with the level that it said last" do
      for {said, level} <- [{[], 0.02}, {[0], 0.02}, {[0, 1, 10], 0.12}] do
        {[], over} = State.give_up(television_starts(said), speaker())
        assert room(over).volume.level == List.last([0 | said])
        assert levels(over, [:volume_up]) == [level]
      end
    end

    test "failure: a 0 is a 0 when the television played before" do
      state = running("Watch Films", television_report(30))
      assert levels(hear(state, speaker(), television_report(0)), [:volume_up]) == [0.02]
    end

    test "failure: a 0 is a 0 when a key asked for it" do
      {:ok, [_action], state} =
        State.key(running("Watch Films", speaker_report(2)), den(), :volume_down)

      assert levels(hear(state, speaker(), speaker_report(0)), [:volume_up]) == [0.02]
    end

    test "failure: a 0 is a 0 when the app does not know the level before it" do
      assert levels(running("Watch Films", television_report(0)), [:volume_up]) == [0.02]
      started = television_starts([0])

      for gone <- [hear(started, speaker(), away()), miss(started, speaker())] do
        assert room(gone).volume == nil
        assert State.waits(gone) == %{}
        assert levels(hear(gone, speaker(), television_report(0)), [:volume_up]) == [0.02]
      end
    end
  end

  defp heard(hub_report, speaker_report \\ speaker_report(30)) do
    %State{linked?: true}
    |> hear(speaker(), speaker_report)
    |> hear(remote(), hub_report)
  end

  defp running(activity, speaker_report \\ speaker_report(30)),
    do: heard(hub_report(activity), speaker_report)

  defp starting(activity), do: heard(hub_report(activity, activity))

  # A person pushed this activity, the hub names it, and Home Assistant is done with the start.
  defp done_with(id, state \\ running("PowerOff"), plan \\ den()) do
    {:ok, %{name: activity}} = Plan.tile(plan, id)
    {:ok, [turn_on], pushed} = State.push(state, plan, id)
    pushed |> hear(remote(), hub_report(activity, activity)) |> State.done(turn_on)
  end

  # The same, and the hub has not said in time that the activity runs.
  defp late(id, state \\ running("PowerOff"), plan \\ den()) do
    {:ok, %{name: activity}} = Plan.tile(plan, id)
    done = done_with(id, state, plan)
    assert State.waits(done)[{:last_word, remote()}] == {:last_word, activity}
    {[], late} = State.give_up(done, {:last_word, remote()})
    late
  end

  # In this room, Watch Films needs a key before the off.
  defp needs_key, do: den(watch_films: "before off: Back")

  # In this room, the player has a remote of its own in Home Assistant.
  defp direct, do: den(player: "entity: remote.player")

  # What Home Assistant says of that remote. It is on while the two are connected.
  defp player(state, says), do: hear(state, "remote.player", %{state: says, attributes: %{}})

  # What Home Assistant says of a text field on that device while the two are connected.
  defp text_field(state, says) do
    sensor = "binary_sensor.player_keyboard_focus"
    state |> player("on") |> hear(sensor, %{state: says, attributes: %{}})
  end

  defp type(state, plan) do
    {:ok, text} = TypedText.new("the news")
    State.type(state, plan, text)
  end

  # In this room, the speaker shows that the television came on.
  defp follows, do: den(television: "seen by: speaker")

  # In this room, its television can also sleep through its key for on. The box has a key for off that only its file has.
  defp toggles do
    den(
      television: "seen by: speaker\nwakes by: Power",
      box: "keys:\n  Good night: Standby"
    )
  end

  # A person pushed an activity there, and the hub is done with it. Before that, the room was as `state` says.
  defp started(state \\ running("PowerOff"), id \\ "home/the-den/watch-films", plan \\ follows()) do
    {:ok, %{name: activity}} = Plan.tile(plan, id)
    {:ok, [_turn_on], pushed} = State.push(state, plan, id)

    pushed
    |> hear(remote(), hub_report(activity, activity))
    |> hear(remote(), hub_report(activity))
  end

  # The same, and then its television got its key for on so many times.
  defp turned_on(times) do
    for _time <- 1..times, reduce: started() do
      state ->
        {["PowerOn"], state} = time_over(state)
        state
    end
  end

  # Each moment at which such a push still has something to send.
  defp at_each_moment,
    do: [started(), turned_on(1), turned_on(2), television_on(turned_on(1))]

  # The room is off, and it was off for a long time.
  defp long_off(state \\ running("PowerOff")) do
    {[], state} = State.give_up(state, {:off, remote()})
    state
  end

  # A person pushed Watch Films where a television can sleep deeply, and it got its key for on twice.
  defp asleep(state \\ long_off()) do
    {["PowerOn"], state} = time_over(started(state, "home/the-den/watch-films", toggles()))
    {["PowerOn"], state} = time_over(state)
    state
  end

  # The moments before and after its one key for on and off.
  defp around_the_toggle do
    {["PowerToggle"], toggled} = time_over(asleep())
    [asleep(), toggled]
  end

  # Each moment from that push to that key. The first one is before the hub takes the push.
  defp since_the_push do
    {:ok, [_turn_on], pushed} = State.push(long_off(), toggles(), "home/the-den/watch-films")
    done = started(long_off(), "home/the-den/watch-films", toggles())
    {["PowerOn"], turned_on} = time_over(done)
    [hear(pushed, remote(), hub_report("Watch Films", "Watch Films")), done, turned_on, asleep()]
  end

  # What a person can use in the room at each of those moments.
  defp uses do
    keys =
      for {of, key} <- [{"home/the-den/speaker", :volume_up}, {:activity, :mute}] do
        fn state ->
          {:ok, [_action], state} = State.key(state, toggles(), of, key)
          state
        end
      end

    typed = fn state ->
      {:ok, _action, state} = state |> text_field("on") |> type(direct())
      state
    end

    [typed | keys]
  end

  defp television_on(state), do: hear(state, speaker(), television_report(30))

  # All that goes out when the hub is done and nothing else happens, and what the app then knows.
  defp all_that_follows(state, activity \\ "Watch Films") do
    done = hear(state, remote(), hub_report(activity))
    {sent, last} = Enum.map_reduce(1..10, done, fn _time, state -> time_over(state) end)
    {Enum.concat(sent), last}
  end

  # What goes out when the time of a push there is over.
  defp time_over(state) do
    {actions, state} = State.give_up(state, remote())
    {Enum.map(actions, & &1.data.command), state}
  end

  # A push on the activity that runs there.
  defp push(state) do
    {:ok, actions, state} = State.push(state, follows(), "home/the-den/watch-films")
    {Enum.map(actions, & &1.data.command), state}
  end

  # The speaker was at 30 when its television started, and since then it said these levels.
  defp television_starts(levels, state \\ running("Watch Films")) do
    for level <- levels, reduce: hear(state, speaker(), speaker_report(0)) do
      state -> hear(state, speaker(), television_report(level))
    end
  end

  # A person pushed off there: what went out, and what the app then knows.
  defp push_off do
    {:ok, actions, state} = State.push(running("Watch Films"), needs_key(), "home/the-den/off")
    {actions, state}
  end

  # A person pushed off, and the hub is done with it.
  defp turned_off do
    {:ok, [_turn_off], pushed} = State.push(running("Watch Films"), den(), "home/the-den/off")

    pushed
    |> hear(remote(), hub_report("PowerOff", "PowerOff"))
    |> hear(remote(), hub_report("PowerOff"))
  end

  # Most reports set nothing off.
  defp hear(state, entity, report) do
    {[], state} = State.hear(state, entity, report)
    state
  end

  defp miss(state, entity) do
    {[], state} = State.miss(state, entity)
    state
  end

  # A push that waits, so nothing goes out yet.
  defp pushed(state, tile) do
    {:ok, [], state} = State.push(state, den(), tile)
    state
  end

  # The hub did not answer in time, and nothing waited behind it.
  defp given_up(state) do
    {[], state} = State.give_up(state, remote())
    state
  end

  defp away, do: %{state: "unavailable", attributes: %{}}

  defp room(state), do: State.room(state, den())
  defp device(room, id), do: Enum.find(room.devices, &(&1.id == id))

  # The keys of what runs, and of each device.
  defp shown_keys(room) do
    activity = if room.remote, do: room.remote.keys, else: []
    [{:activity, activity} | Enum.map(room.devices, &{&1.id, &1.keys})]
  end

  defp levels(state, keys), do: for(action <- actions(state, keys), do: action.data.volume_level)

  defp commands(state, keys, plan \\ den()),
    do: for(action <- actions(state, keys, plan), do: action.data.command)

  defp actions(state, keys, plan \\ den()) do
    {actions, _state} =
      Enum.map_reduce(keys, state, fn key, state ->
        {:ok, [action], state} = State.key(state, plan, key)
        {action, state}
      end)

    actions
  end
end
