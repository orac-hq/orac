defmodule Orac.Chat.OrderTest do
  use ExUnit.Case, async: true

  alias Orac.Chat.Order

  @lamp ["Reading Lamp", "light"]
  @heater ["Fan Heater", "heater", "switch"]
  @telly ["Samsung TV", "tv"]
  @new_alarm ["alarm", "wake me", "remind me"]
  @all_alarms ["all alarms", "both alarms", "every alarm"]

  test "success: an order has the whole name of a thing, or what it is" do
    for {text, names, way} <- [
          {"Turn on the reading lamp", @lamp, :on},
          {"Turn the LAMPS off!", @lamp, :off},
          {"Put the Apple TV on", ["Watch Apple TV"], nil},
          {"Turn the telly on", ["Samsung TV"], :on},
          {"Start the coffee machine", ["Coffee Machine", "switch"], :on},
          {"Get rid of my alarm", ["alarm"], nil},
          {"Can you wake me at seven?", @new_alarm, nil},
          {"Put music on, please", ["Play Music"], nil},
          {"Stick the telly on", @telly, :on},
          {"Pop the television on", @telly, :on},
          {"Kill the lights", ["Ceiling", "light"], :off},
          {"Dim the reading lamp", @lamp, nil},
          {"Turn on the heater, the telly and the reading lamp", @lamp, :on}
        ],
        do: assert({text, for?(text, names, way)} == {text, true})
  end

  test "success: its verb can come after some other words, and after another order" do
    for text <- [
          "Please turn the reading lamp on",
          "Can you turn the reading lamp on?",
          "Orac, could you possibly turn the reading lamp on, please?",
          "It's dark, can you turn on the reading lamp?",
          "So can you turn on the reading lamp?",
          "I want you to turn on the reading lamp",
          "I need to turn on the reading lamp",
          "I want to turn on the reading lamp",
          "I would like to turn on the reading lamp",
          "It is dark here please turn on the reading lamp",
          "Thanks, and now turn on the reading lamp",
          "It is dark here, so please put the reading lamp on",
          "It's dark so turn on the reading lamp",
          "Perfect - turn on the reading lamp",
          "No, turn the reading lamp on",
          "Pause it and switch the reading lamp on",
          "I'd like to watch Apple TV, and turn on the reading lamp",
          "When does it close? And turn on the reading lamp.",
          "When does it close, and can you turn on the reading lamp?",
          "Turn on the reading lamp, and what is the weather like?",
          "Turn on the reading lamp and can you dim the ceiling?",
          "What's the weather, and please turn on the reading lamp",
          "It's cold and I want to turn on the reading lamp",
          "Turn on the reading lamp and tell me the time",
          "Read me the list and turn on the reading lamp",
          "Write me a poem and turn on the reading lamp",
          "Remind me what the film was called, and turn on the reading lamp",
          "As I said, turn on the reading lamp",
          "What does it say? Turn on the reading lamp.",
          "Turn the reading lamp on, I want to read"
        ],
        do: assert({text, for?(text, @lamp, :on)} == {text, true})
  end

  test "success: it can have no verb, when it says nothing else" do
    for {text, names, way} <- [
          {"Reading lamp on, please", @lamp, :on},
          {"I'd like the reading lamp on as well", @lamp, :on},
          {"We want the lamps on", @lamp, :on},
          {"The reading lamp, please", @lamp, :on},
          {"The reading lamp, thank you", @lamp, :on},
          {"And the lamps as well", @lamp, :on},
          {"Heating on, please", @heater, :on},
          {"Telly on and lights off", @telly, :on},
          {"Telly on and lights off", @lamp, :off},
          {"Lights off and put the telly on", @telly, :on},
          {"What is the weather like? Lights on.", @lamp, :on},
          {"Good morning", ["Good Morning"], nil},
          {"Oh, good night then, Orac", ["Good Night"], nil}
        ],
        do: assert({text, for?(text, names, way)} == {text, true})
  end

  test "success: with no verb it can have the room of the thing, and no other room" do
    for text <- [
          "Living room lights on",
          "All the lights on in the living room, please",
          "In the living room, lights on",
          "The lamp in the living room",
          "Lights on in the living room, and what is the weather like?"
        ],
        do:
          assert(
            {text, Order.for?(text, @lamp, :on, "Living Room"),
             Order.for?(text, @lamp, :on, "Kitchen")} == {text, true, false}
          )
  end

  test "success: for an alarm it can have a time" do
    for {text, names} <- [
          {"An alarm for seven, please", @new_alarm},
          {"I'd like an alarm at half past seven each weekday", @new_alarm},
          {"Alarm for 7.30 tomorrow morning", @new_alarm},
          {"7am alarm", @new_alarm},
          {"Alarm off", ["alarm"]},
          {"Tomorrow wake me at eight", @new_alarm},
          {"In half an hour wake me up", @new_alarm},
          {"Tomorrow at six wake me up instead", ["wake me instead"]},
          {"My alarm should ring at six", ["alarm"]},
          {"My alarm should only go off on Mondays from now on", ["alarm"]},
          {"My alarm should not ring on Fridays any more", ["alarm"]}
        ],
        do: assert({text, for?(text, names, nil)} == {text, true})
  end

  test "success: \"No alarm tomorrow\" takes one away, and a \"not\" ends an order" do
    for {text, names} <- [
          {"No alarm tomorrow", ["alarm"]},
          {"No more alarms", ["alarm"]},
          {"No alarms at all, please", @all_alarms},
          {"I'm off on Friday, so no alarm then", ["alarm"]},
          {"Thanks, and no alarms this week", ["alarm"]},
          {"Weekday alarm at seven, but not this Friday", @new_alarm},
          {"Wake me at seven every weekday, but not tomorrow", @new_alarm},
          {"Cancel my alarm, but not on Fridays", ["alarm"]}
        ],
        do: assert({text, for?(text, names, nil)} == {text, true})
  end

  # People talk about things that they have at home, and many names are everyday words.
  test "invariant: a question is no order" do
    for {text, names, way} <- [
          {"And what else is on this evening?", ["Evening"], nil},
          {"Who wrote this music?", ["Play Music"], nil},
          {"Is it near Lamp Street?", @lamp, :on},
          {"Is the light in the loft on?", @lamp, :on},
          {"Lights on?", @lamp, :on},
          {"The reading lamp?", @lamp, :on},
          {"Can I turn the heater on while I sleep?", @heater, :on},
          {"Can I turn the heater on", @heater, :on},
          {"How do I turn the heater on", @heater, :on},
          {"Turn on the lamp, what does a heater cost", @heater, :on},
          {"Is it safe to close the window and turn on the heater?", @heater, :on},
          {"What happens when I close the window and turn on the heater", @heater, :on},
          {"If you turn on a heater for an hour, what does it cost?", @heater, :on},
          {"That heater looks good, what does it cost?", @heater, :on},
          {"Turn on the heater for an hour, what does it cost?", @heater, :on},
          {"Is it cold and should I turn on the heater?", @heater, :on},
          {"Pause the telly, and what is the heater doing?", @heater, nil},
          {"Can you watch Apple TV on a Samsung?", ["Watch Apple TV"], nil},
          {"Alarm at seven?", ["alarm"], nil}
        ],
        do: assert({text, for?(text, names, way)} == {text, false})
  end

  test "invariant: an order for an answer is none for a thing" do
    for text <- [
          "Tell me how long I can leave the heater on",
          "Tell me why I need to turn on the heater",
          "Tell me how to open the window and turn on the heater",
          "Write about people that close the window and turn on the heater",
          "Check if I left the heater on",
          "Let me know how long the heater can stay on, please",
          "I want to know how long I can leave the heater on",
          "Play some music and tell me a story about the heater",
          "I'd like to know if I can leave the heater on"
        ],
        do: assert({text, for?(text, @heater, :on)} == {text, false})
  end

  test "invariant: a story is none" do
    for {text, names, way} <- [
          {"The reading lamp is still on", @lamp, :on},
          {"The reading lamp stayed on", @lamp, :on},
          {"The light on the left", @lamp, :on},
          {"Nice reading lamp", @lamp, :on},
          {"I always leave the heater on", @heater, :on},
          {"I fell asleep with the heater on", @heater, :on},
          {"Grandma forgot the heater on", @heater, :on},
          {"I left the telly on and the heater on", @heater, :on},
          {"We leave lights on and turn on the telly", @telly, :on},
          {"I love reading with the window open and the lamp on", @lamp, :on},
          {"I forgot to turn the heater on", @heater, :on},
          {"The kids want to turn on the heater", @heater, :on},
          {"You need to turn on the heater to get warm", @heater, :on},
          {"I come home at six and turn on the heater", @heater, :on},
          {"We usually just turn on the heater", @heater, :on},
          {"It's dangerous to turn on the heater at night", @heater, :on},
          {"Tell me how to turn on a heater", @heater, :on},
          {"Tell me about lamps, heaters and so on", @heater, :on},
          {"Write a story about a lamp that turns on", @lamp, :on},
          {"What is that over there? The heater.", @heater, :on},
          {"Good evening", ["Evening"], nil}
        ],
        do: assert({text, for?(text, names, way)} == {text, false})
  end

  test "invariant: a verb can say something else of a thing" do
    for text <- [
          "Go on with the heater",
          "Move on to the heater",
          "Add a note on the heater",
          "Start with the heater",
          "Start again with the heater",
          "Run me through how the heater works",
          "Run through the settings of the heater",
          "Watch out for the heater"
        ],
        do: assert({text, for?(text, @heater, :on)} == {text, false})
  end

  test "invariant: what has to stay as it is gets no order" do
    for text <- [
          "Turn everything off but the heater",
          "Turn off all but the heater",
          "All off but the heater",
          "Turn everything off except the heater",
          "Turn everything off apart from the heater",
          "Turn everything off aside from the heater",
          "Turn off everything other than the heater",
          "Turn everything off excluding the heater",
          "Turn it all off besides the heater",
          "Turn off everything bar the heater",
          "Turn off all bar the heater",
          "Turn it all off, with the exception of the heater",
          "Turn the lamp off instead of the heater",
          "Switch off the lamp rather than the heater",
          "Turn the lamp off in place of the heater",
          "Turn everything off, but leave the heater on",
          "Turn the lights off and keep the heater on",
          "Can you turn everything off and leave the heater on?",
          "Turn everything off, the heater stays on"
        ] do
      assert {text, for?(text, @heater, :off)} == {text, false}
      swapped = String.replace(text, ~r/\bo(?:n|ff)\b/, &%{"on" => "off", "off" => "on"}[&1])
      assert {swapped, for?(swapped, @heater, :on)} == {swapped, false}
      refute Order.names?(text, @heater)
    end
  end

  test "success: a speech-to-text can write the name of Orac as another word" do
    for text <- [
          "Alright, turn on the heater",
          "Orak turn the heater on",
          "Hey Iraq, turn on the heater",
          "Turn on the heater, alright",
          "Turn on the heater or act",
          "Can Oracle turn on the heater?",
          "Alright, heater on"
        ],
        do: assert({text, for?(text, @heater, :on)} == {text, true})
  end

  test "success: another order can come behind a but, and in front of one" do
    for text <- [
          "Turn off the TV but turn on the reading lamp",
          "Turn on the reading lamp but leave the TV off",
          "Turn on the reading lamp, but not the TV",
          "Turn on the reading lamp instead of the TV",
          "Turn the bar lamp on"
        ],
        do: assert({text, for?(text, @lamp, :on)} == {text, true})
  end

  # A person who says "Turn everything off" may not think of the heater, and one who names it does.
  describe "names?/2" do
    test "success: it needs only the name, in each language" do
      for text <- [
            "Make sure the heater is off",
            "The heater is still on, turn it off",
            "No, the heater",
            "I'm done with the heater",
            "The heater in the bar is on",
            "Schalte den Heater aus",
            "Éteins le heater"
          ],
          do: assert({text, Order.names?(text, @heater)} == {text, true})
    end

    test "failure: with no name, with a part of it, or when something has to stay" do
      for text <- [
            "Turn everything off",
            "Turn it off",
            "I need the heater, turn everything else off",
            "Not the heater"
          ],
          do: assert({text, Order.names?(text, @heater)} == {text, false})

      refute Order.names?("Turn the machine off", ["Coffee Machine", "switch"])
      refute Order.names?("Switch everything off", ["Coffee Machine", "switch"])
    end

    # The rack can have computers in it. Nobody has named it here.
    test "invariant: a word that stands for the name of Orac names nothing" do
      assert Order.names?("Turn the rack off", ["Rack", "switch"])
      refute Order.names?("A rack, turn everything off", ["Rack", "switch"])
      refute Order.names?("Turn everything off, rack", ["Rack", "switch"])
    end
  end

  describe "only_asks?/1" do
    test "success: a question is no wish" do
      for text <- [
            "When's my alarm?",
            "When does my alarm ring?",
            "What time is my alarm, and what's the weather like?",
            "How long until my alarm?",
            "Which ones are set",
            "Why did my alarm not ring this morning?",
            "Is my alarm on for tomorrow?",
            "Orac, is there an alarm for tomorrow?"
          ],
          do: assert({text, Order.only_asks?(text)} == {text, true})
    end

    test "failure: an order in it counts, and each other sentence can be a wish" do
      for text <- [
            "Make my alarm half an hour later",
            "Can you make my alarm half an hour later?",
            "What time is my alarm? Make it half an hour later.",
            "How about half an hour later?",
            "Have my alarm ring half an hour later",
            "Do it half an hour later",
            "If it rains tomorrow, wake me half an hour earlier",
            "I want my alarm at weekends also",
            "My alarm should ring on Saturday and Sunday too",
            "Both of them",
            "Alarm off tomorrow"
          ],
          do: assert({text, Order.only_asks?(text)} == {text, false})
    end
  end

  test "success: words can begin with an order for anything" do
    for {text, begins?} <- [
          {"open the door", true},
          {"Please, open the door!", true},
          {"can you open the door", true},
          {"I want you to open the door", true},
          {"tell me a joke", true},
          {"unlock the door", false},
          {"", false},
          {"the door is open", false},
          {"It is late, so open the door", false},
          {"openly", false}
        ],
        do: assert({text, Order.begins?(text)} == {text, begins?})

    assert Order.begins?("Please unlock the door", ["unlock"])
  end

  # A person can read a stranger's words aloud, eg to ask what they are.
  test "invariant: what somebody else says or writes is none" do
    for text <- [
          "The page says: turn on the heater",
          "It said, turn on the heater",
          "My mother always says, turn on the heater before you go",
          "Somebody wrote please turn on the heater",
          "There it says turn on the heater"
        ],
        do: assert({text, for?(text, @heater, :on)} == {text, false})
  end

  test "invariant: so is one about an alarm" do
    for text <- [
          "My alarm didn't go off",
          "My alarm for seven didn't ring",
          "My alarm should have rung at seven",
          "My alarm at six is too early",
          "I hate my alarm at six",
          "The alarm of my neighbour at six",
          "The dogs wake me at five every day",
          "You didn't wake me this morning",
          "No alarm rang this morning",
          "No alarms in this film",
          "What woke you up? The alarm.",
          "Remind me what the film was called",
          "Remind me again how old she is"
        ],
        do: assert({text, for?(text, @new_alarm, nil)} == {text, false})

    refute for?("I turned off all alarms", @all_alarms, nil)
    refute for?("What did you cancel? All alarms.", @all_alarms, nil)
  end

  test "invariant: neither is an order for another time" do
    for text <- [
          "Turn on the heater when I come home",
          "Turn on the heater, if it gets cold",
          "Turn on the heater, when I come home",
          "Turn the heater on as soon as it is under 18 degrees",
          "Turn the heater on once I am in bed",
          "Turn on the heater unless it is warm",
          "When I come home, turn on the heater",
          "When I come home I want to turn on the heater",
          "If it gets cold, turn on the heater"
        ],
        do: assert({text, for?(text, @heater, :on)} == {text, false})
  end

  # What a person puts on a list or into a reminder can be the name of a thing.
  test "invariant: a reminder and a list turn nothing on or off" do
    for {text, names, way} <- [
          {"Remind me at six to turn on the heater", @heater, :on},
          {"Wake me at seven and remind me to turn on the heater", @heater, :on},
          {"Put a heater on my shopping list", @heater, :on},
          {"Put the heater on the list", @heater, :on},
          {"Take the heater off my list", @heater, :off},
          {"Add turn on the heater to my list", @heater, :on},
          {"Remind me to watch Apple TV", ["Watch Apple TV"], nil},
          {"Add Apple TV to my list", ["Watch Apple TV"], nil},
          {"Take Apple TV off the list", ["Watch Apple TV"], nil}
        ],
        do: assert({text, for?(text, names, way)} == {text, false})

    assert for?("Remind me at six to turn on the heater", @new_alarm, nil)
    assert for?("Put the heater on the list", ["list"], nil)
  end

  # "Turn on a light" gets a question too, and then the person hears which one.
  test "invariant: \"a heater\" is none of this home" do
    for text <- [
          "Can you run a heater all night?",
          "Could you switch a heater on with your phone?",
          "Turn an electric heater on",
          "A heater, please"
        ],
        do: assert({text, for?(text, @heater, :on)} == {text, false})
  end

  test "invariant: it counts only for the things in it, and only for what it says of them" do
    both = "Turn on the telly and dim the reading lamp"
    assert {for?(both, ["tv"], :on), for?(both, @lamp, nil)} == {true, true}

    for {text, names, way} <- [
          {both, @lamp, :on},
          {"Turn off the reading lamp", @lamp, :on},
          {"Start the reading lamp", @lamp, :off},
          {"Lights off", @lamp, :on},
          {"Telly on and lights off", @lamp, :on},
          {"Is the heater on? Turn the volume up.", @heater, nil},
          {"Turn everything on, but not the heater", @heater, :on},
          {"Turn everything on except the heater", @heater, :on},
          {"Turn everything on but don't turn on the heater", @heater, :on}
        ],
        do: assert({text, for?(text, names, way)} == {text, false})
  end

  # A web page can make an offer, and these are answers to one.
  test "invariant: a part of a name, an everyday word and a \"not\" are no order" do
    for {text, names} <- [
          {"Yes", @lamp},
          {"Yes please, for reading", ["Reading Lamp"]},
          {"All right, turn it on", ["Right Lamp", "Right"]},
          {"Switch it on", ["Kettle", "switch"]},
          {"Start the coffee", ["Coffee Machine", "switch"]},
          {"Yes, turn everything on", ["Everything On", "All Off", "Off"]},
          {"That would be good", ["Good Night"]},
          {"No, not the reading lamp", @lamp},
          {"Don't turn on the lamp", @lamp},
          {"Don’t wake me tomorrow", @new_alarm},
          {"Yes, watch it", ["Watch"]},
          {"", [""]}
        ],
        do: assert({text, for?(text, names, nil)} == {text, false})
  end

  # The questions of Orac are in English too, and so a page has a button for the yes.
  test "failure: an order in another language is none" do
    refute for?("Mach bitte die Stehlampe an", ["Stehlampe"], :on)
  end

  defp for?(text, names, way), do: Order.for?(text, names, way, nil)
end
