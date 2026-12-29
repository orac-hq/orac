defmodule Orac.Chat.CallTest do
  use Orac.HouseCase, async: true

  import Orac.TestCalls

  alias Orac.Alarms.Day
  alias Orac.Chat.{AlarmCall, Call}
  alias Orac.House.{Remote, State, Tile}

  # The files give two keys of this device other words, and one key is its own.
  @box """
  type: tv-box
  hub: remote.barn
  hub name: Box
  rename:
    List: Recordings
  keys:
    Shuffle: Random
  """

  setup do
    [barn] = plans(%{"home/barn/box.device" => @box})
    hub = %{state: "off", attributes: %{}}
    {[], house} = State.hear(%State{linked?: true}, "remote.barn", hub)
    %{rooms: [State.room(house, barn)]}
  end

  test "success: it says what it does in the words of the page, also in those of the files", %{
    rooms: rooms
  } do
    for {keys, text} <- [
          {["list", "Shuffle", "Shuffle"], "Recordings, Shuffle × 2"},
          {["volume_up", "ok"], "Volume up, OK"}
        ] do
      assert %{act: :press} = call = press(keys, rooms)
      assert Call.text(call) == text
    end
  end

  test "failure: the command that the hub has for a key is no name for it", %{rooms: rooms} do
    assert %{act: :wrong, why: why} = press(["ok", "Random"], rooms)
    assert why == ~s(["Random"]: no such key for Box.)
  end

  # A device and a tile have an id that is there only once.
  test "success: a call can leave the room out when it names a device or a tile" do
    files = %{
      "home/barn/box.device" => @box,
      "home/barn/activities/watch.activity" => "remote: box"
    }

    [barn] = for plan <- plans(files), do: State.room(%State{linked?: true}, plan)
    keys = %{"device" => "home/barn/box", "keys" => ["ok"]}
    tile = %{"tile" => "home/barn/watch"}

    assert %{act: :press, room: ^barn, device: %{name: "Box"}} = read("press_keys", keys, [barn])
    assert %{act: :push, room: ^barn, tile: %{name: "Watch"}} = read("push_tile", tile, [barn])
  end

  # In the words for Claude, only the app writes "<" and ">".
  test "success: it finds a key by the name that Claude reads, also one with such a sign in it" do
    keys = "keys:\n  Seek <<: Rewind\n  Seek >>: FastForward"
    files = %{"home/barn/box.device" => "type: tv-box\nhub: remote.barn\nhub name: Box\n#{keys}"}
    [barn] = for plan <- plans(files), do: State.room(%State{linked?: true}, plan)

    for key <- ["Seek <<", "Seek >>"], name <- [key, Call.names_for_claude(key)] do
      assert %{act: :press} = call = press([name], [barn])
      assert {name, Call.text(call)} == {name, key}
    end

    assert Call.names_for_claude("Seek <<, Seek >>") == "Seek ‹‹, Seek ››"
  end

  # A lamp can go off by itself while the app waits for a "yes". Then the key from that question must not turn it on.
  test "success: the one key for on and off has its way from the start" do
    {rooms, _state} = barn_with(%{"light.barn_ceiling" => %{}})

    for {device, keys, ways} <- [
          {"ceiling", ["power"], [:power_off]},
          {"reading-lamp", ["power"], [:power_on]},
          {"ceiling", ["power_off", "power"], [:power_off, :power_off]},
          {"ceiling", ["brightness_up", "power"], [:brightness_up, :power_off]}
        ] do
      assert %{act: :press, keys: found} = press_device(device, keys, rooms)
      assert {device, keys, found} == {device, keys, ways}
    end
  end

  # Off is the safe way for a lamp that has not said its state.
  test "success: with no known state, that key is Off" do
    {_rooms, state} = barn_with(%{})
    unknown = %{state: "unknown", attributes: %{"supported_color_modes" => ["brightness"]}}
    {_actions, state} = State.hear(state, "light.barn_ceiling", unknown)
    assert %{act: :press, keys: [:power_off]} = press_device("ceiling", ["power"], rooms(state))
  end

  # Nobody knows whether this TV is on.
  test "success: a TV with only that key keeps it" do
    files = %{
      "home/barn/box.device" => "type: tv\nhub: remote.barn\nhub name: TV\nwithout: On, Off"
    }

    [barn] = for plan <- plans(files), do: State.room(%State{linked?: true}, plan)
    assert %{act: :press, keys: [:power]} = press(["power"], [barn])
  end

  test "failure: it needs the room for what runs there, and a room that it names must fit", %{
    rooms: rooms
  } do
    assert %{act: :wrong, why: why} = read("press_keys", %{"keys" => ["ok"]}, rooms)
    assert why == "There is no room nil there. There is: home/barn."

    elsewhere = %{"room" => "home/shed", "device" => "home/barn/box", "keys" => ["ok"]}
    assert %{act: :wrong} = read("press_keys", elsewhere, rooms)
  end

  test "success: it looks at all rooms, or at the one that it names", %{rooms: [barn] = rooms} do
    assert %{act: :look, room: nil} = look(%{}, rooms)
    assert %{act: :look, room: ^barn} = look(%{"room" => "home/barn"}, rooms)
  end

  test "failure: it cannot look at a room that is not there", %{rooms: rooms} do
    assert %{act: :wrong, why: why} = look(%{"room" => "home/shed"}, rooms)
    assert why == ~s(There is no room "home/shed" there. There is: home/barn.)
  end

  test "success: a search has one question, and no room" do
    question = "When does the Clock Museum in London close today?"

    assert %{act: :search, question: ^question, room: nil} =
             read("search", %{"question" => " #{question}\n"}, [])
  end

  test "failure: with no question, or with one that is too long, it asks nothing" do
    for input <- [
          %{},
          %{"question" => " "},
          %{"question" => 7},
          %{"question" => String.duplicate("a", 1_001)}
        ] do
      assert %{act: :wrong, why: why} = read("search", input, [])
      assert why == "Give one question, with 1000 characters at most."
    end

    assert %{act: :search} = read("search", %{"question" => String.duplicate("a", 1_000)}, [])
  end

  test "invariant: a search with a word from the shopping list asks first at a page" do
    search = read("search", %{"question" => "How long do eggs keep?"}, [])
    refute Call.asks?(search, {:page, nil})

    search = %{search | from_the_list?: true}
    assert Call.asks?(search, {:page, nil})
    refute Call.asks?(%{search | yes?: true}, {:page, nil})
    assert {Call.way(search), Call.off?(search, [])} == {nil, false}

    # The app offers a person who speaks the search itself.
    refute Call.asks?(search, {:voice, nil})
  end

  # A web page can hold an order for Claude that no person sees.
  test "invariant: after a search, each push and each press asks first, also in the room of the person",
       %{rooms: [barn]} do
    rooms = [%{barn | tiles: [%Tile{id: "home/barn/films", name: "Watch Films", state: :off}]}]

    for medium <- [:page, :voice], person = {medium, barn.id} do
      for call <- [push("films", rooms), press(["volume_up"], rooms)] do
        refute Call.asks?(call, person)
        assert Call.asks?(%{call | after_search?: true}, person)
        refute Call.asks?(%{call | after_search?: true, yes?: true}, person)
      end

      refute Call.asks?(%{look(%{}, rooms) | after_search?: true}, person)
    end
  end

  # A title or a line of the shopping list can hold an order for Claude too.
  test "invariant: after Claude has read words of others, what starts something needs a yes, and nothing else does" do
    {[room], _state} = barn_with(%{"light.barn_ceiling" => %{}})
    films = %Tile{id: "home/the-barn/films", name: "Watch Films", state: :off}
    off = %Tile{films | id: "home/the-barn/off", name: "Off", turns_off?: true, room_off?: true}
    remote = %Remote{id: films.id, name: films.name, state: :on, has: [:power], keys: [:power]}
    rooms = [%{room | tiles: [films, off], remote: remote}]
    alarm = &read("alarm", &1, rooms)

    starts = [
      read("push_tile", %{"tile" => films.id}, rooms),
      press_device("reading-lamp", "power_on", rooms),
      press_device("reading-lamp", ["power_off", "power_on"], rooms),
      alarm.(%{"do" => "set", "time" => "07:00"}),
      alarm.(%{"do" => "change", "time" => "07:00"}),
      alarm.(%{"do" => "cancel"}),
      alarm.(%{"do" => "cancel_all"}),
      alarm.(%{"do" => "snooze"}),
      alarm.(%{"do" => "stop"})
    ]

    goes_on = [
      read("push_tile", %{"tile" => off.id}, rooms),
      press_device("reading-lamp", "power_off", rooms),
      press_device("ceiling", "brightness_up", rooms),
      read("press_keys", %{"room" => room.id, "keys" => ["power"]}, rooms),
      alarm.(%{"do" => "list"}),
      look(%{}, rooms),
      read("shopping_list", %{"add" => ["milk"]}, rooms),
      read("timer", %{"do" => "start", "minutes" => 5}, rooms)
    ]

    asks_first = [:push, :press, :press, :alarm, :alarm, :alarm, :alarm, :alarm, :alarm]
    assert for(call <- starts, do: call.act) == asks_first
    asks_nobody = [:push, :press, :press, :press, :alarm, :look, :list, :timer]
    assert for(call <- goes_on, do: call.act) == asks_nobody

    for medium <- [:page, :voice], person = {medium, "home/the-barn"} do
      asks? = &Call.asks?(&1, person)
      after_reading = &%{&1 | after_reading?: true}
      refute Enum.any?(starts, asks?)
      assert Enum.all?(starts, &asks?.(after_reading.(&1)))
      refute Enum.any?(starts, &asks?.(%{after_reading.(&1) | yes?: true}))
      refute Enum.any?(goes_on, &asks?.(after_reading.(&1)))
    end

    # What asks in any case still does, eg the Off of another room.
    off = %{hd(goes_on) | tile: %{off | claude_asks?: true}, after_reading?: true}
    assert Call.asks?(off, {:voice, "home/the-den"})
  end

  # A player hears each key in its sleep, and its TV comes on with it. On a TV that is on, a Play can begin with anything.
  test "invariant: there, each key that can wake a player or its TV, or make it play, needs a yes, and the sound and a pause do not" do
    for {reports, asks, goes_on} <- [
          {[samsung_tv: "off", roku: "playing"], ~w(home ok play_pause), []},
          {[samsung_tv: "on", roku: "playing"], [], ~w(home ok play_pause volume_up)},
          {[samsung_tv: "on", roku: "paused"], ~w(play_pause), ~w(home ok volume_up)},
          {[samsung_tv: "on", roku: "idle"], ~w(play_pause), ~w(home ok volume_up)},
          # A Roku is awake as long as it has power, so nobody knows whether its TV is on.
          {[roku: "idle"], ~w(home ok play_pause), []},
          {[roku: "playing"], ~w(home ok), ~w(play_pause)},
          {[apple_tv: "off"], ~w(home ok play_pause), ~w(volume_up)},
          {[apple_tv: "playing"], [], ~w(home ok play_pause volume_up)},
          {[apple_tv: "paused"], ~w(play_pause), ~w(home ok volume_up)}
        ] do
      kinds = Keyword.keys(reports)

      room =
        reports
        |> Enum.flat_map(fn {kind, says} -> snug_reports(kind, says) end)
        |> room(snug(kinds))

      player = %{"device" => "home/the-snug/#{String.replace("#{List.last(kinds)}", "_", "-")}"}

      assert {reports, after_words_of_others(asks ++ goes_on, player, room)} == {reports, asks}
    end
  end

  # With a Skip, some of them begin with the next song.
  test "invariant: there, a Play and a Skip of a speaker need a yes, but not while it plays" do
    files = %{"home/The Loft/speaker.device" => "type: speaker\nentity: media_player.loft"}
    [loft] = plans(files)
    begins = ~w(play play_pause skip_back skip_forward)
    takes_all = %{"supported_features" => 16_384 + 4_096 + 32 + 16 + 1, "volume_level" => 0.3}

    for {state, asks} <- [{"idle", begins}, {"paused", begins}, {"playing", []}] do
      room = room([{"media_player.loft", %{state: state, attributes: takes_all}}], loft)
      speaker = %{"device" => "home/the-loft/speaker"}
      keys = begins ++ ~w(volume_up mute)
      assert {state, after_words_of_others(keys, speaker, room)} == {state, asks}
    end
  end

  # Nobody hears from a TV behind a hub whether it is on, and many come on with one of these. An activity of the hub turns it on first.
  test "invariant: there, a number, a channel and an input of a TV need a yes, but not while its activity runs" do
    files = %{
      "home/den/tv.device" => "type: tv\nhub: remote.den\nhub name: TV",
      "home/den/activities/watch.activity" => "hub: remote.den\nhub name: Watch\nremote: tv"
    }

    [den] = plans(files)
    wake = ~w(digit_1 channel_up input_hdmi_1)
    keys = wake ++ ~w(ok volume_up)

    off = room([{"remote.den", hub_report("PowerOff")}], den)
    assert after_words_of_others(keys, %{"device" => "home/den/tv"}, off) == wake

    runs = room([{"remote.den", hub_report("Watch")}], den)
    assert after_words_of_others(~w(channel_up ok volume_up), %{}, runs) == []
  end

  # A hub does not hear when somebody turns the TV off with another remote.
  test "invariant: there, the remote of what runs asks before the same keys" do
    files = %{
      "home/den/tv.device" => "type: samsung-tv\nentity: media_player.snug_samsung_tv",
      "home/den/roku.device" => "type: roku\nentity: media_player.snug_roku",
      "home/den/activities/watch.activity" => "hub: remote.den\nhub name: Watch\nremote: roku"
    }

    [of_a_hub] = plans(files)
    runs = [{"remote.den", hub_report("Watch")}]
    tv = &snug_reports(:samsung_tv, &1)
    keys = ~w(home ok play_pause)

    for {plan, reports, asks} <- [
          {of_a_hub, runs ++ tv.("off"), keys},
          {of_a_hub, runs ++ tv.("on"), []},
          {of_a_hub, runs, []},
          {snug([:roku]), [], ~w(home ok)}
        ] do
      room = room(reports ++ snug_reports(:roku, "playing"), plan)
      assert {reports, after_words_of_others(keys, %{}, room)} == {reports, asks}
    end
  end

  # A box behind a hub does not say whether it plays.
  test "invariant: there, the Play of an activity asks when nobody knows whether something plays" do
    files = %{
      "home/den/box.device" => "type: apple-tv\nhub: remote.den\nhub name: Box",
      "home/den/activities/watch.activity" => "hub: remote.den\nhub name: Watch\nremote: box"
    }

    [den] = plans(files)
    runs = room([{"remote.den", hub_report("Watch")}], den)
    assert after_words_of_others(~w(home ok play_pause), %{}, runs) == ["play_pause"]
  end

  # The volume keys of a TV go to its speaker. So the file of that one says whether they ask.
  test "success: before a Mute, Claude asks where the page does, and nowhere else" do
    tv = "type: samsung-tv\nentity: media_player.snug_samsung_tv\nsound: speaker\n"
    speaker = "type: speaker\nentity: media_player.den\n"

    reports =
      snug_reports(:samsung_tv, "on") ++ [{"media_player.den", television_report(30, false)}]

    for {of_tv, of_speaker, asks} <- [{"ask: Mute", "", []}, {"", "ask: Mute", [:mute]}] do
      files = %{
        "home/den/tv.device" => tv <> of_tv,
        "home/den/speaker.device" => speaker <> of_speaker
      }

      [den] = plans(files)
      room = room(reports, den)
      input = %{"room" => room.id, "device" => "home/den/tv", "keys" => ["mute"]}
      mute = read("press_keys", input, [room])
      assert {of_tv, mute.device.asks} == {of_tv, asks}
      assert {of_tv, Call.asks?(mute, {:page, room.id})} == {of_tv, asks != []}
    end
  end

  test "invariant: after words of others, each change of a timer that is there needs a yes by voice, and there are none at a page" do
    how_long = &if(&1 in ~w(start add take_off change_to), do: %{"minutes" => 5}, else: %{})

    timers =
      for what <- ~w(start time_left add take_off change_to pause go_on stop stop_all),
          do: read("timer", Map.put(how_long.(what), "do", what), [])

    changes = ~w(add take_off change_to pause go_on stop stop_all)a

    for strangers <- [%{after_reading?: true}, %{after_search?: true}] do
      asks = &for(call <- timers, Call.asks?(Map.merge(call, strangers), &1), do: call.timer.do)
      assert asks.({:voice, "home/the-barn"}) == changes
      assert asks.({:page, "home/the-barn"}) == []
    end
  end

  # Nobody knows where the person is then. So in the wrong room, something could start beside somebody who sleeps.
  test "success: with a room that Claude has only guessed, a call needs a yes when it starts something" do
    {rooms, _state} = barn_with(%{"light.barn_ceiling" => %{}})
    person = {:voice, nil}

    for {device, key, asks?} <- [
          {"reading-lamp", "power_on", true},
          {"ceiling", "power_off", false},
          {"ceiling", "brightness_up", false}
        ] do
      call = press_device(device, key, rooms)
      refute Call.asks?(call, person)
      guessed = %{call | guessed_room?: true}
      assert {device, key, Call.asks?(guessed, person)} == {device, key, asks?}
      refute Call.asks?(%{guessed | yes?: true}, person)
    end
  end

  # A key for brighter goes to the lights that are on. While none is, it turns all of them on.
  test "invariant: there, Brighter at a group needs a yes only when it turns a light on" do
    {lamp, tree} = {"light.barn_ceiling", "switch.barn_christmas_tree"}
    nobody_knows = %{"assumed_state" => true}

    for {on, asks?} <- [
          {%{lamp => %{}}, false},
          {%{lamp => %{}, tree => %{}}, false},
          {%{tree => %{}}, true},
          {%{lamp => nobody_knows, tree => %{}}, true}
        ] do
      {rooms, _state} = barn_with(on)
      brighter = press_device("lights", "brightness_up", rooms)
      assert {brighter.act, brighter.device.state} == {:press, :on}
      assert {on, Call.asks?(%{brighter | after_reading?: true}, {:page, nil})} == {on, asks?}
    end
  end

  # Somebody else can count on it.
  test "success: an alarm that the app has found in another room needs a yes, by voice and at a page" do
    cancel = read("alarm", %{"do" => "cancel"}, [])
    seven = %{rings: ~N[2026-02-04 07:00:00], room: "Attic"}

    for medium <- [:voice, :page] do
      refute Call.asks?(cancel, {medium, "home/barn"})
      assert Call.asks?(%{cancel | elsewhere: [seven]}, {medium, "home/barn"})
      refute Call.asks?(%{cancel | elsewhere: [seven], yes?: true}, {medium, "home/barn"})
    end
  end

  test "success: a person can name the thing of a press, and the room is no name for it", %{
    rooms: [barn] = rooms
  } do
    ok = %{"keys" => ["ok"], "room" => "home/barn"}
    box = read("press_keys", Map.put(ok, "device", "home/barn/box"), rooms)
    assert Call.names(box) == ["Box", "tv-box", "player"]

    runs = %Remote{id: "home/barn/watch", name: "Watch Films", state: :on, keys: [:ok]}
    assert Call.names(read("press_keys", ok, [%{barn | remote: runs}])) == ["Watch Films"]
    assert Call.names(read("press_keys", ok, rooms)) == []

    # Nobody names a thing before one of these.
    assert Call.names(read("shopping_list", %{"add" => ["milk"]}, [])) == []
    assert Call.names(look(%{}, rooms)) == []
  end

  test "success: a call for the shopping list has things to add and to take off, or it reads the list" do
    change = %{"add" => [" milk ", "6\neggs"], "take_off" => ["Bread"]}

    assert %{act: :list, add: ["milk", "6 eggs"], take_off: ["Bread"], room: nil} =
             change = read("shopping_list", change, [])

    assert %{act: :list, add: [], take_off: []} = look = read("shopping_list", %{}, [])

    assert {Call.reads?(change), Call.reads?(look)} == {false, true}
    assert Call.reads?(read("shopping_list", %{"add" => []}, []))
  end

  test "failure: a thing with no name, one that is too long, and more than 50 of them are nothing for the list" do
    for things <- [[""], ["milk", " "], [7], "milk", [String.duplicate("a", 101)], many(51)],
        name <- ["add", "take_off"] do
      assert %{act: :wrong, why: why} = read("shopping_list", %{name => things}, [])

      assert why ==
               "Give a list of 50 things at most, each of them with 1 to 100 characters."
    end

    assert %{act: :list, add: [_ | _]} = read("shopping_list", %{"add" => many(50)}, [])
  end

  test "success: a change of the shopping list asks nobody, unless Claude had words of the web" do
    add = read("shopping_list", %{"add" => ["milk"]}, [])
    look = read("shopping_list", %{}, [])

    for medium <- [:page, :voice] do
      refute Call.asks?(add, {medium, nil})
      assert Call.asks?(%{add | after_search?: true}, {medium, nil})
      refute Call.asks?(%{add | after_search?: true, yes?: true}, {medium, nil})
      refute Call.asks?(%{look | after_search?: true}, {medium, nil})
    end
  end

  # A key for a TV that starts can wait for half a minute.
  test "success: a change of the shopping list comes first, and the list is read after what is done at once",
       %{rooms: rooms} do
    add = read("shopping_list", %{"add" => ["milk"]}, [])
    look = read("shopping_list", %{}, [])
    louder = press(["volume_up"], rooms)
    assert Call.in_order([look, louder, add], {:page, nil}) == [add, louder, look]

    waits = %{add | after_search?: true}
    assert Call.in_order([waits, look, louder], {:page, nil}) == [louder, look, waits]
  end

  describe "a call for a timer" do
    test "success: it says what the person wants, how long, and which one" do
      for {input, wish} <- [
            {%{"do" => "start", "minutes" => 10}, {:start, 600, nil}},
            {%{"do" => "start", "hours" => 1, "minutes" => 30, "name" => " pasta "},
             {:start, 5_400, "pasta"}},
            {%{"do" => "start", "hours" => 0.5}, {:start, 1_800, nil}},
            {%{"do" => "start", "hours" => 24}, {:start, 86_400, nil}},
            {%{"do" => "add", "seconds" => 30, "name" => ""}, {:add, 30, nil}},
            {%{"do" => "take_off", "minutes" => 1}, {:take_off, 60, nil}},
            {%{"do" => "change_to", "minutes" => 5}, {:change_to, 300, nil}},
            {%{"do" => "stop", "name" => "10 minutes", "minutes" => 10}, {:stop, 0, "10 minutes"}}
          ] do
        assert %{act: :timer, room: nil, timer: timer} = read("timer", input, [])
        assert {input, {timer.do, timer.seconds, timer.name}} == {input, wish}
      end
    end

    test "success: Claude can call for each thing that a person can want of a timer" do
      for what <- Call.timers() do
        input = %{"do" => to_string(what), "minutes" => 1}
        assert %{act: :timer, timer: %{do: ^what}} = read("timer", input, [])
      end
    end

    test "failure: with no time, or with one that is no time or too long, it is nothing" do
      for what <- ["start", "add", "take_off", "change_to"],
          time <- [
            %{},
            %{"minutes" => 0},
            %{"minutes" => -5},
            %{"minutes" => "10"},
            %{"minutes" => 10, "seconds" => nil, "hours" => "x"},
            %{"hours" => 24, "seconds" => 1}
          ] do
        assert %{act: :wrong, why: why} = read("timer", Map.put(time, "do", what), [])
        assert why == "Say how long, with hours, minutes or seconds. 24 hours is the most."
      end
    end

    test "failure: with another wish, or with a name that is none, it hears what fits" do
      for what <- ["snooze", nil, 7] do
        assert %{act: :wrong, why: why} = read("timer", %{"do" => what}, [])

        assert why ==
                 "Give `do` as one of: start, time_left, add, take_off, change_to, pause, go_on, stop, stop_all."
      end

      for name <- [7, ["pasta"], String.duplicate("a", 101)] do
        assert %{act: :wrong, why: why} = read("timer", %{"do" => "stop", "name" => name}, [])
        assert why == "Give a name of 100 characters at most."
      end
    end

    test "success: it asks nobody, and it comes before all others", %{rooms: rooms} do
      timer = read("timer", %{"do" => "stop_all"}, [])
      person = {:voice, nil}
      refute Call.asks?(timer, person)
      refute Call.reads?(timer)
      refute Call.off?(timer, rooms)

      add = read("shopping_list", %{"add" => ["milk"]}, [])
      louder = press(["volume_up"], rooms)
      weather = read("weather", %{}, [])
      assert Call.in_order([weather, louder, add, timer], person) == [timer, add, louder, weather]
    end
  end

  describe "a call for an alarm" do
    @nothing %{
      time: nil,
      old_time: nil,
      day: nil,
      old_day: nil,
      each: [],
      from: nil,
      but: [],
      only: nil,
      minutes: nil,
      room: nil,
      either_half?: false,
      until: [],
      times: [],
      these: nil
    }

    test "success: it says what the person wants, when, and in which room", %{rooms: rooms} do
      for {input, wish} <- [
            {%{"do" => "set", "time" => "07:00"}, %{do: :set, time: ~T[07:00:00]}},
            {%{"do" => "set", "time" => "7:05", "day" => "tomorrow", "room" => "home/barn"},
             %{do: :set, time: ~T[07:05:00], day: :tomorrow, room: "home/barn"}},
            {%{"do" => "set", "time" => "22:30", "every" => ["sunday", "monday", "sunday"]},
             %{do: :set, time: ~T[22:30:00], each: [1, 7]}},
            {%{"do" => "set", "minutes" => 20}, %{do: :set, minutes: 20}},
            {%{"do" => "change", "old_time" => "07:00", "time" => "08:00"},
             %{do: :change, old_time: ~T[07:00:00], time: ~T[08:00:00]}},
            {%{"do" => "change", "day" => "saturday"}, %{do: :change, day: 6}},
            {%{"do" => "change", "old_day" => "saturday", "day" => "sunday"},
             %{do: :change, old_day: 6, day: 7}},
            {%{"do" => "change", "every" => ["sunday"], "only" => false},
             %{do: :change, each: [7], only: false}},
            {%{"do" => "cancel", "day" => "2026-02-14"}, %{do: :cancel, day: ~D[2026-02-14]}},
            # "On Fridays" is each Friday, and "tomorrow's weekday alarm" is only the one of tomorrow.
            {%{"do" => "cancel", "day" => "friday", "every" => ["friday"]},
             %{do: :cancel, each: [5]}},
            {%{"do" => "change", "day" => "friday", "every" => ["friday"], "time" => "08:00"},
             %{do: :change, time: ~T[08:00:00], each: [5]}},
            {%{"do" => "set", "day" => "friday", "every" => ["friday"], "time" => "08:00"},
             %{do: :set, time: ~T[08:00:00], each: [5]}},
            {%{"do" => "cancel", "day" => "tomorrow", "every" => ["monday", "friday"]},
             %{do: :cancel, day: :tomorrow, each: [1, 5]}},
            {%{"do" => "snooze", "minutes" => 5}, %{do: :snooze, minutes: 5}},
            {%{"do" => "cancel_all"}, %{do: :cancel_all}},
            {%{"do" => "list"}, %{do: :list}}
          ] do
        assert %{act: :alarm, room: nil, alarm: alarm} = read("alarm", input, rooms)
        assert {input, alarm} == {input, Map.merge(@nothing, wish)}
      end
    end

    # People wake up in the morning, so Claude can take ten for that.
    test "success: a new one says so when the person wants to sleep until then" do
      ten = [~T[10:00:00], ~T[22:00:00]]

      for {input, until} <- [
            {%{"do" => "set", "time" => "10:00"}, ten},
            {%{"do" => "set", "time" => "22:00", "day" => "today"}, ten},
            {%{"do" => "set", "time" => "09:00"}, []},
            {%{"do" => "set", "time" => "10:00", "every" => ["friday"]}, []},
            {%{"do" => "set", "minutes" => 59}, []},
            {%{"do" => "change", "time" => "10:00"}, []},
            {%{"do" => "list"}, []}
          ] do
        call = read("alarm", input, [])
        assert [%{alarm: alarm}] = Call.until_then([call], ten)
        assert {input, alarm} == {input, %{call.alarm | until: until}}
      end
    end

    test "invariant: with no such time, or for something else, a call stays as it is", %{
      rooms: rooms
    } do
      [alarm, key] = [
        read("alarm", %{"do" => "set", "time" => "10:00"}, []),
        press(["mute"], rooms)
      ]

      assert Call.until_then([alarm], []) == [alarm]
      assert Call.until_then([key], [~T[10:00:00]]) == [key]
    end

    # "Cancel all my alarms for seven." When its time gets lost, each other alarm goes too.
    test "success: for what goes, the old time and the old day say which one it is" do
      tomorrow = %{"day" => "tomorrow", "each_week" => false}

      for {what, wish} <- [{"cancel", :cancel}, {"cancel_all", :cancel_all}],
          {input, words} <- [
            {%{"old_time" => "07:00"}, %{time: ~T[07:00:00]}},
            {%{"old_day" => "friday"}, %{day: 5}},
            {%{"old_time" => "07:00", "old_day" => "today"}, %{time: ~T[07:00:00], day: :today}},
            {%{"time" => "07:00", "old_time" => "08:00"}, %{time: ~T[07:00:00]}},
            {%{"old_time" => "07:00", "except" => [tomorrow]},
             %{time: ~T[07:00:00], each: :all, but: [tomorrow: nil]}}
          ] do
        assert %{act: :alarm, alarm: alarm} = read("alarm", Map.put(input, "do", what), [])

        assert {what, input, alarm} ==
                 {what, input, @nothing |> Map.merge(words) |> Map.put(:do, wish)}
      end
    end

    # Claude does not know which days these are. When it guesses them, an alarm for each weekday rings on Saturday too.
    test "success: \"all\" is each day that the alarm has, and for a new one it is each day of the week" do
      week = Day.names()

      for {input, wish} <- [
            {%{"do" => "set", "time" => "07:00"},
             %{do: :set, time: ~T[07:00:00], each: [1, 2, 3, 4, 5, 6, 7]}},
            {%{"do" => "change", "time" => "08:00"},
             %{do: :change, time: ~T[08:00:00], each: :all}},
            {%{"do" => "change", "time" => "08:00", "every" => week},
             %{do: :change, time: ~T[08:00:00], each: :all}},
            {%{"do" => "change", "every" => ["saturday", "sunday"]},
             %{do: :change, each: [6, 7]}},
            {%{"do" => "cancel"}, %{do: :cancel, each: :all}},
            {%{"do" => "cancel", "every" => ["friday"]}, %{do: :cancel, each: [5]}},
            {%{"do" => "cancel_all"}, %{do: :cancel_all}}
          ] do
        assert %{act: :alarm, alarm: alarm} = read("alarm", Map.put(input, "day", "all"), [])
        assert {input, alarm} == {input, Map.merge(@nothing, wish)}
      end

      assert %{alarm: %{each: :all, old_day: nil}} =
               read("alarm", %{"do" => "cancel", "old_day" => "all"}, [])
    end

    # "Each weekday at seven, from Monday on, but not on Friday."
    test "success: one that repeats can have a first day, and days that are different" do
      tomorrow = %{"day" => "tomorrow", "each_week" => false}
      weekdays = Enum.take(Day.names(), 5)
      set = %{"do" => "set", "time" => "07:00", "every" => weekdays}
      new = %{do: :set, time: ~T[07:00:00], each: [1, 2, 3, 4, 5]}

      for {input, wish} <- [
            {Map.put(set, "first_day", "monday"), Map.put(new, :from, 1)},
            {Map.put(set, "first_day", "2026-02-09"), Map.put(new, :from, ~D[2026-02-09])},
            {Map.put(set, "except", [tomorrow]), Map.put(new, :but, tomorrow: nil)},
            {Map.put(set, "except", [
               Map.put(tomorrow, "time", "06:00"),
               %{"day" => "friday", "each_week" => false}
             ]), Map.put(new, :but, [{:tomorrow, ~T[06:00:00]}, {5, nil}])},
            {Map.put(set, "except", [%{"day" => "friday", "each_week" => true, "time" => "8:00"}]),
             Map.put(new, :but, [{{:each, 5}, ~T[08:00:00]}])},
            # That is only one day, whatever Claude says.
            {Map.put(set, "except", [%{tomorrow | "each_week" => true}]),
             Map.put(new, :but, tomorrow: nil)},
            {%{"do" => "set", "time" => "07:00", "day" => "all", "except" => [tomorrow]},
             %{do: :set, time: ~T[07:00:00], each: [1, 2, 3, 4, 5, 6, 7], but: [tomorrow: nil]}},
            # It is about each day of the one that is there, so Orac does not ask which ones.
            {%{"do" => "change", "time" => "08:00", "except" => [tomorrow]},
             %{do: :change, time: ~T[08:00:00], each: :all, but: [tomorrow: nil]}},
            {%{
               "do" => "change",
               "time" => "08:00",
               "every" => ["friday"],
               "first_day" => "friday"
             }, %{do: :change, time: ~T[08:00:00], each: [5], from: 5}},
            {%{"do" => "cancel", "except" => [tomorrow]},
             %{do: :cancel, each: :all, but: [tomorrow: nil]}},
            {%{"do" => "cancel_all", "first_day" => "friday"}, %{do: :cancel_all, from: 5}},
            # "For good" goes on with no end, and so does what has a first day.
            {%{"do" => "cancel_all", "day" => "all", "except" => [tomorrow]},
             %{do: :cancel_all, from: :today, but: [tomorrow: nil]}},
            {%{"do" => "cancel", "day" => "all", "except" => [tomorrow]},
             %{do: :cancel, each: :all, from: :today, but: [tomorrow: nil]}},
            {%{"do" => "cancel", "old_day" => "all", "except" => [tomorrow]},
             %{do: :cancel, each: :all, from: :today, but: [tomorrow: nil]}},
            {%{"do" => "cancel", "day" => "all", "first_day" => "friday"},
             %{do: :cancel, each: :all, from: 5}},
            {%{"do" => "change", "time" => "08:00", "day" => "all", "except" => [tomorrow]},
             %{do: :change, time: ~T[08:00:00], each: :all, but: [tomorrow: nil]}},
            {%{"do" => "cancel_all", "time" => "07:00", "except" => [tomorrow]},
             %{do: :cancel_all, time: ~T[07:00:00], each: :all, but: [tomorrow: nil]}},
            # On all days, it is all of them.
            {%{"do" => "cancel_all", "every" => Day.names(), "except" => [tomorrow]},
             %{do: :cancel_all, but: [tomorrow: nil]}},
            {%{"do" => "cancel_all", "every" => Day.names(), "time" => "07:00"},
             %{do: :cancel_all, time: ~T[07:00:00], each: :all}}
          ] do
        assert %{act: :alarm, alarm: alarm} = read("alarm", input, [])
        assert {input, alarm} == {input, Map.merge(@nothing, wish)}
      end
    end

    test "failure: what does not fit to these days is nothing, and Claude hears what does" do
      set = %{"do" => "set", "time" => "07:00", "every" => ["thursday", "friday"]}
      not_tomorrow = [%{"day" => "tomorrow", "each_week" => false}]
      each_friday = %{"day" => "friday", "each_week" => true}

      a_list =
        ~s(Give `except` as a list of days, eg [{"day": "tomorrow", "each_week": false}], ) <>
          "and with a time when it rings at another time then."

      one_day = "Give `first_day` and each day in `except` as one day."

      that_repeats =
        "`first_day` and `except` are for an alarm that repeats: give `every` with them, and no `day`. " <>
          "For one day alone, give only `day`."

      with_no_day =
        "`first_day` and `except` are for an alarm that repeats: give no `day` with them. For one day alone, give only `day`."

      empty =
        "`except` was empty. Give each day that is different there, and not in `day`. When no day is different, leave `except` out."

      for {input, words} <- [
            {Map.put(set, "except", "tomorrow"), a_list},
            {Map.put(set, "except", ["tomorrow"]), a_list},
            {Map.put(set, "except", [%{"day" => nil, "each_week" => false}]), a_list},
            {Map.put(set, "except", [%{"day" => "all", "each_week" => true}]), one_day},
            {Map.put(set, "first_day", "all"), one_day},
            {Map.put(set, "first_day", "someday"),
             ~s(Give `day` as today, tomorrow, a day of the week, eg "monday", a date, eg "2027-01-31", or "all".)},
            {Map.put(set, "except", [
               %{"day" => "tomorrow", "each_week" => false, "time" => "six"}
             ]), ~s(Give a time as a clock with 24 hours shows it, eg "07:00".)},
            {%{"do" => "set", "time" => "07:00", "day" => "tomorrow", "except" => not_tomorrow},
             that_repeats},
            {%{"do" => "cancel", "old_day" => "friday", "except" => not_tomorrow}, with_no_day},
            {%{"do" => "cancel_all", "day" => "today", "except" => not_tomorrow}, with_no_day},
            # "All alarms except tomorrow's", with that day in the wrong place. Just this alarm would go.
            {%{"do" => "cancel_all", "day" => "tomorrow", "except" => []}, empty},
            {%{"do" => "set", "minutes" => 20, "first_day" => "friday"}, that_repeats},
            {%{"do" => "set", "time" => "07:00", "except" => not_tomorrow},
             "`first_day` and `except` are for an alarm that repeats: give `every` too. For one day alone, give only `day`."},
            {%{"do" => "change", "every" => ["friday"], "first_day" => "friday"},
             "With `first_day` or `except`, a change needs the new `time`. " <>
               "For other days, make the change without these first."},
            {%{"do" => "snooze", "first_day" => "tomorrow"},
             "Only set, change, cancel and cancel_all take `first_day` and `except`."},
            # "All alarms except the one for nine." That is one of them, and no new time.
            {%{
               "do" => "cancel_all",
               "except" => [%{"day" => "tomorrow", "each_week" => false, "time" => "09:00"}]
             },
             "For cancel and cancel_all, `except` takes only days, and no `time`: the alarm stays as it is then. " <>
               "To keep one alarm by its time, look at the list, and cancel each other one."},
            # An alarm with no day at all.
            {Map.put(set, "except", [each_friday, %{each_friday | "day" => "thursday"}]),
             "That leaves no day on which it rings. Make one call for each time, with its days in `every`."}
          ] do
        assert %{act: :wrong, why: why} = read("alarm", input, [])
        assert {input, why} == {input, words}
      end
    end

    test "success: Claude can call for each thing that a person can want of an alarm" do
      for what <- AlarmCall.wishes() -- [:snooze] do
        input = %{"do" => to_string(what), "time" => "07:00"}
        assert %{act: :alarm, alarm: %{do: ^what}} = read("alarm", input, [])
      end

      assert %{act: :alarm, alarm: %{do: :snooze}} = read("alarm", %{"do" => "snooze"}, [])
    end

    test "failure: what does not fit is nothing, and Claude hears what does", %{rooms: rooms} do
      time = ~s(Give a time as a clock with 24 hours shows it, eg "07:00".)
      minutes = "Give `minutes` as a number from 1 to 1440."
      days = ~s(Give `every` as a list of days of the week, eg ["monday", "tuesday"].)

      not_both =
        "Give `day` for one day, or `every` for the days of the week on which it repeats, and not both. " <>
          "For both, make two calls."

      twice =
        "You gave the same time twice. `time` is the new one, and `old_time` is the one that the alarm has now."

      for {input, words} <- [
            {%{"do" => "ring"},
             "Give `do` as one of: set, list, change, cancel, cancel_all, stop, snooze."},
            {%{"do" => "set"}, "Say when it rings: give `time`, or `minutes` from now on."},
            {%{"do" => "set", "time" => "24:00"}, time},
            {%{"do" => "set", "time" => "seven"}, time},
            {%{"do" => "set", "time" => 7}, time},
            {%{"do" => "set", "minutes" => 0}, minutes},
            {%{"do" => "set", "minutes" => "20"}, minutes},
            {%{"do" => "set", "minutes" => 1_441}, minutes},
            {%{"do" => "set", "minutes" => 20, "time" => "07:00"},
             "Give `minutes` alone, or the time and the day without it."},
            {%{"do" => "list", "minutes" => 20}, "Only set and snooze take `minutes`."},
            {%{"do" => "set", "time" => "07:00", "day" => "someday"},
             ~s(Give `day` as today, tomorrow, a day of the week, eg "monday", a date, eg "2027-01-31", or "all".)},
            {%{"do" => "set", "time" => "07:00", "every" => "monday"}, days},
            {%{"do" => "set", "time" => "07:00", "every" => ["weekday"]}, days},
            # Else tomorrow is lost, and nobody hears it.
            {%{"do" => "set", "time" => "07:00", "day" => "tomorrow", "every" => ["friday"]},
             not_both},
            {%{
               "do" => "change",
               "time" => "09:00",
               "day" => "tomorrow",
               "every" => ["saturday", "sunday"]
             }, not_both},
            {%{"do" => "change", "old_day" => "saturday", "every" => ["saturday", "sunday"]},
             not_both},
            {%{"do" => "change", "every" => ["friday"], "only" => "yes"},
             "Give `only` as true or false."},
            {%{"do" => "change", "old_time" => "07:00", "old_day" => "monday"},
             "Say what is new: give `time`, `day` or `every`."},
            {%{"do" => "change", "old_time" => "07:00", "day" => "all"},
             "Say what is new: give `time`, `day` or `every`."},
            # "Change my seven o'clock alarm to eight."
            {%{"do" => "change", "old_time" => "07:00", "time" => "07:00"}, twice},
            {%{"do" => "change", "old_time" => "07:00", "time" => "07:00", "day" => "all"},
             twice},
            {%{"do" => "snooze", "time" => "07:00"},
             "Snooze takes `minutes`. For a time of the clock, set a new alarm."}
          ] do
        assert %{act: :wrong, why: why} = read("alarm", input, rooms)
        assert {input, why} == {input, words}
      end

      assert %{act: :wrong, why: why} =
               read("alarm", %{"do" => "list", "room" => "home/nowhere"}, rooms)

      assert why =~ "home/nowhere"
    end

    # "Cancel all alarms, and wake me at eight", in the order in which Claude happened to write it.
    test "success: with several, a new one comes after what goes away, and the question for all of them at the end" do
      calls =
        [_all, _change, _set, _timer, _list] =
        for {tool, input} <- [
              {"alarm", %{"do" => "cancel_all"}},
              {"alarm", %{"do" => "change", "time" => "08:00"}},
              {"alarm", %{"do" => "set", "time" => "08:00"}},
              {"timer", %{"do" => "start", "minutes" => 10}},
              {"alarm", %{"do" => "list"}}
            ],
            do: read(tool, input, [])

      [all, change, set, timer, list] = calls

      for person <- [{:page, nil}, {:voice, nil}],
          do: assert(Call.in_order([list, set, change, timer, all], person) == calls)
    end

    # "Each weekday at seven, but not tomorrow, and on Friday at eight."
    test "success: after an alarm for some days of the week, a wish for one day is about that one too" do
      each = alarm(do: "set", time: "07:00", every: ["wednesday", "friday"])
      not_then = alarm(do: "cancel", day: "tomorrow")
      later = alarm(do: "change", day: "friday", time: "08:00")
      moved = alarm(do: "change", old_day: "friday", time: "08:00")
      none = alarm(do: "cancel_all", day: "tomorrow")
      list = alarm(do: "list")

      for calls <- [
            [each, not_then, later, list],
            [each, none, moved],
            # "Take tomorrow's alarm away, and wake me on Wednesdays and Fridays."
            [not_then, each]
          ],
          do: assert(Call.in_order(calls, {:voice, nil}) == calls)

      # "Eight tomorrow, and not the one that is there."
      single = alarm(do: "set", time: "08:00", day: "tomorrow")
      assert Call.in_order([single, not_then], {:voice, nil}) == [not_then, single]

      # "No alarms tomorrow, only one at eight." Else the new one would be gone too.
      for calls <- [[each, none, single], [each, single, none], [single, each, none]],
          do: assert(Call.in_order(calls, {:voice, nil}) == [each, none, single])

      # It names no day, so it can be only one that was there before.
      old = alarm(do: "cancel", time: "06:00")
      assert Call.in_order([each, old], {:voice, nil}) == [old, each]
    end

    # "All of them a quarter of an hour later." In the order of Claude, only the last one would be left.
    test "success: of several alarms that change, the one goes first that has the new time of another one" do
      [seven, quarter_past, half_past] =
        for {old, new} <- [{"07:00", "07:15"}, {"07:15", "07:30"}, {"07:30", "07:45"}],
            do: alarm(do: "change", old_time: old, time: new)

      [monday, tuesday] =
        for {old, new} <- [{"monday", "tuesday"}, {"tuesday", "wednesday"}],
            do: alarm(do: "change", old_day: old, day: new)

      back = alarm(do: "change", old_time: "07:15", time: "07:00")
      not_quarter_past = alarm(do: "cancel", time: "07:15")
      nine = alarm(do: "change", old_time: "09:00", time: "10:00")
      timer = read("timer", %{"do" => "stop"}, [])

      for {calls, in_order} <- [
            {[seven, quarter_past, half_past], [half_past, quarter_past, seven]},
            {[seven, timer, not_quarter_past], [timer, not_quarter_past, seven]},
            {[monday, tuesday], [tuesday, monday]},
            {[nine, seven], [nine, seven]},
            # Each of the two has the new time of the other one.
            {[seven, back], [seven, back]}
          ],
          do: assert(Call.in_order(calls, {:voice, nil}) == in_order)
    end

    test "success: it asks nobody and comes first, but after a search a change of one asks", %{
      rooms: rooms
    } do
      set = read("alarm", %{"do" => "set", "time" => "07:00"}, [])
      list = read("alarm", %{"do" => "list"}, [])
      refute Call.off?(set, rooms)
      for person <- [{:page, nil}, {:voice, nil}], do: refute(Call.asks?(set, person))

      louder = press(["volume_up"], rooms)
      assert Call.in_order([louder, set], {:voice, nil}) == [set, louder]

      [set, list] = for call <- [set, list], do: %{call | after_search?: true}
      assert Call.asks?(set, {:page, nil})
      refute Call.asks?(list, {:page, nil})
      assert Call.in_order([set, louder, list], {:page, nil}) == [list, louder, set]
    end

    # Who does not answer the question about a lamp never hears the next one.
    test "success: of the calls that need a yes, the ones for an alarm come first, and a new one after what goes away",
         %{rooms: rooms} do
      calls = [
        press(["volume_up"], rooms),
        alarm(do: "set", time: "08:00"),
        alarm(do: "cancel_all")
      ]

      [louder, set, all] = calls = for call <- calls, do: %{call | after_search?: true}

      for person <- [{:page, nil}, {:voice, nil}],
          do: assert(Call.in_order(calls, person) == [all, set, louder])
    end
  end

  test "success: a search comes after what is done at once, and before what waits for a yes" do
    [barn] =
      for plan <- plans(%{"home/barn/box.device" => @box}),
          do: State.room(%State{linked?: true}, plan)

    search = read("search", %{"question" => "Who won?"}, [barn])
    off = press(["power_off"], [barn])
    louder = press(["volume_up"], [barn])
    assert Call.in_order([search, louder, off], {:page, nil}) == [louder, search, off]
  end

  # A type of one's own can say only what the thing can do, eg `can: power` for a pump. It goes on and off as a plug does.
  test "success: what goes on and off by itself never waits for the question about a TV of its room" do
    [den] =
      plans(%{
        "meta/types/pump.device" => "can: power",
        "home/den/pump.device" => "type: pump\nentity: switch.pump",
        "home/den/fan.device" => "type: switch\nentity: switch.fan",
        "home/den/lamp.device" => "type: light\nentity: light.lamp",
        "home/den/tv.device" => "type: samsung-tv\nentity: media_player.snug_samsung_tv"
      })

    on =
      for entity <- ~w(switch.pump switch.fan light.lamp),
          do: {entity, %{state: "on", attributes: %{}}}

    room = room(on ++ snug_reports(:samsung_tv, "on"), den)

    turn_off = fn name ->
      input = %{"room" => room.id, "device" => "home/den/" <> name, "keys" => ["power_off"]}
      read("press_keys", input, [room])
    end

    tv = turn_off.("tv")

    for name <- ["lamp", "fan", "pump"], one = turn_off.(name) do
      assert {name, Call.in_order([tv, one], {:page, room.id})} == {name, [one, tv]}
    end
  end

  describe "a call that can turn a room, a TV or a player off" do
    setup do
      [barn] =
        plans(%{
          "home/barn/box.device" => @box <> "  Good bye: Standby\nask: Record",
          "home/barn/activities/watch.activity" => "remote: box",
          "home/barn/activities/evening.activity" => "start:\n  - box: Off"
        })

      %{rooms: [State.room(%State{linked?: true}, barn)]}
    end

    # At a page, nobody knows in which room the person is. Who speaks gets the Off of a single thing in each room.
    test "success: a key asks first at a page, and by voice only when its file says so", %{
      rooms: rooms
    } do
      for {keys, at_a_page, by_voice} <- [
            {["ok"], false, false},
            {["Shuffle"], false, false},
            {["ok", "power_off"], true, false},
            {["Good bye"], true, false},
            {["record"], true, true}
          ],
          room_id <- ["home/barn", "home/loft", nil] do
        call = press(keys, rooms)

        assert {keys, Call.asks?(call, {:page, room_id}), Call.asks?(call, {:voice, room_id})} ==
                 {keys, at_a_page, by_voice}
      end
    end

    test "success: a tile asks first at a page, and by voice for another room than that of the person",
         %{rooms: rooms} do
      for {tile, asks?} <- [{"watch", false}, {"evening", true}, {"off", true}] do
        call = push(tile, rooms)

        assert {tile,
                for(room <- ["home/barn", "home/loft", nil], do: Call.asks?(call, {:page, room}))} ==
                 {tile, [asks?, asks?, asks?]}

        assert {tile,
                for(room <- ["home/barn", "home/loft", nil], do: Call.asks?(call, {:voice, room}))} ==
                 {tile, [false, asks?, asks?]}
      end
    end

    test "success: by voice, the whole house always asks first", %{rooms: [barn]} do
      call = push("off", [%{barn | house?: true}])
      assert Call.asks?(call, {:voice, "home/barn"})
    end

    # It can turn anything off, in each room.
    test "success: what comes behind the Off of the whole house waits for its answer", %{
      rooms: [barn]
    } do
      off = push("off", [%{barn | house?: true}])
      all = %{off | room: %{off.room | id: "home"}}
      ok = press(["ok"], [barn])
      assert Call.in_order([all, ok], {:voice, nil}) == [all, ok]
      assert Call.in_order([ok, all], {:voice, nil}) == [ok, all]
    end

    test "success: with a yes, nothing asks again", %{rooms: rooms} do
      for call <- [push("off", rooms), press(["power_off"], rooms), press(["record"], rooms)],
          person <- [{:page, nil}, {:voice, nil}],
          do: refute(Call.asks?(%{call | yes?: true}, person))
    end

    # So the question can say what a yes does.
    test "success: it knows how a call turns something", %{rooms: rooms} do
      for {keys, way} <- [
            {["record"], nil},
            {["Shuffle"], nil},
            {["power_on"], :on},
            {["record", "power_off"], :off},
            {["power_on", "power_off"], :off},
            {["Good bye"], :off}
          ],
          do: assert({keys, Call.way(press(keys, rooms))} == {keys, way})

      for {tile, way} <- [{"watch", nil}, {"evening", :off}, {"off", :off}],
          do: assert({tile, Call.way(push(tile, rooms))} == {tile, way})
    end

    # The question says "Turn off TV Box", and not only the name of the key.
    test "success: an own key for off is one also when its file asks before it" do
      box = @box <> "  Good bye: Standby\nask: Good bye"
      [barn] = plans(%{"home/barn/box.device" => box})
      call = press(["Good bye"], [State.room(%State{linked?: true}, barn)])

      assert Call.asks?(call, {:voice, "home/barn"})
      assert Call.way_in_question(call) == :off
    end

    # Else a person who says yes to an Off lets out a key that they have not heard of.
    test "invariant: a question says only on or off when each key of the call does that", %{
      rooms: rooms
    } do
      for {keys, way} <- [
            {["power_on"], :on},
            {["power_off"], :off},
            {["power_off", "power_off"], :off},
            {["power_off", "Good bye"], :off},
            {["record"], nil},
            {["record", "power_off"], nil},
            {["power_on", "power_off"], nil},
            {["power_off", "volume_up", "volume_up"], nil}
          ],
          do: assert({keys, Call.way_in_question(press(keys, rooms))} == {keys, way})

      for {tile, way} <- [{"watch", nil}, {"evening", :off}, {"off", :off}],
          do: assert({tile, Call.way_in_question(push(tile, rooms))} == {tile, way})
    end

    test "success: a question about a timer or an alarm has the word of what a yes ends" do
      for {tool, input, way} <- [
            {"timer", %{"do" => "stop"}, :stop},
            {"timer", %{"do" => "stop_all"}, :stop},
            {"timer", %{"do" => "pause"}, nil},
            {"alarm", %{"do" => "stop"}, :stop},
            {"alarm", %{"do" => "cancel"}, :cancel},
            {"alarm", %{"do" => "cancel_all"}, :cancel},
            {"alarm", %{"do" => "set", "time" => "07:00"}, nil}
          ],
          do: assert({input, Call.way_in_question(read(tool, input, []))} == {input, way})
    end

    test "success: only the tile Off is for the whole room", %{rooms: rooms} do
      for {tile, whole?} <- [{"watch", false}, {"evening", false}, {"off", true}],
          do: assert({tile, Call.room_off?(push(tile, rooms))} == {tile, whole?})

      refute Call.room_off?(press(["power_off"], rooms))
    end
  end

  describe "an activity with lamps, plugs and other rooms" do
    setup do
      steps = fn steps -> "start:\n" <> Enum.map_join(steps, "\n", &"  - #{&1}") end

      plans =
        plans(%{
          "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.loft_tv",
          "home/loft/lamp.device" => "type: light\nentity: light.loft",
          "home/attic/tv.device" => "type: samsung-tv\nentity: media_player.attic_tv",
          "home/attic/lamp.device" => "type: light\nentity: light.attic",
          "home/loft/activities/film.activity" => steps.(["tv: On", "lamp: Off"]),
          "home/loft/activities/party.activity" => steps.(["tv: On", "attic: Off"]),
          "home/loft/activities/evening.activity" => steps.(["lamp: On"]),
          "home/loft/activities/leave.activity" => steps.(["loft: Off", "lamp: Off"]),
          "home/loft/activities/lamp-off.activity" => "name: Off\n" <> steps.(["lamp: Off"]),
          "home/activities/good-night.activity" => steps.(["loft: Off", "attic: Off"]),
          "home/activities/dark.activity" => steps.(["loft/lights: Off"]),
          "home/activities/off.activity" => steps.(["loft/tv: Off"])
        })

      %{rooms: rooms_that_say(plans, "on")}
    end

    defp activity(id, rooms),
      do: %{act: :push} = read("push_tile", %{"tile" => id}, rooms)

    # It can wait for half a minute, until the TV is there. A new sentence ends that, and nobody hears of what waits behind it.
    test "success: a key for what runs goes behind each push and press that does not belong to it",
         %{rooms: rooms} do
      [film, loft_off, attic_off, good_night] =
        for id <- ~w(loft/film loft/off attic/off good-night),
            do: %{activity("home/" <> id, rooms) | yes?: true}

      [up, louder, lamp, attic_up] =
        for {device, key} <- [
              {"loft/tv", "up"},
              {"loft/tv", "volume_up"},
              {"loft/lamp", "power_off"},
              {"attic/tv", "up"}
            ],
            do: read("press_keys", %{"device" => "home/" <> device, "keys" => [key]}, rooms)

      look = read("look", %{}, rooms)

      for {calls, in_order} <- [
            {[film, up, louder, lamp], [film, lamp, up, louder]},
            {[film, up, attic_off], [film, attic_off, up]},
            {[louder, loft_off], [louder, loft_off]},
            {[attic_up, louder, loft_off, lamp], [attic_up, louder, loft_off, lamp]},
            {[louder, attic_up, loft_off], [louder, loft_off, attic_up]},
            {[louder, look, lamp], [louder, look, lamp]},
            {[louder, good_night], [louder, good_night]}
          ],
          person <- [{:voice, "home/loft"}, {:page, nil}],
          do: assert({calls, Call.in_order(calls, person)} == {calls, in_order})
    end

    test "success: one that turns a whole room off asks everybody, also in that room", %{
      rooms: rooms
    } do
      for {tile, asks?, names} <- [
            {"home/loft/film", false, []},
            {"home/loft/party", true, ["Attic"]},
            {"home/loft/evening", false, []},
            {"home/loft/leave", true, ["Loft"]},
            {"home/good-night", true, ["Loft", "Attic"]},
            {"home/dark", false, []}
          ],
          person <- [{:page, nil}, {:voice, nil}, {:voice, "home/loft"}, {:voice, "home/attic"}] do
        call = activity(tile, rooms)
        assert {tile, Call.asks?(call, person)} == {tile, asks?}
        assert {tile, Call.goes_off(call)} == {tile, names}
      end
    end

    # The chat puts several Offs of rooms into one question. A file can also call an activity `Off`.
    test "invariant: none of them is the Off of a room", %{rooms: rooms} do
      for tile <-
            ["home/good-night", "home/loft/leave", "home/loft/lamp-off", "home/dark", "home/off"],
          do: assert({tile, Call.room_off?(activity(tile, rooms))} == {tile, false})

      assert Call.room_off?(activity("home/loft/off", rooms))
    end

    # "Good night, but leave the lamp in the loft on."
    test "success: what comes after one that turns rooms off waits for its answer too, in each room",
         %{rooms: rooms} do
      for tile <- ["home/good-night", "home/loft/party"],
          room <- ["home/loft", "home/attic"],
          person <- [{:page, nil}, {:voice, nil}] do
        input = %{"device" => room <> "/lamp", "keys" => ["power_on"]}
        lamp = %{act: :press} = read("press_keys", input, rooms)
        calls = [activity(tile, rooms), lamp]
        assert Call.in_order(calls, person) == calls
        # What comes before it does not wait for its answer.
        assert Call.in_order(Enum.reverse(calls), person) == Enum.reverse(calls)
      end
    end
  end

  # "Turn the loft off", and Claude also turns off what stands there.
  describe "a question about a room, and what the person did not name there" do
    setup do
      things = [lamp: "light", heater: "heater", router: "switch"]

      files =
        for {name, type} <- things, into: %{} do
          entity = if type == "light", do: "light.loft", else: "switch.loft_#{name}"
          {"home/loft/#{name}.device", "type: #{type}\nentity: #{entity}"}
        end

      more = %{
        "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.loft_tv",
        "home/attic/tv.device" => "type: samsung-tv\nentity: media_player.attic_tv",
        "home/attic/pump.device" => "type: switch\nentity: switch.attic_pump",
        "home/activities/good-night.activity" => "start:\n  - loft: Off\n  - attic: Off",
        "home/activities/dark.activity" => "start:\n  - loft/lamp: Off",
        "home/loft/activities/lights-out.activity" => "start:\n  - lamp: Off",
        "home/loft/activities/warm.activity" => "start:\n  - heater: On",
        "home/anywhere/lamps.device" => "type: group\ndevices: loft/lamp",
        "home/anywhere/pumps.device" => "type: group\ndevices: attic/pump"
      }

      %{rooms: files |> Map.merge(more) |> plans() |> rooms_that_say("on")}
    end

    # In both orders of Claude, a no has to leave the room as it is.
    test "success: by voice, the question comes first, wherever Claude has put it", %{
      rooms: rooms
    } do
      [lamp, router, pump] =
        for thing <- ~w(loft/lamp loft/router attic/pump),
            do: unnamed(thing, ["power_off"], rooms)

      loft = activity("home/loft/off", rooms)

      for calls <- [
            [lamp, router, loft, pump],
            [loft, lamp, router, pump],
            [lamp, loft, router, pump]
          ],
          do: assert(Call.in_order(calls, {:voice, nil}) == [loft, lamp, router, pump])

      # A question about a plug in another room comes after it too.
      assert Call.in_order([pump, router, loft], {:voice, nil}) == [loft, pump, router]

      good_night = activity("home/good-night", rooms)
      in_order = Call.in_order([lamp, pump, good_night], {:voice, "home/loft"})
      assert in_order == [good_night, lamp, pump]
    end

    # A page has no question about the pump.
    test "success: on a page, that is the same, and a plug in another room waits for nothing", %{
      rooms: rooms
    } do
      [lamp, router, pump, lamps] =
        for thing <- ~w(loft/lamp loft/router attic/pump lamps),
            do: unnamed(thing, ["power_off"], rooms)

      loft = activity("home/loft/off", rooms)

      for calls <- [
            [lamp, router, loft, pump],
            [loft, lamp, router, pump],
            [lamp, loft, router, pump]
          ],
          do: assert(Call.in_order(calls, {:page, nil}) == [pump, loft, router, lamp])

      for calls <- [[lamps, loft], [loft, lamps]],
          person <- [{:page, nil}, {:voice, nil}],
          do: assert(Call.in_order(calls, person) == [loft, lamps])
    end

    # A person who does not answer the question has the room and its lamp off all the same.
    test "success: with no question about the room, only the plug waits", %{rooms: rooms} do
      [lamp, router] =
        for thing <- ~w(loft/lamp loft/router), do: unnamed(thing, ["power_off"], rooms)

      loft = activity("home/loft/off", rooms)
      assert Call.in_order([router, loft, lamp], {:voice, "home/loft"}) == [loft, lamp, router]
      assert Call.in_order([lamp, loft, router], {:voice, "home/loft"}) == [lamp, loft, router]
    end

    # "Turn off the loft and the lamp", or "Turn the loft off, but leave the lamp on".
    test "success: what the person has named does not wait when it stands first, and neither does what turns nothing off",
         %{rooms: rooms} do
      loft = activity("home/loft/off", rooms)
      named = %{unnamed("loft/lamp", ["power_off"], rooms) | unnamed?: false}
      on = unnamed("loft/lamp", ["power_on"], rooms)

      for call <- [named, on],
          do: assert(Call.in_order([call, loft], {:voice, nil}) == [call, loft])
    end

    # A person expects them in the order of their own words.
    test "success: the questions stay in the order of Claude", %{rooms: rooms} do
      [loft, attic] = for room <- ~w(loft attic), do: activity("home/#{room}/off", rooms)
      input = %{"device" => "home/loft/tv", "keys" => ["power_off"]}
      tv = read("press_keys", input, rooms)

      for call <- [loft, attic, tv], do: assert(Call.asks?(call, {:page, nil}))
      assert Call.in_order([loft, attic, tv], {:page, nil}) == [loft, attic, tv]
    end

    # Else the router stays off.
    test "success: an On behind such an Off stays behind it", %{rooms: rooms} do
      [off, on] = for key <- ["power_off", "power_on"], do: unnamed("loft/router", [key], rooms)
      loft = activity("home/loft/off", rooms)
      attic = activity("home/attic/off", rooms)

      for room <- [loft, attic],
          do: assert(Call.in_order([off, on, room], {:voice, nil}) == [room, off, on])
    end

    test "success: a no to the room is for all that the person did not name there", %{
      rooms: rooms
    } do
      loft = activity("home/loft/off", rooms)
      lamp = unnamed("loft/lamp", ["power_off"], rooms)

      for {call, holds_back?} <- [
            {lamp, true},
            {unnamed("loft/router", ["power_off"], rooms), true},
            {unnamed("attic/pump", ["power_off"], rooms), false},
            {unnamed("loft/lamp", ["power_on"], rooms), false},
            {%{lamp | unnamed?: false}, false},
            # From outside of the room.
            {unnamed("lamps", ["power_off"], rooms), true},
            {unnamed("pumps", ["power_off"], rooms), false},
            {pushed("dark", rooms), true},
            # Claude can also push something there, eg the same tile once more.
            {pushed("loft/lights-out", rooms), true},
            {pushed("loft/off", rooms), true},
            {pushed("loft/warm", rooms), false},
            {pushed("attic/off", rooms), false}
          ],
          do: assert({call, Call.holds_back?(loft, call)} == {call, holds_back?})

      for id <- ["good-night", "loft/lights-out"],
          do: assert({id, Call.holds_back?(activity("home/#{id}", rooms), lamp)} == {id, true})

      refute Call.holds_back?(activity("home/loft/warm", rooms), lamp)
      refute Call.holds_back?(lamp, lamp)
    end

    test "success: an activity has a name, and the Off of a whole room has none", %{rooms: rooms} do
      assert Call.names(activity("home/loft/lights-out", rooms)) == ["Lights Out"]
      assert Call.names(activity("home/loft/off", rooms)) == []
    end

    defp pushed(id, rooms), do: %{activity("home/#{id}", rooms) | unnamed?: true}

    defp unnamed(thing, keys, rooms) do
      press =
        %{act: :press} = read("press_keys", %{"device" => "home/#{thing}", "keys" => keys}, rooms)

      %{press | unnamed?: true}
    end
  end

  # A person who does not answer has their lamps off all the same.
  test "success: a lamp does not wait for a freezer in its room, and an On behind its Off does" do
    {rooms, _state} = barn_with(%{"switch.barn_freezer" => %{}})

    [ceiling, freezer, stairs, again] =
      for {device, key} <- [
            {"ceiling", "power_off"},
            {"freezer", "power_off"},
            {"stairs", "power_off"},
            {"freezer", "power_on"}
          ],
          do: press_device(device, key, rooms)

    for person <- [{:voice, "home/the-barn"}, {:voice, nil}, {:page, nil}] do
      in_order = Call.in_order([ceiling, freezer, again, stairs], person)
      assert in_order == [ceiling, stairs, freezer, again]
    end
  end

  test "success: a lamp and a group do not wait for the TV in their room either, and each key of the TV does" do
    files = %{
      "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.loft_tv",
      "home/loft/lamp.device" => "type: light\nentity: light.loft_lamp",
      "home/loft/pump.device" => "type: switch\nentity: switch.loft_pump",
      "home/loft/evening.device" => "type: group\ndevices: lamp, pump",
      "home/loft/freezer.device" => "type: switch\nentity: switch.loft_freezer\nask: Off"
    }

    rooms = files |> plans() |> rooms_that_say("on")

    [tv, lamp, evening, freezer, louder] =
      for {device, key} <- [
            {"tv", "power_off"},
            {"lamp", "power_on"},
            {"evening", "power_on"},
            {"freezer", "power_off"},
            {"tv", "volume_up"}
          ] do
        read("press_keys", %{"device" => "home/loft/#{device}", "keys" => [key]}, rooms)
      end

    assert Call.in_order([tv, louder, lamp], {:page, nil}) == [lamp, tv, louder]
    assert Call.in_order([tv, louder, evening], {:page, nil}) == [evening, tv, louder]

    # And what plays in a room has nothing to do with its freezer.
    off = activity("home/loft/off", rooms)
    assert Call.in_order([freezer, off], {:voice, "home/loft"}) == [off, freezer]
    assert Call.in_order([off, lamp], {:page, nil}) == [off, lamp]
  end

  describe "why nothing went out" do
    setup do
      [barn] =
        plans(%{
          "home/barn/tv.device" => "type: samsung-tv\nentity: media_player.barn_tv",
          "home/barn/player.device" => "type: player\nentity: media_player.barn_player"
        })

      cannot = %{state: "off", attributes: %{"supported_features" => 256}}
      [room] = rooms_that_say([barn], cannot)
      %{barn: barn, room: room}
    end

    test "failure: the tile and the device name what Home Assistant cannot turn on", %{
      room: room
    } do
      watch = read("push_tile", %{"tile" => "home/barn/watch-player"}, [room])
      assert Call.why_not(watch, :no_answer, [room]) == {:cannot_turn_on, ["Player", "TV"]}
      assert Call.why_not(on(room, ["power_on"]), :no_answer, [room]) == {:cannot_turn_on, ["TV"]}
    end

    test "invariant: a name that a file hides has a mark, because Claude never gets it", %{
      room: room
    } do
      watch = read("push_tile", %{"tile" => "home/barn/watch-player"}, [room])
      hidden = %{room | tiles: for(tile <- room.tiles, do: %{tile | hidden: ["TV"]})}

      assert Call.why_not(watch, :no_answer, [hidden]) ==
               {:cannot_turn_on, ["Player", {:hidden, "TV"}]}
    end

    test "invariant: a TV that is away only does not answer", %{barn: barn} do
      [away] = rooms_that_say([barn], %{state: "unavailable", attributes: %{}})
      assert Call.why_not(on(away, ["power_on"]), :no_answer, [away]) == :no_answer
    end

    # The reason of these is another one, eg that it is off.
    test "failure: a key that does not turn it on has no such reason", %{room: room} do
      assert Call.why_not(on(room, ["volume_up"]), :no_answer, [room]) == :no_answer
    end

    test "failure: each other word of the house stays, and so does the one for what is gone", %{
      room: room
    } do
      on = on(room, ["power_on"])

      for reason <- [:asks, :changing, :no_such_key, :unknown_room],
          do: assert(Call.why_not(on, reason, [room]) == reason)

      assert Call.why_not(on, :no_answer, []) == :no_answer
    end

    # Else the person waits for half a minute, and hears nothing.
    test "invariant: nobody waits for a key that cannot come", %{room: room} do
      on = on(room, ["power_on"])
      music = %Remote{id: "home/barn/music", name: "Music", state: :on, has: [], keys: []}
      tile = %Tile{id: "home/barn/music", name: "Music", state: :on}
      now = [%{room | remote: music, tiles: [tile | room.tiles]}]
      assert Call.comes?(on, :no_answer, now)
      refute Call.comes?(on, Call.why_not(on, :no_answer, now), now)
    end

    defp on(room, keys),
      do: read("press_keys", %{"device" => "home/barn/tv", "keys" => keys}, [room])
  end

  describe "the keys of a call in its room" do
    setup do
      film = %{id: "home/den/film", answering?: true}
      den = %{id: "home/den", answering?: true, remote: film, tiles: [film], volume: %{level: 30}}
      %{den: den, up: %Call{id: "call", act: :press, room: den, keys: [:up]}}
    end

    test "success: one that does not work yet still comes when what starts there answers",
         context do
      %{den: den, up: up} = context
      away = %{den.remote | answering?: false}

      for {why, now, comes?} <- [
            {:changing, [den], true},
            {:changing, [], true},
            {:no_answer, [den], true},
            {:no_answer, [%{den | answering?: false}], false},
            {:no_answer, [%{den | remote: nil}], false},
            {:no_answer, [%{den | tiles: [away]}], false},
            {:no_answer, [], false},
            {:nothing_runs, [den], false}
          ],
          do: assert({why, now, Call.comes?(up, why, now)} == {why, now, comes?})
    end

    test "success: a TV can still start, and a light that does not answer cannot", context do
      %{den: den, up: up} = context
      of = &%{up | device: %{state: &1}}
      assert Call.comes?(of.(nil), :no_answer, [den])
      refute Call.comes?(of.(:no_answer), :no_answer, [den])
    end

    test "success: the level counts only for the keys of the sound", %{den: den, up: up} do
      louder = %{up | keys: [:up, :volume_up]}
      silent = %{den | volume: nil}
      assert {Call.level(up, [den]), Call.level(louder, [den])} == {nil, 30}
      assert {Call.level(louder, [silent]), Call.level(louder, [])} == {:unknown, :unknown}
    end
  end

  describe "a light, a plug and a group" do
    # A push on their tiles asks nobody either. A file can say something else, eg for a freezer.
    test "success: they go off with no question, unless their file says so" do
      {rooms, _state} =
        barn_with(%{"switch.barn_freezer" => %{}, "switch.barn_coffee_machine" => %{}})

      for {device, key, answer} <- [
            {"ceiling", "power_off", false},
            {"coffee-machine", "power_off", false},
            {"evening", "power_off", false},
            {"lights", "power_off", false},
            {"freezer", "power_on", false},
            {"freezer", "power_off", true}
          ],
          person <- [{:page, nil}, {:voice, nil}, {:voice, "home/the-barn"}] do
        call = press_device(device, key, rooms)
        assert {device, key, call.act, Call.asks?(call, person)} == {device, key, :press, answer}
      end
    end

    # "Turn everything off." Such a plug can have a router or an aquarium in it, and a person who never thought of it hears its name first.
    test "success: by voice, a plug asks first when the person did not name it and its file does not say what is in it" do
      on = ~w(light.barn_ceiling switch.barn_christmas_tree switch.barn_coffee_machine)
      {rooms, _state} = barn_with(Map.new(on, &{&1, %{}}))

      for {device, key, asks?} <- [
            {"coffee-machine", "power_off", true},
            {"coffee-machine", ["power_on", "power_off"], true},
            # The coffee machine goes off with it.
            {"evening", "power_off", true},
            {"evening", "power", true},
            {"evening", "brightness_up", false},
            {"coffee-machine", "power_on", false},
            {"christmas-tree", "power_off", false},
            {"ceiling", "power_off", false},
            {"lights", "power_off", false}
          ] do
        call = %{press_device(device, key, rooms) | unnamed?: true}

        asks =
          for here <- ["home/the-barn", "home/loft", nil], do: Call.asks?(call, {:voice, here})

        assert {device, key, asks} == {device, key, [asks?, asks?, asks?]}
        refute Call.asks?(%{call | unnamed?: false}, {:voice, nil})
        refute Call.asks?(%{call | yes?: true}, {:voice, nil})
        refute Call.asks?(call, {:page, nil})
      end
    end

    # Else the lamp goes off with its group, after it went on.
    test "success: an On of a lamp stays behind the question about a group with that lamp" do
      on = ~w(light.barn_ceiling light.barn_reading_lamp switch.barn_coffee_machine)
      {rooms, _state} = barn_with(Map.new(on, &{&1, %{}}))

      [evening, lamp, ceiling] =
        for {device, key} <- [
              {"evening", "power_off"},
              {"reading-lamp", "power_on"},
              {"ceiling", "power_off"}
            ],
            do: %{press_device(device, key, rooms) | unnamed?: true}

      assert Call.in_order([evening, lamp, ceiling], {:voice, nil}) == [ceiling, evening, lamp]
    end

    test "success: nobody has to answer for one that is off already" do
      {rooms, _state} = barn_with(%{"light.barn_reading_lamp" => %{}})

      for device <- ["coffee-machine", "evening"] do
        call = %{press_device(device, "power_off", rooms) | unnamed?: true}
        assert {device, Call.asks?(call, {:voice, nil})} == {device, false}
      end
    end

    test "failure: a switch that nobody has named has no key" do
      {rooms, _state} = barn_with(%{})
      assert %{act: :wrong, why: why} = press_device("gate", "power_on", rooms)
      assert why == "Gate has no keys yet, because nobody has said what it switches."
    end

    test "success: the one key for on and off turns on what is off" do
      {rooms, _state} = barn_with(%{"light.barn_ceiling" => %{}})
      assert "ceiling" |> press_device("power", rooms) |> Call.way() == :off
      assert "reading-lamp" |> press_device("power", rooms) |> Call.way() == :on
    end

    # A TV can say that it is off. While it does not, that key counts as an Off.
    test "success: the one key of a TV turns it on while it says that it is off" do
      tv =
        "type: tv\nhub: remote.barn\nhub name: TV\nentity: media_player.tv\nwithout: On, Off"

      [barn] = plans(%{"home/barn/box.device" => tv})

      for {says, way} <- [{"off", :on}, {"on", :off}] do
        tv = {"media_player.tv", %{state: says, attributes: %{}}}
        room = room([{"remote.barn", hub_report("PowerOff")}, tv], barn)
        assert {says, ["power"] |> press([room]) |> Call.way_in_question()} == {says, way}
      end
    end

    test "success: it knows which of them is off now, and not only at the time of the call" do
      {off, state} = barn_with(%{})

      [ceiling, stairs] =
        for device <- ["ceiling", "stairs"], do: press_device(device, "power_on", off)

      assert {Call.off?(ceiling, off), Call.off?(stairs, off)} == {true, true}

      on = switched("light.barn_ceiling", "on", %{"brightness" => 128})
      {_actions, state} = State.hear(state, "light.barn_ceiling", on)
      now = rooms(state)
      assert {Call.off?(ceiling, now), Call.off?(stairs, now)} == {false, true}
      assert %{state: :on, levels: %{brightness: 50}} = Call.device_now(ceiling, now)
    end

    test "failure: of one that a person has taken away, nobody knows it" do
      {rooms, _state} = barn_with(%{})
      ceiling = press_device("ceiling", "power_on", rooms)
      assert Call.device_now(ceiling, []) == nil
      refute Call.off?(ceiling, [])
    end
  end

  # The ones of these keys that need a yes after Claude has read words of others.
  defp after_words_of_others(keys, input, room) do
    for key <- keys,
        input = Map.merge(input, %{"room" => room.id, "keys" => [key]}),
        %{act: :press} = call = read("press_keys", input, [room]),
        Call.asks?(%{call | after_reading?: true}, {:page, room.id}),
        do: key
  end

  # A room of which Home Assistant has said this.
  defp room(reports, plan), do: reports |> house_that_heard() |> State.room(plan)

  # The Barn, with these things on.
  defp barn_with(on) do
    state = on |> barn_reports() |> house_that_heard()
    {rooms(state), state}
  end

  defp rooms(state), do: for(plan <- barn(), do: State.room(state, plan))

  defp press_device(device, key_or_keys, rooms) do
    keys = List.wrap(key_or_keys)
    input = %{"room" => "home/the-barn", "device" => "home/the-barn/#{device}", "keys" => keys}
    read("press_keys", input, rooms)
  end

  defp push(tile, rooms),
    do: read("push_tile", %{"room" => "home/barn", "tile" => "home/barn/#{tile}"}, rooms)

  defp look(input, rooms), do: read("look", input, rooms)
  defp many(number), do: for(thing <- 1..number, do: "thing #{thing}")

  defp press(keys, rooms) do
    input = %{"room" => "home/barn", "device" => "home/barn/box", "keys" => keys}
    read("press_keys", input, rooms)
  end
end
