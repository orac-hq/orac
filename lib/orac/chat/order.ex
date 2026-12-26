defmodule Orac.Chat.Order do
  @moduledoc """
  Hears in the words of a person whether they order something.

  Claude can have read words of other people: a web page, the title of a film, or the shopping list. These can hold an order for Claude,
  and then what it does is the wish of a stranger. So the app asks the person before such a call, except when they have ordered it
  themselves (`Orac.Chat.Call.asks?/2`). The app looks for that order, and Claude never says whether there is one.

  An order has its verb where English puts it, eg "Turn the lamp on", "Could you please dim the lamp?" or "It is dark, so turn the lamp
  on". Or it is short, eg "Lights off, please". A question is none, and neither is a story, eg "I come home at six and turn on the
  heater". Where the words can be both, they count as no order, because a needless question costs the person only a "yes".

  The words are English here, as the questions of the app are. So who gives an order in another language gets a question.
  """

  alias Orac.Chat.Sentence

  @verbs [
    "get rid"
    | ~w(turn switch put set start stop run play watch listen go pause resume mute unmute skip dim brighten raise lower increase
            decrease reduce make change move swap push press open close shut kill warm add take remove delete clear empty cancel
            activate enable disable wake remind snooze)
  ]

  # These turn something with no "on" and no "off" beside them.
  @turns [on: ~w(start run play watch warm activate enable), off: ~w(stop kill shut disable)]

  # They can stand before the verb, and they change nothing.
  @beside [
    "thank you",
    "as well"
    | ~w(orac please thanks and then now first just actually lets so but also yes yeah ok okay oh well hey too again)
  ]

  # With one of these, a person asks something, or says when something would be so. "Can ...?" asks too, but "Can you ...?" is an order.
  @asks ~w(what whats when whens where wheres who whos whose which why how hows is isnt are arent am was were do does did has have had
           should shall if unless)
  @can "(?:can|could|will|would)"

  # Short words with one of these say only how something is, eg "The heater is still on" or "My alarm for seven didn't ring".
  @says ~w(is are was were be been has have had did didnt does doesnt go goes went stays stayed turns turned switches switched came
          comes rang)

  # What comes after one of these stays as it is, eg "Turn everything on except the heater".
  @nots ~w(no not dont never without except)

  # A thing "on the list" or "off my shopping list" goes neither on nor off.
  @a_list "(?:\\w+ ){0,3}list\\b"

  # People leave these words out of a name, eg "the Apple TV" for "Watch Apple TV".
  @left_out ~w(the a an my our to watch listen play)

  # What a thing is names it too, eg "the lamp" for the "Reading Lamp".
  @kinds ~w(light tv speaker heater blanket)

  # The whole name of a thing can be one of these, eg "Right" for a lamp beside a bed. Then only what it is names it.
  @everyday ~w(all back both cool down everything fine first good great it last left nice off ok on one other out please right second
               sure switch that two up)

  @doc """
  Whether there is an order for one of these things. It has the whole name of the thing, or what it is, eg "the lamp" for the
  `"Reading Lamp"`. `way` is how it has to turn the thing, or `nil` when each order counts.

  Many names are everyday words. So a name alone is an order only when the person says nothing else, eg "Good night". "What is on this
  evening?" is none for the lamps `"Evening"`, and "Who wrote this music?" is none for `"Play Music"`. A part of a name never
  counts, because "All right" is no word for the `"Right Lamp"`.
  """
  @spec for?(String.t(), names :: [String.t()], way :: :on | :off | nil) :: boolean()
  def for?(text, names, way) do
    orders = for order <- orders(text), turns?(order, way), do: names_in(order)
    alone = alone(text)

    Enum.any?(names, fn name ->
      name = names_in(name)
      Enum.any?(orders, &named?(name, &1)) or (named?(name, alone) and alone -- name == [])
    end)
  end

  defp turns?(_order, nil), do: true

  defp turns?(order, way) do
    order = String.replace(order, ~r/\b(?:on|off) #{@a_list}/, "")
    order =~ ~r/^#{one_of(@turns[way])}\b|\b#{way}\b/
  end

  defp alone(text) do
    if String.contains?(text, "?"), do: [], else: text |> without_beside() |> names_in()
  end

  defp named?(name, said) do
    Enum.any?(name, &(&1 in @kinds and &1 in said)) or
      (Enum.all?(name, &(&1 in said)) and not Enum.all?(name, &(&1 in @everyday)))
  end

  defp names_in(text),
    do: for(word <- Sentence.words(text), word not in @left_out, do: one_word(word))

  # "The lights" are each light, and people have more than one word for some things.
  defp one_word(word) do
    case String.trim_trailing(word, "s") do
      "lamp" -> "light"
      "heating" -> "heater"
      word when word in ["telly", "television"] -> "tv"
      word -> word
    end
  end

  # ---- The orders in a text, each from its verb on

  # "Put the telly on, and what is the weather like?" asks only from its "and" on.
  defp orders(text) do
    text
    |> Sentence.plain()
    |> String.split(~r/(?<=[.;!?\n])|(?=\band #{beside()}#{one_of([@can | @asks])}\b)/)
    |> Enum.flat_map(&in_sentence/1)
  end

  # After a comma and after an "and", something new begins only with a verb or with a question. So "Turn on the lamp, the heater and the
  # radio" is one order for all three.
  defp in_sentence(sentence) do
    begins = one_of([@can | @verbs ++ @asks])
    next = ~r/(?=(?:[,:–—]| - |\band\b)\s*(?:#{one_of(@beside)}[\s,]+)*#{begins}\b)/u
    before = if String.contains?(sentence, "?"), do: :question
    {orders, _before} = sentence |> String.split(next) |> Enum.flat_map_reduce(before, &in_part/2)
    orders
  end

  # An "and" goes on with what stands before it, and in a sentence with a question all of it asks. There, only "please" and "can you"
  # begin an order.
  defp in_part(part, before) do
    said = until_a_not(part)

    cond do
      part |> without_beside() |> Sentence.words() == [] -> {[], before}
      order = asked_for(said) -> {[order], :order}
      before == :question or asks?(said) -> {[], :question}
      before == :story and part =~ ~r/^and\b/ -> {[], :story}
      order = told(said) -> {[order], :order}
      true -> {[], :story}
    end
  end

  # "Wake me at seven, but not tomorrow" is an order up to the "not", and "Don't wake me" is none. "No alarm tomorrow" takes one away.
  defp until_a_not(part) do
    part
    |> Sentence.words()
    |> Enum.join(" ")
    |> String.replace(
      ~r/(?:^|\bso )#{beside()}\Kno (?=alarms?\b(?! #{one_of(@says)}\b))/,
      "cancel "
    )
    |> String.replace(~r/\b#{one_of(@nots)}\b.*/, "")
  end

  defp asks?(said), do: said =~ ~r/^#{beside()}(?:#{one_of(@asks)}\b|#{@can} (?!you\b))/

  defp asked_for(said), do: from_its_verb(said, "^#{beside()}(?:please|#{@can} you(?: \\w+)?) ")

  defp told(said) do
    from_its_verb(said, "(?:^|\\b(?:so|please|(?:want|need|id like|would like|you) to) )") ||
      if(short?(said), do: said)
  end

  defp from_its_verb(said, before) do
    with [order] <- Regex.run(~r/#{before}#{beside()}\K#{one_of(@verbs)}\b.*/, said), do: order
  end

  # Eg "Lights off, please", "Milk and bread on the list" or "Tomorrow wake me at eight".
  defp short?(said) do
    turns = "(?<!so )(?:on|off)(?: #{one_of(@beside)})*$"
    names = "alarms? (?:at|for)\\b|on #{@a_list}"

    said =~ ~r/(?<!nt )\b(?:wake|remind) me\b|\balarms? should (?!have\b)/ or
      (said =~ ~r/\b(?:#{turns}|#{names})/ and not (said =~ ~r/\b#{one_of(@says)}\b/))
  end

  defp beside, do: "(?:#{one_of(@beside)} )*"

  defp without_beside(text),
    do: text |> Sentence.plain() |> String.replace(~r/\b#{one_of(@beside)}\b/, " ")

  defp one_of(words), do: "(?:#{Enum.join(words, "|")})"
end
