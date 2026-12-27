defmodule Orac.Chat.ReplyTest do
  use ExUnit.Case, async: true

  import Orac.TestForms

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
          "Turn them off, please.",
          "Yes ❤️",
          "OK 👍🏽"
        ],
        do: assert({text, read(text, :off)} == {text, :yes})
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
        do: assert({text, read(text, :off)} == {text, :no})
  end

  test "success: with a yes and a no together, it is a no" do
    for text <- ["Yes... no, leave it on.", "OK, no.", "No, yes, no."],
        do: assert({text, read(text, :off)} == {text, :no})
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
        do: assert({text, read(text, :off)} == {text, answer})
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
        do: assert({text, read(text, :off)} == {text, :other})
  end

  # The question can be "Turn off Rack and Router in Loft?". The word can be the name of Orac too, but a wrong yes turns the router off.
  test "failure: a rack is a thing, and not the name of Orac" do
    for text <- ["Yes, rack.", "Yes. A rack."],
        do: assert({text, read(text, :off)} == {text, :other})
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
            {text, for(way <- [:off, :on, nil], do: read(text, way))} ==
              {text, [off, on, neither]}
          )
  end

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
        do: assert({way, text, read(text, way)} == {way, text, answer})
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
        do: assert({text, read(text, :search)} == {text, answer})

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
          "Check online whether it is open.",
          "Search for a cake recipe without eggs.",
          "Look up which shops are not open on Sunday.",
          "Can you google why the bread does not rise?"
        ],
        do: assert({text, wants_a_search?(text)} == {text, true})
  end

  test "invariant: any other words are none, also with the same words in them" do
    for text <- [
          "When does the museum close today?",
          "Is Google down?",
          "What is a search engine?",
          "Is the printer online?",
          "Don't search for it, just turn it off.",
          "I do not want you to google that.",
          "You don't need to look it up.",
          "Google is not working.",
          "Google doesn't work, and the lamp is off.",
          "Turn it up.",
          "What's on the web about us?",
          ""
        ],
        do: assert({text, wants_a_search?(text)} == {text, false})
  end

  test "success: a person can want to hear an answer once more" do
    for text <- [
          "What did you say?",
          "Sorry?",
          "Say that again, please.",
          "I didn't catch that.",
          "Alright, say that again.",
          "Could you repeat that?",
          "Orac, would you say it once more, please?",
          "Can Orac repeat the answer?"
        ],
        do: assert({text, again?(text)} == {text, true})

    for text <- [
          "Say that you are sorry",
          "What time is it?",
          "Turn it on again",
          "Could you turn it on again?",
          "Can you?",
          "Please",
          ""
        ],
        do: assert({text, again?(text)} == {text, false})
  end

  test "success: who wants nothing says so, or says nothing at all of it" do
    for text <- ["Never mind.", "No, thanks", "Thank you, Orac", "Thanks a lot!", "Cheers."],
        do: assert({text, wants_nothing?(text)} == {text, true})

    for text <- ["Smooth.", "A lot.", "No, the lamp", "Stop the music", "Yes"],
        do: assert({text, wants_nothing?(text)} == {text, false})
  end

  test "success: after a question about several rooms, \"both\" is a yes too" do
    for text <- ["Both.", "Yes, all of them.", "All.", "Each of them, please."] do
      assert {text, read(text, :off, true)} == {text, :yes}
      assert {text, read(text, :off)} == {text, :other}
    end
  end

  # Each of them reads a sentence in all its forms.
  defp read(text, way, several? \\ false),
    do: in_each_form(text, &Reply.read(&1, way, several?))

  defp wants_a_search?(text), do: in_each_form(text, &Reply.wants_a_search?/1)
  defp wants_nothing?(text), do: in_each_form(text, &Reply.wants_nothing?/1)
  defp again?(text), do: in_each_form(text, &Reply.again?/1)
end
