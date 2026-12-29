defmodule Orac.Chat.AfterARing do
  @moduledoc """
  Reads what somebody wants who has just heard an alarm: to sleep a little longer, to hear it no more, or something else.

  A plain wish for more sleep, eg "Snooze", goes to the alarm before Claude hears of it. Else the app goes by these words
  where Claude does nothing for them. A person who sleeps on hears no answer, and then nothing wakes them. So one ring too
  many is better than one too few. But "Will it rain later?" and "Turn on the lamp for ten minutes" are about something else,
  and after a right answer nobody wants to hear of an alarm.

  It takes a message in parts, eg "Lamp off" and "five more minutes", and each part says one thing. A word that is not known here, eg
  "lamp", says that its part is about something else.

  The words are English here, as those of the app are.
  """

  import Orac.Chat.Sentence, only: [in_one_form: 1, without_name: 1, words: 1, yes: 0]

  alias Orac.Alarms
  alias Orac.Chat.Order.{Alarm, Lengths, Words}
  alias Orac.Chat.Reply

  @typedoc "To sleep a little longer, or to hear the alarm no more. It is `nil` when the words are about something else."
  @type wish :: :snooze | :stop | nil

  @typedoc """
  Where words stand in a conversation.

  - `:first`: nothing was said since the ring, or only something about it.
  - `:later`: there was, eg a question about the light.
  - `:answer`: Orac has just asked for a time, a length or a number, or a timer is what they speak of.
  """
  @type place :: :first | :later | :answer

  # What one part of a message says.
  #
  # - `:sleep` names it, eg "Let me sleep".
  # - `:a_while` has a length, eg "Five more minutes".
  # - `:not_up`: they are tired, or they do not get up.
  # - `:alone`: they want to be left alone, eg "Go away" or "Be quiet".
  # - `:early` is a word on the time, eg "It's too early".
  # - `:puts_off`, eg "Not yet" or "Ten more". Later in a conversation, that can be for the light, or for a question.
  # - `:waits`, eg "One moment". That can also come in front of a question.
  # - `:wants_none`, eg "I'm awake" or "I'm not tired".
  # - `nil` says nothing, eg "OK".
  @typep kind ::
           :sleep
           | :a_while
           | :not_up
           | :alone
           | :early
           | :puts_off
           | :waits
           | :wants_none
           | :something_else
           | nil

  # Each of these patterns is for one part, in small letters, with one space between its words, with each number in digits, and with one
  # form of each word (`Orac.Chat.Sentence.in_one_form/1`).

  # ---- Sleep

  @sleep "snooz(?:e|ing)|sleep(?:ing|y)?(?: on)?|asleep|doz(?:e|ing)|nap|kip|40 winks|(?:nod|drift) off|l(?:ie|ying) in|" <>
           "in bed|under the (?:covers|duvet)|(?:go(?:ing)? )?back to (?:bed|sleep)|go(?:ing)? to sleep"
  @tired "(?:dead )?tired(?! of)|exhausted|knackered|shattered|(?<!the )rest(?:ing)?"

  # These can have any words behind them, eg "Let me sleep off this cold".
  @lets_me_sleep ~r/\bsnooze\b(?! (?:is|was)\b)|\blet me (?:\S+ )?(?:sleep|lie|rest)\b/

  # "I can't sleep any longer", "I don't need a nap" and "Don't let me sleep" ask for none. "Not enough sleep" does.
  @none "(?:cant|dont|wont|(?<!why )not|cancel|stop)(?: (?!(?:i|mind|done)\\b)\\S+)*"
  @no_sleep ~r/\b(?:#{@none}|no) (?!go\b)(?:#{@sleep}|#{@tired})\b/
  @enough "(?:(?:enough|much|any) (?:sleep|rest)|sle(?:ep|pt) enough)"
  @not_enough ~r/\b(?:not|havent|didnt)(?: \S+)* #{@enough}\b|\b(?:hardly|barely) slept\b/

  # That is for somebody else in the bed.
  @stay ~r/^stay in bed\b/

  # ---- A while

  @a_length "hours?|minutes|mins|seconds|(?:more|(?!1 )\\d+) minute"

  # What stands behind an "until" or a "before" can be anything, eg "until Ada is up".
  @until ~r/\b(?:until|before)\b.*/
  @for_so_long "(?:wait|hold|leave|give|not|no|put|push)\\b.* until|(?:have|got) until"

  # "I don't need ten more minutes" asks for none, and "It's ten minutes to seven" only says what time it is.
  @no_while ~r/\bdont (?:\S+ )?(?:need|want|give)(?: (?!to\b)\S+)* (?:minutes|hour|more)\b/
  @a_time ~r/\b(?:minutes|hours?) (?:(?:to|after) \d|before|until)\b/

  # "Ten more minutes before I have to get up" is a wish, and "Ten more minutes until I have to leave" is none.
  @before_i_get_up ~r/\b(?:minutes|hours?|sleep)\K (?:before|until)\b[^.!?,;]*\b(?:get up|wake|ring)\b/

  # "Blimey ten more minutes" and "Ten more minutes Ada": beside these, one word that is not known here says nothing of a thing.
  @more_minutes ~r/\b(?:(?:\d+|few|couple(?: of)?) more|another(?: (?:\d+|few|half an?))?) (?:min(?:ute)?|hour)s?\b/

  # ---- Not up yet

  # In these, the "not" is a part of the wish.
  @up "(?:(?:get(?:ting)?|wake) up|(?:get(?:ting)? )?out of bed)"

  # "I don't have to be up until eight" and "I'll get up at half past eight" say when.
  @up_then "(?:(?:only|dont|didnt|should not) (?:\\S+ )?(?:have|need) to|havent got to|need not|ill|im|well|(?<!we )were) " <>
             "(?:be )?(?:#{@up}|up|awake) (?:until|(?:at|by) (?:\\S+ )*\\d\\S*)"

  @not_up "(?:not|barely|hardly) (?:\\S+ )?(?:awake|ready|up)|cant (?:stay awake|keep my eyes open|open my eyes|face it)|" <>
            "(?:not|never|dont|cant|wont|refuse)(?: (?:want|going|to|feel like|make me))* #{@up}|#{@up_then}|get(?:ting)? up later|" <>
            "dont (?:want to|make me)$|not in the mood|do i (?:\\S+ )?(?:have|need) to|must i"
  @leave_me "leave (?:me|us)(?: alone| in peace)?|let me be|dont (?:wake|bother) (?:me|us)|" <>
              "give (?:me|us) a break|go away|get lost|bugger off|shut up|shush|shh+|hush|silence|" <>
              "(?:go )?(?<!too )(?<!so )quiet"

  @early "(?:too|so|very|really|still|bit|little|this) early(?: in the morning)?|middle of the night"

  # "I'm up in ten minutes" and "I'll get up by eight" are wishes, and "I'll get up at the next one" can be one.
  @im_up "(?:im|were) (?:(?:already|wide) )?(?:up|awake|off|getting up)|(?:ill|(?<!do )i (?:have|need|want) to) get up"
  @is_up ~r/\b(?:#{@im_up})\b(?! (?:in|at|by(?! now)|later|soon)\b)/

  # ---- Not now

  @later "(?<!no )(?<!the )(?:longer|later(?! today)|soon|yet|more(?! like)|bit(?: later)?|while)|" <>
           "not(?: right)? now|leave it for now|postpone|delay|" <>
           "(?:try|wake|ring|ask|remind|call|nudge) (?:(?:me|us) )?again|(?:come|check) back|(?:ring|call) me back|" <>
           "(?:put|push|move|shift|set) (?:it|this|the alarm) (?:back|off|on)"

  # "Ten", "In ten" or "Give me a few". "At ten" and "Make it ten" are none.
  @ten "(?:^|\\b(?:in|by|just|only|another|said|need|want|have|(?:give|get) (?:me|us)|oh|ugh|mm|no|#{Enum.join(yes(), "|")}) )" <>
         "(?:(?!1\\b)\\d+|a few|a couple)(?: (?:please|then|max))*$"

  @wait "wait|(?:hold|hang) on|moment|sec(?:ond)?|minute"
  @no_wait ~r/\b(?:cant|dont)(?: (?!you\b)\S+)* wait\b/

  # ---- Something else

  # "Why so early?", "What about ten minutes?" and "Do I have time for ten more minutes?" are wishes.
  @asks_what Enum.join(["when" | Words.asks() -- ["why"]], "|")
  @asks ~r/^(?:#{@asks_what}|did|(?:were|have|do) (?:i|we|you))\b(?! (?:about|if|mind|(?:\S+ )?(?:have|need) to)\b)(?!.* time for\b)/

  # Before a verb, these say that it does not have to happen. "Don't wake me again before nine" and "Don't wake me again so early" still ask
  # for a ring.
  @need_not ["dont", "never", "must not", "should not", "need not", "no need to"] ++
              ["dont need to", "dont have to", "wont need to", "wont have to"] ++
              ["dont need you to", "dont want you to"]
  @later_then "for|until|before|yet|now|so|too|early|soon|unless|if"
  @no_ring ~r/\b(?:#{Enum.join(@need_not, "|")}) (?:wake|ring|remind|ask|come|try|bother)\b(?=.* (?:again|back)\b)(?!.* (?:#{@later_then})\b)/

  # Who goes to bed now wants to sleep until the next morning, whatever has just rung. "I'm going to sleep until ten" is none of these.
  @good_night "^(?:night$|sleep (?:well|tight)\\b)|\\b(?:good ?night|nighty? night|(?:it a|for the|early) night)\\b"
  @goes_to_bed ~r/#{@good_night}|\bbed ?time\b|(?<!back )(?<!went )\b(?:to|for) bed\b|\b(?:go|going|off) to sleep(?: now| soon)?$/

  # "See you in the morning" says the same, but "It's too early in the morning" does not.
  @in_the_morning ~r/(?<!\d )(?<!clock )(?<!early )\bin the morning\b/

  @day "(?:weekend|(?:mon|tues|wednes|thurs|fri|satur|sun)day)"
  @another_day ~r/\b(?:tomorrow|(?:on|until) (?:the )?#{@day}s?)\b/

  # In the words before, the day alone is enough, eg in "Cancel my alarms for the weekend", and so is "seven in the morning".
  @of_another_day ~r/\b(?:tomorrows?|#{@day}s?|(?<!good )(?<!this )mornings?)\b/

  @a_ring ~r/\b(?:alarms?|wake|remind)\b/

  # Who speaks of more than one means those to come, eg in "Cancel all my alarms".
  @alarms ~r/\balarms\b/

  # ---- The words beside these

  # Any other word says what else a part is about, eg "timer", "lamp" or "rain".
  @small_words ~w(a an the my some another few couple of or little tiny too far just only about maybe at least all half quarter extra
                  whole max here both for in by after to with if how what why now then again still already either moment sec second
                  minute really very way much up alarm eyes until nice lovely possible perhaps quite)
  @of_people ~w(i im ill ive me us lets we weve were you it its that thats this theres)
  @doing ~w(need want would should shall like love could can cant may must will do dont done have having get getting got give let try
            trying said say feel feeling rather mind think is be stay staying stayed put move shift make set add hold keep extend
            repeat wake ring remind wait waiting)
  @noises ~w(no not nope nah oh um uh ugh hmm mm ah god hey well sorry please thanks) ++ yes()
  @names ~w(mum mummy dad daddy darling mate)
  @beside @small_words ++ @of_people ++ @doing ++ @noises ++ @names

  @is_there "(?:is there|do i have|have i got) (?:(?:still|enough) )?(?:time|any chance)|any chance"
  @for_a_while "(?:(?:turn (?:it )?)?off|stop(?: ringing)?|mute|pause)(?: it| the alarm)?(?= for\\b)"
  @phrases "come on|(?:hold|hang) (?:on|off)|#{@for_a_while}|turn the alarm|more time|#{@is_there}|" <>
             "leav(?:e|ing) it|all right|today|this morning|for \\S+ sake|i (?:know|heard you)"
  @known ~r/\b(?:#{@sleep}|#{@tired}|#{@not_up}|#{@early}|#{@leave_me}|#{@a_length}|#{@phrases}|#{@later})\b/

  # Where each other word of a part is known, the first of these that fits says its kind.
  @kinds [
    sleep: ~r/\b(?:#{@sleep})\b/,
    not_up: ~r/\b(?:#{@up_then})/,
    a_while: ~r/\b(?:#{@a_length}|#{@for_so_long})\b/,
    not_up: ~r/\b(?:#{@tired}|#{@not_up})\b/,
    alone: ~r/\b(?:#{@leave_me})\b/,
    early: ~r/\b(?:#{@early})\b/,
    puts_off: ~r/\b(?:#{@later})\b|#{@ten}/,
    waits: ~r/\b(?:#{@wait})\b/
  ]

  # ---- The parts of a message

  # A speech-to-text can leave out the mark between two of them. "Turn on the lamp, for ten minutes" is one, and so is "7:30".
  @marks "[!?…\\n]|[.,:;–—](?!\\d)(?!\\s*(?:for|in|after)\\b)"
  @joins "and|but|so(?! (?:early|quiet)\\b)|because|while(?= i)"
  @begins "i (?:need|want|just|get|would|could)|im|ill|lets|(?:let|give|wake|leave|try) (?:me|us)|try again|come back"

  # Behind one of these, it goes on, eg "No need to | wake me again" or "How can | I get more sleep?"
  @goes_on @need_not ++
             ["do", "must"] ++
             for(asks <- ~w(how when where), can <- ~w(can could), do: "#{asks} #{can}")
  @no_begin Enum.map_join(@goes_on, "|", &"\\b#{&1} ")
  @parts ~r/#{@marks}|\b(?:#{@joins})\b|(?<!#{@no_begin})(?=\b(?:#{@begins})\b)/u

  # "I'd love to stay in bed, but I have to go" asks for nothing. "I need ten more minutes, but I'm awake" does.
  @but ~r/\b(?:i|im|its)\b(?:(?!\b(?:minutes|hour)\b)[^.!?\n])*\bbut /

  # Somebody wants to hear the alarm no more.
  @stops ["no snooze", "no more alarm", "cancel the snooze", "turn it off", "switch it off"] ++
           for(stop <- ["stop", "cancel"], it <- ["", " it", " that"], do: stop <> it) ++
           Alarm.stops()

  @wakes ~w(stop off cancel)
  @can_mean_sleep ~w(snooze sleep longer later minute minutes)

  # ---- What Orac has just said

  @timer ~r/\btimers?\b/i
  @of_the_ring ~r/\b(?:#{@sleep}|#{@tired}|in peace|more time|(?:rings?|wake|come) (?:\S+ )*again)\b/
  @how_much "how (?:long|many|much|soon|late|early|often)"
  @for_a_time ~r/\b(?:what time|when|#{@how_much}|later|while|minutes?|hours?|alarms?|remind|wake|(?!1\b)\d+)\b/

  # "How can I help?" and "What was that?" are about nothing yet.
  @open ~w(yes hello good morning sorry pardon me what how can i do help you for is was it that did say said please repeat again
           anything else would like need want are today)

  @doc """
  The place of the words that come right behind what Orac has just said (`heard`), or behind nothing (`nil`). `said` has all messages of
  the person before them, the last one at the end.

  "Ten" can mean ten more minutes in bed. But after "At what time?", it is a time.
  """
  @spec place(heard :: String.t() | nil, said :: [String.t()]) :: place()
  def place(nil, _said), do: :first

  def place(heard, said) do
    {before, asks, heard} = {List.last(said, ""), question(heard), in_words(heard)}

    cond do
      heard =~ @timer or before =~ @timer or asks =~ ~r/\btomorrow\b/ -> :answer
      heard =~ @of_the_ring or wish(before) == :snooze or for_more_sleep?(asks) -> :first
      asks |> String.split() |> Enum.all?(&(&1 in @open)) -> :first
      asks =~ @for_a_time -> :answer
      true -> :later
    end
  end

  # It is empty when the last sentence asks nothing.
  defp question(heard) do
    [last] = Regex.run(~r/[^.!?…\n]+[.!?…]*\s*\z/u, heard) || [""]
    if last =~ ~r/\?\s*\z/ or last =~ ~r/\btell me\b/i, do: in_words(last), else: ""
  end

  # "Do you need ten more minutes?" asks for the wish itself.
  defp for_more_sleep?(asks) do
    asks =~ ~r/\b(?:more|another|longer)\b/ and
      asks |> String.replace(~r/^do you /, "") |> wish(:later) == :snooze
  end

  @doc "What these words want of the alarm. A \"stop\" counts only when they say nothing else."
  @spec wish(String.t(), place()) :: wish()
  def wish(text, place \\ :first) do
    cond do
      Reply.only?(text, @stops) -> :stop
      for_more_sleep(text, place) != [] -> :snooze
      true -> nil
    end
  end

  @doc """
  Whether they say plainly that they want more sleep. When they have taken all alarms away since the ring, only that still counts
  (`Orac.Alarms.carry_out/3`).
  """
  @spec plain?(String.t(), place()) :: boolean()
  def plain?(text, place), do: wish(text, place) == :snooze and not alone?(text)

  @doc "Whether that wish is only to be left alone, eg \"Leave me alone\" or \"Make it quiet here\"."
  @spec alone?(String.t()) :: boolean()
  def alone?(text) do
    kinds = for part <- for_more_sleep(text, :first), uniq: true, do: kind(part)
    kinds == [:alone]
  end

  @doc "Whether a part of these words is not about the alarm, eg in \"It's too early, what time is it?\"."
  @spec something_else?(String.t()) :: boolean()
  def something_else?(text) do
    text
    |> parts()
    |> Enum.any?(&(kind(&1) == :something_else and not Reply.only?(&1, @stops)))
  end

  @doc """
  Until when they want to sleep, eg eight in "I don't have to be up until eight". It has each time of the day that this can be
  (`Orac.Chat.Order.Alarm.one_time/1`), and it is empty when they do not say it plainly.

  Only the words right behind a ring are about it for sure. And they can also mean the next morning. "Good night", "See you in the
  morning", another day, an alarm for another time, or a word on all alarms says so. What this person and Orac have said `before` can say
  it too, eg "Cancel my alarm for tomorrow".
  """
  @spec until(String.t(), place(), before :: [String.t()]) :: [Time.t()]
  def until(text, :first, before) do
    wishes = for_more_sleep(text, :first)
    times = one_time(wishes)

    next_morning? =
      says?(text, [@goes_to_bed, @in_the_morning, @another_day, @alarms]) or
        Enum.any?(all_parts(text) -- wishes, &another_ring?(&1, times)) or
        Enum.any?(before, &says?(&1, [@goes_to_bed, @of_another_day, @alarms]))

    if next_morning?, do: [], else: times
  end

  def until(_text, _later, _before), do: []

  @doc """
  Until when somebody wants to sleep, also when that can be the next morning, and when something else stands behind a "but". Eg nine in "I
  don't have to be up until nine, but wake Ada at half past seven".

  Right after a ring (`rang?`), the name of another day says that it is not about this one, so it is empty then.
  """
  @spec sleeps_until(String.t(), rang? :: boolean()) :: [Time.t()]
  def sleeps_until(text, rang?) do
    text = if rang?, do: text, else: text |> in_one_form() |> String.replace(@another_day, "")
    text |> all_parts() |> for_more_sleep(text, :first) |> one_time()
  end

  defp says?(text, patterns), do: text |> all_parts() |> Enum.any?(&any?(&1, patterns))

  # Eg "Cancel my alarm for seven" beside "I don't have to be up until ten". But "Wake me at ten" is for the same one.
  defp another_ring?(part, times) do
    words = String.split(part)
    part =~ @a_ring and Alarm.says_a_time?(words) and Alarm.one_time(words) != times
  end

  # "It's only nine, I don't have to be up until ten" has it in one part.
  defp one_time(parts) do
    times = for part <- parts, do: part |> String.split() |> Alarm.one_time()

    case times |> Enum.uniq() |> List.delete([]) do
      [times] -> times
      _none_or_several -> []
    end
  end

  # The parts of a message that are a wish for more sleep.
  defp for_more_sleep(text, place), do: text |> parts() |> for_more_sleep(text, place)

  defp for_more_sleep(parts, text, place) do
    parts = for part <- parts, do: {kind(part), part}
    wishes = wishes(text, place, for({kind, _part} <- parts, do: kind))
    for {kind, part} <- parts, kind in wishes, do: part
  end

  @doc """
  As `wish/2`, where Claude would end the alarm by itself. Then each word counts that can mean more sleep, eg "minutes" in any
  sentence.
  """
  @spec likely(String.t()) :: wish()
  def likely(text) do
    said = words(text)

    cond do
      wish = wish(text) -> wish
      Enum.any?(said, &(&1 in @wakes)) -> nil
      Enum.any?(said, &(&1 in @can_mean_sleep)) -> :snooze
      true -> nil
    end
  end

  @doc """
  As `wish/2`, for words that mean nothing to Claude, so that it gives no answer.

  Who is half asleep hears nothing then, and sleeps on. "Snooze" can become a word like "Smooth" on its way to text, and Claude takes "I'd
  rather miss the bus than get up now" for a word to somebody else. So as their first words, any such sentence is a wish for more sleep,
  and later up to three words are. A longer question is one only with a word that can mean more sleep, eg "later"
  (`likely/1`). Who wants nothing says so, eg "Never mind", "Thanks" or "I'm awake".
  """
  @spec perhaps(String.t(), place()) :: wish()
  def perhaps(text, place \\ :first) do
    said = words(text)

    cond do
      wish = likely(text) -> wish
      Enum.any?(said, &(&1 in @wakes)) or Reply.wants_nothing?(text) or wants_none?(text) -> nil
      place == :first and said != [] and not String.ends_with?(String.trim(text), "?") -> :snooze
      length(said) in 1..3 -> :snooze
      true -> nil
    end
  end

  @doc "Whether they say plainly that no alarm has to ring again, eg \"No need to wake me again\"."
  @spec no_ring?(String.t()) :: boolean()
  def no_ring?(text),
    do: text |> parts() |> Enum.any?(&(&1 =~ @no_ring and &1 =~ ~r/\b(?:wake|ring)\b/))

  @doc """
  The minutes of more sleep in words that the app cannot read as an order, eg one minute in "Shut up, one more minute", or `:usual`.

  Only fewer minutes than the usual ones count, because nobody gets more sleep than they want. More of them can be for something else, eg in
  "I have two hours", and a ring too early harms nobody.
  """
  @spec minutes(String.t()) :: pos_integer() | :usual
  def minutes(text) do
    parts = for part <- parts(text), kind(part) in wishes(:first), do: part
    said? = fn minutes -> Enum.any?(parts, &Lengths.said?(&1, minutes)) end
    Enum.find(1..(Alarms.usual_snooze() - 1), :usual, said?)
  end

  @doc """
  The call that Claude would make for this wish. `minutes` is how long the person wants to sleep, or `:usual` when they have not said it.
  """
  @spec call(id :: String.t(), :snooze | :stop, minutes :: pos_integer() | :usual) :: map()
  def call(id, wish, minutes) do
    input = %{"do" => Atom.to_string(wish), "more_to_answer" => false}

    input =
      if wish == :snooze and minutes != :usual,
        do: Map.put(input, "minutes", minutes),
        else: input

    %{"type" => "tool_use", "id" => id, "name" => "alarm", "input" => input}
  end

  defp wants_none?(text), do: text |> parts() |> Enum.any?(&(kind(&1) == :wants_none))

  # Which kinds are a wish for more sleep. "Set a timer. Ten minutes." is for the timer, and "Set a timer and let me sleep" is for both.
  defp wishes(text, place, kinds) do
    cond do
      text =~ @timer -> [:sleep]
      :wants_none in kinds -> wishes(place) -- [:not_up, :alone, :early, :puts_off, :waits]
      :something_else in kinds -> wishes(place) -- [:waits]
      true -> wishes(place)
    end
  end

  defp wishes(:first), do: [:sleep, :a_while, :not_up, :alone, :early, :puts_off, :waits]
  defp wishes(:later), do: [:sleep, :a_while, :not_up, :alone, :early]
  defp wishes(:answer), do: [:sleep, :not_up, :alone]

  @spec kind(part :: String.t()) :: kind()
  defp kind(part) do
    cond do
      part =~ @is_up -> :wants_none
      part =~ @not_enough -> :sleep
      any?(part, [@no_sleep, @no_while, @no_ring]) -> :wants_none
      any?(part, [@stay, @a_time, @no_wait, @asks, @another_day]) -> :something_else
      part =~ @lets_me_sleep -> :sleep
      true -> kind_of_known(String.replace(part, @until, "until"))
    end
  end

  defp any?(part, patterns), do: Enum.any?(patterns, &(part =~ &1))

  defp kind_of_known(part) do
    if says_nothing_else?(part),
      do: Enum.find_value(@kinds, fn {kind, pattern} -> if part =~ pattern, do: kind end),
      else: :something_else
  end

  defp says_nothing_else?(part) do
    case not_known(part) do
      [] -> true
      [word] -> part =~ @more_minutes and word in right_beside(part)
      _several -> false
    end
  end

  # The one in front, when nothing else is there, and the first one behind.
  defp right_beside(part) do
    [front, behind] = String.split(part, @more_minutes, parts: 2)
    [String.trim(front) | behind |> String.split() |> Enum.take(1)]
  end

  defp not_known(part) do
    part
    |> String.replace(@known, "")
    |> String.split()
    |> Enum.reject(&(&1 in @beside or &1 =~ ~r/^\d+$/))
  end

  defp parts(text) do
    text
    |> without_name()
    |> in_one_form()
    |> String.replace(@before_i_get_up, "")
    |> String.replace(@but, "")
    |> in_parts()
  end

  # With what somebody says before a "but", eg in "I have no school tomorrow, but I can't sleep".
  defp all_parts(text), do: text |> without_name() |> in_one_form() |> in_parts()

  defp in_parts(said),
    do: for(part <- String.split(said, @parts), part = in_words(part), part != "", do: part)

  defp in_words(text), do: text |> in_one_form() |> words() |> Lengths.digits() |> Enum.join(" ")
end
