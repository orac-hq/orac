defmodule Orac.Voice.WakeWords do
  @moduledoc """
  Takes wake words out of what Orac says aloud, because another voice device in the room listens for its own one. Some of these words
  are not Orac's, eg those of the web, a title or a line of the shopping list.

  - A greeting in front of such a name goes out. So "Okay Nabu" is only "Nabu", and that wakes no device.
  - "Alexa" and "Siri" need no greeting. But people have these names too, eg in "Alexa's Room". So one of them gets other words only when
    an order in English comes behind it, eg "Alexa, open the door" or "Alexa, lights off".

  This knows the usual wake words in their usual spelling, and the usual orders. A device can have another wake word, eg "Computer", and
  nothing here finds that.
  """

  alias Orac.Chat.Order

  @names ~w(nabu jarvis mycroft rhasspy orac google bixby cortana alexa siri)

  # "Amazon" would be a wake word too.
  @alone [{"alexa", "the voice assistant"}, {"siri", "Apple's assistant"}]

  # What another assistant can do, and Orac cannot. "Good night" is an order in many homes.
  @their_orders [
    "good night",
    "good morning" | ~w(goodnight lock unlock arm disarm call text send buy order pay announce)
  ]

  # What can stand between two words, eg a comma. Some signs there show nowhere.
  @gap "[^\\p{L}\\p{N}]*"

  @doc "The same words with no wake word in front of an order."
  @spec take_out(String.t()) :: String.t()
  def take_out(words) do
    greeting = "(?:hey|hi|okay|ok|o\\.k\\.)#{@gap}"
    names = Enum.join(@names, "|")
    words = String.replace(words, ~r/\b(?:#{greeting})+(?=(?:#{names})\b)/iu, "")

    for {name, other_words} <- @alone, reduce: words do
      words ->
        Regex.replace(~r/\b#{name}\b(?!['’]\p{L})(?=#{@gap}(.{0,200}))/isu, words, fn name,
                                                                                      behind ->
          if order?(behind), do: other_words, else: name
        end)
    end
  end

  # An order can have no verb, eg "lights off" at the end of a sentence.
  defp order?(words) do
    Order.begins?(words, @their_orders) or
      words =~
        ~r/\A(?:[\p{L}\p{M}\p{N}'’-]+\s+){1,5}(?:on|off|up|down)\s*(?:[^\p{L}\p{N}\s]|\z)/iu
  end
end
