defmodule Orac.Chat.Reply do
  @moduledoc """
  Reads what a person says, where Claude must not decide it: above all after a question that Orac asked aloud.

  The app itself does that, and Claude never does. A yes or a no counts only when the words say nothing else. After "No, just
  the lights" or "Yes, but not the freezer", the person wants something new. So nothing goes off, and Claude gets the words.

  With a yes and a no together, eg "Yes... no, leave it on", it is a no. The words are English, as the question is.
  """

  import Orac.Chat.Sentence, only: [names: 0, with_name: 1, without_name: 1, words: 1]

  @yes [
    "yes",
    "yeah",
    "yea",
    "yep",
    "yup",
    "aye",
    "sure",
    "ok",
    "okay",
    "please",
    "please do",
    "of course",
    "do it",
    "do that",
    "go ahead",
    "go for it",
    "go on",
    "go on then"
  ]

  @no [
    "no",
    "nope",
    "nah",
    "no way",
    "dont",
    "dont do it",
    "dont do that",
    "do not",
    "do not do it",
    "do not do that",
    "leave it",
    "leave them",
    "not now",
    "never mind",
    "nevermind",
    "forget it",
    "cancel",
    "stop"
  ]

  # They change nothing, and alone they are no answer. "Alright" can be a yes, but it can also be the name of Orac. A rack can be a
  # thing in the question, so with that word the app does not go by the answer.
  @names names() -- ["rack", "a rack", "all rack", "oh rack"]
  @beside ["thanks", "thank you", "oh", "um", "uh"] ++
            @names ++ for(name <- @names, do: "hey " <> name)

  # "Turn it off" is a yes only when the question was about that, and "leave it on" is a no only then.
  @turns ["turn it", "turn them", "switch it", "switch them"]
  @leaves ["leave it", "leave them", "keep it", "keep them"]

  # The answer to a question about several rooms.
  @several ["both", "both of them", "all of them", "everything"]

  # A yes to a search of the web, and with a "don't" before it, a no.
  @searches [
    "search",
    "search it",
    "search for it",
    "search for that",
    "search for an answer",
    "search the web",
    "look it up",
    "look that up",
    "google it"
  ]

  # The question before a search is "Would you like me to ...?".
  @likes [
    "i would",
    "id like that",
    "that would be good",
    "that would be great",
    "that would be nice"
  ]

  # Somebody has not heard an answer well.
  @again [
    "again",
    "once more",
    "one more time",
    "come again",
    "repeat it",
    "repeat that",
    "can you repeat that",
    "say it again",
    "say that again",
    "can you say that again",
    "could you say that again",
    "what",
    "what was that",
    "what did you say",
    "what was the answer",
    "i didnt hear that",
    "i didnt hear you",
    "i didnt catch that",
    "i didnt get that",
    "pardon",
    "pardon me",
    "sorry",
    "excuse me"
  ]

  # Eg "Snooze", "Five more minutes" or "Let me sleep a bit longer", and not "Turn it off, I can't sleep any longer".
  @sleeps ~w(snooze sleep longer later minute minutes)
  @wakes ~w(stop off cancel)

  # Somebody wants to hear an alarm no more.
  @stops [
    "stop",
    "stop it",
    "stop that",
    "stop the alarm",
    "stop my alarm",
    "cancel",
    "cancel it",
    "cancel that",
    "cancel the alarm",
    "cancel my alarm",
    "cancel the snooze",
    "no snooze",
    "alarm off",
    "turn it off",
    "turn the alarm off",
    "turn off the alarm",
    "switch it off",
    "switch the alarm off",
    "switch off the alarm"
  ]

  @doc """
  Whether these words are a yes, a no, or something else. `several?` is whether the question was about more than one room.

  `way` is what a yes does. It is `:on` or `:off`, `:stop` or `:cancel` for a timer or an alarm, and `:search` for a search of the web. For
  anything else, it is `nil`.
  """
  @spec read(
          String.t(),
          way :: :on | :off | :stop | :cancel | :search | nil,
          several? :: boolean()
        ) ::
          :yes | :no | :other
  def read(text, way, several? \\ false) do
    parts = text |> with_name() |> words() |> parts(answers(way, several?))

    cond do
      :other in parts -> :other
      :no in parts -> :no
      :yes in parts -> :yes
      true -> :other
    end
  end

  @doc "Whether a person wants to hear the last answer once more, eg \"What did you say?\"."
  @spec again?(String.t()) :: boolean()
  def again?(text), do: text |> without_name() |> only?(@again)

  @doc """
  What somebody who has just heard an alarm wants of it: to sleep a little longer, or to hear it no more. The app goes by their words
  only when Claude does not answer.

  One ring too many is better than one too few. So for more sleep, each word counts that can mean it, and a "stop" counts only when
  they say nothing else.
  """
  @spec after_a_ring(String.t()) :: :snooze | :stop | nil
  def after_a_ring(text) do
    said = words(text)

    cond do
      only?(text, @stops) -> :stop
      Enum.any?(said, &(&1 in @wakes)) -> nil
      Enum.any?(said, &(&1 in @sleeps)) -> :snooze
      true -> nil
    end
  end

  @doc """
  The same for words that mean nothing to Claude.

  Who has just woken up speaks softly, and "Snooze" can become a word like "Smooth" on its way to text. They hear no answer then, and
  sleep on. So up to three such words are a wish for more sleep too. Somebody who wants nothing says so, eg "Never mind" or "Thanks".
  """
  @spec perhaps_after_a_ring(String.t()) :: :snooze | :stop | nil
  def perhaps_after_a_ring(text) do
    said = words(text)

    cond do
      what = after_a_ring(text) -> what
      Enum.any?(said, &(&1 in @wakes)) or only?(text, @no) or only?(text, @beside) -> nil
      length(said) in 1..3 -> :snooze
      true -> nil
    end
  end

  defp only?(text, these) do
    parts =
      text |> with_name() |> words() |> parts(phrases(these: these, beside: ["please" | @beside]))

    :these in parts and :other not in parts
  end

  @doc """
  Whether a person says in so many words that they want a search of the web, eg "Search for ..." or "Look up ...". That is a yes
  to it, so nobody has to ask them.
  """
  @spec wants_a_search?(String.t()) :: boolean()
  def wants_a_search?(text) do
    text
    |> without_name()
    |> String.split(~r/[.,:;!?]+/)
    |> Enum.any?(&(&1 |> words() |> Enum.join(" ") |> orders_a_search?()))
  end

  # The words stand where an order has its verb. So "Is Google down?" is no such order, and "a search engine" is none.
  defp orders_a_search?(part) do
    order = ~r/(^|\b(please|you|to|and|then|just|now|lets) )(#{search_words()})\b/
    part =~ order and not (part =~ ~r/\b(dont|not|never|without)\b/)
  end

  defp search_words do
    "search|google|look (\\w+ ){0,8}up|do an? (\\w+ )?search|(check|look|find) (\\w+ ){0,8}(online|on the (web|internet))"
  end

  # What each part of the words is. The rest of them is `:other` as soon as no phrase fits.
  defp parts([], _phrases), do: []

  defp parts(words, phrases) do
    case Enum.find(phrases, fn {phrase, _is} -> List.starts_with?(words, phrase) end) do
      {phrase, is} -> [is | words |> Enum.drop(length(phrase)) |> parts(phrases)]
      nil -> [:other]
    end
  end

  defp answers(way, several?) do
    yes = @yes ++ turns(way) ++ likes(way) ++ if(several?, do: @several, else: [])
    phrases(yes: yes, no: @no ++ leaves(way), beside: @beside)
  end

  # The longest ones come first, so that "do not turn it off" is no yes.
  defp phrases(kinds) do
    kinds
    |> Enum.flat_map(fn {is, texts} -> for text <- texts, do: {words(text), is} end)
    |> Enum.sort_by(fn {phrase, _is} -> -length(phrase) end)
  end

  defp turns(nil), do: []
  defp turns(:search), do: @searches

  # "Stop the alarm?" and "Stop." After "Cancel the alarm?", a "cancel" can also be for the question, so it is a no there.
  defp turns(:stop), do: ["stop", "stop it", "stop them"] ++ turns(:off)
  defp turns(:cancel), do: ["cancel it", "cancel them"] ++ turns(:off)
  defp turns(way), do: for(turn <- @turns, do: "#{turn} #{way}")

  defp likes(:search), do: @likes
  defp likes(_way), do: []

  defp leaves(nil), do: []

  defp leaves(way) do
    stays = for leave <- @leaves, on_or_off = other(way), do: "#{leave} #{on_or_off}"
    not_so = for no <- ["dont", "do not"], turn <- turns(way), do: "#{no} #{turn}"
    stays ++ not_so
  end

  defp other(way) when way in [:off, :stop, :cancel], do: :on
  defp other(:on), do: :off
  defp other(:search), do: nil
end
