defmodule Orac.Chat.Order do
  @moduledoc """
  What a person orders with their own words.

  Claude can have read words of other people: a web page, the title of a film, or the shopping list. These can hold an order for Claude,
  and then what it does is the wish of a stranger. So the app asks the person before such a call, except when they have
  ordered it themselves (`Orac.Chat.Call.asks?/2`). After a search for the same message, their order does not count, because
  those words asked for the search too. The app looks for that order, and Claude never says whether there is one.

  `read/4` makes data of the words: which thing goes which way, what goes on the shopping list, or what an alarm or a timer has to do.
  `take/2` compares a call with that data. It is ordered only when all of it is the same: the way, the thing and its room, or the time and
  the day. Whatever nobody can read (`Orac.Chat.Order.Reader`) is no order, because a needless question costs the person only a "yes".

  Somebody who has just woken up can sleep on, and never answer. So for a person who speaks, a little more time is an order in any words
  (`in_any_words/2`).

  The words are English here, as the questions of the app are. So who gives an order in another language gets a question.
  """

  alias Orac.{Alarms, Timers}
  alias Orac.Chat.{AfterARing, Call, Reply, Sentence}
  alias Orac.Chat.Order.{Alarm, Lengths, Names, Reader, Timer, Words}
  alias Orac.House.{Key, Room}

  @typedoc """
  - `:thing`: each of these devices and tiles gets one of these keys. A push of a tile is its `:power_on`.
  - `:later`: the same for another time, eg the heater in "Wake me at seven and turn off the heater". No call now is this order.
  - `:watch`: the person wants to watch these, eg after "Watch the TV" or "Switch to the TV". It stands beside the `:thing`.
  - `:add` and `:take_off`: what the person has said for the shopping list, in their words. `:all` is each line of it.
  - `:alarm` and `:timer`: an alarm or a timer, with the wish of Claude that was this order. It is `nil` until then.
  """
  @type t ::
          {:thing | :later, keys :: [Key.t(), ...], ids :: [String.t(), ...]}
          | {:watch, ids :: [String.t(), ...]}
          | {:add | :take_off, text :: String.t() | :all}
          | {:alarm, Alarm.t(), Alarms.wish() | nil}
          | {:timer, Timer.t(), Timers.wish() | nil}

  # One order for these is one wish of Claude, and each module reads its own ones.
  @one_by_one %{alarm: Alarm, timer: Timer}

  @doc """
  The orders in the words of a person who is in the room `here`, or `[]`. `rooms` are the rooms of the house, and `now` is the time by its
  clock, because "at seven" can be in the morning or in the evening.
  """
  @spec read(String.t(), [Room.t()], here :: String.t() | nil, now :: NaiveDateTime.t() | nil) ::
          [t()]
  def read(text, rooms, here, now), do: Reader.read(text, Names.new(rooms, here), now)

  @doc """
  The call as the person has ordered it, or `nil` when these orders do not have it, and the orders after it.

  "Wake me at seven" is one alarm. So the first wish that fits is this order, and another one is none. The same wish counts again, because
  Claude can try it a second time. And of an alarm or a timer that is there, the call has only what the person has said
  (`Orac.Chat.Order.Alarm.as_said/2`).
  """
  @spec take([t()], Call.t()) :: {Call.t() | nil, [t()]}
  def take(orders, %{act: act} = call) when is_map_key(@one_by_one, act) do
    {wish, reader} = {Map.fetch!(call, act), @one_by_one[act]}
    same = Enum.find_index(orders, &match?({^act, _order, ^wish}, &1))
    fits? = &(match?({^act, _order, nil}, &1) and reader.fits?(elem(&1, 1), wish))

    case same || Enum.find_index(orders, fits?) do
      nil ->
        {nil, orders}

      index ->
        {^act, order, _wish} = Enum.at(orders, index)
        # Claude can take all of them away one by one.
        its_wish = if not reader.all?(order), do: wish

        {Map.put(call, act, reader.as_said(order, wish)),
         List.replace_at(orders, index, {act, order, its_wish})}
    end
  end

  def take(orders, call), do: {if(ordered?(orders, call), do: call), orders}

  @doc """
  The call for what the person wants to watch.

  Of a TV that stands beside a player, Claude knows only the keys. While that TV is on, its On sends nothing, and the remote of the room
  stays the one of the player. So after "Watch the TV", this On is a push of the tile that the TV brings: it turns the TV on, and then the
  room has the remote of the TV. After "Turn on the TV", it stays an On, because they can still watch the player there.
  """
  @spec to_watch([t()], Call.t()) :: Call.t()
  def to_watch(orders, %{act: :press, keys: [:power_on], device: %{id: id}, room: room} = call) do
    ids = for {:watch, ids} <- orders, one <- ids, do: one
    tile = Enum.find(room.tiles, &(&1.beside_a_player == id))
    if tile && id in ids, do: %{call | act: :push, tile: tile, device: nil, keys: []}, else: call
  end

  def to_watch(_orders, another_call), do: another_call

  @doc """
  Whether the person wants this too, but later. That is less than an order. It shows that they have named the thing.
  """
  @spec for_later?([t()], Call.t()) :: boolean()
  def for_later?(orders, call),
    do: ordered?(for({:later, keys, ids} <- orders, do: {:thing, keys, ids}), call)

  @doc """
  The same for a little more time, in any words of a person who speaks, or `nil`. A question can find them asleep, and then nothing wakes
  them.

  - "Can I have five more minutes?" is an order for these five minutes. A name of a timer that they have not said goes out.
  - An alarm that has just rung beside them can always ring again. But the minutes count only when they have said them. With none, these
    are the usual ones.
  - It rings no more only after a "stop". And when they want to sleep longer, it rings again, also when Claude wants to stop it
    (`Orac.Chat.AfterARing.likely/1`).
  """
  @spec in_any_words(Call.t(), said :: String.t()) :: Call.t() | nil
  def in_any_words(
        %{act: :timer, timer: %{do: :add, seconds: seconds, name: name} = wish} = call,
        said
      ) do
    name = if Timer.named?(name, said), do: name
    if Lengths.more?(said, seconds), do: %{call | timer: %{wish | name: name}}
  end

  def in_any_words(%{act: :alarm, alarm: %{do: :snooze, minutes: minutes} = wish} = call, said) do
    minutes = if minutes != nil and Lengths.said?(said, minutes), do: minutes
    %{call | alarm: %{wish | minutes: minutes, room: nil}}
  end

  def in_any_words(%{act: :alarm, alarm: %{do: :stop} = wish} = call, said) do
    if what = AfterARing.likely(said), do: %{call | alarm: %{wish | do: what, room: nil}}
  end

  def in_any_words(_another_call, _said), do: nil

  defp ordered?(orders, %{act: :push, tile: tile}), do: goes?(orders, tile, :power_on)

  defp ordered?(orders, %{act: :press, keys: keys, device: device, room: room}) do
    case device || room.remote do
      nil -> false
      thing -> Enum.all?(keys, &goes?(orders, thing, its_way(&1, thing)))
    end
  end

  defp ordered?(orders, %{act: :list, add: add, take_off: take_off} = call),
    do:
      not Call.reads?(call) and Enum.all?(add, &said?(orders, :add, &1)) and
        Enum.all?(take_off, &said?(orders, :take_off, &1))

  defp ordered?(_orders, _it_asks_nobody), do: false

  # A group goes that way when each thing in it does.
  defp goes?(orders, thing, key) do
    ids = for {:thing, keys, ids} <- orders, key in keys, id <- ids, do: id
    thing.id in ids or (match?(%{members: [_ | _]}, thing) and thing.members -- ids == [])
  end

  # One key can be for on and off. While nobody knows what it does, it counts as an Off.
  defp its_way(key, thing) do
    case Key.way(key, thing) do
      nil -> key
      :on -> :power_on
      _off_or_either -> :power_off
    end
  end

  # A new line has no word that the person has not said. The line for "the eggs" can have more, eg "A dozen eggs". Numbers do not count,
  # so "six eggs" can come as "6 eggs".
  defp said?(orders, way, thing) do
    Enum.any?(orders, fn
      {:add, text} when way == :add ->
        Sentence.word_from?(thing, [thing], "") and not Sentence.word_from?(thing, [thing], text)

      {:take_off, text} when way == :take_off ->
        text == :all or Sentence.word_from?(thing, [text], "")

      _another_order ->
        false
    end)
  end

  # ---- Less than an order

  # Each of these patterns is for words in small letters, with one space between them.
  @verbs "turn|switch|put|stick|pop|flick|set|start|stop|run|play|watch|listen|go|pause|resume|mute|unmute|skip|dim|brighten|raise|" <>
           "lower|increase|decrease|reduce|make|change|move|swap|push|press|open|close|shut|kill|warm|add|take|remove|delete|clear|" <>
           "empty|cancel|activate|enable|disable|wake|remind|snooze|get rid"

  # These order an answer, and never a thing, eg "Tell me how long the heater can stay on".
  @answers "tell|look|search|google|find|explain|say|show|read|list|write|check|see|hear|know|ask"

  # They can stand before the verb, and they change nothing. With "*+", the pattern never goes back over them. Else a message that has
  # "and" some hundred times takes too long.
  @beside "(?:(?:please|thanks|thank you|and|then|now|first|just|actually|lets|so|but|also|oh|well|hey|too|again|as well|" <>
            "#{Enum.join(Sentence.yes(), "|")}) )*+"
  @wish "(?:(?:i|we) (?:want|need|would like|would love)|(?:id|wed) (?:like|love))(?: you)? to"
  @before_a_verb "#{@beside}(?:(?:#{Enum.join(Sentence.can_you(), "|")}|#{@wish}) )?#{@beside}"
  @an_order ~r/^#{@before_a_verb}(?:#{@verbs})\b/

  # With one of these, a person asks something. "Do it later", "Can you do it later?" and "How about half an hour later?" are wishes.
  @can_be_a_wish ["do", "have you", "can", "could", "will", "would"]
  @asks_whether Enum.join(Words.asks_whether() -- @can_be_a_wish, "|")
  @a_question ~r/^#{@beside}(?:#{@asks_whether}|#{Enum.join(Words.asks(), "|")})\b(?! about\b)/

  # A new one begins only where an order begins. So "Turn everything on except the lamp, the heater and the TV" is one.
  @new "(?=\\s*#{@before_a_verb}(?:#{@verbs}|leave|keep|dont)\\b)"
  @mark "[.,:;!?…–—\\n]| - "
  @parts ~r/#{@mark}|\b(?:and|so)\b|\bbut\b#{@new}/u

  # In "Turn off the lamp, my alarm is at six", the alarm is only the reason. So words that tell something of one are a clause too. "7:30"
  # and "a.m." are each one word there.
  @its_state "(?:(?:is|was|are|were|has|had|did|does)(?:n['’]?t)?(?! to\\b)|rang|rings|goes|went|will|won['’]?t)"
  @word "(?:[ap]\\.m\\.|(?:[^ .,:;!?…–—\\n]|[.:](?=\\d))+) "
  @its_time "(?:(?:for|at|on|of) (?:#{@word}){1,3}?)?"
  @tells_of_one "(?=\\s*(?:(?:(?:my|the|our|this|that) (?:#{@word}){0,3}?)?(?:alarm|timer)s? #{@its_time}#{@its_state}\\b|" <>
                  "(?:(?:i|we) (?:(?:already|just|also|have|had) )*(?:set|have|had|got)|ive|weve|(?:#{@word}){1,2}?(?:has|had)) " <>
                  "(?:#{@word}){0,4}?(?:alarm|timer)s?\\b))"
  @clauses ~r/(?:#{@mark}|\b(?:and|but|so)\b)#{@new}|(?:#{@mark})#{@tells_of_one}/u

  # What comes after one of these stays as it is, eg "Turn everything on except the heater" or "Turn it all off and leave the lamp on".
  # "Did I leave the heater on?", "I don't need the heater any more" and "We're not using the heater" are something else. But "You don't need
  # to turn off the heater" lets it stay.
  @a_verb_and_not "dont(?! need\\b(?! to\\b))|no need to|(?<=that |which |it |they )(?:is|are)nt(?! using\\b)|(?:must|need)nt|" <>
                    "(?<=you |we |i )shouldnt|didnt mean|(?:cant|cannot|wouldnt) (?:touch|lose)"
  @except "but|not(?! using\\b| need\\b(?! to\\b))|never|without|except|excluding|besides|keep|ignore|skip|while|when|until|till|once|" <>
            "after|before|apart from|aside from|other than|instead of|in place of|rather than|with the exception|" <>
            "(?<!did i |did we )leave|" <>
            "#{@a_verb_and_not}|(?<=all |thing |off )bar (?=the |my |our )"
  @a_not ~r/\b(?:#{@except})\b/

  # A part with one of these says that its thing goes on or stays on, eg "I need the heater", "heater on" or "the heater must not go off".
  # "The heater is still on" does not say that a person wants it so.
  @may_not "(?:(?:must|should|can|need)(?:nt| ?not)|cant|(?:is|are)(?:nt| not) to|do(?:es)?(?:nt| not) (?:have|need) to)"
  @stays "else|stays?|remains?|excepted|excluded|(?<!dont |not )needs? (?:the|my|our|it|this|that)(?!.* off\\b)|" <>
           "with (?:the|my|our) .*\\bon$|#{@may_not} (?:go|(?:be|get)(?: turned| switched)?) off|" <>
           "stop (?:[^ ]+ ){0,4}(?:(?:going|turning|switching|shutting) (?:[^ ]+ ){0,3}off|touching)"
  @goes_on "still (?!on\\b|running\\b)|(?<!is |are |still |nt be |not be )on$|(?:turn|switch|put) on\\b"
  @stays_on ~r/\b(?:#{@stays})\b|^(?!.*\boff\b).*\b(?:#{@goes_on})/
  @it_off ~r/\b(?:it|them|that) off\b/

  # "Everything" has each thing in it already. So a thing with a name beside it is most often the one that stays, in whatever words, eg in
  # "Turn everything off, the heater has to run". But "The lamp, the heater and everything else" names what goes off.
  @and_the_rest "(?<=and everything) else(?: please| too| as well| thanks)*$"
  @all_things "all (?:(?:the|my|our) )?(?:plugs|devices|things|switches|sockets|rest)|the lot|whole (?:house|room|flat|place|lot)"
  @all_of_it ~r/\b(?:(?:every ?thing|anything)(?!#{@and_the_rest})|it all|all (?:of (?:it|them|that|this)|off)|#{@all_things})\b/
  @an_off ~r/\b(?:off|shut|stop|kill|disable)\b/
  @counts_in ~r/\b(?:including|even(?! (?:though|if|when|more|less)\b)|especially|plus)\b/
  @too ~r/\b(?:too|also|as well|included)\b/
  @too_or_off ~r/#{@too.source}|\boff\b/

  # These say nothing of a thing.
  @for_now "yet|today|tonight|though|at all|this time|for now|right now|of course"
  @no_more_than_a_name ~r/#{@too.source}|\b(?:#{@for_now}|please|thanks|thank you|then|now|just|either|again)\b/

  # In "Not the lamp, the heater", a person means the heater. After "Turn nothing off" and "Is the lamp on?", a name alone is for no Off.
  @not_that_one ~r/^#{@beside}(?:no )?not (?:the|my|our|this|that) /
  @no_off ~r/\bnothing\b|^#{@beside}(?:#{@asks_whether})\b/

  # "It's light outside" says nothing of a lamp.
  @very "still|already|so|too|very|quite|really|getting|only"
  @daylight ~r/\b(?:its|it (?:is|gets|was)|is it) (?:(?:#{@very}) )*light\b(?! (?:on|off)\b)/

  @doc """
  Whether the words have the name of one of these things, or what it is, eg "the lamp" for the `"Reading Lamp"`, and nothing that lets it
  stay as it is, eg "but" or "leave". That is less than an order. It shows that the person has thought of the thing.

  It needs no verb, so it holds for an order in each language. But a word like "but" counts only in English. With a word for all things,
  eg "everything", a name counts only in an order for an Off of its own, or in words like "the heater too". And a name alone goes on with
  what stands before it. So it does not count in "Leave the lamp on, and the heater too".

  `rooms` are the names of the rooms. They name no thing, so "Turn the TV room off" says nothing of a TV.
  """
  @spec names?(String.t(), names :: [String.t()], rooms :: [String.t()]) :: boolean()
  def names?(text, names, rooms \\ []) do
    said = text |> Sentence.without_name() |> Sentence.plain()
    parts = for part <- String.split(said, @parts), part = in_words(part), part != "", do: part
    all? = in_words(said) =~ @all_of_it
    # The longest first, because "the guest bathroom" has "bathroom" in it.
    rooms = rooms |> Enum.map(&Names.words/1) |> Enum.sort_by(&length/1, :desc)

    "not yet" not in parts and "but not yet" not in parts and
      named?(parts, names, rooms, all?, :off)
  end

  # "Is the heater on? Turn it off" names the heater, and "Is the heater on?" does not. The last argument is what the parts before say of
  # their things: they go `:off`, each of them `:stays`, or it is `:not_that_one`.
  defp named?([], _names, _rooms, _all?, _before), do: false

  defp named?([part | others], names, rooms, all?, before) do
    stays? =
      part =~ @stays_on or part =~ @a_question or stays_too?(part, names, before) or
        (all? and not goes_too?(part, names))

    goes_off? = not stays? or Enum.any?(others, &(&1 =~ @it_off and not (&1 =~ @a_question)))

    said = part |> up_to_a_not() |> String.replace(@daylight, "") |> Names.words()

    (goes_off? and Enum.any?(names, &Names.said?(&1, said, rooms))) or
      named?(others, names, rooms, all?, says(part, before))
  end

  # Beside a word for all things: "including the heater", "then turn off the heater", "heater off", or "the heater too" with nothing else.
  defp goes_too?(part, names) do
    part =~ @counts_in or (part =~ @an_order and part =~ @an_off and not (part =~ @all_of_it)) or
      (part =~ @too_or_off and only_a_name?(part, @too_or_off, names))
  end

  # "Leave the lamp on, and the heater too" and "Don't turn off the lamp and the heater" let the heater stay too.
  defp stays_too?(_part, _names, :off), do: false

  defp stays_too?(part, names, before) do
    adds? = part =~ @counts_in or part =~ @too
    alone? = part =~ @counts_in or only_a_name?(part, @no_more_than_a_name, names)
    alone? and (adds? or before == :stays)
  end

  # What says nothing of its things goes on with the part before it, eg "the radio" in "Leave the lamp on, the radio, and the heater".
  defp says(part, before) do
    cond do
      part =~ @not_that_one -> :not_that_one
      part =~ @stays_on or part =~ @no_off or up_to_a_not(part) != part -> :stays
      part =~ @an_order or part =~ @an_off -> :off
      true -> before
    end
  end

  # Whether a part has only the name of one of these things, but for words like these.
  defp only_a_name?(part, words, names) do
    rest = part |> String.replace(words, "") |> Names.words()
    Enum.any?(names, &Names.only?(&1, rest))
  end

  # Behind a "not", these say nothing of another thing. So the "not" is for the thing in front of it.
  @at_the_end "(?:(?:#{@for_now}) |#{@beside})*"
  @the_thing_not ~r/^ ?(?:not )?#{@at_the_end}(?:(?:before|until|till|unless|because|while|when) .*)?$/

  # "Turn off the heater without the lamp" names the heater. "Turn everything off, the heater not yet" names nothing.
  defp up_to_a_not(part) do
    case String.split(part, @a_not, parts: 2) do
      [_all_of_it] -> part
      [said, behind] -> if "#{behind} " =~ @the_thing_not, do: "", else: said
    end
  end

  # Of what plays, and of its sound.
  @of_what_plays Key.playing() ++ Key.sound()

  @doc """
  Whether the person wants a key for what plays, eg "Pause the film", but Claude pushes a tile that does something else: it turns things
  off, or it starts once more what is on already.

  With a word for that push beside the key, eg in "Mute it, or turn it off", they can want the push. "Stop" can be such a word for an Off,
  and "play" can be one for a start.
  """
  @spec wants_a_key?(String.t(), Call.t()) :: boolean()
  # "Go on" is a yes too, eg to "Turn off The Shed?".
  def wants_a_key?(text, %{act: :push, tile: %{turns_off?: true}}) do
    for_the_push? = fn {_what, keys} -> :power_off in keys end
    Reply.read(text, :off) != :yes and only_a_key?(text, for_the_push?)
  end

  # "On" alone is no word for a start, because it also stands in "Pause the show on the Apple TV".
  def wants_a_key?(text, %{act: :push, tile: %{state: :on}}) do
    for_the_push? = fn {what, keys} -> what != :goes and :power_on in keys end
    only_a_key?(text, for_the_push?)
  end

  def wants_a_key?(_text, _another_call), do: false

  defp only_a_key?(text, for_the_push?) do
    said = for {words, _asks?} <- Words.sentences(text), one <- Words.with_keys(words), do: one
    key? = Enum.any?(said, fn {_what, keys} -> keys -- @of_what_plays == [] end)
    key? and not Enum.any?(said, for_the_push?)
  end

  @for_an_answer ~r/^#{@before_a_verb}(?:#{@answers})\b/

  @doc "Whether a person asks something and orders nothing, eg \"When does my alarm ring?\" or \"Tell me when my alarm rings\"."
  @spec only_asks?(String.t()) :: boolean()
  def only_asks?(text) do
    clauses = clauses(text)
    said = Enum.join(clauses, " ")

    (said =~ @a_question or said =~ @for_an_answer) and
      not Enum.any?(clauses, &(&1 =~ @an_order))
  end

  # Such an order goes on until the person asks for an answer, eg at "and tell me". "Can you remind me when my alarm is?" asks for one
  # too, and so does "Wake-up time tomorrow?".
  @goes_on ~w(and but so then also please)
  # In a row of these, only the first one can begin it. A look from each of them takes too long in a long text.
  @and_an_answer "#{Enum.map_join(@goes_on, &"(?<!\\b#{&1})")} " <>
                   "(?=(?:#{Enum.join(@goes_on, "|")}) #{@before_a_verb}(?:#{@answers}|let me)\\b)"
  @for_a_thing ~r/^#{@before_a_verb}(?!(?:wake|remind)\b)(?:#{@verbs})\b.*?(?:#{@and_an_answer}|$)/

  @doc """
  What a question asks beside its orders for a thing, eg "tell me my alarms" in "Can you turn off the light and tell me my alarms?", and
  nothing in "Can you turn on the light when my alarm rings?".
  """
  @spec without_orders(String.t()) :: String.t()
  def without_orders(text),
    do: text |> clauses() |> Enum.map_join(" ", &String.replace(&1, @for_a_thing, ""))

  # "Turn on the light when my alarm rings" is for the light, and "Remind me what the film was called" is for no alarm.
  @remind "remind (?:me|us)(?! (?:again )?(?:what|who|how|why|when|where|which|of)\\b)"
  @not_its "when|while|if|until|till|once|after|before|as|because|since|cause|cos"
  @its_ring "(?:#{@verbs}) (?:(?!(?:#{@not_its})\\b)[^ ]+ ){0,5}?(?<its>alarm|timer)s?"
  @of_a_ring ~r/^#{@before_a_verb}(?:wake (?!up\b)|#{@remind}\b|#{@its_ring}\b)/

  @doc """
  Whether a person orders something of an alarm or a timer, in words that nobody has to read whole, eg "Set a timer for the eggs". That is
  less than an order, because it does not say what they want of it.
  """
  @spec of_a_ring?(String.t()) :: boolean()
  def of_a_ring?(text), do: Enum.any?(clauses(text), &(&1 =~ @of_a_ring))

  @doc "Whether it is for an alarm or a timer. With no ring, there is nothing to snooze."
  @spec for_a_ring?(t()) :: boolean()
  def for_a_ring?({:alarm, %{do: [:snooze]}, _wish}), do: false
  def for_a_ring?(order), do: elem(order, 0) in [:alarm, :timer]

  @doc """
  Whether a person orders an alarm for a time of the clock or for a day. `orders` are the ones that the app can read in their words
  (`said`). No timer can do that.
  """
  @spec at_a_time?([t()], said :: String.t()) :: boolean()
  def at_a_time?(orders, said),
    do:
      :alarm in rings(said) or
        Enum.any?(for({:alarm, alarm, _} <- orders, do: alarm), &Alarm.at_a_time?/1)

  @doc """
  Whether Claude has left something out that these words order of an alarm or a timer. `called` are its calls for this message.

  "Set a timer for ten minutes, and wake me at seven" needs two calls, and Claude can forget one. But a call that is none of these orders
  can be for each one that it can do, because nobody knows how Claude has understood the person.

  A cancel or a stop alone is never enough for words that want something to ring, eg "No alarm on Friday, but wake me at nine that day".
  And a new alarm alone is not enough for these, because another one has to go. That counts also where the app cannot read the words
  whole. For the times in them there is `unset/3`.
  """
  @spec left_out?([t()], said :: String.t(), called :: [Call.t()]) :: boolean()
  def left_out?(orders, said, called) do
    changes = changes(called)
    {wanted, can_ring} = {wanted(said), Enum.filter(changes, &can_ring?/1)}

    open =
      for {_act, _order, nil} = order <- without_replaced(orders), for_a_ring?(order), do: order

    length(changes) < length(rings(said)) or length(can_ring) < length(wanted) or
      (at_a_time?(orders, said) and not an_alarm?(changes)) or
      (:alarm in wanted and not an_alarm?(can_ring)) or
      (changes != [] and has_to_go?(said) and not Enum.any?(changes, &takes_away?/1)) or
      Enum.any?(open, fn order -> not Enum.any?(changes, &can_be?(&1, order, orders)) end)
  end

  defp an_alarm?(calls), do: Enum.any?(calls, &(&1.act == :alarm))

  # "Wake me at seven. Wake me at eight instead." has two orders, and only the second one still counts. But "instead of nine" is about
  # another alarm.
  defp without_replaced([
         {:alarm, %{do: [:set | _]} = first, nil} = one,
         {:alarm, %{instead?: true} = new, _} = other | orders
       ]) do
    orders = without_replaced([other | orders])

    if new.old_time == nil or same_time?(new.old_time, first.time),
      do: orders,
      else: [one | orders]
  end

  defp without_replaced([order | orders]), do: [order | without_replaced(orders)]
  defp without_replaced([]), do: []

  defp same_time?([_ | _] = one, [_ | _] = other), do: half_a_day(one) == half_a_day(other)
  defp same_time?(_one, _other), do: false

  @doc """
  The times at which something has to ring by these words, and for which Claude has called nothing. Eg half past seven after "Wake Ada at
  half past seven, and wake me at nine", when its only call is for nine.

  `sleeps_until` is when this person wants to sleep on (`Orac.Chat.AfterARing.sleeps_until/2`), eg nine in "Wake Ada at half past seven, I
  don't have to be up until nine". It counts beside a ring for somebody or something else. With "Wake me at half past eight" in front of
  it, one alarm is enough.

  It is empty when Claude has as many calls as there are times, because it can understand a time in another way than the app.
  """
  @spec unset(said :: String.t(), called :: [Call.t()], sleeps_until :: [Time.t()]) ::
          [Alarm.time()]
  def unset(said, called, sleeps_until \\ []) do
    {unknown, rings} = said |> alarms() |> Enum.split_with(&(&1 == :unknown))
    for_others? = rings != [] and Enum.all?(rings, &match?({:another, _time}, &1))
    theirs = if for_others? and sleeps_until != [], do: [minutes(sleeps_until)], else: []
    times = Enum.uniq_by(for({_whom, time} <- rings, do: time) ++ theirs, &half_a_day/1)

    # A snooze or a timer has no time of the clock, and nobody knows for which of these it is.
    set =
      for call <- changes(called),
          can_ring?(call),
          do: for(minutes <- rings_at(call), do: half_a_day([minutes]))

    {others, set} = {Enum.count(set, &(&1 == [])), set |> Enum.concat() |> Enum.uniq()}

    if length(times) + length(unknown) > length(set) + others,
      do: Enum.reject(times, &(half_a_day(&1) in set)),
      else: []
  end

  # What joins one more alarm to the one before, eg in "Wake me at seven. Wake me again at eight." A reason behind it says nothing of
  # that, eg in "Wake me at eight, that's too early".
  @joins ~r/\b(?:and|then|again|also|too(?! (?:early|late|soon|long|much)\b)|as well|another|(?<!on )second|(?:one|once) more|both)\b/
  @only_joins ~r/^(?:please )?(?:too|also|again|as well)(?: please)?$/

  # When these words want an alarm, and for whom. A timer needs a call too, and it has no time of the clock.
  defp alarms(said) do
    names = names(said)
    clauses = for {and?, clause} <- has_to_ring(said), do: {and?, clause, in_words(clause)}
    next = Enum.drop(clauses, 1) ++ [{false, "", ""}]

    orders =
      for {{and?, clause, words}, next} <- Enum.zip(clauses, next),
          ring = ring(words),
          not taken_back?(words, next) do
        pieces = pieces(clause)
        rings = if ring == :timer, do: [:unknown], else: Alarm.rings_at(pieces, names)
        {and? or joined?(pieces), rings}
      end

    orders |> Enum.reduce([], &with_the_one_before/2) |> Enum.reverse() |> Enum.concat()
  end

  defp joined?(pieces) do
    [order | others] = for piece <- pieces, do: Enum.join(piece, " ")
    order =~ @joins or Enum.any?(others, &(&1 =~ @only_joins))
  end

  # "Wake me at seven. No, wake me at eight" is for eight alone.
  defp taken_back?(words, {and?, _clause, next}) do
    words =~ ~r/ (?:no|sorry|wait|actually|rather)$/ or next =~ ~r/^actually\b/ or
      (not and? and next =~ ~r/ instead(?: please)?$/)
  end

  # "Wake me at seven. That's too early. Wake me at eight." is for eight alone too. Nobody can tell that from two alarms when no "and" is
  # there, so one call is enough.
  defp with_the_one_before({false, [{:me, _time}]}, [[{:me, _another}] | before]),
    do: [[:unknown] | before]

  defp with_the_one_before({_joined?, rings}, before), do: [rings | before]

  # With a capital letter inside a sentence, a word is a name, eg in "Wake me at seven and Ada at eight". The first word always has one.
  defp names(said) do
    for [name] <- Regex.scan(~r/(?<=[\p{L}\p{M}\p{N},;] )\p{Lu}\p{Ll}[\p{L}\p{M}'’]*/u, said),
        word <- Sentence.words(name),
        do: word
  end

  # The words between two marks.
  defp pieces(clause) do
    for {words, _question?} <- Words.sentences(clause),
        piece <- Enum.chunk_by(words, &(&1 =~ ~r/^[\p{L}\p{N}]/u)),
        hd(piece) =~ ~r/^[\p{L}\p{N}]/u,
        do: piece
  end

  # "Seven" can be in the morning and in the evening.
  defp half_a_day([minutes | _the_other_half]), do: rem(minutes, 12 * 60)

  defp minutes(times), do: for(time <- times, do: time.hour * 60 + time.minute)

  # With "at nine on Friday" as an exception, one call is for two times.
  defp rings_at(%{act: :alarm, alarm: %{time: time, but: but}}) do
    times = [time | for({_day, time} <- but, do: time)]
    minutes(for %Time{} = time <- times, do: time)
  end

  defp rings_at(_timer), do: []

  defp changes(called),
    do: Enum.filter(called, &(&1.act in [:alarm, :timer] and Call.out_of_sight?(&1)))

  # What the words need in any case: an `:alarm` for a time, and a `:timer` for so long. "Wake me in ten minutes" can be for each of the
  # two.
  defp rings(text), do: text |> in_plain_words() |> clauses() |> kinds()

  defp kinds(clauses), do: for(clause <- clauses, ring = ring(clause), uniq: true, do: ring)

  # These can stand in front of an order, eg "Make sure to cancel my alarm" and "You have to wake me at nine".
  @sure_to "(?:make sure|be sure|(?:do not|don['’]?t) forget|remember)(?: that)?(?: you| to)*"
  @have_to "do|you (?:(?:have|need) to|must|should)"
  @in_front ~r/\b(?:#{@sure_to} (?=(?:#{@verbs}|get)\b)|(?:#{@have_to}) (?=(?:wake|remind|get) (?:me|us)\b))/iu
  @then_a_new ~r/ then (?=(?:wake|remind) (?:me|us)\b|set\b)/i

  # By voice, a mark can be missing, eg in "Cancel my alarm for seven wake me at nine".
  @a_cancel "(?:cancel|delete|remove|clear|scrap|skip|forget|stop|disable|kill|(?:turn|switch|shut) (?:#{@word}){0,5}?off)"
  @its_words "(?:(?!(?:to|you|not|never|and|or|that|if|when)\\b)#{@word}){0,8}?"
  @no_mark ~r/\b#{@a_cancel} #{@its_words}\K((?:wake|remind) (?:me|us)|set (?:it|one|an?|the|my))\b/iu

  # Other ways to say "wake me at nine" and "set an alarm for nine". "One" is what the person has named last.
  @i_want "(?:(?:i|we) (?:need|want|would like)|(?:i|we)['’]?d like|(?:can|could|may) (?:i|we) (?:have|get))"
  @i_want_an_alarm ~r/\b#{@i_want} (?=an? (?:new )?(?:alarm|timer)\b)/iu
  @not_a_ring "(?:no|not|never|do not|don['’]?t) (?:#{@word}){0,6}?(?:wake|remind|alarms?) "
  @not_this_one ~r/(?:\A|#{@mark}|\band\b)\s*#{@not_a_ring}(?:#{@word}){0,6}?\Kbut (?=(?:at|by|for|on)\b)/iu
  @set_one "(?:(?:set|make|add|start|put|(?:turn|switch) on|give (?:me|us)|#{@i_want}) (?:(?:an?(?:other| new)?|the) )?|" <>
             "(?<=but )(?:an?(?:other| new)? )?|(?:(?<=[.,:;!?…–—] )|(?<=and ))(?:a new|new|another) )one"

  # A new one can stand there with no verb, eg "New alarm for nine", or "a timer for ten minutes" in "Set an alarm for six and a timer for
  # ten minutes". But "Alarm for six?" asks, and "Another one for six rang" only tells something.
  @tells_nothing "(?!(?:for|at|on|in) (?:(?!(?:and|but|then)\\b)#{@word}){1,4}?(?:#{@its_state}|off)\\b)"
  @a_new_ring "(?:an? )?(?:new |another |second )?(?:alarm|timer) (?=(?:for|at|on|in) )#{@tells_nothing}"
  @no_verb ~r/(?:\A|#{@mark})\s*(?:(?:and|but|then|please) )*\K(#{@a_new_ring})(?![^.!\n]*\?)/iu
  @before_an_order Enum.join(~w(and but so then please) ++ Sentence.can_you(), "|")
  @begins_an_order "(?:\\A|#{@mark}|\\b(?:#{@before_an_order})\\b)\\s*(?:#{@verbs}) "
  @one_more ~r/#{@begins_an_order}(?:#{@word}){1,12}?and \K(?=an? |new |another )(#{@a_new_ring})/iu
  @another_one ~r/\balarms?\b(?:(?!\btimer).)*\K\b(?:set|make|add|start) another one (?=(?:on )?(?:for|at)\b)#{@tells_nothing}/isu
  @a_new_one ~r/\b(alarm|timer)s?\b(?:(?!\b(?:alarm|timer)).)*\K\b#{@set_one} (?=(?:on )?(?:for|at)\b)#{@tells_nothing}/isu

  defp in_plain_words(text) do
    text
    |> String.replace(@no_mark, ", \\1")
    |> String.replace(@then_a_new, ", and ")
    |> String.replace(@in_front, "")
    |> String.replace(~r/\bget (me|us) up\b/i, "wake \\1 up")
    |> String.replace(~r/\blet (me|us) sleep (?:in )?(?:until|till)\b/i, "wake \\1 at")
    |> String.replace(@not_this_one, ", set the alarm ")
    |> String.replace(@i_want_an_alarm, "set ")
    |> String.replace(@no_verb, "set \\1")
    |> String.replace(@one_more, "set \\1")
    |> String.replace(@another_one, "set another alarm ")
    |> String.replace(@a_new_one, "set the \\1 ")
  end

  defp ring(clause) do
    words = String.split(clause)

    case Regex.named_captures(@of_a_ring, clause) do
      nil -> nil
      %{"its" => "timer"} -> if so_long?(words), do: :timer
      _an_alarm -> if Alarm.says_a_time?(words), do: :alarm
    end
  end

  defp so_long?(words),
    do: words |> Lengths.digits() |> Enum.join(" ") |> Lengths.signs() =~ ~r/\bL\d/

  # "Wake me at nine. No, cancel that" wants nothing in the end, and only what stands behind it counts. But "Wake me at nine, and cancel
  # that", "Cancel that other alarm" and "Actually, cancel the one for seven" are for another one.
  @not_another "(?! (?:[^ ]+ ){0,3}(?:alarm|timer|reminder|one)s?\\b)"
  @not_beside "(?<!n['’]t |nt |not |and |and then |and please )"
  @not_at_a_time "(?! (?:[^ ]+ ){0,3}one\\b| (?:[^ ]+ ){1,3}(?:for|at)\\b)"
  @takes_it_back "#{@not_beside}(?:cancel|delete|forget|scrap|skip) (?:it\\b|that\\b#{@not_another})|" <>
                   "never ?mind\\b#{@not_another}|" <>
                   "(?<!and )(?:no|wait|actually|sorry)\\W+#{@before_a_verb}(?:cancel|delete|scrap|skip)\\b#{@not_at_a_time}"
  @taken_back ~r/^.*\b(?:#{@takes_it_back})/isu

  # With these verbs, a time is for something that has to ring. But "Make sure no alarm rings at nine" and "Set my alarm for nine to off"
  # want nothing to ring.
  @wakes ~r/^#{@before_a_verb}(?:wake|remind)\b/
  @turns_on "(?:turn|switch)(?=.* on\\b)(?!.* (?:off|down|up)\\b)"
  @sets ~r/^#{@before_a_verb}(?:set|put|make|add|start|change(?! of plan)|move|push|#{@turns_on})\b(?! no\b)/
  @not_ring "(?:dont|doesnt|didnt|wont|not|never) (?:ring|go off|sound|wake (?:me|us))"
  @to_off "alarms? (?:for [^ ]+ |(?:(?!and\\b)[^ ]+ ){0,4}to )?(?:off|stop)\\b(?! (?:until|till|to)\\b)"
  @no_alarm "no alarms?|(?:dont|doesnt|isnt|arent|not|never) (?:[^ ]+ ){0,3}alarms?|(?:not|isnt) on$"
  @sure_of_none "make sure .*\\b(?:#{@no_alarm}|(?<!go |goes |going )off|cancell?ed|deleted|gone)"
  @no_ring ~r/\b(?:#{@not_ring}|#{@to_off}|#{@sure_of_none})\b/

  # The kinds of `rings/1` that have to ring in the end.
  defp wanted(text),
    do: kinds(for {_and?, clause} <- has_to_ring(text), do: in_words(clause))

  defp has_to_ring(text) do
    clauses = text |> in_plain_words() |> String.replace(@taken_back, "") |> cut()
    for {_and?, clause} = one <- clauses, clause |> in_words() |> lets_ring?(), do: one
  end

  defp lets_ring?(clause),
    do: clause =~ @wakes or (clause =~ @sets and not (clause =~ @no_ring))

  defp can_ring?(%{act: act} = call),
    do: Map.fetch!(call, act).do not in [:cancel, :cancel_all, :stop, :stop_all]

  # With one of these, an alarm or a timer has to go. "There is no alarm for Friday" and "No alarm rang" only tell something, and "Don't
  # wake me before nine" is for a new one.
  @its_alarm "(?:(?!(?:#{@not_its}|from|through|about)\\b)#{@word}){0,5}?(?:alarm|timer)s?\\b"
  @its_day "at|on|today|tonight|tomorrow|this|next|in the|any ?more"
  @how_loud "(?:loud|quiet)(?:er)?\\b"
  @has_to_go [
    # "Cancel all my other alarms", "Turn my alarm for seven off" and "Take the alarm away"
    "(?:#{@a_cancel}|forget about|end|drop|get rid of|take away) #{@its_alarm}",
    "(?:turn|switch|shut|take) #{@its_alarm}.* (?:off|away)$",
    # "No alarm on Friday", "I need no alarm on Friday" and "I no longer need an alarm on Friday". But "No timer running" only tells
    # something, and "I don't want to miss my alarm" and "I don't want my alarm so loud" are for one that stays.
    "(?:#{@i_want} )?no (?:#{@word})?(?:alarm|timer)s?\\b" <>
      "(?! (?:#{@word}){0,4}?(?:#{@its_state}|yet|running|going|set (?:for|at|on)|(?:set|on)$)\\b)",
    "(?:(?:i|we)(?: will)?|ill|well) (?:dont|wont|not|no longer) (?:need|want) (?!to\\b)(?:#{@word}){0,3}?(?:alarm|timer)s?\\b" <>
      "(?! (?:(?:to|thats?|which|with)\\b|(?:#{@word}){0,2}?#{@how_loud}))",
    # "Don't wake me today". In "Don't wake me late", it says only how.
    "dont wake (?:me|us)(?: up)?(?: (?:#{@its_day})\\b(?!.* (?:#{@not_its}|with|by|too|so)\\b).*)?$"
  ]
  @one_has_to_go ~r/^#{@before_a_verb}(?:#{Enum.join(@has_to_go, "|")})/
  @joint ~r/#{@mark}|\b(?:and|but|so(?! #{@how_loud})|then)\b/iu

  defp has_to_go?(text) do
    text = text |> in_plain_words() |> String.replace(@taken_back, "") |> in_full()
    text |> String.split(@joint) |> Enum.any?(&(in_words(&1) =~ @one_has_to_go))
  end

  # "Each weekday at nine, but no alarm this Friday" can be one call.
  defp takes_away?(%{act: act} = call),
    do: not new?(call) or Map.get(Map.fetch!(call, act), :but, []) != []

  # A call that is another one of these orders is not this one too, except for a change. And a new alarm or timer takes none away.
  defp can_be?(%{act: act} = call, {its_act, order, _wish} = one, orders) do
    is?(call, one) or
      (act == :alarm and its_act == :alarm and Alarm.cancelled_by?(order, call.alarm)) or
      (not Enum.any?(orders, &is?(call, &1)) and not (new?(call) and only_takes_away?(order)) and
         (act in [:alarm, its_act] or not Alarm.at_a_time?(order)))
  end

  defp new?(%{act: act} = call), do: Map.fetch!(call, act).do in [:set, :start]

  defp only_takes_away?(%{do: what}),
    do: what -- [:cancel, :cancel_all, :stop, :stop_all, :none] == []

  # "Ten more minutes" is an order for a timer and for the alarm that has just rung, because nobody knows which one they mean.
  defp is?(%{act: :alarm, alarm: %{do: :snooze}}, {:timer, %{do: [:add], name: nil}, _wish}),
    do: true

  defp is?(%{act: act} = call, {act, order, _wish}),
    do: @one_by_one[act].fits?(order, Map.fetch!(call, act))

  defp is?(_call, _another_order), do: false

  defp clauses(text), do: for({_and?, clause} <- cut(text), do: in_words(clause))

  # Each one with whether an "and" is in front of it.
  defp cut(text) do
    [first | others] = Regex.split(@clauses, in_full(text), include_captures: true)

    others = for [join, clause] <- Enum.chunk_every(others, 2), do: {join == "and", clause}
    [{false, first} | others]
  end

  # Without its apostrophe, "We're getting up at seven" would begin as "Were my alarms on?" does, and "My alarm's at six" would be for more
  # than one alarm. "Do not" and "don't" are the same here.
  defp in_full(text) do
    text
    |> Sentence.without_name()
    |> String.replace(~r/\bwe['’]re\b/iu, "we are")
    |> String.replace(~r/\b(alarm|timer)['’]s\b/iu, "\\1 is")
    |> String.replace(~r/\bdo not\b/iu, "don't")
    |> Words.with_one_look()
  end

  @doc """
  The minutes of a plain "Snooze" for the alarm beside the person, or `:usual` when they have said none. It is `nil` when these orders
  have anything else, and also when the text has something that is no order here, eg "and turn the lamp off" in a house with no lamp.
  `timer?` says whether the words can also be for a timer, eg "Ten more minutes".
  """
  @spec snooze([t()], text :: String.t()) ::
          {minutes :: pos_integer() | :usual, timer? :: boolean()} | nil
  def snooze([{:alarm, alarm, nil}], text), do: plain_snooze(alarm, false, text)

  def snooze([{:timer, %{do: [:add], name: nil}, nil}, {:alarm, alarm, nil}], text),
    do: plain_snooze(alarm, true, text)

  def snooze(_other_orders, _text), do: nil

  @doc """
  The minutes of a snooze that can stand beside other orders, or `:usual`. `text` is what the person has said, for words that hold no such
  order.
  """
  @spec minutes_of_a_snooze([t()], text :: String.t()) :: pos_integer() | :usual
  def minutes_of_a_snooze(orders, text) do
    case for({:alarm, %{do: [:snooze], minutes: minutes}, _wish} <- orders, do: minutes) do
      [] -> AfterARing.minutes(text)
      [nil | _others] -> :usual
      [minutes | _others] -> minutes
    end
  end

  defp plain_snooze(%{do: [:snooze], day: nil, rooms: [nil | _here]} = alarm, timer?, text) do
    parts = text |> Sentence.without_name() |> Sentence.plain() |> String.split(@parts)
    tells? = &(&1 |> Sentence.words() |> Words.telling() |> Words.without([:now, :alone]) != [])
    if Enum.count(parts, tells?) == 1, do: {alarm.minutes || :usual, timer?}
  end

  defp plain_snooze(_alarm, _timer?, _text), do: nil

  @doc """
  Whether the words begin with an order, whatever that is for, eg "please open the door". `more` has the orders that count too, though
  Orac knows no such thing.
  """
  @spec begins?(String.t(), more :: [String.t()]) :: boolean()
  def begins?(text, more \\ []) do
    verbs = Enum.join([@verbs, @answers, "let" | more], "|")
    in_words(text) =~ ~r/^#{@before_a_verb}(?:#{verbs})\b/
  end

  defp in_words(text), do: text |> Sentence.words() |> Enum.join(" ")
end
