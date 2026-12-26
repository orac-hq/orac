defmodule Orac.Chat.Order.Timer do
  @moduledoc """
  Reads what a person orders about a timer that is there, and says whether a wish of Claude is exactly that.

  As for an alarm (`Orac.Chat.Order.Alarm`), their words have to be one of a few sentences (`@sentences`). A new timer has none, because it
  changes nothing that is there. So the app asks nobody before that.
  """

  alias Orac.Chat.Order.{Lengths, Words}
  alias Orac.Chat.Sentence
  alias Orac.Timers

  @typedoc """
  - `do`: what Claude can want with it.
  - `seconds`: how much more or less it is, or how long it runs from now on. It is 0 when the sentence has no length.
  - `name`: what the person calls the timer, eg `"pasta"`, or its length as a sign of `Orac.Chat.Order.Lengths`. It is `nil` when they
    only say "the timer".
  """
  @type t :: %{
          do: [:add | :take_off | :change_to | :pause | :go_on | :stop | :stop_all, ...],
          seconds: non_neg_integer(),
          name: String.t() | nil
        }

  # A word of a name. Each of the others can change what the sentence means.
  @free "(?!(?:timers?|an?|all|both|every|each|it|them|not?|dont|never|but|if|when|unless|once|until|till|after|before|instead|on|off|" <>
          "to|from|for|with|by|or|more|less)\\b)[^ ]+"
  @name "#{@free}(?: #{@free}){0,3}"
  @its "(?:the|my|our|that|this)"
  @timer "timer(?: (?:for|called|named) (?:#{@its} )?(?<for>#{@name}))?"

  # What stands for more than one word in `@sentences`. "The pasta" is a timer too, eg in "Give the pasta two more minutes".
  @short %{
    "TIMER" => "(?:#{@its} )?(?:#{@timer}|(?<name>#{@name}) timer)",
    "TIMES" => "(?:#{@its} )?timers",
    "PASTA" => "(?:it|(?:#{@its} )?(?:#{@timer}|(?<name>#{@name})(?: timer)?))",
    "THIS" => "(?:it|#{@its} (?:(?<name>#{@name}) )?timer)",
    "LENGTH" => "L(?<length>\\d+)",
    "STOP" => "(?:stop|cancel|end|delete|remove|clear|turn off|switch off|get rid of)"
  }

  # What Claude can want with each sentence. A sentence is the whole text.
  @sentences [
    {[:stop], "STOP TIMER"},
    {[:stop], "(?:(?:turn|switch) )?TIMER off"},
    {[:stop, :stop_all], "STOP (?:(?:all|both)(?: of)? )?TIMES"},
    {[:stop, :stop_all], "STOP (?:every|each) timer"},
    {[:stop, :stop_all], "(?:(?:turn|switch) )?(?:all )?TIMES off"},
    {[:pause], "(?:pause|hold) TIMER"},
    {[:go_on], "(?:resume|continue|unpause|start) TIMER"},
    {[:go_on], "let TIMER (?:go on|continue|run)"},
    {[:add], "add LENGTH(?: more)?(?: (?:to|for|on) PASTA)?"},
    {[:add], "LENGTH more(?: (?:to|for|on) PASTA)?"},
    {[:add], "give PASTA LENGTH more"},
    {[:add], "PASTA needs? LENGTH more"},
    {[:take_off], "(?:take|remove) LENGTH (?:off|from)(?: PASTA)?"},
    {[:take_off], "LENGTH less(?: (?:for|on) PASTA)?"},
    {[:change_to], "(?:set|change|make|put) THIS (?:(?:to|for|on) )?LENGTH"}
  ]

  @patterns for {what, sentence} <- @sentences,
                pattern = String.replace(sentence, Map.keys(@short), &Map.fetch!(@short, &1)),
                do: {what, Regex.compile!("^#{pattern}$")}

  @doc "What these words order of a timer, or `nil`."
  @spec read([String.t()]) :: t() | nil
  def read(words) do
    text = words |> Words.without([:nothing, :wish, :you]) |> with_signs()

    Enum.find_value(@patterns, fn {what, pattern} ->
      if said = Regex.named_captures(pattern, text),
        do: %{do: what, seconds: seconds(said["length"]), name: name(said)}
    end)
  end

  defp with_signs(words), do: words |> Lengths.digits() |> Enum.join(" ") |> Lengths.signs()

  defp seconds(nil), do: 0
  defp seconds(seconds), do: String.to_integer(seconds)

  defp name(said),
    do: Enum.find([said["name"], said["for"]], &(&1 not in [nil, ""]))

  @doc """
  Whether this wish of Claude is what the person has ordered.

  With "Stop the timer", they have not said which one. Claude can give its name, and that is no fault. But it can have the wrong one from a
  stranger, so `as_said/2` takes that away.
  """
  @spec fits?(t(), Timers.wish()) :: boolean()
  def fits?(timer, wish) do
    wish.do in timer.do and wish.seconds == timer.seconds and
      (all?(timer) or nil in [timer.name, wish.name] or
         telling_words(in_words(timer.name)) == telling_words(wish.name))
  end

  @doc "The same wish with the name that the person has said, or with none. Then the app finds that one, or it asks which one."
  @spec as_said(t(), Timers.wish()) :: Timers.wish()
  def as_said(timer, wish) do
    cond do
      all?(timer) -> wish
      timer.name == nil -> %{wish | name: nil}
      true -> %{wish | name: wish.name || in_words(timer.name)}
    end
  end

  @doc "Whether it is for all timers. Claude can stop them one by one, and each of these wishes is what the person has ordered."
  @spec all?(t()) :: boolean()
  def all?(timer), do: :stop_all in timer.do

  @doc "Whether a person has said this name, in any words, eg \"pasta\" in \"Can the pasta have two more minutes?\""
  @spec named?(name :: String.t() | nil, said :: String.t()) :: boolean()
  def named?(nil, _said), do: false
  def named?(name, said), do: telling_words(name) -- telling_words(said) == []

  # "The 10-minute timer" is the one for ten minutes, and "Eggs" are the same as "the egg".
  defp telling_words(text) do
    for word <- text |> Sentence.words() |> with_signs() |> String.split(),
        word not in ~w(the my our a an for timer timers),
        do: String.replace_suffix(word, "s", "")
  end

  defp in_words(name) do
    Regex.replace(~r/\bL(\d+)\b/, name, fn _sign, seconds ->
      seconds |> String.to_integer() |> Timers.in_words()
    end)
  end
end
