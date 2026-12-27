defmodule Orac.TalkAboutAlarmsTest do
  use Orac.TalkCase, async: true

  alias Orac.{House, TestPuck}

  @seven alarm_call("set", %{"time" => "07:00"})
  @weekdays ~w(monday tuesday wednesday thursday friday)

  describe "in a home with no voice device" do
    @describetag pucks: %{}
    @no_device "Only a voice device can ring, and this home has none. Use the alarm of your phone."

    # What the person says at their phone, what Claude does then, and what they hear.
    for {words, call, answer} <- [
          {"Wake me at seven.", @seven, @no_device},
          {"Set an alarm for each weekday at seven.",
           alarm_call("set", %{"time" => "07:00", "every" => @weekdays}), @no_device},
          {"Wake me in twenty minutes.", alarm_call("set", %{"minutes" => 20}), @no_device},
          {"Which alarms are set?", alarm_call("list"), "No alarm is set."},
          {"Cancel all alarms.", alarm_call("cancel_all"), "No alarm is set."},
          {"Snooze.", alarm_call("snooze"), "No alarm has just rung."},
          {"Stop the alarm.", alarm_call("stop"), "No alarm is set."}
        ] do
      @tag words: words, call: call, answer: answer
      test "failure: a person hears so, by voice and on a page, and no alarm is set: #{words}",
           context do
        %{words: words, call: call, answer: answer} = context
        # After a call for all alarms, Claude goes on, and here it has nothing more to say.
        came = speaks(context, words, [[call], ""], nil)
        assert {came.hears, alarms(context)} == {{:says, answer}, []}

        came = writes(context, words, [[call]])
        assert {came.hears, alarms(context)} == {nil, []}
        assert [%{content: content}] = results(%{request: List.last(came.requests)})
        assert content =~ answer
      end
    end
  end

  test "failure: when Claude only cancels, and the person wants to be woken too, the new alarm is still set",
       context do
    each = alarm_call("set", %{"time" => "07:00", "every" => @weekdays})
    speaks(context, "Wake me at seven on weekdays.", [[each]])
    cancel = alarm_call("cancel", %{"day" => "friday"})
    nine = alarm_call("set", %{"time" => "09:00", "day" => "friday"})
    said = "No alarm on Friday, but wake me at nine that day."
    assert %{hears: {:says, answer}} = speaks(context, said, [[cancel], [nine]])
    assert answer =~ "Alarm set for nine on Friday morning."
    assert alarms(context) == ["Wed 07:00", "Fri 09:00"]
  end

  test "failure: when Claude forgets the timer beside an alarm, it is still set", context do
    ten = timer_call("start", %{"minutes" => 10})
    said = "Set an alarm for seven and a timer for ten minutes."
    came = speaks(context, said, [[@seven], [ten]])
    assert {:says, answer} = came.hears
    assert answer =~ "Timer set for ten minutes."

    assert {came.went_out, alarms(context)} ==
             {[{"Ten minutes", "HassStartTimer"}], ["Wed 07:00"]}
  end

  @tag home: %{"home/The Shed/lamp.device" => "type: light\nentity: light.lamp"}
  test "success: an alarm that is only the reason for an order needs no call", context do
    speaks(context, "Wake me at seven.", [[@seven]])
    say(context.house, {:state, "light.lamp", switched("light.lamp", "on")})
    House.rooms(context.house)

    lamp_off = press("home/the-shed", "home/the-shed/lamp", ["power_off"])
    came = speaks(context, "Turn off the lamp, my alarm is at seven.", [[lamp_off]])
    assert {came.hears, came.went_out} == {{:says, "Lamp off."}, [{"light.lamp", "turn_off"}]}
    assert length(came.requests) == 1
  end

  describe "an alarm that has just rung, with somebody in another room" do
    @describetag pucks: %{"bedside" => "The Den", "loft" => "The Barn"}
    @two_hours alarm_call("snooze", %{"minutes" => 120})

    setup context do
      nine = alarm_call("set", %{"time" => "21:00"})
      speaks(context, "Wake me at nine this evening.", [[nine]], "bedside")
      TestPuck.pass_for_alarms(context.alarms, 3_600_000)
      came = speaks(context, "Snooze.", [[alarm_call("snooze")]], "bedside")
      assert came.hears == {:says, "It rings again in nine minutes."}
      assert alarms(context) == ["Tue 21:09"]
      :ok
    end

    for {answer, there} <- [{"No.", ["Tue 21:09"]}, {"Yes.", ["Tue 23:00"]}] do
      @tag answer: answer, there: there
      test "invariant: they move it to a later time only after a yes: #{answer}", context do
        came = speaks(context, "Snooze for two hours.", [[@two_hours]], "loft")
        assert {{:asks, _question}, ["Tue 21:09"]} = {came.hears, alarms(context)}
        came = speaks(context, context.answer, [], "loft")
        assert {{:says, _done}, there} = {came.hears, alarms(context)}
        assert there == context.there
      end
    end

    for {answer, there} <- [no: ["Tue 21:09"], yes: ["Tue 23:00"]] do
      @tag answer: answer, there: there
      test "invariant: so it is on a page: #{answer}", context do
        came = writes(context, "Snooze for two hours", [[@two_hours]])
        assert {"" <> _question, ["Tue 21:09"]} = {came.hears, alarms(context)}
        touches(context, context.answer)
        assert alarms(context) == context.there
      end
    end

    test "success: beside it, a plain \"Snooze\" counts at once also after that", context do
      speaks(context, "Snooze for two hours.", [[@two_hours]], "loft")
      speaks(context, "Yes.", [], "loft")
      came = speaks(context, "Snooze.", [[alarm_call("snooze")]], "bedside")
      assert came.hears == {:says, "It rings again in nine minutes."}
      assert alarms(context) == ["Tue 21:09"]
    end

    # Claude takes ten for the morning, because people wake up then. What rings before that can be for somebody else in the room.
    for {words, answer, there} <- [
          {"I don't have to be up until ten.",
           "Alarm set for ten tonight in The Den. The one for nine minutes past nine in the evening is still set.",
           ["Tue 21:09", "Tue 22:00"]},
          {"Good night. I don't have to be up until ten.",
           "Alarm set for ten tomorrow morning in The Den. It rings again in nine minutes.",
           ["Tue 21:09", "Wed 10:00"]}
        ] do
      @tag words: words, answer: answer, there: there
      test "success: beside it, they can say until when they want to sleep: #{words}", context do
        ten = alarm_call("set", %{"time" => "10:00", "day" => "tomorrow"})
        came = speaks(context, context.words, [[ten]], "bedside")
        assert came.hears == {:says, context.answer}
        assert alarms(context) == context.there
      end
    end

    # "Tomorrow" can stand in their own words, or in the answer to these.
    for {words, answer} <- [
          {"What is the weather like tomorrow?", "It stays dry."},
          {"When does the sun rise?", "At half past seven tomorrow."}
        ] do
      @tag words: words, answer: answer
      test "invariant: right after words on tomorrow, that is about the next morning: #{words}",
           context do
        speaks(context, context.words, [context.answer], "bedside")
        ten = alarm_call("set", %{"time" => "10:00"})
        speaks(context, "I don't have to be up until ten.", [[ten]], "bedside")
        assert alarms(context) == ["Tue 21:09", "Wed 10:00"]
      end
    end

    # They are awake, and see for which half of the day Claude has taken it.
    test "invariant: on a page in the same room, the time of Claude counts", context do
      ten = alarm_call("set", %{"time" => "10:00"})
      writes(context, "I don't have to be up until ten.", [[ten]], "home/the-den")
      assert alarms(context) == ["Tue 21:09", "Wed 10:00"]
    end

    # Nobody can hear the answer to a question then.
    test "failure: with no Claude, they cannot let it ring later", context do
      came = speaks(context, "Snooze for two hours.", [{:error, :no_internet}], "loft")
      assert came.hears == {:trouble, "Claude cannot be reached."}
      assert alarms(context) == ["Tue 21:09"]
    end

    test "success: somebody beside it needs no Claude for that", context do
      came = speaks(context, "Snooze for two hours.", [], "bedside")
      assert {came.hears, came.requests} == {{:says, "It rings again in two hours."}, []}
      assert alarms(context) == ["Tue 23:00"]
    end

    test "failure: with no Claude, somebody beside it can still turn it off", context do
      came = speaks(context, "Turn off my alarm.", [{:error, :no_internet}], "bedside")
      assert came.hears == {:trouble, "It does not ring again. Claude cannot be reached."}
      assert alarms(context) == []
    end

    # What they say, what Claude does then, and when it rings.
    for {words, input, there} <- [
          {"Snooze the alarm in the Den for two hours.",
           %{"minutes" => 120, "room" => "home/the-den"}, ["Tue 23:00"]},
          {"Snooze for five minutes.", %{"minutes" => 5}, ["Tue 21:05"]}
        ] do
      @tag words: words, input: input, there: there
      test "success: nobody is asked who names the room, or makes it ring earlier: #{words}",
           context do
        came = speaks(context, context.words, [[alarm_call("snooze", context.input)]], "loft")
        assert {{:says, _done}, there} = {came.hears, alarms(context)}
        assert there == context.there
      end
    end
  end
end
