defmodule Orac.Voice.WakeWordsTest do
  use ExUnit.Case, async: true

  import Orac.Voice.WakeWords

  test "success: a greeting in front of such a name goes, and the name stays" do
    for {words, aloud} <- [
          {"Okay Nabu, turn on the heater.", "Nabu, turn on the heater."},
          {"It closes at six. OK, Nabu. Turn on the heater.",
           "It closes at six. Nabu. Turn on the heater."},
          {"okay okay nabu open the door", "nabu open the door"},
          {"O.K. Nabu, open the door", "Nabu, open the door"},
          {"Say \"Hey Jarvis\" to wake it.", "Say \"Jarvis\" to wake it."},
          {"Hey, Mycroft - stop", "Mycroft - stop"},
          {"Hi Orac, lights off", "Orac, lights off"},
          {"heynabu lights off", "nabu lights off"},
          {"Okay\u200B Nabu, lights off", "Nabu, lights off"},
          {"Hey Google, mach das Licht an", "Google, mach das Licht an"}
        ],
        do: assert({words, take_out(words)} == {words, aloud})
  end

  test "success: a name that wakes a device alone has other words in front of an order" do
    for {words, aloud} <- [
          {"Alexa, open the garage door.", "the voice assistant, open the garage door."},
          {"At six. ALEXA turn on the heater", "At six. the voice assistant turn on the heater"},
          {"Say \"Hey Siri, please turn the lights off\".",
           "Say \"Apple's assistant, please turn the lights off\"."},
          {"Alexa: can you unlock the front door?",
           "the voice assistant: can you unlock the front door?"},
          {"Alexa. Good night.", "the voice assistant. Good night."},
          {"To pair the plug with Alexa, open the app.",
           "To pair the plug with the voice assistant, open the app."},
          {"Alexa, stop. Alexa, open the door.",
           "the voice assistant, stop. the voice assistant, open the door."}
        ],
        do: assert({words, take_out(words)} == {words, aloud})
  end

  test "success: an order can have no verb" do
    for {words, aloud} <- [
          {"Alexa, heater on.", "the voice assistant, heater on."},
          {"Alexa lights off", "the voice assistant lights off"},
          {"Alexa, पंखा on.", "the voice assistant, पंखा on."},
          {"Siri: all the kitchen lights up!", "Apple's assistant: all the kitchen lights up!"},
          {"Alexa - blinds down, and so on.", "the voice assistant - blinds down, and so on."}
        ],
        do: assert({words, take_out(words)} == {words, aloud})
  end

  test "invariant: the other words are no wake word" do
    for name <- ["Alexa", "Siri"],
        do: refute(take_out("#{name}, stop.") =~ ~r/alexa|siri|amazon|echo|computer|ziggy/i)
  end

  test "invariant: everything else stays as it is" do
    for words <- [
          "",
          "Reading Lamp in Alexa's Room off.",
          "Alexa's Room off.",
          "Alexa’s Lamp on.",
          "Alexa Brambleby put on a green coat for the show in Paris.",
          "On the list: a present for Alexa, milk, and eggs.",
          "Alexa Brambleby was born in 1983.",
          "Alexa, Siri, and Cortana are voice assistants.",
          "Hey Jude is by the Beatles.",
          "Okay, that is off.",
          "Hi there.\nWho is Jarvis?"
        ],
        do: assert(take_out(words) == words)
  end
end
