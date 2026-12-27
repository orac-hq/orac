defmodule Orac.Chat.SentenceTest do
  use ExUnit.Case, async: true

  import Orac.TestForms

  alias Orac.Chat.Sentence

  test "success: a text has one form, with the short words and with the long ones" do
    for {text, form} <- [
          {"There isn't any need to get up.", "theres not any need to get up."},
          {"It isn't morning till then.", "its not morning until then."},
          {"We aren't up, and I won't be.", "were not up, and i wont be."},
          {"I'd like that, and it'll be good.", "i would like that, and it will be good."}
        ],
        do: assert({text, in_each_form(text, &Sentence.in_one_form/1)} == {text, form})
  end

  describe "word_from?/3" do
    test "success: one word of a thing is enough, with another ending too" do
      for {thing, text} <- [
            {"A bag of spinach", "How long does spinach keep?"},
            {"6 eggs", "Can I freeze an egg?"},
            {"Tomatoes", "Is a tomato a fruit?"},
            {"Strawberry", "ARE STRAWBERRIES IN SEASON"},
            {"Batteries (AA)", "Which battery lasts longest?"},
            {"Tea bags", "How much caffeine is in tea?"},
            {"Milch für die Katze", "Wie lange hält Milch?"},
            {"धनिया पत्ता", "How long does धनिया keep?"},
            {"น้ำปลา", "Is น้ำปลา a sauce?"}
          ] do
        assert {thing, Sentence.word_from?(text, ["Bread", thing], "")} == {thing, true}
        assert {thing, Sentence.word_from?(text, ["Bread"], "")} == {thing, false}
      end
    end

    test "success: a number, a small word and a part of a word are none" do
      for {thing, text} <- [
            {"6 eggs", "Who won 6 to 2?"},
            {"One more lemon", "Can one see more of the comet?"},
            {"2 l of milk", "What is the capital of Peru?"},
            {"Ham", "Who wrote Hamlet?"},
            {"7", "What happened on 7 May?"}
          ],
          do: assert({thing, Sentence.word_from?(text, [thing], "")} == {thing, false})
    end

    test "success: a word that is known already is none" do
      things = ["6 eggs", "Bread"]
      refute Sentence.word_from?("How long do eggs keep?", things, "Can I freeze an egg?")
      assert Sentence.word_from?("Do eggs or bread keep longer?", things, "Can I freeze an egg?")
    end
  end

  # Speech-to-texts wrote all of these when somebody said "Orac".
  describe "without_name/1" do
    test "success: the name goes from the start, whatever a speech-to-text writes for it" do
      for name <- [
            "Orac,",
            "Orak,",
            "Alright,",
            "All right,",
            "Iraq,",
            "A rack,",
            "Or act,",
            "Orac",
            "Lorax",
            "All rack",
            "Orac.",
            "Hey Orac,",
            "Hey alright,",
            "Okay Orac,",
            "Or Orac",
            "For Orac,",
            "Alright, Orac,",
            "Aurac,",
            "Orack",
            "Arag,",
            "Orec,",
            "Alrak,",
            "Aura,",
            "Oh rack,",
            "Or app,",
            "Okay, alright,",
            "Okay, Aurag,"
          ] do
        text = "#{name} turn on the lamp."
        assert {text, Sentence.without_name(text)} == {text, "Turn on the lamp."}
      end
    end

    test "success: it goes from the end too, and the mark of the sentence stays" do
      for name <- [
            ", Orac",
            ", Orak",
            ", alright",
            ", or wrack",
            ", Lorax",
            " Orac",
            " or act",
            " Aurax",
            ", Ulrach",
            ", O rag",
            ", or ac",
            ", or at",
            " or at"
          ] do
        text = "Is the lamp on#{name}?"
        assert {text, Sentence.without_name(text)} == {text, "Is the lamp on?"}
      end

      assert Sentence.without_name("Turn on the lamp. All right.") == "Turn on the lamp."
      assert Sentence.without_name("turn on the lamp orac") == "turn on the lamp"
    end

    test "success: in the middle, Orac is the one that the person speaks to" do
      for {text, without} <- [
            {"Can Orac turn it on?", "Can you turn it on?"},
            {"Could alright turn it on?", "Could you turn it on?"},
            {"Can Aurack turn it on?", "Can you turn it on?"},
            {"I want Orac to turn it on.", "I want you to turn it on."},
            {"I want alright to turn it on.", "I want you to turn it on."},
            {"Yes, Orak, turn it on.", "Yes, turn it on."}
          ],
          do: assert({text, Sentence.without_name(text)} == {text, without})
    end

    test "invariant: words with a meaning of their own stay where they can have it" do
      for text <- [
            "What's the weather like in Iraq?",
            "Is the capital of Iran, Iraq, and Syria the same?",
            "Turn off all right lamps",
            "Turn on the towel rack.",
            "Watch The Lorax.",
            "Is it all right?",
            "Ask the oracle.",
            "Is Orac's light on?",
            "Okay, all right lamps off",
            "I want a rack in the hall.",
            "Is the blind down, or up?",
            "Turn off the Oreck.",
            "Set an alarm for seven or at",
            "Turn on the lamp.",
            ""
          ],
          do: assert({text, Sentence.without_name(text)} == {text, text})
    end

    # "Alright." can be an answer. The name itself is none, and it asks for nothing.
    test "invariant: alone, only the name itself goes" do
      for text <- ["Alright.", "All right.", "Iraq", "A rack."],
          do: assert({text, Sentence.without_name(text)} == {text, text})

      assert Sentence.without_name("Orac.") == ""
      assert Sentence.without_name("Hey Orak!") == ""
    end
  end

  test "invariant: only_the_name?/1 is for the name and for each word that can stand for it, with nothing else" do
    for text <- [
          "Orac",
          "Aurack.",
          "Alright...",
          "Hey, Orak!",
          "Okay rack.",
          "Or act?",
          "A alright.",
          "They alright.",
          "Hey or I."
        ],
        do: assert({text, Sentence.only_the_name?(text)} == {text, true})

    for text <- [
          "Orac, stop.",
          "All right lamps",
          "They all stop.",
          "Yes, alright.",
          "Hey.",
          "Right.",
          "Orac's",
          ""
        ],
        do: assert({text, Sentence.only_the_name?(text)} == {text, false})
  end
end
