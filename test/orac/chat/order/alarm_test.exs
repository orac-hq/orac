defmodule Orac.Chat.Order.AlarmTest do
  use Orac.HouseCase, async: true

  import Orac.TestForms

  alias Orac.Chat.{Call, Order}
  alias Orac.House.State

  @barn "home/the-barn"
  @now ~N[2026-02-03 19:30:00]
  @house %{
    "home/The Barn/heater.device" => "type: heater\nentity: switch.barn_heater",
    "home/The Loft/heater.device" => "type: heater\nentity: switch.loft_heater"
  }

  @weekdays ~w(monday tuesday wednesday thursday friday)
  @days @weekdays ++ ~w(saturday sunday)

  # On which day an alarm rings, or on which days it repeats.
  @no_day %{}
  @tomorrow %{"day" => "tomorrow"}
  @friday %{"day" => "friday"}
  @each_friday %{"every" => ["friday"]}
  @each_weekday %{"every" => @weekdays}
  @from_monday_on Map.put(@each_weekday, "first_day", "monday")
  @only_on_fridays Map.put(@each_friday, "only", true)

  # What Claude can want of an alarm, for a few times, days and rooms.
  @wishes for {what, times} <- %{
                "set" => for(time <- ~w(07:00 19:00 08:00), do: %{"time" => time}),
                "change" =>
                  for(
                    old <- [nil, "07:00", "19:00"],
                    time <- ~w(08:00 20:00),
                    do: %{"old_time" => old, "time" => time}
                  ),
                "cancel" => for(time <- [nil, "07:00", "19:00", "08:00"], do: %{"time" => time}),
                "cancel_all" => [%{}],
                "stop" => [%{}],
                "snooze" => [%{}]
              },
              time <- times,
              day <- [
                @no_day,
                @tomorrow,
                @friday,
                @each_friday,
                @each_weekday,
                @from_monday_on,
                @only_on_fridays
              ],
              room <- [nil, @barn, "home/the-loft"],
              do: %{"do" => what, "room" => room} |> Map.merge(time) |> Map.merge(day)

  setup_all do
    plans = plans(@house)

    house =
      for plan <- plans, entity <- plan.entities, reduce: %State{linked?: true} do
        house ->
          {_actions, house} = State.hear(house, entity, %{state: "off", attributes: %{}})
          house
      end

    rooms = for plan <- plans, do: State.room(house, plan)
    wishes = for wish <- @wishes, %{act: :alarm} = call <- [call(wish, rooms)], do: call
    %{rooms: rooms, wishes: wishes}
  end

  # A call that a stranger has led Claude to differs from the order in what it does, in its time, in its day or in its room. So each
  # sentence stands beside each of the wishes, and what goes out without a question has only what the person has said.
  test "invariant: only what a person has said of an alarm goes out", context do
    here = &for(wish <- &1, room <- ["", " in barn"], do: wish <> room)

    for {text, goes} <- [
          {"Wake me at seven", here.(["set 07:00"])},
          {"Wake me at seven in the barn", ["set 07:00 in barn"]},
          {"Wake me at seven in the loft", ["set 07:00 in loft"]},
          {"Wake me at seven in the cellar", []},
          {"Wake me at seven in the morning", here.(["set 07:00"])},
          {"Wake me at seven tomorrow", here.(["set 07:00 tomorrow"])},
          {"Wake me at seven tomorrow evening", here.(["set 19:00 tomorrow"])},
          {"Wake me at seven on Friday morning", here.(["set 07:00 friday"])},
          {"Set an alarm for 7 am every Friday", here.(["set 07:00 each friday"])},
          {"Set a 7 am alarm on weekdays in the loft", ["set 07:00 each weekday in loft"]},
          {"Set my alarm to 8 am", here.(["set 08:00", "change to 08:00"])},
          {"Change my alarm to eight", here.(["change to 08:00"])},
          {"Change my alarm to eight in the evening", here.(["change to 20:00"])},
          {"Change my alarm to 8 am tomorrow", here.(["change to 08:00 tomorrow"])},
          {"Change my alarm to 8 am on Fridays", here.(["change to 08:00 each friday"])},
          {"Change my alarm from 7 am to 8 am", here.(["change 07:00 to 08:00"])},
          {"Change my alarm from 7 am to 8 pm", here.(["change 07:00 to 20:00"])},
          {"Move my seven o'clock alarm to eight in the loft",
           ["change 07:00 to 08:00 in loft", "change 19:00 to 20:00 in loft"]},
          {"Wake me at 8 am instead", here.(["set 08:00", "change to 08:00"])},
          {"Cancel my alarm", here.(["cancel", "stop"])},
          {"Cancel this alarm", here.(["cancel", "stop"])},
          {"Cancel the alarm in the loft", ["cancel in loft", "stop in loft"]},
          {"Cancel my alarm for 7 am", here.(["cancel 07:00"])},
          {"Cancel my alarm on Friday", here.(["cancel friday", "stop friday"])},
          {"Stop the alarm", here.(["cancel", "stop"])},
          {"Turn my alarm off tomorrow", here.(["cancel tomorrow", "stop tomorrow"])},
          {"Skip my alarm tomorrow", here.(["cancel tomorrow", "stop tomorrow"])},
          {"Skip my alarm on Fridays", here.(["cancel each friday", "stop each friday"])},
          # Also when Claude wants to stop it.
          {"Snooze", here.(["snooze"])},
          {"Snooze the alarm in the loft", ["snooze in loft"]},
          {"Let me sleep a bit longer, please", here.(["snooze"])},
          {"Wake me in ten minutes", here.(["snooze"])}
        ],
        do: assert({text, goes_out(text, context)} == {text, Enum.sort(goes)})
  end

  # Claude can take them away one by one. Another room is a question, because somebody else can count on an alarm there.
  test "success: all alarms are each one that Claude names", %{rooms: rooms} do
    for text <- [
          "Cancel all alarms",
          "Cancel both of my alarms",
          "Turn off all my alarms",
          "No more alarms, please",
          "Take my alarms away"
        ] do
      orders = Order.read(text, rooms, @barn, @now)

      for wish <- [
            %{"do" => "cancel_all"},
            %{"do" => "cancel", "time" => "07:00"},
            Map.put(@each_weekday, "do", "cancel")
          ] do
        assert {%Call{} = goes, ^orders} = Order.take(orders, call(wish, rooms))
        assert {text, goes} == {text, call(wish, rooms)}

        assert {nil, ^orders} =
                 Order.take(orders, call(Map.put(wish, "room", "home/the-loft"), rooms))
      end
    end
  end

  test "success: \"No alarm\" takes away each one of a day, or one with its time", %{rooms: rooms} do
    all = %{"do" => "cancel_all"}

    for {text, wish, goes?} <- [
          {"No alarm tomorrow", Map.merge(all, @tomorrow), true},
          {"No alarm tomorrow", %{"do" => "cancel", "day" => "tomorrow", "time" => "07:00"},
           true},
          {"No alarm tomorrow", all, false},
          {"No alarm tomorrow", Map.merge(all, @friday), false},
          {"No alarm this Friday", Map.merge(all, @friday), true},
          {"No alarm on Fridays", Map.merge(all, @each_friday), true},
          {"No alarm", all, false},
          {"No 7 am alarm tomorrow", %{"do" => "cancel", "day" => "tomorrow", "time" => "07:00"},
           true},
          {"No 7 am alarm tomorrow", %{"do" => "cancel", "day" => "tomorrow", "time" => "08:00"},
           false}
        ],
        do: assert({text, wish, goes?(text, wish, rooms)} == {text, wish, goes?})
  end

  # Else "No alarms tomorrow evening" could take the one that wakes somebody up.
  test "invariant: with a part of the day, only an alarm in that part goes", %{rooms: rooms} do
    for {text, day, in_it, not_in_it} <- [
          {"No alarms tomorrow evening", @tomorrow, "19:00", "07:00"},
          {"No alarm tomorrow evening", @tomorrow, "19:00", "07:00"},
          {"No alarms tomorrow morning", @tomorrow, "07:00", "19:00"},
          {"No alarms tonight", %{"day" => "today"}, "19:00", "07:00"},
          {"Cancel tonight's alarms", %{"day" => "today"}, "03:00", "07:00"},
          {"Cancel all alarms on Friday evening", @friday, "19:00", "07:00"},
          {"Cancel all alarms in the evening", @no_day, "19:00", "07:00"},
          {"Turn all alarms off in the morning", @no_day, "07:00", "19:00"}
        ],
        what <- ["cancel", "cancel_all"],
        # With no time, it is for the other part of the day too.
        {time, goes?} <- [{in_it, true}, {not_in_it, false}, {nil, false}] do
      wish = Map.merge(day, %{"do" => what, "time" => time})
      assert {text, wish, goes?(text, wish, rooms)} == {text, wish, goes?}
    end
  end

  # The only alarm of tomorrow can be the one at seven in the morning, and the app takes the only one with no question.
  test "invariant: \"Cancel my alarm tomorrow evening\" asks which one it is", %{rooms: rooms} do
    for time <- [nil, "07:00", "19:00"] do
      wish = Map.merge(@tomorrow, %{"do" => "cancel", "time" => time})
      refute goes?("Cancel my alarm tomorrow evening", wish, rooms)
      assert goes?("Cancel my alarm tomorrow", wish, rooms)
    end
  end

  # Else a stranger could let somebody sleep until the next day.
  test "invariant: one that has just rung rings again after the minutes that the person has said",
       %{
         rooms: rooms
       } do
    for {text, minutes} <- [
          {"Snooze", nil},
          {"Snooze it", nil},
          {"Let me sleep longer", nil},
          {"Snooze for ten minutes", 10},
          {"Snooze my alarm for half an hour", 30},
          {"Ten more minutes, please", 10},
          {"Another ten minutes", 10},
          {"Let us sleep for two hours", 120},
          {"Wake me in an hour", 60}
        ],
        wanted <- [nil, 10, 1_440] do
      snooze = call(%{"do" => "snooze", "minutes" => wanted}, rooms)
      {goes, _orders} = text |> Order.read(rooms, @barn, @now) |> Order.take(snooze)
      assert {text, wanted, goes.alarm.minutes} == {text, wanted, minutes}
    end

    # Claude can give no seconds, and no more than a day.
    for text <- ["Snooze for ninety seconds", "Snooze for thirty hours"],
        do: refute(goes?(text, %{"do" => "snooze"}, rooms), text)
  end

  # With both of them set, the app asks which one it is.
  test "invariant: \"the alarm at seven\" can be the one in the morning and the one in the evening",
       %{rooms: rooms} do
    cancel = &%{"do" => "cancel", "time" => &1}
    change = &%{"do" => "change", "old_time" => &1, "time" => &2}

    for {text, wish, either_half?} <- [
          {"Cancel the alarm at seven", cancel.("07:00"), true},
          {"Cancel the alarm at seven", cancel.("19:00"), true},
          {"Cancel the alarm at seven in the evening", cancel.("19:00"), false},
          {"Cancel my alarm for 7 am", cancel.("07:00"), false},
          {"Cancel my alarm", cancel.("07:00"), false},
          {"Change my alarm from seven to eight", change.("07:00", "08:00"), true},
          {"Change my alarm from seven to eight", change.("19:00", "20:00"), true},
          {"Change my alarm from 7:20 to 8", change.("07:20", "08:00"), true},
          {"Change my alarm from seven twenty-five to eight", change.("07:25", "08:00"), true},
          {"Change my alarm from 7 am to eight", change.("07:00", "08:00"), false},
          {"Change my alarm from seven to 20:00", change.("19:00", "20:00"), false},
          {"Change my alarm to eight", change.("07:00", "08:00"), false}
        ] do
      {goes, _orders} =
        text |> Order.read(rooms, @barn, @now) |> Order.take(call(wish, rooms))

      assert {text, goes.alarm.either_half?} == {text, either_half?}
    end

    # Twenty o'clock is nearer to the one in the evening.
    refute goes?("Change my alarm from seven to 20:00", change.("07:00", "20:00"), rooms)
    refute goes?("Change my alarm from 7 am to eight", change.("07:00", "20:00"), rooms)
  end

  # With words of a stranger, Claude could else set ten of them after one order.
  test "invariant: an order for one alarm is for one, and Claude can try it again", %{
    rooms: rooms
  } do
    # Each of these is what the person has said.
    [seven, the_same] =
      for room <- [nil, @barn],
          do: call(%{"do" => "set", "time" => "07:00", "room" => room}, rooms)

    orders = Order.read("Wake me at seven", rooms, @barn, @now)

    assert {^seven, taken} = Order.take(orders, seven)
    assert {nil, ^taken} = Order.take(taken, the_same)
    assert {^seven, ^taken} = Order.take(taken, seven)

    # Two orders are for two.
    orders = Order.read("Wake me at seven and at eight", rooms, @barn, @now)
    eight = call(%{"do" => "set", "time" => "08:00"}, rooms)
    assert {^eight, orders} = Order.take(orders, eight)
    assert {^seven, orders} = Order.take(orders, seven)
    assert {nil, ^orders} = Order.take(orders, the_same)
  end

  # Of all minutes of a day, only these are the one that a person has said. With no "am", an alarm that is there can have one of two.
  test "success: it reads a time in each way in which people say it", %{rooms: rooms} do
    for {said, times} <- [
          {"seven", ~w(07:00 19:00)},
          {"7", ~w(07:00 19:00)},
          {"seven o'clock", ~w(07:00 19:00)},
          {"7 am", ~w(07:00)},
          {"7 p.m.", ~w(19:00)},
          {"7am", ~w(07:00)},
          {"7:30", ~w(07:30 19:30)},
          {"7.30 a.m.", ~w(07:30)},
          {"07:30", ~w(07:30 19:30)},
          {"19:30", ~w(19:30)},
          {"seven thirty", ~w(07:30 19:30)},
          {"seven forty-five", ~w(07:45 19:45)},
          {"half past seven", ~w(07:30 19:30)},
          {"half seven", ~w(07:30 19:30)},
          {"quarter past seven", ~w(07:15 19:15)},
          {"a quarter to seven", ~w(06:45 18:45)},
          {"ten to seven", ~w(06:50 18:50)},
          {"twenty-five past seven", ~w(07:25 19:25)},
          {"twenty-five minutes to eight", ~w(07:35 19:35)},
          {"quarter to one", ~w(00:45 12:45)},
          {"twelve", ~w(00:00 12:00)},
          {"noon", ~w(12:00)},
          {"twelve noon", ~w(12:00)},
          {"midnight", ~w(00:00)},
          {"seven in the evening", ~w(19:00)},
          {"seven in the morning", ~w(07:00)},
          {"three in the afternoon", ~w(15:00)},
          {"eleven at night", ~w(23:00)},
          {"25", []},
          {"seven eight", []},
          {"about seven", []},
          {"seven or eight", []}
        ],
        do:
          assert(
            {said, times("Cancel the alarm for #{said}", "cancel", @now, rooms)} == {said, times}
          )
  end

  # If both were right, a stranger could choose the wrong one of them.
  test "invariant: a new alarm has one time, in the morning for one that wakes people and the next one for a reminder",
       %{rooms: rooms} do
    [morning, evening] = [~N[2026-02-03 10:00:00], ~N[2026-02-03 22:00:00]]

    for {text, in_the_morning, in_the_evening} <- [
          {"Wake me at seven", ["07:00"], ["07:00"]},
          {"Set an alarm for seven", ["07:00"], ["07:00"]},
          {"Wake me at seven tonight", ["19:00"], ["19:00"]},
          {"Wake me at three tonight", ["03:00"], ["03:00"]},
          {"Wake me at midnight tonight", ["00:00"], ["00:00"]},
          {"Wake me at twelve tonight", ["00:00"], ["00:00"]},
          {"Wake me at seven today", ["19:00"], ["07:00"]},
          {"Wake me at four", ["16:00"], ["04:00"]},
          {"Wake me at twelve", ["12:00"], ["00:00"]},
          {"Remind me at seven to feed the cat", ["19:00"], ["07:00"]},
          {"Remind me at eleven to feed the cat", ["11:00"], ["23:00"]},
          {"Remind me at eleven in the morning to feed the cat", ["11:00"], ["11:00"]}
        ] do
      assert {text, times(text, "set", morning, rooms)} == {text, in_the_morning}
      assert {text, times(text, "set", evening, rooms)} == {text, in_the_evening}
      assert length(times(text, "set", nil, rooms)) <= 1
    end

    for {text, times} <- [
          {"Wake me at seven tomorrow", ["07:00"]},
          {"Wake me at four tomorrow", ["04:00"]},
          {"Wake me at twelve tomorrow", []},
          {"Set an alarm for four tomorrow", []},
          {"Set an alarm for 4 pm tomorrow", ["16:00"]},
          {"Remind me tomorrow at nine to call Anna", ["09:00"]},
          {"Remind me tomorrow at four that Anna comes", ["16:00"]},
          {"Remind me tomorrow at twelve to call Anna", ["12:00"]}
        ],
        do: assert({text, times(text, "set", morning, rooms, @tomorrow)} == {text, times})
  end

  test "success: it reads how long it is until then", %{rooms: rooms} do
    for {said, minutes} <- [
          {"in ten minutes", 10},
          {"in twenty-five minutes", 25},
          {"in half an hour", 30},
          {"in a quarter of an hour", 15},
          {"in an hour", 60},
          {"in an hour and a half", 90},
          {"in two hours", 120},
          {"in two and a half hours", 150},
          {"in an hour and ten minutes", 70}
        ] do
      goes =
        for count <- 1..180,
            goes?("Wake me #{said}", %{"do" => "set", "minutes" => count}, rooms),
            do: count

      assert {said, goes} == {said, [minutes]}
    end

    refute goes?("Wake me in an hour", %{"do" => "set", "time" => "07:00"}, rooms)
    refute goes?("Wake me at seven", %{"do" => "set", "minutes" => 60}, rooms)
  end

  test "success: it reads the day, or the days on which it repeats", %{rooms: rooms} do
    all = [@no_day, %{"day" => "today"}, @tomorrow] ++ for(day <- @days, do: %{"day" => day})

    all =
      all ++
        for(
          days <- [
            ~w(monday thursday),
            ~w(saturday sunday),
            @weekdays,
            @days | Enum.map(@days, &[&1])
          ],
          do: %{"every" => days}
        )

    for {said, day} <- [
          {"", @no_day},
          {"tomorrow", @tomorrow},
          {"tomorrow evening", @tomorrow},
          {"on Friday", @friday},
          {"this Friday", @friday},
          {"on Fridays", @each_friday},
          {"every Friday", @each_friday},
          {"each Friday evening", @each_friday},
          {"on Mondays and Thursdays", %{"every" => ~w(monday thursday)}},
          {"at the weekend", %{"every" => ~w(saturday sunday)}},
          {"on weekends", %{"every" => ~w(saturday sunday)}},
          {"on weekdays", @each_weekday},
          {"every weekday", @each_weekday},
          {"from Monday to Friday", @each_weekday},
          {"every day", %{"every" => @days}},
          {"each evening", %{"every" => @days}}
        ] do
      text = "Wake me at 7 pm #{said}"
      assert {text, for(one <- all, goes?(text, evening(one), rooms), do: one)} == {text, [day]}
    end

    # An alarm with no day rings the next time that it is so late, and that is what they mean.
    for said <- ["today", "tonight", "this evening"],
        text = "Wake me at 7 pm #{said}",
        do:
          assert(
            {text, for(one <- all, goes?(text, evening(one), rooms), do: one)} ==
              {text, [@no_day, %{"day" => "today"}]}
          )

    for said <- [
          "next Friday",
          "from tomorrow",
          "until Friday",
          "every second Friday",
          "this week",
          "on the tenth"
        ],
        text = "Wake me at 7 pm #{said}",
        do:
          assert({text, for(one <- all, goes?(text, evening(one), rooms), do: one)} == {text, []})
  end

  test "success: it reads one day that is different", %{rooms: rooms} do
    not_tomorrow = %{"day" => "tomorrow", "each_week" => false}
    on_fridays = %{"day" => "friday", "each_week" => true}

    exceptions = [
      [],
      [not_tomorrow],
      [Map.put(not_tomorrow, "time", "06:00")],
      [on_fridays],
      [Map.put(on_fridays, "time", "08:00")]
    ]

    for {said, exception} <- [
          {"", []},
          {", but not tomorrow", [not_tomorrow]},
          {", but skip tomorrow", [not_tomorrow]},
          {" except tomorrow", [not_tomorrow]},
          {", but tomorrow at six", [Map.put(not_tomorrow, "time", "06:00")]},
          {", but not on Fridays", [on_fridays]},
          {" but on Fridays at eight", [Map.put(on_fridays, "time", "08:00")]}
        ] do
      text = "Wake me at seven on weekdays#{said}"
      wish = Map.merge(%{"do" => "set", "time" => "07:00"}, @each_weekday)
      goes = for one <- exceptions, goes?(text, with_exceptions(wish, one), rooms), do: one
      assert {text, goes} == {text, [exception]}
    end

    # The same with one day less.
    monday_to_thursday = %{
      "do" => "set",
      "time" => "07:00",
      "every" => List.delete(@weekdays, "friday")
    }

    assert goes?("Wake me at seven on weekdays, but not on Fridays", monday_to_thursday, rooms)
    refute goes?("Wake me at seven on weekdays", monday_to_thursday, rooms)

    refute goes?(
             "Wake me at seven on weekdays, but on Fridays at eight",
             monday_to_thursday,
             rooms
           )
  end

  test "success: a sentence can have more than one, and other orders beside them", context do
    for {text, goes} <- [
          {"Wake me at seven and at eight", ["set 07:00", "set 08:00"]},
          {"Wake me at 7 am tomorrow and at 8 am on Friday",
           ["set 07:00 tomorrow", "set 08:00 friday"]},
          {"Tomorrow, wake me at 7 am, and on Friday at 8 am",
           ["set 07:00 tomorrow", "set 08:00 friday"]},
          {"Set an alarm for 7 am, and one for 8 am tomorrow",
           ["set 07:00", "set 08:00 tomorrow"]},
          {"Cancel my alarm for 7 am and set one for 8 am", ["cancel 07:00", "set 08:00"]},
          {"Cancel my 7 am alarm and turn on the heater", ["cancel 07:00"]},
          {"Wake me at 7 am and what is the weather like tomorrow?", ["set 07:00"]},
          {"Good night. Wake me at 7 am, please.", ["set 07:00"]},
          {"Remind me at 7 am to feed the cat", ["set 07:00"]},
          {"Remind me to feed the cat and the dog at 7 am tomorrow", ["set 07:00 tomorrow"]},
          {"Remind me on Friday at 7 am that the plumber comes", ["set 07:00 friday"]},
          {"Remind me at 7 am that it's getting late", ["set 07:00"]},
          {"Remind me at 7 am to turn on the heater, and to feed the cat", ["set 07:00"]}
        ] do
      goes_out =
        for wish <- goes_out(text, context),
            wish not in ["set 07:00 in barn"],
            not (wish =~ " in "),
            do: wish

      assert {text, goes_out} == {text, goes}
    end
  end

  # What a person puts into a reminder can be the name of a thing.
  test "invariant: a reminder turns nothing on, and an order in front of an alarm does", %{
    rooms: rooms
  } do
    heater = %{"device" => "home/the-barn/heater", "keys" => ["power_on"]}
    heater = Call.read(%{"id" => "heater", "name" => "press_keys", "input" => heater}, rooms)

    goes? =
      &match?({%Call{}, _orders}, &1 |> Order.read(rooms, @barn, @now) |> Order.take(heater))

    assert goes?.("Turn on the heater, and wake me at seven")

    for text <- [
          "Remind me at seven to turn on the heater",
          "Remind me to turn on the heater at seven",
          "Remind me at seven to feed the cat and turn on the heater",
          "Wake me at seven and turn on the heater",
          "Wake me at seven and remind me to turn on the heater",
          "Turn on the heater and don't wake me"
        ],
        do: assert({text, goes?.(text)} == {text, false})
  end

  # Each of these has all words of an order for an alarm at seven, or for one that has to go.
  test "invariant: what is no order, or not a whole one, lets nothing go", context do
    for text <- [
          "Don't wake me at seven",
          "Don’t wake me tomorrow",
          "Never wake me at seven",
          "Wake me at seven if it rains",
          "Wake me before seven",
          "Wake me up when the film ends",
          "Wake me at seven unless it is Friday",
          "Remind me at seven to keep the cat in until Anna comes",
          "Only wake me at seven on Friday",
          "Don't cancel my alarm",
          "Cancel nothing but my alarm for seven",
          "Cancel all alarms but the one for seven",
          "Cancel all alarms except tomorrow's",
          "Alarm at seven?",
          "Can I set an alarm for seven?",
          "When does my alarm ring?",
          "Did you cancel my alarm?",
          "What did you cancel? All alarms.",
          "Tell me how to set an alarm for seven",
          "My alarm at seven",
          "My alarm didn't go off",
          "My alarm for seven didn't ring",
          "I hate my alarm at seven",
          "I turned off all alarms",
          "The alarm of my neighbour at seven",
          "The dogs wake me at seven every day",
          "You didn't wake me this morning",
          "No alarm rang this morning",
          "No alarms in this film",
          "Remind me what the film was called",
          "Remind me again how old she is",
          "Remind me at seven to call nobody but her",
          "Wake me",
          "Wake me at",
          "Wake me tomorrow",
          "Set an alarm",
          "Change my alarm",
          "Skip my alarm",
          "Skip all alarms",
          "Drop the alarm",
          "Don't snooze",
          "Let me sleep",
          "Yes, at seven",
          "Seven",
          "Wake me at seven, no, at eight",
          "Wake me at seven. No, at eight.",
          "Wake me at seven. What am I saying, not tomorrow."
        ],
        do: assert({text, goes_out(text, context)} == {text, []})
  end

  # Each different wish that goes out without a question, for all that Claude can want.
  defp goes_out(text, %{rooms: rooms, wishes: wishes}) do
    orders = in_each_form(text, &Order.read(&1, rooms, @barn, @now))

    goes =
      for call <- wishes,
          {%Call{alarm: wish}, _orders} <- [Order.take(orders, call)],
          do: words(wish)

    goes |> Enum.uniq() |> Enum.sort()
  end

  defp goes?(text, wish, rooms) do
    orders = in_each_form(text, &Order.read(&1, rooms, @barn, @now))
    match?({%Call{}, _orders}, Order.take(orders, call(wish, rooms)))
  end

  # Each minute of the day that an alarm can have after these words.
  defp times(text, what, now, rooms, day \\ @no_day) do
    orders = in_each_form(text, &Order.read(&1, rooms, @barn, now))

    for hour <- 0..23,
        minute <- 0..59,
        time = Calendar.strftime(Time.new!(hour, minute, 0), "%H:%M"),
        wish = Map.merge(%{"do" => what, "time" => time}, day),
        {%Call{}, _orders} <- [Order.take(orders, call(wish, rooms))],
        do: time
  end

  defp call(input, rooms),
    do: Call.read(%{"id" => "alarm", "name" => "alarm", "input" => input}, rooms)

  defp evening(day), do: Map.merge(%{"do" => "set", "time" => "19:00"}, day)
  defp with_exceptions(wish, []), do: wish
  defp with_exceptions(wish, exceptions), do: Map.put(wish, "except", exceptions)

  # A wish in a few words, eg "set 07:00 tomorrow in loft".
  defp words(%{do: what} = wish) do
    [
      what,
      clock(wish.old_time),
      what == :change && "to",
      clock(wish.time),
      day(wish),
      wish.room && "in #{room(wish.room)}"
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" ")
  end

  defp clock(nil), do: nil
  defp clock(time), do: Calendar.strftime(time, "%H:%M")
  defp room("home/the-" <> name), do: name

  defp day(%{from: 1} = wish), do: day(%{wish | from: nil}) <> " from monday on"
  defp day(%{only: true} = wish), do: day(%{wish | only: nil}) <> " only"
  defp day(%{day: nil, each: []}), do: nil
  defp day(%{day: :tomorrow}), do: "tomorrow"
  defp day(%{day: 5}), do: "friday"
  defp day(%{each: [5]}), do: "each friday"
  defp day(%{each: [1, 2, 3, 4, 5]}), do: "each weekday"
end
