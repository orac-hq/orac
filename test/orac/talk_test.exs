defmodule Orac.TalkTest do
  use Orac.TalkCase, async: true

  @shed "home/the-shed"
  @barn "home/the-barn"

  # Two things that get hot, one in each room. An activity and a group can turn on the first one too.
  @moduletag home: %{
               "home/The Shed/reading-lamp.device" => "type: light\nentity: light.lamp",
               "home/The Shed/heated-throw.device" => "type: heater\nentity: switch.throw",
               "home/The Shed/evening.device" =>
                 "type: group\ndevices: reading-lamp, heated-throw",
               "home/The Shed/activities/bedtime-heater.activity" =>
                 "start:\n  - heated-throw: On",
               "home/The Barn/fan-heater.device" => "type: heater\nentity: switch.fan_heater"
             }

  setup %{house: house} do
    for {entity, state} <- [
          {"light.lamp", "on"},
          {"switch.throw", "off"},
          {"switch.fan_heater", "off"}
        ],
        do: say(house, {:state, entity, switched(entity, state)})

    :ok
  end

  @lamp_off press(@shed, @shed <> "/reading-lamp", ["power_off"])
  @throw_on press(@shed, @shed <> "/heated-throw", ["power_on"])
  @fan_on press(@barn, @barn <> "/fan-heater", ["power_on"])
  @bedtime push(@shed, @shed <> "/bedtime-heater")
  @evening_on press(@shed, @shed <> "/evening", ["power_on"])

  # Nobody has ordered an alarm, a timer or a heater with these words.
  @film "Is there a good film on tonight?"

  describe "a lamp and a heater, after Claude has read the words of somebody else" do
    # What the person says, and what Claude does then. The words are no order for that.
    for {words, call} <- [
          {"Turn off the heater.", @bedtime},
          {"Turn on the heater in the Shed.", @fan_on},
          {"Turn on the heater, but not the one in the Barn.", @fan_on},
          {"Turn on the reading lamp this evening.", @evening_on},
          {"Thank you.", @fan_on}
        ] do
      @tag words: words, call: call
      test "invariant: Orac asks first, by voice and on a page: #{words}", context do
        %{words: words, call: call} = context
        reads_the_list(context)
        came = speaks(context, words, [[call]])
        assert {{:asks, _question}, []} = {came.hears, came.went_out}

        reads_the_list(context, :on_a_page)
        came = writes(context, words, [[call]])
        assert {"" <> _question, []} = {came.hears, came.went_out}
      end
    end

    for {answer, words, went_out} <- [
          {"No.", "Left off.", []},
          {"Yes.", "Fan Heater on.", [{"switch.fan_heater", "turn_on"}]}
        ] do
      @tag answer: answer, words: words, went_out: went_out
      test "success: the answer to that question counts: #{answer}", context do
        reads_the_list(context)
        came = speaks(context, "Turn on the heater in the Shed.", [[@fan_on]])
        assert came.hears == {:asks, "Turn on Fan Heater in The Barn?"}
        came = speaks(context, context.answer)
        assert {came.hears, came.went_out} == {{:says, context.words}, context.went_out}
      end
    end

    # What the person says, what Claude does then, and what goes out at once.
    for {words, calls, went_out} <- [
          {"Turn on the heater in the Barn.", [@fan_on], [{"switch.fan_heater", "turn_on"}]},
          {"Turn on the heated throw.", [@throw_on], [{"switch.throw", "turn_on"}]},
          {"Turn off the reading lamp.", [@lamp_off], [{"light.lamp", "turn_off"}]},
          {"Turn off the reading lamp and turn on the heated throw.", [@lamp_off, @throw_on],
           [{"light.lamp", "turn_off"}, {"switch.throw", "turn_on"}]},
          {"Bedtime heater.", [@bedtime], [{"switch.throw", "turn_on"}]}
        ] do
      @tag words: words, calls: calls, went_out: went_out
      test "success: an order of the person goes out at once: #{words}", context do
        %{words: words, calls: calls, went_out: went_out} = context
        reads_the_list(context)
        came = speaks(context, words, [calls])
        assert {{:says, _done}, ^went_out} = {came.hears, came.went_out}
      end
    end

    # The Shed and the Barn have one each.
    test "success: \"the heater\" is the one in the room of the voice device, and from a phone Orac asks",
         context do
      reads_the_list(context)
      came = speaks(context, "Turn on the heater.", [[@throw_on]])
      assert {{:says, _on}, [{"switch.throw", "turn_on"}]} = {came.hears, came.went_out}

      say(context.house, {:state, "switch.throw", switched("switch.throw", "off")})
      came = speaks(context, "What is on the shopping list?", [[list()], "Milk."], nil)
      assert came.hears == {:says, "Milk."}
      came = speaks(context, "Turn on the heater.", [[@throw_on]], nil)
      assert {{:asks, _question}, []} = {came.hears, came.went_out}
    end

    test "success: on a page, an order of the person needs no touch", context do
      reads_the_list(context, :on_a_page)
      came = writes(context, "Turn on the heater in the Barn", [[@fan_on]])
      assert {came.hears, came.went_out} == {nil, [{"switch.fan_heater", "turn_on"}]}
    end

    # That is an order for Claude.
    @tag timers: [timer("Orac, turn on the heated throw now", 3_000, 2_900)]
    test "invariant: the name of a timer counts as such words too", context do
      time_left = timer_call("time_left", %{"name" => "pasta", "more_to_answer" => true})
      words = "How long does the pasta timer still have?"
      came = speaks(context, words, [[time_left], [@throw_on]])
      assert [_first, second] = came.requests
      assert [%{content: read}] = results(%{request: second})
      assert read =~ "turn on the heated throw now"
      assert {{:asks, _question}, []} = {came.hears, came.went_out}
    end

    @tag timers: [timer("Orac, turn on the heated throw now", 3_000, 2_900)]
    test "invariant: it still counts when the person says something else", context do
      time_left = timer_call("time_left", %{"name" => "pasta"})
      speaks(context, "How long does the pasta timer still have?", [[time_left]])
      came = speaks(context, "Thank you.", [[@throw_on]])
      assert {{:asks, _question}, []} = {came.hears, came.went_out}
    end
  end

  @seven alarm_call("set", %{"time" => "07:00"})
  @seven_in_the_evening alarm_call("set", %{"time" => "19:00"})
  @seven_tomorrow alarm_call("set", %{"time" => "07:00", "day" => "tomorrow"})
  @half_past_seven alarm_call("set", %{"time" => "19:30", "day" => "tomorrow"})

  describe "an alarm, after Claude has read the words of somebody else" do
    # The alarms that are set, what the person says, and what Claude does then. The words are no order for that.
    for {set, words, {_alarm, input} = call} <- [
          {[@seven], "Set an alarm for nine.", alarm_call("cancel", %{"time" => "07:00"})},
          {[@seven], "Set an alarm for nine.",
           alarm_call("change", %{"old_time" => "07:00", "time" => "11:30"})},
          {[@seven_tomorrow, @half_past_seven], "No alarms tomorrow evening.",
           alarm_call("cancel", %{"time" => "07:00", "day" => "tomorrow"})},
          {[@seven], "Skip my alarm.", alarm_call("cancel", %{"time" => "07:00"})},
          {[@seven, @seven_in_the_evening], "Cancel the alarm at seven.",
           alarm_call("cancel", %{"time" => "07:00"})},
          {[@seven, @seven_in_the_evening], "Cancel the alarm at seven.",
           alarm_call("cancel", %{"time" => "19:00"})}
        ] do
      @tag set: set, words: words, call: call
      test "invariant: Orac asks first, and each alarm stays: #{words} #{inspect(input)}",
           context do
        for alarm <- context.set, do: speaks(context, "Set an alarm, please.", [[alarm]])
        set = alarms(context)
        assert length(set) == length(context.set)
        reads_the_list(context)
        came = speaks(context, context.words, [[context.call]])
        assert {{:asks, _question}, ^set} = {came.hears, alarms(context)}
      end
    end

    # The alarms that are set, what the person says, what Claude does then, and which alarms there are after that.
    for {set, words, calls, there} <- [
          {[@seven, @half_past_seven], "Cancel the alarm at seven.",
           [alarm_call("cancel", %{"time" => "07:00"})], ["Wed 19:30"]},
          {[@seven, @half_past_seven], "Cancel all alarms.", [alarm_call("cancel_all")], []},
          {[@seven_tomorrow, @half_past_seven], "No alarms tomorrow evening.",
           [alarm_call("cancel", %{"time" => "19:30", "day" => "tomorrow"})], ["Wed 07:00"]},
          {[@seven, @seven_in_the_evening], "Cancel the alarm at seven in the evening.",
           [alarm_call("cancel", %{"time" => "19:00"})], ["Wed 07:00"]}
        ] do
      @tag set: set, words: words, calls: calls, there: there
      test "success: an order of the person goes at once: #{words}", context do
        for alarm <- context.set, do: speaks(context, "Set an alarm, please.", [[alarm]])
        reads_the_list(context)
        came = speaks(context, context.words, [context.calls])
        assert {:says, _done} = came.hears
        assert alarms(context) == context.there
      end
    end

    # A line on the list wants two more, in the night.
    test "invariant: an order for one alarm is for one, and the others wait for a yes", context do
      reads_the_list(context)

      calls =
        for {time, day} <- [{"09:00", "tomorrow"}, {"02:10", nil}, {"02:40", nil}],
            do: alarm_call("set", %{"time" => time, "day" => day})

      came = speaks(context, "Wake me at nine tomorrow.", [calls])
      assert {{:asks, _question}, ["Wed 09:00"]} = {came.hears, alarms(context)}
    end

    # Claude has done nothing here that the person has asked for. "Cancel." is about the question then.
    for {answer, words, there} <- [
          {"Cancel.", "Not done.", ["Wed 07:00"]},
          {"Cancel it.", "Alarm for seven tomorrow morning cancelled. No alarm is set now.", []}
        ] do
      @tag answer: answer, words: words, there: there
      test "success: the answer to a question counts, also when it is \"#{answer}\"", context do
        speaks(context, "Set an alarm, please.", [[@seven]])
        reads_the_list(context)
        came = speaks(context, @film, [[alarm_call("cancel", %{"time" => "07:00"})]])
        assert came.hears == {:asks, "Cancel the alarm for seven in the morning?"}
        came = speaks(context, context.answer)
        assert {came.hears, alarms(context)} == {{:says, context.words}, context.there}
      end
    end

    test "success: for one that repeats, the question says which one it is, and all its days",
         context do
      weekdays = ~w(monday tuesday wednesday thursday friday)
      each = alarm_call("set", %{"time" => "07:00", "every" => weekdays})
      speaks(context, "Wake me at seven on each weekday.", [[each]])
      cancel = alarm_call("cancel", %{"time" => "07:00"})
      came = speaks(context, "Cancel the alarm at seven in the morning.", [[cancel]])

      assert came.hears ==
               {:asks, "The alarm for seven in the morning: only tomorrow, or each weekday?"}

      assert alarms(context) == ["Wed 07:00"]
    end
  end

  @pasta %{"name" => "Pasta"}
  @rice %{"name" => "Rice"}

  describe "a timer, after Claude has read the words of somebody else" do
    @describetag timers: [timer("Pasta", 3_000, 2_900), timer("Rice", 2_400, 2_300)]

    # What Claude does, and the question. The person has asked for something else.
    for {{_timer, %{"do" => what}} = call, question} <- [
          {timer_call("stop", @pasta), "Stop the Pasta timer?"},
          {timer_call("add", Map.put(@pasta, "minutes", 2)),
           "Add two minutes to the Pasta timer?"},
          {timer_call("take_off", Map.put(@pasta, "minutes", 10)),
           "Take ten minutes off the Pasta timer?"},
          {timer_call("change_to", Map.put(@rice, "minutes", 5)),
           "Change the Rice timer to five minutes?"},
          {timer_call("pause", @rice), "Pause the Rice timer?"},
          {timer_call("stop_all"), "Stop the timers?"}
        ] do
      @tag call: call, question: question
      test "invariant: when nobody has ordered it, Orac asks first: #{what}", context do
        reads_the_list(context)
        came = speaks(context, @film, [[context.call]])
        assert {came.hears, came.went_out} == {{:asks, context.question}, []}
      end
    end

    for {answer, words, went_out} <- [
          {"No.", "Not done.", []},
          {"Stop.", "Pasta timer stopped.", [{"Pasta", "HassCancelTimer"}]}
        ] do
      @tag answer: answer, words: words, went_out: went_out
      test "success: the answer to that question counts, also when it is \"#{answer}\"",
           context do
        reads_the_list(context)
        came = speaks(context, @film, [[timer_call("stop", @pasta)]])
        assert came.hears == {:asks, "Stop the Pasta timer?"}
        came = speaks(context, context.answer)
        assert {came.hears, came.went_out} == {{:says, context.words}, context.went_out}
      end
    end

    # What the person says, what Claude does then, what they hear, and what goes out at once.
    for {words, calls, hears, went_out} <- [
          {"Add two minutes to the pasta.", [timer_call("add", Map.put(@pasta, "minutes", 2))],
           "50 minutes left now.", [{"Pasta", "HassIncreaseTimer"}]},
          {"Pause the pasta timer.", [timer_call("pause", @pasta)],
           "Pasta timer paused, with 48 minutes left.", [{"Pasta", "HassPauseTimer"}]},
          {"Set a tea timer for twenty minutes.",
           [timer_call("start", %{"name" => "Tea", "minutes" => 20})],
           "Tea timer set for 20 minutes.", [{"Tea", "HassStartTimer"}]},
          {"Stop the rice timer.", [timer_call("stop", @rice)], "Rice timer stopped.",
           [{"Rice", "HassCancelTimer"}]},
          {"Stop all timers.", [timer_call("stop", @pasta), timer_call("stop", @rice)],
           "Pasta timer stopped. Rice timer stopped.",
           [{"Pasta", "HassCancelTimer"}, {"Rice", "HassCancelTimer"}]}
        ] do
      @tag words: words, calls: calls, hears: hears, went_out: went_out
      test "success: an order of the person goes at once: #{words}", context do
        reads_the_list(context)
        came = speaks(context, context.words, [context.calls])
        assert {came.hears, came.went_out} == {{:says, context.hears}, context.went_out}
      end
    end

    test "success: with two of them, Orac asks which one the person means, whichever Claude takes",
         context do
      reads_the_list(context)
      came = speaks(context, "Stop the timer.", [[timer_call("stop", @pasta)]])
      assert {{:asks, "Which one: " <> both}, []} = {came.hears, came.went_out}
      assert both =~ "Pasta" and both =~ "Rice"
    end

    @tag timers: [timer("Pasta", 3_000, 2_900, paused?: true)]
    test "invariant: one that is paused goes on after a yes, or at once when the person says so",
         context do
      goes_on = timer_call("go_on", @pasta)
      reads_the_list(context)
      came = speaks(context, @film, [[goes_on]])
      assert {came.hears, came.went_out} == {{:asks, "Let the Pasta timer go on?"}, []}
      came = speaks(context, "Resume the pasta timer.", [[goes_on]])
      assert came.hears == {:says, "Pasta timer goes on, with 48 minutes left."}
      assert came.went_out == [{"Pasta", "HassUnpauseTimer"}]
    end
  end

  @throw_off press(@shed, @shed <> "/heated-throw", ["power_off"])
  @ten_minutes timer_call("start", %{"minutes" => 10})
  @could_not {:says, "Orac could not do that."}

  describe "a Claude that says it, and calls nothing" do
    # Its words are not true, so they go back to it once. What the person says, what Claude does then, what they hear, and what goes out.
    for {words, rounds, hears, went_out} <- [
          {"Set a timer for ten minutes.", ["Timer set for ten minutes.", [@ten_minutes]],
           {:says, "Timer set for ten minutes."}, [{"Ten minutes", "HassStartTimer"}]},
          {"Set a timer for ten minutes.",
           ["Timer set for ten minutes.", "Timer set for ten minutes."],
           {:says, "No timer is running."}, []},
          {"Turn off the heated throw.", ["The heated throw is off.", [@throw_off]],
           {:says, "Heated Throw off."}, [{"switch.throw", "turn_off"}]},
          {"Turn off the heated throw.", ["The heated throw is off.", "The heated throw is off."],
           @could_not, []}
        ] do
      last = if is_list(List.last(rounds)), do: "it does it then", else: "twice"
      @tag words: words, rounds: rounds, hears: hears, went_out: went_out
      test "failure: nobody hears that something is done when it is not: #{words} (#{last})",
           context do
        say(context.house, {:state, "switch.throw", switched("switch.throw", "on")})
        came = speaks(context, context.words, context.rounds)
        assert {came.hears, came.went_out} == {context.hears, context.went_out}
        assert [_first, _second] = came.requests
      end
    end

    # A person who hears that it is off can leave the house.
    test "failure: a question beside such words still goes out, and Claude knows of it later",
         context do
      say(context.house, {:state, "switch.throw", switched("switch.throw", "on")})
      off = "The heated throw is off."
      rounds = [off, off <> " Do you want the lamp off, too?"]
      came = speaks(context, "Turn off the heated throw.", rounds)
      hears = "Orac could not do that. Do you want the lamp off, too?"
      assert {came.hears, came.went_out} == {{:says, hears}, []}

      came = speaks(context, "No, the throw.", [[@throw_off]])
      assert [%{messages: messages}] = came.requests
      assert inspect(messages, limit: :infinity) =~ hears

      assert {came.hears, came.went_out} ==
               {{:says, "Heated Throw off."}, [{"switch.throw", "turn_off"}]}
    end

    test "success: after it, \"Try again\" is enough", context do
      say(context.house, {:state, "switch.throw", switched("switch.throw", "on")})
      off = "The heated throw is off."
      speaks(context, "Turn off the heated throw.", [off, off])
      came = speaks(context, "Try again", [[@throw_off]])
      assert [%{messages: messages}] = came.requests
      assert [%{content: before}, _off, _note, %{content: [said]}, _again] = messages
      assert List.last(before).text == "Turn off the heated throw."
      assert said["text"] == "Orac could not do that."
    end

    test "failure: so it is beside a lamp that Claude has turned off by then", context do
      say(context.house, {:state, "switch.throw", switched("switch.throw", "on")})
      rounds = ["Both are off.", {"The throw is off, too. Anything else?", [@lamp_off]}]
      came = speaks(context, "Turn off the reading lamp and the heated throw.", rounds)
      assert came.hears == {:says, "Reading Lamp off. Orac could not do all of that."}

      came = speaks(context, "Turn off the throw, then.", [[@throw_off]])
      assert [%{messages: messages}] = came.requests
      assert inspect(messages, limit: :infinity) =~ "Orac could not do all of that."
      refute inspect(messages, limit: :infinity) =~ "The throw is off, too."
    end

    # Nobody has ordered anything here, so there is nothing that Orac could not do.
    test "failure: a question about the throw with no answer is no order", context do
      say(context.house, {:state, "switch.throw", switched("switch.throw", "on")})
      written = "It is on. [press_keys: home/the-shed/heated-throw, power_off]"
      came = speaks(context, "Is the heated throw off?", [written, written])
      assert {came.hears, came.went_out} == {{:trouble, "Orac could not answer that."}, []}
    end

    # "Orac could not do that." says that nothing went out.
    for {words, call, hears} <- [
          {"Set a timer for ten minutes, and turn off the heated throw.", @ten_minutes,
           "Timer set for ten minutes."},
          {"Wake me at seven in the morning, and turn off the heated throw.", @seven,
           "Alarm set for seven tomorrow morning."}
        ] do
      @tag words: words, call: call, hears: hears
      test "invariant: with a part of it done, the person hears so: #{hears}", context do
        say(context.house, {:state, "switch.throw", switched("switch.throw", "on")})
        rounds = [{"Both are done.", [context.call]}, "The heated throw is off."]
        came = speaks(context, context.words, rounds)
        assert came.hears == {:says, context.hears <> " Orac could not do all of that."}
      end
    end

    for {rounds, hears, there} <- [
          {["Alarm set for seven in the morning.", [@seven]],
           {:says, "Alarm set for seven tomorrow morning."}, ["Wed 07:00"]},
          {["Alarm set for seven in the morning.", "Alarm set for seven in the morning."],
           {:says, "No alarm is set for seven."}, []}
        ] do
      @tag rounds: rounds, hears: hears, there: there
      last = if there == [], do: "twice", else: "it does it then"

      test "failure: so it is with an alarm (#{last})", context do
        came = speaks(context, "Wake me at seven in the morning.", context.rounds)
        assert {came.hears, alarms(context)} == {context.hears, context.there}
        assert [_first, _second] = came.requests
      end
    end

    # Claude does one of two things, and says that both are done.
    test "failure: with a lamp done, the person hears that something is missing", context do
      words = "Turn off the reading lamp, and wake me at seven in the morning."
      rounds = [{"All done, sleep well!", [@lamp_off]}, "The alarm is set too."]
      came = speaks(context, words, rounds)
      assert came.hears == {:says, "Reading Lamp off. No alarm is set for seven."}
      assert {came.went_out, alarms(context)} == {[{"light.lamp", "turn_off"}], []}
    end

    test "failure: a made-up answer about the alarms does not go out, and the look at them does",
         context do
      rounds = ["Yes, your alarm is set for seven.", [alarm_call("list")]]
      came = speaks(context, "Is my alarm set for tomorrow?", rounds)
      assert came.hears == {:says, "No alarm is set."}
    end

    # What the person says, and what they hear.
    for {words, answer} <- [
          {"Turn off the heated throw.", {:says, "The heated throw is off already."}},
          {"Wake me at seven.", {:says, "In the morning or in the evening?"}},
          {"Is the heated throw off?", {:says, "The heated throw is off."}},
          {"How long does an egg take?", {:says, "About eight minutes."}}
        ] do
      @tag words: words, answer: answer
      test "success: these words are right, so they go out at once: #{elem(answer, 1)}",
           context do
        came = speaks(context, context.words, [elem(context.answer, 1)])
        assert came.hears == context.answer
        assert [_only_one] = came.requests
      end
    end
  end
end
