defmodule Orac.HouseTest do
  use Orac.HouseCase, async: true

  import ExUnit.CaptureLog

  @first_repeat 40
  @repeat 10
  @louder 20
  @between_holds 5
  @longest_hold 1_000
  @tile_answer 100
  @room_answer 300
  @before 25
  @afterwards 50
  @longest_start 600

  # How often a page says that a key is still down: once for each two of the fastest repeats.
  @a_word 2 * @repeat

  @timing [
    first_repeat: @first_repeat,
    repeat: @repeat,
    louder: @louder,
    between_holds: @between_holds,
    longest_hold: @longest_hold,
    longest_arrow: @longest_hold,
    tile_answer: @tile_answer,
    before: @before,
    afterwards: @afterwards,
    longest_start: @longest_start
  ]

  @camera "type: camera\nentity: camera.hut"

  # In the Den, Watch Films needs this key before the off.
  @needs_key [watch_films: "before off: Back"]

  # A house with a second room, and in that one is only a camera.
  defp start_with_a_camera(test) do
    house = start_house(test, rooms: plans(%{"home/The Hut/door.device" => @camera}))
    say(house, {:state, "camera.hut", %{state: "idle", attributes: %{}}})
    house
  end

  describe "a camera" do
    test "success: Orac's app gets the rooms with it, and hears of each change", %{test: test} do
      house = start_with_a_camera(test)
      :ok = House.subscribe_with_cameras(house)
      assert [_den, %{devices: [%{name: "Door", state: nil}]}] = House.rooms_with_cameras(house)
      say(house, {:state, "camera.hut", %{state: "unavailable", attributes: %{}}})
      assert_receive {:rooms, [_den, %{devices: [%{name: "Door", state: :no_answer}]}] = rooms}
      assert House.rooms_with_cameras(house) == rooms
    end

    test "invariant: no other screen gets it, or hears that something changed", %{test: test} do
      house = start_with_a_camera(test)
      :ok = House.subscribe(house)
      rooms = House.rooms(house)
      forget_rooms()
      say(house, {:state, "camera.hut", %{state: "unavailable", attributes: %{}}})
      assert House.rooms(house) == rooms
      assert [_den, %{devices: [], panel: %{rows: []}}] = rooms
      refute_received {:rooms, _rooms}
    end

    test "failure: it takes no push and no key, as if it were not there", %{test: test} do
      house = start_with_a_camera(test)
      hut = "home/the-hut"
      assert House.push(hut, "home/the-hut/door", house) == {:error, :unknown_tile}
      assert House.confirm_push(hut, "home/the-hut/door", house) == {:error, :unknown_tile}
      assert House.press({hut, "home/the-hut/door"}, :ok, house) == {:error, :unknown_device}
      assert House.tap({hut, "home/the-hut/door"}, :ok, house) == {:error, :unknown_device}
      assert sent() == []
    end
  end

  describe "the screens" do
    test "success: every screen hears of a change, also one that a Harmony remote made", %{
      test: test
    } do
      house = start_house(test)
      :ok = House.subscribe(house)
      say(house, {:state, remote(), hub_report("Watch TV", "Watch TV")})
      assert_receive {:rooms, [%{remote: %{name: "Watch TV", state: :changing}}]}
      assert %{remote: %{name: "Watch TV", state: :changing}} = room(house)
    end

    test "invariant: a room keeps its last known state while Home Assistant is away", %{
      test: test
    } do
      house = start_house(test, activity: "Watch Films")
      say(house, :down)
      assert %{answering?: false, remote: %{name: "Watch Films"}} = room(house)
      assert House.press("home/the-den", :ok, house) == {:error, :no_answer}
    end

    test "success: they can ask for the country, as soon as Home Assistant has said it", %{
      test: test
    } do
      house = start_house(test)
      assert House.region(house) == %{country: nil, time_zone: nil, language: nil}
      say(house, {:region, %{country: "GB", time_zone: nil, language: "en"}})
      assert House.region(house) == %{country: "GB", time_zone: nil, language: "en"}
    end

    test "success: they hear the language of the names, also when somebody changes it", %{
      test: test
    } do
      house = start_house(test)
      :ok = House.subscribe(house)
      assert room(house).language == nil

      for language <- ["de", "nl"] do
        say(house, {:region, %{country: nil, time_zone: nil, language: language}})
        assert_receive {:rooms, [%{language: ^language}]}
        assert room(house).language == language
      end
    end

    test "failure: a room whose hub is not in Home Assistant takes no key", %{test: test} do
      house = start_house(test, activity: "Watch Films")
      say(house, {:missing, remote()})
      assert %{answering?: false, remote: %{name: "Watch Films"}} = room(house)
      assert House.press("home/the-den", :ok, house) == {:error, :no_answer}
    end
  end

  # One word of a person can change a hundred things.
  describe "changes that come in together" do
    @hut "home/the-hut"
    @lamps for n <- 1..9, do: "light.hut_#{n}"

    setup %{test: test} do
      files =
        for "light.hut_" <> n = lamp <- @lamps,
            into: %{},
            do: {"home/The Hut/lamp #{n}.device", "type: light\nentity: #{lamp}"}

      house = start_house(test, rooms: plans(files), answers: :by_hand)
      for lamp <- @lamps, do: say(house, {:state, lamp, switched(lamp, "off")})
      _rooms = House.rooms(house)
      :ok = House.subscribe(house)
      %{house: house}
    end

    test "success: each screen hears of all of them at once", %{house: house} do
      together(house, for(lamp <- @lamps, do: {:state, lamp, switched(lamp, "on")}))
      assert heard() == [for(_lamp <- @lamps, do: :on)]
    end

    test "invariant: who taps a key hears what it has changed, and then that it was taken", %{
      house: house
    } do
      {:ok, ref} = House.tap({@hut, @hut <> "/lamp-1"}, :power_on, house)
      [action] = sent()
      heard()
      first = {:state, "light.hut_1", switched("light.hut_1", "on")}
      second = {:state, "light.hut_2", switched("light.hut_2", "on")}
      together(house, [first, {:done, action}, second])
      assert [[:on, :off | _others], {^ref, :taken}, [:on, :on | _same]] = heard()
    end

    test "invariant: what a person does is on each screen when the call is over", %{house: house} do
      :ok = House.push(@hut, @hut <> "/lamp-1", house)
      assert [[:changing, :off | _others]] = heard()
      {:ok, _ref} = House.tap({@hut, @hut <> "/lamp-2"}, :power_on, house)
      assert [[:changing, :changing, :off | _others]] = heard()
      :ok = House.press({@hut, @hut <> "/lamp-3"}, :power_on, house)
      assert [[:changing, :changing, :changing | _others]] = heard()
    end

    # The house finds all of them at once, because it stood still.
    defp together(house, events) do
      :ok = :sys.suspend(house)
      for event <- events, do: say(house, event)
      :ok = :sys.resume(house)
      House.rooms(house)
    end

    # Everything that this screen has heard, in order. Of the rooms, it is the state of each lamp.
    defp heard do
      receive do
        {:rooms, [_den, %{devices: devices}]} -> [lamps(devices) | heard()]
        {:tapped, ref, result} -> [{ref, result} | heard()]
      after
        0 -> []
      end
    end

    defp lamps(devices),
      do: for(%{id: @hut <> "/lamp-" <> _n, state: state} <- devices, do: state)
  end

  describe "a push" do
    test "success: it starts the activity, and every screen shows it on its way", %{test: test} do
      house = start_house(test)
      :ok = House.subscribe(house)
      assert House.push("home/the-den", "home/the-den/watch-tv", house) == :ok
      assert [%{service: "remote.turn_on", data: %{activity: "Watch TV"}}] = sent()
      assert_receive {:rooms, [%{remote: %{name: "Watch TV", state: :changing}}]}
    end

    test "failure: the tile says so when nothing answers in time", %{test: test} do
      house = start_house(test, timing: @timing)
      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      pass(house, @tile_answer - 1)
      assert %{"watch-tv" => :changing} = tiles(room(house))
      pass(house, 1)
      assert %{"watch-tv" => :failed} = tiles(room(house))
    end

    test "success: its time begins after the end of another start", %{test: test} do
      house = start_house(test, timing: @timing)
      say(house, {:state, remote(), hub_report("Watch Films", "Watch Films")})
      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      pass(house, @longest_start - 1)
      say(house, {:state, remote(), hub_report("Watch Films")})
      pass(house, @tile_answer - 1)
      assert %{"watch-tv" => :changing} = tiles(room(house))
      pass(house, 1)
      assert %{"watch-tv" => :failed} = tiles(room(house))
    end

    test "success: after quick pushes, the room goes to the last one, with no stop in between", %{
      test: test
    } do
      house = start_house(test, activity: "Watch TV")
      push_all(house, "home/the-den", ["watch-films", "off", "watch-tv"])
      say(house, {:state, remote(), hub_report("Watch Films", "Watch Films")})
      assert %{"watch-tv" => :changing} = tiles(room(house))
      assert [%{data: %{activity: "Watch Films"}}] = sent()
      say(house, {:state, remote(), hub_report("Watch Films")})
      assert %{"watch-tv" => :changing} = tiles(room(house))
      assert [%{data: %{activity: "Watch TV"}}] = sent()
    end

    test "success: the television gets its key for off again when the hub has been done for a time",
         %{test: test} do
      house = start_house(test, activity: "Watch Films", timing: @timing)
      :ok = House.push("home/the-den", "home/the-den/off", house)
      say(house, {:state, remote(), hub_report("PowerOff", "PowerOff")})
      pass(house, @longest_start - 1)
      say(house, {:state, remote(), hub_report("PowerOff")})
      pass(house, @afterwards - 1)
      assert [%{service: "remote.turn_off"}] = sent()
      pass(house, 1)
      assert commands(sent()) == ["PowerOff"]
    end

    test "success: off sends the key that its activity needs, and the hub's own off some time later",
         %{test: test} do
      house = start_house(test, den: @needs_key, activity: "Watch Films", timing: @timing)
      :ok = House.push("home/the-den", "home/the-den/off", house)
      pass(house, @before - 1)
      assert commands(sent()) == ["Back"]
      pass(house, 1)
      assert [%{service: "remote.turn_off", entity: "remote.den"}] = sent()
    end

    test "success: a push on that activity in time takes the off back for good", %{test: test} do
      house = start_house(test, den: @needs_key, activity: "Watch Films", timing: @timing)
      push_all(house, "home/the-den", ["off", "watch-films"])
      pass(house, @longest_start)
      assert commands(sent()) == ["Back"]
      assert %{"watch-films" => :on, "off" => :off} = tiles(room(house))
    end

    test "invariant: nothing goes out before a person pushes: no start, no page and no change of the room",
         %{test: test} do
      house = start_house(test, den: @needs_key, activity: "Watch Films", timing: @timing)
      :ok = House.subscribe(house)

      off_and_on = [
        hub_report("Watch Films", "PowerOff"),
        hub_report("PowerOff"),
        hub_report("PowerOff", "Watch Films"),
        hub_report("Watch Films"),
        %{state: "unavailable", attributes: %{}},
        hub_report("Watch Films")
      ]

      for event <- Enum.map(off_and_on, &{:state, remote(), &1}) ++ [:down, :up] do
        say(house, event)
        pass(house, @longest_start)
      end

      assert %{"watch-films" => :on} = tiles(room(house))
      assert sent() == []
    end

    test "failure: a push behind a start that never ends goes out after the time of that start",
         %{
           test: test
         } do
      house = start_house(test, timing: @timing)
      say(house, {:state, remote(), hub_report("Watch Films", "Watch Films")})
      pass(house, div(@longest_start, 2))
      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      pass(house, div(@longest_start, 2) - 1)
      assert sent() == []
      pass(house, 1)
      assert [%{data: %{activity: "Watch TV"}}] = sent()
    end

    test "failure: a push behind a hub that went away says so in the end, and never goes out", %{
      test: test
    } do
      house = start_house(test, timing: @timing)
      say(house, {:state, remote(), hub_report("Watch Films", "Watch Films")})
      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      say(house, {:missing, remote()})
      pass(house, @longest_start + @tile_answer - 1)
      assert %{"watch-tv" => :changing} = tiles(room(house))
      pass(house, 1)
      assert %{"watch-tv" => :failed} = tiles(room(house))
      assert sent() == []
    end

    @tag :capture_log
    test "failure: a push that Home Assistant refuses makes way for the one behind it", %{
      test: test
    } do
      house = start_house(test)
      :ok = House.push("home/the-den", "home/the-den/watch-films", house)
      [refused] = sent()
      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      say(house, {:refused, refused, :no_answer})
      assert %{"watch-tv" => :changing} = tiles(room(house))
      assert [%{data: %{activity: "Watch TV"}}] = sent()
    end

    test "failure: a start that the hub never ends counts as over after a time", %{test: test} do
      house = start_house(test, timing: @timing)
      say(house, {:state, remote(), hub_report("Watch TV", "Watch TV")})
      pass(house, @longest_start - 1)
      assert %{name: "Watch TV", state: :changing} = room(house).remote
      pass(house, 1)
      assert %{name: "Watch TV", state: :on} = room(house).remote
    end

    test "success: in a room with no hub, a step that waited goes out when its moment comes", %{
      test: test
    } do
      snug = snug([:samsung_tv, :apple_tv], apple_tv: "input: HDMI")
      house = start_house(test, rooms: [snug])
      say_all(house, snug_reports(:samsung_tv, "off") ++ snug_reports(:apple_tv, "off"))

      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      say_all(house, snug_reports(:apple_tv, "idle"))
      assert commands(sent()) == ["wakeup"]
      say_all(house, snug_reports(:samsung_tv, "on"))
      assert [%{name: "Watch Apple TV", state: :on}] = remotes(house)
      assert commands(sent()) == ["KEY_HDMI"]
    end

    test "failure: in a room with no hub, the tile gives the television a longer time", %{
      test: test
    } do
      timing = [tile_answer: @tile_answer, room_answer: @room_answer]
      house = start_house(test, rooms: [snug()], timing: timing)
      say_all(house, snug_reports(:samsung_tv, "off") ++ snug_reports(:apple_tv, "off"))
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      say_all(house, snug_reports(:apple_tv, "idle"))

      pass(house, @room_answer - 1)

      assert [_den, %{tiles: [%{name: "Watch Apple TV", state: :changing}, _off]}] =
               House.rooms(house)

      pass(house, 1)

      assert [_den, %{tiles: [%{name: "Watch Apple TV", state: :failed}, _off]}] =
               House.rooms(house)
    end

    test "failure: an unknown room is refused", %{test: test} do
      assert House.push("home/the-moon", "home/the-moon/watch-tv", start_house(test)) ==
               {:error, :unknown_room}
    end
  end

  describe "a key" do
    setup %{test: test} = context do
      rooms = Map.get(context, :rooms, [])
      %{house: start_house(test, activity: "Watch Films", timing: @timing, rooms: rooms)}
    end

    test "success: it goes out at once, and repeats while a person holds it", %{house: house} do
      assert House.press("home/the-den", :up, house) == :ok
      assert [%{data: %{command: "DirectionUp"}} = up] = sent()

      for time <- [@first_repeat, after_the_hold(up), after_the_hold(up)] do
        :ok = House.still_down("home/the-den", :up, house)
        pass(house, time - 1)
        assert sent() == []
        pass(house, 1)
        assert sent() == [up]
      end
    end

    test "success: a key that no hub holds repeats faster", %{house: house} do
      :ok = House.press("home/the-den", :volume_down, house)
      :ok = House.still_down("home/the-den", :volume_down, house)
      pass(house, @first_repeat)
      assert [_first, _second] = sent()
      pass(house, @repeat)
      assert [%{service: "media_player.volume_set"}] = sent()
    end

    test "invariant: the sound gets louder more slowly than it gets lower", %{house: house} do
      for {key, time} <- [volume_up: @louder, volume_down: @repeat] do
        :ok = House.press("home/the-den", key, house)
        :ok = House.still_down("home/the-den", key, house)
        pass(house, @first_repeat)
        _before = sent()
        pass(house, time - 1)
        assert sent() == []
        pass(house, 1)
        assert [%{service: "media_player.volume_set"}] = sent()
        :ok = House.release("home/the-den", key, house)
      end
    end

    # The file of a hub says how long it holds a key.
    @tag rooms:
           plans(%{
             "meta/types/harmony.device" => "type: harmony\nhold: 0.1 seconds\n",
             "home/The Loft/tv.device" => "type: tv\nhub: remote.loft\nhub name: TV\n"
           })
    test "invariant: where a hub has the keys of the sound, louder waits for it too", %{
      house: house
    } do
      say(house, {:state, "remote.loft", hub_report("PowerOff")})
      television = {"home/the-loft", "home/the-loft/tv"}

      for key <- [:volume_up, :volume_down] do
        :ok = House.press(television, key, house)
        :ok = House.still_down(television, key, house)
        pass(house, @first_repeat)
        assert [up, up] = sent()
        pass(house, after_the_hold(up) - 1)
        assert {key, sent()} == {key, []}
        pass(house, 1)
        assert {key, sent()} == {key, [up]}
        :ok = House.release(television, key, house)
      end
    end

    test "success: it stops when the person lets go", %{house: house} do
      :ok = House.press("home/the-den", :up, house)
      hold(house, "home/the-den", :up, @first_repeat)
      assert House.release("home/the-den", :up, house) == :ok
      assert_quiet(house, "home/the-den", :up)
    end

    test "failure: it stops when an activity starts, and does not go on after that", %{
      house: house
    } do
      :ok = House.press("home/the-den", :up, house)
      say(house, {:state, remote(), hub_report("Watch TV", "Watch TV")})
      assert_quiet(house, "home/the-den", :up)
      say(house, {:state, remote(), hub_report("Watch TV")})
      assert_quiet(house, "home/the-den", :up)
    end

    test "invariant: OK goes out once for each press, however long it is", %{house: house} do
      :ok = House.press("home/the-den", :ok, house)
      :ok = House.press("home/the-den", :ok, house)
      hold(house, "home/the-den", :ok, @longest_hold)
      assert commands(sent()) == ["OK"]
    end

    test "invariant: a screen that goes away lets its keys go", %{house: house} do
      down = &[House.press("home/the-den", :up, &1), House.still_down("home/the-den", :up, &1)]
      assert Task.await(Task.async(fn -> down.(house) end)) == [:ok, :ok]
      wait_until_it_watches_nobody(house)
      assert_quiet(house, "home/the-den", :up)
    end

    test "invariant: a key that nobody lets go stops by itself", %{house: house} do
      :ok = House.press("home/the-den", :up, house)
      hold(house, "home/the-den", :up, @longest_hold - @a_word)
      assert [_ | _] = sent()
      hold(house, "home/the-den", :up, @a_word)
      assert_quiet(house, "home/the-den", :up)
      # It is still down, so the key repeat of a browser does not start it again.
      :ok = House.press("home/the-den", :up, house)
      assert sent() == []
      assert_quiet(house, "home/the-den", :up)
    end

    test "invariant: a key stops when the room stops answering, also when it is back", %{
      house: house
    } do
      :ok = House.press("home/the-den", :up, house)
      say(house, :down)
      assert_quiet(house, "home/the-den", :up)
      say(house, :up)
      assert_quiet(house, "home/the-den", :up)
    end

    test "invariant: one hold makes the sound louder by 20 points at most", %{house: house} do
      say(house, {:state, speaker(), speaker_report(20)})

      holds = [
        {"home/the-den", 20, 40},
        {{"home/the-den", "home/the-den/speaker"}, 40, 60},
        {{"home/the-den", "home/the-den/television"}, 60, 80}
      ]

      for {key_of, from, to} <- holds do
        :ok = House.press(key_of, :volume_up, house)
        assert follow(house, key_of, :volume_up, from) == to
        :ok = House.press(key_of, :volume_up, house)
        assert follow(house, key_of, :volume_up, to) == to
        :ok = House.release(key_of, :volume_up, house)
      end
    end

    test "success: a new press after a release makes it louder again", %{house: house} do
      :ok = House.press("home/the-den", :volume_up, house)
      top = follow(house, "home/the-den", :volume_up, 30)
      :ok = House.release("home/the-den", :volume_up, house)
      :ok = House.press("home/the-den", :volume_up, house)
      assert follow(house, "home/the-den", :volume_up, top) > top
    end

    test "success: the way down has no such limit", %{house: house} do
      say(house, {:state, speaker(), speaker_report(90)})
      :ok = House.press("home/the-den", :volume_down, house)
      assert follow(house, "home/the-den", :volume_down, 90) == 0
    end

    test "success: two people can hold the same key, and each lets go of their own", %{
      house: house
    } do
      :ok = House.press("home/the-den", :up, house)

      other =
        Task.async(fn ->
          [House.press("home/the-den", :up, house), House.release("home/the-den", :up, house)]
        end)

      assert Task.await(other) == [:ok, :ok]
      _both_presses = sent()
      hold(house, "home/the-den", :up, @first_repeat)
      assert commands(sent()) == ["DirectionUp"]
    end
  end

  # A release can get stuck on its way. So a page says again and again that a key is still down.
  describe "the word that a key is still down" do
    setup %{test: test},
      do: %{house: start_house(test, activity: "Watch Films", timing: @timing)}

    test "failure: a key goes out once when no word comes", %{house: house} do
      :ok = House.press("home/the-den", :up, house)
      pass(house, @longest_hold)
      assert commands(sent()) == ["DirectionUp"]
    end

    test "invariant: after the last word it goes out twice more, however many came at once", %{
      house: house
    } do
      for words <- 1..5 do
        :ok = House.press("home/the-den", :up, house)
        [_the_press] = sent()
        for _word <- 1..words, do: :ok = House.still_down("home/the-den", :up, house)
        pass(house, @longest_hold - 1)
        assert commands(sent()) == ["DirectionUp", "DirectionUp"]
        :ok = House.release("home/the-den", :up, house)
      end
    end

    test "success: a late word lets the key go on, and makes no step by itself", %{house: house} do
      # With no word in time, the first repeat waits. With one, the key waits after its two repeats. Then some
      # words can come at once, and the key goes on at its own pace.
      for in_time <- [0, 1], late <- [1, 3] do
        :ok = House.press("home/the-den", :up, house)
        [up] = sent()
        for _word <- 1..in_time//1, do: :ok = House.still_down("home/the-den", :up, house)
        pass(house, @first_repeat + 2 * after_the_hold(up))
        assert sent() == List.duplicate(up, 2 * in_time)

        for _word <- 1..late, do: :ok = House.still_down("home/the-den", :up, house)
        pass(house, after_the_hold(up) - 1)
        assert sent() == []
        pass(house, 1)
        assert sent() == [up]
        :ok = House.release("home/the-den", :up, house)
      end
    end

    test "invariant: nothing goes out when the words that got stuck come with the release", %{
      house: house
    } do
      :ok = House.press("home/the-den", :up, house)
      pass(house, @first_repeat)
      [_the_press] = sent()
      for _word <- 1..5, do: :ok = House.still_down("home/the-den", :up, house)
      :ok = House.release("home/the-den", :up, house)
      assert_quiet(house, "home/the-den", :up)
    end

    test "invariant: the word of one screen does not count for another", %{house: house} do
      other = start_supervised!({Agent, fn -> :another_screen end})
      :ok = Agent.get(other, fn _ -> House.press("home/the-den", :up, house) end)
      hold(house, "home/the-den", :up, @longest_hold)
      assert commands(sent()) == ["DirectionUp"]
    end

    test "success: it does nothing for a key that is not down", %{house: house} do
      for target <- ["home/the-den", {"home/the-den", "home/the-den/projector"}, "no_such_room"],
          do: assert(House.still_down(target, :up, house) == :ok)

      pass(house, @longest_hold)
      assert sent() == []
    end
  end

  describe "a key of a device" do
    setup %{test: test} do
      rooms = [snug()]
      %{house: start_house(test, activity: "Watch Films", timing: @timing, rooms: rooms)}
    end

    test "success: it repeats while a person holds it, and stops when they let go", %{
      house: house
    } do
      television = {"home/the-den", "home/the-den/television"}
      :ok = House.press(television, :up, house)
      _the_press = sent()
      hold(house, television, :up, @first_repeat)
      assert [%{data: %{device: "Television"}}] = sent()
      assert House.release(television, :up, house) == :ok
      assert_quiet(house, television, :up)
    end

    test "invariant: to let go of it leaves the same key of the activity down", %{house: house} do
      :ok = House.press("home/the-den", :up, house)
      :ok = House.press({"home/the-den", "home/the-den/television"}, :up, house)
      :ok = House.release({"home/the-den", "home/the-den/television"}, :up, house)
      _both_presses = sent()
      hold(house, "home/the-den", :up, @first_repeat)
      assert [%{data: %{device: "Player"}}] = sent()
    end

    test "invariant: the sound of a television with no hub also stops by itself", %{house: house} do
      say_all(house, snug_reports(:samsung_tv, "on"))
      :ok = House.press({"home/the-snug", "home/the-snug/television"}, :volume_up, house)
      assert commands(sent()) == ["KEY_VOLUP"]

      hold(
        house,
        {"home/the-snug", "home/the-snug/television"},
        :volume_up,
        div(@longest_hold, 2)
      )

      assert_quiet(house, {"home/the-snug", "home/the-snug/television"}, :volume_up)
    end

    test "invariant: so does the sound that an Apple TV passes on", %{house: house} do
      say_all(house, snug_reports(:apple_tv, "idle"))
      :ok = House.press("home/the-snug", :volume_up, house)
      assert commands(sent()) == ["volume_up"]
      hold(house, "home/the-snug", :volume_up, div(@longest_hold, 2))
      assert_quiet(house, "home/the-snug", :volume_up)
    end

    test "failure: a device that the room does not have is refused", %{house: house} do
      assert House.press({"home/the-den", "home/the-den/projector"}, :up, house) ==
               {:error, :unknown_device}
    end
  end

  # Every other test sets the times for itself. Here they are the ones of the app.
  describe "a hold in the app" do
    @four_seconds 4_000
    @half_a_second 500
    @word_of_the_page 300

    setup %{test: test},
      do: %{house: start_house(test, activity: "Watch Films", rooms: [snug()])}

    # A list can be long. But when the end of a push gets lost, no room may get loud.
    for {keys, longest} <- [
          {~w(up down left right)a, 10_000},
          {~w(volume_down channel_up channel_down)a, 4_000}
        ],
        key <- keys do
      @tag key: key, longest: longest
      test "invariant: when nobody lets go of #{key}, it goes on for #{longest} ms, and no longer",
           %{house: house, key: key, longest: longest} do
        television = {"home/the-snug", "home/the-snug/television"}
        say_all(house, snug_reports(:samsung_tv, "on"))
        :ok = House.press(television, key, house)
        hold(house, television, key, longest - @half_a_second, @word_of_the_page)
        _until_then = sent()
        hold(house, television, key, @half_a_second, @word_of_the_page)
        assert [_one | _more] = sent()
        hold(house, television, key, longest, @word_of_the_page)
        assert sent() == []
      end
    end

    test "invariant: that is time enough to make the sound louder by 20 points", %{house: house} do
      :ok = House.press("home/the-den", :volume_up, house)
      assert follow(house, "home/the-den", :volume_up, 30, @four_seconds) == 50
    end

    test "success: the words of the page keep the rhythm even, also when each one is a little late",
         %{house: house} do
      for {key, first, pause} <- [{:volume_down, 400, 150}, {:up, 400, 250}], late <- [0, 90] do
        :ok = House.press("home/the-den", key, house)
        [_the_press] = sent()
        assert repeats(house, "home/the-den", key, late) == Enum.to_list(first..2_000//pause)
        :ok = House.release("home/the-den", key, house)
      end
    end
  end

  # The times are the ones of the app here too.
  describe "a volume key in the app, while the speaker starts to play its television" do
    # What a real speaker said, and the milliseconds since the report before.
    @start [
      {0, speaker_report(0)},
      {128, television_report(0)},
      {1_836, television_report(1)},
      {257, television_report(10)},
      {248, television_report(19)},
      {251, television_report(29)},
      {251, television_report(30)}
    ]
    @long_after 5_000

    setup %{test: test}, do: %{house: start_house(test, activity: "Watch Films")}

    test "success: it counts from the level before the start, until the speaker is back", %{
      house: house
    } do
      for reports <- 1..(length(@start) - 1) do
        {said, [{time, _next} | _later]} = Enum.split(@start, reports)
        speaker_says(house, said)
        pass(house, time - 1)
        assert level_after(house, :volume_up) == 0.32
        pass(house, @long_after)
        say(house, {:state, speaker(), speaker_report(30)})
      end
    end

    test "invariant: no screen hears of a start that ends at the old level", %{house: house} do
      before = room(house)
      :ok = House.subscribe(house)
      speaker_says(house, @start)
      pass(house, @long_after)
      assert room(house) == before
      refute_received {:rooms, _rooms}
    end

    test "failure: a 0 that no television follows is what a person wants", %{house: house} do
      speaker_says(house, Enum.take(@start, 1))
      pass(house, @half_a_second)
      assert level_after(house, :volume_up) == 0.02
    end

    test "failure: a level that rises no more counts half a second later", %{house: house} do
      speaker_says(house, Enum.take(@start, 4))
      pass(house, @half_a_second)
      assert level_after(house, :volume_up) == 0.12
    end
  end

  # With the times of the app. The hub and the speaker take the time that real ones took.
  describe "a television that misses the keys of its hub, in the app" do
    setup %{test: test} do
      house = start_house(test, den: [television: "seen by: speaker"])
      :ok = House.push("home/the-den", "home/the-den/watch-films", house)
      pass(house, 400)
      say(house, {:state, remote(), hub_report("Watch Films", "Watch Films")})
      [%{service: "remote.turn_on"}] = sent()
      %{house: house}
    end

    test "success: it gets its key for on twice, 6 seconds apart", %{house: house} do
      assert commands_in(house, 8_900) == []
      say(house, {:state, remote(), hub_report("Watch Films")})
      assert commands_in(house, 30_000) == [{1_000, "PowerOn"}, {7_000, "PowerOn"}]
    end

    test "success: when it comes on, its input follows 6 seconds later", %{house: house} do
      pass(house, 8_900)
      say(house, {:state, remote(), hub_report("Watch Films")})
      assert commands_in(house, 4_300) == [{1_000, "PowerOn"}]
      say(house, {:state, speaker(), television_report(30)})
      assert commands_in(house, 30_000) == [{6_000, "InputHdmi1"}]
    end

    test "invariant: it gets nothing when it came on by the hub", %{house: house} do
      pass(house, 2_600)
      say(house, {:state, speaker(), television_report(30)})
      pass(house, 6_300)
      say(house, {:state, remote(), hub_report("Watch Films")})
      assert commands_in(house, 30_000) == []
    end

    test "invariant: it gets nothing after a restart of Home Assistant", %{house: house} do
      pass(house, 8_900)
      say(house, {:state, remote(), hub_report("Watch Films")})
      assert commands_in(house, 2_000) == [{1_000, "PowerOn"}]
      for link <- [:down, :up], do: say(house, link)
      assert commands_in(house, 30_000) == []
    end

    @tag :capture_log
    test "failure: no screen hears of a key that a person did not ask for", %{house: house} do
      pass(house, 8_900)
      say(house, {:state, remote(), hub_report("Watch Films")})
      pass(house, 1_000)
      [on] = sent()
      say(house, {:refused, on, "Timeout communicating"})
      assert commands_in(house, 6_000) == [{6_000, "PowerOn"}]
      assert not_taken() == []
    end
  end

  # With the times of the app, and those of a real hub.
  describe "a hub that says late that its activity runs, in the app" do
    @done 3_700
    @last_word 2_000
    @late 33_000

    setup %{test: test} do
      house = start_house(test, activity: "Watch TV", answers: {:done, @done})
      :ok = House.push("home/the-den", "home/the-den/watch-films", house)
      say(house, {:state, remote(), hub_report("Watch Films", "Watch Films")})
      [%{service: "remote.turn_on"}] = sent()
      %{house: house}
    end

    test "success: the activity counts as started 2 seconds after Home Assistant is done", %{
      house: house
    } do
      pass(house, @done + @last_word - 1)
      assert %{"watch-films" => :changing} = tiles(room(house))
      assert House.press("home/the-den", :up, house) == {:error, :changing}
      pass(house, 1)
      assert %{"watch-films" => :on} = tiles(room(house))
      assert House.press("home/the-den", :up, house) == :ok
      assert commands(sent()) == ["DirectionUp"]
    end

    test "invariant: no screen hears of that time when the hub says it as a rule does", %{
      house: house
    } do
      pass(house, @done + 300)
      say(house, {:state, remote(), hub_report("Watch Films")})
      assert %{"watch-films" => :on} = tiles(room(house))
      :ok = House.subscribe(house)
      pass(house, @late)
      refute_received {:rooms, _rooms}
      assert sent() == []
    end

    test "success: a push on another activity goes out as soon as the hub has said it", %{
      house: house
    } do
      pass(house, @done + @last_word)
      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      pass(house, @late - @last_word)
      assert sent() == []
      assert %{"watch-tv" => :changing, "watch-films" => :off} = tiles(room(house))
      say(house, {:state, remote(), hub_report("Watch Films")})
      _rooms = House.rooms(house)
      assert [%{service: "remote.turn_on", data: %{activity: "Watch TV"}}] = sent()
    end

    test "failure: when the hub never says it, that push goes out after a minute in all", %{
      house: house
    } do
      pass(house, @done + @last_word)
      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      pass(house, 60_000 - @done - @last_word - 1)
      assert sent() == []
      pass(house, 1)
      assert [%{service: "remote.turn_on", data: %{activity: "Watch TV"}}] = sent()
    end

    test "invariant: an activity from a Harmony remote is on its way until the hub says that it runs",
         %{house: house} do
      say(house, {:state, remote(), hub_report("Watch TV", "Watch TV")})
      pass(house, @late)
      assert %{"watch-tv" => :changing} = tiles(room(house))
    end
  end

  # The same, for a television that can sleep through its key for on. The room is off when the app starts.
  describe "a television that wakes only by its one key for on and off, in the app" do
    @ten_minutes 600_000
    @twice [{1_000, "PowerOn"}, {7_000, "PowerOn"}]

    setup %{test: test} do
      wakes = [television: "seen by: speaker\nwakes by: Power"]
      %{house: start_house(test, den: wakes)}
    end

    test "success: it gets that key 12 seconds after the last key for on", %{house: house} do
      pass(house, @ten_minutes)
      start_films(house)
      assert commands_in(house, 60_000) == @twice ++ [{19_000, "PowerToggle"}]
    end

    test "success: when it comes on in the 12 seconds after that, its input follows", %{
      house: house
    } do
      pass(house, @ten_minutes)
      start_films(house)
      assert [{19_000, "PowerToggle"} | _earlier] = Enum.reverse(commands_in(house, 30_900))
      say(house, {:state, speaker(), television_report(30)})
      assert commands_in(house, 60_000) == [{6_000, "InputHdmi1"}]
    end

    test "invariant: later, somebody else turned it on, and it gets nothing", %{house: house} do
      pass(house, @ten_minutes)
      start_films(house)
      assert [{19_000, "PowerToggle"} | _earlier] = Enum.reverse(commands_in(house, 31_000))
      say(house, {:state, speaker(), television_report(30)})
      assert commands_in(house, 60_000) == []
    end

    test "invariant: it does not get it in the first 10 minutes of the app", %{house: house} do
      pass(house, @ten_minutes - 1)
      start_films(house)
      assert commands_in(house, 60_000) == @twice
    end

    test "invariant: nor in the 10 minutes after an off", %{house: house} do
      pass(house, @ten_minutes)
      start_films(house)
      say(house, {:state, remote(), hub_report("PowerOff")})
      pass(house, @ten_minutes - 1)
      sent()
      start_films(house)
      assert commands_in(house, 60_000) == @twice
    end

    test "invariant: nor in the 10 minutes after another push on off", %{house: house} do
      pass(house, div(@ten_minutes, 2))
      :ok = House.push("home/the-den", "home/the-den/off", house)
      pass(house, @ten_minutes - 1)
      ["PowerOff"] = commands(sent())
      start_films(house)
      assert commands_in(house, 60_000) == @twice
    end

    test "invariant: nor in the 10 minutes after the key for off of the television", %{
      house: house
    } do
      pass(house, @ten_minutes)
      tap(house, {"home/the-den", "home/the-den/television"}, :power_off)
      pass(house, @ten_minutes - 1)
      ["PowerOff"] = commands(sent())
      start_films(house)
      assert commands_in(house, 60_000) == @twice
    end

    test "invariant: nor in the 10 minutes after a drop of Home Assistant", %{house: house} do
      pass(house, @ten_minutes)
      say(house, :down)
      say(house, {:state, remote(), hub_report("PowerOff")})
      say(house, :up)
      pass(house, @ten_minutes - 1)
      start_films(house)
      assert commands_in(house, 60_000) == @twice
    end

    test "success: after each of those times it can get it again", %{house: house} do
      :ok = House.push("home/the-den", "home/the-den/off", house)
      pass(house, @ten_minutes)
      ["PowerOff"] = commands(sent())
      start_films(house)
      assert commands_in(house, 60_000) == @twice ++ [{19_000, "PowerToggle"}]
    end

    test "success: a second push on the tile gives the television its 12 seconds again", %{
      house: house
    } do
      pass(house, @ten_minutes)
      start_films(house)
      assert commands_in(house, 18_900) == @twice
      :ok = House.push("home/the-den", "home/the-den/watch-films", house)
      assert commands(sent()) == ["PowerOn", "InputHdmi1"]
      assert commands_in(house, 60_000) == [{12_000, "PowerToggle"}]
    end

    test "invariant: a key for another device takes only that key back, and changes no time", %{
      house: house
    } do
      pass(house, @ten_minutes)
      start_films(house)
      assert commands_in(house, 4_000) == [{1_000, "PowerOn"}]
      tap(house, {"home/the-den", "home/the-den/box"}, :pause)
      ["Pause"] = commands(sent())
      assert commands_in(house, 60_000) == [{3_000, "PowerOn"}]
    end

    # A person pushes Watch Films, and the hub is done with it as soon as a real one was.
    defp start_films(house) do
      :ok = House.push("home/the-den", "home/the-den/watch-films", house)
      [%{service: "remote.turn_on"}] = sent()
      pass(house, 400)
      say(house, {:state, remote(), hub_report("Watch Films", "Watch Films")})
      pass(house, 8_900)
      say(house, {:state, remote(), hub_report("Watch Films")})
    end
  end

  describe "a device that gets one key at a time" do
    @describetag :capture_log

    @a_second 1_000
    @ten_seconds 10_000

    # An old Samsung TV needed up to 1.52 seconds for a key that it took.
    @in_time 2_500

    # The ten quickest presses in a row of a real person, as the milliseconds between them.
    @quickest [198, 169, 167, 188, 229, 182, 182, 202, 163]

    # A real Roku hung. It took no key, and each one ended after 5 seconds. These are the presses in that time, with the
    # milliseconds since the press before.
    @on_a_roku_that_hangs [
      {0, :right},
      {1_365, :right},
      {864, :right},
      {1_304, :down},
      {225, :down},
      {16_741, :right},
      {525, :right},
      {303, :right},
      {235, :right},
      {218, :right},
      {31_574, :skip_back}
    ]
    @hangs {:refused, 5_000}

    # Its own page has the key for "skip back" too.
    @roku {"home/the-snug", "home/the-snug/roku"}

    test "invariant: its keys go out one at a time, in order", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      for key <- [:up, :down, :left], do: tap(house, "home/the-snug", key)

      for command <- ["up", "down", "left"] do
        assert [%{data: %{command: ^command}} = action] = sent()
        say(house, {:done, action})
        pass(house, 0)
      end

      assert sent() == []
    end

    test "success: ten quick taps all go out, and the screen hears of none", %{test: test} do
      # A real Roku took 0.12 seconds at most for a key.
      house = start_snug(test, :roku, {:done, 120})
      assert tap_all(house, [100, 100, 100, 100, 100, 100, 100, 100, 100]) == ten_taps()
      assert not_taken() == []
    end

    test "success: so do they on a slower device, for a person at their quickest", %{test: test} do
      house = start_snug(test, :apple_tv, {:done, 290})
      assert tap_all(house, @quickest) == ten_taps()
      assert not_taken() == []
    end

    test "failure: a key that waited a second never goes out, and the screen hears of it", %{
      test: test
    } do
      house = start_snug(test, :roku, :by_hand)
      tap(house, "home/the-snug", :up)
      [up] = sent()
      pass(house, 500)
      tap(house, "home/the-snug", :down)
      pass(house, @a_second - 1)
      assert not_taken() == []
      pass(house, 1)
      assert not_taken() == [{"home/the-snug", :down, "Roku"}]
      say(house, {:done, up})
      pass(house, @ten_seconds)
      assert {sent(), not_taken()} == {[], []}
    end

    test "failure: of the presses on a Roku that hangs, each brings a word, and three go out",
         %{test: test} do
      house = start_snug(test, :roku, @hangs)

      for {pause, key} <- @on_a_roku_that_hangs do
        pass(house, pause)
        tap(house, @roku, key)
      end

      pass(house, @ten_seconds)
      assert commands(sent()) == ["right", "right", "replay"]

      assert Enum.sort(not_taken()) ==
               Enum.sort(for {_pause, key} <- @on_a_roku_that_hangs, do: {@roku, key, "Roku"})
    end

    test "failure: the screen hears once of a key with an error, and of one with no answer in time",
         %{
           test: test
         } do
      house = start_snug(test, :roku, :by_hand)

      for {time, answer} <- [{0, :refused}, {@in_time, :refused}, {@in_time, :done}] do
        tap(house, "home/the-snug", :up)
        [up] = sent()
        pass(house, time)
        say(house, %{refused: {:refused, up, "Timeout communicating"}, done: {:done, up}}[answer])
        pass(house, @ten_seconds)
        assert not_taken() == [{"home/the-snug", :up, "Roku"}]
      end
    end

    test "success: it hears of no key that has its answer in time", %{test: test} do
      house = start_snug(test, :roku, {:done, @in_time - 1})
      tap(house, "home/the-snug", :up)
      pass(house, @ten_seconds)
      assert not_taken() == []
    end

    test "invariant: only the screen that pressed hears of it", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      :ok = House.subscribe(house)
      other = another_screen(fn -> House.press("home/the-snug", :up, house) end)
      assert_receive {^other, :ok}
      [up] = sent()
      say(house, {:refused, up, "Timeout communicating"})
      assert_receive {^other, {:not_taken, "home/the-snug", :up, "Roku"}}
      assert not_taken() == []
    end

    test "success: when an answer never comes, the next key goes out in the end", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      tap(house, "home/the-snug", :up)
      [_no_answer] = sent()
      pass(house, @ten_seconds - 1)
      tap(house, "home/the-snug", :down)
      assert sent() == []
      pass(house, 1)
      assert commands(sent()) == ["down"]
    end

    test "invariant: an answer that comes after all does not count for the key that is out by then",
         %{
           test: test
         } do
      house = start_snug(test, :roku, :by_hand)
      tap(house, "home/the-snug", :up)
      [up] = sent()
      pass(house, @ten_seconds)
      for key <- [:down, :left], do: tap(house, "home/the-snug", key)
      [down] = sent()

      for {action, goes_out} <- [{up, []}, {down, ["left"]}] do
        say(house, {:done, action})
        pass(house, 0)
        assert commands(sent()) == goes_out
      end
    end

    test "failure: a key that waits when the link goes down never goes out", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      for key <- [:up, :down], do: tap(house, "home/the-snug", key)
      [_up] = sent()
      say(house, :down)
      say(house, :up)
      pass(house, 0)
      assert not_taken() == [{"home/the-snug", :up, "Roku"}, {"home/the-snug", :down, "Roku"}]

      # The next press finds the device free.
      tap(house, "home/the-snug", :left)
      pass(house, @ten_seconds)
      assert commands(sent()) == ["left"]
    end

    test "success: a held key goes out as fast as its device takes it, and no faster", %{
      test: test
    } do
      house = start_snug(test, :apple_tv, {:done, 120})
      :ok = House.press("home/the-snug", :up, house)
      [_the_press] = sent()
      assert repeats(house, "home/the-snug", :up, 0) == Enum.to_list(400..2_000//150)
    end

    test "invariant: the repeats of a held key do not pile up behind a slow device", %{test: test} do
      house = start_snug(test, :roku, {:done, 400})
      :ok = House.press("home/the-snug", :up, house)
      [_the_press] = sent()
      assert repeats(house, "home/the-snug", :up, 0) == Enum.to_list(400..2_000//400)
      :ok = House.release("home/the-snug", :up, house)
      pass(house, @ten_seconds)
      assert sent() == []
    end

    test "failure: a held key that is not taken repeats only after a new press", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      :ok = House.press("home/the-snug", :up, house)
      [up] = sent()
      hold(house, "home/the-snug", :up, @in_time, 300)
      say(house, {:done, up})
      hold(house, "home/the-snug", :up, @a_second, 300)
      assert sent() == []
      assert not_taken() == [{"home/the-snug", :up, "Roku"}]

      :ok = House.release("home/the-snug", :up, house)
      :ok = House.press("home/the-snug", :up, house)
      assert sent() == [up]
    end

    test "failure: a push whose key waited too long shows on its tile, and a person can push again",
         %{
           test: test
         } do
      house = start_snug(test, :apple_tv, :by_hand)
      tap(house, "home/the-snug", :home)
      [home] = sent()
      :ok = House.push("home/the-snug", "home/the-snug/off", house)
      pass(house, @a_second)
      assert %{"off" => :failed} = tiles(the_snug(house))
      assert sent() == []

      say(house, {:done, home})
      :ok = House.push("home/the-snug", "home/the-snug/off", house)
      assert commands(sent()) == ["suspend"]
      assert %{"off" => :changing} = tiles(the_snug(house))
    end

    test "failure: a push whose key has an error shows it then, and not while the key is only late",
         %{
           test: test
         } do
      house = start_snug(test, :apple_tv, @hangs)
      :ok = House.push("home/the-snug", "home/the-snug/off", house)
      pass(house, 4_999)
      assert %{"off" => :changing} = tiles(the_snug(house))
      pass(house, 1)
      assert %{"off" => :failed} = tiles(the_snug(house))
      assert not_taken() == []
    end

    test "failure: of a push on what runs already, the screen that pushed hears", %{test: test} do
      house = start_snug(test, :roku, @hangs)
      before = the_snug(house)

      # The key of the first push has no answer in time, and the second push waits behind it.
      for _push <- 1..2, do: :ok = House.push("home/the-snug", "home/the-snug/watch-roku", house)
      pass(house, @ten_seconds)
      assert commands(sent()) == ["home"]

      assert not_taken() ==
               List.duplicate({:push, "home/the-snug", "home/the-snug/watch-roku", "Roku"}, 2)

      assert the_snug(house) == before
    end

    test "success: a device of a hub gets one key at a time too, on a remote of its own", %{
      test: test
    } do
      direct = [player: "entity: remote.den_player"]
      house = start_house(test, activity: "Watch Films", den: direct, answers: @hangs)
      say(house, {:state, "remote.den_player", %{state: "on", attributes: %{}}})
      for key <- [:up, :ok], do: tap(house, "home/the-den", key)
      pass(house, @ten_seconds)
      assert [%{entity: "remote.den_player", data: %{command: "up"}}] = sent()
      assert not_taken() == [{"home/the-den", :ok, "Player"}, {"home/the-den", :up, "Player"}]
    end

    test "invariant: a Samsung TV is none, because Home Assistant is done with a key a second later",
         %{
           test: test
         } do
      house = start_house(test, rooms: [snug([:samsung_tv])], answers: {:done, @a_second + 100})
      say_all(house, snug_reports(:samsung_tv, "on"))

      for key <- [:up, :down, :volume_up],
          do: tap(house, {"home/the-snug", "home/the-snug/television"}, key)

      assert commands(sent()) == ["KEY_UP", "KEY_DOWN", "KEY_VOLUP"]
      pass(house, @ten_seconds)
      assert not_taken() == []
    end

    test "invariant: an old Samsung TV is one, and the Apple TV of its room has a line of its own",
         %{
           test: test
         } do
      house = start_house(test, rooms: [snug([:old_samsung_tv, :apple_tv])], answers: :by_hand)
      say_all(house, snug_reports(:old_samsung_tv, "on") ++ snug_reports(:apple_tv, "idle"))
      for key <- [:volume_up, :mute, :ok], do: tap(house, "home/the-snug", key)
      assert [%{entity: "remote.snug_old_samsung_tv"} = louder, ok] = sent()
      assert commands([louder, ok]) == ["KEY_VOLUP", "select"]
      say(house, {:done, louder})
      pass(house, 0)
      assert commands(sent()) == ["KEY_MUTE"]
    end

    test "failure: the screen hears that it was this television, on each page of the room", %{
      test: test
    } do
      rooms = [snug([:old_samsung_tv, :apple_tv])]
      house = start_house(test, rooms: rooms, answers: {:refused, 15})
      say_all(house, snug_reports(:old_samsung_tv, "on") ++ snug_reports(:apple_tv, "idle"))
      devices = ["home/the-snug/old-television", "home/the-snug/apple-tv"]
      pages = ["home/the-snug" | for(id <- devices, do: {"home/the-snug", id})]
      for page <- pages, do: tap(house, page, :volume_up)
      pass(house, @a_second)
      assert not_taken() == for(page <- pages, do: {page, :volume_up, "Old Television"})
    end

    test "invariant: one that hangs holds up nothing else", %{test: test} do
      rooms = [snug([:samsung_tv, :roku])]
      house = start_house(test, activity: "Watch Films", rooms: rooms, answers: :by_hand)
      say_all(house, snug_reports(:samsung_tv, "on") ++ snug_reports(:roku, "idle"))
      for key <- [:up, :down], do: tap(house, "home/the-snug", key)
      [%{entity: "remote.snug_roku"}] = sent()

      for {target, key, entity} <- [
            {"home/the-snug", :volume_up, "remote.snug_samsung_tv"},
            {"home/the-den", :up, remote()},
            {{"home/the-den", "home/the-den/television"}, :up, remote()},
            {"home/the-den", :volume_up, speaker()}
          ] do
        tap(house, target, key)
        assert [%{entity: ^entity}] = sent()
      end
    end
  end

  # The times are the ones of the app here too.
  describe "an Apple TV that sleeps on after a wake" do
    @describetag :capture_log

    test "success: it gets the next wakes 6 seconds apart, and the tile fails 10 seconds after the last",
         %{test: test} do
      house = start_asleep(test, {:done, 30})
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert commands(sent()) == ["wakeup"]
      assert wakes(house, 27_999) == [6_000, 12_000, 18_000]
      assert %{"watch-apple-tv" => :changing} = tiles(the_snug(house))
      pass(house, 1)
      assert %{"watch-apple-tv" => :failed} = tiles(the_snug(house))
      assert wakes(house, 60_000) == []
    end

    test "success: so it does while each of them ends with an error, and then the tile fails with the last",
         %{test: test} do
      house = start_asleep(test, @hangs)
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      assert commands(sent()) == ["wakeup"]
      assert wakes(house, 22_999) == [6_000, 12_000, 18_000]
      assert %{"watch-apple-tv" => :changing} = tiles(the_snug(house))
      pass(house, 1)
      assert %{"watch-apple-tv" => :failed} = tiles(the_snug(house))
      assert not_taken() == []
    end

    test "invariant: when it wakes, no wake follows, also when somebody turns it off after that",
         %{
           test: test
         } do
      house = start_asleep(test, {:done, 30})
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      [_the_first] = sent()
      assert wakes(house, 7_000) == [6_000]

      for state <- ["idle", "off"] do
        say_all(house, snug_reports(:apple_tv, state))
        assert wakes(house, 60_000) == []
      end
    end

    test "invariant: a push on Off ends it", %{test: test} do
      house = start_asleep(test, {:done, 30})
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      pass(house, 5_999)
      assert House.push("home/the-snug", "home/the-snug/off", house) == :ok
      assert commands(sent()) == ["wakeup"]
      assert wakes(house, 60_000) == []
      assert tiles(the_snug(house)) == %{"watch-apple-tv" => :off, "off" => :on}
    end

    test "invariant: a second push adds no second line of wakes", %{test: test} do
      house = start_asleep(test, {:done, 30})

      for {second, others} <- [
            # The first push has all its wakes left then. So the time of its next one goes on.
            {2_000, [4_000, 10_000, 16_000]},
            {7_000, [6_000, 12_000, 18_000]}
          ] do
        :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
        pass(house, second)
        _until_now = sent()
        :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
        assert commands(sent()) == ["wakeup"]
        assert wakes(house, 60_000) == others
        assert %{"watch-apple-tv" => :failed} = tiles(the_snug(house))
      end
    end

    test "invariant: no wake follows a restart of Home Assistant", %{test: test} do
      house = start_asleep(test, {:done, 30})
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      [_the_first] = sent()
      say(house, :down)
      pass(house, 3_000)
      say_all(house, snug_reports(:apple_tv, "off"))
      say(house, :up)
      assert wakes(house, 60_000) == []
      assert %{"watch-apple-tv" => :failed} = tiles(the_snug(house))
    end

    test "invariant: a key of a person never waits for a wake", %{test: test} do
      house = start_asleep(test, :by_hand)
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)

      # The first wake, and then a later one, has no answer. Each key goes out at once, and it has its own answer.
      for time <- [0, 6_000] do
        pass(house, time)
        assert commands(sent()) == ["wakeup"]

        for {key, name} <- [home: "home", ok: "select"] do
          tap(house, "home/the-snug", key)
          assert [%{data: %{command: ^name}} = action] = sent()
          say(house, {:done, action})
        end
      end

      pass(house, 5_000)
      assert not_taken() == []
    end

    test "invariant: a wake takes no place in the line of a person's keys", %{test: test} do
      house = start_asleep(test, :by_hand)
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      pass(house, 5_900)
      for key <- [:up, :down], do: tap(house, "home/the-snug", key)
      [_the_first_wake, up] = sent()
      pass(house, 100)
      assert commands(sent()) == ["wakeup"]
      say(house, {:done, up})
      pass(house, 0)
      assert commands(sent()) == ["down"]
      assert not_taken() == []
    end

    test "failure: a person who presses On hears that it was not taken, also beside a wake", %{
      test: test
    } do
      house = start_asleep(test, @hangs)
      :ok = House.push("home/the-snug", "home/the-snug/watch-apple-tv", house)
      tap(house, {"home/the-snug", "home/the-snug/apple-tv"}, :power_on)
      assert commands(sent()) == ["wakeup", "wakeup"]
      pass(house, @in_time)
      assert not_taken() == [{{"home/the-snug", "home/the-snug/apple-tv"}, :power_on, "Apple TV"}]
      assert %{"watch-apple-tv" => :changing} = tiles(the_snug(house))
    end
  end

  # A real Apple TV said 5.5 seconds after a wake that it is awake.
  describe "an off right after a wake" do
    setup %{test: test} do
      house = start_asleep(test, {:done, 30})
      push_all(house, "home/the-snug", ["watch-apple-tv", "off"])
      ["wakeup"] = commands(sent())
      %{house: house}
    end

    test "success: it goes out once more, 6 seconds after the Apple TV says that it is awake", %{
      house: house
    } do
      pass(house, 5_999)
      say_all(house, snug_reports(:apple_tv, "idle"))
      assert commands_in(house, 60_000) == [{6_000, "suspend"}]
    end

    test "invariant: an Apple TV that wakes 6 seconds after it, or later, stays on", %{
      house: house
    } do
      pass(house, 6_000)
      say_all(house, snug_reports(:apple_tv, "idle"))
      assert commands_in(house, 60_000) == []
      assert tiles(the_snug(house)) == %{"watch-apple-tv" => :on, "off" => :off}
    end

    test "invariant: so does one that goes away in that time, and is back later", %{house: house} do
      for player <- ["unavailable", "idle"] do
        pass(house, 3_000)
        say_all(house, snug_reports(:apple_tv, player))
      end

      assert commands_in(house, 60_000) == []
      assert tiles(the_snug(house)) == %{"watch-apple-tv" => :on, "off" => :off}
    end

    test "success: its tile is on its way for those 6 seconds, and then the room is off", %{
      house: house
    } do
      for {time, off} <- [{5_999, :changing}, {1, :on}] do
        pass(house, time)
        assert tiles(the_snug(house)) == %{"watch-apple-tv" => :off, "off" => off}
      end
    end
  end

  # It does what the tile of the Apple TV does.
  describe "the key for on of an Apple TV in a room with no hub" do
    @on {{"home/the-snug", "home/the-snug/apple-tv"}, :power_on}

    test "success: it connects Home Assistant to the Apple TV first, and then it wakes it until it is awake",
         %{test: test} do
      house = start_asleep(test, {:done, 30})
      say(house, {:state, "remote.snug_apple_tv", %{state: "off", attributes: %{}}})
      {target, key} = @on
      tap(house, target, key)
      assert [%{service: "remote.turn_on", entity: "remote.snug_apple_tv"}] = sent()

      say(house, {:state, "remote.snug_apple_tv", %{state: "on", attributes: %{}}})
      pass(house, 0)
      assert commands(sent()) == ["wakeup"]
      assert wakes(house, 27_999) == [6_000, 12_000, 18_000]
    end

    test "success: a caller that taps it hears that it was taken, also when nothing has to go out",
         %{
           test: test
         } do
      house = start_house(test, rooms: [snug([:samsung_tv, :apple_tv])])
      say_all(house, snug_reports(:samsung_tv, "on") ++ snug_reports(:apple_tv, "playing"))
      {target, key} = @on
      {:ok, ref} = House.tap(target, key, house)
      assert {tapped(ref), sent()} == {[:taken], []}
    end

    test "invariant: it takes back an off that would go out once more, also when nothing has to go out",
         %{
           test: test
         } do
      house = start_house(test, rooms: [snug([:samsung_tv, :apple_tv])])
      say_all(house, snug_reports(:samsung_tv, "on") ++ snug_reports(:apple_tv, "off"))
      push_all(house, "home/the-snug", ["watch-apple-tv", "off"])
      say_all(house, snug_reports(:apple_tv, "playing"))
      [_wake, _television_off] = sent()

      {target, key} = @on
      tap(house, target, key)
      assert sent() == []
      assert commands_in(house, 60_000) == []
      assert tiles(the_snug(house)) == %{"watch-apple-tv" => :on, "off" => :off}
    end

    @tag :capture_log
    test "invariant: the caller hears of the Apple TV alone, and the tile shows the rest", %{
      test: test
    } do
      house = start_house(test, rooms: [snug([:samsung_tv, :apple_tv])], answers: :by_hand)
      can_be_turned_on = %{"supported_features" => 128}
      say_all(house, snug_reports(:samsung_tv, "off", can_be_turned_on))
      say_all(house, snug_reports(:apple_tv, "off"))

      {target, key} = @on
      {:ok, ref} = House.tap(target, key, house)

      [%{data: %{command: "wakeup"}} = wake, %{service: "media_player.turn_on"} = turn_on] =
        sent()

      say(house, {:refused, turn_on, "It does not answer"})
      say(house, {:done, wake})
      pass(house, 0)
      assert tapped(ref) == [:taken]
      assert %{"watch-apple-tv" => :failed} = tiles(the_snug(house))
    end
  end

  describe "a device that gets its keys at once" do
    @describetag :capture_log

    setup %{test: test},
      do: %{house: start_house(test, activity: "Watch Films", answers: :by_hand)}

    test "invariant: they get every key at once, however late they answer", %{house: house} do
      for key <- [:up, :ok, :volume_up, :up], do: tap(house, "home/the-den", key)
      assert Enum.map(sent(), & &1.entity) == [remote(), remote(), speaker(), remote()]
      pass(house, 60_000)
      assert not_taken() == []
    end

    test "failure: the screen that pressed hears which device did not take a key", %{house: house} do
      for {target, key, device} <- [
            {"home/the-den", :up, "Player"},
            {{"home/the-den", "home/the-den/television"}, :up, "Television"},
            {"home/the-den", :volume_up, "Speaker"},
            {{"home/the-den", "home/the-den/television"}, :mute, "Speaker"}
          ] do
        tap(house, target, key)
        [action] = sent()
        say(house, {:refused, action, "It does not answer"})
        pass(house, 0)
        assert not_taken() == [{target, key, device}]
      end
    end

    test "invariant: one press brings one word, however many of its repeats are refused", %{
      house: house
    } do
      for {key, device} <- [up: "Player", volume_down: "Speaker"] do
        :ok = House.press("home/the-den", key, house)
        hold(house, "home/the-den", key, 900)
        [first, _second | _more] = actions = sent()

        # It repeats no more after the first word, and the others are out already.
        say(house, {:refused, first, "It does not answer"})
        hold(house, "home/the-den", key, 900)
        assert sent() == []
        :ok = House.release("home/the-den", key, house)
        for action <- actions -- [first], do: say(house, {:refused, action, "It does not answer"})
        pass(house, 0)
        assert not_taken() == [{"home/the-den", key, device}]
      end
    end

    test "failure: each of two quick presses brings its own", %{house: house} do
      for _tap <- 1..2, do: tap(house, "home/the-den", :up)
      for action <- sent(), do: say(house, {:refused, action, "It does not answer"})
      pass(house, 0)
      assert not_taken() == List.duplicate({"home/the-den", :up, "Player"}, 2)
    end

    test "invariant: the same key of another screen before it changes nothing", %{house: house} do
      for before <- [[:done], [:down, :up]] do
        other = another_screen(fn -> House.press("home/the-den", :up, house) end)
        assert_receive {^other, :ok}
        [up] = sent()
        for event <- before, do: say(house, %{done: {:done, up}}[event] || event)

        tap(house, "home/the-den", :up)
        [^up] = sent()
        say(house, {:refused, up, "It does not answer"})
        pass(house, 0)
        assert not_taken() == [{"home/the-den", :up, "Player"}]
        refute_received {^other, _what_it_hears}
        :ok = stop_supervised(Task)
      end
    end

    test "failure: so does the screen that pushed what runs already", %{house: house} do
      :ok = House.push("home/the-den", "home/the-den/watch-films", house)
      [action] = sent()
      say(house, {:refused, action, "It does not answer"})
      pass(house, 0)
      watch_films = "home/the-den/watch-films"
      assert not_taken() == [{:push, "home/the-den", watch_films, "Television"}]
    end

    test "failure: a push that is on its way shows it on its tile alone", %{house: house} do
      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      [action] = sent()
      say(house, {:refused, action, "It does not answer"})
      assert %{"watch-tv" => :failed} = tiles(room(house))
      assert not_taken() == []
    end
  end

  describe "a key that a caller taps" do
    @describetag :capture_log

    @a_minute 60_000

    setup %{test: test} do
      house =
        start_house(test, rooms: [snug([:roku])], activity: "Watch Films", answers: :by_hand)

      say_all(house, snug_reports(:roku, "idle"))
      %{house: house}
    end

    test "success: it goes out once, and the caller hears that it was taken", %{house: house} do
      for {target, key} <- [
            {"home/the-den", :up},
            {"home/the-den", :volume_up},
            {{"home/the-den", "home/the-den/television"}, :mute},
            {"home/the-snug", :up}
          ] do
        {:ok, ref} = House.tap(target, key, house)
        [action] = sent()
        assert tapped(ref) == []
        say(house, {:done, action})
        pass(house, @a_minute)
        assert tapped(ref) == [:taken]
        assert sent() == []
      end
    end

    test "failure: it hears which device refused it, and nothing as for a press", %{house: house} do
      for {target, key, device} <- [
            {"home/the-den", :up, "Player"},
            {{"home/the-den", "home/the-den/television"}, :mute, "Speaker"},
            {"home/the-snug", :up, "Roku"}
          ] do
        {:ok, ref} = House.tap(target, key, house)
        [action] = sent()
        say(house, {:refused, action, "It does not answer"})
        pass(house, @a_minute)
        assert tapped(ref) == [{:not_taken, device}]
        assert not_taken() == []
      end
    end

    test "failure: with no answer in time it was not taken, and one that comes later adds no word",
         %{house: house} do
      {:ok, ref} = House.tap("home/the-snug", :up, house)
      [action] = sent()
      pass(house, @in_time - 1)
      assert tapped(ref) == []
      pass(house, 1)
      say(house, {:done, action})
      pass(house, @a_minute)
      assert tapped(ref) == [{:not_taken, "Roku"}]
    end

    test "failure: so does a key that waited a second behind another", %{house: house} do
      for key <- [:up, :down], do: {:ok, _ref} = House.tap("home/the-snug", key, house)
      {:ok, ref} = House.tap("home/the-snug", :left, house)
      pass(house, @a_minute)
      assert tapped(ref) == [{:not_taken, "Roku"}]
      assert commands(sent()) == ["up"]
    end

    test "invariant: each tap has a word of its own, also for the same key", %{house: house} do
      {:ok, first} = House.tap("home/the-den", :up, house)
      {:ok, second} = House.tap("home/the-den", :up, house)
      [action, action] = sent()
      say(house, {:refused, action, "It does not answer"})
      say(house, {:done, action})
      pass(house, 0)
      assert {tapped(first), tapped(second)} == {[{:not_taken, "Player"}], [:taken]}
    end

    test "failure: the core refuses it for the same reasons as a press", %{house: house} do
      say(house, {:state, remote(), hub_report("PowerOff")})

      for {target, key, reason} <- [
            {"home/the-den", :up, :nothing_runs},
            {"home/the-moon", :up, :unknown_room},
            {{"home/the-den", "home/the-den/projector"}, :up, :unknown_device},
            {{"home/the-den", "home/the-den/player"}, :power, :no_such_key}
          ] do
        assert House.tap(target, key, house) == {:error, reason}
        assert House.press(target, key, house) == {:error, reason}
      end

      assert sent() == []
    end

    test "invariant: a press brings no such word", %{house: house} do
      tap(house, "home/the-den", :up)
      [action] = sent()
      say(house, {:done, action})
      pass(house, 0)
      refute_received {:tapped, _ref, _result}
    end

    test "failure: when the link goes down, each tap that has no word yet counts as not taken", %{
      house: house
    } do
      {:ok, player} = House.tap("home/the-den", :up, house)
      {:ok, roku} = House.tap("home/the-snug", :up, house)
      actions = sent()
      for event <- [:down, :up], do: say(house, event)
      for action <- actions, do: say(house, {:done, action})
      pass(house, @a_minute)
      assert {tapped(player), tapped(roku)} == {[{:not_taken, "Player"}], [{:not_taken, "Roku"}]}
    end
  end

  describe "a text that a person sends" do
    @describetag :capture_log

    test "success: it goes out once, and who sent it hears that the device took it", %{test: test} do
      house = start_typing(test, :by_hand)
      assert House.send_text("home/the-snug", "the news", house) == :ok

      assert [%{entity: "remote.snug_apple_tv", data: %{text: %{text: "the news"}}} = text] =
               sent()

      assert texts() == []
      say(house, {:done, text})
      pass(house, @a_minute)
      assert {texts(), sent()} == {[{"home/the-snug", :ok}], []}
    end

    test "invariant: no other screen hears of it", %{test: test} do
      house = start_typing(test, {:done, 0})
      :ok = House.subscribe(house)
      other = another_screen(fn -> House.send_text("home/the-snug", "the news", house) end)
      assert_receive {^other, :ok}
      pass(house, 0)
      assert_receive {^other, {:text, "home/the-snug", :ok}}
      assert texts() == []
    end

    test "failure: who sent it hears when the device refuses it, and it goes out no more", %{
      test: test
    } do
      house = start_typing(test, {:refused, 100})
      :ok = House.send_text("home/the-snug", "the news", house)
      pass(house, @a_minute)
      assert [_text] = sent()
      assert texts() == [{"home/the-snug", :failed}]
    end

    test "failure: so it is with one that waited a second behind a key, and that never goes out",
         %{
           test: test
         } do
      house = start_typing(test, :by_hand)
      tap(house, "home/the-snug", :ok)
      :ok = House.send_text("home/the-snug", "the news", house)
      pass(house, 999)
      assert texts() == []
      pass(house, 1)
      assert texts() == [{"home/the-snug", :failed}]
      assert commands(sent()) == ["select"]
      pass(house, @a_minute)
      assert sent() == []
    end

    test "failure: when the link goes down, each text with no word yet counts as not taken", %{
      test: test
    } do
      house = start_typing(test, :by_hand)

      for text <- ["the news", "the films"],
          do: :ok = House.send_text("home/the-snug", text, house)

      [text] = sent()
      for event <- [:down, :up, {:done, text}], do: say(house, event)
      pass(house, @a_minute)
      assert {texts(), sent()} == {[{"home/the-snug", :failed}, {"home/the-snug", :failed}], []}
    end

    # A Roku gets one letter after the other, and Home Assistant answers after the last one.
    test "success: a long one has a minute, and it holds back only the keys for that device", %{
      test: test
    } do
      house = start_snug(test, :roku, {:done, @a_minute - 1})
      longest = String.duplicate("a", House.longest_text())
      :ok = House.send_text("home/the-snug", longest, house)
      tap(house, "home/the-snug", :down)
      pass(house, @a_minute - 2)
      assert {texts(), not_taken()} == {[], [{"home/the-snug", :down, "Roku"}]}
      pass(house, 1)
      assert texts() == [{"home/the-snug", :ok}]
    end

    test "failure: when no answer comes in that time, the next key goes out", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      :ok = House.send_text("home/the-snug", "the news", house)
      pass(house, @a_minute - 1)
      tap(house, "home/the-snug", :down)
      assert {length(sent()), texts()} == {1, []}
      pass(house, 1)
      assert {commands(sent()), texts()} == {["down"], [{"home/the-snug", :failed}]}
    end

    test "invariant: it goes out in its turn among the keys", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      tap(house, "home/the-snug", :up)
      :ok = House.send_text("home/the-snug", "the news", house)
      tap(house, "home/the-snug", :down)

      sent =
        for _turn <- 1..3 do
          [action] = sent()
          say(house, {:done, action})
          pass(house, 0)
          action
        end

      assert ["up", %{text: "Lit_the news"}, "down"] = commands(sent)
    end

    test "failure: one that cannot go out is refused at once", %{test: test} do
      house = start_typing(test, :by_hand)
      too_long = String.duplicate("a", House.longest_text() + 1)

      for {room, text, reason} <- [
            {"home/the-moon", "the news", :unknown_room},
            {"home/the-den", "the news", :nothing_runs},
            {"home/the-snug", " \n", :empty},
            {"home/the-snug", too_long, :too_long}
          ],
          do: assert(House.send_text(room, text, house) == {:error, reason})

      text_field(house, "off")
      assert House.send_text("home/the-snug", "the news", house) == {:error, :closed}
      assert {sent(), texts()} == {[], []}
    end

    test "invariant: no line of the log has it, also when Home Assistant repeats it", %{
      test: test
    } do
      house = start_typing(test, :by_hand)

      log =
        capture_log(fn ->
          for reason <- ["No text field is open", {:unexpected, "no idea what 'the news' is"}] do
            :ok = House.send_text("home/the-snug", "the news", house)
            [text] = sent()
            say(house, {:refused, text, reason})
            pass(house, 0)
          end
        end)

      assert log =~
               ~s(refused apple_tv.set_keyboard_text for remote.snug_apple_tv: "No text field)

      assert log =~ "remote.snug_apple_tv: an error that it did not expect"
      assert log =~ ~s(Not taken: :text for "home/the-snug", by Apple TV)
      refute log =~ "the news"
    end

    test "success: the log has those words for a key", %{test: test} do
      house = start_typing(test, :by_hand)
      tap(house, "home/the-snug", :ok)
      [ok] = sent()

      log =
        capture_log(fn ->
          say(house, {:refused, ok, {:unexpected, "readexactly() called"}})
          pass(house, 0)
        end)

      assert log =~
               ~s|refused remote.send_command for remote.snug_apple_tv: "readexactly() called"|
    end
  end

  # A person can type a PIN with the numbers.
  describe "a key for a number, in the log" do
    test "invariant: nothing says which one it was, also when Home Assistant repeats it", %{
      test: test
    } do
      house =
        start_house(test,
          den: [television: "  5: Five\n"],
          rooms: [snug([:roku], roku: "keys:\n  5: Lit_Five\n")],
          activity: "Watch TV",
          answers: :by_hand
        )

      say_all(house, snug_reports(:roku, "idle"))

      for {room, remote, device} <- [
            {"home/the-den", "remote.den", "Television"},
            {"home/the-snug", "remote.snug_roku", "Roku"}
          ] do
        log =
          capture_log(fn ->
            tap(house, room, :digit_5)
            [five] = sent()
            say(house, {:refused, five, {:unexpected, "no idea what '#{five.data.command}' is"}})
            pass(house, 0)
          end)

        assert log =~
                 "refused remote.send_command for #{remote}: an error that it did not expect"

        assert log =~ ~s(Not taken: a number for "#{room}", by #{device})
        refute log =~ "Five"
        refute log =~ "digit"
      end
    end
  end

  # A Roku adds each text to the one in the field. So some keys have to take the last one away first. One key too many can
  # leave the search, so each limit of that has a test here.
  describe "a new text on a Roku" do
    @describetag :capture_log

    test "success: it takes the place of the last one, with one key for each letter of that one",
         %{
           test: test
         } do
      house = start_snug(test, :roku, {:done, 0})

      for {text, last} <- [
            {"the news", ""},
            {"HBO 24", "the news"},
            {"films ", "HBO 24"},
            {"a", "films "}
          ],
          do: assert(keys_before(house, text) == one_key_for_each(last))
    end

    test "success: so it does when it comes from another screen", %{test: test} do
      house = start_snug(test, :roku, {:done, 0})
      assert keys_before(house, "the news") == []
      other = another_screen(fn -> House.send_text("home/the-snug", "films", house) end)
      assert_receive {^other, :ok}
      assert [%{data: %{command: %{deletes: keys}}}] = sent()
      assert keys == one_key_for_each("the news")
    end

    test "success: the new one can have any sign in it", %{test: test} do
      house = start_snug(test, :roku, {:done, 0})
      assert keys_before(house, "the news") == []
      assert keys_before(house, "it's 日本 🎬") == one_key_for_each("the news")
    end

    test "success: one that waits behind the last one takes its place too, and each has its answer",
         %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      for text <- ["the news", "films"], do: :ok = House.send_text("home/the-snug", text, house)
      [news] = sent()
      say(house, {:done, news})
      pass(house, 0)
      assert [%{data: %{command: %{deletes: keys}}} = films] = sent()
      assert keys == one_key_for_each("the news")
      say(house, {:done, films})
      pass(house, 0)
      assert texts() == [{"home/the-snug", :ok}, {"home/the-snug", :ok}]
    end

    test "invariant: one that waited too long and never went out changes nothing", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      for text <- ["the news", "films"], do: :ok = House.send_text("home/the-snug", text, house)
      [news] = sent()
      pass(house, @a_second)
      say(house, {:done, news})
      assert keys_before(house, "sport") == one_key_for_each("the news")
    end

    test "invariant: after a key or a push, nothing goes away", %{test: test} do
      house = start_snug(test, :roku, {:done, 0})

      for use_the_roku <- [
            fn -> tap(house, "home/the-snug", :down) end,
            fn -> tap(house, {"home/the-snug", "home/the-snug/roku"}, :back) end,
            fn -> {:ok, _tap} = House.tap("home/the-snug", :ok, house) end,
            fn -> :ok = House.push("home/the-snug", "home/the-snug/watch-roku", house) end
          ] do
        _keys = keys_before(house, "the news")
        use_the_roku.()
        pass(house, 0)
        assert [%{entity: "remote.snug_roku"}] = sent()
        assert keys_before(house, "films") == []
      end
    end

    test "invariant: neither after a push that starts the room again", %{test: test} do
      house = start_house(test, rooms: [snug([:samsung_tv, :roku])], answers: {:done, 0})
      say_all(house, snug_reports(:samsung_tv, "on") ++ snug_reports(:roku, "on"))
      assert keys_before(house, "the news") == []
      say_all(house, snug_reports(:samsung_tv, "off"))
      :ok = House.push("home/the-snug", "home/the-snug/watch-roku", house)
      say_all(house, snug_reports(:samsung_tv, "on"))
      pass(house, 0)
      assert commands(sent()) == ["home"]
      assert keys_before(house, "films") == []
    end

    test "success: it does not matter that Home Assistant says the same of the app once more", %{
      test: test
    } do
      house = start_snug(test, :roku, {:done, 0})
      in_front(house, "on", "an app")
      assert keys_before(house, "the news") == []
      in_front(house, "on", "an app", %{"media_position" => 1})
      assert keys_before(house, "films") == one_key_for_each("the news")
    end

    test "invariant: after another app, or another state of that app, nothing goes away", %{
      test: test
    } do
      house = start_snug(test, :roku, {:done, 0})

      for change <- [
            fn -> in_front(house, "on", "another app") end,
            fn -> in_front(house, "playing", "an app") end,
            fn -> in_front(house, "unavailable", nil) end,
            fn -> say(house, {:missing, "media_player.snug_roku"}) end
          ] do
        in_front(house, "on", "an app")
        _keys = keys_before(house, "the news")
        change.()
        in_front(house, "on", "an app")
        assert keys_before(house, "films") == []
      end
    end

    test "invariant: so it is when the other app comes while the last text goes in", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      in_front(house, "on", "an app")
      :ok = House.send_text("home/the-snug", "the news", house)
      [news] = sent()
      for app <- ["another app", "an app"], do: in_front(house, "on", app)
      say(house, {:done, news})
      assert keys_before(house, "films") == []
    end

    test "invariant: after the link was down, nothing goes away", %{test: test} do
      house = start_snug(test, :roku, {:done, 0})
      assert keys_before(house, "the news") == []
      for event <- [:down, :up], do: say(house, event)
      assert keys_before(house, "films") == []
    end

    test "failure: after a text that the Roku refused, nothing goes away", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      :ok = House.send_text("home/the-snug", "the news", house)
      [news] = sent()
      say(house, {:refused, news, "Timeout communicating"})
      assert keys_before(house, "films") == []
    end

    test "failure: neither after one that had no answer in a minute", %{test: test} do
      house = start_snug(test, :roku, :by_hand)
      assert keys_before(house, "the news") == []
      pass(house, @a_minute)
      assert keys_before(house, "films") == []
    end

    test "invariant: two minutes after the last one, nothing goes away", %{test: test} do
      house = start_snug(test, :roku, {:done, 0})
      assert keys_before(house, "the news") == []
      pass(house, 2 * @a_minute - 1)
      assert keys_before(house, "films") == one_key_for_each("the news")
      pass(house, 2 * @a_minute - 1)
      assert keys_before(house, "sport") == one_key_for_each("films")
      pass(house, 2 * @a_minute)
      assert keys_before(house, "series") == []
    end

    test "invariant: nothing goes away of a text that an app can take for more letters, or for less",
         %{test: test} do
      house = start_snug(test, :roku, {:done, 0})

      for text <- ["naïve", "nai\u0308ve", "日本", "film 🎬", "it's", "a@b", "two  words", " news"] do
        _keys = keys_before(house, text)
        assert keys_before(house, "films") == []
      end
    end

    test "invariant: an Apple TV gets no such key, because a text takes the place there by itself",
         %{test: test} do
      house = start_typing(test, {:done, 0})

      for text <- ["the news", "films"] do
        :ok = House.send_text("home/the-snug", text, house)
        pass(house, 0)
        assert [%{service: "apple_tv.set_keyboard_text", data: data}] = sent()
        assert %{text: %{text: ^text, deletes: []}} = data
      end
    end

    # Sends a text to the Roku of the Snug, and gives the keys that go out in front of it.
    defp keys_before(house, text) do
      :ok = House.send_text("home/the-snug", text, house)
      pass(house, 0)
      letters = "Lit_" <> text
      assert [%{entity: "remote.snug_roku", data: %{command: command}}] = sent()
      assert %{text: ^letters, deletes: keys} = command
      keys
    end

    defp one_key_for_each(text), do: for(_letter <- String.graphemes(text), do: "backspace")

    # What Home Assistant says of the Roku in the Snug, and of the app there.
    defp in_front(house, state, app, more \\ %{}),
      do: say_all(house, snug_reports(:roku, state, Map.put(more, "app_id", app)))
  end

  defp room(house) do
    [room] = House.rooms(house)
    room
  end

  # All that this test heard of a text that it sent.
  defp texts do
    receive do
      {:text, room, result} -> [{room, result} | texts()]
    after
      0 -> []
    end
  end

  # All that this test heard of a key that it tapped.
  defp tapped(ref) do
    receive do
      {:tapped, ^ref, result} -> [result | tapped(ref)]
    after
      0 -> []
    end
  end

  # A house with one device in the Snug, which is awake.
  defp start_snug(name, kind, answers) do
    house = start_house(name, rooms: [snug([kind])], answers: answers)
    say_all(house, snug_reports(kind, "idle"))
    house
  end

  # A house with an Apple TV in the Snug, and an app there has a text field open.
  defp start_typing(name, answers) do
    house = start_snug(name, :apple_tv, answers)
    text_field(house, "on")
    house
  end

  defp text_field(house, says) do
    report = %{state: says, attributes: %{}}
    say(house, {:state, "binary_sensor.snug_apple_tv_keyboard_focus", report})
  end

  # The same with an Apple TV that sleeps.
  defp start_asleep(name, answers) do
    house = start_snug(name, :apple_tv, answers)
    say_all(house, snug_reports(:apple_tv, "off"))
    house
  end

  # Lets this many milliseconds pass, and says after how many of them a wake went out.
  defp wakes(house, time) do
    Enum.filter(1..time, fn _millisecond ->
      pass(house, 1)
      commands(sent()) == ["wakeup"]
    end)
  end

  # Lets this many milliseconds pass, a tenth of a second at a time. Gives each command that went out, with the
  # time after which it did.
  defp commands_in(house, time) do
    Enum.flat_map(100..time//100, fn now ->
      pass(house, 100)
      for command <- commands(sent()), do: {now, command}
    end)
  end

  defp the_snug(house) do
    [_den, snug] = House.rooms(house)
    snug
  end

  # Quick pushes on the tiles of a room, each by the last part of its id.
  defp push_all(house, room, tiles),
    do: for(tile <- tiles, do: :ok = House.push(room, "#{room}/#{tile}", house))

  # A finger that touches the key and goes up at once.
  defp tap(house, target, key) do
    :ok = House.press(target, key, house)
    :ok = House.release(target, key, house)
  end

  # Ten different keys, so that a test sees their order.
  defp ten_taps,
    do: ~w(up down left right home select up down left right)

  # Taps those keys in the Snug, with these milliseconds between them. Gives what went out.
  defp tap_all(house, pauses) do
    keys = [:up, :down, :left, :right, :home, :ok, :up, :down, :left, :right]

    for {pause, key} <- Enum.zip([0 | pauses], keys) do
      pass(house, pause)
      tap(house, "home/the-snug", key)
    end

    pass(house, @ten_seconds)
    commands(sent())
  end

  # Another screen, which asks the house for something. The test hears the answer, and then the first message of the
  # house to that screen.
  defp another_screen(ask) do
    test = self()

    start_supervised!(
      {Task,
       fn ->
         send(test, {self(), ask.()})

         receive do
           message -> send(test, {self(), message})
         end
       end}
    )
  end

  defp speaker_says(house, reports) do
    for {time, report} <- reports do
      pass(house, time)
      say(house, {:state, speaker(), report})
    end
  end

  # The level that one short press of a volume key asks for.
  defp level_after(house, key) do
    _until_now = sent()
    :ok = House.press("home/the-den", key, house)
    :ok = House.release("home/the-den", key, house)
    [%{service: "media_player.volume_set", data: data}] = sent()
    data.volume_level
  end

  # The remotes of the rooms in which something runs.
  defp remotes(house),
    do: for(%{remote: remote} when remote != nil <- House.rooms(house), do: remote)

  defp say_all(house, reports),
    do: for({entity, report} <- reports, do: say(house, {:state, entity, report}))

  defp commands(actions), do: Enum.map(actions, & &1.data.command)

  # When a key that a hub holds goes out again: after the hub has let go of it, and a moment more.
  defp after_the_hold(%{data: %{hold_secs: hold}}), do: round(hold * 1_000) + @between_holds

  # Lets time pass with a finger on the key. The page says so again and again.
  defp hold(house, target, key, time, a_word \\ @a_word)

  defp hold(house, _target, _key, time, a_word) when time < a_word, do: pass(house, time)

  defp hold(house, target, key, time, a_word) do
    pass(house, a_word)
    :ok = House.still_down(target, key, house)
    hold(house, target, key, time - a_word, a_word)
  end

  # Nothing goes out from now on, for as long as a key can repeat, also when a page says that it is down.
  defp assert_quiet(house, target, key) do
    _until_now = sent()
    hold(house, target, key, @longest_hold)
    assert sent() == []
  end

  # When the key goes out again in the first two seconds of a hold, in milliseconds after the press. The page says
  # every 0.3 seconds that it is down, and each word comes this late.
  defp repeats(house, target, key, late) do
    Enum.filter(10..2_000//10, fn time ->
      pass(house, 10)
      word_at(time - late, house, target, key)
      sent() != []
    end)
  end

  defp word_at(time, house, target, key) when time > 0 and rem(time, 300) == 0,
    do: House.still_down(target, key, house)

  defp word_at(_time, _house, _target, _key), do: :ok

  # Lets time pass with a finger on the key, while the speaker does what the house asks, as the real one does. It
  # ends before the longest hold does. Gives the level then.
  defp follow(house, target, key, level, longest_hold \\ @longest_hold) do
    for _time <- 1..(longest_hold - @repeat)//@repeat, reduce: level do
      level ->
        level = Enum.reduce(sent(), level, &answer(&1, &2, house))
        :ok = House.still_down(target, key, house)
        pass(house, @repeat)
        level
    end
  end

  defp answer(%{service: "media_player.volume_set", data: data}, _level, house) do
    level = round(data.volume_level * 100)
    say(house, {:state, speaker(), speaker_report(level)})
    level
  end

  # The house watches each process that holds a key down, until it hears that the process is gone.
  defp wait_until_it_watches_nobody(house) do
    case Process.info(Process.whereis(house), :monitors) do
      {:monitors, []} -> :ok
      {:monitors, _screens} -> wait_until_it_watches_nobody(house)
    end
  end
end
