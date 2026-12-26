defmodule Orac.Chat.OrderTest do
  use ExUnit.Case, async: true

  alias Orac.Chat.Order

  @lamp ["Reading Lamp", "light"]
  @heater ["Fan Heater", "heater", "switch"]
  @new_alarm ["alarm", "wake me", "remind me"]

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
          {"Kill the lights", ["Ceiling", "light"], :off},
          {"Dim the reading lamp", @lamp, nil},
          {"Turn on the heater, the telly and the reading lamp", @lamp, :on}
        ],
        do: assert({text, Order.for?(text, names, way)} == {text, true})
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
          "What's the weather, and please turn on the reading lamp"
        ],
        do: assert({text, Order.for?(text, @lamp, :on)} == {text, true})
  end

  test "success: it can be short, with no verb" do
    for {text, names, way} <- [
          {"Reading lamp on, please", @lamp, :on},
          {"I'd like the reading lamp on as well", @lamp, :on},
          {"The reading lamp, please", @lamp, :on},
          {"The reading lamp, thank you", @lamp, :on},
          {"And the lamps as well", @lamp, :on},
          {"Heating on, please", @heater, :on},
          {"Good morning", ["Good Morning"], nil},
          {"Oh, good night then, Orac", ["Good Night"], nil},
          {"Milk and bread on the list, please", ["list"], nil},
          {"An alarm for seven, please", @new_alarm, nil},
          {"Tomorrow wake me at eight", @new_alarm, nil},
          {"My alarm should ring at six", ["alarm"], nil}
        ],
        do: assert({text, Order.for?(text, names, way)} == {text, true})
  end

  test "success: \"No alarm tomorrow\" takes one away, and a \"not\" ends an order" do
    for {text, names} <- [
          {"No alarm tomorrow", ["alarm"]},
          {"I'm off on Friday, so no alarm then", ["alarm"]},
          {"Thanks, and no alarms this week", ["alarm"]},
          {"Wake me at seven every weekday, but not tomorrow", @new_alarm},
          {"Cancel my alarm, but not on Fridays", ["alarm"]}
        ],
        do: assert({text, Order.for?(text, names, nil)} == {text, true})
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
          {"Pause the telly, and what is the heater doing?", @heater, nil}
        ],
        do: assert({text, Order.for?(text, names, way)} == {text, false})
  end

  test "invariant: a story is none, and neither is an order for another time" do
    for {text, names, way} <- [
          {"The reading lamp is still on", @lamp, :on},
          {"The reading lamp stayed on", @lamp, :on},
          {"I come home at six and turn on the heater", @heater, :on},
          {"We usually just turn on the heater", @heater, :on},
          {"It's dangerous to turn on the heater at night", @heater, :on},
          {"Tell me how to turn on a heater", @heater, :on},
          {"Tell me about lamps, heaters and so on", @heater, :on},
          {"When I come home, turn on the heater", @heater, :on},
          {"If it gets cold, turn on the heater", @heater, :on},
          {"Write a story about a lamp that turns on", @lamp, :on},
          {"My alarm didn't go off", ["alarm"], nil},
          {"My alarm for seven didn't ring", ["alarm"], nil},
          {"No alarm rang this morning", ["alarm"], nil},
          {"My alarm should have rung", ["alarm"], nil},
          {"You didn't wake me this morning", @new_alarm, nil},
          {"Good evening", ["Evening"], nil}
        ],
        do: assert({text, Order.for?(text, names, way)} == {text, false})
  end

  test "invariant: it counts only for the things in it, and only for what it says of them" do
    both = "Turn on the telly and dim the reading lamp"
    assert {Order.for?(both, ["tv"], :on), Order.for?(both, @lamp, nil)} == {true, true}

    for {text, names, way} <- [
          {both, @lamp, :on},
          {"Turn off the reading lamp", @lamp, :on},
          {"Start the reading lamp", @lamp, :off},
          {"Put a heater on my shopping list", @heater, :on},
          {"Take the heater off my list", @heater, :off},
          {"Is the heater on? Turn the volume up.", @heater, nil},
          {"Turn everything on, but not the heater", @heater, :on},
          {"Turn everything on except the heater", @heater, :on},
          {"Turn everything on but don't turn on the heater", @heater, :on}
        ],
        do: assert({text, Order.for?(text, names, way)} == {text, false})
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
        do: assert({text, Order.for?(text, names, nil)} == {text, false})
  end

  # The questions of Orac are in English too, and so a page has a button for the yes.
  test "failure: an order in another language is none" do
    refute Order.for?("Mach bitte die Stehlampe an", ["Stehlampe"], :on)
  end
end
