defmodule Orac.Chat.OnlyWords do
  @moduledoc """
  Finds an answer of Claude that says something is done, although Claude has called nothing for it.

  The smaller Claude, which answers a voice, can say "Alarm set for seven" and make no call. After a real call, the app says the same. So
  the person hears no difference, and nothing wakes them. It is the same with a timer, and with a heater that they believe to be off.
  Everything else shows by itself, and at a page each change has a line of its own.

  Such an answer goes back to Claude once, before anybody hears it. That takes a second or two, so it is only for these few things. When
  only words come again, the person hears that Orac could not do it.

  Claude can also leave it open, eg "In the morning or in the evening?" or "I can't do that". Then nobody counts on anything, and the
  person hears it at once. But who wants more sleep right after a ring hears no question, and no answer at all. So there, nothing counts
  but a call, and in the end the app lets the alarm ring again itself.

  The words are English here, as those of the app are.
  """

  alias Orac.Alarms
  alias Orac.Chat.{AfterARing, Call, Order, Reply, Sentence, Turn}
  alias Orac.Chat.Order.{Alarm, Lengths}
  alias Orac.House.Room

  @its_tools ["alarm", "timer"]

  # Each of these patterns is for some words in small letters, with one space between them and with each number in digits.

  # "Tell me the time, and I'll set it" asks too. But "Alarm set for seven. Anything else?" leaves nothing open.
  @tell_me ~r/\b(?:tell|give|ask) me\b(?! if\b)/
  @asks_no_more ~r/\b(?:any|what|(?<!or )some)(?:thing)? (?:else|more)\b/

  # "I haven't set it" is what Claude itself knows. But "I can't find an alarm" needs a look first, and "I haven't forgotten it" is
  # something else.
  @not_found "(?:find|see|found|seen) (?:[^ ]+ ){0,3}(?:alarms?|timers?|reminders?|any|1|it|that)\\b"
  @can_not "(?:cant|cannot|can not|couldnt|could not|can only|unable|not able|not possible|impossible)\\b"
  @did_not "i (?:havent|didnt|wont|have not|did not|will not)(?! (?:forget|forgotten|miss|let)\\b)|i (?:dont|do not) know"
  @cannot ~r/\b(?:#{@can_not}|#{@did_not})(?! (?:to )?#{@not_found})/

  # Here it needs more than a "no", because "No problem" says that all is done, and so does "The heater is not on".
  @is_not "(?:isnt|arent|didnt|doesnt|havent|hasnt|(?:is|are|did|does|have|has) not)(?! (?:a problem|on|forget|forgotten)\\b)"
  @none "(?:theres|is|are|have|has|find|found|see) no(?! (?:problem|need|reason|doubt)\\b)|" <>
          "no (?:such|other|alarms?|timers?|reminders?)|none|" <>
          "nothing (?:is|was|has|rings?|runs?|changes|changed|to(?! worry\\b))"
  @nothing ~r/\b(?:(?:#{@can_not}|#{@did_not}) (?:to )?#{@not_found}|#{@is_not}|#{@none})\b/

  # "I can set one, if you like" and "I set alarms and timers" say nothing of one that is there. "As you can see, it is set" does.
  @can "(?:i|we|you|orac) (?:can|could|should|shall|may|might|would)(?! (?:confirm|hear|say|see|tell)\\b)"
  @if_you_like "if you(?:d| would)? (?:like|need|want)|let me know|just (?:ask|say|tell)"
  @offers ~r/\b(?:#{@can}|#{@if_you_like}|set (?:alarms|timers|reminders)$)\b/

  # "If you tell me the time, I'll set it" waits for the person.
  @waits ~r/\b(?:if|once|as soon as) you\b/
  @will ~r/^(?:then )?(?:ill|i will|well|we will|orac will)\b/

  @gone "stops?|stopped|cancell?ed|gone|paused|removed|deleted|(?:on|off)(?= (?:now|again|already)\\b|$)"
  @done ~r/\b(?:done|set|runs?|running|starts?|started|changed|moved|added|#{@gone})\b/
  @as_it_was ~r/\b(?:stays?|still|unchanged|as (?:it|they) (?:is|was|are|were))\b/

  # "The small one" has no number.
  @day_or_time "(?!1\\b)\\d+|(?:at|for|to|in) 1|1 (?:hour|minute|oclock)|half|quarter|noon|midday|midnight|hours?|minutes?|" <>
                 "seconds?|today|tonight|tomorrow|mornings?|afternoons?|evenings?|nights?|weekdays?|weekends?|" <>
                 "(?:mon|tues|wednes|thurs|fri|satur|sun)days?"
  @a_time ~r/\b(?:#{@day_or_time})\b/

  # Claude lets somebody sleep on, or believes that it does.
  @more_minutes "(?:more|extra|few) minutes|minutes (?:more|longer|extra)"
  @lets_sleep ~r/\b(?:sleep|snooz(?:e|ing)|doze|nap|lie in|(?:some|more|your|extra) rest|rest (?:a|up|well)|#{@more_minutes})\b/

  # The app says these itself after a call. So Claude never has a reason to. A bell rings too, and an alarm for smoke is another thing.
  @wake_you "(?:wake|remind) you"
  @wakes_you ~r/\b(?:i|ill|we|well|it|itll|orac)\b.* #{@wake_you}\b|\b#{@wake_you}\b.* (?:at|in|every|each|tomorrow)\b/
  @rings ~r/\b(?:it|alarms?|timers?|reminders?|will|to) rings?\b|\brings? again\b/
  @not_ours "(?<!smoke |fire |gas |heat |monoxide |burglar |security |car )"
  @a_ring ~r/\b(?:#{@not_ours}alarms?|timers?|reminders?)\b/

  # "Which ones are set?" has no word for it, and Claude mostly answers that with a call. "How long is left?" is about a timer too.
  @about_a_ring ~r/#{Regex.source(@a_ring)}|\b(?:wake|snooze)\b|\bhow (?:long|much)\b.* left\b/

  # "Make it six", "No, at half past six" or "On Friday too".
  @beside "1|no|yes|ok|okay|sorry|actually|make|set|change|move|it|that|and|or|the|an?|at|for|on|in|to|past|of|" <>
            "every|each|day|am|pm|oclock|rather|better|instead|too|also|as well|earlier|later|more|then|please|" <>
            "lets say|i said|i meant?"
  @only_a_time ~r/^(?=.*\b(?:#{@day_or_time})\b)(?:(?:#{@day_or_time}|#{@beside})(?: |$))+$/

  @goodbye "great|perfect|lovely|good|goodbye|bye|sleep well"
  @only_thanks ~r/^(?:(?:#{Enum.join(Reply.thanks(), "|")}|#{@goodbye})(?: |$))+$/

  # Only what has a subject of its own is another piece. "I can turn it off now, or set a timer" is one, and nothing is set.
  @subject "(?:i|we|you|your|it|its|the|this|that|there|they|no|nothing|none|one|just|only|orac)\\b"
  @between ~r/[,;:–—]?\s+(?:and|but|so)\s+(?=#{@subject})|[,;:–—]\s+(?=#{@subject})/iu

  @typedoc """
  - `:goes_out`: the person hears it.
  - `:goes_back`: Claude gets it back.
  - `:not_done`: Claude had it back already, and the person would still count on something that nobody has done.
  - `:ring_again`: the same for more sleep, right after a ring. The app can do that itself.
  - `:did_it_ring?`: that depends on whether an alarm has just rung beside the person (`rang?`), and nobody has looked yet.
  """
  @type what_now :: :goes_out | :goes_back | :not_done | :ring_again | :did_it_ring?

  # What a piece of an answer says. A `:small` one can mean anything, eg "OK".
  @typep says :: :asks | :cannot | :nothing | :tells | :small

  @doc """
  What becomes of Claude's last words (`text`), after all that it has called for this message by now (`called`).

  - What a person orders of an alarm or a timer needs a call that changes one. "Set a timer for ten minutes, and wake me at seven" needs
    two (`Orac.Chat.Order.left_out?/3`), and so do two times (`unset/1`). The Off of something hot needs one while that is still on.
  - When Claude says by itself that an alarm is set, that needs a call too, eg after "I have to get up at seven".
  - Some words can be true with no call, eg "Yes, for seven" after "Is my alarm set?". They go back too, and the second time they go out.
  """
  @spec what_now(Turn.t(), [Room.t()]) :: what_now()
  def what_now(%{person: {:page, _room_id}}, _rooms), do: :goes_out

  def what_now(%{rang?: nil} = turn, rooms) do
    case Enum.uniq(for rang? <- [true, false], do: what_now(%{turn | rang?: rang?}, rooms)) do
      [what_now] -> what_now
      _it_depends -> :did_it_ring?
    end
  end

  def what_now(turn, rooms) do
    pieces = pieces(turn.text)
    said = turn.said |> Sentence.without_name() |> in_words()

    if sleeps_on?(turn, said, pieces) do
      if turn.sent_back?, do: :ring_again, else: :goes_back
    else
      case {missing(turn, said, pieces, rooms), turn.sent_back?} do
        {nil, _sent_back?} -> :goes_out
        {_a_call, false} -> if at_once?(turn, pieces), do: :goes_out, else: :goes_back
        {:perhaps, true} -> :goes_out
        {:sure, true} -> if in_the_end?(turn, pieces, rooms), do: :goes_out, else: :not_done
      end
    end
  end

  # After a look at the alarms, Claude knows that there is none, or that there are two. And what the web says of a time, only the person
  # hears. So nobody should ask Claude for an alarm then.
  defp at_once?(turn, pieces) do
    says = says(pieces)
    searches? = Enum.any?(turn.called, &(&1.act == :search))

    ((looked?(turn) or searches?) and leaves_it_open?(pieces)) or
      says == [:asks] or
      (:cannot in says and :nothing not in says and :tells not in says)
  end

  # A person can say the same twice. Then "Your timer is running already" is true. Claude knows that from its first call, or from a look.
  # Who counts on an alarm that is not there sleeps on. So for an alarm with a time, the app looks for it too.
  defp in_the_end?(turn, pieces, rooms) do
    says? = fn pattern -> Enum.any?(pieces, fn {_says, words} -> words =~ pattern end) end
    as_it_was? = looked?(turn) and says?.(@as_it_was)
    already? = (looked?(turn) or knows_one?(turn.before)) and says?.(~r/\balready\b/)
    leaves_it_open?(pieces) or ((as_it_was? or already?) and there_before?(turn, rooms))
  end

  # Whether each time that has no alarm by now has one from before. When Claude has looked for this message, the list of the app says so.
  # With nothing done for an alarm, its calls in this conversation do. But beside a new one, the app itself says which others are still set.
  defp there_before?(turn, rooms) do
    alarms = Enum.filter(turn.called, &(&1.act == :alarm))

    there =
      cond do
        alarms == [] -> set_before(turn.before, rooms)
        Enum.all?(alarms, &Call.out_of_sight?/1) -> []
        true -> listed(turn)
      end

    Enum.all?(unset(turn), fn time -> Enum.any?(time, &(&1 in there)) end)
  end

  defp listed(turn) do
    for {_call, {:alarm, {:alarms, alarms, _notes}}} <- turn.heard ++ turn.did,
        alarm <- alarms,
        do: minute(alarm)
  end

  # What Claude has set since the conversation began, without what it has moved or cancelled again.
  defp set_before(messages, rooms) do
    calls =
      for %{role: "assistant", content: content} <- messages,
          %{"type" => "tool_use", "name" => "alarm"} = block <- content,
          do: Call.read(block, rooms)

    Enum.reduce(calls, [], &after_it/2)
  end

  defp after_it(%{act: :alarm, alarm: %{do: :set}} = call, there),
    do: Order.rings_at(call) ++ there

  defp after_it(%{act: :alarm, alarm: %{do: :change, old_time: old_time}} = call, there),
    do: Order.rings_at(call) ++ without(there, old_time)

  defp after_it(%{act: :alarm, alarm: %{do: :cancel, time: time}}, there),
    do: without(there, time)

  defp after_it(%{act: :alarm, alarm: %{do: :cancel_all}}, _there), do: []
  defp after_it(_another_call, there), do: there

  # With no time, eg in "Cancel my alarm", it can be each of them.
  defp without(_there, nil), do: []
  defp without(there, time), do: Enum.reject(there, &(&1 == minute(%{rings: time})))

  # "You have two alarms, at seven and at eight. Which one?" has to go out in the end, and so has "There is no timer."
  defp leaves_it_open?(pieces) do
    says = says(pieces)
    :asks in says or ((:cannot in says or :nothing in says) and :tells not in says)
  end

  defp says(pieces), do: Enum.uniq(for {says, _words} <- pieces, do: says)

  # ---- What Claude says

  # "There is no school tomorrow, but I will wake you at seven" has two pieces, and the first one says nothing of an alarm.
  @spec pieces(String.t()) :: [{says(), words :: String.t()}]
  defp pieces(text) do
    pieces =
      for [sentence] <- Regex.scan(~r/[^.!?…\n]+[.!?…]*/u, text),
          piece <- in_pieces(sentence),
          do: piece

    {before, behind} = Enum.split_while(pieces, &(not asks_when?(&1)))
    before ++ Enum.reject(behind, &waits_for_a_time?/1)
  end

  # Behind "What time do you need to get up?", an "I'll set an alarm for it" says nothing more.
  defp asks_when?({says, words}),
    do: says == :asks and words =~ ~r/\b(?:what time|when|how long)\b/

  defp waits_for_a_time?({says, words}),
    do: says != :asks and words =~ @will and not (words =~ @a_time or words =~ @wakes_you)

  defp in_pieces(sentence) do
    words = in_words(sentence)

    if (asks?(sentence) or words =~ @tell_me) and not (words =~ @asks_no_more),
      do: [{:asks, words}],
      else:
        for(
          piece <- String.split(sentence, @between),
          piece = in_words(piece),
          piece != "",
          do: {kind(piece, words), piece}
        )
  end

  defp kind(piece, sentence),
    do: if(sentence =~ @waits and piece =~ @will, do: :small, else: kind(piece))

  defp kind(words) do
    cond do
      words =~ @cannot -> :cannot
      words =~ @nothing -> :nothing
      words =~ @offers -> :small
      Enum.any?([@done, @as_it_was, @a_time, @wakes_you, @rings], &(words =~ &1)) -> :tells
      true -> :small
    end
  end

  # ---- More sleep

  # Right after a ring, eg "I need a little more sleep". Nobody can know all words for that. So when Claude has called nothing, its own
  # words count too, eg "Sleep well!" after "My head hurts".
  defp sleeps_on?(%{rang?: true, called: called} = turn, said, pieces) do
    not Turn.called_for?(turn, :snooze) and
      (wants_more_sleep?(turn) or
         (called == [] and Enum.any?(pieces, &lets_sleep?/1) and
            not about_something_else?(turn, said)))
  end

  defp sleeps_on?(_no_ring, _said, _pieces), do: false

  # Nobody knows here whether the ring came before the last words of this conversation. So with other words before it, "Ten more" is a
  # wish only when Claude takes it for one.
  defp wants_more_sleep?(%{place: :first, before: before, said: said} = turn) do
    first? = before == [] or just_before(turn) in [:a_call, :a_question]
    AfterARing.wish(said, if(first?, do: :first, else: :later)) == :snooze
  end

  defp wants_more_sleep?(turn), do: AfterARing.wish(turn.said, turn.place) == :snooze

  defp lets_sleep?({says, words}), do: says in [:tells, :small] and words =~ @lets_sleep

  defp about_something_else?(turn, said),
    do:
      AfterARing.no_ring?(turn.said) or Order.only_asks?(turn.said) or said =~ @only_thanks or
        ordered?(turn, said)

  # ---- What is missing

  # `:sure` is for a person who counts on a call that is not there. With `:perhaps`, the words can also be true.
  @spec missing(Turn.t(), said :: String.t(), [{says(), String.t()}], [Room.t()]) ::
          :sure | :perhaps | nil
  defp missing(turn, said, pieces, rooms) do
    tells = for {:tells, words} <- pieces, do: words
    # "The alarm stays as it is" needs no call.
    news = Enum.reject(tells, &(&1 =~ @as_it_was))
    it_rings? = Enum.any?(news, &(&1 =~ @wakes_you or &1 =~ @rings or &1 =~ @a_ring))

    cond do
      (ordered?(turn, said) and not Turn.changed_a_ring?(turn)) or
        Order.left_out?(turn.orders, turn.said, turn.called) or unset(turn) != [] or
          still_hot?(turn, rooms) ->
        :sure

      looked?(turn) ->
        if not called?(turn, [:alarm]) and Enum.any?(news, &an_alarm?/1), do: :perhaps

      asks?(turn.said) or Order.only_asks?(turn.said) ->
        if it_rings? or said =~ @about_a_ring, do: :perhaps

      Enum.any?(tells, &promises?/1) and not knows_one?(turn.before) ->
        :sure

      said =~ @only_thanks ->
        nil

      it_rings? or goes_on?(turn, said, news) ->
        :perhaps

      true ->
        nil
    end
  end

  @doc """
  The times at which something has to ring by the words of the person, and for which Claude has called nothing (`Orac.Chat.Order.unset/3`).

  Beside an alarm for somebody else, "I don't have to be up until nine" has one too. A time is not missing when the app has just said
  that one is still set for then.
  """
  @spec unset(Turn.t()) :: [Alarm.time()]
  def unset(turn) do
    until = AfterARing.sleeps_until(turn.said, turn.rang? == true)
    turn.said |> Order.unset(turn.called, until) |> Enum.reject(&still_set?(&1, turn))
  end

  # That one rings on the day of the new alarm, and in its room. When the sentence names a room, or two days, the person can mean another
  # one. "Seven" is the one that is nearer to the new alarm.
  defp still_set?(time, turn) do
    is_it? = fn {new, other} ->
      minute(other) == Enum.min_by(time, &abs(&1 - minute(new)))
    end

    beside = for {_call, {:alarm, result}} <- turn.heard ++ turn.did, do: Alarms.still_set(result)

    turn.said |> Sentence.words() |> Alarm.in_one_place_and_day?() and
      beside |> Enum.concat() |> Enum.any?(is_it?)
  end

  defp minute(%{rings: rings}), do: rings.hour * 60 + rings.minute

  # "Your alarm is set" is one, and "The alarm rang at midnight" belongs to a story.
  defp promises?(words) do
    words =~ @wakes_you or
      (words =~ @a_ring and Enum.any?([@done, @rings, ~r/\byour\b/], &(words =~ &1)))
  end

  # A timer rings at no time of the clock. So "I'll wake you at seven" can be wrong, also behind a call for one.
  defp an_alarm?(words) do
    (words =~ @wakes_you or words =~ ~r/\balarms?\b/) and
      words |> String.split() |> Alarm.says_a_time?()
  end

  defp asks?(text), do: text |> String.trim() |> String.ends_with?("?")

  # A look at the timers says nothing of an alarm.
  defp looked?(turn) do
    alarm? = Order.at_a_time?(turn.orders, turn.said)
    called?(turn, if(alarm?, do: [:alarm], else: [:alarm, :timer]))
  end

  defp called?(turn, acts), do: Enum.any?(turn.called, &(&1.act in acts))

  defp ordered?(turn, said) do
    Enum.any?(turn.orders, &Order.for_a_ring?/1) or begins_one?(turn, said) or
      goes_on_with_one?(turn, said)
  end

  # The strict reader knows no new timer, and it gives up at each word that it does not know. But "Remind me to buy milk" has no time, so
  # a line on the shopping list does it too.
  defp begins_one?(turn, said),
    do: Order.of_a_ring?(turn.said) and (turn.called == [] or said =~ @a_time)

  # "Make it six" has no word for an alarm, right after "Wake me at seven". Neither has "Yes, please", after "Shall I wake you at seven?".
  defp goes_on_with_one?(%{called: []} = turn, said) do
    case just_before(turn) do
      :a_question -> said =~ @only_a_time or Reply.read(turn.said, nil) == :yes
      :a_call -> said =~ @only_a_time
      _something_else -> false
    end
  end

  defp goes_on_with_one?(_turn, _said), do: false

  # Neither has "I have to leave at eight", and Claude can say "OK, eight it is."
  defp goes_on?(turn, said, news) do
    turn.called == [] and news != [] and just_before(turn) in [:a_call, :a_question] and
      (said =~ @a_time or Enum.any?(news, &(&1 =~ @done)))
  end

  # What a sentence can go on with that has no word for an alarm or a timer: the last call of Claude, when that was for one, or what
  # Claude has asked since, eg "At what time?" after "Wake me". It can also have said "You're welcome" since then.
  @spec just_before(Turn.t()) :: :a_call | :a_question | :something_else | nil
  defp just_before(%{before: messages, said_before: said}) do
    messages
    |> Enum.reverse()
    |> Enum.find_value(fn
      %{role: "assistant", content: content} ->
        words = for %{"type" => "text", "text" => text} <- content, into: "", do: text

        cond do
          its_tool?(content) ->
            :a_call

          tools(content) != [] ->
            :something_else

          not asks?(words) ->
            nil

          in_words(words) =~ @about_a_ring or Order.of_a_ring?(List.last(said) || "") ->
            :a_question

          true ->
            :something_else
        end

      _the_person_or_a_result ->
        nil
    end)
  end

  # Whether Claude has called for an alarm or a timer before. Then it can know what it says.
  defp knows_one?(messages), do: Enum.any?(messages, &its_tool?(&1.content))

  defp its_tool?(content), do: Enum.any?(tools(content), &(&1 in @its_tools))
  defp tools(content), do: for(%{"type" => "tool_use", "name" => name} <- content, do: name)

  # ---- What is still hot

  # Everybody sees a lamp. But a person who has left the house does not see the heater. Orac does nothing later by itself, so an Off for
  # later counts too.
  defp still_hot?(turn, rooms) do
    ids =
      for {kind, keys, ids} when kind in [:thing, :later] <- turn.orders,
          :power_off in keys,
          id <- ids,
          do: id

    Enum.any?(
      for(room <- rooms, device <- room.devices, device.id in ids, do: device),
      &(Call.gets_hot?(&1, rooms) and not &1.off? and not goes_off?(&1.id, turn.called))
    )
  end

  # A group takes it along. The Off of a room does not, because that is for what plays there.
  defp goes_off?(id, called) do
    Enum.any?(called, fn
      %{act: :press, device: %{id: its_id, members: members}} = call ->
        Call.way(call) == :off and id in [its_id | members]

      _another_call ->
        false
    end)
  end

  # "Good night" says nothing of a time.
  defp in_words(text) do
    text
    |> Sentence.words()
    |> Lengths.digits()
    |> Enum.join(" ")
    |> String.replace(~r/\bgood (?:night|morning|evening|afternoon)\b/, "good")
  end
end
