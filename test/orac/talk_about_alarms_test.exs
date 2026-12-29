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

  # Orac then looks at the timers itself. That changes nothing, so nobody has to say yes to it, also after words of somebody else.
  test "failure: when Claude only says that a timer is set, the person hears that none runs, also after the shopping list",
       context do
    reads_the_list(context)
    it_is_set = "The timer is set."
    came = speaks(context, "Set a timer for ten minutes.", [it_is_set, it_is_set])
    assert came.hears == {:says, "No timer is running."}
  end

  describe "two alarms in one sentence, of which Claude sets only one" do
    @said "Wake me at seven and Ada at eight."
    @missing "No alarm is set for eight."

    @eight alarm_call("set", %{"time" => "08:00"})

    test "failure: Claude hears which one is missing, and the person hears nothing of that",
         context do
      came = speaks(context, @said, [[@seven], [@eight]])
      assert {:says, answer} = came.hears
      refute answer =~ @missing
      assert alarms(context) == ["Wed 07:00", "Wed 08:00"]
      assert [_first, %{messages: messages}] = came.requests
      note = List.last(messages).content |> List.last() |> Map.fetch!(:text)
      assert note =~ "set an alarm for eight now"
    end

    # Claude has called for one alarm, so it knows nothing of another one.
    for answer <- [
          "Both alarms are set.",
          "Both alarms are set already.",
          "The one for eight is still set."
        ] do
      @tag answer: answer
      test "failure: when Claude forgets it again, the person hears for which time there is none: #{answer}",
           context do
        came = speaks(context, @said, [[@seven], context.answer])
        assert came.hears == {:says, "Alarm set for seven tomorrow morning. " <> @missing}
        assert alarms(context) == ["Wed 07:00"]
      end
    end

    # The person can answer it, so it has to stay in the conversation too.
    test "failure: a question of Claude goes out behind that, and nothing else that it says",
         context do
      question = "Which room is Ada in?"
      came = speaks(context, @said, [[@seven], "Both alarms are set. " <> question])

      assert came.hears ==
               {:says, "Alarm set for seven tomorrow morning. #{@missing} #{question}"}

      came = speaks(context, "In the attic.", ["All right."])
      assert [%{messages: messages}] = came.requests
      assert inspect(messages, limit: :infinity) =~ question
      refute inspect(messages, limit: :infinity) =~ "Both alarms are set."
    end

    @both "Both alarms are set already."

    # Claude calls nothing at all here, and it knows of the one for seven.
    test "failure: with only one from before, nobody hears that both are there", context do
      speaks(context, "Wake me at seven.", [[@seven]])
      came = speaks(context, @said, [@both, @both])

      assert came.hears ==
               {:says, @missing <> " The one for seven tomorrow morning is still set."}

      assert alarms(context) == ["Wed 07:00"]
      assert [_first, _second] = came.requests
    end

    test "failure: neither does somebody when Claude has looked at the alarms", context do
      speaks(context, "Wake me at six.", [[alarm_call("set", %{"time" => "06:00"})]])
      came = speaks(context, @said, [[alarm_call("list")], @both])
      one = "One alarm is set, for six tomorrow morning."
      assert came.hears == {:says, one <> " No alarm is set for seven or eight."}
    end

    # The app knows only after its call for the first one that the other one is there.
    test "success: with one from before, a call for the other one is enough, also in the second answer",
         context do
      speaks(context, "Wake me at eight.", [[@eight]])
      came = speaks(context, @said, [@both, {"Both are set.", [@seven]}])

      assert came.hears ==
               {:says,
                "Alarm set for seven tomorrow morning. The one for eight is still set. Both are set."}

      assert alarms(context) == ["Wed 07:00", "Wed 08:00"]
      assert [_first, _second] = came.requests
    end

    test "success: with both of them from before, the person hears which ones are set", context do
      speaks(context, @said, [[@seven, @eight]])
      two = "Two alarms are set: seven tomorrow morning, and eight tomorrow morning."
      in_full = "Wake me at seven in the morning and Ada at eight in the morning."

      for said <- [@said, in_full], answer <- [@both, "Both alarms are set.", "All done."] do
        came = speaks(context, said, [answer, answer])
        assert {said, answer, came.hears} == {said, answer, {:says, two}}
      end

      assert alarms(context) == ["Wed 07:00", "Wed 08:00"]
    end

    # Who counts on Orac for nine would sleep on.
    test "failure: so does somebody who can sleep on for longer than another person", context do
      said = "I don't have to be up until nine tomorrow, but wake Ada at seven."
      came = speaks(context, said, [[@seven], "Ada's alarm is set."])
      words = "Alarm set for seven tomorrow morning. No alarm is set for nine."
      assert came.hears == {:says, words}
    end

    @nine alarm_call("set", %{"time" => "09:00"})
    @from_eight_to_nine alarm_call("change", %{"old_time" => "08:00", "time" => "09:00"})

    # The app itself says that the other one is still set.
    test "success: one that is there already is not missing, and nobody asks Claude", context do
      speaks(context, @said, [[@seven, @eight]])
      said = "Wake Ada at seven in the morning and me at nine tomorrow."
      came = speaks(context, said, [[@nine]])
      words = "Alarm set for nine tomorrow morning. The ones for seven and eight are still set."
      assert came.hears == {:says, words}
      assert length(came.requests) == 1
    end

    # With a dash, Claude says something to itself.
    test "invariant: nobody hears a note of Claude to itself then", context do
      speaks(context, @said, [[@seven, @eight]])
      said = "Wake Ada at seven in the morning and me at nine tomorrow."
      note = "The one for Ada is there, so only the other one is left.\n\n-"
      came = speaks(context, said, [{note, [@nine]}])
      words = "Alarm set for nine tomorrow morning. The ones for seven and eight are still set."
      assert came.hears == {:says, words}
    end

    # After a change, it says that only when Claude calls for it.
    test "success: beside a change, Claude is asked for it, and it stays one alarm", context do
      speaks(context, @said, [[@seven, @eight]])
      rounds = [[@from_eight_to_nine], [@seven]]
      came = speaks(context, "Wake Ada at seven and me at nine.", rounds)

      words =
        "Alarm changed from eight to nine tomorrow morning. The alarm for seven tomorrow morning is set already."

      assert came.hears == {:says, words}
      assert alarms(context) == ["Wed 07:00", "Wed 09:00"]
    end

    test "success: one that takes the place of the other is enough", context do
      came = speaks(context, "Wake me at seven. Wake me at eight instead, please.", [[@eight]])
      assert came.hears == {:says, "Alarm set for eight tomorrow morning."}
      assert length(came.requests) == 1
    end

    # That one is not the one that the person means.
    for {there, said, call, missing} <- [
          {%{"time" => "19:00"}, "Wake Ada at seven and me at nine.", @nine, @seven},
          {%{"time" => "07:00", "every" => ["wednesday"]},
           "Wake me at nine tomorrow and Ada at seven on Friday.", @nine,
           alarm_call("set", %{"time" => "07:00", "day" => "friday"})},
          {%{"time" => "07:00"}, "Wake me at nine, and Ada at seven in the barn.", @nine,
           alarm_call("set", %{"time" => "07:00", "room" => "home/the-barn"})}
        ] do
      @tag there: alarm_call("set", there), said: said, call: call, missing: missing
      @tag pucks: %{"puck" => "The Den", "loft" => "The Barn"}
      @tag home: %{"home/The Barn/lamp.device" => "type: light\nentity: light.lamp"}
      test "failure: one in the evening, on another day, or in another room does not count: #{said}",
           context do
        speaks(context, "Set an alarm.", [[context.there]])
        came = speaks(context, context.said, [[context.call], [context.missing]])
        assert length(came.requests) == 2
        assert length(alarms(context)) == 3
      end
    end

    test "failure: a wrong word of something else beside the calls still goes back", context do
      said = "Set a timer for ten minutes. I have to be up at seven."
      ten = timer_call("start", %{"minutes" => 10})
      came = speaks(context, said, [{"I'll wake you at seven.", [ten]}, [@seven]])
      assert length(came.requests) == 2
      assert alarms(context) == ["Wed 07:00"]
    end

    test "invariant: what Claude has said wrongly of it does not stay in the conversation",
         context do
      speaks(context, @said, [[@seven], "Both alarms are set."])
      came = speaks(context, "Thank you.", ["You're welcome."])
      assert [%{messages: messages}] = came.requests
      assert inspect(messages, limit: :infinity) =~ "Ada at eight"
      refute inspect(messages, limit: :infinity) =~ "Both alarms are set."
    end
  end

  # Orac says of an alarm only what its own book says, whatever Claude says.
  describe "a Claude that says twice that an alarm is set, and calls nothing" do
    @is_set "Your alarm is set for seven."

    # What is set before, what the person says, and what they hear.
    for {there, said, hears} <- [
          {[], "Wake me at seven.", "No alarm is set for seven."},
          {[%{"time" => "08:00"}], "Wake me at seven.",
           "No alarm is set for seven. The one for eight tomorrow morning is still set."},
          {[%{"time" => "08:00"}, %{"time" => "09:00"}], "Wake me at seven.",
           "No alarm is set for seven. Two others are still set."},
          {[%{"time" => "07:00", "day" => "friday"}], "Wake me at seven.",
           "One alarm is set, for seven on Friday morning."},
          {[%{"time" => "07:00"}], "Wake me at seven in the evening.",
           "One alarm is set, for seven tomorrow morning."},
          {[], "I have to get up at seven.", "No alarm is set."},
          {[%{"time" => "08:00"}], "Is my alarm set for seven?",
           "One alarm is set, for eight tomorrow morning."},
          {[%{"time" => "08:00"}], "Cancel my alarm.",
           "One alarm is set, for eight tomorrow morning."}
        ] do
      @tag there: for(alarm <- there, do: alarm_call("set", alarm)), said: said, hears: hears
      test "failure: the person hears what is set: #{said} (#{length(there)}: #{hears})",
           context do
        for call <- context.there, do: speaks(context, "Set an alarm.", [[call]])
        before = alarms(context)
        came = speaks(context, context.said, [@is_set, @is_set])
        assert {came.hears, alarms(context)} == {{:says, context.hears}, before}
        assert [_first, _second] = came.requests
      end
    end

    # Only then does it make the call after "Then set it".
    test "success: Claude knows what the person has heard", context do
      speaks(context, "Wake me at seven.", [@is_set, "I have set it now."])
      came = speaks(context, "Then set it.", [[@seven]])
      assert [%{messages: messages}] = came.requests
      assert inspect(messages, limit: :infinity) =~ "No alarm is set for seven."
      refute inspect(messages, limit: :infinity) =~ "I have set it now."
      assert came.hears == {:says, "Alarm set for seven tomorrow morning."}
    end

    test "failure: with a timer, they hear what runs, and with both, they hear of both",
         context do
      ten = "Set a timer for ten minutes"
      runs = "Your timer is running."
      came = speaks(context, ten <> ".", [runs, runs])
      assert {came.hears, came.went_out} == {{:says, "No timer is running."}, []}
      came = speaks(context, ten <> ", and wake me at seven.", [runs, runs])
      assert came.hears == {:says, "No timer is running. No alarm is set for seven."}
    end

    test "success: what no list of the app can answer, they hear from Claude", context do
      words = "Set the timer for twelve minutes."
      came = speaks(context, "How long do I set the timer for rice?", [words, words])
      assert came.hears == {:says, words}
      assert [_first, _second] = came.requests
    end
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

    test "failure: who sleeps on beside an alarm for somebody else gets one of their own",
         context do
      [half_past_nine, ten] =
        for time <- ["21:30", "22:00"], do: alarm_call("set", %{"time" => time})

      said = "Wake Ada at half past nine, I don't have to be up until ten."
      came = speaks(context, said, [[half_past_nine], [ten]], "bedside")
      assert {:says, _answer} = came.hears
      assert ["Tue 21:30", "Tue 22:00"] = alarms(context) -- ["Tue 21:09"]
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

  describe "an alarm that has just rung in two rooms" do
    @describetag pucks: %{"bedside" => "The Den", "loft" => "The Barn"}
    @describetag home: %{
                   "home/The Den/lamp.device" => "type: light\nentity: light.lamp",
                   "home/The Barn/lamp.device" => "type: light\nentity: light.other_lamp"
                 }

    setup context do
      nine = alarm_call("set", %{"time" => "21:00"})
      for puck <- ["bedside", "loft"], do: speaks(context, "Wake me at nine.", [[nine]], puck)
      TestPuck.pass_for_alarms(context.alarms, 3_600_000)
      speaks(context, "Stop.", [[alarm_call("stop")]], "bedside")
      speaks(context, "Cancel all alarms.", [[alarm_call("cancel_all")]], "bedside")
      :ok
    end

    # Orac takes these words for a wish for more sleep when Claude does not answer. But this person is up, and somebody else sleeps in
    # the other room.
    test "failure: with no Claude, \"Leave me alone\" lets none ring again", context do
      came = speaks(context, "Leave me alone.", [{:error, :no_internet}], "bedside")
      assert {came.hears, alarms(context)} == {{:trouble, "Claude cannot be reached."}, []}
    end

    test "success: a plain wish still counts for their own", context do
      came = speaks(context, "Snooze.", [], "bedside")
      assert came.hears == {:says, "It rings again in nine minutes."}
      assert alarms(context) == ["Tue 21:09"]
    end
  end
end
