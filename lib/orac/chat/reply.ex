defmodule Orac.Chat.Reply do
  @moduledoc """
  Reads what a person says after a question that Orac asked aloud.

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

  @doc """
  Whether these words are a yes, a no, or something else. `way` is how a yes turns the thing, or `nil` when it does
  something else. `several?` is whether the question was about more than one room.
  """
  @spec read(String.t(), way :: :on | :off | nil, several? :: boolean()) :: :yes | :no | :other
  def read(text, way, several? \\ false) do
    parts = text |> words() |> parts(phrases(way, several?))

    cond do
      :other in parts -> :other
      :no in parts -> :no
      :yes in parts -> :yes
      true -> :other
    end
  end

  # What each part of the words is. The rest of them is `:other` as soon as no phrase fits.
  defp parts([], _phrases), do: []

  defp parts(words, phrases) do
    case Enum.find(phrases, fn {phrase, _is} -> List.starts_with?(words, phrase) end) do
      {phrase, is} -> [is | words |> Enum.drop(length(phrase)) |> parts(phrases)]
      nil -> [:other]
    end
  end

  # The longest ones come first, so that "do not turn it off" is no yes.
  defp phrases(way, several?) do
    yes = @yes ++ turns(way) ++ if(several?, do: @several, else: [])

    [yes: yes, no: @no ++ leaves(way), beside: @beside]
    |> Enum.flat_map(fn {is, texts} -> for text <- texts, do: {words(text), is} end)
    |> Enum.sort_by(fn {phrase, _is} -> -length(phrase) end)
  end

  defp turns(nil), do: []
  defp turns(way), do: for(turn <- @turns, do: "#{turn} #{way}")

  defp leaves(nil), do: []

  defp leaves(way) do
    stays = for leave <- @leaves, do: "#{leave} #{other(way)}"
    not_so = for no <- ["dont", "do not"], turn <- turns(way), do: "#{no} #{turn}"
    stays ++ not_so
  end

  defp other(:off), do: :on
  defp other(:on), do: :off

  # "Don't" is one word, with each kind of apostrophe.
  defp words(text) do
    text
    |> String.downcase()
    |> String.replace(["'", "’"], "")
    |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)
  end
end
