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

  test "success: after a question about several rooms, \"both\" is a yes too" do
    for text <- ["Both.", "Yes, all of them."] do
      assert {text, Reply.read(text, :off, true)} == {text, :yes}
      assert {text, Reply.read(text, :off)} == {text, :other}
    end
  end
end
