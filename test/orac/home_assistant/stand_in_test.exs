defmodule Orac.HomeAssistant.StandInTest do
  use Orac.HouseCase, async: true

  alias Orac.HomeAssistant.StandIn
  alias Orac.House.{Key, Keyboard, Plan, Server, TypedText}

  setup %{test: test} do
    house = Module.concat(test, House)
    link = Module.concat(test, StandIn)

    start_supervised!(
      {Server, name: house, plans: [den()], link: {StandIn, link}, timing: [tile_answer: 50]}
    )

    :ok = House.subscribe(house)
    start_supervised!({StandIn, name: link, owner: house, plans: [den()], start_time: 0})
    assert_receive {:rooms, [%{answering?: true, volume: %{level: 30}}]}
    %{house: house, link: link}
  end

  test "success: an activity starts, and then runs", %{house: house} do
    :ok = House.push("the_den", "watch_films", house)
    assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :changing}}]}
    assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :on}}]}
  end

  test "invariant: a hub starts one activity at a time, and the next push waits", %{test: test} do
    hub = remote()
    alone = start_alone(test, [den()], start_time: 1)

    for id <- ["watch_films", "watch_tv", "off"] do
      {:ok, tile} = Plan.tile(den(), id)
      :ok = StandIn.send_action(alone, tile.action)
    end

    for current_and_starting <- [
          {"PowerOff", nil},
          {"Watch Films", "Watch Films"},
          {"Watch Films", nil},
          {"Watch TV", "Watch TV"},
          {"Watch TV", nil},
          {"PowerOff", "PowerOff"},
          {"PowerOff", nil}
        ] do
      assert_receive {:home_assistant, {:state, ^hub, %{attributes: said}}}
      assert {said["current_activity"], said["activity_starting"]} == current_and_starting
    end
  end

  test "invariant: a push on the activity that the hub names already does nothing", %{test: test} do
    hub = remote()
    alone = start_alone(test, [den()], start_time: 0)
    {:ok, %{action: films}} = Plan.tile(den(), "watch_films")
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
      films = push(alone, "watch_films")
      assert words(4) == [off(), starts("Watch Films"), {:done, films}, runs("Watch Films")]
    end

    test "success: a push that waits for that one has its own", %{test: test} do
      alone = start_alone(test, [den()], start_time: 1)
      [films, tv] = for id <- ["watch_films", "watch_tv"], do: push(alone, id)

      assert words(7) ==
               [off(), starts("Watch Films"), {:done, films}, runs("Watch Films")] ++
                 [starts("Watch TV"), {:done, tv}, runs("Watch TV")]
    end

    test "failure: the hub can say late that one activity runs", %{test: test} do
      alone = start_alone(test, [den()], start_time: 0, late_time: 60_000)
      :ok = StandIn.delay_next_last_word(alone)
      films = push(alone, "watch_films")
      assert words(3) == [off(), starts("Watch Films"), {:done, films}]
      again = push(alone, "watch_films")
      assert words(1) == [{:done, again}]
      :ok = StandIn.harmony_remote(remote(), "Watch TV", alone)
      assert words(2) == [starts("Watch TV"), runs("Watch TV")]
    end

    test "invariant: the next push waits for that word", %{test: test} do
      alone = start_alone(test, [den()], start_time: 0, late_time: 1)
      :ok = StandIn.delay_next_last_word(alone)
      [films, tv] = for id <- ["watch_films", "watch_tv"], do: push(alone, id)

      assert words(7) ==
               [off(), starts("Watch Films"), {:done, films}, runs("Watch Films")] ++
                 [starts("Watch TV"), {:done, tv}, runs("Watch TV")]
    end

    test "invariant: a Harmony remote ends the start that is on its way", %{test: test} do
      alone = start_alone(test, [den()], start_time: 60_000)
      films = push(alone, "watch_films")
      :ok = StandIn.harmony_remote(remote(), "Watch TV", alone)
      assert words(4) == [off(), starts("Watch Films"), {:done, films}, starts("Watch TV")]
    end

    test "failure: a push that starts nothing is done all the same", %{test: test} do
      alone = start_alone(test, [den()], start_time: 0)
      :ok = StandIn.miss_next_start(alone)
      missed = push(alone, "watch_films")
      assert words(2) == [off(), {:done, missed}]
      films = push(alone, "watch_films")
      assert words(3) == [starts("Watch Films"), {:done, films}, runs("Watch Films")]
      again = push(alone, "watch_films")
      assert words(1) == [{:done, again}]
    end

    test "success: with a late hub, the page has the activity and its keys before the hub says it",
         %{
           test: test
         } do
      %{snug: house, stand_in: stand_in} =
        start_rooms(test, [den()], late_time: 60_000, timing: [last_word: 0])

      assert_receive {:rooms, [%{answering?: true, volume: %{level: 30}}]}
      :ok = StandIn.delay_next_last_word(stand_in)
      :ok = House.push("the_den", "watch_films", house)
      assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :changing}}]}
      assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :on}}]}
      assert House.press("the_den", :up, house) == :ok
      :ok = House.push("the_den", "watch_tv", house)
      assert_receive {:rooms, [%{remote: %{name: "Watch TV", state: :changing, keys: keys}}]}
      refute :up in keys
    end

    defp push(alone, id) do
      {:ok, %{action: action}} = Plan.tile(den(), id)
      :ok = StandIn.send_action(alone, action)
      action
    end

    # So many words about the hub and the pushes, in the order in which they came. The first one is that the room is off.
    defp words(count) do
      for _word <- 1..count do
        assert_receive {:home_assistant, word}
                       when elem(word, 0) == :done or
                              (elem(word, 0) == :state and elem(word, 1) == "remote.den")

        what(word)
      end
    end

    defp what({:state, _hub, %{attributes: said}}), do: said
    defp what({:done, action}), do: {:done, action}

    defp off, do: hub_report("PowerOff").attributes
    defp starts(activity), do: hub_report(activity, activity).attributes
    defp runs(activity), do: hub_report(activity).attributes
  end

  test "success: a Harmony remote starts one and turns the room off", %{link: link} do
    :ok = StandIn.harmony_remote(remote(), "Watch TV", link)
    assert_receive {:rooms, [%{remote: %{name: "Watch TV", state: :on}}]}
    forget_rooms()
    :ok = StandIn.harmony_remote(remote(), "PowerOff", link)
    assert_receive {:rooms, [%{remote: nil}]}
  end

  test "success: the speaker follows the volume keys", %{house: house} do
    :ok = House.push("the_den", "watch_films", house)
    :ok = House.press("the_den", :volume_down, house)
    assert_receive {:rooms, [%{volume: %{level: 28, muted?: false}}]}
    :ok = House.press("the_den", :mute, house)
    assert_receive {:rooms, [%{volume: %{level: 28, muted?: true}}]}
  end

  test "success: the devices take their keys while the room is off", %{house: house} do
    assert House.press({"the_den", "television"}, :power_on, house) == :ok
    assert House.press({"the_den", "speaker"}, :volume_up, house) == :ok
    assert_receive {:rooms, [%{remote: nil, volume: %{level: 32, muted?: false}}]}
  end

  test "success: a tile that no hub knows turns on and off", %{house: house} do
    :ok = House.push("the_den", "lamp", house)
    assert_receive {:rooms, [%{tiles: [_, _, _, %{id: "lamp", state: :on} | _]}]}
    forget_rooms()
    :ok = House.push("the_den", "lamp", house)
    assert_receive {:rooms, [%{tiles: [_, _, _, %{id: "lamp", state: :off} | _]}]}
  end

  test "failure: a start that comes to nothing shows on its tile", %{house: house, link: link} do
    :ok = StandIn.miss_next_start(link)
    :ok = House.push("the_den", "watch_films", house)
    assert_receive {:rooms, [%{tiles: [%{id: "watch_films", state: :failed} | _]}]}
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
      {:ok, %{power: [on]}} = Plan.tile(den(), "watch_tv")
      :ok = StandIn.send_action(alone, on)
      assert_receive {:home_assistant, {:state, "media_player.den", %{state: "playing"}}}
    end

    test "success: one that sleeps deeply wakes only by its one key for on and off", %{test: test} do
      plan = den(speaker_follows_television: true, wakes_by_toggle: true)
      alone = start_den(test, plans: [plan], quiet_time: 0)
      {:ok, %{television: %{on: on, toggle: toggle}}} = Plan.tile(plan, "watch_tv")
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
      attic = [
        [name: "Television", kind: :samsung_tv, id: "attic_tv"],
        [name: "Roku", kind: :roku, id: "attic_roku"]
      ]

      rooms = [
        snug([:samsung_tv, :apple_tv]),
        Plan.build([name: "The Attic", devices: attic], nil)
      ]

      # The Apple TV wakes by the first wake here. A second one would bring a television that missed the first.
      context = start_rooms(test, rooms, missing: ["the_attic"], timing: [wake_again: 60_000])
      assert_receive {:rooms, [%{tiles: [_watch, %{id: "off", state: :on}]}, %{tiles: []}]}
      context
    end

    test "success: the player wakes, and the television follows it, on and off", %{snug: house} do
      :ok = House.push("the_snug", "watch_apple_tv", house)
      assert_receive {:rooms, [%{remote: %{state: :changing}, volume: nil}, _attic]}
      assert_receive {:rooms, [%{remote: %{state: :on}, volume: %{level: 20}}, _attic]}
      forget_rooms()
      :ok = House.push("the_snug", "off", house)
      assert_receive {:rooms, [%{remote: nil, volume: nil, tiles: [_, %{state: :on}]}, _attic]}
    end

    test "success: the volume keys turn the sound of the television", %{snug: house} do
      :ok = House.push("the_snug", "watch_apple_tv", house)
      assert_receive {:rooms, [%{remote: %{state: :on}, volume: %{level: 20}}, _attic]}
      :ok = House.press("the_snug", :volume_up, house)
      assert_receive {:rooms, [%{volume: %{level: 21, muted?: false}}, _attic]}
      :ok = House.press({"the_snug", "television"}, :mute, house)
      assert_receive {:rooms, [%{volume: %{level: 21, muted?: true}}, _attic]}
    end

    test "failure: a television that does not follow shows on the tile", context do
      :ok = StandIn.miss_next_start(context.stand_in)
      :ok = House.push("the_snug", "watch_apple_tv", context.snug)
      assert_receive {:rooms, [%{tiles: [%{state: :failed}, _off]}, _attic]}
    end

    test "success: a room is empty until somebody sets it up, and then it works", context do
      assert House.push("the_attic", "watch_roku", context.snug) == {:error, :unknown_tile}
      :ok = StandIn.set_up("the_attic", context.stand_in)

      assert_receive {:rooms,
                      [_snug, %{tiles: [%{id: "watch_roku", state: :off}, %{state: :on}]}]}

      :ok = House.push("the_attic", "watch_roku", context.snug)
      assert_receive {:rooms, [_snug, %{remote: %{name: "Watch Roku", state: :on}}]}
    end
  end

  describe "a room with an Apple TV alone" do
    setup %{test: test} do
      context = start_rooms(test, [snug([:apple_tv])])
      assert_receive {:rooms, [%{tiles: [%{state: :off}, %{id: "off", state: :on}]}]}
      context
    end

    test "success: it wakes and sleeps, and it takes the volume", %{snug: house} do
      :ok = House.push("the_snug", "watch_apple_tv", house)
      assert_receive {:rooms, [%{remote: %{state: :on}, volume: nil}]}
      assert House.press("the_snug", :volume_up, house) == :ok
      forget_rooms()
      :ok = House.push("the_snug", "off", house)
      assert_receive {:rooms, [%{remote: nil, tiles: [_watch, %{state: :on}]}]}
    end

    test "success: one that sleeps on after the first wake comes on by a later one", context do
      :ok = StandIn.miss_next_start(context.stand_in)
      :ok = House.push("the_snug", "watch_apple_tv", context.snug)
      assert_receive {:rooms, [%{tiles: [%{state: :changing}, _off]}]}
      assert_receive {:rooms, [%{tiles: [%{state: :on}, _off]}]}
    end

    test "failure: right after its off it takes no wake, and that shows on the tile", %{
      snug: house
    } do
      for {tile, tiles} <- [
            {"watch_apple_tv", [:on, :off]},
            {"off", [:off, :on]},
            {"watch_apple_tv", [:failed, :on]}
          ] do
        forget_rooms()
        :ok = House.push("the_snug", tile, house)
        [watch, off] = tiles
        assert_receive {:rooms, [%{tiles: [%{state: ^watch}, %{state: ^off}]}]}
      end
    end

    test "success: some time after its off it takes one again, with no second push", %{test: test} do
      %{snug: house} = start_rooms(Module.concat(test, Later), [snug([:apple_tv])], deaf_time: 15)

      for {tile, state} <- [{"watch_apple_tv", :on}, {"off", :off}, {"watch_apple_tv", :on}] do
        forget_rooms()
        :ok = House.push("the_snug", tile, house)
        assert_receive {:rooms, [%{tiles: [%{state: ^state}, _off]}]}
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
            fn -> House.push("the_snug", "off", house) end,
            fn -> House.press({"the_snug", "apple_tv"}, :power_off, house) end
          ] do
        # The off has to reach the house before the Apple TV is awake, also on a busy machine.
        :ok = :sys.suspend(stand_in)
        :ok = House.push("the_snug", "watch_apple_tv", house)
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
      :ok = House.push("the_snug", "watch_apple_tv", context.snug)
      assert_receive {:rooms, [%{tiles: [%{state: :failed}, _off]}]}
    end

    @tag :capture_log
    test "failure: one that hangs takes no key, until it is back", context do
      %{snug: house, stand_in: stand_in} = context
      :ok = StandIn.stop_taking_keys("remote.snug_apple_tv", stand_in)
      :ok = House.press({"the_snug", "apple_tv"}, :home, house)
      assert_receive {:not_taken, {"the_snug", "apple_tv"}, :home, "Apple TV"}
      :ok = StandIn.take_keys("remote.snug_apple_tv", stand_in)
      :ok = House.push("the_snug", "watch_apple_tv", house)
      assert_receive {:rooms, [%{remote: %{state: :on}}]}
    end
  end

  describe "a typed text" do
    test "success: OK opens a field on the Apple TV, a new text takes the place of the old one, and Back leaves it",
         %{test: test} do
      %{snug: house, stand_in: stand_in} = start_rooms(test, [snug([:apple_tv])])
      :ok = House.push("the_snug", "watch_apple_tv", house)
      assert_receive {:rooms, [%{remote: %{state: :on, text: %{field: :closed}}}]}
      :ok = House.press("the_snug", :ok, house)
      assert_receive {:rooms, [%{remote: %{text: %{field: :open}}}]}

      for text <- ["the news", "two words"],
          do: assert(type(text, house, stand_in) == {:ok, text})

      forget_rooms()
      :ok = House.press("the_snug", :back, house)
      assert_receive {:rooms, [%{remote: %{text: %{field: :closed}}}]}
      assert StandIn.text("the_snug", stand_in) == ""
    end

    test "success: an off leaves the field too", %{test: test} do
      link = start_alone(test, [snug([:apple_tv])])
      %{remote: remote, sensor: sensor} = way(:apple_tv)
      assert_receive {:home_assistant, {:state, ^sensor, %{state: "off"}}}
      :ok = StandIn.text_field("the_snug", :open, link)
      assert_receive {:home_assistant, {:state, ^sensor, %{state: "on"}}}
      off = %{service: "remote.send_command", entity: remote, data: %{command: "suspend"}}
      StandIn.send_action(link, off)
      assert_receive {:home_assistant, {:state, ^sensor, %{state: "off"}}}
    end

    test "success: on a Roku a new one takes the place of the last one, and after a key it comes behind it",
         %{test: test} do
      %{snug: house, stand_in: stand_in} = start_rooms(test, [snug([:roku])])
      for text <- ["one", "two"], do: assert(type(text, house, stand_in) == {:ok, text})
      {:ok, down} = House.tap("the_snug", :down, house)
      assert_receive {:tapped, ^down, :taken}
      assert type(" words", house, stand_in) == {:ok, "two words"}
      {:ok, home} = House.tap("the_snug", :home, house)
      assert_receive {:tapped, ^home, :taken}
      assert StandIn.text("the_snug", stand_in) == ""
    end

    # The app does not see the Roku's own remote.
    test "failure: when somebody left the field on the Roku itself, the next text goes nowhere",
         %{
           test: test
         } do
      %{snug: house, stand_in: stand_in} = start_rooms(test, [snug([:roku])])
      assert type("one", house, stand_in) == {:ok, "one"}
      :ok = StandIn.text_field("the_snug", :closed, stand_in)
      assert type("two", house, stand_in) == {:ok, ""}
    end

    test "failure: an Apple TV takes none while no field is open there", %{test: test} do
      link = start_alone(test, [snug([:apple_tv])])
      text = Keyboard.type(way(:apple_tv), typed("the news"))
      StandIn.send_action(link, text)
      assert_receive {:home_assistant, {:refused, ^text, "No text input field is focused"}}
      :ok = StandIn.text_field("the_snug", :open, link)
      StandIn.send_action(link, text)
      assert_receive {:home_assistant, {:done, ^text}}
      assert StandIn.text("the_snug", link) == "the news"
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
      :ok = House.send_text("the_snug", text, house)
      assert_receive {:text, "the_snug", result}
      {result, StandIn.text("the_snug", stand_in)}
    end

    defp way(kind) do
      [{_activity, way}] = Map.to_list(snug([kind]).keyboards)
      way
    end

    defp typed(text) do
      {:ok, typed} = TypedText.new(text)
      typed
    end
  end

  describe "a room with an old television for its sound" do
    setup %{test: test} do
      context = start_rooms(test, [snug([:old_samsung_tv, :apple_tv], apple_tv: [volume: false])])
      assert_receive {:rooms, [%{tiles: [%{state: :off}, %{id: "off", state: :on}]}]}
      context
    end

    test "success: that one comes on and goes off with the player, and it says no level", %{
      snug: house
    } do
      assert House.press({"the_snug", "old_television"}, :mute, house) == {:error, :no_answer}
      :ok = House.push("the_snug", "watch_apple_tv", house)
      assert_receive {:rooms, [%{volume: nil, devices: [%{keys: [_ | _]}, _apple_tv]}]}
      for key <- Key.sound(), do: assert(House.press("the_snug", key, house) == :ok)
      forget_rooms()
      :ok = House.push("the_snug", "off", house)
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
      :ok = House.push("the_snug", "watch_apple_tv", context.snug)
      assert_receive {:rooms, [%{tiles: [%{state: :on}, _], devices: [%{keys: [_ | _]}, _]}]}
    end
  end

  describe "an Apple TV with a remote of its own, behind a hub" do
    setup %{test: test} do
      context = start_rooms(test, [den(direct: %{"Player" => "remote.den_player"})])
      assert_receive {:rooms, [%{answering?: true, volume: %{level: 30}}]}
      context
    end

    @tag :capture_log
    test "success: a push connects it, and from then on it takes its keys itself", context do
      %{snug: house, stand_in: stand_in} = context
      :ok = House.push("the_den", "watch_films", house)
      assert_receive {:rooms, [%{remote: %{state: :on}}]}
      :ok = House.press("the_den", :ok, house)
      :ok = StandIn.stop_taking_keys("remote.den_player", stand_in)
      :ok = House.press("the_den", :back, house)
      assert_receive {:not_taken, "the_den", :back, "Player"}
    end

    test "failure: a start that comes to nothing shows on its tile there too", context do
      :ok = StandIn.miss_next_start(context.stand_in)
      :ok = House.push("the_den", "watch_films", context.snug)
      assert_receive {:rooms, [%{tiles: [%{id: "watch_films", state: :failed} | _]}]}
    end
  end

  test "invariant: a room comes back by itself, with what changed meanwhile", %{link: link} do
    :ok = StandIn.stop_answering(link)
    assert_receive {:rooms, [%{answering?: false}]}
    :ok = StandIn.harmony_remote(remote(), "Watch TV", link)
    :ok = StandIn.answer(link)
    assert_receive {:rooms, [%{answering?: true, remote: %{name: "Watch TV", state: :on}}]}
  end

  # Drops the rooms that the house has told this test until now. At the start, a room is off too.
  defp forget_rooms do
    receive do
      {:rooms, _rooms} -> forget_rooms()
    after
      0 -> :ok
    end
  end

  # A stand-in with no house. What it says comes to the test.
  defp start_alone(test, rooms, times \\ []) do
    link = Module.concat(test, Alone)
    options = [name: link, owner: self(), plans: rooms] ++ times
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
    options = [name: link, owner: house, plans: rooms] ++ Keyword.merge(times, options)
    start_supervised!({StandIn, options}, id: link)
    # A push finds its room only when the house has heard all that the stand-in says at its start.
    :sys.get_state(link)
    House.rooms(house)
    %{snug: house, stand_in: link}
  end
end
