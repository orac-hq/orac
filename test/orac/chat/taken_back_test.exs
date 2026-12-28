defmodule Orac.Chat.TakenBackTest do
  use Orac.ChatCase, async: true

  import Orac.TestCalls, only: [list_change: 1]

  alias Orac.Chat.{Call, TakenBack}

  @now ~N[2026-02-03 20:00:00]
  @loft %{id: "home/loft", name: "Loft"}
  @wake_me alarm_call("set", %{"time" => "07:00"})
  @ten_minutes timer_call("start", %{"minutes" => 10})
  @milk list(%{"add" => ["Milk"]})

  @alarm %{
    rings: ~N[2026-02-04 07:00:00],
    days: 1,
    early?: false,
    each: [],
    except: [],
    room: "Loft",
    here?: true
  }

  @timer %{
    name: "Pasta",
    called: "Pasta",
    length: 480,
    left: 240,
    runs?: true,
    device: "puck"
  }

  describe "what is left to say" do
    test "success: what came of an alarm, of a timer and of the shopping list stays as it is" do
      for {call, outcome} <- [
            {@wake_me, {:alarm, {:set, @alarm, []}}},
            {@wake_me, {:alarm, {:already, @alarm, []}}},
            {@wake_me, {:alarm, {:error, :no_device}}},
            {@wake_me, {:alarm, {:error, :perhaps_not_set}}},
            {alarm_call("cancel"), {:alarm, :none}},
            {@ten_minutes, {:timer, {:started, @timer, :rings, []}}},
            {@ten_minutes, {:timer, {:error, :cannot}}},
            {timer_call("stop"), {:timer, {:alike, [@timer, @timer]}}},
            {@milk, {:listed, list_change(added: ["Milk"])}},
            {@milk, {:listed, list_change(failed: ["Milk"])}},
            {@milk, {:list, {:error, :perhaps_not_changed}}},
            {list(%{"take_off" => ["Milk"]}), {:listed, list_change(not_there: ["Milk"])}}
          ] do
        did = [{call(call), outcome}]
        assert {outcome, left(did, [])} == {outcome, did}
      end
    end

    # The answer to the question would have been the next sentence.
    test "success: after a question that nobody has heard, and with nothing found, it is not done" do
      for {call, outcome} <- [
            {alarm_call("cancel"), {:alarm, {:which, [@alarm, @alarm]}}},
            {@wake_me, {:alarm, {:which_room, ["Loft", "Attic"]}}},
            {alarm_call("cancel"), {:alarm, {:not_there, [@alarm]}}},
            {@wake_me, {:limit, :timers, 10}},
            {timer_call("stop"), {:timer, {:which, [@timer, @timer]}}},
            {timer_call("stop"), {:timer, {:not_there, [@timer]}}},
            {@milk, {:list, {:error, :no_answer}}}
          ] do
        call = call(call)
        assert {outcome, left([{call, outcome}], [])} == {outcome, [{call, :not_done}]}
      end
    end

    # The house shows these. And after a question, the person knows that Orac waits for a yes.
    test "success: nothing else needs a word" do
      others = [
        {alarm_call("list"), {:alarm, {:alarms, [@alarm], []}}},
        {timer_call("time_left"), {:timer, {:left, [@timer]}}},
        {list(), {:list, {:ok, ["Milk"]}}},
        {{"weather", %{}}, {:weather, {:error, :none}}},
        {push("home/no-room", "home/no-room/off"), {:wrong, "There is no room."}},
        {@wake_me, :said_no}
      ]

      did = for {call, outcome} <- others, do: {call(call), outcome}
      not_over = for {call, _outcome} <- List.delete_at(others, -1), do: call(call)
      assert left(did, not_over) == []
    end

    # Claude can say that a timer is set, and call nothing. Then Orac looks at them itself.
    test "success: neither does a look of Orac at the timers, which changes none" do
      look = put_in(call(timer_call("time_left")).timer.do, :list)
      assert left([{look, {:timer, {:error, :no_answer}}}], [look]) == []
    end

    test "success: a call that is not over comes behind the others, and it is not done" do
      done = {call(@milk), {:listed, list_change(added: ["Milk"])}}
      calls = for call <- [@wake_me, @ten_minutes, @milk], do: call(call)
      assert left([done], calls) == [done | for(call <- calls, do: {call, :not_done})]
    end

    # The person can say the wake word a second time.
    test "success: what is left once stays left" do
      left = left([], [call(@wake_me)])
      assert left(left, []) == left
    end

    # Claude looks at the alarms first for both, because it has to know the time before it can change one.
    test "success: a look at the alarms counts after a wish, and not after a question" do
      look = call(alarm_call("list", %{"more_to_answer" => true}))

      for {said, left} <- [
            {"Make my alarm half an hour later", [{look, :not_done}]},
            {"When's my alarm?", []},
            {"What time is my alarm, and what's the weather like?", []}
          ],
          do: assert({said, TakenBack.left(said, [], [look], [])} == {said, left})
    end
  end

  describe "the sentence" do
    test "success: it says what the person wanted" do
      for {call, words} <- [
            {@wake_me, "set an alarm for seven in the morning"},
            {alarm_call("set", %{"time" => "07:00", "day" => "tomorrow", "room" => @loft.id}),
             "set an alarm for seven tomorrow morning in Loft"},
            {alarm_call("set", %{"minutes" => 5}), "set an alarm that rings in five minutes"},
            {alarm_call("change", %{"old_time" => "07:00", "time" => "08:00"}),
             "change the alarm for seven in the morning to eight in the morning"},
            {alarm_call("cancel"), "cancel the alarm"},
            {alarm_call("cancel_all"), "cancel the alarms"},
            {alarm_call("cancel_all", %{"room" => @loft.id}), "cancel the alarms in Loft"},
            {alarm_call("cancel_all", %{"day" => "tomorrow"}), "cancel the alarms for tomorrow"},
            {alarm_call("snooze", %{"minutes" => 5}),
             "set the alarm to ring again in five minutes"},
            {alarm_call("stop"), "stop the alarm"},
            {@ten_minutes, "set a timer for ten minutes"},
            {timer_call("add", %{"minutes" => 5}), "add five minutes to the timer"},
            {timer_call("take_off", %{"minutes" => 5}), "take five minutes off the timer"},
            {timer_call("change_to", %{"minutes" => 5}), "change the timer to five minutes"},
            {timer_call("pause"), "pause the timer"},
            {timer_call("go_on"), "let the timer go on"},
            {timer_call("stop"), "stop the timer"},
            {timer_call("stop_all"), "stop the timers"},
            {@milk, "put Milk on the shopping list"},
            {list(%{"take_off" => ["Milk", "Bread"]}),
             "take Milk and Bread off the shopping list"}
          ],
          do: assert(words([call]) == ["Orac did not #{words}."])
    end

    test "success: the room of the person needs no name" do
      call = call(alarm_call("set", %{"time" => "07:00", "room" => @loft.id}))

      for {here, words} <- [
            {@loft.id, "Orac did not set an alarm for seven in the morning."},
            {"home/attic", "Orac did not set an alarm for seven in the morning in Loft."},
            {nil, "Orac did not set an alarm for seven in the morning in Loft."}
          ],
          do:
            assert(
              {here, TakenBack.sentences([{call, :not_done}], rooms(), here, @now)} ==
                {here, [words]}
            )
    end

    # "Orac did not cancel the alarms, but not tomorrow" would say the opposite.
    test "success: it leaves out from when on that is, and on which days not" do
      weekdays = ~w(monday tuesday wednesday thursday friday)
      but_tomorrow = %{"except" => [%{"day" => "tomorrow"}]}
      tomorrow_at_eight = %{"except" => [%{"day" => "tomorrow", "time" => "08:00"}]}
      every_weekday = %{"time" => "07:00", "every" => weekdays}

      for {what, input, words} <- [
            {"cancel_all", but_tomorrow, "cancel the alarms"},
            {"cancel", Map.put(but_tomorrow, "day", "all"),
             "cancel the alarm for each of its days"},
            {"set", Map.merge(every_weekday, tomorrow_at_eight),
             "set an alarm for seven in the morning, each weekday"},
            {"set", Map.put(every_weekday, "first_day", "monday"),
             "set an alarm for seven in the morning, each weekday"},
            {"change", Map.merge(every_weekday, but_tomorrow),
             "change the alarm to seven in the morning, each weekday"}
          ],
          do:
            assert(
              {input, words([alarm_call(what, input)])} == {input, ["Orac did not #{words}."]}
            )
    end

    test "success: when Claude only wanted to look at the alarms first, it says that too" do
      assert words([alarm_call("list", %{"more_to_answer" => true})]) ==
               ["Orac did not change any alarm."]

      assert words([alarm_call("list")]) == []
    end

    test "success: one sentence is for all of it" do
      assert words([@wake_me, @ten_minutes]) ==
               [
                 "Orac did not set an alarm for seven in the morning, or set a timer for ten minutes."
               ]

      assert words([list(%{"add" => ["Milk"], "take_off" => ["Bread"]})]) ==
               [
                 "Orac did not put Milk on the shopping list, or take Bread off the shopping list."
               ]
    end

    test "success: nobody hears the same words twice" do
      stop = timer_call("stop")
      assert words([stop, stop]) == ["Orac did not stop the timer."]
    end

    test "success: nobody hears a long row of things" do
      names = for number <- 1..7, do: "Thing #{number}"

      assert words([list(%{"add" => names})]) ==
               ["Orac did not put 7 things on the shopping list."]

      alarms = for hour <- 5..9, do: alarm_call("set", %{"time" => "0#{hour}:00"})

      assert words(alarms) == [
               "Orac did not set an alarm for five in the morning, set an alarm for six in the morning, " <>
                 "set an alarm for seven in the morning, or do two more things."
             ]

      assert words(Enum.take(alarms, 4)) == [
               "Orac did not set an alarm for five in the morning, set an alarm for six in the morning, " <>
                 "set an alarm for seven in the morning, or set an alarm for eight in the morning."
             ]
    end

    # Orac says what came of the later one.
    test "success: it has nothing that the person has said again since" do
      tomorrow = %{"time" => "07:00", "day" => "tomorrow"}

      for {call, later} <- [
            {@wake_me, @wake_me},
            {@wake_me, alarm_call("set", tomorrow)},
            {alarm_call("set", tomorrow), @wake_me},
            {alarm_call("set", %{"time" => "23:00", "day" => "today"}),
             alarm_call("set", %{"time" => "23:00"})},
            {@wake_me, alarm_call("set", %{"time" => "07:00", "room" => @loft.id})},
            {alarm_call("cancel", %{"time" => "07:00"}), alarm_call("cancel_all")},
            {alarm_call("cancel"), alarm_call("cancel", %{"time" => "07:00"})},
            {alarm_call("cancel", %{"day" => "tomorrow"}), alarm_call("cancel")},
            {alarm_call("cancel", %{"every" => ["monday"]}), alarm_call("cancel")},
            {alarm_call("change", %{"time" => "08:00"}),
             alarm_call("change", %{"old_time" => "07:00", "time" => "08:00"})},
            {alarm_call("change", %{"day" => "saturday"}),
             alarm_call("change", %{"old_day" => "friday", "day" => "saturday"})},
            {alarm_call("snooze"), alarm_call("snooze", %{"minutes" => 5})},
            {alarm_call("list", %{"more_to_answer" => true}),
             alarm_call("change", %{"time" => "07:30"})},
            {@ten_minutes, @ten_minutes},
            {@ten_minutes, timer_call("start", %{"minutes" => 10, "name" => "pasta"})},
            {timer_call("stop", %{"name" => "Pasta"}), timer_call("stop", %{"name" => "pasta"})},
            {timer_call("stop"), timer_call("stop_all")},
            {@milk, list(%{"add" => ["milk", "eggs"]})},
            {@milk, list(%{"take_off" => ["Milk"]})}
          ],
          do: assert({call, later, words([call], [later])} == {call, later, []})
    end

    test "success: it has what the person has said in another way since, eg with another time" do
      wake_me = ["Orac did not set an alarm for seven in the morning."]
      ten_minutes = ["Orac did not set a timer for ten minutes."]
      milk = ["Orac did not put Milk on the shopping list."]
      in_the_loft = alarm_call("set", %{"time" => "07:00", "room" => @loft.id})

      for {call, later, words} <- [
            {@wake_me, alarm_call("set", %{"time" => "08:00"}), wake_me},
            {@wake_me, alarm_call("set", %{"time" => "07:00", "day" => "friday"}), wake_me},
            {@wake_me, alarm_call("set", %{"time" => "07:00", "every" => ["monday"]}), wake_me},
            {@wake_me, alarm_call("cancel", %{"time" => "07:00"}), wake_me},
            {@wake_me, @ten_minutes, wake_me},
            {alarm_call("set", %{"minutes" => 5}), alarm_call("set", %{"minutes" => 10}),
             ["Orac did not set an alarm that rings in five minutes."]},
            {alarm_call("list", %{"more_to_answer" => true}), alarm_call("list"),
             ["Orac did not change any alarm."]},
            {alarm_call("list", %{"more_to_answer" => true}), @ten_minutes,
             ["Orac did not change any alarm."]},
            {in_the_loft, alarm_call("set", %{"time" => "07:00", "room" => "home/attic"}),
             ["Orac did not set an alarm for seven in the morning in Loft."]},
            {alarm_call("cancel"), alarm_call("cancel_all", %{"day" => "tomorrow"}),
             ["Orac did not cancel the alarm."]},
            {alarm_call("cancel", %{"day" => "tomorrow"}),
             alarm_call("cancel", %{"day" => "today"}),
             ["Orac did not cancel the alarm for tomorrow."]},
            {alarm_call("cancel_all"), alarm_call("cancel_all", %{"room" => @loft.id}),
             ["Orac did not cancel the alarms."]},
            {alarm_call("change", %{"time" => "08:00"}),
             alarm_call("change", %{"time" => "09:00"}),
             ["Orac did not change the alarm to eight in the morning."]},
            {@ten_minutes, timer_call("start", %{"minutes" => 5}), ten_minutes},
            {timer_call("pause"), timer_call("go_on"), ["Orac did not pause the timer."]},
            {timer_call("start", %{"minutes" => 10, "name" => "pasta"}),
             timer_call("start", %{"minutes" => 10, "name" => "rice"}), ten_minutes},
            {list(%{"add" => ["Milk", "Bread"]}), list(%{"add" => ["Bread"]}), milk}
          ],
          do: assert({call, later, words([call], [later])} == {call, later, words})
    end

    test "success: to cancel some of the alarms is not the same as to cancel this one" do
      for which <- [
            %{"time" => "09:00"},
            %{"day" => "tomorrow"},
            %{"every" => ["monday"]},
            %{"first_day" => "friday"},
            %{"except" => [%{"day" => "tomorrow"}]},
            %{"room" => @loft.id}
          ] do
        said = words([alarm_call("cancel")], [alarm_call("cancel_all", which)])
        assert {which, said} == {which, ["Orac did not cancel the alarm."]}
      end
    end

    test "success: with nothing that Orac did not do, there is none" do
      did = [{call(@wake_me), {:alarm, {:set, @alarm, []}}}]
      assert TakenBack.sentences(did, [], nil, @now) == []
    end
  end

  # A person can go to bed, and believe that it is off.
  describe "something that gets hot" do
    @hot plans(%{
           "home/The Loft/heater.device" => "type: heater\nentity: switch.loft_heater",
           "home/The Loft/blanket.device" => "type: blanket\nentity: switch.loft_blanket",
           "home/The Loft/lamp.device" => "type: light\nentity: light.loft_lamp",
           "home/The Loft/pump.device" => "type: switch\nentity: switch.loft_pump",
           "home/The Loft/corner.device" => "type: group\ndevices: lamp, heater",
           "home/The Loft/shelf.device" => "type: group\ndevices: lamp, pump",
           "home/anywhere/blankets.device" => "type: group\nall: blanket"
         })

    test "success: when nobody has turned it off, the next answer says so" do
      rooms = hot_rooms("on")

      for {name, words} <- [
            {"Heater", ["Orac did not turn off Heater in The Loft."]},
            {"Blanket", ["Orac did not turn off Blanket in The Loft."]},
            {"Blankets", ["Orac did not turn off Blankets."]},
            {"Corner", ["Orac did not turn off Corner in The Loft."]},
            {"Lamp", []},
            {"Pump", []},
            {"Shelf", []}
          ],
          do: assert({name, still_on([turns(rooms, name, "off")], [], rooms)} == {name, words})
    end

    test "success: in the room of the person, the name of the thing is enough" do
      rooms = hot_rooms("on")
      call = turns(rooms, "Heater", "off")

      assert TakenBack.sentences([{call, :not_done}], rooms, "home/the-loft", @now) ==
               ["Orac did not turn off Heater."]
    end

    test "success: it needs no word that nobody has turned it on" do
      on = turns(hot_rooms("off"), "Heater", "on")
      for now <- ["on", "off"], do: assert({now, still_on([on], [], hot_rooms(now))} == {now, []})
    end

    test "success: it needs no word either when it is off by now" do
      off = turns(hot_rooms("on"), "Heater", "off")
      assert still_on([off], [], hot_rooms("off")) == []
    end

    test "success: what the person has said of it since counts, also of a group with it" do
      rooms = hot_rooms("on")

      for {name, later, words} <- [
            {"Heater", turns(rooms, "Heater", "off"), []},
            {"Heater", turns(rooms, "Heater", "on"), []},
            {"Blanket", turns(rooms, "Blankets", "off"), []},
            {"Blankets", turns(rooms, "Blanket", "off"), ["Orac did not turn off Blankets."]},
            {"Heater", turns(rooms, "Blankets", "off"),
             ["Orac did not turn off Heater in The Loft."]},
            {"Heater", call(@wake_me), ["Orac did not turn off Heater in The Loft."]}
          ] do
        said = still_on([turns(rooms, name, "off")], [later], rooms)
        assert {name, later, said} == {name, later, words}
      end
    end

    test "success: that is so too when its Off went out, and it is still on" do
      rooms = hot_rooms("on")
      off = turns(rooms, "Heater", "off")

      for outcome <- [
            {:refused, :no_answer},
            pressed(:silence),
            pressed({:not_taken, "Heater"}),
            pressed({:refused, :no_answer}),
            # Home Assistant has taken it, and the heater says nothing.
            pressed(:all)
          ],
          left = left([{off, outcome}], [], rooms),
          {now, words} <- [
            {"on", ["Orac did not turn off Heater in The Loft."]},
            # It was only slow.
            {"off", []}
          ] do
        said = TakenBack.sentences(left, hot_rooms(now), nil, @now)
        assert {outcome, now, said} == {outcome, now, words}
      end
    end

    # Its tile shows that.
    test "success: once it is off, nothing is left to say" do
      off = turns(hot_rooms("on"), "Heater", "off")
      assert left([{off, pressed(:all)}], [], hot_rooms("off")) == []
    end

    test "success: neither is it after a no to the question about it" do
      rooms = hot_rooms("on")
      off = turns(rooms, "Heater", "off")
      for answer <- [:said_no, :no_answer], do: assert(left([{off, answer}], [], rooms) == [])
    end

    defp still_on(calls, later, rooms) do
      did = left([], calls, rooms) ++ for call <- later, do: {call, {:alarm, :none}}
      TakenBack.sentences(did, rooms, nil, @now)
    end

    defp pressed(ending), do: {:pressed, %{taken: 1, of: 1, end: ending, level: nil}}

    defp turns(rooms, name, way) do
      [{room, device}] =
        for room <- rooms, %{name: ^name} = device <- room.devices, do: {room, device}

      [press] = blocks([press(room.id, device.id, ["power_#{way}"])])
      %{act: :press} = Call.read(press, rooms)
    end

    # The rooms with each thing on, or with each thing off.
    defp hot_rooms(on_or_off), do: rooms_that_say(@hot, &switched(&1, on_or_off))
  end

  # The sentence about `calls`, which nobody has done. The app has done those in `later` since.
  defp words(calls, later \\ []) do
    did =
      left([], Enum.map(calls, &call/1)) ++ for(call <- later, do: {call(call), {:alarm, :none}})

    TakenBack.sentences(did, rooms(), nil, @now)
  end

  # The person has ordered something.
  defp left(did, calls, rooms \\ []), do: TakenBack.left("Make it later", did, calls, rooms)

  defp call(call), do: call |> List.wrap() |> blocks() |> hd() |> Call.read(rooms())

  defp rooms,
    do:
      for(
        room <- [@loft, %{id: "home/attic", name: "Attic"}],
        do: Map.merge(%{tiles: [], devices: [], remote: nil}, room)
      )
end
