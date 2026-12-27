defmodule Orac.Chat.OnlyWordsTest do
  use Orac.ChatCase, async: true

  alias Orac.Chat.{OnlyWords, Turn}

  @loft "home/the-loft"
  @house %{
    "home/The Loft/heater.device" => "type: heater\nentity: switch.loft_heater",
    "home/The Loft/lamp.device" => "type: light\nentity: light.loft_lamp",
    "home/The Loft/corner.device" => "type: group\ndevices: lamp, heater",
    "home/The Loft/tv.device" => "type: samsung-tv\nentity: media_player.loft_tv",
    "home/The Loft/activities/watch-tv.activity" => "remote: tv"
  }

  @wake_me alarm_call("set", %{"time" => "07:00"})
  @look alarm_call("list")
  @milk list(%{"add" => ["Milk"]})
  @lamp press(@loft, @loft <> "/lamp", ["power_on"])

  @which "You have two alarms, at seven and at eight. Which one?"

  # What becomes of an answer, and of the same words after Claude had them back.
  @at_once [:goes_out, :goes_out]
  @later [:goes_back, :goes_out]
  @never [:goes_back, :not_done]
  @rings [:goes_back, :ring_again]

  describe "an order for an alarm or a timer" do
    test "failure: with no call for it, nobody hears that it is done" do
      for {said, text} <- [
            {"Wake me at seven", "Alarm set for seven in the morning."},
            {"Orac, wake me at seven", "OK."},
            {"Wake me at seven", "Alarm set for seven. Anything else?"},
            {"Wake me at seven", "No problem, your alarm is set for seven."},
            {"Wake me at seven", "Your alarm stays set for seven."},
            {"Wake me at seven", "There is no school tomorrow, but I will wake you at seven."},
            {"Wake me at seven", "I cannot promise good weather, but your alarm is set."},
            {"Wake me at seven", "There is no need to worry."},
            {"Wake me at seven", "It is not a problem. Sleep well!"},
            {"It's late, so wake me in half an hour", "Sleep well!"},
            {"Can you set a timer for the eggs?", "Timer set."},
            {"Remind me at six to call Ada", "I'll remind you at six."},
            {"Cancel my alarm", "Alarm cancelled."},
            {"Stop the timer", "Done."},
            {"Add five minutes to the timer", "Added."},
            {"Set a timer for ten minutes", "Your timer is still running."},
            {"Set a timer for ten minutes", "A timer for ten minutes is running already."},
            {"Wake me at seven", "If you go to bed now, I'll wake you at seven."},
            {"Wake me at seven", "I haven't forgotten you. Sleep well!"}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @never})
    end

    test "failure: with an alarm for only one of two times, nobody hears that all is done" do
      for {said, called} <- [
            {"Wake me at seven and Ada at eight", [@wake_me]},
            {"Wake me at seven and Ada at eight", [alarm_call("set", %{"time" => "08:00"})]},
            {"Lamp on, and wake me at seven and Ada at eight", [@lamp, @wake_me]}
          ],
          do:
            assert(
              {said, called, both(said, "Both alarms are set.", called: called)} ==
                {said, called, @never}
            )
    end

    test "success: a question of Claude goes out at once, and so does what it cannot do" do
      for {said, text} <- [
            {"Wake me at seven", "In the morning or in the evening?"},
            {"Set an alarm", "At what time?"},
            {"Set an alarm on my phone for seven", "I cannot set an alarm on your phone."},
            {"Wake me at seven", "Sorry, I can't do that."},
            {"Cancel my alarm", "Which alarm should I cancel? Tell me its time or day."},
            {"Look up how long a roast takes, and set the timer",
             "I haven't set it yet, because I don't know the time. Once you've heard it, tell me, and I'll start the timer."},
            {"Look up how long a roast takes, and set the timer",
             "I can't see the time myself. Give me the minutes, and I'll set it."},
            {"Set an alarm for every other day",
             "I can't do that. I can set one for some weekdays, such as Monday, or for a date."},
            {"Set an alarm", "What time should it ring? I'll set it then."},
            {"I have to get up early",
             "When do you need to get up? Tell me, and I'll set an alarm for it."},
            {"I have to get up early",
             "What time do you need to get up? I'll set an alarm for it."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @at_once})
    end

    # Claude has to look before it can know that.
    test "success: when it says them again, a question behind other words goes out, and so does a no" do
      for {said, text} <- [
            {"Cancel my alarm", @which},
            {"Set an alarm", "Sure! At what time?"},
            {"Set a timer", "For how long? Say it, and the timer starts."},
            {"Wake me at seven, and turn the lamp on later",
             "When do you want the lamp on? I'll wake you as you said."},
            {"Wake me at seven, and turn the lamp on later",
             "When do you want the lamp on? I'll set your alarm for seven."},
            {"Cancel my alarm", "There is no alarm."},
            {"Cancel my alarm", "I can't find an alarm."},
            {"Cancel my alarm", "I can't do that. There is no alarm."},
            {"Stop the timer", "No timer is running."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @later})
    end

    test "success: after a call for it, each answer goes out" do
      for {said, call, text} <- [
            {"Wake me at seven", @wake_me, "Sleep well!"},
            {"Cancel my alarm", alarm_call("cancel"), "Alarm cancelled."},
            {"Set a timer for ten minutes", timer_call("start", %{"minutes" => 10}),
             "Timer set."},
            {"Remind me to buy milk", @milk, "Milk is on the list."}
          ],
          do: assert({said, both(said, text, called: [call])} == {said, @at_once})
    end

    test "failure: a call for something else is not enough, and neither is a look at the alarms" do
      for {said, call, text} <- [
            {"Lamp on, and wake me at seven", @lamp,
             "It is on, and your alarm is set for seven."},
            {"Remind me at six to buy milk", @milk, "I will remind you at six."},
            {"Cancel my alarm", @look, "Alarm cancelled."}
          ],
          do: assert({said, both(said, text, called: [call])} == {said, @never})
    end

    # Claude knows only what it has called for, and that was the timer.
    test "failure: so it is with an alarm beside a timer, and Claude cannot know that it is there" do
      ten = timer_call("start", %{"minutes" => 10})

      for said <- [
            "Set a timer for ten minutes, and wake me at seven",
            "Set a timer for ten minutes and wake me at seven, I have to catch a train"
          ],
          text <- ["", "Sleep well!", "Your alarm is already set for seven."] do
        assert {said, text, both(said, text, called: [ten])} == {said, text, @never}
        assert {said, text, both(said, text, called: [ten, @wake_me])} == {said, text, @at_once}
      end

      said = "Set a timer for ten minutes, and wake me at seven"
      assert both(said, "In the morning or in the evening?", called: [ten]) == @at_once
      assert both(said, "There is no alarm.", called: [ten]) == @later
    end

    test "failure: when only Claude speaks of an alarm beside a timer, that goes back once" do
      for {said, text, what_now} <- [
            {"I have to get up at seven, and set a timer for ten minutes",
             "Your alarm is set for seven.", @later},
            {"I have to get up at seven, and set a timer for ten minutes",
             "I'll wake you at seven.", @later},
            {"Set a timer for ten minutes, I need a nap", "I'll wake you in ten minutes.",
             @at_once},
            {"Set a timer for ten minutes", "It rings at ten past eight.", @at_once}
          ] do
        both = both(said, text, called: [timer_call("start", %{"minutes" => 10})])
        assert {said, text, both} == {said, text, what_now}
      end
    end

    test "success: after a look, Claude can say at once what it has seen" do
      for {said, text} <- [
            {"Cancel my alarm", @which},
            {"Cancel my alarm", "There is no alarm."},
            {"Is my alarm set?", "Yes, for seven."}
          ],
          do: assert({said, text, both(said, text, called: [@look])} == {said, text, @at_once})
    end

    test "success: so it can when it waits for the web, because it does not know the time yet" do
      search = search("When does the museum open?")
      said = "Look up when the museum opens, and wake me two hours before"
      text = "I can't see it from here. Tell me the time, and I'll set the alarm."
      assert both(said, text, called: [search]) == @at_once
      assert both(said, "Your alarm is set.", called: [search]) == @never
    end

    test "success: a person who says the same twice hears in the end that it is there already" do
      again = "Your ten-minute timer is already running."
      before = called(timer_call("start", %{"minutes" => 10}))
      assert both("Set a timer for ten minutes", again, before: before) == @later
      assert both("Set a timer for ten minutes", again) == @never

      again = "Your alarm is set for seven already."
      assert both("Wake me at seven", again, before: called(@wake_me)) == @later
      assert both("Wake me at seven", again) == @never
    end

    @two "Wake me at seven and Ada at eight"
    @both_already "Both alarms are set already."
    @for_ada_too alarm_call("set", %{"time" => "08:00"})

    # Who counts on an alarm that is not there sleeps on. So it does not matter that Claude has set another one before, or a timer.
    test "failure: an \"already\" for an alarm is not enough when none is there at that time" do
      ten = timer_call("start", %{"minutes" => 10})
      six = alarm_call("set", %{"time" => "06:00"})
      no_eight = alarm_call("cancel", %{"time" => "08:00"})
      nine = alarm_call("change", %{"old_time" => "08:00", "time" => "09:00"})
      none = alarm_call("cancel_all")

      for {said, text, before} <- [
            {"Wake me at seven", "Your alarm is set for seven already.", [six]},
            {"Wake me at seven", "Your alarm is set for seven already.", [ten]},
            {@two, @both_already, [@wake_me]},
            {@two, @both_already, [ten, six]},
            {@two, @both_already, [@wake_me, @for_ada_too, no_eight]},
            {@two, @both_already, [@wake_me, @for_ada_too, nine]},
            {@two, @both_already, [@wake_me, @for_ada_too, none]}
          ] do
        both = both(said, text, before: Enum.flat_map(before, &called/1))
        assert {said, before, both} == {said, before, @never}
      end
    end

    test "success: with one there for each time, it goes out in the end" do
      seven = alarm_call("change", %{"old_time" => "06:00", "time" => "07:00"})
      no_nine = alarm_call("cancel", %{"time" => "09:00"})

      for before <- [
            [@wake_me, @for_ada_too],
            [@for_ada_too, seven],
            [@wake_me, @for_ada_too, no_nine]
          ] do
        both = both(@two, @both_already, before: Enum.flat_map(before, &called/1))
        assert {before, both} == {before, @later}
      end
    end

    # The one from before can be for another day. When it is not, the app says so itself, and then nothing is missing.
    test "failure: beside a call for one of two alarms, it is not enough for the other one" do
      for text <- [@both_already, "The one for eight is still set."],
          before <- [[], called(@for_ada_too)] do
        both = both(@two, text, called: [@wake_me], before: before)
        assert {text, before, both} == {text, before, @never}
      end
    end

    test "success: a timer says nothing of an alarm, so one from before counts beside it" do
      said = "Set a timer for ten minutes, and wake me at seven"
      ten = timer_call("start", %{"minutes" => 10})
      again = "Your alarm is set for seven already."
      assert both(said, again, called: [ten], before: called(@wake_me)) == @later
      assert both(said, again, called: [ten]) == @never
    end

    # The list of the app says it for certain, also when Claude has set the other one before.
    test "invariant: after a look at the alarms, only what stands in the list counts" do
      for {called, listed, both} <- [
            {[@look], [~T[07:00:00], ~T[08:00:00]], @later},
            {[@look, @wake_me], [~T[08:00:00]], @later},
            {[@look], [~T[07:00:00]], @never},
            {[@look, @wake_me], [~T[06:00:00]], @never},
            {[@look, @wake_me], [], @never}
          ],
          text <- [@both_already, "The one for eight is still set."] do
        more = [called: called, did: [listed(listed)], before: called(@for_ada_too)]
        assert {called, listed, text, both(@two, text, more)} == {called, listed, text, both}
      end
    end

    test "success: what was there before the order goes out in the end, after a look" do
      for {said, call, text, did} <- [
            {"Set a timer for ten minutes", timer_call("time_left"), "One is running already.",
             []},
            {"Wake me at seven", @look, "Your alarm is still set for seven.",
             [listed([~T[07:00:00]])]}
          ],
          do: assert({said, both(said, text, called: [call], did: did)} == {said, @later})
    end
  end

  # The words of Claude are true when it has looked. When it says them again, they stay, because the person has ordered nothing.
  describe "a question about an alarm or a timer" do
    test "success: with no look, the words go back once" do
      for {said, text} <- [
            {"Is my alarm set for tomorrow?", "Yes, for seven."},
            {"Tell me when my alarm rings", "At seven."},
            {"How long is left?", "Four minutes."},
            {"When do I have to get up?", "Your alarm rings at seven."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @later})
    end
  end

  describe "an alarm that nobody has ordered in so many words" do
    test "failure: with no call in the conversation, nobody hears that it is set" do
      for {said, text} <- [
            {"I have to get up at seven", "I'll wake you at seven."},
            {"I have to get up at seven", "Sleep well. Your alarm is at seven."},
            {"We're getting up at seven", "I'll wake you at seven."},
            {"We are getting up at seven", "I'll wake you at seven."},
            {"My alarm clock is broken", "No worries, an alarm is set."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @never})
    end

    test "success: after a call for one, the words go back once, because they can be true" do
      for {said, text} <- [
            {"I have to leave at eight", "Your alarm is set for seven."},
            {"I have to leave at eight", "OK, eight it is."}
          ],
          do: assert({text, both(said, text, before: called(@wake_me))} == {text, @later})
    end

    test "success: after thanks, they stay, and so they do when nothing changes" do
      for {said, text} <- [
            {"Thanks, good night", "You're welcome. Your alarm is set for seven."},
            {"I don't know yet", "All right, it stays at seven."},
            {"Hmm", "The alarm stays as it is."}
          ],
          do: assert({text, both(said, text, before: called(@wake_me))} == {text, @at_once})
    end
  end

  describe "a time with nothing beside it" do
    test "failure: right after a call for an alarm or a timer, it is an order for that" do
      for {said, call, text} <- [
            {"Make it six", @wake_me, "OK, six it is."},
            {"No, at half past six", @wake_me, "All right."},
            {"On Friday too", @wake_me, "Done."},
            {"Make it ten minutes", timer_call("start", %{"minutes" => 5}), "Sure."}
          ],
          do: assert({said, both(said, text, before: called(call))} == {said, @never})
    end

    test "failure: so is the answer to a question of Claude about one" do
      for {first, question, said} <- [
            {"Wake me", "At what time?", "At seven"},
            {"Wake me", "At what time?", "At midday"},
            {"Good night", "Good night. Shall I wake you tomorrow?", "At seven"},
            {"I am tired", "Shall I wake you at seven?", "Yes, please"}
          ] do
        before = [message(:user, first), message(:assistant, question)]
        both = both(said, "Sleep well!", before: before, said_before: [first])
        assert {question, both} == {question, @never}
      end
    end

    test "success: a yes to anything else is none, eg to what the app has said of a call" do
      for before <- [
            called(@wake_me),
            [message(:user, "I am cold"), message(:assistant, "Shall I turn on the heater?")]
          ] do
        assert {before, both("Yes", "Sleep well!", before: before)} == {before, @at_once}
      end
    end

    test "success: it is none after anything else" do
      for {before, first} <- [
            {called(@lamp), "Lamp on"},
            {called(@wake_me) ++ called(@lamp), "Lamp on"},
            {[message(:user, "…"), message(:assistant, "How bright?")], "Make the lamp brighter"},
            {[], nil}
          ] do
        both = both("Make it half", "OK.", before: before, said_before: List.wrap(first))
        assert {before, both} == {before, @at_once}
      end
    end
  end

  describe "right after a ring" do
    test "failure: with no call for more sleep, it rings again all the same" do
      for said <- ["I need a little more sleep", "Snooze", "Lamp on, and snooze"],
          called <- [[], [@lamp], [@look]] do
        both = both(said, "Sleep well!", rang?: true, called: called)
        assert {said, called, both} == {said, called, @rings}
      end
    end

    @ada_and_me "Wake Ada at half past seven, I don't have to be up until nine"
    @for_ada alarm_call("set", %{"time" => "07:30"})
    @for_me alarm_call("set", %{"time" => "09:00"})
    @at_seven [rang?: true, said_at: ~N[2026-02-04 07:00:00]]

    test "failure: an alarm for one of two people is not enough for the other one" do
      for call <- [@for_ada, @for_me] do
        both = both(@ada_and_me, "Sleep well!", [called: [call]] ++ @at_seven)
        assert {call, both} == {call, @never}
      end
    end

    test "success: with one for each of them, the answer goes out at once" do
      both = both(@ada_and_me, "Sleep well!", [called: [@for_ada, @for_me]] ++ @at_seven)
      assert both == @at_once
    end

    # Who is half asleep hears no question, and no "I can't do that".
    test "failure: for a sleepy person, nothing counts but a call" do
      for said <- [
            "Ten more",
            "Again in ten",
            "Not yet",
            "Leave me alone",
            "In a bit",
            "I'm so tired, give me a moment",
            "Is it OK if I sleep a bit longer?",
            "Is there time for ten more minutes?"
          ],
          text <- ["OK.", "Sleep well!", "Ten more of what?", "Sorry, I can't do that."],
          do: assert({said, text, both(said, text, rang?: true)} == {said, text, @rings})
    end

    # Nobody can know all words for that.
    test "failure: when only the words of Claude let them sleep, it rings again too" do
      for said <- ["My head hurts", "My head hurts, OK?", "Come back when the sun is up"],
          text <- ["Sleep well!", "OK, ten more minutes.", "No problem, rest a little."],
          do: assert({said, text, both(said, text, rang?: true)} == {said, text, @rings})
    end

    test "success: a word that can be for anything counts only right after the ring" do
      lamp = called(@lamp)

      for said <- ["Ten more", "Not yet", "In a bit"],
          do: assert({said, both(said, "OK.", rang?: true, before: lamp)} == {said, @at_once})

      asks = [message(:user, "Hello"), message(:assistant, "Shall the alarm ring again?")]

      for before <- [called(alarm_call("snooze")), asks],
          do: assert(both("Ten more", "OK.", rang?: true, before: before) == @rings)

      assert both("Ten more minutes", "OK.", rang?: true, before: lamp) == @rings
    end

    test "success: an answer about something else goes out at once" do
      weather = {"weather", %{}}

      for {said, called, text} <- [
            {"Will it rain later?", [weather], "Yes, until nine."},
            {"Good morning, what's the weather later?", [weather], "It rains until nine."},
            {"How many minutes does an egg take?", [], "About six minutes."},
            {"Turn on the lamp for ten minutes", [@lamp], "It is on."},
            {"Turn on the lamp, I'll be down in five minutes", [@lamp], "It is on."},
            {"Turn on the lamp", [@lamp], "It is on. Sleep well!"},
            {"Good morning", [], "Good morning! Did you sleep well?"},
            {"Thanks", [], "You're welcome. Sleep well!"},
            {"Great, thanks a lot", [], "You're welcome. Sleep well!"},
            {"Did I sleep well?", [], "I hope that you had a good sleep."},
            {"No need to wake me again", [], "All right, sleep well!"},
            {"You don't have to wake me again.", [], "OK, sleep as long as you like."},
            {"My head hurts", [], "Do you want to sleep a bit longer?"},
            {"Wait, what time is it?", [], "It is nine o'clock."},
            {"I'm not tired", [], "Good morning!"}
          ],
          do: assert({said, both(said, text, rang?: true, called: called)} == {said, @at_once})
    end

    test "success: what answers a question about something else is no wish for more sleep" do
      for {said, place, what_now} <- [
            {"Ten minutes", :first, @rings},
            {"Ten minutes", :later, @rings},
            {"Ten minutes", :answer, @at_once},
            {"Not yet", :first, @rings},
            {"Not yet", :later, @at_once},
            {"Not yet", :answer, @at_once},
            {"Let me sleep", :answer, @rings}
          ] do
        both = both(said, "OK.", rang?: true, place: place)
        assert {said, place, both} == {said, place, what_now}
      end
    end

    test "failure: an order for a timer lets nothing ring again" do
      for said <- [
            "Set a timer for ten minutes.",
            "Give the pasta timer two more minutes",
            "Remind me in ten minutes to feed the cat."
          ],
          text <- ["Timer set for ten minutes.", "Sleep well!"],
          do: assert({said, text, both(said, text, rang?: true)} == {said, text, @never})
    end

    test "success: only where a ring says what becomes of an answer, the app has to look for one" do
      for {said, text, what_now} <- [
            {"Ten more", "OK.", [:did_it_ring?, :did_it_ring?]},
            {"My head hurts", "Sleep well!", [:did_it_ring?, :did_it_ring?]},
            {"What time is it?", "Nine o'clock.", @at_once},
            {"Wake me at seven", "Sleep well!", @never}
          ],
          do: assert({said, both(said, text, rang?: nil)} == {said, what_now})
    end

    test "success: a call that lets it ring again is enough" do
      for call <- [
            alarm_call("snooze"),
            alarm_call("set", %{"time" => "21:30"}),
            alarm_call("set", %{"time" => "02:00"}),
            alarm_call("set", %{"minutes" => 20}),
            alarm_call("change", %{"time" => "20:30"}),
            timer_call("add", %{"minutes" => 5}),
            timer_call("start", %{"minutes" => 20, "name" => "Nap"})
          ] do
        both = both("I need a little more sleep", "Sleep well!", rang?: true, called: [call])
        assert {call, both} == {call, @at_once}
      end
    end

    # It is eight in the evening here, and eight is over then.
    test "success: the alarm until which they want to sleep is enough, however far away it is" do
      said = "I don't have to be up until eight. Will it rain?"
      eight = alarm_call("set", %{"time" => "08:00"})
      assert both(said, "It stays dry.", rang?: true, called: [eight]) == @at_once
    end

    # A timer that ends wakes nobody, and neither does an alarm for tomorrow. Claude can leave the day out. It is eight in the evening here.
    test "failure: a call that lets nothing ring soon is not enough" do
      for {said, call} <- [
            {"Stop the timer, and let me sleep a bit longer", timer_call("stop")},
            {"Pause the timer, I need a little more sleep", timer_call("pause")},
            {"Cancel my alarm for eight, and let me sleep a bit longer",
             alarm_call("cancel", %{"time" => "08:00"})},
            {"Set an alarm for six tomorrow, and let me sleep a bit longer",
             alarm_call("set", %{"time" => "06:00", "day" => "tomorrow"})},
            {"Set an alarm for six tomorrow, and let me sleep a bit longer",
             alarm_call("set", %{"time" => "06:00"})},
            {"Wake me at eight each day, and let me sleep a bit longer",
             alarm_call("set", %{"time" => "20:00", "every" => ["tuesday", "wednesday"]})},
            {"Set a timer for three hours for the roast, and let me sleep a bit longer",
             timer_call("start", %{"minutes" => 180, "name" => "Roast"})},
            {"Set a timer for ten hours, and let me sleep a bit longer",
             timer_call("start", %{"minutes" => 600})}
          ] do
        both = both(said, "Sleep well!", rang?: true, called: [call])
        assert {said, both} == {said, @rings}
      end
    end

    test "success: an alarm that Claude turns off can be the one that has rung" do
      for call <- [alarm_call("stop"), alarm_call("cancel")] do
        both = both("Stop the alarm, I want to sleep", "", rang?: true, called: [call])
        assert {call, both} == {call, @at_once}
      end
    end

    test "failure: another alarm that is missing does not ring by itself" do
      both = both("Wake me at seven tomorrow", "Sleep well!", rang?: true)
      assert both == @never
    end

    test "success: with no ring before it, there is nothing to snooze" do
      for said <- ["I need a little more sleep", "Snooze"],
          do: assert({said, both(said, "Sleep well!")} == {said, @at_once})
    end

    test "success: who is awake hears each answer" do
      for {said, text} <- [
            {"How long did I sleep?", "I do not know that."},
            {"I'm awake", "Good morning."}
          ],
          do: assert({said, both(said, text, rang?: true)} == {said, @at_once})
    end
  end

  # A person can leave the house, and believe that it is off.
  describe "the Off of something that gets hot" do
    test "failure: while it is on, nobody hears that it is off" do
      for {said, text} <- [
            {"Turn off the heater", "The heater is off."},
            {"Heater off, please", "Done."},
            {"Turn off the heater", "The heater is still off."},
            {"Turn off the heater", "The heater is not on."},
            {"Turn off the corner", "All off."}
          ],
          do: assert({said, both(said, text)} == {said, @never})
    end

    # Orac does nothing later by itself. So it is still on at that time too.
    test "failure: behind an alarm or a timer it is the same" do
      alarm = {"alarm", %{"do" => "set", "time" => "07:00"}}
      timer = {"timer", %{"do" => "start", "minutes" => 60}}

      for {said, call} <- [
            {"Wake me at seven and turn off the heater", alarm},
            {"Wake me at seven. And turn off the heater.", alarm},
            {"Set a timer for an hour, then turn off the heater", timer}
          ] do
        both = both(said, "That is set, and the heater is off.", called: [call])
        assert {said, both} == {said, @never}
      end
    end

    test "success: beside a reminder, a wish is no order" do
      alarm = {"alarm", %{"do" => "set", "time" => "18:00"}}
      said = "I need to turn off the heater, remind me at six"
      assert both(said, "I will remind you at six.", called: [alarm]) == @at_once
    end

    test "success: a call that turns it off is enough, also one for a group with it" do
      for call <- [
            press(@loft, @loft <> "/heater", ["power_off"]),
            press(@loft, @loft <> "/corner", ["power_off"])
          ] do
        both = both("Turn off the heater", "The heater is off.", called: [call])
        assert {call, both} == {call, @at_once}
      end
    end

    test "failure: a call for anything else is not" do
      for call <- [
            press(@loft, @loft <> "/lamp", ["power_off"]),
            press(@loft, @loft <> "/heater", ["power_on"]),
            # That is for the TV.
            push(@loft, @loft <> "/off")
          ] do
        both = both("Turn off the heater", "The heater is off.", called: [call])
        assert {call, both} == {call, @never}
      end
    end

    test "success: once it is off, Claude can say so" do
      both = both("Turn off the heater", "The heater is off already.", rooms: rooms("off"))
      assert both == @at_once
    end

    test "success: a lamp that is still on shows by itself" do
      assert both("Turn off the lamp", "The lamp is off.") == @at_once
    end
  end

  test "success: every other answer goes out at once" do
    for {said, text} <- [
          {"What time is it?", "It is eight o'clock."},
          {"Will it rain tomorrow?", "Yes, from seven in the morning."},
          {"Turn on the lamp", "It is on already."},
          {"Good night", "Good night! Sleep well."},
          {"Who wrote The Lord of the Rings?", "J. R. R. Tolkien did."},
          {"Remind me what the film was called", "It was Alien."},
          {"Is the smoke alarm on?", "It is on."},
          {"I am tired", "Then sleep well. I can wake you at seven, if you like."},
          {"Good night", "Good night! Just say when I should wake you."},
          {"Turn off the lamp in ten minutes",
           "I can turn it off now, or set a ten-minute timer to remind you."},
          {"I am tired", "If you tell me the time, I'll wake you."},
          {"I am tired", "Once you have a time, I'll wake you."},
          {"What can you do?",
           "I can turn on lamps, set alarms and timers, and tell you the weather."},
          {"Tell me about Saturn", "It is a giant planet, and it has bright rings of ice."}
        ],
        do: assert({said, text, both(said, text)} == {said, text, @at_once})
  end

  # A bell rings too. So the words go back only once.
  test "success: a story with an alarm in it goes out in the end" do
    for {said, text} <- [
          {"Tell me about Big Ben", "It is a great bell in Westminster, and it rings each hour."},
          {"I love the sound of bells", "Me too. The one here is old, and it rings on Sundays."},
          {"I am bored", "Once upon a time, the alarm rang at midnight in the fire station."}
        ],
        do: assert({said, text, both(said, text)} == {said, text, @later})
  end

  # There, each change has a line of its own.
  test "invariant: on a page, all words of Claude stay" do
    assert both("Wake me at seven", "Alarm set for seven.", person: {:page, @loft}) == @at_once
  end

  defp both(said, text, more \\ []) do
    {called, more} = Keyword.pop(more, :called, [])
    {rooms, more} = Keyword.pop(more, :rooms, rooms("on"))
    {before, more} = Keyword.pop(more, :before, [])
    {person, more} = Keyword.pop(more, :person, {:voice, @loft})

    turn = Turn.new(before, person, [%{type: "text", text: said}])
    turn = struct!(turn, [said: said, said_at: ~N[2026-02-03 20:00:00], rang?: false] ++ more)
    turn = Turn.with_orders(turn, rooms)
    turn = if called == [], do: turn, else: Turn.take(turn, blocks(called), rooms)
    false = Enum.any?(turn.called, &(&1.act == :wrong))

    for sent_back? <- [false, true],
        do: OnlyWords.what_now(%{turn | text: text, sent_back?: sent_back?}, rooms)
  end

  # What the app says after a look at the alarms.
  defp listed(times) do
    alarms =
      for time <- times,
          do: %{
            rings: NaiveDateTime.new!(~D[2026-02-04], time),
            days: 1,
            early?: false,
            each: [],
            except: [],
            room: nil,
            here?: true
          }

    {@look, {:alarm, if(alarms == [], do: :none, else: {:alarms, alarms, []})}}
  end

  # The part of a conversation in which Claude has made this call.
  defp called(call) do
    [
      message(:user, "…"),
      %{role: "assistant", content: blocks([call])},
      %{role: "user", content: [%{type: "tool_result", tool_use_id: "call_1", content: "Done."}]}
    ]
  end

  defp message(:user, text), do: %{role: "user", content: [%{type: "text", text: text}]}

  defp message(:assistant, text),
    do: %{role: "assistant", content: [%{"type" => "text", "text" => text}]}

  # The rooms with each thing on, or with each thing off.
  defp rooms(on_or_off), do: @house |> plans() |> rooms_that_say(&switched(&1, on_or_off))
end
