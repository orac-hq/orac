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

  test "success: after a question about several rooms, \"both\" is a yes too" do
    for text <- ["Both.", "Yes, all of them."] do
      assert {text, Reply.read(text, :off, true)} == {text, :yes}
      assert {text, Reply.read(text, :off)} == {text, :other}
    end
  end
end
