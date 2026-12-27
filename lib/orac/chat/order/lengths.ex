defmodule Orac.Chat.Order.Lengths do
  @moduledoc """
  Reads how long something is, in the words of a person, eg "half an hour" or "ten more minutes".

  A length becomes one sign: `L` and its seconds, eg `"L600"`. So a sentence has one word for it, whatever a person says. More time has a
  "more" behind the sign. So "ten more minutes", "another ten minutes" and "ten minutes longer" are all `"L600 more"`.
  """

  alias Orac.Chat.Order.Words

  @small ~w(one two three four five six seven eight nine)
  @teens ~w(ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen)
  @tens ~w(twenty thirty forty fifty sixty seventy eighty ninety)
        |> Enum.with_index(2)
        |> Map.new(fn {word, tens} -> {word, tens * 10} end)
  @numbers (@small ++ @teens) |> Enum.with_index(1) |> Map.new() |> Map.merge(@tens)

  # "An hour and a half", "two and a half hours" and "an hour and ten minutes" are each one length. Each unit has its seconds, and the one
  # behind it is a sixtieth of it.
  @units for {unit, next, seconds} <- [{"hour", "minute", 3_600}, {"minute", "second", 60}],
             count = "\\b(an?|[1-9]\\d{0,2})( ½)? #{unit}s?( ½)?",
             rest = "(?:(?: and)? ([1-9]\\d?) #{next}s?)?(?= |$)",
             do: {Regex.compile!(count <> rest), seconds}

  @doc "The same words with each number in digits, eg `\"25\"` for \"twenty five\"."
  @spec digits([String.t()]) :: [String.t()]
  def digits([ten, one | words]) when is_map_key(@tens, ten) and one in @small,
    do: ["#{@tens[ten] + @numbers[one]}" | digits(words)]

  def digits([word | words]), do: ["#{@numbers[word] || word}" | digits(words)]
  def digits([]), do: []

  @doc "The same text with a sign for each length in it. Its numbers are in digits by then."
  @spec signs(String.t()) :: String.t()
  def signs(text) do
    text
    # At first, each "more" goes in front of its length.
    |> String.replace(~r/\b(\d+) (?:more|extra) (?=(?:hour|minute|second)s?\b)/, "more \\1 ")
    |> String.replace(~r/\ban(?:other| extra) (?=(?:hour|minute)\b)/, "more an ")
    |> String.replace(~r/\ban(?:other| extra) (?=\d|half\b|(?:a )?quarter\b)/, "more ")
    |> String.replace(~r/\bhalf (?:an )?hour\b/, "L1800")
    |> String.replace(~r/\b3 quarters of an hour\b/, "L2700")
    |> String.replace(~r/\b(?:a )?quarter of an hour\b/, "L900")
    |> String.replace(~r/\bhalf (?:a )?minute\b/, "L30")
    |> with_units()
    |> String.replace(~r/\b([1-9]\d{0,2}) seconds?\b/, "L\\1")
    |> String.replace(~r/\bmore (L\d+)\b/, "\\1 more")
    |> String.replace(~r/\b(L\d+) (?:longer|extra)\b/, "\\1 more")
    |> String.replace(~r/\bmore(?: more)+\b/, "more")
  end

  @doc "These words in one text, with a sign for each length, eg `\"the L600 timer\"`."
  @spec with_signs([String.t()]) :: String.t()
  def with_signs(words), do: words |> digits() |> Enum.join(" ") |> signs()

  defp with_units(text) do
    for {length, unit} <- @units, reduce: text do
      text ->
        Regex.replace(length, text, fn _all, count, half, half_behind, rest ->
          halves = Enum.count([half, half_behind], &(&1 != ""))
          "L#{number(count) * unit + halves * div(unit, 2) + number(rest) * div(unit, 60)}"
        end)
    end
  end

  defp number(""), do: 0
  defp number(one) when one in ["a", "an"], do: 1
  defp number(digits), do: String.to_integer(digits)

  @doc """
  Whether a person has said that they want to sleep so many minutes longer, in any words. A number alone counts too, eg in "Snooze for
  twenty". But it needs one of these words beside it, because it can also be a time of the clock or a channel.
  """
  @spec said?(String.t(), minutes :: pos_integer()) :: boolean()
  def said?(text, minutes) do
    alone = "\\b(?:snooze|sleep|more)(?: for)? #{minutes}\\b|\\b#{minutes} (?:more|longer)\\b"
    said = ~r/\bL#{minutes * 60}\b|#{alone}/
    text |> sentences() |> Enum.any?(&(&1 =~ said))
  end

  @doc "Whether a person has said so much more time, in any words, eg in \"Can I have five more minutes?\""
  @spec more?(String.t(), seconds :: pos_integer()) :: boolean()
  def more?(text, seconds) do
    said = ~r/\bL#{seconds} more\b|\badd L#{seconds}\b/
    text |> sentences() |> Enum.any?(&(&1 =~ said))
  end

  defp sentences(text),
    do: for({words, _question?} <- Words.sentences(text), do: with_signs(words))
end
