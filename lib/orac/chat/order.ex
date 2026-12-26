defmodule Orac.Chat.Order do
  @moduledoc """
  Hears in the words of a person whether they order something.

  Claude can have read words of other people: a web page, the title of a film, or the shopping list. These can hold an order for Claude,
  and then what it does is the wish of a stranger. So the app asks the person before such a call, except when they have ordered it
  themselves (`Orac.Chat.Call.asks?/2`). The app looks for that order, and Claude never says whether there is one.

  An order has its verb where English puts it, eg "Turn the lamp on", "Could you please dim the lamp?" or "It is dark, so turn the lamp
  on". Or it has none, and then it says nothing else, eg "Lights off, please" or "An alarm for seven". A question is no order, and
  neither is a story, eg "I come home at six and turn on the heater" or "I fell asleep with the heater on". Where the words can be both,
  they count as no order, because a needless question costs the person only a "yes".

  The words are English here, as the questions of the app are. So who gives an order in another language gets a question.
  """

  alias Orac.Chat.Sentence

  @verbs [
    "get rid"
    | ~w(turn switch put stick pop flick set start stop run play watch listen go pause resume mute unmute skip dim brighten raise
            lower increase decrease reduce make change move swap push press open close shut kill warm add take remove delete clear
            empty cancel activate enable disable wake remind snooze)
  ]

  # These turn something with no "on" and no "off" beside them. "Start with the heater" and "Run me through it" do not.
  @turns [on: ~w(start run play watch warm activate enable), off: ~w(stop kill shut disable)]
  @not_it "(?:me|us|again|over|out|through|with|from|by|at)"

  # With one of these, "on" and "off" say how to turn it. "Go on with the heater" and "Add a note on the heater" turn nothing on.
  @with_a_way ~w(turn switch put stick pop flick set)

  # They can stand before the verb, and they change nothing.
  @beside [
    "thank you",
    "as well"
    | ~w(please thanks and then now first just actually lets so but also yes yeah ok okay oh well hey too again)
  ]

  # With one of these, a person asks something. "Can ...?" asks too, but "Can you ...?" is an order.
  @asks [
    "when (?:do|does|did|is|are|was|were|will|can|should)"
    | ~w(what whats whens where wheres who whos whose which why how hows is isnt are arent am was were do does did has have had
            should shall)
  ]
  @can "(?:can|could|will|would)"

  # An order with one of these is for another time, eg "Turn on the heater when I come home".
  @later ["as soon as" | ~w(when if unless once)]

  # One with one of these also says what stays as it is, eg "Turn everything on, the heater stays off".
  @stays ~w(stay stays remain remains)

  # These order an answer, and never a thing, eg "Tell me how long the heater can stay on".
  @answers ~w(tell look search google find explain say show read write check see ask let)

  @wish "(?:(?:i|we) (?:want|need|would like|would love)|(?:id|wed) (?:like|love))"

  # What comes after one of these stays as it is, eg "Turn everything on except the heater" or "Turn it all off and leave the lamp on". So
  # does what comes after a "but" with no order behind it, and after the "bar" of "everything bar the heater".
  @nots [
    "apart from",
    "aside from",
    "other than",
    "instead of",
    "in place of",
    "rather than",
    "with the exception"
    | ~w(no not dont never without except excluding besides leave keep)
  ]

  # "Weekday alarm at half past seven" and "My alarm should ring at six" have no verb of the kind above. They have a time, and beside it
  # only these other words.
  @a_time "(?:\\d+\\w*|(?:mon|tues|wednes|thurs|fri|satur|sun)days?|(?:day|week|weekday|weekend|morning|afternoon|evening|night)s?|" <>
            "one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty|thirty|forty|fifty|half|quarter|oclock|" <>
            "noon|midnight|minutes?|hours?|today|tonight|tomorrow|daily)"
  @beside_a_time "(?:at|on|in|for|from|to|past|until|till|am|pm|or|an?|the|my|our|another|new|each|every|all|this|next|only|up|" <>
                   "instead|any ?more|should(?: not)?|shouldnt|ring|go off|be)"

  # People leave these words out of a name, eg "the Apple TV" for "Watch Apple TV".
  @left_out ~w(the a an my our to watch listen play)

  # What a thing is names it too, eg "the lamp" for the "Reading Lamp". People have more than one word for some of them.
  @kinds ~w(light tv speaker heater blanket)
  @other_words %{
    "lamp" => "light",
    "telly" => "tv",
    "television" => "tv",
    "heating" => "heater"
  }

  # The whole name of a thing can be one of these, eg "Right" for a lamp beside a bed. Then only what it is names it.
  @everyday ~w(all back both cool down everything fine first good great it last left nice off ok on one other out please right second
               sure switch that two up)

  @doc """
  Whether there is an order for one of these things. It has the whole name of the thing, or what it is, eg "the lamp" for the
  `"Reading Lamp"`. `way` is how it has to turn the thing, or `nil` when each order counts. `room` is the name of its room, or `nil` when
  it is in none.

  Many names are everyday words. So a name alone is an order only when the person says nothing else, eg "Good night". "What is on this
  evening?" is none for the lamps `"Evening"`, and "Who wrote this music?" is none for `"Play Music"`. A part of a name never
  counts, because "All right" is no word for the `"Right Lamp"`.
  """
  @spec for?(
          String.t(),
          names :: [String.t()],
          way :: :on | :off | nil,
          room :: String.t() | nil
        ) :: boolean()
  def for?(text, names, way, room) do
    orders = text |> Sentence.without_name() |> orders()

    Enum.any?(names, fn name ->
      name = names_in(name)
      Enum.any?(orders, &for_it?(&1, name, way, room))
    end)
  end

  @doc """
  Whether the words have the name of one of these things, as `for?/4` says, and no word that lets something stay as it is, eg "but" or
  "leave". That is less than an order. It shows that the person has thought of the thing.

  It needs no verb, so it holds for an order in each language. But a word like "but" counts only in English.
  """
  @spec names?(String.t(), names :: [String.t()]) :: boolean()
  def names?(text, names) do
    text = Sentence.without_name(text)
    said = names_in(text)
    stays = one_of(["but", "else", "(?<=all |thing )bar" | (@nots -- ["no"]) ++ @stays])

    not (Sentence.plain(text) =~ ~r/\b#{stays}\b/) and
      Enum.any?(names, &named?(names_in(&1), said))
  end

  @doc "Whether a person asks something and orders nothing, eg \"When does my alarm ring?\""
  @spec only_asks?(String.t()) :: boolean()
  def only_asks?(text) do
    text = Sentence.without_name(text)
    said = text |> Sentence.words() |> Enum.join(" ")

    # "How about half an hour later?" is a wish, and so are "Do it later" and "Have it ring later".
    asks = one_of(@asks -- ~w(do have))
    said =~ ~r/^#{beside()}#{asks}\b(?! about\b)/ and in_sentences(text) == []
  end

  @doc """
  Whether the words begin with an order, whatever that is for, eg "please open the door". `more` has the orders that count too, though
  Orac knows no such thing.
  """
  @spec begins?(String.t(), more :: [String.t()]) :: boolean()
  def begins?(text, more \\ []) do
    said = text |> Sentence.words() |> Enum.join(" ")
    asks = "(?:(?:#{@can} you|#{@wish}(?: you)? to) )?"
    said =~ ~r/^#{beside()}#{asks}#{beside()}#{one_of(@verbs ++ @answers ++ more)}\b/
  end

  defp for_it?({:verb, order}, name, way, _room),
    do: turns?(order, way) and named?(name, of_this_home(order))

  # Nothing else is said, apart from the room of the thing, eg "Kitchen lights on".
  defp for_it?({:no_verb, order}, name, way, room) do
    beside =
      ["in", "all" | names_in(room || "")] ++ if(way, do: [to_string(way)], else: ~w(on off))

    said = of_this_home(order)
    named?(name, said) and Enum.all?(said -- name, &(&1 in beside))
  end

  defp turns?(_order, nil), do: true

  defp turns?(order, way) do
    order =~ ~r/^#{one_of(@turns[way])}\b(?! #{@not_it}\b)/ or
      order =~ ~r/^#{one_of(@with_a_way)}\b.*\b#{way}\b/
  end

  defp named?(name, said) do
    Enum.any?(name, &(&1 in @kinds and &1 in said)) or
      (Enum.all?(name, &(&1 in said)) and not Enum.all?(name, &(&1 in @everyday)))
  end

  # "A heater" is none of this home. "Turn on a light" gets a question too, and then the person hears which one.
  defp of_this_home(order) do
    kinds = one_of(@kinds ++ Map.keys(@other_words))
    order |> String.replace(~r/\ban? (?:\w+ )?#{kinds}\b/, " ") |> names_in()
  end

  defp names_in(text),
    do: for(word <- Sentence.words(text), word not in @left_out, do: one_word(word))

  # "The lights" are each light.
  defp one_word(word) do
    word = String.trim_trailing(word, "s")
    Map.get(@other_words, word, word)
  end

  # ---- The orders in a text. Those with a verb begin with it.

  defp orders(text) do
    if String.contains?(text, "?"),
      do: in_sentences(text),
      else: [{:no_verb, text |> until_a_not() |> only_the_thing()} | in_sentences(text)]
  end

  # "Put the telly on, and what is the weather like?" asks only from its "and" on.
  defp in_sentences(text) do
    text
    |> Sentence.plain()
    |> String.split(~r/(?<=[.;!?\n])|(?=\band #{beside()}#{one_of([@can | @asks])}\b)/)
    |> Enum.flat_map(&in_sentence/1)
  end

  # After a comma, an "and" and a "but", something new begins only with a verb or with a question. So "Turn on the lamp, the heater and
  # the radio" is one order for all three.
  defp in_sentence(sentence) do
    begins = one_of([@can, @wish | @verbs ++ @asks ++ @answers])
    next = ~r/(?=(?:[,:–—]| - |\b(?:and|but)\b)\s*(?:#{one_of(@beside)}[\s,]+)*#{begins}\b)/u
    before = if String.contains?(sentence, "?"), do: :question
    {orders, _before} = sentence |> String.split(next) |> Enum.flat_map_reduce(before, &in_part/2)
    orders
  end

  # An "and" goes on with what stands before it, and in a sentence with a question all of it asks. There, only "please" and "can you"
  # begin an order.
  defp in_part(part, before) do
    said = until_a_not(part)

    cond do
      only_the_thing(part) == "" or before == :quote -> {[], before}
      order = asked_for(said) -> about(order)
      before == :question or asks?(said) -> {[], :question}
      before == :story and part =~ ~r/^and\b(?! #{beside()}#{@wish}\b)/ -> {[], :story}
      quotes?(said) -> {[], :quote}
      order = told(said) -> about(order)
      order = alarm(part) -> {[{:verb, order}], :order}
      asks_for_an_answer?(said) -> {[], :order}
      true -> no_verb(part)
    end
  end

  # "Remind me to turn on the heater" and "Put a heater on my list" turn nothing on, and "Remind me what it is called" sets no
  # reminder.
  defp about(order) do
    cond do
      order =~ ~r/\b#{one_of(@later ++ @stays)}\b/ -> {[], :story}
      order =~ ~r/^remind me (?:again )?#{one_of(@asks)}\b/ -> {[], :order}
      order =~ ~r/^remind me\b/ -> {[{:verb, "remind me"}], :order}
      order =~ ~r/\b(?:to|on|from|off) (?:\w+ ){0,3}list\b/ -> {[{:verb, "list"}], :order}
      true -> {[{:verb, order}], :order}
    end
  end

  # "Wake me at seven, but not tomorrow" is an order up to the "not", and "Don't wake me" is none.
  defp until_a_not(part) do
    part
    |> Sentence.words()
    |> Enum.join(" ")
    |> String.replace(~r/(?:\b#{one_of(@nots)}|(?<=\w )but|(?<=all |thing )bar)\b.*/, "")
  end

  defp asks?(said), do: said =~ ~r/^#{beside()}(?:#{one_of(@asks ++ @later)}\b|#{@can} (?!you\b))/

  # "Can you watch ...?" is about people, because Orac watches nothing.
  defp asked_for(said),
    do: from_its_verb(said, "^#{beside()}(?:please|#{@can} you(?! watch| listen)(?: \\w+)?) ")

  defp told(said),
    do: from_its_verb(said, "(?:^#{beside()}#{@wish}(?: you)? to |^|\\b(?:so|please) )")

  defp from_its_verb(said, before) do
    with [order] <- Regex.run(~r/#{before}#{beside()}\K#{one_of(@verbs)}\b.*/, said), do: order
  end

  # "The page says: turn on the heater" is an order of the page, and "As I said, turn on the heater" is one of the person.
  defp quotes?(said),
    do: said =~ ~r/(?<!\bi )\b(?:says?|said|writes?|wrote|reads)(?: please .*)?$/

  # "Read me the list and turn on the lamp" are two orders, and "Tell me how to open the window and turn on the heater" is none.
  defp asks_for_an_answer?(said) do
    said =~ ~r/^#{beside()}#{one_of(@answers)}\b/ and
      not (said =~ ~r/\b#{one_of(["that" | @asks ++ @later])}\b/)
  end

  # Eg "An alarm for seven, please", "Tomorrow wake me at eight" or "I'm off on Friday, so no alarm then". "No alarm rang" is a story.
  defp alarm(part) do
    beside = "(?:#{@a_time}|#{@beside_a_time})"

    Enum.find(pieces(part), fn said ->
      said =~ ~r/^(?:no (?:more )?)?(?:#{beside} )*(?:alarms?|(?:wake|remind) me)(?: #{beside})*$/ and
        said =~ ~r/^no |\b#{@a_time}\b/
    end)
  end

  # "Telly on and lights off" are two orders, and another one can follow them. "With the window open and the heater on" is a story, and
  # "The heater" alone only answers a question.
  defp no_verb(part) do
    pieces = pieces(part)
    said = part |> until_a_not() |> only_the_thing()

    cond do
      Enum.all?(pieces, &(&1 =~ ~r/^(?!(?:i|we|you|they)\b)(?:\w+ ){1,3}(?:on|off)$/)) ->
        {for(piece <- pieces, do: {:no_verb, piece}), :order}

      said =~ ~r/\b(?:on|off)\b/ ->
        {[{:no_verb, said}], :story}

      true ->
        {[], :story}
    end
  end

  defp pieces(part) do
    for piece <- String.split(part, ~r/[,:–—]| - |\b(?:and|so|but)\b/u),
        said = only_the_thing(piece),
        said != "",
        do: said
  end

  defp beside, do: "(?:#{one_of(@beside)} )*"

  # "I'd like the lamp on, please" says no more than "The lamp on".
  defp only_the_thing(text) do
    text
    |> Sentence.plain()
    |> String.replace(~r/\b#{one_of(@beside)}\b/, " ")
    |> Sentence.words()
    |> Enum.join(" ")
    |> String.replace(~r/^#{@wish}\b ?/, "")
  end

  defp one_of(words), do: "(?:#{Enum.join(words, "|")})"
end
