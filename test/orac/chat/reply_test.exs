defmodule Orac.Chat.ReplyTest do
  use ExUnit.Case, async: true

  alias Orac.Chat.Reply

  test "success: a yes is a yes in each way that people say it" do
    for text <- [
          "Yes.",
          "yeah",
          "Yep!",
          "OK",
          "Okay, do it.",
          "Please.",
          "Yes, please.",
          "Oh, yes, thank you.",
          "Go on, then.",
          "Go ahead, Orac.",
          "Yes, turn it off.",
          "Turn them off, please."
        ],
        do: assert({text, Reply.read(text, :off)} == {text, :yes})
  end

  test "success: so is a no, with each kind of apostrophe" do
    for text <- [
          "No.",
          "nope",
          "No, thank you.",
          "Please don't.",
          "Don’t turn it off!",
          "Do not do it.",
          "No, leave it on.",
          "Leave them on",
          "Not now.",
          "Never mind.",
          "Stop."
        ],
        do: assert({text, Reply.read(text, :off)} == {text, :no})
  end

  test "success: with a yes and a no together, it is a no" do
    for text <- ["Yes... no, leave it on.", "OK, no.", "No, yes, no."],
        do: assert({text, Reply.read(text, :off)} == {text, :no})
  end

  # Then nothing goes off, and Claude gets the words.
  test "failure: with anything else beside it, it is neither" do
    for text <- [
          "",
          "Thank you.",
          "No, just the lights.",
          "Yes, but not the freezer.",
          "Yesterday",
          "Turn off the kitchen.",
          "He said yes, and she laughed."
        ],
        do: assert({text, Reply.read(text, :off)} == {text, :other})
  end

  test "invariant: \"turn it off\" is a yes only when the question was about that" do
    for {text, off, on, neither} <- [
          {"Turn it off", :yes, :other, :other},
          {"Turn it on", :other, :yes, :other},
          {"Leave it on", :no, :other, :other},
          {"Leave it off", :other, :no, :other},
          {"Yes", :yes, :yes, :yes}
        ],
        do:
          assert(
            {text, for(way <- [:off, :on, nil], do: Reply.read(text, way))} ==
              {text, [off, on, neither]}
          )
  end

  # The question is "Would you like me to search for an answer?".
  test "success: before a search, a yes and a no can have its words" do
    for {text, answer} <- [
          {"Yes, please.", :yes},
          {"Search for it.", :yes},
          {"Yes, look it up!", :yes},
          {"I would, thank you.", :yes},
          {"No, thanks.", :no},
          {"Don't search.", :no},
          {"No, don't look it up.", :no},
          {"Yes, but only on the BBC.", :other},
          {"Turn off the lights.", :other},
          {"Leave it on.", :other}
        ],
        do: assert({text, Reply.read(text, :search)} == {text, answer})

    assert Reply.read("Search for it.", :off) == :other
  end

  # Nobody has to ask a person who has said it.
  test "success: words that order a search are a yes to it" do
    for text <- [
          "Search for the opening hours of the Science Museum.",
          "Orac, look up when the museum closes",
          "Can you look the trains up?",
          "Turn on the lights, and google the score of the match.",
          "Please search the web: who won?",
          "It is late. Look it up.",
          "Could you do a quick search for that?",
          "Check online whether it is open."
        ],
        do: assert({text, Reply.wants_a_search?(text)} == {text, true})
  end

  test "invariant: any other words are none, also with the same words in them" do
    for text <- [
          "When does the museum close today?",
          "Is Google down?",
          "What is a search engine?",
          "Is the printer online?",
          "Don't search for it, just turn it off.",
          "I do not want you to google that.",
          "Turn it up.",
          "What's on the web about us?",
          ""
        ],
        do: assert({text, Reply.wants_a_search?(text)} == {text, false})
  end

  test "success: a person can want to hear an answer once more" do
    for text <- ["What did you say?", "Sorry?", "Say that again, please.", "I didn't catch that."],
        do: assert({text, Reply.again?(text)} == {text, true})

    for text <- ["Say that you are sorry", "What time is it?", "Turn it on again", "Please", ""],
        do: assert({text, Reply.again?(text)} == {text, false})
  end

  test "success: a thing is named with its whole name, or with what it is" do
    for {text, names} <- [
          {"Turn on the reading lamp", ["Reading Lamp"]},
          {"Turn the LAMPS off!", ["Reading Lamp"]},
          {"Is the light in the study on?", ["Ceiling", "light"]},
          {"Put the Apple TV on", ["Watch Apple TV"]},
          {"Turn the telly on", ["Samsung TV"]},
          {"Start the coffee machine", ["Coffee Machine", "switch"]},
          {"Good morning", ["Good Morning"]},
          {"Die Stehlampe aus, bitte", ["Stehlampe"]}
        ],
        do: assert({text, Reply.names?(text, names)} == {text, true})
  end

  # A web page can make an offer, and these are answers to one.
  test "invariant: a part of a name, an everyday word and a \"not\" name nothing" do
    for {text, names} <- [
          {"Yes", ["Reading Lamp", "light"]},
          {"Yes please, for reading", ["Reading Lamp"]},
          {"All right, turn it on", ["Right Lamp", "Right"]},
          {"Switch it on", ["Kettle", "switch"]},
          {"Yes, turn everything on", ["Everything On", "All Off", "Off"]},
          {"That would be good", ["Good Night"]},
          {"No, not the reading lamp", ["Reading Lamp"]},
          {"Don't turn on the lamp", ["Reading Lamp"]},
          {"Yes, watch it", ["Watch"]},
          {"", [""]}
        ],
        do: assert({text, Reply.names?(text, names)} == {text, false})
  end

  test "success: after a question about several rooms, \"both\" is a yes too" do
    for text <- ["Both.", "Yes, all of them."] do
      assert {text, Reply.read(text, :off, true)} == {text, :yes}
      assert {text, Reply.read(text, :off)} == {text, :other}
    end
  end
end
