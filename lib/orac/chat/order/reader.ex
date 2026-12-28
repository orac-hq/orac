defmodule Orac.Chat.Order.Reader do
  @moduledoc """
  Reads the orders out of what a person says.

  It reads a message whole or not at all. Each word has to be a name in this house or a word of `Orac.Chat.Order.Words`, in a place
  where that one can stand. So one word that can change what the others mean, eg "but" or "when", leaves the message without an order.

  A sentence has parts, with a comma or an "and" between them. A part has one way at most, eg "on", one thing and one room.
  With one way in the sentence, each thing behind it goes that way too, eg in "Turn on the lamp and the heater". A way at the
  end is also for the things in front of it, eg in "The lamp and the heater on".

  What a person asks orders nothing. But an order in front of the question counts, eg in "Turn on the lamp, and what is the
  weather like?", and so does a question with "can you". An alarm (`Orac.Chat.Order.Alarm`), a timer (`Orac.Chat.Order.Timer`)
  and the shopping list have words of their own.

  An order for a thing is for now. In "Wake me at seven and turn on the heater", the heater is for seven, so it is a `:later` one.

  "Play" and "Go on" need no name. They are for what is paused in the room of the person. With nothing paused there, "Play" is for each
  thing in the room that can play something. "Go on" is no order then, because it can mean that Claude should talk on. It means that too
  beside a question, eg in "Go on, tell me more".
  """

  alias Orac.Chat.Order
  alias Orac.Chat.Order.{Alarm, Names, Timer, Words}
  alias Orac.Chat.Sentence

  # What a person asks is not read. But one of these can take an order back, eg in "Turn the lamp on. What am I saying, leave it off."
  # "Did I leave the lamp on?" and "How long does coffee keep?" do not.
  @takes_back "no|not|dont|never|but|wait|forget|off|stop|cancel|instead|" <>
                "(?<!\\bi |we |you )(?:leave|keep) (?:it|them|that|this|the|all|everything)"

  # With one of these, they can ask about words that they have copied, eg in "Is this a scam? Turn on the heater."
  @copied "(?:this|that|these)(?! (?:you|morning|afternoon|evening|week|weekend|film|movie|show|song|music)\\b)|following|words?|" <>
            "sentence|phrase|opposite|means?|says?|said|write|explain|happens?|tell(?! (?:me|us)\\b)|" <>
            "read(?! (?:me|us|out|the|my|our)\\b)"

  @not_only_asks ~r/\b(?:#{@takes_back}|#{@copied})\b/

  # Free words, eg those for the shopping list, can mean the opposite with one of these, or have another order in them.
  @changes Words.changes() ++
             ~w(leave keep wait forget off stop cancel nothing except without only before after while add put take remove delete
                cross clear empty turn switch set start play wake remind)

  @free "(?!(?:#{Enum.join(@changes, "|")})\\b)[\\p{L}\\p{M}\\p{N},-]+"
  @list "(?:(?:the|my|our) )?(?:(?:shopping|grocery) )?list"
  @added "(?:add|put) (?<add>(?:#{@free} )+?)(?:on|onto|to)"
  @taken_off "(?:take|remove|delete|cross) (?<off>(?:#{@free} )+?)(?:off|from)"
  @swapped "(?:swap|replace|change) (?<old>(?:#{@free} )+?)(?:for|with|to) (?<new>(?:#{@free} )+?)on"
  @for_the_list ~r/\b(?:#{@added}|#{@taken_off}|#{@swapped}|clear|empty) #{@list}\b/u

  # "Add butter" says enough, also in "Add butter, and turn on the lamp". "Add two minutes" is for a timer.
  @not_for_a_list "(?:alarm|timer|list|hour|minute|second)s?\\b"
  @only_added ~r/\badd (?<add>(?:(?!#{@not_for_a_list})#{@free}(?: |$))+?)(?=$|(?:, )?(?:and )?(?:#{Enum.join(@changes, "|")})\b)/u

  # "Stop it with the timer" is about something else, and "Set a timer for the pasta" is about nothing else.
  @its_verb "(?:set|start|make|add|stop|cancel|pause|resume|restart|clear|turn off|switch off)"
  @its_name "(?:(?!(?:it|them|with|by|on)\\b)#{@free} ){0,8}"
  @a_timer ~r/^(?:#{@its_verb} )?#{@its_name}timers?(?: (?:for|to|called|named)(?: #{@free})+)?$/u

  @marks [",", "-", "–", "—"]

  # These name no time that comes, eg "Cancel my alarm".
  @at_once [:cancel, :cancel_all, :stop, :stop_all, :pause, :none]

  # When a person wants it: now, or at the time of an alarm or a timer. A wish beside a reminder is `:never` an order.
  @typep at :: :now | :later | :never

  # `sets?` is for an alarm or a timer with a time that comes.
  @typep part :: %{
           join: :and | :mark,
           words: [String.t()],
           pieces: [Words.piece() | Names.piece() | :unknown],
           lists: [Order.t()],
           you?: boolean(),
           wish?: boolean(),
           sets?: boolean(),
           at: at()
         }

  # What a part says of a thing, with the keys of its way. The way stands `:first` or `:last` there, or it has a verb and its thing beside
  # it (`:whole`), eg in "turn the heater on".
  @typep thing :: %{
           join: :and | :mark,
           wish?: boolean(),
           at: at(),
           way: nil | :turn | {[atom(), ...], :first | :last | :whole | :plays | :goes_on},
           what: Names.what() | :it | :one | nil,
           many: :all | :both | :some | nil,
           place: String.t() | :here | :house | nil
         }

  defguardp is_thing(piece)
            when piece in [:one, :it] or (is_tuple(piece) and elem(piece, 0) in [:name, :kind])

  @doc """
  The orders in a text, one sentence after the other. With a part that nobody can read, there is none. Only a question, and
  what it cannot read about a timer, are left out. `now` is the time by the clock of the house.
  """
  @spec read(String.t(), Names.t(), now :: NaiveDateTime.t() | nil) :: [Order.t()]
  def read(text, names, now) do
    sentences =
      for {words, question?} <- text |> Sentence.without_name() |> Words.sentences() do
        parts = for part <- words |> with_lists() |> split(), do: part(part, names, now)
        {parts, question?}
      end

    read =
      for sentence <- sentences |> without_go_on() |> with_later(),
          read = sentence(sentence, names, now),
          read != [],
          do: read

    case read do
      [[%{way: nil, what: {name, nil}, place: nil, at: :now}]] when name != nil ->
        activity(name, names)

      sentences ->
        orders =
          if :error in sentences, do: [], else: Enum.flat_map(sentences, &orders(&1, names))

        if takes_back?(orders),
          do: [],
          else: Enum.reject(orders, &match?({:thing, _keys, :it}, &1))
    end
  end

  # "Good night" is an order when a person says nothing else. "The lamp" and "Apple TV" alone do not say what to do with them.
  defp activity(name, names) do
    ids = for thing <- Names.which(names, {name, nil}, nil, nil), thing.alone?, do: thing.id
    if ids == [], do: [], else: [{:thing, [:power_on], ids}]
  end

  # ---- A sentence and its parts

  # `:asks` for one that orders nothing. Each word that is not in its question has a place, or it is an `:error`. So "Or not?" is one.
  @spec sentence({[part()], boolean()}, Names.t(), NaiveDateTime.t() | nil) ::
          [Order.t() | thing()] | :asks | :error
  defp sentence({parts, question?}, names, now) do
    {before, question} =
      parts |> Enum.reject(&says_nothing?/1) |> Enum.split_while(&(not asks?(&1)))

    asked = question |> Enum.flat_map(& &1.words) |> Enum.join(" ")
    order? = not question? or Enum.any?(parts, & &1.you?)
    orders = if asked =~ @not_only_asks, do: :error, else: parts(before, names, now)

    case {orders, question} do
      {:error, _question} -> :error
      # "Turn on the lamp, is that right?" is a question. "Turn on the lamp, and what is the weather like?" asks from its "and" on.
      {_orders, [%{join: :mark, pieces: [:asks | _others]} | _parts]} -> :asks
      {orders, [_asks_too | _parts]} -> orders
      {orders, []} -> if order?, do: orders, else: :asks
    end
  end

  defp asks?(%{pieces: [first | _others]}), do: first in [:asks, :tells]
  defp asks?(_nothing), do: false

  # Who asks something in the same message says "Go on" to Claude.
  defp without_go_on(sentences) do
    asks? = Enum.any?(sentences, fn {parts, _question?} -> Enum.any?(parts, &asks?/1) end)

    for {parts, question?} <- sentences do
      {Enum.reject(parts, &(asks? and match?([{:goes_on, _keys}], without_now(&1)))), question?}
    end
  end

  # An order for a thing is for now anyway.
  defp without_now(part), do: part.pieces -- [:this, :this, :now]

  # What goes on the shopping list can be any words. So these come out before anything else is read, and each stands as one word then.
  defp with_lists(words) do
    text = Enum.join(words, " ")

    for one <- String.split(text, @for_the_list, include_captures: true),
        {rest, lists} = for_the_list(one),
        word <-
          lists ++
            Enum.flat_map(String.split(rest, @only_added, include_captures: true), &only_added/1),
        do: word
  end

  defp for_the_list(text) do
    case Regex.named_captures(@for_the_list, text) do
      nil -> {text, []}
      %{"old" => old, "new" => new} when old != "" -> {"", [{:take_off, old}, {:add, new}]}
      %{"add" => "", "off" => off} when off in ["", "everything "] -> {"", [{:take_off, :all}]}
      %{"add" => "", "off" => off} -> {"", [{:take_off, off}]}
      %{"add" => add} -> {"", [{:add, add}]}
    end
  end

  defp only_added(text) do
    case Regex.named_captures(@only_added, text) do
      nil -> String.split(text)
      %{"add" => add} -> [{:add, add}]
    end
  end

  defp split(words) do
    {last, parts} =
      Enum.reduce(words, {{:mark, []}, []}, fn word, {{join, said}, parts} ->
        case {join(word), said} do
          {nil, _said} -> {{join, [word | said]}, parts}
          # ", and" is an "and".
          {new, []} -> {{if(:and in [join, new], do: :and, else: :mark), []}, parts}
          {new, _said} -> {{new, []}, [{join, Enum.reverse(said)} | parts]}
        end
      end)

    case last do
      {_join, []} -> Enum.reverse(parts)
      {join, said} -> Enum.reverse(parts, [{join, Enum.reverse(said)}])
    end
  end

  defp join("and"), do: :and
  defp join(mark) when mark in @marks, do: :mark
  defp join(_word), do: nil

  @spec part({:and | :mark, list()}, Names.t(), NaiveDateTime.t() | nil) :: part()
  defp part({join, words}, names, now) do
    {lists, words} = Enum.split_with(words, &is_tuple/1)
    pieces = can_i_have(for piece <- pieces(words, names), piece != :nothing, do: piece)
    others = Enum.reject(pieces, &(&1 in [:you, :wish]))

    part = %{
      join: join,
      words: words,
      pieces: others,
      lists: lists,
      you?: :you in pieces,
      wish?: :wish in pieces,
      sets?: false,
      at: :now
    }

    %{part | sets?: sets?(part, names, now)}
  end

  # "Can we have the lights on?" is an order. "Can I have a recipe?" and "Can I have the lamp on while I sleep?" only ask something.
  defp can_i_have([:can_i_have | pieces]),
    do: if(:unknown in pieces, do: [:asks | pieces], else: [:you, :wish | pieces])

  defp can_i_have(pieces), do: pieces

  @doc "The pieces of these words, in their order. The longest one goes first, and a name before the same words in the table."
  @spec pieces([String.t()], Names.t()) :: [Words.piece() | Names.piece() | :unknown]
  def pieces(words, names),
    do: words |> Enum.reject(&(&1 in Words.left_out())) |> longest_first(names)

  defp longest_first([], _names), do: []

  defp longest_first(words, names) do
    most = min(length(words), max(Words.longest(), names.longest))

    {piece, count} =
      Enum.find_value(most..1//-1, {:unknown, 1}, fn count ->
        said = Enum.take(words, count)
        piece = Names.piece(names, said) || for_whom(Words.piece(said), said, names)
        piece && {piece, count}
      end)

    [piece | words |> Enum.drop(count) |> longest_first(names)]
  end

  # "The lamp for the kids" can be the one in the `Kids Room`. In a house with no such name, it is only a reason.
  defp for_whom(:for, [_for | whom], names),
    do: if(Names.in_a_name?(names, whom), do: :unknown, else: :nothing)

  defp for_whom(another_piece, _said, _names), do: another_piece

  # "Right, lamp on" has one part that says something.
  defp says_nothing?(part), do: part.lists == [] and Enum.all?(part.pieces, &(&1 == :alone))

  defp parts(parts, names, now) do
    with {:ok, alarms, parts} <- alarms(parts, names, now),
         {lists, parts} = Enum.split_with(parts, &(&1.lists != [])),
         true <- Enum.all?(lists, &(&1.pieces -- [:this, :now] == [])),
         {timers, parts} = timers(parts, names, now),
         {:ok, things} <- things(parts),
         # In "Stop the timer and the lamp", the lamp has the way of the timer.
         true <- timers == [] or Enum.all?(things, &(&1.way != nil)) do
      Enum.flat_map(lists, & &1.lists) ++ alarms ++ timers ++ things
    else
      _it_cannot_be_read -> :error
    end
  end

  # ---- For now or for later

  # What comes behind an alarm or a timer is for that time, eg in "Wake me at seven and turn on the heater". A new sentence is for now,
  # but not one with a "then", or with an "and" in front. In "I need to turn off the heater, remind me at six", they only want to hear
  # of it.
  @spec with_later([{[part()], boolean()}]) :: [{[part()], boolean()}]
  defp with_later(sentences) do
    set? = fn {parts, _question?} -> Enum.any?(parts, & &1.sets?) end
    reminds? = &(&1.sets? and "remind" in &1.words)
    reminder? = Enum.any?(sentences, fn {parts, _question?} -> Enum.any?(parts, reminds?) end)

    {sentences, _before?} =
      Enum.map_reduce(sentences, false, fn {parts, question?} = sentence, before? ->
        wish? = reminder? and Enum.any?(parts, & &1.wish?)
        {count, at} = if wish?, do: {0, :never}, else: {for_now(parts, before?), :later}
        {now, others} = Enum.split(parts, count)
        {{now ++ Enum.map(others, &%{&1 | at: at}), question?}, before? or set?.(sentence)}
      end)

    sentences
  end

  # How many parts are for now. `before?` says whether a sentence before this one sets an alarm or a timer.
  defp for_now([%{join: :and} | _others], true), do: 0

  defp for_now(parts, before?) do
    later? = &(&1.sets? or (before? and "then" in &1.words))
    Enum.find_index(parts, later?) || length(parts)
  end

  # Whether a part has a time that comes. An alarm that nobody can read has one too.
  defp sets?(part, names, now) do
    cond do
      asks?(part) -> false
      :alarm in part.pieces -> part.words |> Alarm.read(names, now) |> for_later?()
      timer = Timer.read(part.words) -> for_later?([timer])
      true -> timer?(part)
    end
  end

  defp for_later?(:error), do: true
  defp for_later?(read), do: Enum.any?(read, &comes?/1)

  # "Snooze" names none either, and "Snooze for ten minutes" does.
  defp comes?(%{do: [:snooze], minutes: nil}), do: false
  defp comes?(%{do: what}), do: what -- @at_once != []

  # ---- The timers

  # What nobody can read of a timer is no order, eg a new one. And it is none for a thing either.
  defp timers(parts, names, now) do
    {timers, others} =
      parts
      |> Enum.map(&{&1, Timer.read(&1.words)})
      |> Enum.split_with(fn {part, timer} -> timer != nil or timer?(part) end)

    orders =
      for {part, timer} <- timers,
          timer != nil,
          order <- [{:timer, timer, nil} | rings_again(part, names, now)],
          do: order

    {orders, for({part, nil} <- others, do: part)}
  end

  # "Ten more minutes" can also be for the alarm that has just rung.
  defp rings_again(%{words: words}, names, now) do
    with [_ | _] = alarms <- Alarm.read(words, names, now),
         do: for(alarm <- alarms, do: {:alarm, alarm, nil}),
         else: (:error -> [])
  end

  defp timer?(%{words: words}), do: words |> Words.telling() |> Enum.join(" ") =~ @a_timer

  # ---- The alarms

  defp alarms(parts, names, now) do
    {said, others} =
      parts
      |> Enum.reduce([], &beside(&1, &2, names))
      |> Enum.reverse()
      |> Enum.split_with(&is_list/1)

    read = for words <- said, do: Alarm.read(words, names, now)

    if :error in read,
      do: :error,
      else: {:ok, for(alarm <- List.flatten(read), do: {:alarm, alarm, nil}), others}
  end

  # The words about an alarm are one list. The parts beside it go in there when they only say when it is, eg "and on Friday at eight".
  # What comes behind a reminder belongs to it, eg in "Remind me at six to shut the door and turn on the heater". So the heater has no
  # order there.
  defp beside(part, [before | others] = read, names) do
    alarm? = :alarm in part.pieces

    cond do
      is_list(before) and "remind" in before ->
        [before ++ [","] ++ part.words | others]

      is_list(before) and not alarm? and part.lists == [] and belongs?(part, names) ->
        and_so_on = if part.join == :and, do: ["and"], else: []
        [before ++ and_so_on ++ part.words | others]

      alarm? and is_map(before) and part.join == :mark and before.lists == [] and
          Alarm.only_when?(before.words, names) ->
        [before.words ++ part.words | others]

      alarm? ->
        [part.words | read]

      true ->
        [part | read]
    end
  end

  defp beside(part, [], _names), do: [if(:alarm in part.pieces, do: part.words, else: part)]

  defp belongs?(%{words: [first | _others] = words}, names),
    do: first in ["but", "except"] or Alarm.only_when?(words, names)

  # ---- The things

  @spec things([part()]) :: {:ok, [thing()]} | :error
  defp things(parts) do
    parts =
      for part <- parts,
          pieces = without_now(part),
          pieces != [],
          do: %{part | pieces: pieces}

    # "Good night, lamp on" is no order for the activity "Good Night".
    parts =
      if match?([_only_one], parts),
        do: parts,
        else: Enum.reject(parts, &match?(%{pieces: [{:alone, _name}]}, &1))

    things = Enum.map(parts, &thing/1)

    with false <- :error in things,
         things = with_place(things),
         # In "In the kids room. Turn on the heater.", the place has nothing in it. So the heater beside the person can be the wrong one.
         false <- Enum.any?(things, &match?(%{way: nil, what: nil}, &1)) do
      with_way(things)
    else
      _it_cannot_be_read -> :error
    end
  end

  # In each order in which people say these three.
  defp thing(%{pieces: pieces} = part) do
    with {:ok, place, pieces} <- place(pieces),
         {:ok, way, pieces} <- way(pieces),
         {:ok, what, many} <- what(pieces) do
      part
      |> Map.take([:join, :wish?, :at])
      |> Map.merge(%{way: way, what: what, many: many, place: place})
      |> with_what_plays()
    end
  end

  # "Play" and "Go on with the film" name nothing in the house, so they are for what plays there, or is paused, and no activity starts
  # with them. "Watch it" says too little. At the time of an alarm, something else can be paused.
  defp with_what_plays(%{at: :now, way: {keys, where}, what: what} = thing)
       when where in [:plays, :goes_on] and what in [nil, :it] and keys != [:power_on] do
    what = if where == :plays, do: :plays, else: :paused
    %{thing | way: {keys -- [:power_on], where}, what: what}
  end

  defp with_what_plays(thing), do: thing

  defp place(pieces) do
    {places, pieces} =
      pieces
      |> at_the_start()
      |> with_places(its_only_way?(pieces))
      |> Enum.split_with(&match?({:at, _place}, &1))

    case places do
      [] -> {:ok, nil, pieces}
      [{:at, place}] -> {:ok, place, pieces}
      _several -> :error
    end
  end

  # "Living room, heater on" and "Kitchen turn on the heater" have their place there. "Tom, heater on" has none.
  defp at_the_start([{:room, id, :sure} | pieces]), do: [{:at, id} | pieces]
  defp at_the_start(pieces), do: pieces

  # "Put the heater on the balcony" has only one "on", and it can be for somebody who carries the heater.
  defp its_only_way?(pieces) do
    match?([verb | _others] when verb in [:turn, :put], pieces) and
      Enum.count(pieces, &match?({:goes, _keys}, &1)) == 1
  end

  defp with_places([:in, {:room, id, _sure?} | pieces], way?),
    do: [{:at, id} | with_places(pieces, way?)]

  # "The barn heater", "the kids lamp" and "Anna's heater" are in that room. In "Turn on the heater, Tom", Tom is a person.
  defp with_places([{:room, id, _sure?}, thing | pieces], way?) when is_thing(thing),
    do: [{:at, id}, thing | with_places(pieces, way?)]

  defp with_places([place | pieces], way?) when place in [:here, :house],
    do: [{:at, place} | with_places(pieces, way?)]

  # In "the light on the stairs", the "on" is no way. So it can stand there only behind the thing. In "the lamp on and the heater on Tom",
  # Tom is a person.
  defp with_places([thing, {:goes, [:power_on]}, {:room, id, :sure} | pieces], false)
       when is_thing(thing),
       do: [thing, {:at, id} | with_places(pieces, false)]

  defp with_places([piece | pieces], way?), do: [piece | with_places(pieces, way?)]
  defp with_places([], _way?), do: []

  # "On the heater" is no order. So a word like "on" stands behind its thing, or behind a verb like "turn".
  defp way([:turn, {:goes, keys} | pieces]), do: {:ok, {keys, :first}, without_plays(pieces)}

  defp way([:turn | pieces]) do
    case List.pop_at(pieces, -1) do
      {{:goes, keys}, pieces} -> {:ok, {keys, :whole}, pieces}
      _no_way -> {:ok, :turn, pieces}
    end
  end

  # What somebody puts up or changes can be in their hands. "Up" and "down" have a key for each kind of thing, and "on" has only one.
  defp way([:put | pieces]) do
    if Enum.any?(pieces, &match?({:goes, [_key, _another | _keys]}, &1)),
      do: :error,
      else: way([:turn | pieces])
  end

  defp way([:set | pieces]) do
    case List.pop_at(pieces, -1) do
      {{:goes, [key]}, pieces} when key not in [:power_on, :power_off] ->
        {:ok, {[key], :whole}, pieces}

      _nobody_knows ->
        :error
    end
  end

  defp way([{:does, keys} | pieces]), do: {:ok, {keys, :first}, without_plays(pieces)}

  defp way([{plays, keys} | pieces]) when plays in [:plays, :goes_on],
    do: {:ok, {keys, plays}, pieces}

  defp way(pieces) do
    case List.pop_at(pieces, -1) do
      {{:goes, keys}, pieces} -> {:ok, {keys, :last}, pieces}
      _no_way -> {:ok, nil, pieces}
    end
  end

  # In "Turn on Watch TV", the "watch" belongs to the name.
  defp without_plays([{:plays, _keys} | pieces]), do: pieces
  defp without_plays(pieces), do: pieces

  defp what([]), do: {:ok, nil, nil}
  defp what([:one]), do: {:ok, :one, nil}
  defp what([:it | many]) when many in [[], [:all], [:both]], do: {:ok, :it, nil}
  defp what([many]) when many in [:all, :both], do: {:ok, :it, nil}

  defp what([many | pieces]) when many in [:all, :both] do
    with {:ok, what, _some} <- what(pieces), do: {:ok, what, many}
  end

  defp what([{alone_or_name, name}]) when alone_or_name in [:alone, :name],
    do: {:ok, {name, nil}, nil}

  defp what([{:name, name}, {:kind, kind, _plural?}]), do: {:ok, {name, kind}, nil}
  defp what([{:kind, kind, plural?}]), do: {:ok, {nil, kind}, if(plural?, do: :some)}
  defp what(_nobody_can_read_it), do: :error

  # "In the barn, turn on the heater" has its place in a part of its own, and so has "Turn on the heater, in the barn".
  defp with_place([%{what: nil, way: nil} = where, %{join: :mark, place: nil} = thing | more]),
    do: with_place([%{thing | place: where.place} | more])

  defp with_place([%{place: nil} = thing, %{join: :mark, what: nil, way: nil} = where | more]),
    do: with_place([%{thing | place: where.place} | more])

  defp with_place([%{place: here} = thing, %{place: there} = next | more])
       when here != nil and there != nil,
       do: [thing | with_place([the_same(next, thing) | more])]

  defp with_place([thing | more]), do: [thing | with_place(more)]
  defp with_place([]), do: []

  # "The heater in the barn and the one in the loft", or "the lights in the barn and the loft".
  defp the_same(%{what: :one} = next, %{what: {_, _} = what}), do: %{next | what: what}

  defp the_same(%{what: nil, way: nil} = next, %{what: {_, _} = what, many: many}),
    do: %{next | what: what, many: many}

  defp the_same(next, _thing), do: next

  # "Stop" or "off" alone can take back what stands before it. So a way with no thing has to be the only one in its sentence.
  defp with_way(things) do
    ways = Enum.filter(things, &is_tuple(&1.way))
    alone? = &(&1.what == nil and &1.place == nil)

    cond do
      Enum.any?(things, alone?) and (length(ways) != 1 or Enum.all?(things, alone?)) ->
        :error

      Enum.any?(things, &(&1.way == :turn)) and not match?([%{way: {_keys, :last}}], ways) ->
        :error

      # "I need the heater, lamp off" can be two sentences.
      match?([%{wish?: true, way: nil}, %{join: :mark}], things) ->
        :error

      match?([_only_one], ways) ->
        {:ok, for_each(things, hd(ways), alone?.(hd(ways)))}

      true ->
        {:ok, with_the_way_before(things, nil)}
    end
  end

  # "The lamp and the heater on" has one way for both. "The heater, turn on the lamp" has none for the heater, and neither has "Turn off
  # the lamp, I need the heater".
  defp for_each(things, %{way: {_keys, where} = way} = its_thing, alone?) do
    {before, [its_thing | behind]} = Enum.split_while(things, &(&1 != its_thing))
    before = if where == :last or alone?, do: Enum.map(before, &%{&1 | way: way}), else: before
    {behind, wishes} = Enum.split_while(behind, &(not &1.wish?))
    before ++ [its_thing | Enum.map(behind, &%{&1 | way: way})] ++ wishes
  end

  # In "Turn on the lamp and the heater, and turn off the TV", the heater has the way before it. In "Turn on the lamp, the heater and the
  # TV off", nobody knows.
  defp with_the_way_before([%{way: nil, wish?: false} = thing | things], {_keys, :first} = before) do
    next = Enum.find_value(things, & &1.way)
    way = if not match?({_keys, :last}, next), do: before
    [%{thing | way: way} | with_the_way_before(things, before)]
  end

  defp with_the_way_before([thing | things], _before),
    do: [thing | with_the_way_before(things, thing.way)]

  defp with_the_way_before([], _before), do: []

  # ---- The things that they mean

  @spec orders([Order.t() | thing()] | :asks, Names.t()) :: [Order.t()]
  defp orders(:asks, _names), do: []

  defp orders(sentence, names) do
    now = Enum.reject(sentence, &match?(%{at: at} when at != :now, &1))
    later = for %{at: :later} = thing <- sentence, do: thing

    for_things(now, names) ++
      for {:thing, keys, [_ | _] = ids} <- for_things(later, names), do: {:later, keys, ids}
  end

  defp for_things(sentence, names) do
    said = for %{place: place} when place != nil <- sentence, do: place

    Enum.flat_map(sentence, fn
      %{way: {keys, where}, what: what} = thing
      when is_tuple(what) or what in [:plays, :paused] ->
        case ids(thing, said, where, names) do
          [] -> []
          ids -> [{:thing, keys, ids} | to_watch(thing.way, ids)]
        end

      %{way: {keys, where}, what: :it} when where != :plays ->
        [{:thing, keys, :it}]

      %{} ->
        []

      order ->
        [order]
    end)
  end

  # "Watch the TV" says more than "Turn on the TV".
  defp to_watch({[:power_on], :plays}, ids), do: [{:watch, ids}]
  defp to_watch(_another_way, _ids), do: []

  # "Turn on the lamp. Turn it off." has both ways for one thing. Nobody knows which one counts.
  defp takes_back?([{:thing, keys, [_id | _others] = ids} | orders]) do
    Enum.any?(orders, fn
      {:thing, others, its_ids} ->
        opposite?(keys, others) and (its_ids == :it or Enum.any?(ids, &(&1 in its_ids)))

      _another_order ->
        false
    end) or takes_back?(orders)
  end

  defp takes_back?([_another_one | orders]), do: takes_back?(orders)
  defp takes_back?([]), do: false

  defp opposite?(keys, others) do
    (:power_on in keys and :power_off in others) or (:power_off in keys and :power_on in others)
  end

  # "Turn on the lamp and the heater in the barn" can mean the lamp of the barn too, or the one beside the person. So both have to be
  # the same.
  defp ids(%{what: what, many: many, place: place}, said, where, names) do
    places = if place, do: [place], else: [nil | said]

    found =
      for place <- places,
          things = Names.which(names, what, many, place),
          things =
            if(where in [:plays, :goes_on], do: Enum.filter(things, & &1.plays?), else: things),
          things != [],
          uniq: true,
          do: things |> Enum.flat_map(&[&1.id | &1.members]) |> Enum.uniq()

    if match?([_the_same], found), do: hd(found), else: []
  end
end
