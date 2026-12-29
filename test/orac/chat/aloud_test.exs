defmodule Orac.Chat.AloudTest do
  use Orac.HouseCase, async: true

  import Orac.TestCalls, only: [list_change: 1, read: 3]

  alias Orac.Chat.{Aloud, Call, Words}

  @living "home/living-room"
  @kitchen "home/kitchen"
  @loft "home/loft"

  # Each of three rooms has a ceiling light and a television. The other names are there once.
  @files %{
    "home/living-room/ceiling.device" => "type: light\nentity: light.living_ceiling",
    "home/living-room/reading-lamp.device" => "type: light\nentity: light.living_lamp",
    "home/living-room/samsung-tv.device" => "type: samsung-tv\nentity: media_player.living_tv",
    "home/living-room/apple-tv.device" => "type: apple-tv\nentity: media_player.living_apple",
    "home/living-room/activities/goodnight.activity" => "start:\n  - samsung-tv: Off",
    "home/kitchen/ceiling.device" => "type: light\nentity: light.kitchen_ceiling",
    "home/kitchen/worktop.device" => "type: light\nentity: light.kitchen_worktop",
    "home/kitchen/samsung-tv.device" => "type: samsung-tv\nentity: media_player.kitchen_tv",
    "home/kitchen/apple-tv.device" => "type: apple-tv\nentity: media_player.kitchen_apple",
    "home/loft/ceiling.device" => "type: light\nentity: light.loft_ceiling",
    "home/loft/desk-lamp.device" => "type: light\nentity: light.loft_desk",
    "home/loft/samsung-tv.device" => "type: samsung-tv\nentity: media_player.loft_tv",
    "home/loft/apple-tv.device" => "type: apple-tv\nentity: media_player.loft_apple",
    "home/loft/blanket.device" => "type: blanket\nentity: switch.loft_blanket",
    "home/stairs/stairs-light.device" => "type: light\nentity: light.stairs",
    "home/garage/projector.device" =>
      "type: tv\nhub: remote.garage\nhub name: Projector\nwithout: On, Off",
    "home/activities/good-night.activity" =>
      "start:\n  - living-room: Off\n  - kitchen: Off\n  - stairs/stairs-light: Off"
  }

  @done {:pressed, %{taken: 1, of: 1, end: :all, level: nil}}

  setup do
    %{rooms: rooms()}
  end

  describe "the question before a call" do
    test "success: it names the thing and its room, and the line says whether the thing is on" do
      for {on, on?} <- [{%{"light.living_lamp" => %{}}, true}, {%{}, false}] do
        rooms = rooms(on)
        line = rooms |> press(@living <> "/reading-lamp", ["power_off"]) |> ask(rooms)
        assert %{kind: :ask, room: "Living Room", device: "Reading Lamp", on?: ^on?} = line
        assert Words.question(line) == "Turn off Reading Lamp in Living Room?"
      end
    end

    test "success: for a whole room, it has only the name of the room", %{rooms: rooms} do
      assert %{device: nil} = line = rooms |> push(@living <> "/off") |> ask(rooms)
      assert Words.question(line) == "Turn off Living Room?"
    end

    # "Good Night" alone would not say what goes off.
    test "success: for an activity that turns rooms off, it has the names of all of them", %{
      rooms: rooms
    } do
      assert %{device: nil} = line = rooms |> push("home/good-night") |> ask(rooms)
      assert Words.question(line) == "Turn off Living Room and Kitchen?"
    end

    defp ask(call, rooms), do: Words.ask(call, rooms, ~N[2026-02-03 20:00:00])
  end

  describe "what went on or off" do
    test "success: it has the name of the page", %{rooms: rooms} do
      lamp = @living <> "/reading-lamp"
      assert says([on(rooms, lamp)], rooms) == ["Reading Lamp on."]
      assert says([off(rooms, lamp)], rooms) == ["Reading Lamp off."]
    end

    test "success: things of which the same is true share a sentence", %{rooms: rooms} do
      did = [
        off(rooms, @living <> "/ceiling"),
        on(rooms, "home/stairs/stairs-light"),
        off(rooms, @living <> "/reading-lamp")
      ]

      assert says(did, rooms) == ["Ceiling and Reading Lamp off.", "Stairs Light on."]
    end

    test "success: one name in several rooms comes once, with each room", %{rooms: rooms} do
      did = for room <- [@living, @kitchen, @loft], do: off(rooms, room <> "/lights")
      assert says(did, rooms) == ["Lights off in Living Room, Kitchen, and Loft."]

      # The living room is that of the person. Alone, it needs no name.
      assert says(Enum.take(did, 1), rooms) == ["Lights off."]
    end

    test "success: a thing of another room has the room only when another one has its name too",
         %{
           rooms: rooms
         } do
      assert says([off(rooms, @kitchen <> "/ceiling")], rooms) == ["Ceiling off in Kitchen."]
      assert says([off(rooms, @kitchen <> "/worktop")], rooms) == ["Worktop off."]
    end

    test "success: on a phone, nobody knows the room of the person", %{rooms: rooms} do
      ceiling = off(rooms, @living <> "/ceiling")
      assert says([ceiling], rooms, nil) == ["Ceiling off in Living Room."]
      assert says([off(rooms, @living <> "/reading-lamp")], rooms, nil) == ["Reading Lamp off."]
    end

    test "success: a group says it for all that is in it, and for nothing else", %{rooms: rooms} do
      [ceiling, lamp, lights] =
        for thing <- ["ceiling", "reading-lamp", "lights"],
            do: off(rooms, @living <> "/" <> thing)

      assert says([ceiling, lamp, lights], rooms) == ["Lights off."]

      # The lamp went on again after that.
      on = on(rooms, @living <> "/reading-lamp")
      assert says([lights, on], rooms) == ["Lights off.", "Reading Lamp on."]
    end

    test "success: what goes off by itself has the time, unless that is a day away", %{
      rooms: rooms
    } do
      blanket = @loft <> "/blanket"
      soon = change(rooms, blanket, off_at: ~N[2026-02-03 22:15:00])
      assert says([on(rooms, blanket)], soon) == ["Blanket on, until 22:15."]
      assert says([off(rooms, blanket)], soon) == ["Blanket off."]

      later = change(rooms, blanket, off_at: ~N[2026-02-05 22:15:00])
      assert says([on(rooms, blanket)], later) == ["Blanket on."]
    end

    test "success: with the one key for on and off, a light says which it was", %{rooms: rooms} do
      lamp = @living <> "/reading-lamp"
      on = rooms(%{"light.living_lamp" => %{}})
      assert says([{press(rooms, lamp, ["power"]), @done}], on) == ["Reading Lamp on."]
      assert says([{press(on, lamp, ["power"]), @done}], rooms) == ["Reading Lamp off."]

      # Nobody knows it of a television.
      assert says([{press(rooms, "home/garage/projector", ["power"]), @done}], rooms) == []
    end
  end

  describe "an activity and a room" do
    test "success: an activity is starting, or it is on already", %{rooms: rooms} do
      watch = push(rooms, @living <> "/watch-apple-tv")
      assert says([{watch, {:pushed, :changing}}], rooms) == ["Watch Apple TV is starting."]
      assert says([{watch, {:pushed, :on}}], rooms) == ["Watch Apple TV is on."]
    end

    # Who speaks to a phone does not see where it starts.
    test "success: while nobody knows where the person is, it says its room", %{rooms: rooms} do
      goodnight = push(rooms, @living <> "/goodnight")

      for {state, says} <- [{:changing, "is starting"}, {:on, "is on"}] do
        assert says([{goodnight, {:pushed, state}}], rooms, nil) ==
                 ["Goodnight #{says} in Living Room."]
      end

      # The whole house is no room.
      good_night = push(rooms, "home/good-night")
      assert says([{good_night, {:pushed, :changing}}], rooms, nil) == ["Good Night is starting."]
    end

    test "success: the tile Off is the whole room, also when it was off", %{rooms: rooms} do
      [living, kitchen] = for room <- [@living, @kitchen], do: push(rooms, room <> "/off")
      assert says([{living, {:pushed, :changing}}], rooms) == ["Living Room off."]

      assert says([{living, {:pushed, :changing}}, {kitchen, {:pushed, :on}}], rooms) ==
               ["Living Room and Kitchen off."]
    end

    # It can leave the rest of the room on.
    test "success: an activity that only turns things off is an activity", %{rooms: rooms} do
      goodnight = push(rooms, @living <> "/goodnight")
      assert says([{goodnight, {:pushed, :changing}}], rooms) == ["Goodnight is starting."]
      good_night = push(rooms, "home/good-night")
      assert says([{good_night, {:pushed, :changing}}], rooms) == ["Good Night is starting."]
      assert says([{good_night, {:pushed, :on}}], rooms) == ["Good Night is on."]
    end
  end

  describe "what did not work" do
    test "failure: a light, a plug or a room gives no answer", %{rooms: rooms} do
      [ceiling, lamp] =
        for thing <- ["ceiling", "reading-lamp"],
            do: press(rooms, @living <> "/" <> thing, ["power_on"])

      away = {:pressed, %{taken: 0, of: 1, end: {:refused, :no_answer}, level: nil}}
      assert says([{lamp, away}], rooms) == ["No answer from Reading Lamp."]

      silent = {:pressed, %{taken: 0, of: 1, end: :silence, level: nil}}

      assert says([{ceiling, silent}, {lamp, away}], rooms) ==
               ["No answer from Ceiling and Reading Lamp."]

      loft = {push(rooms, @loft <> "/off"), {:refused, :no_answer}}
      assert says([loft], rooms) == ["No answer from Loft."]
    end

    test "failure: a TV that Home Assistant cannot turn on has one sentence of its own", %{
      rooms: rooms
    } do
      why = {:refused, {:cannot_turn_on, ["Samsung TV"]}}
      pressed = {:pressed, %{taken: 0, of: 1, end: why, level: nil}}
      watch = {push(rooms, @living <> "/watch-apple-tv"), why}
      on = {press(rooms, @living <> "/samsung-tv", ["power_on"]), pressed}

      for did <- [[watch], [on], [watch, on]],
          do: assert(says(did, rooms) == ["Home Assistant cannot turn on Samsung TV."])

      # The person is in the living room, and that one has a TV with this name too.
      kitchen = {press(rooms, @kitchen <> "/samsung-tv", ["power_on"]), pressed}
      assert says([kitchen], rooms) == ["Home Assistant cannot turn on Samsung TV in Kitchen."]
    end

    # The push went out, or the native app has sent it. Then only the tile says why.
    test "failure: so it is for a tile that says so, and a person hears the name also when a file hides it",
         %{rooms: rooms} do
      id = @living <> "/watch-apple-tv"
      watch = push(rooms, id)

      for hidden <- [[], ["Samsung TV"]], state <- [:off, :failed] do
        now = change(rooms, id, cannot_turn_on: ["Apple TV", "Samsung TV"], hidden: hidden)

        assert says([{watch, {:pushed, state}}], now) ==
                 ["Home Assistant cannot turn on Apple TV and Samsung TV."]
      end
    end

    # The rest of it can be done, or still be on its way.
    test "failure: an activity names what does not answer in it, and not its own place", %{
      rooms: rooms
    } do
      good_night = push(rooms, "home/good-night")

      for {silent, says} <- [
            {["Kitchen"], "No answer from Kitchen."},
            {["Living Room", "Stairs Light"], "No answer from Living Room and Stairs Light."}
          ],
          outcome <- [{:pushed, :off}, {:refused, :no_answer}] do
        now = change(rooms, "home/good-night", silent: silent)
        assert says([{good_night, outcome}], now) == [says]
        assert says([{good_night, {:pushed, :changing}}], now) == ["Good Night is starting."]
      end
    end

    test "failure: a television, a player or a speaker does not take a key", %{rooms: rooms} do
      tv = press(rooms, @living <> "/samsung-tv", ["volume_up"])
      assert says([{tv, not_taken("Samsung TV")}], rooms) == ["Samsung TV did not take that."]

      kitchen = press(rooms, @kitchen <> "/samsung-tv", ["power_off"])

      assert says([{kitchen, not_taken("Samsung TV")}], rooms) ==
               ["Samsung TV in Kitchen did not take that."]
    end

    # Its key went to what runs in the room.
    test "failure: so does one that the person did not name", %{rooms: rooms} do
      key = %{press(rooms, @living <> "/samsung-tv", ["volume_up"]) | device: nil}
      assert says([{key, not_taken("Speaker")}], rooms) == ["Speaker did not take that."]
      assert says([{key, not_taken(nil)}], rooms) == ["Living Room did not take that."]
    end

    test "failure: a person hears its name also when a file hides it", %{rooms: rooms} do
      key = %{press(rooms, @living <> "/samsung-tv", ["volume_up"]) | device: nil}
      lights = press(rooms, @living <> "/lights", ["power_on"])

      for {call, name} <- [{key, "Speaker"}, {lights, "Ceiling"}] do
        said = says([{call, not_taken(name)}], rooms)
        assert says([{call, not_taken({:hidden, name})}], rooms) == said
      end
    end

    test "failure: of a group, a person hears only the part that did not work", %{rooms: rooms} do
      lights = press(rooms, @living <> "/lights", ["power_on"])
      assert says([{lights, not_taken("Ceiling")}], rooms) == ["No answer from Ceiling."]
    end

    test "failure: a light can take the push and not go on", %{rooms: rooms} do
      ceiling = @living <> "/ceiling"

      for state <- [:failed, :no_answer] do
        now = change(rooms, ceiling, state: state)
        assert says([on(rooms, ceiling)], now) == ["No answer from Ceiling."]
      end
    end

    test "failure: one that has not said so by now can still do it", %{rooms: rooms} do
      ceiling = @living <> "/ceiling"
      now = change(rooms, ceiling, state: :changing)

      for key <- ["power_on", "power_off", "power"],
          do:
            assert(
              says([{press(rooms, ceiling, [key]), @done}], now) ==
                ["No answer from Ceiling yet."]
            )
    end

    test "success: what worked has its own sentence", %{rooms: rooms} do
      lamp = press(rooms, @living <> "/reading-lamp", ["power_off"])
      did = [off(rooms, @living <> "/ceiling"), {lamp, not_taken("Reading Lamp")}]
      assert says(did, rooms) == ["Ceiling off.", "No answer from Reading Lamp."]
    end
  end

  describe "the shopping list" do
    test "success: it says what came on the list, and what went off it", %{rooms: rooms} do
      for {changes, sentences} <- [
            {[added: ["milk", "6 eggs"]], ["Added milk and 6 eggs to the list."]},
            {[taken_off: ["Bread"]], ["Took Bread off the list."]},
            {[added: ["tea"], there: ["milk"]],
             ["Added tea to the list.", "On the list already: milk."]},
            {[failed: ["tea"]], ["The list did not take tea."]},
            {[added: ~w(a b c d e)], ["Added a, b, c, d, and e to the list."]},
            {[added: ~w(a b c d e f)], ["Added 6 things to the list."]}
          ] do
        assert {changes, says([list(changes)], rooms)} == {changes, sentences}
        assert Aloud.knows?(elem(list(changes), 1))
      end
    end

    test "success: several calls share a sentence, and it comes after what went on or off", %{
      rooms: rooms
    } do
      did = [list(taken_off: ["Milk"]), on(rooms, @living <> "/ceiling")]
      shining = change(rooms, @living <> "/ceiling", state: :on)

      assert says(did ++ [list(taken_off: ["6 eggs"])], shining) ==
               ["Ceiling on.", "Took Milk and 6 eggs off the list."]
    end

    test "failure: when nobody knows what came of several changes, it says so once", %{
      rooms: rooms
    } do
      {call, _outcome} = list([])
      not_known = {call, {:list, {:error, :perhaps_not_changed}}}

      assert says([list(added: ["milk"]), not_known, not_known], rooms) ==
               ["Added milk to the list.", "The shopping list may not have changed."]
    end

    # The person said it in other words, or it is not there. Only Claude can tell.
    test "failure: with a name that is not on the list, Claude goes on", %{rooms: rooms} do
      list = list(taken_off: ["Milk"], not_there: ["eggs"], still_on: ["6 eggs"])
      refute Aloud.knows?(elem(list, 1))
      assert says([list], rooms) == ["Took Milk off the list."]
    end
  end

  describe "a timer" do
    @pasta %{
      name: "Pasta",
      called: "Pasta",
      length: 480,
      left: 95,
      runs?: true,
      device: "puck"
    }

    test "success: it says what became of the timers at the end", %{rooms: rooms} do
      shining = change(rooms, @living <> "/ceiling", state: :on)
      did = [timer({:started, @pasta, :rings, []}), on(rooms, @living <> "/ceiling")]

      assert says(did ++ [timer(:none)], shining) ==
               ["Ceiling on.", "Pasta timer set for eight minutes.", "No timer is running."]
    end

    # The question comes after the words of Claude too.
    test "success: the question which one it is stands alone", %{rooms: rooms} do
      did = [timer({:which, [@pasta, %{@pasta | called: "Rice"}]}), timer(:none)]
      assert says(did, rooms) == ["No timer is running."]
      assert Aloud.questions(did) == ["Which one: the Pasta timer, or the Rice timer?"]
      assert Aloud.questions([timer({:left, [@pasta]})]) == []
    end

    test "success: it comes behind all else that a person hears, and only a question of the app comes behind it" do
      which = [timer({:which, [@pasta, %{@pasta | called: "Rice"}]})]
      question = "Which one: the Pasta timer, or the Rice timer?"
      hears = &Aloud.answer(&1, ["Lamp on."], Map.merge(%{text: "It is dry.", did: []}, &2))

      # It is open from the sentence before (`heard`), or from this one (`did`).
      for turn <- [%{heard: which}, %{heard: [], did: which}],
          do:
            assert(
              hears.({:says, "It is late."}, turn) ==
                {:asks, "Lamp on. It is dry. It is late. " <> question}
            )

      assert hears.({:asks, "Turn off the loft?"}, %{heard: which, did: which}) ==
               {:asks, "Lamp on. It is dry. " <> question <> " Turn off the loft?"}

      assert hears.({:says, ""}, %{heard: []}) == {:says, "Lamp on. It is dry."}
    end

    test "failure: with a name that no timer has, Claude goes on", %{rooms: rooms} do
      not_there = timer({:not_there, [@pasta]})
      refute Aloud.knows?(elem(not_there, 1))
      assert says([not_there], rooms) == []

      for result <- [:none, {:which, [@pasta]}, {:error, :cannot}, {:left, [@pasta]}],
          do: assert(Aloud.knows?({:timer, result}))
    end
  end

  describe "an alarm" do
    @seven %{
      rings: ~N[2026-02-04 07:00:00],
      days: 1,
      early?: false,
      each: [],
      except: [],
      room: "Loft",
      here?: true
    }

    test "success: it says what became of the alarms, after the timers", %{rooms: rooms} do
      did = [alarm({:set, @seven, []}), timer(:none), alarm({:snoozed, 540, nil, []})]

      assert says(did, rooms) == [
               "No timer is running.",
               "Alarm set for seven tomorrow morning.",
               "It rings again in nine minutes."
             ]
    end

    test "success: a question stands alone, at the end", %{rooms: rooms} do
      eight = %{@seven | rings: ~N[2026-02-04 08:00:00]}

      for {result, question} <- [
            {{:which, [@seven, eight]},
             "Which one: seven tomorrow morning, or eight tomorrow morning?"},
            {{:which_room, ["Loft", "Attic"]}, "Which room: Loft, or Attic?"},
            {{:which_days, %{@seven | each: [1, 2, 3, 4, 5]}},
             "The alarm for seven in the morning: only tomorrow, or each weekday?"},
            {{:only_these_days, %{@seven | each: [1, 2, 3, 4, 5]}, [6]},
             "The alarm for seven in the morning: only each Saturday, or each weekday too?"},
            {{:for_good, [%{@seven | each: [1, 2, 3, 4, 5]}]},
             "The alarm for seven in the morning: only for a while, or for good?"}
          ] do
        assert says([alarm(result), alarm(:none)], rooms) == ["No alarm is set."]
        assert Aloud.questions([alarm(result), alarm(:none)]) == [question]
        assert Aloud.knows?({:alarm, result})
      end
    end

    test "failure: when none goes by their words, Claude goes on", %{rooms: rooms} do
      not_there = alarm({:not_there, [@seven]})
      refute Aloud.knows?(elem(not_there, 1))
      assert says([not_there], rooms) == []
    end
  end

  describe "after a no" do
    test "success: it says once what stays as it is", %{rooms: rooms} do
      offs = for room <- [@kitchen, @loft], do: {push(rooms, room <> "/off"), :said_no}
      lamp = off(rooms, @living <> "/reading-lamp")

      # The app knows of a television that it is off.
      assert says(offs, rooms) == ["Not turned off."]

      on = rooms(%{"media_player.kitchen_tv" => %{}})
      assert says(offs, on) == ["Left on."]
      assert says([lamp | offs], on) == ["Left on.", "Reading Lamp off."]
    end

    test "success: nothing else is on or off by that", %{rooms: rooms} do
      play = press(rooms, @living <> "/apple-tv", ["play"])
      assert says([{play, :said_no}], rooms) == ["Not done."]
    end
  end

  # The person hears it, or sees it.
  test "success: after a key for the sound, a level or a pause, it says nothing", %{rooms: rooms} do
    for {device, key} <- [
          {"samsung-tv", "volume_up"},
          {"samsung-tv", "channel_up"},
          {"apple-tv", "pause"},
          {"apple-tv", "ok"},
          {"ceiling", "brightness_up"}
        ],
        do: assert(says([{press(rooms, @living <> "/" <> device, [key]), @done}], rooms) == [])
  end

  test "invariant: what Orac cannot say goes to Claude, and it says nothing about that", %{
    rooms: rooms
  } do
    call = press(rooms, @living <> "/ceiling", ["power_on"])

    for outcome <- [
          {:rooms, rooms},
          {:room, hd(rooms)},
          {:list, {:ok, ["Milk"]}},
          {:list, {:error, :none}},
          {:wrong, "There is no tile."},
          {:limit, :all, 30},
          {:refused, :changing},
          {:pressed, %{taken: 0, of: 1, end: {:refused, :no_such_key}, level: nil}}
        ],
        do: assert({Aloud.knows?(outcome), says([{call, outcome}], rooms)} == {false, []})
  end

  test "success: Orac can say itself what came of all other calls" do
    for outcome <- [
          @done,
          {:pushed, :changing},
          {:refused, :no_answer},
          {:refused, {:cannot_turn_on, ["Samsung TV"]}},
          {:pressed, %{taken: 0, of: 1, end: {:refused, {:cannot_turn_on, ["TV"]}}, level: nil}},
          {:list, {:error, :perhaps_not_changed}},
          not_taken("Ceiling"),
          :said_no,
          :no_answer
        ],
        do: assert({outcome, Aloud.knows?(outcome)} == {outcome, true})
  end

  test "success: it waits for the word of what goes on or off, and for nothing else", %{
    rooms: rooms
  } do
    ceiling = @living <> "/ceiling"
    changing = change(rooms, ceiling, state: :changing)

    for {keys, outcome, now, waits?} <- [
          {["power_on"], @done, changing, true},
          {["power_off"], @done, changing, true},
          {["power"], @done, changing, true},
          {["power_on"], @done, rooms, false},
          {["brightness_up"], @done, changing, false},
          {["power_on"], not_taken("Ceiling"), changing, false}
        ] do
      did = [{press(rooms, ceiling, keys), outcome}]
      assert {keys, outcome, Aloud.waits?(did, now)} == {keys, outcome, waits?}
    end
  end

  # A change of the shopping list, and what became of it.
  defp list(changes) do
    call = %Call{id: "call_1", act: :list, add: ["it does not count here"]}
    {call, {:listed, list_change(changes)}}
  end

  # A call for a timer, and what became of it.
  defp timer(result), do: {%Call{id: "call_1", act: :timer}, {:timer, result}}

  defp alarm(result), do: {%Call{id: "call_1", act: :alarm}, {:alarm, result}}

  # What Orac says to a person in the living room, or in another place.
  defp says(did, rooms, here \\ @living),
    do: Aloud.sentences(did, rooms, here, ~N[2026-02-03 20:45:00])

  defp on(rooms, device), do: {press(rooms, device, ["power_on"]), @done}
  defp off(rooms, device), do: {press(rooms, device, ["power_off"]), @done}

  defp not_taken(name),
    do: {:pressed, %{taken: 0, of: 1, end: {:not_taken, name}, level: nil}}

  defp press(rooms, device, keys) do
    input = %{"room" => Path.dirname(device), "device" => device, "keys" => keys}
    %{act: :press} = read("press_keys", input, rooms)
  end

  defp push(rooms, tile) do
    input = %{"room" => Path.dirname(tile), "tile" => tile}
    %{act: :push} = read("push_tile", input, rooms)
  end

  # The rooms with these things on, and all others off.
  defp rooms(on \\ %{}), do: @files |> plans() |> rooms_that_say(&report(&1, on))

  defp report(entity, on) do
    dims = if entity =~ "light.", do: %{"supported_color_modes" => ["brightness"]}, else: %{}

    if says = on[entity],
      do: %{state: "on", attributes: Map.merge(dims, says)},
      else: %{state: "off", attributes: dims}
  end

  # The rooms after one of the devices, or of the tiles, has changed.
  defp change(rooms, id, changes) do
    change = &Enum.map(&1, fn one -> change_one(one, id, changes) end)
    for room <- rooms, do: %{room | devices: change.(room.devices), tiles: change.(room.tiles)}
  end

  defp change_one(%{id: id} = one, id, changes), do: struct!(one, changes)
  defp change_one(another, _id, _changes), do: another
end
