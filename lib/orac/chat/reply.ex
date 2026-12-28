defmodule Orac.Chat.Reply do
  @moduledoc """
  Reads what a person says, where Claude must not decide it: above all after a question that Orac asked aloud.

  The app itself does that, and Claude never does. A yes or a no counts only when the words say nothing else. After "No, just
  the lights" or "Yes, but not the freezer", the person wants something new. So nothing goes off, and Claude gets the words.

  With a yes and a no together, eg "Yes... no, leave it on", it is a no. The words are English, as the question is.
  """

  import Orac.Chat.Sentence,
    only: [can_you: 0, in_one_form: 1, names: 0, with_name: 1, without_name: 1, words: 1, yes: 0]

  # A phrase stands here in one form of its words. Both sides go through `Orac.Chat.Sentence.in_one_form/1`.

  @yes yes() ++
         [
           "sure",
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
    "leave it",
    "leave them",
    "not now",
    "never mind",
    "nevermind",
    "forget it",
    "cancel",
    "stop"
  ]

  @thanks for thanks <- ["thanks", "thank you", "cheers"],
              much <- ["", " a lot", " so much", " very much"],
              do: thanks <> much

  # They change nothing, and alone they are no answer. "Alright" can be a yes, but it can also be the name of Orac. A rack can be a
  # thing in the question, so with that word the app does not go by the answer.
  @names names() -- ["rack", "a rack", "all rack", "oh rack"]
  @beside @thanks ++ ["oh", "um", "uh"] ++ @names ++ for(name <- @names, do: "hey " <> name)

  # "Turn it off" is a yes only when the question was about that, and "leave it on" is a no only then.
  @turns ["turn it", "turn them", "switch it", "switch them"]
  @leaves ["leave it", "leave them", "keep it", "keep them"]

  # The answer to a question about several rooms or plugs.
  @several ["both", "all", "everything"] ++
             for(all <- ["both", "all", "each", "every one"], do: all <> " of them")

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
  @once_more ["again", "once more", "one more time"]
  @repeat ["repeat it", "repeat that", "repeat the answer"] ++
            for(say <- ["say it", "say that"], more <- @once_more, do: "#{say} #{more}")
  @again [
           "come again",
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
         ] ++
           @once_more ++ @repeat ++ for(can <- can_you(), say <- @repeat, do: "#{can} #{say}")

  @doc """
  Whether these words are a yes, a no, or something else. `several?` is whether the question was about more than one room or
  plug.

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
    parts = text |> with_name() |> said() |> parts(answers(way, several?))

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

  @doc "What a person says for thanks, in small letters, eg `\"thanks a lot\"`."
  @spec thanks() :: [String.t(), ...]
  def thanks, do: @thanks

  @doc "Whether a person says that they want nothing, eg \"Never mind\", or nothing at all, eg \"Thanks\"."
  @spec wants_nothing?(String.t()) :: boolean()
  def wants_nothing?(text), do: only?(text, @no) or only?(text, @beside)

  @doc "Whether a person says one of these, and nothing else but the name of Orac or a word like \"please\"."
  @spec only?(String.t(), these :: [String.t()]) :: boolean()
  def only?(text, these) do
    parts =
      text |> with_name() |> said() |> parts(phrases(these: these, beside: ["please" | @beside]))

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

  # The words stand where an order has its verb. So "Is Google down?" is no such order, and "a search engine" is none. A "not" in front of
  # the verb takes it back. One behind it says what they look for, eg in "Look up which shops are not open on Sunday".
  defp orders_a_search?(part) do
    order = ~r/(^|\b(please|you|to|and|then|just|now|lets) )(#{search_words()})\b/

    case String.split(part, order, parts: 2) do
      [before, _what_they_look_for] -> not (before =~ ~r/\b(dont|not|never|without)\b/)
      [_no_order] -> false
    end
  end

  # "Google is not working" says something of Google.
  defp search_words do
    "search|google(?! (is|isnt|was|has|does|doesnt|wont|cant|says)\\b)|look (\\w+ ){0,8}up|do an? (\\w+ )?search|" <>
      "(check|look|find) (\\w+ ){0,8}(online|on the (web|internet))"
  end

  defp said(text), do: text |> in_one_form() |> words()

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
    |> Enum.flat_map(fn {is, texts} -> for text <- texts, do: {said(text), is} end)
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
    stays ++ for(turn <- turns(way), do: "dont #{turn}")
  end

  defp other(way) when way in [:off, :stop, :cancel], do: :on
  defp other(:on), do: :off
  defp other(:search), do: nil
end
