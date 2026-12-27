defmodule Orac.TestForms do
  @moduledoc """
  One sentence in each form in which a person can write it, or a speech-to-text. So "I'm up until seven", "I am up till 7" and "Im up
  until 7" all say the same.

  The tests read their sentences with `in_each_form/2`. So no reader can know a word in one form and miss it in another one.
  """

  import ExUnit.Assertions, only: [assert: 1]

  # The ends of a short form and of the same in full, for each of these words.
  @ends [
    {~w(do does did is are was were have has had could would should must need), "n't", " not"},
    {~w(I we you they it that), "'ll", " will"},
    {~w(we you they), "'re", " are"},
    {~w(it that what where who when how there), "'s", " is"},
    {~w(I), "'m", " am"},
    {~w(I we), "'d like", " would like"},
    {~w(I we), "'d love", " would love"},
    {~w(I we), "'d rather", " would rather"},
    {~w(I we you), "'ve got", " have got"},
    {~w(I we you), "'ve been", " have been"}
  ]
  @pairs [{"can't", "cannot"}, {"won't", "will not"}] ++
           for({words, short, full} <- @ends, word <- words, do: {word <> short, word <> full})

  @in_full Map.new(@pairs, fn {short, full} -> {String.downcase(short), full} end)
  @short Map.new(@pairs, fn {short, full} -> {String.downcase(full), short} end)

  @a_short_form Regex.compile!("\\b(?:#{@in_full |> Map.keys() |> Enum.join("|")})\\b", "iu")

  # "So it is." has no short form.
  @a_full_form @short
               |> Map.keys()
               |> Enum.map_join("|", &if(&1 =~ ~r/not$/, do: &1, else: &1 <> "(?= \\p{L})"))
               |> then(&Regex.compile!("\\b(?:#{&1})\\b", "iu"))

  # Nobody says "Is not the heater on?" for "Isn't the heater on?".
  @asks_with_a_not ~r/(?:\A|[.!?,;:] |\b(?:why|and|so|but|or) )\p{L}+n't (?:i|you|we|they|it|he|she|there|the|my|our|this|that)\b/iu

  # A speech-to-text or a quick finger can leave the apostrophe out. But the other short forms are other words then, eg "ill" and "were".
  # And "Fridays alarm" is the one on each Friday.
  @clear_without_a_mark ~r/\b(?:\p{L}+n't|I'm|I've|(?:let|that|what|where|who|how|there)'s)\b/iu

  @small ~w(one two three four five six seven eight nine)
  @teens ~w(ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen)
  @tens ~w(twenty thirty forty fifty sixty seventy eighty ninety)
  @from_twenty for ten <- @tens, one <- ["" | @small], do: String.trim("#{ten}-#{one}", "-")
  @in_words for {words, number} <- Enum.with_index(@small ++ @teens ++ @from_twenty, 1),
                into: %{},
                do: {"#{number}", words}
  @in_digits Map.new(@in_words, fn {number, words} -> {words, number} end)

  # "One" is no number in "the one in here".
  @a_number "(?:#{Enum.join(@tens, "|")})(?:[- ](?:#{Enum.join(@small, "|")}))?|#{Enum.join(tl(@small) ++ @teens, "|")}"

  @doc "What `read` says of this sentence. The test fails when it says something else of the same sentence in another form."
  @spec in_each_form(String.t(), read :: (String.t() -> said)) :: said when said: term()
  def in_each_form(text, read) do
    says = read.(text)
    for form <- forms(text), do: assert({form, read.(form)} == {form, says})
    says
  end

  @doc "The same sentence in its other forms."
  @spec forms(String.t()) :: [String.t()]
  def forms(text) do
    [String.replace(text, "’", "'")]
    |> and_with([&in_digits/1, &in_words/1])
    |> and_with([&in_full/1, &short/1, &without_marks/1, &with_round_marks/1])
    |> and_with([&with_spaces/1, &with_hyphens/1, &with_till/1, &with_points/1])
    |> List.delete(text)
  end

  defp and_with(forms, ways),
    do: Enum.uniq(forms ++ for(form <- forms, way <- ways, do: way.(form)))

  defp short(text), do: swap(text, @a_full_form, @short)

  defp in_full(text) do
    if text =~ @asks_with_a_not, do: text, else: swap(text, @a_short_form, @in_full)
  end

  # The first letter stays as it is.
  defp swap(text, words, others) do
    String.replace(text, words, fn said ->
      {first, _rest} = String.split_at(said, 1)
      {_first, rest} = String.split_at(others[String.downcase(said)], 1)
      first <> rest
    end)
  end

  defp without_marks(text),
    do: String.replace(text, @clear_without_a_mark, &String.replace(&1, "'", ""))

  defp with_round_marks(text), do: String.replace(text, "'", "’")

  # "Seven thirty" is a time.
  defp in_digits(text) do
    text
    |> String.replace(~r/\b(?:#{@a_number})\b/iu, fn said ->
      @in_digits[said |> String.downcase() |> String.replace(" ", "-")]
    end)
    |> String.replace(~r/\b(\d{1,2})[- ](\d\d)\b/, "\\1:\\2")
    |> String.replace(~r/(?<=\d) percent\b/, "%")
  end

  defp in_words(text) do
    text
    |> String.replace(~r/(?<=\d)%/, " percent")
    |> String.replace(~r/(?<=\d)(?=[ap]m\b)/, " ")
    |> String.replace(~r/\b([1-9]|1[0-2])[:.]([1-5]\d)\b/, "\\1 \\2")
    |> String.replace(~r/(?<![\d:.])\b\d{1,2}\b(?![:.]?\d)/, &Map.get(@in_words, &1, &1))
  end

  defp with_spaces(text), do: String.replace(text, ~r/(?<=[\p{L}\d])-(?=\p{L})/u, " ")

  defp with_hyphens(text),
    do: String.replace(text, ~r/(?<=\w) (?=(?:minute|hour) (?:timer|nap|snooze|break)\b)/, "-")

  defp with_till(text), do: String.replace(text, ~r/\buntil\b/, "till")

  defp with_points(text),
    do: String.replace(text, ~r/\b(\d+|#{@a_number}) ?([ap])m\b\.?/iu, "\\1 \\2.m.")
end
