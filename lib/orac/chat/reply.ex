defmodule Orac.Chat.Reply do
  @moduledoc """
  Reads what a person says, where Claude must not decide it: above all after a question that Orac asked aloud.

  The app itself does that, and Claude never does. A yes or a no counts only when the words say nothing else. After "No, just
  the lights" or "Yes, but not the freezer", the person wants something new. So nothing goes off, and Claude gets the words.

  With a yes and a no together, eg "Yes... no, leave it on", it is a no. The words are English, as the question is.
  """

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

  # They change nothing, and alone they are no answer.
  @beside ["thanks", "thank you", "orac", "oh", "um", "uh"]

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

  # People leave these words out of a name, eg "the Apple TV" for "Watch Apple TV".
  @left_out ~w(the a an my our to watch listen play)

  # What a thing is names it too, eg "the lamp" for the "Reading Lamp".
  @kinds ~w(light tv speaker heater blanket)

  # The whole name of a thing can be one of these, eg "Right" for a lamp beside a bed. Then only what it is names it.
  @everyday ~w(all back both cool down everything fine first good great it last left nice off ok on one other out please right second
               sure switch that two up)

  @nots ~w(no not dont never without)

  @doc """
  Whether these words are a yes, a no, or something else. `way` is how a yes turns the thing, `:search` when it searches the web,
  or `nil` when it does something else. `several?` is whether the question was about more than one room.
  """
  @spec read(String.t(), way :: :on | :off | :search | nil, several? :: boolean()) ::
          :yes | :no | :other
  def read(text, way, several? \\ false) do
    parts = text |> words() |> parts(answers(way, several?))

    cond do
      :other in parts -> :other
      :no in parts -> :no
      :yes in parts -> :yes
      true -> :other
    end
  end

  @doc "Whether a person wants to hear the last answer once more, eg \"What did you say?\"."
  @spec again?(String.t()) :: boolean()
  def again?(text), do: only?(text, @again)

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
    parts = text |> words() |> parts(phrases(these: these, beside: ["please" | @beside]))
    :these in parts and :other not in parts
  end

  @doc """
  Whether the words of a person name one of these things: with its whole name, or with what it is, eg "the lamp" for the
  `"Reading Lamp"`. A part of a name does not count, because "All right" names no `"Right Lamp"`. With a "no" or a "not" beside it,
  nothing counts.
  """
  @spec names?(String.t(), names :: [String.t()]) :: boolean()
  def names?(text, names) do
    said = names_in(text)
    not Enum.any?(said, &(&1 in @nots)) and Enum.any?(names, &(&1 |> names_in() |> named?(said)))
  end

  defp named?(name, said) do
    Enum.any?(name, &(&1 in @kinds and &1 in said)) or
      (Enum.all?(name, &(&1 in said)) and not Enum.all?(name, &(&1 in @everyday)))
  end

  defp names_in(text), do: for(word <- words(text), word not in @left_out, do: one_word(word))

  # "The lights" are each light, and people have more than one word for some things.
  defp one_word(word) do
    case String.trim_trailing(word, "s") do
      "lamp" -> "light"
      "heating" -> "heater"
      word when word in ["telly", "television"] -> "tv"
      word -> word
    end
  end

  @doc """
  Whether a person says in so many words that they want a search of the web, eg "Search for ..." or "Look up ...". That is a yes
  to it, so nobody has to ask them.
  """
  @spec wants_a_search?(String.t()) :: boolean()
  def wants_a_search?(text) do
    text
    |> String.split(~r/[.,:;!?]+/)
    |> Enum.any?(&(&1 |> words() |> Enum.join(" ") |> orders_a_search?()))
  end

  # The words stand where an order has its verb. So "Is Google down?" is no such order, and "a search engine" is none.
  defp orders_a_search?(part) do
    order = ~r/(^|\b(orac|please|you|to|and|then|just|now|lets) )(#{search_words()})\b/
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
  defp turns(way), do: for(turn <- @turns, do: "#{turn} #{way}")

  defp likes(:search), do: @likes
  defp likes(_way), do: []

  defp leaves(nil), do: []

  defp leaves(way) do
    stays = for leave <- @leaves, on_or_off = other(way), do: "#{leave} #{on_or_off}"
    not_so = for no <- ["dont", "do not"], turn <- turns(way), do: "#{no} #{turn}"
    stays ++ not_so
  end

  defp other(:off), do: :on
  defp other(:on), do: :off
  defp other(:search), do: nil

  # "Don't" is one word, with each kind of apostrophe.
  defp words(text) do
    text
    |> String.downcase()
    |> String.replace(["'", "’"], "")
    |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)
  end
end
