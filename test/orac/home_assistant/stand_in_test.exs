defmodule Orac.HomeAssistant.StandInTest do
  use Orac.HouseCase, async: true

  alias Orac.HomeAssistant.{Inventory, StandIn}
  alias Orac.House.{Key, Keyboard, Plan, Server, TypedText}
  alias Orac.{ShoppingList, Weather}

  setup %{test: test} do
    house = Module.concat(test, House)
    link = Module.concat(test, StandIn)

    start_supervised!(
      {Server, name: house, plans: [den()], link: {StandIn, link}, timing: [tile_answer: 50]}
    )

    :ok = House.subscribe(house)
    options = [name: link, owner: house, plans: fn -> [den()] end, start_time: 0]
    start_supervised!({StandIn, options})
    assert_receive {:rooms, [%{answering?: true, volume: %{level: 30}}]}
    %{house: house, link: link}
  end

  test "success: an activity starts, and then runs", %{house: house} do
    :ok = House.push("home/the-den", "home/the-den/watch-films", house)
    assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :changing}}]}
    assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :on}}]}
  end

  test "invariant: a push on the activity that the hub names already does nothing", %{test: test} do
    hub = remote()
    alone = start_alone(test, [den()], start_time: 0)
    {:ok, %{action: films}} = Plan.tile(den(), "home/the-den/watch-films")
    :ok = StandIn.send_action(alone, films)

    for starting <- ["Watch Films", nil] do
      assert_receive {:home_assistant,
                      {:state, ^hub,
                       %{
                         attributes: %{
                           "current_activity" => "Watch Films",
                           "activity_starting" => ^starting
                         }
                       }}}
    end

    :ok = StandIn.send_action(alone, films)
    :ok = StandIn.stop_answering(alone)

    refute_received {:home_assistant,
                     {:state, ^hub, %{attributes: %{"current_activity" => "Watch Films"}}}}
  end

  describe "the end of a start" do
    test "success: Home Assistant is done with the push, and then the hub says that it runs", %{
      test: test
    } do
      alone = start_alone(test, [den()], start_time: 1)
      films = push(alone, "home/the-den/watch-films")
      assert_words([off(), starts("Watch Films"), {:done, films}, runs("Watch Films")])
    end

    test "invariant: a hub starts one activity at a time, and the next push waits", %{test: test} do
      alone = start_alone(test, [den()], start_time: 1)

      [films, tv, off] =
        for id <- ["home/the-den/watch-films", "home/the-den/watch-tv", "home/the-den/off"],
            do: push(alone, id)

      assert_words(
        [off(), starts("Watch Films"), {:done, films}, runs("Watch Films")] ++
          [starts("Watch TV"), {:done, tv}, runs("Watch TV")] ++
          [starts("PowerOff"), {:done, off}, off()]
      )
    end

    test "failure: the hub can say late that one activity runs", %{test: test} do
      alone = start_alone(test, [den()], start_time: 0, late_time: 60_000)
      :ok = StandIn.delay_next_last_word(alone)
      films = push(alone, "home/the-den/watch-films")
      assert_words([off(), starts("Watch Films"), {:done, films}])
      again = push(alone, "home/the-den/watch-films")
      assert_words([{:done, again}])
      :ok = StandIn.harmony_remote(remote(), "Watch TV", alone)
      assert_words([starts("Watch TV"), runs("Watch TV")])
    end

    test "invariant: the next push waits for that word", %{test: test} do
      alone = start_alone(test, [den()], start_time: 0, late_time: 1)
      :ok = StandIn.delay_next_last_word(alone)

      [films, tv] =
        for id <- ["home/the-den/watch-films", "home/the-den/watch-tv"], do: push(alone, id)

      assert_words(
        [off(), starts("Watch Films"), {:done, films}, runs("Watch Films")] ++
          [starts("Watch TV"), {:done, tv}, runs("Watch TV")]
      )
    end

    test "invariant: a Harmony remote ends the start that is on its way", %{test: test} do
      alone = start_alone(test, [den()], start_time: 60_000)
      films = push(alone, "home/the-den/watch-films")
      :ok = StandIn.harmony_remote(remote(), "Watch TV", alone)
      assert_words([off(), starts("Watch Films"), {:done, films}, starts("Watch TV")])
    end

    test "failure: a push that starts nothing is done all the same", %{test: test} do
      alone = start_alone(test, [den()], start_time: 0)
      :ok = StandIn.miss_next_start(alone)
      missed = push(alone, "home/the-den/watch-films")
      assert_words([off(), {:done, missed}])
      films = push(alone, "home/the-den/watch-films")
      assert_words([starts("Watch Films"), {:done, films}, runs("Watch Films")])
      again = push(alone, "home/the-den/watch-films")
      assert_words([{:done, again}])
    end

    test "success: with a late hub, the page has the activity and its keys before the hub says it",
         %{
           test: test
         } do
      %{snug: house, stand_in: stand_in} =
        start_rooms(test, [den()], late_time: 60_000, timing: [last_word: 0])

      assert_receive {:rooms, [%{answering?: true, volume: %{level: 30}}]}
      :ok = StandIn.delay_next_last_word(stand_in)
      :ok = House.push("home/the-den", "home/the-den/watch-films", house)
      assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :changing}}]}
      assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :on}}]}
      assert House.press("home/the-den", :up, house) == :ok
      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      assert_receive {:rooms, [%{remote: %{name: "Watch TV", state: :changing, keys: keys}}]}
      refute :up in keys
    end

    defp push(alone, id) do
      {:ok, %{action: action}} = Plan.tile(den(), id)
      :ok = StandIn.send_action(alone, action)
      action
    end

    # The next words about the hub and the pushes are these, in this order. The first one of all is that the room is off.
    defp assert_words(expected) do
      words =
        for _word <- expected do
          assert_receive {:home_assistant, word}
                         when elem(word, 0) == :done or
                                (elem(word, 0) == :state and elem(word, 1) == "remote.den")

          what(word)
        end

      assert words == expected
    end

    defp what({:state, _hub, %{attributes: said}}), do: said
    defp what({:done, action}), do: {:done, action}

    defp off, do: hub_report("PowerOff").attributes
    defp starts(activity), do: hub_report(activity, activity).attributes
    defp runs(activity), do: hub_report(activity).attributes
  end

  describe "the voice device in the bedroom" do
    setup %{test: test} do
      lamp = "type: light\nentity: light.bedside\n"
      [bedroom] = plans(%{"home/Bedroom/bedside-lamp.device" => lamp})
      %{alone: start_alone(test, [bedroom], []), name: Module.concat(test, Alone)}
    end

    test "success: it is in the room, and a person sees no card for any part of it" do
      inventory = inventory()

      assert [%{device: "bedroom-voice", room: "bedroom", timers: "timer_list.bedroom_voice"}] =
               Inventory.voice_devices(inventory, fn "assist_satellite.bedroom_voice" ->
                 "bedroom"
               end)

      refute Enum.any?(inventory.things, &(&1.device == "bedroom-voice" and not &1.part?))
    end

    test "success: it rings at the end of a timer, until somebody stops it there", %{alone: alone} do
      assert rings(alone) == "off"
      timer = %{name: "Alarm", seconds: 0}
      assert StandIn.intent([name: alone], "HassStartTimer", timer, "bedroom-voice") == {:ok, %{}}
      until_it_rings(alone)
      assert StandIn.stop_ring(alone) == :ok
      assert rings(alone) == "off"
    end

    test "failure: no other device takes a timer, and none does while Home Assistant is away", %{
      alone: alone
    } do
      timer = %{name: "Alarm", seconds: 1}

      assert StandIn.intent([name: alone], "HassStartTimer", timer, "phone") ==
               {:error, "failed_to_handle"}

      :ok = StandIn.stop_answering(alone)

      assert StandIn.intent([name: alone], "HassStartTimer", timer, "bedroom-voice") ==
               {:error, :down}
    end

    # The timer ends in a moment.
    defp until_it_rings(alone), do: rings(alone) == "on" or until_it_rings(alone)

    defp rings(alone) do
      {:ok, states} = StandIn.ask(alone, "get_states", %{})
      Enum.find(states, &(&1["entity_id"] =~ "timer_ringing"))["state"]
    end
  end

  test "success: a Harmony remote starts one and turns the room off", %{link: link} do
    :ok = StandIn.harmony_remote(remote(), "Watch TV", link)
    assert_receive {:rooms, [%{remote: %{name: "Watch TV", state: :on}}]}
    forget_rooms()
    :ok = StandIn.harmony_remote(remote(), "PowerOff", link)
    assert_receive {:rooms, [%{remote: nil}]}
  end

  test "success: the speaker follows the volume keys", %{house: house} do
    :ok = House.push("home/the-den", "home/the-den/watch-films", house)
    assert_receive {:rooms, [%{remote: %{state: :on}}]}
    :ok = House.press("home/the-den", :volume_down, house)
    assert_receive {:rooms, [%{volume: %{level: 28, muted?: false}}]}
    :ok = House.press("home/the-den", :mute, house)
    assert_receive {:rooms, [%{volume: %{level: 28, muted?: true}}]}
  end

  test "success: the devices take their keys while the room is off", %{house: house} do
    assert House.press({"home/the-den", "home/the-den/television"}, :power_on, house) == :ok
    assert House.press({"home/the-den", "home/the-den/speaker"}, :volume_up, house) == :ok
    assert_receive {:rooms, [%{remote: nil, volume: %{level: 32, muted?: false}}]}
  end

  test "failure: a start that comes to nothing shows on its tile", %{house: house, link: link} do
    :ok = StandIn.miss_next_start(link)
    :ok = House.push("home/the-den", "home/the-den/watch-films", house)
    assert_receive {:rooms, [%{tiles: [%{id: "home/the-den/watch-films", state: :failed} | _]}]}
  end

  describe "the television of a room with a hub" do
    test "success: the speaker turns to it when an activity starts, and leaves it after the off",
         %{
           test: test
         } do
      alone = start_den(test, quiet_time: 0)
      :ok = StandIn.harmony_remote(remote(), "Watch TV", alone)
      assert_receive {:home_assistant, {:state, "media_player.den", %{state: "playing"} = on}}
      :ok = StandIn.harmony_remote(remote(), "PowerOff", alone)
      assert_receive {:home_assistant, {:state, "media_player.den", %{state: "paused"} = off}}
      assert {on.attributes["source"], off.attributes["source"]} == {"TV", nil}
    end

    test "invariant: the speaker still shows it for a time after the off", %{test: test} do
      alone = start_den(test)
      for activity <- ["Watch TV", "PowerOff"], do: run(alone, activity)
      refute_received {:home_assistant, {:state, "media_player.den", %{state: "paused"}}}
    end

    test "success: one that misses a start stays off until its key for on", %{test: test} do
      alone = start_den(test)
      :ok = StandIn.miss_next_television(alone)
      run(alone, "Watch TV")
      refute_received {:home_assistant, {:state, "media_player.den", %{state: "playing"}}}
      {:ok, %{power: [on]}} = Plan.tile(den(), "home/the-den/watch-tv")
      :ok = StandIn.send_action(alone, on)
      assert_receive {:home_assistant, {:state, "media_player.den", %{state: "playing"}}}
    end

    test "success: one that sleeps deeply wakes only by its one key for on and off", %{test: test} do
      plan = den(television: "seen by: speaker\nwakes by: Power")
      alone = start_den(test, plans: [plan], quiet_time: 0)
      {:ok, %{television: %{on: on, toggle: toggle}}} = Plan.tile(plan, "home/the-den/watch-tv")
      :ok = StandIn.sleep_deeply(remote(), alone)
      run(alone, "Watch TV")
      :ok = StandIn.send_action(alone, on)
      assert_receive {:home_assistant, {:done, ^on}}
      refute_received {:home_assistant, {:state, "media_player.den", %{state: "playing"}}}
      :ok = StandIn.send_action(alone, toggle)
      assert_receive {:home_assistant, {:state, "media_player.den", %{state: "playing"}}}
      :ok = StandIn.send_action(alone, toggle)
      assert_receive {:home_assistant, {:state, "media_player.den", %{state: "paused"}}}
    end

    # A stand-in that tells this test what it says. Its television comes on before the start of an activity ends. The
    # first thing that it says of the hub is that the room is off, and that does not count here.
    defp start_den(test, more \\ []) do
      {plans, times} = Keyword.pop(more, :plans, [den()])
      alone = start_alone(test, plans, [start_time: 5, television_time: 0] ++ times)
      assert_receive {:home_assistant, :up}
      assert_receive {:home_assistant, {:state, "remote.den", %{state: "off"}}}
      alone
    end

    # A Harmony remote starts this one, and the hub is done with it.
    defp run(alone, activity) do
      hub = remote()
      :ok = StandIn.harmony_remote(hub, activity, alone)
      done = %{"current_activity" => activity, "activity_starting" => nil}
      assert_receive {:home_assistant, {:state, ^hub, %{attributes: ^done}}}
    end
  end

  describe "a room with no hub" do
    setup %{test: test} do
      attic =
        plans(%{
          "home/The Attic/television.device" => "type: samsung-tv\nentity: media_player.attic_tv",
          "home/The Attic/roku.device" => "type: roku\nentity: media_player.attic_roku"
        })

      rooms = [snug([:samsung_tv, :apple_tv]) | attic]

      # The Apple TV wakes by the first wake here. A second one would bring a television that missed the first.
      context =
        start_rooms(test, rooms, missing: ["home/the-attic"], timing: [wake_again: 60_000])

      assert_receive {:rooms, [%{tiles: [_, _, %{turns_off?: true, state: :on}]}, %{tiles: []}]}
      context
    end

    test "success: the player wakes, and the television follows it, on and off", %{snug: house} do
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert_receive {:rooms, [%{remote: %{state: :changing}, volume: nil}, _attic]}
      assert_receive {:rooms, [%{remote: %{state: :on}, volume: %{level: 20}}, _attic]}
      forget_rooms()
      :ok = House.push("home/the-snug", "home/the-snug/off", house)
      assert_receive {:rooms, [%{remote: nil, volume: nil, tiles: [_, _, %{state: :on}]}, _attic]}
    end

    test "success: the television comes on alone, by the push for its own activity", context do
      :ok = House.push("home/the-snug", "home/the-snug/watch-television", context.snug)

      assert_receive {:rooms,
                      [
                        %{
                          remote: %{name: "Watch Television", state: :on},
                          tiles: [%{id: "home/the-snug/watch-apple-tv", state: :off} | _]
                        },
                        _attic
                      ]}
    end

    test "success: the volume keys turn the sound of the television", %{snug: house} do
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert_receive {:rooms, [%{remote: %{state: :on}, volume: %{level: 20}}, _attic]}
      :ok = House.press("home/the-snug", :volume_up, house)
      assert_receive {:rooms, [%{volume: %{level: 21, muted?: false}}, _attic]}
      :ok = House.press({"home/the-snug", "home/the-snug/television"}, :mute, house)
      assert_receive {:rooms, [%{volume: %{level: 21, muted?: true}}, _attic]}
    end

    test "failure: a television that does not follow, and has no key for on, shows on the tile", %{
      test: test
    } do
      room = snug([:samsung_tv, :apple_tv], samsung_tv: "without: On")
      %{snug: house, stand_in: stand_in} = start_rooms(Module.concat(test, NoOn), [room])
      :ok = StandIn.miss_next_start(stand_in)
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert_receive {:rooms, [%{tiles: [%{state: :failed}, _off]}]}
    end

    test "success: a room is empty until somebody sets it up, and then it works", context do
      assert House.push("home/the-attic", "home/the-attic/watch-roku", context.snug) ==
               {:error, :unknown_tile}

      :ok = StandIn.set_up("home/the-attic", context.stand_in)

      watch = "home/the-attic/watch-roku"

      assert_receive {:rooms, [_snug, %{tiles: [%{id: ^watch, state: :off}, _tv, %{state: :on}]}]}

      :ok = House.push("home/the-attic", watch, context.snug)
      assert_receive {:rooms, [_snug, %{remote: %{name: "Watch Roku", state: :on}}]}
    end
  end

  describe "a room with an Apple TV alone" do
    setup %{test: test} do
      context = start_rooms(test, [snug([:apple_tv])])
      assert_receive {:rooms, [%{tiles: [%{state: :off}, %{turns_off?: true, state: :on}]}]}
      context
    end

    test "success: it wakes and sleeps, and it takes the volume", %{snug: house} do
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert_receive {:rooms, [%{remote: %{state: :on}, volume: nil}]}
      assert House.press("home/the-snug", :volume_up, house) == :ok
      forget_rooms()
      :ok = House.push("home/the-snug", "home/the-snug/off", house)
      assert_receive {:rooms, [%{remote: nil, tiles: [_watch, %{state: :on}]}]}
    end

    test "success: one that sleeps on after the first wake comes on by a later one", context do
      :ok = StandIn.miss_next_start(context.stand_in)
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", context.snug)
      assert_receive {:rooms, [%{tiles: [%{state: :changing}, _off]}]}
      assert_receive {:rooms, [%{tiles: [%{state: :on}, _off]}]}
    end

    test "failure: right after its off it takes no wake, and that shows on the tile", %{
      snug: house
    } do
      for {tile, tiles} <- [
            {"home/the-snug/watch-apple-tv", [:on, :off]},
            {"home/the-snug/off", [:off, :on]},
            {"home/the-snug/watch-apple-tv", [:failed, :on]}
          ] do
        forget_rooms()
        :ok = House.push("home/the-snug", tile, house)
        [watch, off] = tiles
        assert_receive {:rooms, [%{tiles: [%{state: ^watch}, %{state: ^off}]}]}
      end
    end

    test "success: some time after its off it takes one again, with no second push", %{test: test} do
      %{snug: house} = start_rooms(Module.concat(test, Later), [snug([:apple_tv])], deaf_time: 15)

      # The tile of the activity is off at once. The one of the off waits until the Apple TV has it.
      for {tile, watch, off} <- [
            {"home/the-snug/watch-apple-tv", :on, :off},
            {"home/the-snug/off", :off, :on},
            {"home/the-snug/watch-apple-tv", :on, :off}
          ] do
        forget_rooms()
        :ok = House.push("home/the-snug", tile, house)
        assert_receive {:rooms, [%{tiles: [%{state: ^watch}, %{state: ^off}]}]}
      end
    end

    test "success: it says some time after a wake that it is awake", %{test: test} do
      link = start_alone(test, [snug([:apple_tv])], key_time: 10, wake_time: 40)

      data = %{command: "wakeup", delay_secs: 0}
      wake = %{service: "remote.send_command", entity: "remote.snug_apple_tv", data: data}
      StandIn.send_action(link, wake)
      assert_receive {:home_assistant, {:state, "media_player.snug_apple_tv", %{state: "idle"}}}
      assert_received {:home_assistant, {:done, ^wake}}
    end

    # The house has time to look at it: no wake is due before it is awake.
    test "success: one that wakes after an off goes off again, by the tile and by the key", %{
      test: test
    } do
      %{snug: house, stand_in: stand_in} =
        start_rooms(Module.concat(test, Slow), [snug([:apple_tv])],
          wake_time: 20,
          deaf_time: 0,
          timing: [wake_again: 5_000, off_again: 0]
        )

      for off <- [
            fn -> House.push("home/the-snug", "home/the-snug/off", house) end,
            fn -> House.press({"home/the-snug", "home/the-snug/apple-tv"}, :power_off, house) end
          ] do
        # The off has to reach the house before the Apple TV is awake, also on a busy machine.
        :ok = :sys.suspend(stand_in)
        :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
        forget_rooms()
        :ok = off.()
        :ok = :sys.resume(stand_in)

        for {tile, off?} <- [changing: true, changing: false, on: true],
            do:
              assert_receive(
                {:rooms, [%{tiles: [_, %{state: ^tile}], devices: [%{off?: ^off?}]}]}
              )
      end
    end

    @tag :capture_log
    test "failure: so does one that hangs, when the last wake has an error too", context do
      :ok = StandIn.stop_taking_keys("remote.snug_apple_tv", context.stand_in)
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", context.snug)
      assert_receive {:rooms, [%{tiles: [%{state: :failed}, _off]}]}
    end

    @tag :capture_log
    test "failure: one that hangs takes no key, until it is back", context do
      %{snug: house, stand_in: stand_in} = context
      :ok = StandIn.stop_taking_keys("remote.snug_apple_tv", stand_in)
      :ok = House.press({"home/the-snug", "home/the-snug/apple-tv"}, :home, house)
      assert_receive {:not_taken, {"home/the-snug", "home/the-snug/apple-tv"}, :home, "Apple TV"}
      :ok = StandIn.take_keys("remote.snug_apple_tv", stand_in)
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert_receive {:rooms, [%{remote: %{state: :on}}]}
    end
  end

  describe "a typed text" do
    test "success: OK opens a field on the Apple TV, a new text takes the place of the old one, and Back leaves it",
         %{test: test} do
      %{snug: house, stand_in: stand_in} = start_rooms(test, [snug([:apple_tv])])
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert_receive {:rooms, [%{remote: %{state: :on, text: %{field: :closed}}}]}
      :ok = House.press("home/the-snug", :ok, house)
      assert_receive {:rooms, [%{remote: %{text: %{field: :open}}}]}

      for text <- ["the news", "two words"],
          do: assert(type(text, house, stand_in) == {:ok, text})

      forget_rooms()
      :ok = House.press("home/the-snug", :back, house)
      assert_receive {:rooms, [%{remote: %{text: %{field: :closed}}}]}
      assert StandIn.text("home/the-snug", stand_in) == ""
    end

    test "success: an off leaves the field too", %{test: test} do
      link = start_alone(test, [snug([:apple_tv])])
      %{remote: remote, sensor: sensor} = way(:apple_tv)
      assert_receive {:home_assistant, {:state, ^sensor, %{state: "off"}}}
      :ok = StandIn.text_field("home/the-snug", :open, link)
      assert_receive {:home_assistant, {:state, ^sensor, %{state: "on"}}}
      off = %{service: "remote.send_command", entity: remote, data: %{command: "suspend"}}
      StandIn.send_action(link, off)
      assert_receive {:home_assistant, {:state, ^sensor, %{state: "off"}}}
    end

    test "success: on a Roku a new one takes the place of the last one, and after a key it comes behind it",
         %{test: test} do
      %{snug: house, stand_in: stand_in} = start_rooms(test, [snug([:roku])])
      for text <- ["one", "two"], do: assert(type(text, house, stand_in) == {:ok, text})
      {:ok, down} = House.tap("home/the-snug", :down, house)
      assert_receive {:tapped, ^down, :taken}
      assert type(" words", house, stand_in) == {:ok, "two words"}
      {:ok, home} = House.tap("home/the-snug", :home, house)
      assert_receive {:tapped, ^home, :taken}
      assert StandIn.text("home/the-snug", stand_in) == ""
    end

    # The app does not see the Roku's own remote.
    test "failure: when somebody left the field on the Roku itself, the next text goes nowhere",
         %{
           test: test
         } do
      %{snug: house, stand_in: stand_in} = start_rooms(test, [snug([:roku])])
      assert type("one", house, stand_in) == {:ok, "one"}
      :ok = StandIn.text_field("home/the-snug", :closed, stand_in)
      assert type("two", house, stand_in) == {:ok, ""}
    end

    test "failure: an Apple TV takes none while no field is open there", %{test: test} do
      link = start_alone(test, [snug([:apple_tv])])
      text = Keyboard.type(way(:apple_tv), typed("the news"))
      StandIn.send_action(link, text)
      assert_receive {:home_assistant, {:refused, ^text, "No text input field is focused"}}
      :ok = StandIn.text_field("home/the-snug", :open, link)
      StandIn.send_action(link, text)
      assert_receive {:home_assistant, {:done, ^text}}
      assert StandIn.text("home/the-snug", link) == "the news"
    end

    test "success: on a Roku, each letter takes the time of a key", %{test: test} do
      link = start_alone(test, [snug([:roku])], key_time: 10)
      longest = String.duplicate("a", TypedText.longest())
      text = Keyboard.type(way(:roku), typed(longest))
      assert faster_than(text, link) == "up"
    end

    test "success: so does each key that takes a letter of the last text away", %{test: test} do
      link = start_alone(test, [snug([:roku])], key_time: 10)
      text = way(:roku) |> Keyboard.type(typed("a")) |> Keyboard.in_place(TypedText.longest())
      assert faster_than(text, link) == "up"
    end

    # The command that is done first, when a key goes out right behind this text.
    defp faster_than(text, link) do
      for action <- [text, put_in(text.data.command, "up")], do: StandIn.send_action(link, action)
      assert_receive {:home_assistant, {:done, first}}
      first.data.command
    end

    defp type(text, house, stand_in) do
      :ok = House.send_text("home/the-snug", text, house)
      assert_receive {:text, "home/the-snug", result}
      {result, StandIn.text("home/the-snug", stand_in)}
    end
  end

  describe "a room with an LG TV" do
    @lg %{
      "home/The Snug/television.device" => "type: lg-tv\nentity: media_player.snug_tv\n",
      "home/The Snug/apple-tv.device" =>
        "type: apple-tv\nentity: media_player.snug_apple_tv\ninput: HDMI 1\n"
    }

    test "success: the TV comes on with the player, and takes its keys and its inputs", %{
      test: test
    } do
      %{snug: house} = start_rooms(test, plans(@lg))
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert_receive {:rooms, [%{remote: %{state: :on}, volume: %{level: 20}}]}
      :ok = House.press("home/the-snug", :volume_up, house)
      assert_receive {:rooms, [%{volume: %{level: 21}}]}
      {:ok, ref} = House.tap({"home/the-snug", "home/the-snug/television"}, :input_tv, house)
      assert_receive {:tapped, ^ref, :taken}
    end

    test "success: it says which input it shows", %{test: test} do
      alone = start_alone(test, plans(@lg))
      input = %{service: "media_player.select_source", data: %{source: "HDMI 2"}}
      :ok = StandIn.send_action(alone, Map.put(input, :entity, "media_player.snug_tv"))

      assert_receive {:home_assistant,
                      {:state, "media_player.snug_tv", %{attributes: %{"source" => "HDMI 2"}}}}
    end
  end

  describe "a speaker with no remote" do
    test "success: Play, Pause and Stop show on it, and a Skip changes nothing that anybody sees",
         %{test: test} do
      speaker = "type: speaker\nentity: media_player.snug_speaker\n"
      rooms = plans(%{"home/The Snug/speaker.device" => speaker})
      %{snug: house} = start_rooms(test, rooms)

      for {key, plays} <- [
            play: :playing,
            skip_forward: :playing,
            pause: :paused,
            play_pause: :playing,
            play_pause: :paused,
            skip_back: :paused,
            stop: nil
          ] do
        {:ok, ref} = House.tap({"home/the-snug", "home/the-snug/speaker"}, key, house)
        assert_receive {:tapped, ^ref, :taken}
        assert [%{devices: [device]}] = House.rooms(house)
        assert {key, device.plays} == {key, plays}
      end
    end

    # A real one drops the error of such a Pause, and Home Assistant says that it is done.
    test "failure: it cannot pause the sound of a television", %{test: test} do
      alone = start_den(test)
      run(alone, "Watch TV")
      assert_receive {:home_assistant, {:state, "media_player.den", %{state: "playing"}}}

      pause = %{service: "media_player.media_pause", entity: "media_player.den", data: %{}}
      :ok = StandIn.send_action(alone, pause)
      assert_receive {:home_assistant, {:done, ^pause}}
      refute_received {:home_assistant, {:state, "media_player.den", %{state: "paused"}}}
    end
  end

  describe "a room with an old television for its sound" do
    setup %{test: test} do
      context =
        start_rooms(test, [snug([:old_samsung_tv, :apple_tv], apple_tv: "without: Volume")])

      assert_receive {:rooms, [%{tiles: [%{state: :off}, %{turns_off?: true, state: :on}]}]}
      context
    end

    test "success: that one comes on and goes off with the player, and it says no level", %{
      snug: house
    } do
      assert House.press({"home/the-snug", "home/the-snug/old-television"}, :mute, house) ==
               {:error, :no_answer}

      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert_receive {:rooms, [%{volume: nil, devices: [%{keys: [_ | _]}, _apple_tv]}]}
      for key <- Key.sound(), do: assert(House.press("home/the-snug", key, house) == :ok)
      forget_rooms()
      :ok = House.push("home/the-snug", "home/the-snug/off", house)
      assert_receive {:rooms, [%{tiles: [_, %{state: :on}], devices: [%{keys: []}, _apple_tv]}]}
    end

    test "success: it is away while it is off", %{test: test} do
      start_alone(test, [snug([:old_samsung_tv])])

      for {entity, _report} <- snug_reports(:old_samsung_tv, "unavailable"),
          do: assert_receive({:home_assistant, {:state, ^entity, %{state: "unavailable"}}})
    end

    test "success: a push that comes to nothing misses the player there, and a later wake brings both",
         context do
      :ok = StandIn.miss_next_start(context.stand_in)
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", context.snug)
      assert_receive {:rooms, [%{tiles: [%{state: :on}, _], devices: [%{keys: [_ | _]}, _]}]}
    end
  end

  describe "an Apple TV with a remote of its own, behind a hub" do
    setup %{test: test} do
      context = start_rooms(test, [den(player: "entity: remote.den_player")])
      assert_receive {:rooms, [%{answering?: true, volume: %{level: 30}}]}
      context
    end

    @tag :capture_log
    test "success: a push connects it, and from then on it takes its keys itself", context do
      %{snug: house, stand_in: stand_in} = context
      :ok = House.push("home/the-den", "home/the-den/watch-films", house)
      assert_receive {:rooms, [%{remote: %{state: :on}}]}
      :ok = House.press("home/the-den", :ok, house)
      :ok = StandIn.stop_taking_keys("remote.den_player", stand_in)
      :ok = House.press("home/the-den", :back, house)
      assert_receive {:not_taken, "home/the-den", :back, "Player"}
    end

    test "failure: a start that comes to nothing shows on its tile there too", context do
      :ok = StandIn.miss_next_start(context.stand_in)
      :ok = House.push("home/the-den", "home/the-den/watch-films", context.snug)
      assert_receive {:rooms, [%{tiles: [%{id: "home/the-den/watch-films", state: :failed} | _]}]}
    end
  end

  describe "a room with lights and plugs" do
    @ceiling "home/the-barn/ceiling"
    @lamp "home/the-barn/reading-lamp"
    @coffee "home/the-barn/coffee-machine"

    setup %{test: test} do
      lights = %{"light.barn_ceiling" => ["brightness"], "light.barn_stairs" => ["onoff"]}

      # No light here ever takes so long, also on a busy machine.
      options = [light_time: 0, lights: lights, timing: [tile_answer: 60_000]]
      context = start_rooms(test, barn(), options)
      forget_rooms()
      context
    end

    test "success: a push turns a light on and off, and so it does with a plug", context do
      for id <- [@ceiling, @coffee], state <- [:on, :off] do
        :ok = House.push("home/the-barn", id, context.snug)
        assert comes_to(id, &(&1.state == :changing))
        assert comes_to(id, &(&1.state == state))
      end
    end

    test "success: a light has only what the option says, and any other one can do everything", %{
      snug: house
    } do
      [%{devices: devices}] = House.rooms(house)
      has = Map.new(devices, &{&1.id, &1.has})
      assert has["home/the-barn/stairs"] == [:power_on, :power_off]

      assert has[@ceiling] -- has["home/the-barn/stairs"] == [
               :power,
               :brightness_up,
               :brightness_down
             ]

      assert Enum.all?([:brightness_up, :colour_warm, :colour_red], &(&1 in has[@lamp]))
    end

    test "success: a light comes on as it was the last time", %{snug: house} do
      :ok = press(house, @lamp, :colour_green)

      assert %{levels: before} =
               comes_to(@lamp, &(&1.state == :on and &1.chosen == [:colour_green]))

      # A page shows the new level at once, and the lamp has it a little later.
      {:ok, brighter} = House.tap({"home/the-barn", @lamp}, :brightness_up, house)
      assert_receive {:tapped, ^brighter, :taken}
      assert %{levels: level} = comes_to(@lamp, &(&1.levels != before))
      :ok = press(house, @lamp, :power_off)
      assert %{levels: off, chosen: []} = comes_to(@lamp, &(&1.state == :off))
      assert off == %{}
      :ok = House.push("home/the-barn", @lamp, house)
      assert %{levels: ^level, chosen: [:colour_green]} = comes_to(@lamp, &(&1.state == :on))
    end

    test "success: a white takes the place of a colour, and the level stays", %{snug: house} do
      :ok = press(house, @lamp, :colour_blue)
      assert %{levels: level} = comes_to(@lamp, &(&1.state == :on and &1.levels != %{}))
      :ok = press(house, @lamp, :colour_cold)
      assert %{levels: ^level} = comes_to(@lamp, &(&1.chosen == [:colour_cold]))
    end

    test "success: a wall switch shows on the page", %{snug: house, stand_in: stand_in} do
      :ok = StandIn.wall_switch("light.barn_ceiling", stand_in)
      assert comes_to(@ceiling, &(&1.state == :on))
      :ok = StandIn.wall_switch("light.barn_ceiling", stand_in)
      assert comes_to(@ceiling, &(&1.state == :off))
      assert [%{devices: [_ | _]}] = House.rooms(house)
    end

    test "failure: one with no power does not answer, and it comes back as it was", context do
      %{snug: house, stand_in: stand_in} = context
      :ok = StandIn.wall_switch("light.barn_ceiling", stand_in)
      assert %{levels: level} = comes_to(@ceiling, &(&1.state == :on))
      :ok = StandIn.cut_power("light.barn_ceiling", stand_in)
      assert %{has: [_ | _], keys: []} = comes_to(@ceiling, &(&1.state == :no_answer))
      assert House.push("home/the-barn", @ceiling, house) == {:error, :no_answer}
      :ok = StandIn.give_power("light.barn_ceiling", stand_in)
      assert %{levels: ^level} = comes_to(@ceiling, &(&1.state == :on))
    end

    test "failure: an off does nothing to one with no power, and Home Assistant says no word about that",
         %{test: test} do
      alone = start_alone(test, barn(), light_time: 0)
      assert_receive {:home_assistant, {:state, "light.barn_ceiling", %{state: "off"}}}
      :ok = StandIn.wall_switch("light.barn_ceiling", alone)
      assert_receive {:home_assistant, {:state, "light.barn_ceiling", %{state: "on"}}}
      :ok = StandIn.cut_power("light.barn_ceiling", alone)
      off = %{service: "light.turn_off", entity: "light.barn_ceiling", data: %{}}
      :ok = StandIn.send_action(alone, off)
      assert_receive {:home_assistant, {:done, ^off}}
      refute_received {:home_assistant, {:state, "light.barn_ceiling", %{state: "off"}}}
    end

    @tag :capture_log
    test "failure: one that hangs refuses each action, until it is back", context do
      %{snug: house, stand_in: stand_in} = context
      :ok = StandIn.stop_taking_keys("switch.barn_coffee_machine", stand_in)
      :ok = House.push("home/the-barn", @coffee, house)
      assert comes_to(@coffee, &(&1.state == :failed))
      :ok = StandIn.take_keys("switch.barn_coffee_machine", stand_in)
      :ok = House.push("home/the-barn", @coffee, house)
      assert comes_to(@coffee, &(&1.state == :on))
    end

    # What goes off by itself counts from there.
    test "success: only another state gives a thing a new moment", %{test: test} do
      alone = start_alone(test, barn(), light_time: 0)
      assert_receive {:home_assistant, {:state, "light.barn_ceiling", %{state: "off"} = start}}

      [on, brighter, off] =
        for {service, data, state} <- [
              {"light.turn_on", %{brightness_pct: 40}, "on"},
              {"light.turn_on", %{brightness_pct: 60}, "on"},
              {"light.turn_off", %{}, "off"}
            ] do
          action = %{service: service, entity: "light.barn_ceiling", data: data}
          :ok = StandIn.send_action(alone, action)
          assert_receive {:home_assistant, {:state, "light.barn_ceiling", %{state: ^state} = now}}
          now.since
        end

      assert brighter == on
      assert DateTime.compare(start.since, on) == :lt
      assert DateTime.compare(on, off) == :lt
    end

    test "success: a light says first that it is so, and then Home Assistant is done", %{
      test: test
    } do
      alone = start_alone(test, barn(), light_time: 1)
      on = %{service: "light.turn_on", entity: "light.barn_ceiling", data: %{brightness_pct: 40}}
      :ok = StandIn.send_action(alone, on)

      assert_receive {:home_assistant,
                      {:state, "light.barn_ceiling",
                       %{state: "on", attributes: %{"brightness" => 102}}}}

      assert_receive {:home_assistant, {:done, ^on}}
    end

    defp press(house, id, key) do
      :ok = House.press({"home/the-barn", id}, key, house)
      House.release({"home/the-barn", id}, key, house)
    end

    # This device, the first time that it is so. The first rooms of a house can have no devices yet.
    defp comes_to(id, so?) do
      receive do
        {:rooms, [%{devices: devices}]} ->
          device = Enum.find(devices, &(&1.id == id))
          if device != nil and so?.(device), do: device, else: comes_to(id, so?)
      after
        Orac.TestClock.patience() -> flunk("#{id} is never so")
      end
    end
  end

  describe "the areas" do
    test "success: each room is one, and a thing stays in its area when its file goes to another room",
         %{
           test: test
         } do
      link = start_alone(test, lamp_in("The Barn"))

      assert %{areas: [barn], things: [%{entity: "light.lamp", area: "the-barn"} = lamp]} =
               inventory()

      assert barn == %{id: "the-barn", name: "The Barn"}

      StandIn.follow(link, lamp_in("The Shed"))
      assert %{areas: [^barn, %{name: "The Shed"}], things: [^lamp]} = inventory()
    end

    test "success: Orac puts a thing into another one, also into a new one", %{test: test} do
      link = start_alone(test, lamp_in("The Barn"))
      inventory()
      new = {"config/area_registry/create", %{name: "The Shed"}}
      assert {:ok, %{"area_id" => shed}} = ask(link, new)
      assert %{areas: [_barn, %{id: ^shed, name: "The Shed"}]} = inventory()

      move = {"config/entity_registry/update", %{entity_id: "light.lamp", area_id: shed}}
      assert {:ok, _entry} = ask(link, move)
      assert %{things: [%{area: ^shed, own_area?: true}]} = inventory()
    end

    test "failure: it takes no question while it does not answer", %{test: test} do
      link = start_alone(test, lamp_in("The Barn"))
      :ok = StandIn.stop_answering(link)
      assert ask(link, {"config/area_registry/create", %{name: "The Shed"}}) == {:error, :down}
    end

    defp lamp_in(room),
      do: plans(%{"home/#{room}/lamp.device" => "type: light\nentity: light.lamp"})

    defp ask(link, {type, fields}), do: StandIn.ask(link, type, fields)
  end

  test "success: the house is in Great Britain, and it has a forecast that Orac can read", %{
    test: test
  } do
    link = start_alone(test, [den()])
    assert_receive {:home_assistant, {:region, %{country: "GB"}}}

    assert {:ok,
            %{now: now, hours: [_ | _], days: [%{temperature: 9.2, lowest: 2.8} | _]} = weather} =
             Weather.read(&StandIn.ask(link, &1, &2))

    assert %{wind: 13.7, wind_from: "south-west", humidity: 81} = now

    assert weather.units == %{
             temperature: "degrees Celsius",
             rain: "millimetres",
             wind: "kilometres per hour"
           }
  end

  test "success: the house has a shopping list that Orac can read and change", %{test: test} do
    link = start_alone(test, [den()])
    ask = &StandIn.ask(link, &1, &2)
    assert ShoppingList.read(ask) == {:ok, ["Bread", "6 eggs"]}

    assert {:ok, %{added: ["milk"], taken_off: ["Bread"], failed: []}} =
             ShoppingList.change(["milk"], ["bread"], ask)

    assert ShoppingList.read(ask) == {:ok, ["6 eggs", "milk"]}
  end

  describe "the states of rooms that are not in the house" do
    test "success: each thing says what it would say there", %{link: link} do
      assert {:ok, reports} = StandIn.states(link, barn())

      assert Enum.sort(Map.keys(reports)) ==
               barn() |> hd() |> Map.fetch!(:entities) |> Enum.sort()

      assert %{state: "off"} = reports["light.barn_ceiling"]
    end

    test "invariant: the house hears nothing of them", %{link: link} do
      {:ok, _reports} = StandIn.states(link, barn())
      :ok = StandIn.stop_answering(link)
      assert_receive {:rooms, [%{answering?: false}]}
      refute_received {:rooms, [_den, _barn]}
      :ok = StandIn.answer(link)
      assert_receive {:rooms, [%{answering?: true}]}
    end

    test "failure: it gives none while it does not answer", %{link: link} do
      :ok = StandIn.stop_answering(link)
      assert StandIn.states(link, barn()) == {:error, :down}
    end
  end

  test "invariant: a room comes back by itself, with what changed meanwhile", %{link: link} do
    :ok = StandIn.stop_answering(link)
    assert_receive {:rooms, [%{answering?: false}]}
    :ok = StandIn.harmony_remote(remote(), "Watch TV", link)
    :ok = StandIn.answer(link)
    assert_receive {:rooms, [%{answering?: true, remote: %{name: "Watch TV", state: :on}}]}
  end

  # A stand-in with no house. What it says comes to the test.
  defp start_alone(test, rooms, times \\ []) do
    link = Module.concat(test, Alone)
    options = [name: link, owner: self(), plans: fn -> rooms end] ++ times
    start_supervised!({StandIn, options}, id: link)
    link
  end

  # A house for rooms with no hub, beside the one of the Den, with a stand-in of its own.
  defp start_rooms(test, rooms, options \\ []) do
    house = Module.concat(test, SnugHouse)
    link = Module.concat(test, SnugStandIn)

    {timing, options} = Keyword.pop(options, :timing, [])
    timing = Keyword.merge([room_answer: 50, tile_answer: 50, wake_again: 10], timing)

    start_supervised!(
      {Server, name: house, plans: rooms, link: {StandIn, link}, timing: timing},
      id: house
    )

    :ok = House.subscribe(house)
    times = [start_time: 0, wake_time: 0, key_time: 0, hang_time: 0]
    options = [name: link, owner: house, plans: fn -> rooms end] ++ Keyword.merge(times, options)
    start_supervised!({StandIn, options}, id: link)
    # A push finds its room only when the house has heard all that the stand-in says at its start.
    Orac.TestClock.settle(link)
    House.rooms(house)
    %{snug: house, stand_in: link}
  end
end
