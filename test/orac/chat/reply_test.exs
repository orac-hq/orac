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

  # A speech-to-text writes the name of Orac as another word. Beside an answer, such a word changes nothing.
  test "success: so does the name of Orac, also as a word that only sounds like it" do
    for {text, answer} <- [
          {"Yes, Orak.", :yes},
          {"Yes, alright.", :yes},
          {"Yes. All right.", :yes},
          {"Alright, yes, please.", :yes},
          {"No, alright.", :no},
          {"Iraq, no.", :no},
          {"Don't, or act.", :no},
          {"Aurac, yes.", :yes},
          {"Yes, or rag.", :yes},
          {"No, or at.", :no},
          {"No, Ulrach.", :no},
          {"Hey Orac, yes.", :yes},
          {"Hey, alright. No.", :no}
        ],
        do: assert({text, Reply.read(text, :off)} == {text, answer})
  end

  # Then nothing goes off, and Claude gets the words.
  test "failure: with anything else beside it, it is neither" do
    for text <- [
          "",
          "Thank you.",
          "Orac.",
          "Alright.",
          "All right, Orac.",
          "Hey Orac.",
          "No, just the lights.",
          "Yes, but not the freezer.",
          "Yesterday",
          "Turn off the kitchen.",
          "He said yes, and she laughed."
        ],
        do: assert({text, Reply.read(text, :off)} == {text, :other})
  end

  # The question can be "Turn off Rack and Router in Loft?". The word can be the name of Orac too, but a wrong yes turns the router off.
  test "failure: a rack is a thing, and not the name of Orac" do
    for text <- ["Yes, rack.", "Yes. A rack."],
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
  # After any other question, a "stop" is a no.
  test "success: after \"Stop the alarm?\" and \"Cancel the alarm?\", a yes and a no can have these words" do
    for {way, text, answer} <- [
          {:stop, "Stop.", :yes},
          {:stop, "Yes, stop it.", :yes},
          {:stop, "Turn it off, please.", :yes},
          {:stop, "Don't stop it.", :no},
          {:stop, "No, leave it on.", :no},
          {:stop, "Cancel.", :no},
          {:cancel, "Cancel it.", :yes},
          {:cancel, "Yes, cancel them.", :yes},
          {:cancel, "Cancel.", :no},
          {:cancel, "Cancel that.", :other},
          {:cancel, "Stop.", :no},
          {:cancel, "Do not cancel it!", :no},
          {:off, "Stop.", :no}
        ],
        do: assert({way, text, Reply.read(text, way)} == {way, text, answer})
  end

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
          "Alright, look up when the museum closes",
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
    for text <- [
          "What did you say?",
          "Sorry?",
          "Say that again, please.",
          "I didn't catch that.",
          "Alright, say that again."
        ],
        do: assert({text, Reply.again?(text)} == {text, true})

    for text <- ["Say that you are sorry", "What time is it?", "Turn it on again", "Please", ""],
        do: assert({text, Reply.again?(text)} == {text, false})
  end

  describe "after the ring of an alarm, when Claude does not answer" do
    test "success: each word for more sleep counts" do
      for text <- [
            "Snooze.",
            "Five more minutes",
            "Let me sleep a bit longer, please",
            "Wake me again later",
            "I don't want to get up. One more minute!"
          ],
          do: assert({text, Reply.after_a_ring(text)} == {text, :snooze})
    end

    test "success: a stop counts when they say nothing else" do
      for text <- [
            "Stop.",
            "Oh, stop it, please",
            "Cancel the alarm",
            "Alright, stop.",
            "Hey Orac, stop.",
            "Turn it off. Thank you",
            "Cancel the snooze"
          ],
          do: assert({text, Reply.after_a_ring(text)} == {text, :stop})
    end

    # Else they sleep on, and nothing rings.
    test "success: up to three words that nobody understands are a wish for more sleep" do
      for {text, what} <- [
            {"Smooth.", :snooze},
            {"The snows, please", :snooze},
            {"Stop it", :stop},
            {"Five more minutes", :snooze}
          ],
          do: assert({text, Reply.perhaps_after_a_ring(text)} == {text, what})
    end

    test "invariant: words that want nothing, and words to somebody else, are none" do
      for text <- [
            "Never mind.",
            "No, thanks",
            "Thank you, Orac",
            "Thank you, Orak",
            "Radio off",
            "Can you pass me the towel?",
            ""
          ],
          do: assert({text, Reply.perhaps_after_a_ring(text)} == {text, nil})
    end

    # Else the second ring does not come, and the person oversleeps.
    test "invariant: a stop of something else is none for the alarm" do
      for text <- [
            "Stop the music",
            "Turn the TV off",
            "Cancel the timer",
            "Turn it off, I can't sleep any longer",
            "Good morning",
            ""
          ],
          do: assert({text, Reply.after_a_ring(text)} == {text, nil})
    end
  end

  test "success: after a question about several rooms, \"both\" is a yes too" do
    for text <- ["Both.", "Yes, all of them."] do
      assert {text, Reply.read(text, :off, true)} == {text, :yes}
      assert {text, Reply.read(text, :off)} == {text, :other}
    end
  end
end
