defmodule Orac.Chat.AlarmWordsTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.{Day, Spoken}
  alias Orac.Chat.AlarmWords

  # A Tuesday.
  @today ~D[2026-02-03]
  @evening ~N[2026-02-03 20:00:00]
  @weekdays [1, 2, 3, 4, 5]

  test "success: a time goes as people say it" do
    for {time, words} <- [
          {~T[07:00:00], "seven"},
          {~T[07:15:00], "quarter past seven"},
          {~T[06:30:00], "half past six"},
          {~T[06:45:00], "quarter to seven"},
          {~T[07:10:00], "ten past seven"},
          {~T[07:07:00], "seven minutes past seven"},
          {~T[07:01:00], "one minute past seven"},
          {~T[07:55:00], "five to eight"},
          {~T[07:38:00], "22 minutes to eight"},
          {~T[11:45:00], "quarter to twelve"},
          {~T[00:30:00], "half past twelve"}
        ],
        do:
          assert(
            {time, says({:changed, alarm(1, time), alarm(1, ~T[05:00:00]), []})} ==
              {time, "Alarm changed from five to #{words} tomorrow morning."}
          )
  end

  test "success: the day is as near as the person thinks of it" do
    for {days, time, words} <- [
          {0, ~T[00:20:00], "20 past twelve this morning"},
          {0, ~T[14:00:00], "two this afternoon"},
          {0, ~T[21:00:00], "nine this evening"},
          {0, ~T[22:00:00], "ten tonight"},
          {1, ~T[18:30:00], "half past six tomorrow evening"},
          {1, ~T[22:30:00], "half past ten tomorrow night"},
          {3, ~T[23:00:00], "eleven on Friday night"},
          {4, ~T[09:00:00], "nine on Saturday morning"},
          {7, ~T[09:00:00], "nine in the morning on Tuesday the 10th of February"},
          {27, ~T[12:30:00], "half past twelve in the afternoon on Monday the 2nd of March"},
          {27, ~T[23:00:00], "eleven at night on Monday the 2nd of March"},
          {48, ~T[12:00:00], "noon on Monday the 23rd of March"},
          {0, ~T[12:00:00], "noon today"},
          {1, ~T[12:00:00], "noon tomorrow"}
        ],
        do:
          assert({days, says({:set, alarm(days, time), []})} == {days, "Alarm set for #{words}."})
  end

  # After "I don't have to be up until ten", only these words show a person that Orac has taken the wrong half of the day.
  test "invariant: a new alarm, one with a new time, and one that is there already all say the part of the day" do
    before = alarm(0, ~T[21:09:00])

    for {days, time, words} <- [
          {0, ~T[08:00:00], "eight this morning"},
          {0, ~T[13:00:00], "one this afternoon"},
          {0, ~T[19:30:00], "half past seven this evening"},
          {0, ~T[22:00:00], "ten tonight"},
          {1, ~T[01:00:00], "one tomorrow morning"},
          {1, ~T[10:00:00], "ten tomorrow morning"}
        ],
        alarm = alarm(days, time),
        result <- [{:set, alarm, []}, {:changed, alarm, before, []}, {:already, alarm, []}],
        do: assert({result, says(result) =~ " #{words}"} == {result, true})
  end

  test "success: midnight is the end of its day" do
    for {days, words} <- [
          {0, "midnight tonight"},
          {1, "midnight tomorrow"},
          {2, "midnight on Thursday"},
          {28, "midnight on Tuesday the 3rd of March"}
        ],
        do:
          assert(
            {days, says({:set, alarm(days, ~T[00:00:00]), []})} ==
              {days, "Alarm set for #{words}."}
          )
  end

  # So a person notices at once when a word of theirs got lost, eg "from Monday on".
  test "success: one that repeats has its days, and says on which one it begins" do
    for {days, words} <- [
          {@weekdays, "each weekday"},
          {[1, 2, 3, 4, 5, 6, 7], "each day"},
          {[6, 7], "each Saturday and Sunday"},
          {[1, 2, 3, 4, 5, 6], "each day except Sunday"},
          {[1, 3, 5], "each Monday, Wednesday, and Friday"}
        ] do
      alarm = alarm(1, ~T[06:30:00], each: days)

      assert says({:set, alarm, []}) ==
               "Alarm set for half past six in the morning, #{words}, starting tomorrow."
    end

    for {days, words} <- [{0, "today"}, {3, "this Friday"}, {6, "this Monday"}] do
      noon = alarm(days, ~T[12:00:00], each: @weekdays, here?: false)

      assert says({:set, noon, []}) ==
               "Alarm set for noon, each weekday, in Loft, starting #{words}."
    end
  end

  test "success: the room is there when it is another one" do
    seven = alarm(1, ~T[07:00:00], here?: false)
    assert says({:set, seven, []}) == "Alarm set for seven tomorrow morning in Loft."
    assert says({:set, %{seven | room: nil}, []}) == "Alarm set for seven tomorrow morning."

    assert says({:already, seven, []}) ==
             "The alarm for seven tomorrow morning in Loft is set already."
  end

  test "success: before a person trusts a new one, they hear what is wrong with it" do
    seven = alarm(1, ~T[07:00:00])

    assert says({:set, seven, [:away]}) ==
             "Alarm set for seven tomorrow morning. Its voice device does not answer now."

    assert says({:set, seven, [:silent]}) ==
             "Alarm set for seven tomorrow morning. Its sound is off now, so Orac turns it on when the alarm rings."

    assert says({:already, seven, [:silent]}) ==
             "The alarm for seven tomorrow morning is set already. Its sound is off now, so Orac turns it on when the alarm rings."

    assert says({:changed, seven, alarm(1, ~T[06:00:00]), [:gone]}) ==
             "Alarm changed from six to seven tomorrow morning. Its voice device is gone, so it cannot ring."

    assert says({:moved, seven, alarm(2, ~T[06:30:00], each: @weekdays), 1, [:away]}) ==
             "Alarm changed to seven tomorrow morning. From Thursday, it rings at half past six again. " <>
               "Its voice device does not answer now."

    assert says({:set, seven, [:away, :other_zone]}) ==
             "Alarm set for seven tomorrow morning. Its voice device does not answer now. " <>
               "Orac has another time zone than Home Assistant, so it can ring at the wrong time."
  end

  test "success: when two alarms have the same time then, the person hears that they are one" do
    [seven, eight] = for time <- [~T[07:00:00], ~T[08:00:00]], do: alarm(1, time)
    each = alarm(2, ~T[07:00:00], each: @weekdays)

    assert says({:changed, eight, seven, [{:one_now, eight}, :silent]}) ==
             "Alarm changed from seven to eight tomorrow morning. " <>
               "Another one was set for eight already, so it is one alarm now. " <>
               "Its sound is off now, so Orac turns it on when the alarm rings."

    assert says({:moved, eight, each, 1, [one_now: eight]}) ==
             "Alarm changed to eight tomorrow morning. From Thursday, it rings at seven again. " <>
               "Another one was set for eight already, so it is one alarm now."

    assert says({:set, each, [one_now: each, others: [eight]]}) ==
             "Alarm set for seven in the morning, each weekday, starting this Thursday. " <>
               "Another one was set for seven already, so it is one alarm now. The one for eight is still set."
  end

  # At one in the night, nobody can be sure which morning is "tomorrow morning".
  test "success: after midnight, the morning that comes is \"this morning\", and the one after it has its name" do
    [this, next] = for days <- [0, 1], do: alarm(days, ~T[07:00:00], early?: true)
    weekdays = %{this | each: @weekdays}

    for {result, words} <- [
          {{:set, this, []}, "Alarm set for seven this morning."},
          {{:set, next, []}, "Alarm set for seven on Wednesday morning."},
          {{:skipped, [weekdays], [], %{next | each: @weekdays}},
           "No alarm this morning. The next one is at seven on Wednesday morning."},
          {{:which_days, weekdays},
           "The alarm for seven in the morning: only this morning, or each weekday?"},
          {{:alarms, [%{weekdays | except: [1]}], []},
           "One alarm is set, for seven in the morning, each weekday, in Loft, but not this Wednesday."}
        ],
        do: assert({result, says(result)} == {result, words})
  end

  test "success: the person hears of the others on that day" do
    eight = alarm(1, ~T[08:00:00])
    [seven, half_past_nine] = for time <- [~T[07:00:00], ~T[09:30:00]], do: alarm(1, time)
    in_the_evening = alarm(1, ~T[20:00:00])

    for {others, words} <- [
          {[seven], "The one for seven is still set."},
          {[in_the_evening], "The one for eight in the evening is still set."},
          {[seven, half_past_nine], "The ones for seven and half past nine are still set."}
        ],
        do:
          assert(
            says({:set, eight, [others: others]}) ==
              "Alarm set for eight tomorrow morning. #{words}"
          )

    weekdays = alarm(2, ~T[07:00:00], each: @weekdays)

    assert says({:moved, eight, weekdays, nil, [others: [half_past_nine]]}) ==
             "Alarm set for eight tomorrow morning. The one for each weekday stays as it is. " <>
               "The one for half past nine is still set."
  end

  test "success: one that the same message has set is no news" do
    [seven, eight] = for time <- [~T[07:00:00], ~T[08:00:00]], do: alarm(1, time)

    assert AlarmWords.sentences([{:set, seven, []}, {:set, eight, [others: [seven]]}]) == [
             "Alarm set for seven tomorrow morning.",
             "Alarm set for eight tomorrow morning."
           ]
  end

  # Else a person who said "tomorrow" thinks that it is so on all days, or the other way round.
  test "success: a change of one day says when it rings as before" do
    each = alarm(2, ~T[07:00:00], each: @weekdays)

    for {result, words} <- [
          {{:moved, alarm(1, ~T[08:00:00]), each, 1, []},
           "Alarm changed to eight tomorrow morning. From Thursday, it rings at seven again."},
          {{:moved, alarm(1, ~T[19:00:00]), each, 1, []},
           "Alarm changed to seven tomorrow evening. From Thursday, it rings at seven in the morning again."},
          {{:moved, alarm(3, ~T[08:15:00], here?: false), each, 3, []},
           "Alarm changed to quarter past eight on Friday morning in Loft. On the other days, it rings at seven."},
          {{:moved, alarm(1, ~T[08:00:00]), %{each | rings: ~N[2026-02-10 07:00:00], days: 7}, 1,
            []},
           "Alarm changed to eight tomorrow morning. " <>
             "From Tuesday the 10th of February, it rings at seven again."},
          # It has no other time on that day, or it has moved from Friday to Saturday.
          {{:moved, alarm(4, ~T[07:00:00]), each, nil, []},
           "Alarm set for seven on Saturday morning. The one for each weekday stays as it is."},
          {{:moved, alarm(4, ~T[07:00:00]), each, 3, []},
           "Alarm set for seven on Saturday morning. The one for each weekday does not ring this Friday."}
        ],
        do: assert({words, says(result)} == {words, words})
  end

  test "success: a change of some days for good has the time of the others" do
    each = alarm(1, ~T[07:00:00], each: [1, 2, 3, 4])

    for {time, words} <- [
          {~T[08:00:00],
           "Alarm changed to eight in the morning, each Friday, starting this Friday. The other days stay at seven."},
          {~T[19:00:00],
           "Alarm changed to seven in the evening, each Friday, starting this Friday. " <>
             "The other days stay at seven in the morning."}
        ],
        do:
          assert(
            {words, says({:moved, alarm(3, time, each: [5]), each, nil, []})} == {words, words}
          )

    # "No alarm tomorrow", and then "Six on Thursdays and Fridays".
    six = alarm(2, ~T[06:00:00], each: [4, 5], except: [3])
    seven = alarm(6, ~T[07:00:00], each: [1, 2, 3], except: [1])

    assert says({:moved, six, seven, nil, []}) ==
             "Alarm changed to six in the morning, each Thursday and Friday, starting this Thursday, but not this Friday. " <>
               "The other days stay at seven, but not tomorrow."

    # "Eight on Thursdays and Fridays, from next week on."
    next_week = alarm(9, ~T[08:00:00], each: [4, 5], except: [2, 3])
    until_then = for days <- 2..3, do: alarm(days, ~T[07:00:00])
    rest = alarm(1, ~T[07:00:00], each: [1, 2, 3])

    assert says({:moved, next_week, rest, nil, [instead: until_then]}) ==
             "Alarm changed to eight in the morning, each Thursday and Friday, starting on Thursday the 12th of February. " <>
               "Until then, it stays at seven. The other days stay at seven."

    assert AlarmWords.lines({:moved, next_week, rest, nil, [instead: until_then]}) ==
             [
               {"Loft",
                "Set for eight in the morning, each Thursday and Friday, starting on Thursday the 12th of February"}
             ]

    # "Six on Thursdays and nine on Fridays, from next week on."
    six = alarm(9, ~T[06:00:00], each: [4], except: [2])
    nine = alarm(10, ~T[09:00:00], each: [5], except: [3])

    assert says({:moved, six, rest, nil, [instead: [nine | until_then]]}) ==
             "Alarm changed to six in the morning, each Thursday, and each Friday at nine, starting on Thursday the 12th of February. " <>
               "Until then, it stays at seven. The other days stay at seven."
  end

  test "success: one that stays, because the person did not name its day, has its time and its day" do
    seven = alarm(1, ~T[07:00:00])

    for {new, other, words} <- [
          {alarm(4, ~T[09:00:00], each: [6, 7]), seven,
           "Alarm set for nine in the morning, each Saturday and Sunday. The one for seven tomorrow morning is still set."},
          {%{seven | here?: false}, alarm(4, ~T[09:00:00], here?: false),
           "Alarm set for seven tomorrow morning in Loft. The one for nine on Saturday morning is still set."}
        ],
        do: assert({words, says({:moved, new, other, nil, []})} == {words, words})
  end

  # Else a person hears "is set already", and nothing rings tomorrow.
  test "success: a day that somebody has taken out is there wherever the alarm is" do
    weekdays = alarm(2, ~T[07:00:00], each: @weekdays, except: [1])

    for {result, words} <- [
          {{:already, weekdays, []},
           "The alarm for seven in the morning, each weekday, is set already, but not tomorrow."},
          {{:nothing_rings, [weekdays]},
           "No alarm rings now. The one for seven in the morning, each weekday, is still set, but not tomorrow."}
        ],
        do: assert({result, says(result)} == {result, words})
  end

  # Behind another sentence about alarms, nobody needs to hear which other ones are set.
  test "failure: a time at which nothing rings comes with what is set there, unless the person hears more" do
    [eight, nine] = [alarm(1, ~T[08:00:00]), alarm(1, ~T[09:00:00])]
    {seven, half_past_eight} = {[420, 1140], [510]}

    for {results, words} <- [
          {[{:none_for, [seven], []}], "No alarm is set for seven."},
          {[{:none_for, [seven, half_past_eight], []}],
           "No alarm is set for seven or half past eight in the morning."},
          {[{:none_for, [seven], [eight]}],
           "No alarm is set for seven. The one for eight tomorrow morning is still set."},
          {[{:none_for, [seven], [eight, nine]}],
           "No alarm is set for seven. Two others are still set."},
          {[{:set, eight, []}, {:none_for, [seven], [eight]}],
           "Alarm set for eight tomorrow morning. No alarm is set for seven."}
        ],
        do: assert({results, Enum.join(AlarmWords.sentences(results), " ")} == {results, words})
  end

  # "Change tomorrow's alarm to eight" can get the one of Saturday, when there is no other one.
  test "success: one that gets another day has both, so a person hears which one is gone" do
    [eight, nine] = [alarm(1, ~T[08:00:00]), alarm(4, ~T[09:00:00])]
    weekdays = alarm(1, ~T[07:00:00], each: @weekdays)
    each_day = %{weekdays | each: [1, 2, 3, 4, 5, 6, 7]}

    for {now, before, words} <- [
          {eight, nine,
           "The alarm for nine on Saturday morning is now for eight tomorrow morning."},
          {weekdays, nine,
           "The alarm for nine on Saturday morning is now for seven in the morning, each weekday, starting tomorrow."},
          {%{eight | here?: false}, %{nine | here?: false},
           "The alarm for nine on Saturday morning in Loft is now for eight tomorrow morning."},
          {each_day, weekdays, "The alarm for seven in the morning now rings each day."},
          {%{weekdays | each: [1, 2, 3, 4], here?: false}, %{weekdays | here?: false},
           "The alarm for seven in the morning in Loft now rings each day from Monday to Thursday, and no longer each Friday."},
          # Somebody who said "at weekends too", or "only on Fridays", has to hear which days are gone.
          {%{weekdays | each: [6, 7]}, weekdays,
           "The alarm for seven in the morning now rings each Saturday and Sunday, and no longer each weekday."},
          {%{weekdays | each: [5]}, weekdays,
           "The alarm for seven in the morning now rings each Friday, and no longer each day from Monday to Thursday."}
        ],
        do: assert({words, says({:changed, now, before, []})} == {words, words})

    # On Fridays, it rings at another time, so none of its days is gone.
    nine_on_fridays = alarm(3, ~T[09:00:00], each: [5])

    assert says(
             {:changed, %{weekdays | each: [1, 2, 3, 4]}, weekdays, [instead: [nine_on_fridays]]}
           ) ==
             "The alarm for seven in the morning now rings each day from Monday to Thursday, and each Friday at nine."

    assert AlarmWords.lines({:changed, eight, nine, []}) ==
             [{"Loft", "Changed from nine on Saturday morning to eight tomorrow morning"}]
  end

  test "success: days in a row are as short as people say them" do
    for {days, words} <- [
          {[1, 2, 3, 4], "each day from Monday to Thursday"},
          {[5, 6, 7], "each day from Friday to Sunday"},
          {[1, 6, 7], "each day from Saturday to Monday"},
          {[1, 2, 6, 7], "each day from Saturday to Tuesday"},
          {[1, 2], "each Monday and Tuesday"},
          {[1, 2, 4], "each Monday, Tuesday, and Thursday"},
          {[2], "each Tuesday"}
        ],
        do:
          assert(
            {days, says({:set, alarm(1, ~T[07:00:00], each: days), []})} ==
              {days, "Alarm set for seven in the morning, #{words}, starting tomorrow."}
          )
  end

  test "success: one that repeats has the days on which it does not ring" do
    half_past_six = alarm(1, ~T[06:30:00], each: @weekdays)
    seven = alarm(2, ~T[07:00:00], each: @weekdays)

    for {except, words} <- [
          {[1], "but not tomorrow"},
          {[1, 3], "but not tomorrow, or this Friday"}
        ] do
      assert says({:alarms, [%{seven | except: except}], []}) ==
               "One alarm is set, for seven in the morning, each weekday, in Loft, #{words}."

      assert says({:changed, %{seven | except: except}, half_past_six, []}) ==
               "Alarm changed from half past six to seven in the morning, each weekday, #{words}."
    end

    # It rings on the next one of its days. So only one that is new or has changed says that it begins then.
    out = [3, 6, 7, 8, 9, 10, 13]

    words =
      "but not this Friday, this Monday, on Tuesday the 10th of February, on Wednesday the 11th of February, " <>
        "on Thursday the 12th of February, or on two more days"

    assert says({:alarms, [%{seven | except: out}], []}) ==
             "One alarm is set, for seven in the morning, each weekday, in Loft, #{words}."

    assert says({:changed, %{seven | except: out}, half_past_six, []}) ==
             "Alarm changed from half past six to seven in the morning, each weekday, starting this Thursday, #{words}."

    single = alarm(1, ~T[08:00:00])

    assert says({:alarms, [single, %{seven | except: [1]}], []}) ==
             "Two alarms are set in Loft: eight tomorrow morning, and seven in the morning, each weekday, but not tomorrow."

    midnight = alarm(0, ~T[00:00:00], each: [1, 2, 3, 4, 5, 6, 7], except: [1])

    assert says({:alarms, [midnight], []}) ==
             "One alarm is set, for midnight, each day, in Loft, but not tomorrow."
  end

  # With several days before it, nobody wants to hear each of these.
  test "success: one that begins later has its first day" do
    monday = alarm(6, ~T[07:00:00], each: @weekdays, except: [1, 2, 3])

    assert says({:alarms, [monday], []}) ==
             "One alarm is set, for seven in the morning, each weekday, in Loft, starting this Monday."

    assert says({:set, %{monday | except: [1, 2, 3, 8]}, []}) ==
             "Alarm set for seven in the morning, each weekday, starting this Monday, but not on Wednesday the 11th of February."

    march = alarm(27, ~T[07:00:00], each: @weekdays, except: Enum.to_list(1..26))

    assert says({:set, march, []}) ==
             "Alarm set for seven in the morning, each weekday, starting on Monday the 2nd of March."
  end

  test "success: on a day that is different, the person hears what rings then" do
    seven = alarm(2, ~T[07:00:00], each: @weekdays, except: [1])

    from_monday_to_thursday = %{
      seven
      | days: 1,
        rings: ~N[2026-02-04 07:00:00],
        each: [1, 2, 3, 4],
        except: []
    }

    eight_on_fridays = alarm(3, ~T[08:00:00], each: [5])

    for {alarm, instead, words} <- [
          {seven, [alarm(1, ~T[06:00:00])], "each weekday, but tomorrow at six"},
          {seven, [alarm(1, ~T[06:00:00]), alarm(1, ~T[06:30:00])],
           "each weekday, but tomorrow at six, and tomorrow at half past six"},
          {seven, [alarm(1, ~T[19:30:00])],
           "each weekday, but tomorrow at half past seven in the evening"},
          {%{seven | except: [1, 3]}, [alarm(3, ~T[10:00:00])],
           "each weekday, but not tomorrow, and this Friday at ten"},
          {from_monday_to_thursday, [eight_on_fridays],
           "each day from Monday to Thursday, and each Friday at eight, starting tomorrow"},
          {%{from_monday_to_thursday | days: 6, rings: ~N[2026-02-09 07:00:00], except: [1, 2]},
           [%{eight_on_fridays | days: 10, rings: ~N[2026-02-13 08:00:00], except: [3]}],
           "each day from Monday to Thursday, and each Friday at eight, starting this Monday"},
          {from_monday_to_thursday, [alarm(3, ~T[19:00:00], each: [5])],
           "each day from Monday to Thursday, and each Friday at seven in the evening, starting tomorrow"},
          # The other time comes first.
          {%{from_monday_to_thursday | days: 6, rings: ~N[2026-02-09 07:00:00], except: [1, 2]},
           [eight_on_fridays],
           "each day from Monday to Thursday, and each Friday at eight, starting this Friday"},
          {from_monday_to_thursday, [%{eight_on_fridays | except: [10]}],
           "each day from Monday to Thursday, and each Friday at eight, starting tomorrow, " <>
             "but not on Friday the 13th of February"}
        ] do
      assert {words, says({:set, alarm, [instead: instead]})} ==
               {words, "Alarm set for seven in the morning, #{words}."}

      assert AlarmWords.lines({:set, alarm, [instead: instead]}) ==
               [
                 {"Loft",
                  "Set for seven in the morning, #{String.replace(words, ", starting tomorrow", "")}"}
               ]
    end
  end

  test "success: one that changes only from a later day on says once how it stays until then" do
    eight = alarm(6, ~T[08:00:00], each: @weekdays, except: [1, 2, 3])
    seven = alarm(1, ~T[07:00:00], each: @weekdays)
    until_then = for days <- 1..3, do: alarm(days, ~T[07:00:00])
    changed = "Alarm changed from seven to eight in the morning, each weekday"

    for {instead, words} <- [
          {until_then, "starting this Monday. Until then, it stays at seven."},
          {[alarm(1, ~T[09:00:00]) | tl(until_then)],
           "starting this Monday, but tomorrow at nine. Until then, it stays at seven."},
          # After the first day, it stays only on this one.
          {until_then ++ [alarm(8, ~T[07:00:00])],
           "starting this Monday, but on Wednesday the 11th of February at seven. Until then, it stays at seven."},
          # It has never rung on a Saturday.
          {until_then ++ [alarm(4, ~T[07:00:00])],
           "starting this Monday, but this Saturday at seven. Until then, it stays at seven."}
        ],
        do:
          assert(
            {words, says({:changed, eight, seven, [instead: instead]})} ==
              {words, "#{changed}, #{words}"}
          )

    assert AlarmWords.lines({:changed, eight, seven, [instead: until_then]}) ==
             [
               {"Loft",
                "Changed from seven to eight in the morning, each weekday, starting this Monday"}
             ]

    # The new one does not ring on these days in any case.
    saturdays = alarm(11, ~T[08:00:00], each: [6], except: [4])

    assert says({:changed, saturdays, seven, [instead: until_then]}) ==
             "The alarm for seven in the morning, each weekday, is now for eight in the morning, each Saturday, " <>
               "starting on Saturday the 14th of February. Until then, it stays at seven."

    # "Six from Monday to Wednesday, and nine on Thursdays and Fridays, but seven this Friday." It begins on Thursday.
    [tomorrow, _thursday, friday] = until_then
    six = alarm(6, ~T[06:00:00], each: [1, 2, 3], except: [1])
    nine = alarm(2, ~T[09:00:00], each: [4, 5], except: [3])

    assert says({:changed, six, seven, [instead: [nine, tomorrow, friday]]}) ==
             "The alarm for seven in the morning, each weekday, is now for six in the morning, each day from Monday to Wednesday, " <>
               "and each Thursday and Friday at nine, but tomorrow at seven, and this Friday at seven."

    # Only one day is different then.
    assert says(
             {:changed, %{eight | days: 2, rings: ~N[2026-02-05 08:00:00], except: [1]}, seven,
              [instead: [hd(until_then)]]}
           ) ==
             "#{changed}, but tomorrow at seven."

    # Somebody has taken this Thursday out of it, and now it rings then all the same.
    assert says(
             {:changed, eight, %{seven | except: [2]},
              [instead: until_then ++ [alarm(8, ~T[09:00:00])]]}
           ) ==
             "#{changed}, starting this Monday, but this Thursday at seven, and on Wednesday the 11th of February at nine. " <>
               "Until then, it stays at seven."
  end

  # "Change it to six", at half past six.
  test "success: when the new time is over today, the person hears that it still rings today" do
    six = alarm(1, ~T[06:00:00], each: @weekdays)
    seven = alarm(0, ~T[07:00:00], each: @weekdays)
    today = alarm(0, ~T[07:00:00])

    assert says({:changed, six, seven, [instead: [today]]}) ==
             "Alarm changed from seven to six in the morning, each weekday, starting tomorrow, but today at seven."

    assert AlarmWords.lines({:changed, six, seven, [instead: [today]]}) ==
             [
               {"Loft",
                "Changed from seven to six in the morning, each weekday, but today at seven"}
             ]
  end

  test "success: one that gets other days at the same time still rings on the old ones until then" do
    weekend = alarm(4, ~T[07:00:00], each: [6, 7])
    weekdays = alarm(1, ~T[07:00:00], each: @weekdays)
    [tomorrow | _later] = until_then = for days <- 1..3, do: alarm(days, ~T[07:00:00])

    for {instead, words, line} <- [
          {[tomorrow], ". It still rings tomorrow.", ", and still tomorrow"},
          {until_then, ". It still rings tomorrow, this Thursday, and this Friday.",
           ", and still tomorrow, this Thursday, and this Friday"},
          {until_then ++ for(days <- 6..9, do: alarm(days, ~T[07:00:00])),
           ". It still rings tomorrow, this Thursday, this Friday, this Monday, on Tuesday the 10th of February, and on two more days.",
           ", and still tomorrow, this Thursday, this Friday, this Monday, on Tuesday the 10th of February, and on two more days"},
          {[alarm(1, ~T[09:00:00])], ", but tomorrow at nine.", ", but tomorrow at nine"}
        ] do
      result = {:changed, weekend, weekdays, [instead: instead]}

      assert {words, says(result)} ==
               {words,
                "The alarm for seven in the morning now rings each Saturday and Sunday, and no longer each weekday" <>
                  words}

      assert AlarmWords.lines(result) ==
               [{"Loft", "Changed to seven in the morning, each Saturday and Sunday" <> line}]
    end
  end

  test "success: the person hears of one that still rings on a day that they have left out" do
    seven = alarm(2, ~T[07:00:00], each: @weekdays, except: [1])
    [six, half_past_nine] = [alarm(1, ~T[06:00:00]), alarm(1, ~T[09:30:00])]
    words = "Alarm set for seven in the morning, each weekday, but not tomorrow."

    assert says({:set, seven, [still: [six]]}) ==
             "#{words} The one for six tomorrow morning is still set."

    assert says({:set, seven, [still: [six, half_past_nine]]}) ==
             "#{words} The ones for six tomorrow morning, and half past nine tomorrow morning are still set."

    # The same message has set it.
    assert AlarmWords.sentences([{:set, six, []}, {:set, seven, [still: [six]]}]) ==
             ["Alarm set for six tomorrow morning.", words]
  end

  test "success: when that one repeats, the person hears that it is set, and for which of these days" do
    seven = alarm(3, ~T[07:00:00], each: @weekdays, except: [1, 2])
    each_day = &alarm(&1, &2, each: [1, 2, 3, 4, 5, 6, 7])
    six = &each_day.(&1, ~T[06:00:00])

    for {still, words} <- [
          {[six.(1)], "The one for six is still set, also tomorrow."},
          {[six.(1), six.(2)], "The one for six is still set, also tomorrow, and this Thursday."},
          # It looks like the new one, and still it is another one.
          {[alarm(1, ~T[07:00:00], each: @weekdays)],
           "The one for seven is still set, also tomorrow."},
          {[six.(1), each_day.(1, ~T[21:00:00]), six.(2)],
           "The one for six is still set, also tomorrow, and this Thursday. " <>
             "The one for nine in the evening is still set, also tomorrow."},
          {[six.(2), alarm(1, ~T[06:30:00])],
           "The one for half past six tomorrow morning is still set. The one for six is still set, also this Thursday."}
        ],
        do:
          assert(
            {words, says({:set, seven, [still: still]})} ==
              {words,
               "Alarm set for seven in the morning, each weekday, starting this Friday. #{words}"}
          )
  end

  # Somebody who asks wants to be sure of the morning.
  test "failure: the list says of each voice device why an alarm would not wake anybody" do
    late = alarm(0, ~T[07:00:00])
    eight = alarm(1, ~T[08:00:00])
    attic = alarm(1, ~T[08:00:00], room: "Attic", here?: false)

    for {note, words} <- [
          {{:away, eight}, "Its voice device does not answer now."},
          {{:silent, eight}, "Its sound is off now, so Orac turns it on when the alarm rings."},
          {{:gone, eight}, "Its voice device is gone, so it cannot ring."}
        ],
        do:
          assert(
            {note, says({:alarms, [eight], [note]})} ==
              {note, "One alarm is set, for eight tomorrow morning in Loft. #{words}"}
          )

    for {why, words} <- [
          away: "It has not rung yet, because its voice device does not answer.",
          cannot: "It has not rung yet, because its voice device could not."
        ],
        do:
          assert(
            {why, says({:alarms, [late], [{{:late, why}, late}]})} ==
              {why, "One alarm is set, for seven this morning in Loft. #{words}"}
          )

    for {note, words} <- [
          {{:away, attic}, "The voice device in Attic does not answer now."},
          {{:away, %{attic | room: nil}}, "The voice device does not answer now."},
          {{:silent, attic},
           "The sound of the voice device in Attic is off now, so Orac turns it on when the alarm rings."},
          {{:gone, attic}, "The voice device in Attic is gone, so no alarm rings there."},
          {{{:late, :away}, late},
           "The one for seven this morning has not rung yet, because its voice device does not answer."},
          {{{:late, :cannot}, late},
           "The one for seven this morning has not rung yet, because its voice device could not."}
        ],
        do:
          assert(
            {note, says({:alarms, [eight, attic], [note]})} ==
              {note,
               "Two alarms are set: eight tomorrow morning in Loft, and eight tomorrow morning in Attic. #{words}"}
          )

    assert says({:alarms, [eight, attic], [away: attic, away: attic]}) =~
             ~r/in Attic\. The voice device in Attic does not answer now\.$/

    # Each device has this one, and the person hears it once.
    assert says({:alarms, [eight, attic], [other_zone: eight, away: attic, other_zone: attic]}) =~
             ~r/in Attic\. Orac has another time zone than Home Assistant, so they can ring at the wrong time\. The voice device in Attic does not answer now\.$/
  end

  test "success: the list has each alarm with its room" do
    seven = alarm(1, ~T[07:00:00])
    weekdays = alarm(1, ~T[06:30:00], each: @weekdays)
    attic = alarm(1, ~T[08:00:00], room: "Attic", here?: false)

    assert says({:alarms, [seven], []}) ==
             "One alarm is set, for seven tomorrow morning in Loft."

    assert says({:alarms, [weekdays], []}) ==
             "One alarm is set, for half past six in the morning, each weekday, in Loft."

    assert says({:alarms, [weekdays, seven], []}) ==
             "Two alarms are set in Loft: half past six in the morning, each weekday, and seven tomorrow morning."

    assert says({:alarms, [seven, attic], []}) ==
             "Two alarms are set: seven tomorrow morning in Loft, and eight tomorrow morning in Attic."

    many = for hour <- 1..7, do: alarm(1, Time.new!(hour, 0, 0))

    assert says({:alarms, many, []}) ==
             "Seven alarms are set in Loft: one tomorrow morning, two tomorrow morning, three tomorrow morning, " <>
               "four tomorrow morning, five tomorrow morning, and two more."

    assert says(:none) == "No alarm is set."
  end

  # Orac can take the wrong one. The next one says it at once.
  test "success: what is gone has its name, and the next one does too" do
    seven = alarm(1, ~T[07:00:00])
    saturday = alarm(4, ~T[09:00:00])
    weekdays = alarm(2, ~T[07:00:00], each: @weekdays)
    attic = %{seven | room: "Attic", here?: false}

    for {result, words} <- [
          {{:cancelled, [seven], nil, 0},
           "Alarm for seven tomorrow morning cancelled. No alarm is set now."},
          {{:cancelled, [seven], saturday, 0},
           "Alarm for seven tomorrow morning cancelled. The next one is at nine on Saturday morning."},
          {{:cancelled, [seven], nil, 1},
           "Alarm for seven tomorrow morning cancelled. One more is set in another room."},
          {{:cancelled, [attic], nil, 2},
           "Alarm for seven tomorrow morning in Attic cancelled. Two more are set in other rooms."},
          {{:cancelled, [weekdays], nil, 0},
           "Alarm for seven in the morning, each weekday, cancelled. No alarm is set now."},
          {{:cancelled, [seven, weekdays], nil, 0}, "Two alarms cancelled. No alarm is set now."},
          # They can be somebody else's.
          {{:cancelled, [attic, %{saturday | here?: false}], nil, 0},
           "Two alarms cancelled, in Attic and Loft. No alarm is set now."},
          {{:skipped, [seven], [], weekdays},
           "No alarm tomorrow. The next one is at seven on Thursday morning."},
          {{:skipped, [seven], [], nil}, "No alarm tomorrow."},
          {{:skipped, [saturday], [], weekdays},
           "No alarm on Saturday. The next one is at seven on Thursday morning."},
          {{:skipped, [attic], [], %{weekdays | room: "Attic", here?: false}},
           "No alarm tomorrow in Attic. The next one is at seven on Thursday morning in Attic."},
          {{:no_alarm, [%{seven | room: nil}], [], weekdays},
           "No alarm tomorrow. The next one is at seven on Thursday morning."}
        ],
        do: assert({result, says(result)} == {result, words})
  end

  # "No alarm until Monday" is no such cancel. If Claude makes one of it, the person has to hear that the alarm is gone for good.
  test "success: of one that still rings on some days, the person hears that it does not ring after them" do
    weekdays = alarm(1, ~T[07:00:00], each: @weekdays)
    evening = alarm(1, ~T[21:00:00], each: [1, 2, 3, 4, 5, 6, 7])
    saturday = alarm(4, ~T[09:00:00], each: [6])
    monday = %{weekdays | except: [6]}
    tomorrow = %{weekdays | except: [1]}
    this_week = %{weekdays | except: [1, 2, 3]}

    for {gone, words} <- [
          {[tomorrow],
           "Alarm for seven in the morning, each weekday, cancelled. It still rings tomorrow, and then no more."},
          {[monday],
           "Alarm for seven in the morning, each weekday, cancelled. It still rings this Monday, and then no more."},
          {[%{this_week | here?: false}],
           "Alarm for seven in the morning, each weekday, in Loft, cancelled. " <>
             "It still rings tomorrow, this Thursday, and this Friday, and then no more."},
          {[%{weekdays | except: Enum.to_list(1..7)}],
           "Alarm for seven in the morning, each weekday, cancelled. It still rings tomorrow, this Thursday, " <>
             "this Friday, this Saturday, this Sunday, and on two more days, and then no more."},
          # "On one more day" would be longer than its name.
          {[%{weekdays | except: Enum.to_list(1..6)}],
           "Alarm for seven in the morning, each weekday, cancelled. It still rings tomorrow, this Thursday, " <>
             "this Friday, this Saturday, this Sunday, and this Monday, and then no more."},
          {[saturday, tomorrow],
           "Two alarms cancelled. The one for seven in the morning still rings tomorrow, and then no more."},
          {[%{evening | except: [2, 1]}, this_week],
           "Two alarms cancelled. They still ring tomorrow, this Thursday, and this Friday, and then no more."},
          {[tomorrow, saturday, %{evening | except: [1]}],
           "Three alarms cancelled. The ones for seven in the morning and nine in the evening still ring tomorrow, " <>
             "and then no more."}
        ] do
      # The next one is one of these days, so nobody has to hear of it once more.
      [days | _later] = gone |> Enum.flat_map(& &1.except) |> Enum.sort()
      next = %{alarm(days, ~T[07:00:00]) | days: days}
      assert {gone, says({:cancelled, gone, next, 0})} == {gone, words}
    end

    six = alarm(1, ~T[06:00:00])

    assert says({:cancelled, [monday], six, 0}) ==
             "Alarm for seven in the morning, each weekday, cancelled. It still rings this Monday, and then no more. " <>
               "The next one is at six tomorrow morning."

    # On that day, another one is the next one.
    assert says({:cancelled, [tomorrow], six, 0}) ==
             "Alarm for seven in the morning, each weekday, cancelled. It still rings tomorrow, and then no more. " <>
               "The next one is at six tomorrow morning."
  end

  # Else a person who said "but not on Fridays" is sure that it never rings again.
  test "success: of one that still rings on a day of each week, the person hears which one" do
    weekdays = alarm(1, ~T[07:00:00], each: @weekdays)
    evening = alarm(1, ~T[21:00:00], each: [1, 2, 3, 4, 5, 6, 7])
    on_fridays = %{weekdays | except: [{:each, 5}]}
    friday = alarm(3, ~T[07:00:00], each: [5])

    for {gone, next, words, lines} <- [
          {[on_fridays], friday,
           "Alarm for seven in the morning, each weekday, cancelled. It still rings each Friday. " <>
             "The next one is at seven on Friday morning.",
           ["seven in the morning, each weekday, but not on Fridays"]},
          {[%{weekdays | except: [{:each, 1}, {:each, 5}]}], friday,
           "Alarm for seven in the morning, each weekday, cancelled. It still rings each Monday and Friday. " <>
             "The next one is at seven on Friday morning.",
           ["seven in the morning, each weekday, but not on Mondays, or on Fridays"]},
          {[%{weekdays | except: [1, {:each, 5}]}], alarm(1, ~T[07:00:00]),
           "Alarm for seven in the morning, each weekday, cancelled. It still rings tomorrow, and each Friday.",
           ["seven in the morning, each weekday, but not tomorrow, or on Fridays"]},
          {[on_fridays, evening], friday,
           "Two alarms cancelled. The one for seven in the morning still rings each Friday. " <>
             "The next one is at seven on Friday morning.",
           [
             "seven in the morning, each weekday, but not on Fridays",
             "nine in the evening, each day"
           ]},
          {[on_fridays, %{evening | except: [{:each, 5}]}], friday,
           "Two alarms cancelled. They still ring each Friday. The next one is at seven on Friday morning.",
           [
             "seven in the morning, each weekday, but not on Fridays",
             "nine in the evening, each day, but not on Fridays"
           ]},
          {[on_fridays, %{evening | except: [1]}], alarm(1, ~T[21:00:00]),
           "Two alarms cancelled. The one for seven in the morning still rings each Friday. " <>
             "The one for nine in the evening still rings tomorrow, and then no more.",
           [
             "seven in the morning, each weekday, but not on Fridays",
             "nine in the evening, each day, but not tomorrow"
           ]}
        ] do
      result = {:cancelled, gone, next, 0}
      assert {words, says(result)} == {words, words}

      assert {lines, AlarmWords.lines(result)} ==
               {lines, for(line <- lines, do: {"Loft", "Cancelled: " <> line})}
    end
  end

  test "success: when another one still rings on that day, the person hears which one goes and which one stays" do
    seven = alarm(1, ~T[07:00:00])
    [nine, evening] = for time <- [~T[09:00:00], ~T[21:00:00]], do: alarm(1, time)
    this_evening = alarm(0, ~T[22:00:00])

    for {result, words} <- [
          {{:skipped, [seven], [nine], nine},
           "The alarm for seven does not ring tomorrow morning. The one for nine is still set."},
          {{:skipped, [seven], [evening], this_evening},
           "The alarm for seven does not ring tomorrow morning. The one for nine in the evening is still set. " <>
             "The next one is at ten tonight."},
          # A new one for that day can come before the yes to this.
          {{:skipped, [%{seven | here?: false}, %{seven | room: "Attic", here?: false}], [nine],
            nine},
           "Two alarms in Loft and Attic do not ring tomorrow. The one for nine is still set."},
          {{:no_alarm, [%{seven | here?: false}], [nine, evening], nine},
           "The alarm for seven in Loft does not ring tomorrow morning. " <>
             "The ones for nine and nine in the evening are still set."}
        ],
        do: assert({result, says(result)} == {result, words})
  end

  # "Cancel all alarms, and set one for seven": else they hear "No alarm is set now" in the middle.
  test "success: after several wishes in one message, only the last change says what is left" do
    [seven, eight, nine] =
      for hour <- 7..9, do: alarm(1, Time.new!(hour, 0, 0))

    thursday = alarm(2, ~T[07:00:00], each: @weekdays, except: [1])
    cancelled = {:cancelled, [seven, eight], nil, 0}

    for {results, words} <- [
          {[cancelled, {:set, nine, []}],
           "Two alarms cancelled. Alarm set for nine tomorrow morning."},
          {[{:cancelled, [seven], eight, 0}, {:cancelled, [eight], nil, 0}],
           "Alarm for seven tomorrow morning cancelled. Alarm for eight tomorrow morning cancelled. No alarm is set now."},
          {[{:skipped, [seven], [eight], eight}, {:cancelled, [eight], thursday, 0}],
           "The alarm for seven does not ring tomorrow morning. Alarm for eight tomorrow morning cancelled. " <>
             "The next one is at seven on Thursday morning."},
          {[{:skipped, [seven], [], thursday}, {:set, nine, []}],
           "The alarm for seven does not ring tomorrow morning. Alarm set for nine tomorrow morning."},
          {[{:skipped, [seven, eight], [], thursday}, {:set, nine, []}],
           "Two alarms do not ring tomorrow. Alarm set for nine tomorrow morning."},
          # Here the second one changes nothing.
          {[cancelled, :none], "Two alarms cancelled. No alarm is set now. No alarm is set."},
          {[{:cancelled, [seven], eight, 0}, {:already, eight, []}],
           "Alarm for seven tomorrow morning cancelled. The next one is at eight tomorrow morning. " <>
             "The alarm for eight tomorrow morning is set already."}
        ],
        do: assert({results, Enum.join(AlarmWords.sentences(results), " ")} == {results, words})
  end

  # "No alarms this week" comes as one wish for each day.
  test "success: the same for several days is one sentence" do
    seven = &alarm(&1, ~T[07:00:00])
    nine = &alarm(&1, ~T[09:00:00])
    in_the_loft = &%{&1 | here?: false}
    in_the_attic = &%{&1 | here?: false, room: "Attic"}
    skipped = &{:skipped, [&1], [], alarm(6, ~T[07:00:00])}
    weekdays = &alarm(&1, ~T[07:00:00], each: @weekdays)
    still = [{:others, [seven.(1)]}]

    for {results, words} <- [
          {[skipped.(seven.(1)), skipped.(seven.(2)), skipped.(seven.(3))],
           "No alarm tomorrow, on Thursday, or on Friday. The next one is at seven on Monday morning."},
          {[{:no_alarm, [seven.(0)], [], seven.(1)}, skipped.(seven.(1))],
           "No alarm today, or tomorrow. The next one is at seven on Monday morning."},
          {[skipped.(in_the_loft.(seven.(1))), skipped.(in_the_loft.(seven.(2)))],
           "No alarm in Loft tomorrow, or on Thursday. The next one is at seven on Monday morning."},
          {[skipped.(in_the_loft.(seven.(1))), skipped.(in_the_attic.(seven.(2)))],
           "The alarm for seven in Loft does not ring tomorrow morning. No alarm on Thursday in Attic. " <>
             "The next one is at seven on Monday morning."},
          # Another one rings on Thursday, and that is another sentence.
          {[skipped.(seven.(1)), {:skipped, [seven.(2)], [nine.(2)], nine.(2)}],
           "The alarm for seven does not ring tomorrow morning. The alarm for seven does not ring on Thursday morning. " <>
             "The one for nine is still set."},
          {[skipped.(seven.(1)), skipped.(seven.(2)), {:set, nine.(1), []}],
           "The alarm for seven in the morning does not ring tomorrow, or on Thursday. Alarm set for nine tomorrow morning."},
          {[skipped.(seven.(1)), skipped.(nine.(4)), {:set, nine.(1), []}],
           "The alarms do not ring tomorrow, or on Saturday. Alarm set for nine tomorrow morning."},
          {[
             skipped.(in_the_loft.(seven.(1))),
             skipped.(in_the_loft.(nine.(4))),
             {:set, nine.(1), []}
           ],
           "The alarms in Loft do not ring tomorrow, or on Saturday. Alarm set for nine tomorrow morning."},
          # "No alarm tomorrow, and none on Wednesday."
          {[skipped.(seven.(1)), {:no_alarm, [seven.(1)], [], alarm(6, ~T[07:00:00])}],
           "No alarm tomorrow. The next one is at seven on Monday morning."},
          # They have said it before, so no alarm goes now.
          {[
             {:no_alarm, [seven.(1)], [], alarm(6, ~T[07:00:00])},
             {:no_alarm, [seven.(2)], [], alarm(6, ~T[07:00:00])},
             {:set, nine.(1), []}
           ], "No alarm tomorrow, or on Thursday. Alarm set for nine tomorrow morning."},
          {for(days <- 1..7, do: skipped.(seven.(days))),
           "No alarm tomorrow, on Thursday, on Friday, on Saturday, on Sunday, or on two more days. " <>
             "The next one is at seven on Monday morning."},
          {for(days <- [2, 1], do: {:set, nine.(days), still}),
           "Two alarms set for nine in the morning: tomorrow, and on Thursday. The one for seven is still set."},
          {[{:set, seven.(1), []}, {:set, nine.(2), []}],
           "Alarm set for seven tomorrow morning. Alarm set for nine on Thursday morning."},
          {for(days <- 1..2, do: {:set, in_the_loft.(nine.(days)), [:away]}),
           "Two alarms set in Loft for nine in the morning: tomorrow, and on Thursday. Its voice device does not answer now."},
          {[{:set, in_the_loft.(nine.(1)), []}, {:set, in_the_attic.(nine.(2)), []}],
           "Alarm set for nine tomorrow morning in Loft. Alarm set for nine on Thursday morning in Attic."},
          {[{:set, weekdays.(1), []}, {:set, alarm(4, ~T[07:00:00], each: [6]), []}],
           "Alarm set for seven in the morning, each weekday, starting tomorrow. " <>
             "Alarm set for seven in the morning, each Saturday, starting this Saturday."},
          {for(days <- 1..2, do: {:moved, nine.(days), weekdays.(days + 1), days, []}),
           "Alarm changed to nine in the morning: tomorrow, and on Thursday. From Friday, it rings at seven again."},
          {for(days <- [1, 6], do: {:moved, nine.(days), weekdays.(2), days, []}),
           "Alarm changed to nine in the morning: tomorrow, and on Monday. On the other days, it rings at seven."},
          # Each of these is another alarm, another time or another room.
          {[
             {:moved, nine.(1), weekdays.(2), 1, []},
             {:moved, nine.(4), alarm(11, ~T[10:00:00], each: [6]), 4, []}
           ],
           "Alarm changed to nine tomorrow morning. From Thursday, it rings at seven again. " <>
             "Alarm changed to nine on Saturday morning. From Saturday the 14th of February, it rings at ten again."},
          {[
             {:moved, nine.(1), weekdays.(2), 1, []},
             {:moved, alarm(2, ~T[08:00:00]), weekdays.(3), 2, []}
           ],
           "Alarm changed to nine tomorrow morning. From Thursday, it rings at seven again. " <>
             "Alarm changed to eight on Thursday morning. From Friday, it rings at seven again."},
          {[
             {:moved, in_the_loft.(nine.(1)), weekdays.(2), 1, []},
             {:moved, in_the_attic.(nine.(2)), weekdays.(3), 2, []}
           ],
           "Alarm changed to nine tomorrow morning in Loft. From Thursday, it rings at seven again. " <>
             "Alarm changed to nine on Thursday morning in Attic. From Friday, it rings at seven again."},
          # These ring on other days than before.
          {[
             {:moved, nine.(4), weekdays.(1), 2, []},
             {:moved, nine.(5), weekdays.(1), 3, []}
           ],
           "Alarm set for nine on Saturday morning. The one for each weekday does not ring this Thursday. " <>
             "Alarm set for nine on Sunday morning. The one for each weekday does not ring this Friday."}
        ],
        do: assert({results, Enum.join(AlarmWords.sentences(results), " ")} == {results, words})
  end

  # "Wake me at seven every day this week", when one for each weekday is there.
  test "success: the person hears each sentence once" do
    weekdays = alarm(1, ~T[07:00:00], each: @weekdays)
    [saturday, sunday] = for days <- 4..5, do: alarm(days, ~T[07:00:00])

    results =
      List.duplicate({:already, weekdays, []}, 3) ++ [{:set, saturday, []}, {:set, sunday, []}]

    assert AlarmWords.sentences(results) == [
             "The alarm for seven in the morning, each weekday, is set already.",
             "Two alarms set for seven in the morning: on Saturday, and on Sunday."
           ]
  end

  test "success: right after a ring, the person hears whether it rings again" do
    seven = alarm(1, ~T[07:00:00])
    weekdays = alarm(2, ~T[07:00:00], each: @weekdays)

    for {result, words} <- [
          {{:snoozed, 540, nil, []}, "It rings again in nine minutes."},
          {{:snoozed, 540, "Loft", []}, "It rings again in nine minutes in Loft."},
          {{:snoozed, 540, "Loft", [:away]},
           "It rings again in nine minutes in Loft. Its voice device does not answer now."},
          {{:stopped, true, nil}, "It does not ring again."},
          {{:stopped, true, seven},
           "It does not ring again. The next one is at seven tomorrow morning."},
          {{:stopped, false, nil}, "The alarm has stopped."},
          {{:stopped, false, alarm(0, ~T[08:00:00])},
           "The alarm has stopped. The next one is at eight this morning."},
          {{:nothing_rings, [seven]},
           "No alarm rings now. The one for seven tomorrow morning is still set."},
          {{:nothing_rings, [%{weekdays | here?: false}]},
           "No alarm rings now. The one for seven in the morning, each weekday, in Loft, is still set."},
          {{:nothing_rings, [seven, weekdays]}, "No alarm rings now. Two are still set."},
          {{:rings_on, "Loft", nil},
           "It rings until somebody stops it at the voice device in Loft."},
          {{:rings_on, nil, nil}, "It rings until somebody stops it at the voice device."},
          {{:rings_on, "Loft", :not_again},
           "It rings until somebody stops it at the voice device in Loft, and then not again."},
          {{:rings_on, "Loft", 540},
           "It rings until somebody stops it at the voice device in Loft, and again in nine minutes."},
          {{:perhaps_rings, "Loft", nil, []},
           "If it still rings, stop it at the voice device in Loft."},
          {{:perhaps_rings, nil, nil, [seven]},
           "If it still rings, stop it at the voice device. The one for seven tomorrow morning is still set."},
          {{:perhaps_rings, "Loft", nil, [seven, weekdays]},
           "If it still rings, stop it at the voice device in Loft. Two are still set."},
          {{:perhaps_rings, "Loft", :not_again, []},
           "If it still rings, stop it at the voice device in Loft. It does not ring again."},
          {{:perhaps_rings, "Loft", 540, []},
           "If it still rings, stop it at the voice device in Loft. It rings again in nine minutes."}
        ],
        do: assert({result, says(result)} == {result, words})
  end

  # Somebody with several alarms has to hear which one it is.
  test "success: for one that repeats, Orac asks with its time, its next day and all its days" do
    weekdays = alarm(1, ~T[07:00:00], each: @weekdays)
    in_a_week = %{weekdays | rings: ~N[2026-02-10 07:00:00], days: 7, each: [2]}

    for {alarm, words} <- [
          {weekdays, "seven in the morning: only tomorrow, or each weekday?"},
          {%{weekdays | days: 0, rings: ~N[2026-02-03 21:00:00]},
           "nine in the evening: only today, or each weekday?"},
          {alarm(6, ~T[07:00:00], each: @weekdays),
           "seven in the morning: only on Monday, or each weekday?"},
          {alarm(4, ~T[09:00:00], each: [6, 7]),
           "nine in the morning: only on Saturday, or each Saturday and Sunday?"},
          {in_a_week,
           "seven in the morning: only on Tuesday the 10th of February, or each Tuesday?"},
          {%{weekdays | here?: false},
           "seven in the morning in Loft: only tomorrow, or each weekday?"},
          {%{weekdays | here?: false, room: nil},
           "seven in the morning: only tomorrow, or each weekday?"}
        ],
        do: assert(says({:which_days, alarm}) == "The alarm for " <> words)
  end

  test "success: with other days alone, Orac asks whether it is only these" do
    weekdays = alarm(1, ~T[07:00:00], each: @weekdays)

    for {alarm, each, words} <- [
          {weekdays, [6, 7], ": only each Saturday and Sunday, or each weekday too?"},
          {weekdays, [5, 6], ": only each Friday and Saturday, or each weekday too?"},
          {weekdays, [1], ": only each Monday, or still each weekday?"},
          {%{weekdays | here?: false}, [1], " in Loft: only each Monday, or still each weekday?"}
        ],
        do:
          assert(
            says({:only_these_days, alarm, each}) ==
              "The alarm for seven in the morning" <> words
          )
  end

  test "success: before one goes for good that still rings on some days, Orac asks whether it is only for a while" do
    weekdays = alarm(1, ~T[07:00:00], each: @weekdays)
    attic = %{weekdays | room: "Attic", here?: false}

    for {alarms, words} <- [
          {[weekdays], "The alarm for seven in the morning: only for a while, or for good?"},
          {[attic],
           "The alarm for seven in the morning in Attic: only for a while, or for good?"},
          {[weekdays, attic], "Only for a while, or for good?"}
        ],
        do: assert({words, says({:for_good, alarms})} == {words, words})
  end

  test "success: when it can be more than one, Orac asks" do
    [seven, eight] = for time <- [~T[07:00:00], ~T[08:00:00]], do: alarm(1, time)
    attic = %{eight | room: "Attic"}

    assert says({:which, [seven, eight]}) ==
             "Which one: seven tomorrow morning, or eight tomorrow morning?"

    assert says({:which, [seven, attic]}) ==
             "Which one: seven tomorrow morning in Loft, or eight tomorrow morning in Attic?"

    assert says({:which, List.duplicate(seven, 6)}) == "There are six alarms. Which one?"
    assert says({:which_room, ["Loft", "Attic"]}) == "Which room: Loft, or Attic?"
  end

  test "failure: when nothing is set, the person hears why" do
    for {trouble, words} <- [
          {:no_clock,
           "Orac does not know the time here, so it cannot set an alarm. Use the alarm of your phone."},
          {:no_device,
           "Only a voice device can ring, and this home has none. Use the alarm of your phone."},
          {{:none_in, "Cellar"}, "There is no voice device in Cellar, so the alarm is not set."},
          {:no_rooms,
           "The voice devices need a room in Home Assistant first, so the alarm is not set."},
          {{:cannot, nil}, "The voice device cannot ring, so the alarm is not set."},
          {{:cannot, "Loft"}, "The voice device in Loft cannot ring, so the alarm is not set."},
          {{:over, alarm(0, ~T[07:00:00])}, "Seven this morning is over already."},
          {{:over, alarm(-1, ~T[12:00:00])}, "Noon yesterday is over already."},
          {{:over, alarm(-2, ~T[07:00:00])},
           "Seven in the morning on Sunday the 1st of February is over already."},
          {{:too_far, 14}, "That is more than two weeks away, so nothing has changed."},
          {{:too_far, 366}, "That is more than a year away, so nothing has changed."},
          {{:only_once, alarm(1, ~T[07:00:00])},
           "The alarm for seven tomorrow morning does not repeat, so nothing has changed."},
          {:nothing_rang, "No alarm has just rung."},
          {:not_kept, "Orac cannot write the alarms down, so nothing has changed."},
          {:not_known, "The voice devices do not answer now, so the alarm is not set."},
          {:no_answer, "The alarms do not answer now."},
          {:perhaps_not_set, "The alarm may not be set."},
          {:perhaps_not_changed, "The alarm may not have changed."}
        ],
        do: assert({trouble, says({:error, trouble})} == {trouble, words})
  end

  test "success: for one that is not there, Claude has the word" do
    assert AlarmWords.sentences([{:not_there, [alarm(1, ~T[07:00:00])]}]) == []
  end

  test "success: a page has a line for each alarm that has changed, with its room" do
    seven = alarm(1, ~T[07:00:00])
    weekdays = alarm(2, ~T[07:00:00], each: @weekdays, room: "Attic")

    for {result, lines} <- [
          {{:set, seven, [:away]}, [{"Loft", "Set for seven tomorrow morning"}]},
          {{:changed, seven, alarm(1, ~T[06:00:00]), [:away]},
           [{"Loft", "Changed from six to seven tomorrow morning"}]},
          {{:changed, weekdays, %{weekdays | rings: ~N[2026-02-05 06:30:00]}, []},
           [{"Attic", "Changed from half past six to seven in the morning, each weekday"}]},
          {{:changed, %{weekdays | each: [1, 2], except: [6]}, weekdays, []},
           [
             {"Attic",
              "Changed to seven in the morning, each Monday and Tuesday, but not this Monday"}
           ]},
          {{:moved, alarm(1, ~T[08:00:00]), weekdays, 1, []},
           [{"Loft", "Changed to eight, only tomorrow morning"}]},
          {{:moved, alarm(4, ~T[08:00:00]), weekdays, nil, []},
           [{"Loft", "Set for eight on Saturday morning"}]},
          {{:moved, alarm(3, ~T[08:00:00], each: [5]), weekdays, nil, []},
           [{"Loft", "Set for eight in the morning, each Friday"}]},
          {{:moved, alarm(3, ~T[08:00:00], each: [5]), weekdays, nil,
            [instead: [alarm(1, ~T[06:00:00])]]},
           [{"Loft", "Set for eight in the morning, each Friday, but tomorrow at six"}]},
          {{:moved, alarm(4, ~T[08:00:00]), weekdays, 3, []},
           [
             {"Loft", "Set for eight on Saturday morning"},
             {"Attic", "The one for each weekday does not ring this Friday"}
           ]},
          {{:skipped, [%{weekdays | rings: ~N[2026-02-04 07:00:00], days: 1}], [seven], seven},
           [{"Attic", "Does not ring tomorrow"}]},
          {{:skipped, [seven, %{weekdays | rings: ~N[2026-02-04 07:00:00], days: 1}], [], nil},
           [
             {"Loft", "Cancelled: seven tomorrow morning"},
             {"Attic", "Does not ring tomorrow"}
           ]},
          {{:cancelled, [seven, weekdays], nil, 0},
           [
             {"Loft", "Cancelled: seven tomorrow morning"},
             {"Attic", "Cancelled: seven in the morning, each weekday"}
           ]},
          {{:cancelled, [%{weekdays | except: [6]}], nil, 0},
           [{"Attic", "Cancelled: seven in the morning, each weekday, but not this Monday"}]},
          {{:snoozed, 540, "Loft", []}, [{"Loft", "Rings again in nine minutes"}]},
          {{:rings_on, "Loft", 540}, [{"Loft", "Rings again in nine minutes"}]},
          {{:rings_on, "Loft", :not_again}, [{"Loft", "Does not ring again"}]},
          {{:perhaps_rings, "Loft", 540, []}, [{"Loft", "Rings again in nine minutes"}]},
          {{:perhaps_rings, "Loft", :not_again, []}, [{"Loft", "Does not ring again"}]},
          {{:stopped, true, seven}, [{nil, "Does not ring again"}]}
        ],
        do: assert({result, AlarmWords.lines(result)} == {result, lines})
  end

  test "success: where nothing has changed, a page has no line" do
    seven = alarm(1, ~T[07:00:00])

    for result <- [
          {:already, seven, []},
          {:alarms, [seven], []},
          {:no_alarm, [seven], [], nil},
          {:stopped, false, seven},
          {:nothing_rings, [seven]},
          {:rings_on, "Loft", nil},
          {:perhaps_rings, "Loft", nil, [seven]},
          {:which, [seven, seven]},
          {:which_days, seven},
          {:only_these_days, seven, [6, 7]},
          {:for_good, [seven]},
          {:which_room, ["Loft", "Attic"]},
          {:not_there, [seven]},
          :none,
          {:error, :no_device}
        ],
        do: assert({result, AlarmWords.lines(result)} == {result, []})
  end

  @no_words %{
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

  test "success: the question before a change has all that the person will get" do
    for {wish, room, words} <- [
          {[do: :set, time: ~T[07:00:00]], nil, "Set an alarm for seven in the morning"},
          {[do: :set, time: ~T[07:00:00], day: :tomorrow], "Loft",
           "Set an alarm for seven tomorrow morning in Loft"},
          {[do: :set, time: ~T[19:00:00], day: :today], nil,
           "Set an alarm for seven this evening"},
          {[do: :set, time: ~T[22:30:00], day: :today], nil,
           "Set an alarm for half past ten tonight"},
          {[do: :set, time: ~T[12:00:00], day: :tomorrow], nil, "Set an alarm for noon tomorrow"},
          {[do: :set, time: ~T[12:00:00], day: 6], nil, "Set an alarm for noon on Saturday"},
          {[do: :set, time: ~T[18:30:00], day: ~D[2026-02-14]], nil,
           "Set an alarm for half past six in the evening on Saturday the 14th of February"},
          {[do: :set, time: ~T[07:00:00], each: @weekdays], "Loft",
           "Set an alarm for seven in the morning, each weekday, in Loft"},
          {[do: :set, minutes: 20], "Loft", "Set an alarm in Loft that rings in 20 minutes"},
          {[do: :change, old_time: ~T[07:00:00], time: ~T[08:00:00]], nil,
           "Change the alarm for seven in the morning to eight in the morning"},
          {[do: :change, day: 7], "Loft", "Change the alarm in Loft to Sunday"},
          {[do: :change, old_day: 6, day: 7], nil, "Change the alarm for Saturday to Sunday"},
          {[do: :change, old_time: ~T[09:00:00], old_day: 6, day: 7, time: ~T[10:00:00]], "Loft",
           "Change the alarm for nine on Saturday morning in Loft to ten on Sunday morning"},
          {[do: :change, each: [6, 7]], nil, "Change the alarm to each Saturday and Sunday"},
          {[do: :change, each: [6, 7], only: false], nil,
           "Change the alarm to each Saturday and Sunday too"},
          {[do: :change, time: ~T[08:00:00], each: :all], "Loft",
           "Change the alarm in Loft to eight in the morning, each of its days"},
          {[do: :cancel, each: :all], "Loft", "Cancel the alarm for each of its days in Loft"},
          {[do: :cancel], "Loft", "Cancel the alarm in Loft"},
          {[do: :cancel, time: ~T[07:00:00]], nil, "Cancel the alarm for seven in the morning"},
          {[do: :cancel, day: :tomorrow], nil, "Cancel the alarm for tomorrow"},
          {[do: :cancel, each: @weekdays], "Loft", "Cancel the alarm for each weekday, in Loft"},
          {[do: :cancel_all], nil, "Cancel all alarms"},
          {[do: :cancel_all, day: :tomorrow], nil, "Cancel all alarms for tomorrow"},
          {[do: :cancel_all, each: @weekdays], "Loft",
           "Cancel all alarms for each weekday, in Loft"},
          # With days that are different.
          {[do: :set, time: ~T[07:00:00], each: @weekdays, but: [tomorrow: nil]], "Loft",
           "Set an alarm for seven in the morning, each weekday, in Loft, but not tomorrow"},
          {[
             do: :set,
             time: ~T[07:00:00],
             each: @weekdays,
             but: [{5, nil}, {:tomorrow, ~T[06:00:00]}]
           ], nil,
           "Set an alarm for seven in the morning, each weekday, but not this Friday, and tomorrow at six"},
          {[do: :set, time: ~T[07:00:00], each: @weekdays, from: 1, but: [{3, nil}]], nil,
           "Set an alarm for seven in the morning, each weekday, starting this Monday, but not on Wednesday"},
          {[do: :set, time: ~T[07:00:00], each: @weekdays, but: [{{:each, 5}, ~T[19:00:00]}]],
           nil,
           "Set an alarm for seven in the morning, each weekday, but on Fridays at seven in the evening"},
          {[do: :change, time: ~T[08:00:00], each: :all, from: ~D[2026-03-01]], nil,
           "Change the alarm to eight in the morning, each of its days, starting on Sunday the 1st of March"},
          {[do: :cancel, each: :all, but: [tomorrow: nil]], nil,
           "Cancel the alarm for each of its days, but not tomorrow"},
          {[do: :cancel, each: :all, from: :today, but: [tomorrow: nil]], nil,
           "Cancel the alarm for each of its days, for good, but not tomorrow"},
          {[do: :cancel_all, from: 5], "Loft", "Cancel all alarms in Loft, starting this Friday"},
          {[do: :cancel_all, from: :today, but: [tomorrow: nil]], nil,
           "Cancel all alarms, for good, but not tomorrow"},
          {[do: :stop], nil, "Stop the alarm"},
          {[do: :snooze], nil, "Set the alarm to ring again"},
          {[do: :snooze, minutes: 5], "Loft",
           "Set the alarm in Loft to ring again in five minutes"}
        ] do
      asks = AlarmWords.wish(Map.merge(@no_words, Map.new(wish)), room, @evening)
      assert {wish, asks} == {wish, words}
    end
  end

  # Else somebody says no to an alarm that is right.
  test "invariant: with a time and a day, the question has the words of the answer" do
    for {now, time, day, days, words} <- [
          {~N[2026-02-03 22:00:00], ~T[03:00:00], :today, 1, "three tomorrow morning"},
          {~N[2026-02-03 22:00:00], ~T[00:00:00], :today, 0, "midnight tonight"},
          {~N[2026-02-03 22:00:00], ~T[00:00:00], 5, 3, "midnight on Friday"},
          {~N[2026-02-03 01:00:00], ~T[07:00:00], :tomorrow, 0, "seven this morning"},
          {~N[2026-02-03 05:00:00], ~T[07:00:00], :tomorrow, 1, "seven on Wednesday morning"},
          {~N[2026-02-03 20:00:00], ~T[07:00:00], ~D[2026-02-04], 1, "seven tomorrow morning"},
          {~N[2026-02-03 20:00:00], ~T[07:00:00], 2, 7,
           "seven in the morning on Tuesday the 10th of February"}
        ] do
      wish = Map.merge(@no_words, %{do: :set, time: time, day: day})
      rings = alarm(days, time, early?: Spoken.early?(now))
      assert {now, AlarmWords.wish(wish, nil, now)} == {now, "Set an alarm for #{words}"}
      assert {now, says({:set, rings, []})} == {now, "Alarm set for #{words}."}
    end
  end

  test "success: a person hears which alarm never rang, and why" do
    seven = alarm(0, ~T[07:00:00])

    for {alarm, why, words} <- [
          {seven, :away,
           "The alarm for seven this morning did not ring, because its voice device did not answer."},
          {%{seven | here?: false}, :off,
           "The alarm for seven this morning in Loft did not ring, because Orac was not running then."},
          {alarm(-1, ~T[23:30:00]), :cannot,
           "The alarm for half past eleven last night did not ring, because its voice device could not."},
          {alarm(-4, ~T[07:00:00]), :clock,
           "The alarm for seven in the morning on Friday the 30th of January did not ring, because the clock of the house has changed."}
        ],
        do: assert({why, AlarmWords.missed({alarm, why})} == {why, words})
  end

  # The person has not named that room, so they hear which alarm it is.
  test "success: the question about alarms in another room names each room" do
    seven = alarm(1, ~T[07:00:00], here?: false)
    weekdays = %{seven | each: @weekdays}
    [cellar, nowhere] = for room <- ["Cellar", nil], do: %{seven | room: room}
    [soon, a_little_later] = for time <- [~T[21:05:00], ~T[21:09:00]], do: alarm(0, time)

    for {wish, alarms, words} <- [
          {[do: :cancel], [seven], "Cancel the alarm for seven tomorrow morning in Loft"},
          {[do: :cancel], [nowhere], "Cancel the alarm for seven tomorrow morning"},
          {[do: :cancel, each: @weekdays], [weekdays],
           "Cancel the alarm for seven in the morning, each weekday, in Loft"},
          {[do: :cancel], [soon, a_little_later],
           "Cancel the alarms for five past nine this evening, and nine minutes past nine this evening in Loft"},
          {[do: :stop], [soon], "Cancel the alarm for five past nine this evening in Loft"},
          {[do: :stop], [soon, a_little_later],
           "Cancel the alarms for five past nine this evening, and nine minutes past nine this evening in Loft"},
          {[do: :snooze, minutes: 120], [soon],
           "Change the alarm for five past nine this evening in Loft to ring in two hours"},
          {[do: :snooze, minutes: 9], [soon, a_little_later],
           "Change the alarms for five past nine this evening, and nine minutes past nine this evening in Loft to ring in nine minutes"},
          {[do: :change, time: ~T[08:00:00]], [seven],
           "Change the alarm for seven tomorrow morning in Loft to eight in the morning"},
          {[do: :change, time: ~T[08:00:00], day: :tomorrow], [weekdays],
           "Change the alarm for seven in the morning, each weekday, in Loft to eight tomorrow morning"},
          {[do: :change, time: ~T[08:00:00], each: @weekdays], [weekdays],
           "Change the alarm for seven in the morning, each weekday, in Loft to eight in the morning"},
          {[do: :change, each: [6, 7], only: false], [weekdays],
           "Change the alarm for seven in the morning, each weekday, in Loft to each Saturday and Sunday too"},
          {[do: :cancel_all], [seven, cellar, weekdays], "Cancel all alarms in Loft and Cellar"},
          {[do: :cancel_all, day: :tomorrow], [seven], "Cancel all alarms for tomorrow in Loft"},
          {[do: :cancel_all], [seven, nowhere], "Cancel all alarms"},
          {[do: :cancel_all, but: [tomorrow: nil]], [seven, cellar],
           "Cancel all alarms in Loft and Cellar, but not tomorrow"},
          {[do: :cancel, each: :all, from: 5], [weekdays],
           "Cancel the alarm for seven in the morning, each weekday, in Loft, starting this Friday"},
          {[do: :change, time: ~T[08:00:00], each: @weekdays, but: [tomorrow: ~T[09:00:00]]],
           [weekdays],
           "Change the alarm for seven in the morning, each weekday, in Loft to eight in the morning, but tomorrow at nine"}
        ] do
      wish = Map.merge(@no_words, Map.new(wish))
      assert {alarms, AlarmWords.wish_for(wish, alarms, @evening)} == {alarms, words}
    end
  end

  defp says(result) do
    [words] = AlarmWords.sentences([result])
    words
  end

  defp alarm(days, time, more \\ []) do
    Map.merge(
      %{
        rings: Day.at(Date.add(@today, days), time),
        days: days,
        early?: false,
        each: [],
        except: [],
        room: "Loft",
        here?: true
      },
      Map.new(more)
    )
  end
end
