defmodule Orac.Chat.OnlyWords do
  @moduledoc """
  Finds an answer of Claude that says something is done, although Claude has called nothing for it.

  The smaller Claude, which answers a voice, can say "Alarm set for seven" and make no call. After a real call, the app says the same. So
  the person hears no difference, and nothing wakes them. It is the same with a timer, and with a heater that they believe to be off.
  Everything else shows by itself, and at a page each change has a line of its own.

  Such an answer goes back to Claude once, before anybody hears it. That takes a second or two, so it is only for these few things. When
  only words come again, the app looks itself which alarms or timers are set, and the person hears that. For a heater, they
  hear that Orac could not do that, or not all of it.

  Claude can also leave it open, eg "In the morning or in the evening?" or "I can't do that". Then nobody counts on anything, and the
  person hears it at once. But who wants more sleep right after a ring hears no question, and no answer at all. So there, nothing counts
  but a call, and in the end the app lets the alarm ring again itself.

  The words are English here, as those of the app are.
  """

  alias Orac.Alarms
  alias Orac.Chat.{AfterARing, Call, Order, Reply, Sentence, Turn}
  alias Orac.Chat.Order.{Alarm, Lengths, Words}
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

  # "I can set one, if you like" and "I set alarms and timers" say nothing of one that is there. "As you can see, it is set" does. And
  # through Siri, no timer can start here, so Claude says that Siri itself can set one.
  @who_can "(?:i|we|you|orac|siri(?: [^ ]+){0,3}?)"
  @can "#{@who_can} (?:can|could|should|shall|may|might|would)(?! (?:confirm|hear|say|see|tell)\\b)"
  @if_you_like "if you(?:d| would)? (?:like|need|want)|let me know|just (?:ask|say|tell)|ask siri"
  @offers ~r/\b(?:#{@can}|#{@if_you_like}|set (?:alarms|timers|reminders)$)\b/

  # "If you tell me the time, I'll set it" waits for the person.
  @waits ~r/\b(?:if|once|as soon as) you\b/
  @will ~r/^(?:then )?(?:ill|i will|well|we will|orac will)\b/

  @gone "stops?|stopped|cancell?ed|gone|paused|removed|deleted|(?:on|off)(?= (?:now|again|already)\\b|$)"
  @done ~r/\b(?:done|set|runs?|running|starts?|started|changed|moved|added|#{@gone})\b/
  @as_it_was ~r/\b(?:stays?|still|unchanged|as (?:it|they) (?:is|was|are|were))\b/
  @is_so ~r/\b(?:is|its|are|has|have|ive|already|still)\b/
  @is_off ~r/\b(?:off|done|(?:not|isnt|no longer) on)\b/
  @is_gone ~r/\b(?:#{@gone})\b/

  # "The small one" has no number.
  @clock "(?!1\\b)\\d+|(?:at|for|to|in) 1|1 (?:hour|minute|oclock)|half|quarter|noon|midday|midnight|hours?|minutes?|seconds?"
  @day_or_time "#{@clock}|today|tonight|tomorrow|mornings?|afternoons?|evenings?|nights?|weekdays?|weekends?|" <>
                 "(?:mon|tues|wednes|thurs|fri|satur|sun)days?"
  @a_time ~r/\b(?:#{@day_or_time})\b/

  # The app says that itself, once it is so. After "It won't ring again", nobody counts on a ring.
  @no_more "(?<!wont |not |never )"
  @one_more "#{@no_more}rings? again|next ring|snoozed"
  @rings_again ~r/\b(?:#{@one_more})\b/

  # The rice needs more minutes too, and a lamp goes off again. So these are about a ring only for somebody who counts on one.
  @more_minutes "(?:more|extra|few) minutes|minutes (?:more|longer|extra)|#{@no_more}go(?:es)? off again"
  @a_word "(?!(?:not|never|wont|cant|cannot|doesnt|isnt|on|off) )[^ ]+ "
  @comes_back "(?:it|itll|i|ill|alarms?|timers?) (?:(?:#{@a_word})?(?:go(?:es|ing)? off|(?:comes?|be|check|call) back)|(?:#{@a_word}){1,2}again)"
  @puts_off "snooz(?:e|es|ing)|postponed?|delayed|(?:put|pushed|moved) (?:it|that|(?:the|your) alarm) (?:off|back)"
  @calls_you "(?:ill|will) (?:(?:call|nudge|rouse|alert) you|get you up|let you know)"
  @it_rings "(?:it|alarms?|timers?|reminders?|will|to) rings?"
  @a_ring_to_come ~r/\b(?:#{@one_more}|#{@more_minutes}|#{@it_rings}|(?:itll|ill) ring|#{@comes_back}|#{@puts_off}|#{@calls_you})\b/
  @again ~r/\b(?:#{@one_more}|#{@more_minutes})\b/

  # "It rings in nine minutes" names a ring for everybody else too. But a doorbell rings on each phone, and a lamp goes off at ten.
  @it_will_ring ~r/\b(?:#{@it_rings}|(?:itll|ill) ring)\b/
  @in_or_at ~r/\b(?:in|at) (?:[^ ]+ )?(?:#{@clock})\b/

  # And for somebody who only wants to sleep on, a time is enough, eg "OK, nine minutes". What time it is now is something else.
  @later ~r/\b(?:#{@clock}|later|soon|shortly|in a (?:bit|while|moment|little))\b/
  @past_or_to "(?:\\d+|half|(?:a )?quarter)(?: minutes?)? (?:past|to) "
  @what_time_it_is "(?:#{@past_or_to})?(?:\\d+(?: \\d+)?|noon|midday|midnight)(?: oclock| now| in the [^ ]+)*"
  @now ~r/^(?:[^ ]+ )?(?:its|it is) (?:(?:only|just|already|now|still|about|nearly|almost) )*#{@what_time_it_is}$/
  @until ~r/\b(?:(?:until|till|before) .*(?:#{@clock})|for (?:[^ ]+ ){0,3}(?:minutes?|hours?))\b/
  @wont ~r/\b(?:wont|will not) (?!set\b)/
  @you_can_sleep ~r/\byou (?:can|could|may) (?:[^ ]+ )?(?:sleep|rest|stay|lie|doze|nap)\b/

  # Claude lets somebody sleep on, or believes that it does.
  @lets_sleep ~r/\b(?:sleep|snooz(?:e|ing)|doze|nap|lie in|(?:some|more|your|extra) rest|rest (?:a|up|well)|#{@more_minutes}|#{@one_more})\b/

  # The app says these itself after a call. So Claude never has a reason to. A bell rings too, and an alarm for smoke is another thing.
  @wake_you "(?:wake|remind) you"
  @wakes_you ~r/\b(?:i|ill|we|well|it|itll|orac)\b.* #{@wake_you}\b|\b#{@wake_you}\b.* (?:at|in|every|each|tomorrow)\b/
  @rings ~r/\b(?:#{@it_rings}|rings? again|next ring|snoozed)\b/
  @not_ours "(?<!smoke |fire |gas |heat |monoxide |burglar |security |car )"
  @a_ring ~r/\b(?:#{@not_ours}alarms?|timers?|reminders?)\b/

  # "Which ones are set?" has no word for it, and Claude mostly answers that with a call. "How long is left?" is about a timer too, and
  # "How much milk is left?" is not.
  @is_left "how (?:long|much(?= (?:longer|time|is|has|have|do|does|left)\\b))\\b.*(?<!\\bthe) left(?= (?:on|for|in)\\b|$)"
  @about_a_ring ~r/#{Regex.source(@a_ring)}|\b(?:wak(?:e|ing)|woken|snooze)\b|\b#{@is_left}/

  @kinds [
    alarm: ~r/\b(?:alarms?|wak(?:es?|ing)|woken|snooze)\b/,
    timer: ~r/\btimers?\b|^(?!.*\balarms?\b).*\bleft\b/
  ]

  # What only Claude can answer, although there is a word for an alarm or a timer in it. Each other question is for the list of the app, also
  # one that nobody has thought of here. After a look too many, a person only hears what is set. After a wrong "yes", they sleep on.
  @in_general [
    # "What time should I set my alarm for?" and "How long should the timer be?", and not "My alarm should be set, right?"
    "should (?:i|we|you|one|people|an?|alarms|timers)|how (?:long|loud) should|(?:i|we) should (?!have\\b|be\\b)",
    # "Can my alarm play music?", and not "Can you check my alarm?"
    "(?:can|could) (?:(?:i|we|you)(?: still)? (?:have(?! a look\\b)|set|do|use|change|play|wake|snooze|stop)|" <>
      "the|my|our|an?|there|alarms|timers)",
    # "How do I change my alarm?", "What do I say to stop the alarm?" and "How long do I set the timer for rice?"
    "how (?:do|does|can|to|loud)|how (?:[^ ]+ ){1,3}works|what do (?:i|we|you) (?!have\\b)|" <>
      "what does (?:[^ ]+ ){1,3}(?:do|mean|sound)|" <>
      "how long do(?:es)? (?:(?:[^ ]+ ){1,2}(?:set|ring)|(?:(?!timer\\b)[^ ]+ ){1,2}(?:take|need))",
    # "What is a timer?", "Is it bad to snooze?" and "Do I need an alarm tomorrow?"
    "what(?:s| is| are| was) (?:an?|the (?:difference|point))|best|better|bad for|" <>
      "is it (?:bad|good|ok|okay|healthy|normal|possible) to|do (?:alarms|timers|i need|we need)",
    # "Why do I wake up so early?" and "Who sings Wake Me Up?", and not "Why didn't you wake me?" and "Who set my alarm?"
    "why (?!.*\\b(?:me|us)\\b).*wak(?:e|ing)|who(?! (?:has )?set\\b)|people|invented|alarm clocks|(?:an?|first) (?:[^ ]+ )?alarm clock",
    # "What happens when the alarm rings?" and "Does my alarm ring on my phone?"
    "what (?:happens|sound|if)|rings? on (?:my|our|the) phone|louder|wake you"
  ]
  @only_claude ~r/\b(?:#{Enum.join(@in_general, "|")})\b/

  # "How does an alarm clock work?" is about none of this house, whatever Claude says of one.
  @of_this_house ~r/\b(?:i|we|you|me|us|my|our|the (?:alarm|timer)s?)\b/

  # "Is my alarm set, and should I take an umbrella?" asks two things.
  @next_question ~r/[.,;:!?…–—\n]+|\b(?:and|but|or)\b(?=\s+(?:#{Enum.join(Words.asks() ++ Words.asks_whether(), "|")})\b)/iu

  # What Claude says of one that is there, eg "Your alarm for seven is still on", "It rings at seven", "You already have one" or "Four
  # minutes left".
  @still "(?:(?:already|still|now|also|all|both) )*"
  @is_on "(?:is|are|was|were|has been|have been) #{@still}(?:set|on|off|running|cancell?ed|(?:at|for) \\d)"
  @is_set [
    "#{Regex.source(@a_ring)}(?:(?: [^ ]+){0,3}? (?:#{@is_on}|stays (?:on|set))| set)\\b",
    "\\b(?:(?:it|that|they|both|yours|\\d+) (?:is|are)|its|thats) #{@still}(?:set|on|running|(?:at|for) \\d)\\b",
    "\\b(?:alarms?|timers?|it) (?:will )?rings? (?:at|in) \\d",
    "\\b(?:you|we) #{@still}have (?:[^ ]+ ){0,3}?#{Regex.source(@a_ring)}",
    "\\b(?:there(?:s| is| are)|(?:you|we)(?:ve| #{@still}have)) #{@still}(?:got )?\\d+" <>
      "(?: (?:at|for|on|set|running|already|there)\\b|$)",
    "\\b\\d+ (?:seconds?|minutes?|hours?) left\\b",
    "\\bi(?:ve| have)? set (?:your|the|an?)\\b"
  ]
  @says_it ~r/#{Enum.join(@is_set, "|")}/

  # "Can you set alarms?" orders none.
  @can_it ~r/^(?:can|could|do) (?:i|we|you) [^ ]+ (?:alarms|timers|reminders)\b/

  # "Make it six", "No, at half past six" or "On Friday too".
  @beside "1|no|yes|ok|okay|sorry|actually|make|set|change|move|it|that|and|or|the|an?|at|for|on|in|to|past|of|" <>
            "every|each|day|am|pm|oclock|rather|better|instead|too|also|as well|earlier|later|more|then|please|" <>
            "lets say|i said|i meant?"
  @only_a_time ~r/^(?=.*\b(?:#{@day_or_time})\b)(?:(?:#{@day_or_time}|#{@beside})(?: |$))+$/

  # "Done." and "It's on again." name nothing, so they can be about the last alarm. "The lamp is off." can not.
  @names_nothing ~r/^(?:(?:#{Regex.source(@done)}|#{@beside}|its|is|ive|i have|all|now|again|back)(?: |$))+$/

  @goodbye "great|perfect|lovely|good|goodbye|bye|sleep well"
  @only_thanks ~r/^(?:(?:#{Enum.join(Reply.thanks(), "|")}|#{@goodbye})(?: |$))+$/

  # Only what has a subject of its own is another piece. "I can turn it off now, or set a timer" is one, and nothing is set.
  @subject "(?:i|we|you|your|it|its|the|this|that|there|they|no|nothing|none|one|just|only|orac)\\b"
  @between ~r/[,;:–—]?\s+(?:and|but|so)\s+(?=#{@subject})|[,;:–—]\s+(?=#{@subject})/iu

  @typedoc """
  - `:goes_out`: the person hears it.
  - `:goes_back`: Claude gets it back.
  - `{:looks, kinds}`: Claude had it back already, and the person would still count on an alarm or a timer that perhaps nobody has set. So
    the app looks itself what is set, and it says that. What Claude asks still goes out behind it (`questions/1`).
  - `:not_done`: the same for something hot that is still on. What Claude asks goes out here too.
  - `:ring_again`: the same for more sleep, right after a ring. The app can do that itself.
  - `:did_it_ring?`: that depends on whether an alarm has just rung beside the person (`rang?`), and nobody has looked yet.
  """
  @type what_now ::
          :goes_out
          | :goes_back
          | {:looks, [:alarm | :timer, ...]}
          | :not_done
          | :ring_again
          | :did_it_ring?

  # After one of these, Claude knows of no ring. For a sleepy person, that can be the right call all the same.
  @turns_all_off ~w(stop_all cancel_all)
  @turns_one_off ~w(stop pause cancel) ++ @turns_all_off

  # What a piece of an answer says. A `:small` one can mean anything, eg "OK". One that `:waits` goes with an "if you", eg "I'll set it".
  @typep says :: :asks | :cannot | :nothing | :tells | :waits | :small

  @doc """
  What becomes of Claude's last words (`text`), after all that it has called for this message by now (`called`).

  - What a person orders of an alarm or a timer needs a call that changes one. "Set a timer for ten minutes, and wake me at seven" needs
    two (`Orac.Chat.Order.left_out?/3`), and so do two times (`unset/1`). The Off of something hot needs one while that is still on.
  - When Claude says by itself that an alarm is set, that needs a call too, eg after "I have to get up at seven". When it says that one
    rings again, this message needs a call that lets one ring soon, or a look. A "Stop" is not enough.
  - Nobody knows all words for a ring, and who wants to sleep on counts on each of them. So for them, each time needs a call or a look too,
    eg "OK, nine minutes". And right after a call that has turned one off, nobody hears "It rings at seven" without one.
  - Some words can be true with no call, eg "Yes, for seven" after "Is my alarm set?". They go back too, and the second time the app looks
    itself. But what no list of the app can answer goes out then, eg "Yes, for any day" after "Can you set alarms?".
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
        {:a_ring, false} -> :goes_back
        {:a_ring, true} -> {:looks, kinds(turn, said, pieces, kind_to_come(turn))}
        {_missing, false} -> if at_once?(turn, pieces), do: :goes_out, else: :goes_back
        {missing, true} -> in_the_end(missing, turn, said, pieces, rooms)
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

  # Claude has called nothing this time either. A question goes out, and so does an "I can't do that". For all that it tells of an alarm or
  # a timer, only the app knows whether that is so. Who counts on an alarm that is not there sleeps on.
  defp in_the_end(missing, turn, said, pieces, rooms) do
    leaves_it_open? = :asks in says(pieces) or at_once?(turn, pieces)

    cond do
      missing == :hardly -> :goes_out
      still_hot?(turn, rooms) and (not leaves_it_open? or says_off?(pieces)) -> :not_done
      leaves_it_open? and not tells_of_a_ring?(turn, pieces) -> :goes_out
      true -> {:looks, kinds(turn, said, pieces, last_kind(turn.before))}
    end
  end

  # "The heater is off. Which room are you in?" does. "I can turn it off. Which one is it?" does not.
  defp says_off?(pieces) do
    Enum.any?(pieces, fn {says, words} ->
      says in [:tells, :waits, :small] and words =~ @is_off and not (words =~ @offers)
    end)
  end

  # "Your alarm is set. Do you want music, too?" does. After a look, Claude knows that. And behind "What does the roast weigh?", an "I'll
  # set the timer" waits for the answer. But when a time of the person still has no alarm, neither of the two counts.
  defp tells_of_a_ring?(turn, pieces) do
    all_set? = unset(turn) == []
    {before, behind} = Enum.split_while(pieces, fn {says, _words} -> says != :asks end)
    tells? = fn {says, words} -> says == :tells and of_a_ring?(words) end
    behind = if all_set?, do: Enum.filter(behind, &is_so?/1), else: behind

    not (all_set? and looked?(turn)) and Enum.any?(before ++ behind, tells?)
  end

  # "I'll wake you at seven" waits for no answer.
  defp is_so?({_says, words}),
    do: words =~ @is_so or (words =~ @wakes_you and words =~ @a_time)

  # "Set a timer for ten minutes, and wake me at seven" can need a look at both. When Claude has called for one of them, the app says itself
  # what came of that.
  defp kinds(turn, said, pieces, kind_before) do
    words = Enum.join([said | for({says, words} <- pieces, says != :asks, do: words)], " ")
    about = for {kind, its_words} <- @kinds, words =~ its_words, do: kind
    open = Enum.reject(about, &called?(turn, [&1]))

    cond do
      unset(turn) != [] -> Enum.uniq([:alarm | open])
      open != [] -> open
      about != [] -> about
      # A reminder can be either of the two.
      words =~ ~r/\bremind/ -> [:alarm, :timer]
      true -> [kind_before]
    end
  end

  # A timer that somebody has stopped is not the one that has to ring.
  defp kind_to_come(%{before: before}),
    do: if(last_call(before) in @turns_one_off, do: :alarm, else: last_kind(before))

  # "Done." has no word for either.
  defp last_kind(messages) do
    names =
      for %{content: content} <- messages, name <- tools(content), name in @its_tools, do: name

    if List.last(names) == "timer", do: :timer, else: :alarm
  end

  # "You have two alarms, at seven and at eight. Which one?" has to go out in the end, and so has "There is no timer."
  defp leaves_it_open?(pieces) do
    says = says(pieces)
    :asks in says or ((:cannot in says or :nothing in says) and :tells not in says)
  end

  defp says(pieces), do: Enum.uniq(for {says, _words} <- pieces, do: says)

  # ---- What Claude says

  @doc "What Claude asks in these words, or `\"\"`. What it tells beside that is not in it."
  @spec questions(String.t()) :: String.t()
  def questions(text) do
    asks =
      for sentence <- sentences(text), match?([{:asks, _}], in_pieces(sentence)), do: sentence

    Enum.map_join(asks, " ", &String.trim/1)
  end

  defp sentences(text), do: ~r/[^.!?…\n]+[.!?…]*/u |> Regex.scan(text) |> Enum.concat()

  # "There is no school tomorrow, but I will wake you at seven" has two pieces, and the first one says nothing of an alarm.
  @spec pieces(String.t()) :: [{says(), words :: String.t()}]
  defp pieces(text) do
    # What the title of a film says is no word of Claude.
    text = String.replace(text, ~r/(?<!\w)"[^"]*"|“[^”]*”/u, "")

    pieces = text |> sentences() |> Enum.flat_map(&in_pieces/1)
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
    do: if(sentence =~ @waits and piece =~ @will, do: :waits, else: kind(piece))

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

  defp lets_sleep?({says, words}),
    do: says in [:tells, :waits, :small] and words =~ @lets_sleep

  defp about_something_else?(turn, said),
    do:
      AfterARing.no_ring?(turn.said) or Order.only_asks?(turn.said) or said =~ @only_thanks or
        ordered?(turn, said)

  # ---- What is missing

  # With `:perhaps`, the person can count on a call that is not there. With `:a_ring`, they can count on a ring that does not come, whatever
  # Claude says or asks beside that. With `:hardly`, the words are mostly about something else, eg an alarm in a story, and only Claude can
  # give that answer.
  @spec missing(Turn.t(), said :: String.t(), [{says(), String.t()}], [Room.t()]) ::
          :perhaps | :a_ring | :hardly | nil
  defp missing(turn, said, pieces, rooms) do
    tells = for {:tells, words} <- pieces, do: words
    # "The alarm stays as it is" needs no call.
    news = Enum.reject(tells, &(&1 =~ @as_it_was))
    it_rings? = Enum.any?(news, &of_a_ring?/1)

    cond do
      still_hot?(turn, rooms) ->
        :perhaps

      counts_on_a_ring?(turn, pieces) ->
        :a_ring

      (ordered?(turn, said) and not Turn.changed_a_ring?(turn)) or
        Order.left_out?(turn.orders, turn.said, turn.called) or unset(turn) != [] ->
        :perhaps

      looked?(turn) ->
        if not called?(turn, [:alarm]) and Enum.any?(news, &an_alarm?/1), do: :perhaps

      asks?(turn.said) or Order.only_asks?(turn.said) ->
        about_one? = said =~ @about_a_ring

        cond do
          not (about_one? or it_rings?) -> nil
          asks_for_the_list?(turn.said) -> :perhaps
          about_one? and not (said =~ @of_this_house) -> :hardly
          Enum.any?(tells, &says_it?/1) -> :perhaps
          true -> :hardly
        end

      Enum.any?(tells, &of_an_unknown_one?(&1, last_call(turn.before))) ->
        :perhaps

      said =~ @only_thanks ->
        nil

      it_rings? ->
        if Enum.any?(news, &promises?/1), do: :perhaps, else: :hardly

      goes_on?(turn, said, news) ->
        of_the_last? = said =~ @a_time or Enum.all?(news, &(&1 =~ @names_nothing))
        if of_the_last?, do: :perhaps, else: :hardly

      true ->
        nil
    end
  end

  # ---- A ring to come

  # Whether these words let the person count on one, and this message has no call for it and no look.
  defp counts_on_a_ring?(turn, pieces) do
    last = last_call(turn.before)
    calls = calls_for_a_ring(turn)
    asks? = asks?(turn.said) or Order.only_asks?(turn.said)
    asks_else? = asks? and AfterARing.something_else?(turn.said)
    sleeps? = wants_more_sleep?(turn)

    words =
      for {says, words} <- pieces,
          can_be_one?(says, words),
          not still_there?(words, last),
          do: words

    cond do
      words == [] or asks_how_it_works?(turn.said) ->
        false

      Enum.any?(words, &(&1 =~ @rings_again or (sleeps? and not asks_else? and &1 =~ @again))) ->
        not lets_one_ring_soon?(turn, calls)

      calls != [] ->
        false

      sleeps? and not asks_else? and Enum.all?(turn.called, &(&1.act in [:alarm, :timer])) ->
        a_time? = not Enum.any?(pieces, &asks_for_one?/1)
        Enum.any?(words, &(rings_then?(&1) or (a_time? and later?(&1))))

      # Beside a question about the weather, "It rains again" and "nine degrees" are about that.
      true ->
        sleeps? and Enum.any?(words, &names_a_ring?/1)
    end
  end

  # "I can't do that", "Nothing is set" and "I can snooze it for you" let nobody count on one. "I won't wake you until seven" does, and so
  # does "If you fall asleep, I'll wake you in nine minutes".
  defp can_be_one?(:asks, _words), do: false
  defp can_be_one?(:waits, words), do: later?(words)
  defp can_be_one?(:nothing, words), do: words =~ @until

  defp can_be_one?(:cannot, words), do: words =~ @wont and words =~ @until
  defp can_be_one?(:small, words), do: not (words =~ @offers) or words =~ @you_can_sleep
  defp can_be_one?(:tells, _words), do: true

  defp rings_then?(words), do: words =~ @a_ring_to_come or names_a_ring?(words)

  defp names_a_ring?(words) do
    (words =~ @it_will_ring and words =~ @in_or_at) or
      (words =~ @a_ring and words =~ @a_ring_to_come) or
      (promises?(words) and not (words =~ @is_gone))
  end

  # Whether Claude cannot know of this one from its calls before, the last of which did this, eg "cancel".
  defp of_an_unknown_one?(words, nil), do: promises?(words)

  defp of_an_unknown_one?(words, last) when last in @turns_one_off,
    do: names_a_ring?(words) and not still_there?(words, last)

  defp of_an_unknown_one?(_words, _last), do: false

  # "Your alarm for nine is still set" can be right after a call for one, or for another one. After a "Cancel all alarms", it is not.
  defp still_there?(words, last) do
    last not in [nil | @turns_all_off] and promises?(words) and words =~ @as_it_was and
      not (words =~ @rings_again)
  end

  defp later?(words), do: words =~ @later and not (words =~ @now)

  # After "Shall I set an alarm for then?", a person knows that none is set.
  defp asks_for_one?({says, words}), do: says == :asks and words =~ @about_a_ring

  # The calls that went well, and after which Claude can know of one.
  defp calls_for_a_ring(turn) do
    failed = for {call, {_kind, {:error, _why}}} <- turn.heard ++ turn.did, do: call.id

    for %{act: act} = call when act in [:alarm, :timer] <- turn.called,
        call.id not in failed,
        to_string(Map.fetch!(call, act).do) not in @turns_one_off,
        do: call
  end

  # After a look, Claude can know that.
  defp lets_one_ring_soon?(turn, calls) do
    Enum.any?(calls, &match?(%{act: :alarm, alarm: %{do: :list}}, &1)) or
      Turn.called_for?(%{turn | called: calls}, :snooze)
  end

  # What the last call for an alarm or a timer in these messages has done, eg "cancel".
  defp last_call(messages) do
    does =
      for %{content: content} <- messages,
          %{"name" => name, "input" => %{"do" => it}} when name in @its_tools <- content,
          do: it

    List.last(does)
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

  defp of_a_ring?(words), do: words =~ @wakes_you or words =~ @rings or words =~ @a_ring

  # "Your alarm is set" is one, and "The alarm rang at midnight" belongs to a story.
  defp promises?(words) do
    words =~ @wakes_you or
      (words =~ @a_ring and Enum.any?([@done, @rings, ~r/\byour\b/], &(words =~ &1)))
  end

  # "Your alarm is at seven" does. "Set the timer for ten minutes" does not, and neither does "The alarm rings for a quarter of an hour".
  defp says_it?(words), do: words =~ @wakes_you or words =~ @says_it

  # A timer rings at no time of the clock. So "I'll wake you at seven" can be wrong, also behind a call for one.
  defp an_alarm?(words) do
    (words =~ @wakes_you or words =~ ~r/\balarms?\b/) and
      words |> String.split() |> Alarm.says_a_time?()
  end

  defp asks?(text), do: text |> String.trim() |> String.ends_with?("?")

  defp asks_for_the_list?(text), do: Enum.any?(about_a_ring(text), &(not (&1 =~ @only_claude)))

  # "How does the snooze work?" does. "Can you snooze it?" and "Is it OK to snooze?" are wishes.
  defp asks_how_it_works?(text) do
    Enum.any?(about_a_ring(text), &(&1 =~ @only_claude and &1 =~ ~r/\b(?:how|what|why|who)\b/))
  end

  # The parts of the words that have a word for an alarm or a timer, with no order in them.
  defp about_a_ring(text) do
    for part <- String.split(text, @next_question),
        words = part |> Order.without_orders() |> in_words(),
        words =~ @about_a_ring,
        do: words
  end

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
  defp begins_one?(turn, said) do
    Order.of_a_ring?(turn.said) and
      (said =~ @a_time or (turn.called == [] and not (said =~ @can_it)))
  end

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
