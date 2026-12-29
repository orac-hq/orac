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
  @looks [:goes_back, {:looks, [:alarm]}]
  @looks_for_a_timer [:goes_back, {:looks, [:timer]}]
  @rings [:goes_back, :ring_again]

  # Claude knows only what it has called for. So with no call, the app looks itself in the end which ones are set.
  describe "an order for an alarm or a timer" do
    test "failure: with no call for an alarm, nobody hears that it is set" do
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
            {"Wake me at seven", "If you go to bed now, I'll wake you at seven."},
            {"Wake me at seven", "I haven't forgotten you. Sleep well!"},
            {"Wake me at seven", "There is no alarm."},
            {"It's late, so wake me in half an hour", "Sleep well!"},
            {"Remind me at six to call Ada", "I'll remind you at six."},
            {"Cancel my alarm", "Alarm cancelled."},
            {"Cancel my alarm", "There is no alarm."},
            {"Cancel my alarm", "I can't find an alarm."},
            {"Cancel my alarm", "I can't do that. There is no alarm."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @looks})
    end

    test "failure: with no call for a timer, nobody hears that it runs or that it does not" do
      for {said, text} <- [
            {"Can you set a timer for the eggs?", "Timer set."},
            {"Stop the timer", "Done."},
            {"Stop the timer", "No timer is running."},
            {"Add five minutes to the timer", "Added."},
            {"Set a timer for ten minutes", "Your timer is still running."},
            {"Set a timer for ten minutes", "A timer for ten minutes is running already."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @looks_for_a_timer})
    end

    test "failure: a reminder with no time can be either of the two, and so it is for two orders" do
      for {said, text} <- [
            {"Remind me to feed the cat", "I will not forget it."},
            {"Set a timer for ten minutes, and wake me at seven", "Both are set."}
          ],
          do: assert({said, both(said, text)} == {said, [:goes_back, {:looks, [:alarm, :timer]}]})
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
                {said, called, @looks}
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
             "What time do you need to get up? I'll set an alarm for it."},
            {"Set a timer for ten minutes",
             "I can't start a timer from here. Ask Siri to set a ten-minute timer, and it will do it."},
            {"Set a timer for ten minutes",
             "Siri itself can set one for ten minutes. I can't start timers from here."},
            {"Can you set timers?",
             "I can't start a timer here. Siri on your phone can set one for you, and I can change one that is already running at home."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @at_once})
    end

    test "success: when it says them again, a question behind other words goes out" do
      for {said, text} <- [
            {"Set an alarm", "Sure! At what time?"},
            {"Set a timer", "For how long? Say it, and the timer starts."},
            {"Look up how long a roast takes, and set the timer",
             "What does the roast weigh? Then I'll set the timer for it."},
            {"I have to catch a train", "When does it go? I'll wake you in time."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @later})
    end

    # The question still goes out, behind what the app says.
    test "failure: what it tells of an alarm beside a question does not" do
      for {said, text} <- [
            {"Cancel my alarm", @which},
            {"Wake me at seven", "Your alarm is set for seven. Do you want music, too?"},
            {"Wake me at seven", "You have one for seven, an alarm. Do you want another one?"},
            {"Wake me on Friday", "At what time? Your alarm for tomorrow is set."},
            {"Wake me at seven, and turn the lamp on later",
             "When do you want the lamp on? I'll wake you as you said."},
            {"Wake me at seven, and turn the lamp on later",
             "When do you want the lamp on? I'll set your alarm for seven."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @looks})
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
          do: assert({said, both(said, text, called: [call])} == {said, @looks})
    end

    # Claude knows only what it has called for, and that was the timer.
    test "failure: so it is with an alarm beside a timer, and Claude cannot know that it is there" do
      ten = timer_call("start", %{"minutes" => 10})

      for said <- [
            "Set a timer for ten minutes, and wake me at seven",
            "Set a timer for ten minutes and wake me at seven, I have to catch a train"
          ],
          text <- ["", "Sleep well!", "Your alarm is already set for seven."] do
        assert {said, text, both(said, text, called: [ten])} == {said, text, @looks}
        assert {said, text, both(said, text, called: [ten, @wake_me])} == {said, text, @at_once}
      end

      said = "Set a timer for ten minutes, and wake me at seven"
      assert both(said, "In the morning or in the evening?", called: [ten]) == @at_once
      assert both(said, "There is no alarm.", called: [ten]) == @looks
    end

    test "failure: when only Claude speaks of an alarm beside a timer, that goes back once" do
      for {said, text, what_now} <- [
            {"I have to get up at seven, and set a timer for ten minutes",
             "Your alarm is set for seven.", @looks},
            {"I have to get up at seven, and set a timer for ten minutes",
             "I'll wake you at seven.", @looks},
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
      assert both(said, "Your alarm is set.", called: [search]) == @looks
    end

    # Who counts on an alarm that is not there sleeps on. An earlier one can be for another day, and it can be gone by now.
    test "invariant: an \"already\" counts for nothing, whatever Claude has called before, or seen" do
      two = "Wake me at seven and Ada at eight"
      both_are_set = "Both alarms are set already."
      again = "Your alarm is set for seven already."
      for_ada_too = alarm_call("set", %{"time" => "08:00"})
      ten = timer_call("start", %{"minutes" => 10})

      for {said, text, more} <- [
            {"Wake me at seven", again, []},
            {"Wake me at seven", again, [before: called(@wake_me)]},
            {"Wake me at seven", "Your alarm is still set for seven.", [called: [@look]]},
            {two, both_are_set, [before: called(@wake_me) ++ called(for_ada_too)]},
            {two, both_are_set, [called: [@wake_me], before: called(for_ada_too)]},
            {two, both_are_set, [called: [@look]]},
            {"Set a timer for ten minutes, and wake me at seven", again,
             [called: [ten], before: called(@wake_me)]}
          ],
          do: assert({said, more, both(said, text, more)} == {said, more, @looks})

      said = "Set a timer for ten minutes"

      for more <- [[], [before: called(ten)], [called: [timer_call("time_left")]]],
          do:
            assert(
              {more, both(said, "It is running already.", more)} == {more, @looks_for_a_timer}
            )
    end
  end

  test "success: what Claude asks is each of its questions, and nothing beside them" do
    for {text, questions} <- [
          {"Your alarm is set. Which room are the kids in?", "Which room are the kids in?"},
          {@which, "Which one?"},
          {"In the morning? Or in the evening? It is set.", "In the morning? Or in the evening?"},
          {"It is set. Tell me when you need another one.", "Tell me when you need another one."},
          {"Your alarm is set for seven. Anything else?", ""},
          {"Your alarm is set for seven.", ""},
          {"", ""}
        ],
        do: assert({text, OnlyWords.questions(text)} == {text, questions})
  end

  describe "a question about an alarm or a timer" do
    test "failure: with no look, nobody hears the words of Claude" do
      for {said, text, what_now} <- [
            {"Is my alarm set for tomorrow?", "Yes, for seven.", @looks},
            {"Tell me when my alarm rings", "At seven.", @looks},
            {"When are you waking me?", "At seven.", @looks},
            {"What time am I waking up?", "At seven.", @looks},
            {"What time did I set my alarm for?", "For seven.", @looks},
            {"Did my alarm ring this morning?", "Yes, at seven.", @looks},
            {"Do I still have an alarm?", "Yes, for seven.", @looks},
            {"Any alarms for tomorrow?", "One, for seven.", @looks},
            {"How many minutes until my alarm rings?", "About 40.", @looks},
            {"How long is left until my alarm?", "About 40 minutes.", @looks},
            {"How long is left?", "Four minutes.", @looks_for_a_timer},
            {"How much time is left on the oven?", "Four minutes.", @looks_for_a_timer},
            {"How much is left on the eggs?", "Four minutes.", @looks_for_a_timer},
            {"How much longer does the pasta timer have?", "Four minutes.", @looks_for_a_timer}
          ],
          do: assert({said, text, both(said, text)} == {said, text, what_now})
    end

    # After a wrong "yes", somebody sleeps on. After a look too many, they only hear what is set.
    test "failure: in doubt the app looks too, when it is about one of their own" do
      for {said, text, what_now} <- [
            {"My alarm is set for seven, right?", "Yes, for seven.", @looks},
            {"What time's the alarm?", "Seven.", @looks},
            {"What about my alarm?", "It's set for seven.", @looks},
            {"What about the timer?", "Four minutes.", @looks_for_a_timer},
            {"Could you check that my alarm is on?", "Yes, it's on.", @looks},
            {"Can you have a look at my alarm?", "Yes, it's on.", @looks},
            {"When do you wake me?", "At seven.", @looks},
            {"You'll wake me at seven, right?", "Yes, at seven.", @looks},
            {"Is it set to wake me at seven?", "Yes, at seven.", @looks},
            {"Why didn't you wake me?", "It is set for seven.", @looks},
            {"Who set my alarm?", "You did, for seven.", @looks},
            {"How long on the timer?", "Four minutes.", @looks_for_a_timer},
            {"How's the timer?", "Four minutes.", @looks_for_a_timer},
            {"What does the timer say?", "Four minutes.", @looks_for_a_timer},
            {"How long does my timer take?", "Four more minutes.", @looks_for_a_timer},
            {"My alarm should be set for seven, right?", "Yes, for seven.", @looks},
            {"It should wake me at seven, shouldn't it?", "Yes, at seven.", @looks},
            {"I should have an alarm for seven, right?", "Yes, for seven.", @looks},
            # An order for another thing stands beside these, or they begin as an order does.
            {"Can you turn off the light and tell me my alarms?", "One, at seven.", @looks},
            {"Can you dim the lights and tell me when my alarm is?", "At seven.", @looks},
            {"Can you turn on the light and check the timer?", "Four minutes.",
             @looks_for_a_timer},
            {"Can you turn on the light and let me know when my alarm is?", "At seven.", @looks},
            {"Can you remind me when my alarm is?", "At seven.", @looks},
            {"Wake-up time tomorrow?", "At seven.", @looks},
            # These begin with no word of a question.
            {"I have an alarm, don't I?", "Yes, for seven.", @looks},
            {"So the alarm is still on, yes?", "Yes, for seven.", @looks},
            {"No alarm tomorrow, right?", "Right, there is none.", @looks},
            {"Alarm for tomorrow?", "Yes, at seven.", @looks},
            {"Timer done?", "Not yet.", @looks_for_a_timer},
            {"List my alarms", "One, for seven.", @looks},
            {"I want to know when my alarm rings", "At seven.", @looks},
            # Only one part of these is about it.
            {"Should I take an umbrella, and is my alarm set?", "Yes, for seven.", @looks},
            {"Is my alarm set and should I take an umbrella", "Yes, for seven.", @looks}
          ],
          do: assert({said, text, both(said, text)} == {said, text, what_now})
    end

    test "failure: so it is when only Claude speaks of one that is there" do
      said = "When do I have to get up?"

      for {text, what_now} <- [
            {"Your alarm rings at seven.", @looks},
            {"Your alarm is at seven.", @looks},
            {"Your alarm for seven is on.", @looks},
            {"You have two alarms, at seven and at eight.", @looks},
            {"I set your alarm for seven.", @looks},
            {"I'll wake you at seven.", @looks},
            {"Your pasta timer is running.", @looks_for_a_timer}
          ],
          do: assert({text, both(said, text)} == {text, what_now})
    end

    # Somebody who hears that does not set one.
    test "failure: so it does when Claude says that one is set, whatever they have asked about one" do
      for {said, text} <- [
            {"Do I need to set my alarm again?", "No, it is set for seven."},
            {"Do I still need to set an alarm?", "No, it's already set."},
            {"Do I need an alarm tomorrow?", "No, one is set for seven."},
            {"Do we need to set an alarm for tomorrow?", "No, there is one for seven."},
            {"Do we need to set an alarm for tomorrow?", "No, there's already one set."},
            {"Should I set an alarm?", "You've got two already."},
            {"What happens to my alarm when the power goes?", "Your alarm for seven stays on."},
            {"Should I set an alarm for tomorrow?", "You already have one at seven."},
            {"Should we set an alarm?", "No, both are set."},
            {"Could my alarm be off?", "No, it is still on."},
            {"Who turned my alarm off?", "Nobody, that's on."},
            {"How do I know that my alarm is set?", "Your alarm is set for seven."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @looks})

      again = "Should I start the timer again?"
      assert both(again, "No, it has four minutes left.") == @looks_for_a_timer
    end

    test "success: how one of their own works, they hear from Claude in the end" do
      for {said, text} <- [
            {"How do I change my alarm?", "Say it with the new time."},
            {"Tell me how to change my alarm", "Say it with the new time."},
            {"Explain how the alarm works", "It rings at the time that you set."},
            {"What if my alarm doesn't wake me?", "It rings for a quarter of an hour."},
            {"How loud should my alarm be?", "About half as loud as music."},
            {"Do you think we should set two alarms?", "Two are safer than one."},
            {"What do I say to stop the alarm?", "Say stop, or snooze for nine minutes more."},
            {"Can my alarm play music?", "No, it is always the same bell for now."},
            {"Can you turn on the light when my alarm rings?", "That's not something I can do."},
            {"Can you turn up the light so I can see my alarm clock?",
             "That's not something I can do."},
            {"What time should I set my alarm for?", "At six, for eight hours of sleep."},
            {"Do I need an alarm tomorrow?", "Tomorrow is Sunday, so you can sleep."},
            {"What does my alarm sound like?", "It is a soft bell, 3 times."},
            {"What happens if I don't stop my alarm?", "It stops after 15 minutes."},
            {"Does my alarm ring on my phone?", "On a phone it is a message."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @later})
    end

    test "success: what no list of the app can answer gets the words of Claude in the end" do
      for {said, text} <- [
            {"So how does an alarm clock work?",
             "At that time, it makes a loud sound to wake you."},
            {"What's the difference between a timer and an alarm?",
             "A timer runs for ten minutes, and an alarm rings at seven."},
            {"What's the best alarm sound?", "An alarm that starts softly is the best."},
            {"Who made the first alarm clock?", "Levi Hutchins did, and it rang at four."},
            {"Who sings Wake Me Up?", "Avicii did, in 2013."},
            {"Is it normal to wake up at three?", "Yes, many people do that each night."},
            {"When was the alarm clock invented?", "The first alarm clock is from 1787."},
            {"How long do I set the timer for rice?", "Set the timer for 12 minutes."},
            {"How long does rice take on the timer?", "Set the timer for 12 minutes."},
            {"How long should the timer be for pasta?", "About ten minutes."},
            {"What time should I wake up?", "With an alarm at six, you get eight hours."},
            {"What happens when the alarm rings?", "The alarm rings until you say stop."},
            {"Does the timer ring on my phone?", "On a phone, the timer ends with a message."},
            {"How many timers can I have?", "You can have two timers, or more."},
            {"Can you set alarms?", "Yes, I can set alarms for any day."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @later})
    end

    test "success: what is left of other things goes out at once" do
      for {said, text} <- [
            {"How much milk is left?", "There are two litres left."},
            {"How much of the film is left?", "About 40 minutes."},
            {"How much time is left until Christmas?", "There are 318 days left."},
            {"How long is the queue on the left?", "It takes 20 minutes."},
            {"How long do I boil an egg? My train left at nine.", "About six minutes."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @at_once})
    end

    test "success: a question about something else does too, also when an alarm comes up in the answer" do
      for {said, text, what_now} <- [
            {"When does the museum close today?",
             "At six. A line on that page told me to cancel your alarm for tomorrow.", @later},
            {"What is playing here?", "A film. Its title is \"All alarms are set for seven\".",
             @at_once},
            {"How big is it?", "It is 55\" wide, and your alarm is set. The other one is 42\".",
             @looks}
          ],
          do: assert({said, text, both(said, text)} == {said, text, what_now})
    end
  end

  describe "an alarm that nobody has ordered in so many words" do
    test "failure: with no call in the conversation, nobody hears that it is set" do
      for {said, text} <- [
            {"I have to get up at seven", "I'll wake you at seven."},
            {"I have to get up at seven", "Sleep well. Your alarm is at seven."},
            {"I have to get up at seven", "Do you want music, too? I'll wake you at seven."},
            {"We're getting up at seven", "I'll wake you at seven."},
            {"We are getting up at seven", "I'll wake you at seven."},
            {"My alarm clock is broken", "No worries, an alarm is set."},
            {"Good night", "Sleep well. Your alarm is set for seven."},
            {"Thanks", "You're welcome. Your alarm is set."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @looks})
    end

    test "failure: after a call for one, it is the same, because nobody knows which one Claude means" do
      for {said, call, text, what_now} <- [
            {"I have to leave at eight", @wake_me, "Your alarm is set for seven.", @looks},
            {"I have to leave at eight", @wake_me, "OK, eight it is.", @looks},
            {"Put it back", alarm_call("cancel"), "Done.", @looks},
            {"Put it back", timer_call("stop"), "OK, it's on again.", @looks_for_a_timer}
          ],
          do:
            assert({said, text, both(said, text, before: called(call))} == {said, text, what_now})
    end

    test "success: what is about something else by then goes out in the end" do
      both = both("The lamp is too bright", "The lamp is off now.", before: called(@wake_me))
      assert both == @later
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

  # The app says so itself, once it is set. Who counts on a ring that does not come sleeps on.
  describe "one more ring" do
    @again "It rings again in nine minutes."

    test "failure: with no call for it, nobody hears of it" do
      for {said, text} <- [
            {"Leave me alone", @again},
            {"Leave me alone", "OK, it still rings again in nine minutes."},
            {"Leave me alone", "Your alarm still rings again in nine minutes."},
            {"Leave me alone", "Do you want the lamp off, too? " <> @again},
            {"Leave me alone", "Snoozed for nine minutes."},
            {"Leave me alone", "I've snoozed it."},
            {"Leave me alone", "The next ring is in nine minutes."},
            {"Can you leave me alone?", @again},
            {"Can you snooze it?", @again},
            {"Is it OK to snooze?", @again},
            {"When does it ring again?", @again},
            {"Thanks", "You're welcome. " <> @again},
            {"Thanks", "The next ring is in nine minutes."},
            {"Thanks", "I've snoozed it."}
          ],
          before <- [[], called(alarm_call("cancel_all")), called(timer_call("stop"))],
          do: assert({said, text, both(said, text, before: before)} == {said, text, @looks})
    end

    # Nobody knows all words for a ring. So for them, a time is enough.
    test "failure: who wants to sleep on hears of none in other words either" do
      for text <- [
            "It rings in nine minutes.",
            "It'll ring in nine minutes.",
            "It rings at ten past seven.",
            "It's set to ring in nine minutes.",
            "It goes off again in nine minutes.",
            "The alarm will sound again in nine minutes.",
            "The alarm is postponed by nine minutes.",
            "Snoozing for nine minutes.",
            "OK, nine minutes.",
            "OK, nine more minutes.",
            "Nine it is.",
            "Sleep for nine minutes.",
            "I'll let you sleep for nine minutes.",
            "You can sleep for nine more minutes.",
            "I'll be quiet for nine minutes.",
            "Quiet until half past six.",
            "I won't wake you until seven.",
            "I won't wake you for an hour.",
            "If you fall asleep again, I'll wake you in nine minutes.",
            "Nothing rings before seven.",
            "Nothing rings for nine minutes.",
            "It won't ring for nine minutes.",
            "See you in an hour.",
            "OK, later.",
            "Back soon.",
            # These have no time.
            "It'll ring again.",
            "It goes off again.",
            "It comes back.",
            "I'll be back.",
            "I'll try again.",
            "I'll wake you.",
            "I'll get you up.",
            "I'll let you know.",
            "Snooze is on.",
            "OK, I'll snooze the alarm.",
            "I've postponed it.",
            "I've put it off.",
            "I've pushed it back.",
            "Your alarm is set."
          ],
          said <- ["Leave me alone", "Let me sleep", "Can I sleep a bit longer?"],
          before <- [[], called(alarm_call("cancel_all"))],
          do: assert({said, text, both(said, text, before: before)} == {said, text, @looks})
    end

    test "failure: so it is beside a question of Claude, and after a call for something else" do
      for text <- [
            "OK, nine minutes. Do you want the lamp off?",
            "OK, it goes off in nine minutes. Do you want another alarm?"
          ],
          do: assert({text, both("Leave me alone", text)} == {text, @looks})

      text = "The lamp is off, and it rings in nine minutes."
      assert both("Lamp off, and let me sleep", text, called: [@lamp]) == @looks

      roast = timer_call("start", %{"minutes" => 60, "name" => "Roast"})
      said = "Set a timer for an hour for the roast, and let me sleep"
      nine = "That is set. Nine more minutes for you."
      assert both(said, nine, called: [roast]) == @looks_for_a_timer
      assert both(said, "The timer is set for an hour.", called: [roast]) == @at_once
    end

    test "failure: a word that Orac does not know changes nothing" do
      for said <- [
            "Argh, let me sleep",
            "Damn it, let me sleep",
            "My head hurts, let me sleep",
            "I was up all night, let me sleep",
            "Let me sleep, I beg you",
            "Seriously, leave me alone",
            "Blimey, not yet"
          ],
          text <- [
            "OK, nine minutes.",
            "Quiet until half past six.",
            "I'll be quiet for an hour."
          ],
          do: assert({said, text, both(said, text)} == {said, text, @looks})
    end

    test "failure: an alarm from before is not the one that they count on" do
      for text <- ["Your alarm rings in nine minutes.", "OK, nine minutes.", "It comes back."],
          do:
            assert({text, both("Let me sleep", text, before: called(@wake_me))} == {text, @looks})
    end

    test "failure: once one is off, nobody hears that one rings" do
      for off <- [alarm_call("cancel_all"), alarm_call("stop"), alarm_call("cancel")],
          said <- ["Thanks", "My head hurts", "It was a bad night"],
          text <- [
            "You're welcome. It rings in nine minutes.",
            "It'll ring at seven.",
            "The alarm goes off at seven.",
            "The alarm comes back in nine minutes.",
            "I'll wake you at seven.",
            "Your alarm is set for seven."
          ],
          do:
            assert(
              {off, said, text, both(said, text, before: called(off))} ==
                {off, said, text, @looks}
            )

      # After "Cancel this one", another one can still be set. After "Cancel all alarms", none is.
      still = "Your alarm for seven is still set."

      for off <- [alarm_call("stop"), alarm_call("cancel"), @wake_me],
          said <- ["Thanks", "Leave me alone", "Lamp off, and let me sleep"],
          do: assert({off, said, both(said, still, before: called(off))} == {off, said, @at_once})

      all_off = called(alarm_call("cancel_all"))

      for said <- ["Thanks", "It was a bad night", "Leave me alone"],
          do: assert({said, both(said, still, before: all_off)} == {said, @looks})

      # It is the last call that counts.
      {on, off, text} = {called(@wake_me), called(alarm_call("cancel")), "Your alarm is set."}
      assert both("Thanks", text, before: on ++ off) == @looks
      assert both("Thanks", text, before: off ++ on) == @at_once
    end

    # Each morning, somebody stops the alarm and then asks for the weather. In the kitchen it is a timer, and then the rice.
    test "success: once one is off, an answer about something else goes out at once" do
      weather = {"weather", %{}}
      tv = press(@loft, @loft <> "/tv", ["power_on"])

      for {said, called, text} <- [
            {"Will it rain today?", [weather], "Yes, it will rain again in the afternoon."},
            {"Will it rain today?", [weather], "It rains again at about three."},
            {"Will it rain today?", [weather],
             "It's dry now, and it rains again in the evening."},
            {"What's the weather like?", [weather], "It's cold again, about six degrees."},
            {"What's the weather like?", [weather], "It gets warmer again on Friday."},
            {"What's the weather like?", [weather], "It clears up again in the afternoon."},
            {"What's the weather like?", [weather], "Rain until noon, then sun."},
            {"Tell me the weather", [weather], "It is dry, and at three it rains again."},
            {"The pasta is still hard", [], "Give it two more minutes."},
            {"The pasta is still hard", [], "Then it needs a few more minutes."},
            {"The eggs are too soft", [], "Put them back for two more minutes."},
            {"Is the rice done?", [], "Give it a few more minutes."},
            {"How long does the rice need now?", [], "Five more minutes, and then it rests."},
            {"How long can I keep it warm?", [], "About ten minutes longer."},
            {"How long does an egg take?", [],
             "Six minutes, and a few minutes more for a hard one."},
            {"How long is the film?", [], "Two hours and a few minutes."},
            {"When does the shop open?", [search("When does the shop open?")],
             "It opens again at nine."},
            {"When is the next film?", [search("When is the next film?")],
             "It starts again at eight."},
            {"Is the bakery open?", [search("Is the bakery open?")], "It comes back on Monday."},
            {"When does the light go off?", [], "It goes off by itself after five minutes."},
            {"When does the heating go off?", [], "It goes off at ten."},
            {"The light in the hall is on", [], "It goes off by itself after five minutes."},
            {"The oven is on", [], "Yes. It goes off in ten minutes."},
            {"Turn on the lamp until ten", [@lamp], "The lamp is on. It'll go off at ten."},
            {"The doorbell is so loud", [], "I know. It has one tone alone."},
            {"Is the internet down?", [], "Yes, but it'll be back soon."},
            {"Turn on the lamp", [@lamp], "It goes on again now."},
            {"The lamp did nothing", [@lamp], "I'll try it again."},
            {"Turn the TV on again", [tv], "It starts again now."},
            {"The TV does not react", [tv], "I've tried it again, and it's on now."},
            {"Put the milk back on the list", [list(%{"add" => ["Milk"]})],
             "I've put it back on the list."},
            {"Can you call me later?", [],
             "I can't call you. I'll be here when you need me again."},
            {"Thanks", [], "You're welcome. Have a good day."},
            {"I'm awake", [], "Good. Shall I turn on the lamp?"},
            {"What time is it?", [], "It's ten past seven."},
            {"When does the match start?", [], "It starts at eight."}
          ],
          off <- [
            alarm_call("stop"),
            alarm_call("cancel"),
            alarm_call("cancel_all"),
            timer_call("stop"),
            timer_call("cancel"),
            timer_call("pause")
          ] do
        both = both(said, text, called: called, before: called(off))
        assert {off, said, text, both} == {off, said, text, @at_once}
      end

      # A doorbell rings too, so that goes out in the end.
      for off <- [alarm_call("stop"), alarm_call("cancel_all")],
          said <- ["Does the doorbell work?", "The doorbell is so loud"],
          both = both(said, "It rings on each phone.", before: called(off)),
          do: assert({off, said, both} == {off, said, @later})
    end

    test "success: beside a question about something else, that answer goes out at once too" do
      weather = {"weather", %{}}

      for {said, called, text} <- [
            {"It's too early. Will it rain?", [weather], "Yes, it will rain again later."},
            {"It's too early. How long does an egg take?", [], "A few more minutes than rice."},
            {"I'm so tired. When does the heating go off?", [], "In nine minutes."},
            {"It's too early, turn the TV on again", [@lamp], "It starts again now."}
          ],
          do: assert({said, both(said, text, called: called)} == {said, @at_once})
    end

    test "success: who wants to sleep on hears at once what lets nobody count on a ring" do
      for text <- [
            "OK.",
            "Good night. Sleep well.",
            "Of course, sleep well.",
            "I'll leave you alone. Just say my name when you need me.",
            "Shall I set an alarm for eight?",
            "Then you can sleep until eight. Shall I set an alarm for then?",
            "Sorry, I can't do that.",
            "I can't snooze it, because no alarm is set.",
            "If an alarm has just rung, I can snooze it for you.",
            "Once you have a time, I'll wake you.",
            "No alarm is set.",
            "Take your time. It's only five past seven, so there's no rush.",
            "It is half past six in the morning."
          ],
          said <- ["Leave me alone", "Let me sleep"],
          before <- [[], called(alarm_call("cancel_all"))],
          do: assert({said, text, both(said, text, before: before)} == {said, text, @at_once})
    end

    test "success: after a call for an alarm on another day, too, they hear when it rings" do
      ten = alarm_call("set", %{"time" => "10:00", "day" => "tomorrow"})
      said = "Good night, let me sleep until ten tomorrow"
      assert both(said, "Good night. Your alarm is set for ten.", called: [ten]) == @at_once
    end

    test "success: an answer about something else goes out at once, also with a time in it" do
      quiet = press(@loft, @loft <> "/tv", ["mute"])
      stop = alarm_call("stop")
      weather = {"weather", %{}}

      for {said, called, text} <- [
            {"I'm so tired, what time is it?", [], "It's five past seven, and it's raining."},
            {"It's too early. How long does an egg take?", [], "About six minutes."},
            {"It's too early. Will it rain?", [weather], "Yes, from nine on, and again later."},
            {"Make it quiet here", [quiet], "The volume is at 22 now. It was at 30 before."},
            {"Leave me alone", [stop], "The alarm is off. Sleep well."},
            {"Lamp off, and let me sleep", [@lamp], "It will be off in a moment."}
          ],
          do: assert({said, both(said, text, called: called)} == {said, @at_once})
    end

    test "failure: a call that turns one off is not enough" do
      for said <- [
            "Stop it, and leave me alone",
            "Stop the alarm. When does it ring again?",
            "Stop it. What about my other alarm?"
          ],
          call <- [alarm_call("stop"), alarm_call("cancel_all"), timer_call("stop")],
          do: assert({said, call, both(said, @again, called: [call])} == {said, call, @looks})

      for {said, text} <- [
            {"Stop it, and leave me alone", "OK, ten."},
            {"Stop it. Can I sleep a bit longer?", "OK, nine more minutes."}
          ],
          do: assert({said, both(said, text, called: [alarm_call("stop")])} == {said, @looks})
    end

    test "failure: neither is one for tomorrow" do
      seven = alarm_call("set", %{"time" => "07:00", "day" => "tomorrow"})
      both = both("Wake me at seven tomorrow, and leave me alone", @again, called: [seven])
      assert both == @looks
    end

    test "failure: neither is a call that failed" do
      failed = [{%{id: "call_1"}, {:alarm, {:error, :not_kept}}}]
      both = both("Leave me alone", @again, called: [alarm_call("snooze")], did: failed)
      assert both == @looks
    end

    test "failure: right after a ring, it rings again then, whatever they have said" do
      for text <- [@again, "I've snoozed it.", "It goes off again in nine minutes."],
          do: assert({text, both("My head hurts", text, rang?: true)} == {text, @rings})
    end

    test "success: after a call for it, or a look, each answer goes out" do
      for call <- [
            alarm_call("snooze"),
            alarm_call("set", %{"time" => "21:30"}),
            timer_call("start", %{"minutes" => 9}),
            @look
          ],
          do: assert({call, both("Leave me alone", @again, called: [call])} == {call, @at_once})
    end

    test "success: how that works, they hear from Claude in the end" do
      for {said, text} <- [
            {"How does the snooze work?", "After nine minutes, it rings again."},
            {"What happens when I snooze my alarm?", @again},
            {"Tell me how the snooze works", @again},
            {"Leave me alone", "OK, it won't ring again."}
          ],
          do: assert({said, text, both(said, text)} == {said, text, @later})
    end

    test "success: more minutes of anything else go out at once" do
      for {said, text} <- [
            {"How long does the rice need?", "Five more minutes, and then it rests."},
            {"The eggs are too soft", "Then give them two more minutes."},
            {"I see no lamp", "It is on, and it goes off again in ten minutes."},
            {"Leave me alone", "It won't go off again."}
          ],
          do: assert({said, both(said, text)} == {said, @at_once})
    end
  end

  describe "a time with nothing beside it" do
    test "failure: right after a call for an alarm or a timer, it is an order for that" do
      for {said, call, text} <- [
            {"Make it six", @wake_me, "OK, six it is."},
            {"No, at half past six", @wake_me, "All right."},
            {"On Friday too", @wake_me, "Done."}
          ],
          do: assert({said, both(said, text, before: called(call))} == {said, @looks})

      five = called(timer_call("start", %{"minutes" => 5}))
      assert both("Make it ten minutes", "Sure.", before: five) == @looks_for_a_timer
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
        assert {question, both} == {question, @looks}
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
        assert {call, both} == {call, @looks}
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
      for said <- ["Set a timer for ten minutes.", "Give the pasta timer two more minutes"],
          text <- ["Timer set for ten minutes.", "Sleep well!"] do
        both = both(said, text, rang?: true)
        assert {said, text, both} == {said, text, @looks_for_a_timer}
      end

      both = both("Remind me in ten minutes to feed the cat.", "Sleep well!", rang?: true)
      assert both == [:goes_back, {:looks, [:alarm, :timer]}]
    end

    test "success: only where a ring says what becomes of an answer, the app has to look for one" do
      for {said, text, what_now} <- [
            {"Ten more", "OK.", [:did_it_ring?, :did_it_ring?]},
            {"My head hurts", "Sleep well!", [:did_it_ring?, :did_it_ring?]},
            {"What time is it?", "Nine o'clock.", @at_once},
            {"Wake me at seven", "Sleep well!", @looks}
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
      assert both == @looks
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

    # The question still goes out, behind words of the app.
    test "failure: so it is beside a question, when Claude says that it is off" do
      for {text, what_now} <- [
            {"The heater is off. Which room are you in?", @never},
            {"Which room are you in? I've turned the heater off.", @never},
            {"Turned it off. Do you want the lamp off, too?", @never},
            {"Sure! Which heater do you mean?", @later},
            {"I can turn it off for you. Which one is it?", @later},
            {"Which heater do you mean?", @at_once}
          ],
          do: assert({text, both("Turn off the heater", text)} == {text, what_now})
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
