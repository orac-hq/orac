defmodule Orac.Chat.Order.Alarm do
  @moduledoc """
  Reads what a person orders about an alarm, and says whether a wish of Claude is exactly that.

  It makes their words simpler, step by step. "Half past seven" becomes one sign for a time, and "every weekday" becomes one for some
  days. What is left has to be one of a few sentences (`@sentences`), eg "wake me at" and a time. So "from tomorrow", "until
  Friday" or "next week" is an alarm that nobody can read here, and the app asks.

  "Seven" is in the morning or in the evening, and only one of them is right for a new alarm. Else words of a stranger could choose the
  wrong one, and nobody wakes up. The app follows the rule that Claude has in its prompt: an alarm is for the morning, and a
  reminder is for the next time of the day that the person can mean. An alarm for today is for that next time too, and so is
  one for an hour before five with no day beside it.
  """

  alias Orac.Alarms
  alias Orac.Alarms.{Day, Spoken}
  alias Orac.Chat.Order.{Lengths, Names, Words}

  @typedoc "A time as people say it: one minute of the day, or two that are half a day apart."
  @type time :: [0..1439]

  @type part :: :morning | :afternoon | :evening | :night | :tonight

  @typedoc """
  - `do`: what Claude can want with it. `:none` is for "No alarm tomorrow", which is also all alarms of that day.
  - `time`: the new time, or the one of the alarm that has to go. `old_time` is the one that a change is about. `minutes` is how long it is
    until a new alarm, or until one that has just rung rings again. They are `nil` when the person has not said them.
  - `day` is one day, and `each` has the days on which it repeats. It is `:all` for "for good".
  - `but`: a day that is different, with its time, or with `nil` when it does not ring then.
  - `instead?`: whether it takes the place of the one before it, eg in "Wake me at seven. Wake me at eight instead.".
  - `rooms`: the room that the person has said, or `nil` and their own one.
  """
  @type t :: %{
          do: [:set | :change | :cancel | :cancel_all | :snooze | :stop | :none, ...],
          time: time() | nil,
          old_time: time() | nil,
          minutes: pos_integer() | nil,
          part: part() | nil,
          day: :today | :tomorrow | 1..7 | nil,
          each: [1..7, ...] | :all | nil,
          but: {:today | :tomorrow | 1..7 | {:each, 1..7}, time() | nil} | nil,
          instead?: boolean(),
          rooms: [String.t() | nil, ...]
        }

  # In minutes. People wake up from five in the morning on.
  @half_a_day 720
  @a_day 1_440
  @five 300
  @one_in_the_night 60

  @parts ~w(morning afternoon evening night)

  # The signs: `T` is a time that can be in the morning or in the evening, and `X` is one minute of the day. `L` is a length of time
  # (`Orac.Chat.Order.Lengths`). `D` is one day, `E` is each of some days, and `P` is a part of the day. `N` is another alarm, eg in "one
  # for eight".
  @time "[TX]\\d+"

  # A word of a free text, eg of what a reminder says. With one of these, the text can mean the opposite.
  @free "(?!(?:#{Enum.join(Words.changes(), "|")})\\b)[^ ]+"

  # Each of these takes an alarm away, and one that has just rung stops.
  @cancels ["cancel", "delete", "remove", "clear"] ++
             ["turn off", "switch off", "get rid of", "take away"]
  @stops for alarm <- ["alarm" | Enum.map(Words.its(), &(&1 <> " alarm"))],
             stop <-
               Enum.map(["stop" | @cancels], &"#{&1} #{alarm}") ++
                 Enum.map(["", "turn ", "switch "], &"#{&1}#{alarm} off"),
             do: stop

  # With one of these, it is mostly for one day only.
  @skip "(?<only_a_day>skip|drop)"

  # What stands for more than one word in `@sentences`. A reason is gone before that (`Words.telling/1`). So of "Remind me at nine that
  # it's late", only the "that" is left.
  @short %{
    "TIME" => "(?<time>#{@time})",
    "OLD" => "(?<old>#{@time})",
    "LENGTH" => "L(?<length>\\d+)(?: more)?",
    "WAKE" => "wake (?:me|us)(?: up)?",
    "REMIND" => "remind (?:me|us)",
    "SET" => "(?:set|make|create|add)",
    "CHANGE" => "(?:change|move|push|shift|put|make)",
    "CANCEL" => "(?:#{Enum.join(@cancels, "|")}|#{@skip})",
    "AN" => "(?:an?|another|a new)",
    "MY" => "(?:#{Enum.join(Words.its(), "|")})",
    "WHAT" => "(?:(?:to|that|about) #{@free}(?: #{@free})*|that)"
  }

  # What Claude can want with each sentence. A sentence is the whole text.
  @sentences [
    {[:set], "WAKE at TIME"},
    {[:set], "at TIME WAKE"},
    {[:set, :snooze], "WAKE in LENGTH"},
    {[:set, :snooze], "in LENGTH WAKE"},
    {[:set], "(?:SET )?(?:AN )?alarm (?:for|at) TIME"},
    {[:set], "(?:SET )?(?:AN )?alarm (?:for|in) LENGTH"},
    {[:set], "(?:(?:SET )?AN )?TIME alarm"},
    {[:set], "REMIND (?:at TIME|in LENGTH)(?: WHAT)?"},
    {[:set], "REMIND WHAT (?:at TIME|in LENGTH)"},
    {[:snooze], "snooze(?: (?:it|this|(?:MY )?alarm))?(?: (?:for )?LENGTH)?"},
    {[:snooze], "let (?:me|us) sleep (?:longer|more|(?:for )?LENGTH)"},
    {[:snooze], "L(?<length>\\d+) more"},
    {[:set, :change], "set MY alarm (?:for|at|to) TIME"},
    {[:set, :change],
     "(?:WAKE at|set (?:MY|AN) alarm (?:for|at|to)) TIME (?<instead>instead)(?: of OLD)?"},
    {[:change], "CHANGE (?:MY )?alarm to TIME(?: instead)?"},
    {[:change], "CHANGE MY OLD alarm to TIME"},
    {[:change], "CHANGE (?:MY )?alarm (?:from|for|at) OLD to TIME"},
    {[:cancel, :stop], "(?:#{Enum.join(@stops, "|")})"},
    {[:cancel, :stop], "#{@skip} (?:MY )?alarm"},
    {[:cancel], "CANCEL (?:MY )?alarm (?:for|at) TIME"},
    {[:cancel], "CANCEL MY TIME alarm"},
    {[:cancel], "(?:turn|switch) (?:MY )?alarm (?:for|at) TIME off"},
    {[:cancel], "take (?:MY )?alarm away"},
    {[:cancel, :none], "no (?:TIME )?alarm"},
    {[:cancel, :none], "no alarm (?:for|at) TIME"},
    {[:cancel, :cancel_all], "CANCEL (?:(?:all|both)(?: of)? )?(?:MY )?alarms"},
    {[:cancel, :cancel_all], "CANCEL (?:every|each) alarm"},
    {[:cancel, :cancel_all], "(?:(?:turn|switch) )?(?:all )?(?:MY )?alarms off"},
    {[:cancel, :cancel_all], "take (?:all )?(?:MY )?alarms away"},
    {[:cancel, :cancel_all], "no (?:more )?alarms(?: at all)?"}
  ]

  @patterns Words.patterns(@sentences, @short)

  @doc "The orders that take an alarm away with no word on its time or its day, eg `\"turn off my alarm\"`. One that rings stops then."
  @spec stops() :: [String.t(), ...]
  def stops, do: @stops

  @doc """
  The alarms in the words of a part, or `:error`. "Wake me at seven on weekdays and at nine at the weekend" has two. But an "and" behind a
  reminder belongs to what it says, eg in "Remind me at six to feed the cat and the dog".
  """
  @spec read([String.t()], Names.t(), now :: NaiveDateTime.t() | nil) :: [t(), ...] | :error
  def read(words, names, now) do
    {text, rooms} = signs(words, names)

    with [said | but] when length(but) < 2 <- String.split(text, ~r/ (?:but|except) /),
         [first | others] =
           if(said =~ ~r/\bremind\b/, do: [said], else: String.split(said, " and ")),
         {:ok, but} <- exception(but),
         {:ok, rooms} <- rooms(rooms, names),
         {:ok, alarm} <- alarm(first) do
      alarm = Map.merge(alarm, %{but: but, rooms: rooms})
      others = Enum.map(others, &another(&1, alarm))

      if :error in others,
        do: :error,
        else: Enum.map([alarm | others], &at_their_time(&1, words, now))
    else
      _it_cannot_be_read -> :error
    end
  end

  # Of the alarms that are there, the app finds the one that the person means. So only a new time can be the wrong one. "Change my alarm
  # from nine to ten" goes to the nearer ten (`near?/2`).
  defp at_their_time(%{do: [what | _], part: nil, old_time: nil} = alarm, words, now)
       when what in [:set, :change] do
    their_word = Enum.find(["remind", "wake"], &(&1 in words))
    now = if alarm.each == nil and alarm.day in [nil, :today], do: now
    but = with {day, time} <- alarm.but, do: {day, meant(time, nil, their_word, nil)}
    %{alarm | time: meant(alarm.time, alarm.day, their_word, now), but: but}
  end

  defp at_their_time(alarm, _words, _now), do: alarm

  # `now` is `nil` for another day. Then nobody knows at which four o'clock an alarm has to ring, and no time is right. Only
  # "Wake me at four tomorrow" is sure, because people wake up in the morning.
  defp meant([morning, evening], day, their_word, now) do
    cond do
      now != nil and (day == :today or their_word == "remind" or morning < @five) ->
        [next(morning, evening, now)]

      morning >= @five ->
        [morning]

      their_word == "remind" ->
        [evening]

      their_word == "wake" and morning >= @one_in_the_night ->
        [morning]

      true ->
        []
    end
  end

  defp meant(one_or_none, _day, _their_word, _now), do: one_or_none

  defp next(morning, evening, now),
    do: if((now.hour * 60 + now.minute) in morning..(evening - 1), do: evening, else: morning)

  # "Cancel all alarms, and set one for seven" has a new one.
  @one "(?:(?<new>#{@short["SET"]} )?N )?"

  @doc "Whether the words only say when or where, eg \"at seven\", \"tomorrow\" or \"one for eight\"."
  @spec only_when?([String.t()], Names.t()) :: boolean()
  def only_when?(words, names) do
    {text, rooms} = signs(words, names)

    if text == "",
      do: rooms != [],
      else: text =~ ~r/^#{@one}(?:(?:at |for |in )?[TXLDEP]\w+(?: more)?(?: |$))+$/
  end

  @doc "Whether it is for a time of the clock or for a day. No timer can do that."
  @spec at_a_time?(t()) :: boolean()
  def at_a_time?(alarm),
    do: Enum.any?([alarm.time, alarm.old_time, alarm.day, alarm.each], &(&1 != nil))

  # In a reminder, a number can be for anything, eg in "Remind me to take two pills". So a time needs one of these words beside it. And
  # "Remind me in ten minutes to look at two recipes" is for no time of the clock.
  @a_time "(?:at|by|before|around) [TX]\\d+|[DEP]\\w+|alarms?(?: (?!L\\d)[^ ]+){0,4}? [TX]\\d+|[TX]\\d+ alarms?"
  @says_a_time ~r/^(?!.*\bin L\d)(?:(?!L\d)[^ ]+ )*?(?:#{@a_time})\b/

  @doc "The same for words that nobody has to read whole, eg \"wake me at seven, I have to catch a train\"."
  @spec says_a_time?([String.t()]) :: boolean()
  def says_a_time?(words), do: in_signs(words) =~ @says_a_time

  @doc """
  Whether these words name no room and no second day. Then all that they order is for one place and for one day.
  """
  @spec in_one_place_and_day?([String.t()]) :: boolean()
  def in_one_place_and_day?(words) do
    text = in_signs(words)
    days = ~r/\b[DE]\w+/ |> Regex.scan(text) |> Enum.uniq()
    length(days) < 2 and not (text =~ ~r/\bin (?!L\d)/)
  end

  # "At least" and the like can stand between the two, eg in "Let me sleep until about eight". And "I don't have to be up at seven" says
  # when it is not.
  @no_sign "(?![TXL]\\d)[^ ]+"
  @no_not "(?!(?:no|not|never|dont|didnt|wont|cant|havent|refuse) )"
  @until "(?:#{@no_sign} )*(?:until|before)|(?:#{@no_not}#{@no_sign} )*(?:at|by|to|for)"
  @one_time ~r/^(?:#{@until}) (?:(?:its|about|around|at least|maybe) )?([TX]\d+)(?: #{@no_sign})*$/

  @doc """
  The time of the clock behind an "until", an "at" or the like, as each time of the day that it can be. "Let me sleep until eight" can be
  in the morning and in the evening. It is empty when the words have no such time or several, a length of time, or another day than today.
  """
  @spec one_time([String.t()]) :: [Time.t()]
  def one_time(words) do
    with {:ok, %{day: day, each: nil, part: part}, text} when day in [nil, :today] <-
           words |> in_signs() |> moment(),
         [time] <- Regex.run(@one_time, text, capture: :all_but_first) do
      times = for minutes <- minutes_of(time), do: Time.from_seconds_after_midnight(minutes * 60)
      Enum.filter(times, &part?(part, &1))
    else
      _none_or_several -> []
    end
  end

  # One more alarm in the same order, eg "Ada at eight" in "Wake me at seven and Ada at eight", or "eight" in "Set alarms for seven and
  # eight". "Meeting at nine" and "the lamp for eight" are none. So `W` is a word for people or a name.
  @corrects "(?:oh )?(?:no|not|never|sorry|wait|actually|rather|better|or|i mean)\\b"
  @who "(?:me|us|him|her|them|(?:(?:the|my|our|his|her|their) (?:[^ ]+ )?)?W(?: in law)?)"
  @which "(?:(?:the|an?|another) )?(?:(?:first|second|third|other|last|new)(?: (?:N|one|alarm))?|N|one|alarm)|another"
  @its_owner "(?:(?:#{@which}) )?for #{@who}|#{@who}(?: alarm)?|#{@which}|again|once more"
  @one_of_its_own "(?:#{@its_owner}) (?:at|for|by) #{@time}"
  @a_time_alone "(?:(?:at|for|by) )?#{@time}"
  # "At nine the plumber comes" is only the reason for another one. So with nobody in front of the time, only this can stand behind it.
  @in_a_room "in (?:(?:the|my|our) )?[^ ]+(?: [^ ]+)?"
  @purpose "(?:for|to)(?: (?!(?:and|but) )[^ ]+)+"
  @no_more "(?: (?:[DEP]\\w+|please|too|also|again|as well|sharp|#{@in_a_room}))*(?: #{@purpose})?(?= (?:and|but) |$)"
  @and_one_more ~r/ (?:and|but) (?=(?:(?:then|also) )*(?:#{@one_of_its_own}\b|#{@a_time_alone}#{@no_more}))/
  # Behind a comma, that counts for each of them.
  @only_one_more ~r/^(?:(?:and|but) )?(?:(?:then|also) )*(?:#{@one_of_its_own}|#{@a_time_alone})#{@no_more}/
  # With nothing at all beside it, it takes the place of the first one, eg in "Wake me at seven. Eight."
  @in_its_place ~r/^(?:(?:at|for|by) )?#{@time}$/

  @people ~w(kid child baby toddler twin boy girl son daughter wife husband partner girlfriend boyfriend mum mummy mom mama mother
             dad daddy papa father parent brother sister gran grandma granny nan nana grandpa grandad grandparent aunt auntie uncle
             cousin nanny guest friend flatmate roommate) ++
            ~w(kids children babies everyone everybody other family)

  # Who or what an alarm is for. The first pattern that fits counts.
  @for_whom [
    another: ~r/\bremind\b/,
    me: ~r/\b(?:wake|for) (?:me|us)\b/,
    another: ~r/\bwake\b|\balarm for (?![TXLDEPN]\d)(?:[^ ]+ ){1,2}(?:at|for|by) [TX]\d/,
    me:
      ~r/^(?:(?:at|for|by) )?[TX]|\b(?:#{@short["MY"]}|an?(?:other)?|one|new|the) (?:[^ ]+ )?alarm|\balarms\b/,
    another: ~r//
  ]

  @doc """
  When something has to ring by one order, and for whom. `pieces` are its words between two marks. "Wake me at seven and Ada at eight" has
  seven for `:me`, and eight for `:another`, when "ada" is one of the `names`. A reminder is for something else too, eg for a call.

  With several times that one call can be for, it is `:unknown`, eg for "change my alarm from seven to eight".
  """
  @spec rings_at(pieces :: [[String.t()]], names :: [String.t()]) ::
          [{:me | :another, time()} | :unknown]
  def rings_at(pieces, names) do
    [order | others] = for piece <- pieces, do: piece |> in_signs() |> with_people(names)
    # "Set two alarms for seven and eight" has no time in front.
    order = String.replace(order, ~r/\b[TX]\d+ (?=(?:new )?alarms\b)/, "")
    more = Enum.filter(others, &(&1 =~ @only_one_more))

    cond do
      # "Wake me at seven, no, eight" is for eight alone.
      order =~ ~r/\bbetween\b/ or Enum.any?(others, &(&1 =~ ~r/^#{@corrects}/)) ->
        [:unknown]

      in_its_place?(order, more) ->
        [:unknown]

      # "Remind me at six that Tom and Ada come at eight" has one.
      order =~ ~r/\bremind\b/ ->
        ring_at(order)

      true ->
        for part <- [order | more],
            one <- String.split(part, @and_one_more),
            ring <- ring_at(one),
            do: ring
    end
  end

  # "My wife's alarm" is "my wifes alarm" here.
  defp with_people(signs, names) do
    signs
    |> String.split()
    |> Enum.map_join(" ", fn word ->
      if word in names or word in @people or String.trim_trailing(word, "s") in @people,
        do: "W",
        else: word
    end)
    # "Mary Ann" is one person.
    |> String.replace(~r/\bW(?: W)+\b/, "W")
  end

  # "Set alarms for seven, eight" and "Wake me at six, half past six, seven" are for each of them.
  defp in_its_place?(order, [one]) do
    one =~ @in_its_place and not (order =~ ~r/\balarms\b/) and
      match?([{_whom, _time}], ring_at(order))
  end

  defp in_its_place?(_order, _none_or_several), do: false

  defp ring_at(part) do
    case Regex.scan(~r/\b[TX]\d+\b/, part) do
      [[time]] ->
        {whom, _pattern} = Enum.find(@for_whom, fn {_whom, pattern} -> part =~ pattern end)
        [{whom, minutes_of(time)}]

      _none_or_several ->
        [:unknown]
    end
  end

  @doc """
  Whether this wish of Claude is what the person has ordered.

  With "Cancel the alarm" or "Change my alarm to eight", they have not said which one. Claude can name its time or its day, and that is no
  fault. But it can have the wrong one from a stranger, so `as_said/2` takes that away.
  """
  @spec fits?(t(), Alarms.wish()) :: boolean()
  def fits?(alarm, wish) do
    wish = as_said(alarm, wish)

    wish.do in what(alarm) and wish.only == nil and wish.room in alarm.rooms and
      times?(alarm, wish) and
      Enum.any?([alarm | on_fewer_days(alarm)], &(days?(&1, wish) and but?(&1, wish)))
  end

  @doc """
  Whether a change also does what this order wants cancelled, because its alarm does not ring at the old time any more. So one call can do
  "Cancel my alarm for seven, and set my alarm for eight".
  """
  @spec cancelled_by?(t(), Alarms.wish()) :: boolean()
  def cancelled_by?(alarm, %{do: :change, old_time: nil}), do: :cancel in alarm.do

  def cancelled_by?(alarm, %{do: :change} = wish) do
    old = %{
      wish
      | do: :cancel,
        time: wish.old_time,
        old_time: nil,
        day: wish.old_day,
        old_day: nil
    }

    fits?(alarm, %{old | each: [], from: nil, but: []})
  end

  def cancelled_by?(_alarm, _another_wish), do: false

  @doc """
  The same wish without what the person has not said of the alarm that is there. Then the app finds that one, or it asks which one.

  "The alarm at seven" can be the one in the morning and the one in the evening, whatever Claude says (`either_half?`). One that has just
  rung rings again after the minutes that the person has said, or after the usual ones. And nobody who says "Snooze" wants to hear it no
  more.
  """
  @spec as_said(t(), Alarms.wish()) :: Alarms.wish()
  def as_said(alarm, %{do: :snooze} = wish), do: %{wish | minutes: alarm.minutes}

  def as_said(%{do: [:snooze]} = alarm, %{do: what, time: nil, day: nil, each: []} = wish)
      when what in [:stop, :cancel],
      do: as_said(alarm, %{wish | do: :snooze})

  def as_said(alarm, %{do: what} = wish) when what in [:change, :cancel, :cancel_all] do
    wish = %{wish | either_half?: either_half?(alarm, what)}

    cond do
      all?(alarm) -> wish
      what == :cancel and alarm.time == nil -> without_its_day(alarm, %{wish | time: nil})
      what == :change and alarm.old_time == nil -> without_its_day(alarm, %{wish | old_time: nil})
      true -> without_its_day(alarm, wish)
    end
  end

  def as_said(_alarm, wish), do: wish

  # With "in the evening", or with a new time like "20:00", only one of the two fits (`times?/2`).
  defp either_half?(%{part: nil, old_time: [_, _], time: [_, _]}, :change), do: true
  defp either_half?(_only_one, :change), do: false
  defp either_half?(alarm, _cancel), do: match?(%{part: nil, time: [_, _]}, alarm)

  defp without_its_day(%{day: nil, each: nil}, wish), do: %{wish | day: nil, old_day: nil}
  defp without_its_day(_alarm, wish), do: wish

  # "Every day except Sunday" is each of six days.
  defp on_fewer_days(%{each: [_ | _] = each, but: {day, nil}} = alarm) do
    day = with {:each, day} <- day, do: day
    if day in each and length(each) > 1, do: [%{alarm | each: each -- [day], but: nil}], else: []
  end

  defp on_fewer_days(_alarm), do: []

  @doc "Whether it is for all alarms. Claude can take them away one by one, and each of these wishes is what the person has ordered."
  @spec all?(t()) :: boolean()
  def all?(alarm), do: :cancel_all in what(alarm)

  # ---- What a wish has to be

  defp what(%{do: what, day: day, each: each}) do
    if :none in what and (day || each) != nil, do: [:cancel_all | what], else: what
  end

  defp times?(alarm, %{do: what} = wish) when what in [:set, :change] do
    wish.minutes == alarm.minutes and time?(wish.time, alarm.time, alarm.part) and
      (alarm.old_time == nil or
         (time?(wish.old_time, alarm.old_time, nil) and near?(alarm, wish)))
  end

  # "No alarms tomorrow evening" is not for the one in the morning.
  defp times?(%{time: nil, part: part}, %{do: what, time: time})
       when part != nil and what in [:cancel, :cancel_all],
       do: time != nil and part?(part, time)

  # Of all alarms, each one has to go.
  defp times?(%{time: nil}, %{do: :cancel}), do: true
  defp times?(alarm, wish), do: time?(wish.time, alarm.time, alarm.part)

  # Of the two times that a person can mean, it is the one nearer to the other time.
  defp near?(%{time: [_new], old_time: [_old]}, _wish), do: true

  defp near?(_one_of_two, %{time: time, old_time: old}),
    do: Spoken.minutes_between(time, old) < div(@half_a_day, 2)

  defp time?(nil, nil, _part), do: true
  defp time?(nil, _said, _part), do: false
  defp time?(_time, nil, _part), do: false

  defp time?(time, said, part),
    do: (time.hour * 60 + time.minute) in said and part?(part, time)

  defp part?(nil, _time), do: true
  defp part?(:morning, %{hour: hour}), do: hour < 12
  defp part?(:afternoon, %{hour: hour}), do: hour in 12..18
  defp part?(:evening, %{hour: hour}), do: hour >= 16
  defp part?(:night, %{hour: hour}), do: hour >= 18 or hour < 6
  # "Seven tonight" is in the evening, and "three tonight" is after midnight.
  defp part?(:tonight, time), do: part?(:evening, time) or Spoken.night?(time)

  defp days?(%{day: nil, each: nil, do: [:cancel, :cancel_all]}, %{do: :cancel}), do: true

  defp days?(%{day: nil, each: nil, but: but}, wish) do
    each = if but, do: [[], :all], else: [[]]
    wish.from == nil and wish.each in each and wish.day == nil and wish.old_day == nil
  end

  defp days?(%{day: nil, each: each}, wish) do
    wish.from == nil and wish.day == nil and wish.old_day == nil and
      all_days(wish.each) == all_days(each)
  end

  # With no day, a new alarm rings the next time that it is so late. That is what "tonight" means too.
  defp days?(%{day: :today} = alarm, %{do: :set, day: nil} = wish),
    do: days?(%{alarm | day: nil}, wish)

  # A change can say it of the old day or of the new one.
  defp days?(%{day: day}, wish) do
    wish.from == nil and wish.each == [] and
      Enum.uniq(for one <- [wish.day, wish.old_day], one != nil, do: one) == [day]
  end

  defp all_days(:all), do: Enum.to_list(1..7)
  defp all_days(days), do: days

  defp but?(%{but: nil}, wish), do: wish.but == []

  defp but?(%{but: {day, said}}, wish) do
    case wish.but do
      [{^day, time}] -> time?(time, said, nil)
      _another_day_or_more -> false
    end
  end

  # ---- The words

  defp alarm(text) do
    with {:ok, moment, text} <- moment(text),
         {what, said} <- Enum.find_value(@patterns, &sentence(&1, text)),
         true <- says_when?(said["only_a_day"], moment),
         {:ok, minutes} <- whole_minutes(said["length"]) do
      {:ok,
       Map.merge(moment, %{
         do: what,
         time: minutes_of(said["time"]),
         old_time: minutes_of(said["old"]),
         minutes: minutes,
         instead?: said["instead"] not in [nil, ""]
       })}
    else
      _no_such_sentence -> :error
    end
  end

  # "Skip my alarm" is mostly about the next day only. So with no day, nobody knows whether it is for good.
  defp says_when?(nothing, _moment) when nothing in [nil, ""], do: true
  defp says_when?(_skip, %{day: day, each: each}), do: (day || each) != nil

  defp sentence({what, pattern}, text) do
    said = Regex.named_captures(pattern, text)
    if said, do: {what, said}
  end

  # The day, or some days, and the part of the day can stand anywhere.
  defp moment(text) do
    {days, text} = take(text, "D")
    {each, text} = take(text, "E")
    {parts, text} = take(text, "P")

    case {days, each, parts} do
      {days, each, parts} when length(days) + length(each) > 1 or length(parts) > 1 ->
        :error

      {days, each, parts} ->
        moment = %{day: day(days), each: some_days(each), part: part(parts)}
        {:ok, moment, text |> String.split() |> Enum.join(" ")}
    end
  end

  defp take(text, sign) do
    found = Regex.scan(~r/\b#{sign}(\w+)/, text, capture: :all_but_first)
    {List.flatten(found), String.replace(text, ~r/\b#{sign}\w+/, "")}
  end

  defp day([]), do: nil
  defp day(["today"]), do: :today
  defp day(["tomorrow"]), do: :tomorrow
  defp day([number]), do: String.to_integer(number)

  defp some_days([]), do: nil
  defp some_days(["all"]), do: :all
  defp some_days([numbers]), do: numbers |> String.graphemes() |> Enum.map(&String.to_integer/1)

  defp part([]), do: nil

  defp part([part]),
    do: Enum.find([:morning, :afternoon, :evening, :night, :tonight], &(to_string(&1) == part))

  # The same again for another time, or for another day at the same time.
  defp another(text, alarm) do
    with {:ok, moment, text} <- moment(text),
         %{} = said <-
           Regex.named_captures(~r/^#{@one}(?:(?:(?:at|for) )?(?<time>#{@time}))?$/, text),
         true <- alarm.minutes == nil and alarm.but == nil and :change not in alarm.do do
      time = minutes_of(said["time"])
      new? = said["new"] != ""
      days = if new? || moment.day || moment.each, do: moment, else: alarm

      %{
        alarm
        | do: if(new?, do: [:set], else: alarm.do),
          time: time || alarm.time,
          part: if(time == nil, do: moment.part || alarm.part, else: moment.part),
          day: days.day,
          each: days.each
      }
    else
      _it_is_no_alarm -> :error
    end
  end

  # "But not tomorrow", "but skip tomorrow" or "but tomorrow at six".
  defp exception([]), do: {:ok, nil}

  defp exception([text]) do
    with {:ok, moment, text} <- moment(text),
         day when day != nil <- one_day(moment) do
      case Regex.run(~r/^(?:not|skip|at (#{@time}))?$/, text) do
        [_not] -> {:ok, {day, nil}}
        [_at, time] -> {:ok, {day, minutes_of(time)}}
        nil -> :error
      end
    else
      _it_is_no_day -> :error
    end
  end

  defp one_day(%{day: nil, each: [day]}), do: {:each, day}
  defp one_day(%{day: day}), do: day

  defp rooms([], names), do: {:ok, Enum.uniq([nil, names.here])}
  defp rooms([room], _names) when room != nil, do: {:ok, [room]}
  defp rooms(_more_or_not_known, _names), do: :error

  defp minutes_of(nothing) when nothing in [nil, ""], do: nil
  defp minutes_of("X" <> minutes), do: [String.to_integer(minutes)]

  defp minutes_of("T" <> minutes) do
    minutes = String.to_integer(minutes)
    [minutes, minutes + @half_a_day]
  end

  # Claude can give no seconds, and no more than a day.
  defp whole_minutes(nothing) when nothing in [nil, ""], do: {:ok, nil}

  defp whole_minutes(seconds) do
    seconds = String.to_integer(seconds)
    if rem(seconds, 60) == 0 and seconds <= @a_day * 60, do: {:ok, div(seconds, 60)}, else: :error
  end

  # ---- The signs

  defp signs(words, names) do
    {words, rooms} = words |> Words.telling() |> without_rooms(names, "remind" in words)
    {in_signs(words), rooms}
  end

  defp in_signs(words) do
    words
    |> Enum.join(" ")
    |> String.replace(
      ~r/(?<!at |for |to |past )\b(?:(?:the|another) )?one (?=(?:for|at) )/,
      "N "
    )
    |> String.split()
    |> Lengths.digits()
    |> Enum.join(" ")
    |> times()
    |> days()
  end

  # What a reminder says can have a room too, eg in "Remind me at six to turn on the heater in the loft".
  defp without_rooms([], _names, _reminds?), do: {[], []}

  defp without_rooms([word | _others] = words, _names, true) when word in ~w(to that about),
    do: {words, []}

  defp without_rooms([word | others] = words, names, reminds?) do
    here = Enum.find(3..1//-1, &(Words.piece(Enum.take(words, &1)) == :here))
    room = if word == "in", do: Names.room(names, others)

    {room, others} =
      cond do
        here -> {[names.here], Enum.drop(words, here)}
        room -> {[elem(room, 0)], elem(room, 1)}
        true -> {[], others}
      end

    {words, rooms} = without_rooms(others, names, reminds?)
    {if(room == [], do: [word | words], else: words), room ++ rooms}
  end

  defp times(text) do
    text
    # "From ten to seven" has two times, and "ten to seven" is one.
    |> replace(~r/\bfrom (\d{1,2}) to\b/, fn [hour] -> "from #{clock(hour, 0)} to" end)
    |> String.replace(~r/\b(?:12 )?(?:noon|midday)\b/, "X#{@half_a_day}")
    |> String.replace(~r/\b(?:12 )?midnight\b/, "X0")
    |> replace(~r/\bhalf (?:past )?(\d{1,2})\b/, fn [hour] -> clock(hour, 30) end)
    |> replace(~r/\b(?:a )?quarter (past|to) (\d{1,2})\b/, fn
      ["past", hour] -> clock(hour, 15)
      ["to", hour] -> clock(hour, -15)
    end)
    # In "from 7:20 to 8", the "20 to 8" is no time.
    |> replace(
      ~r/(?<!:|\d )\b(\d{1,2}(?= minutes? (?:past|to))|(?:5|10|20|25)(?= (?:past|to)))(?: minutes?)? (past|to) (\d{1,2})\b/,
      fn
        [minutes, "past", hour] -> clock(hour, String.to_integer(minutes))
        [minutes, "to", hour] -> clock(hour, -String.to_integer(minutes))
      end
    )
    |> Lengths.signs()
    |> replace(~r/\b(\d{1,2})(?::(\d\d)| ([1-5]\d))?(?: oclock)?\b/, fn
      [hour] -> clock(hour, 0)
      [hour | minutes] -> clock(hour, minutes |> List.last() |> String.to_integer())
    end)
    |> replace(~r/\bT(\d+) ([ap])m\b/, fn
      [minutes, "a"] -> "X" <> minutes
      [minutes, "p"] -> "X#{String.to_integer(minutes) + @half_a_day}"
    end)
  end

  # The sign for a time. No clock has 25 hours, so that stays as it is, and no sentence has it.
  defp clock(hour, minutes) do
    case String.to_integer(hour) do
      hour when hour in 1..12 -> "T#{Integer.mod(hour * 60 + minutes, @half_a_day)}"
      hour when hour == 0 or hour in 13..23 -> "X#{Integer.mod(hour * 60 + minutes, @a_day)}"
      _no_hour -> "#{hour}:#{minutes}"
    end
  end

  defp days(text) do
    day = Enum.join(Day.names(), "|")
    part = Enum.join(@parts, "|")

    text
    |> String.replace(~r/\b(?:every|each) (#{part})\b/, "E1234567 P\\1")
    |> String.replace(~r/\btonight\b/, "today Ptonight")
    |> String.replace(~r/\bthis (#{part})\b/, "today P\\1")
    |> String.replace(~r/\b(today|tomorrow|#{day}) (#{part})\b/, "\\1 P\\2")
    |> String.replace(~r/\b(?:in the|at) (#{part})\b/, "P\\1")
    |> String.replace(~r/\b(?:(?:every|each) day|daily)\b/, "E1234567")
    |> String.replace(~r/\b(?:for good|for ?ever)\b/, "Eall")
    |> String.replace(~r/\b(?:from )?monday (?:to|through) friday\b/, "E12345")
    |> String.replace(~r/\b(?:on )?(?:(?:every|each) )?weekdays?\b/, "E12345")
    |> String.replace(~r/\b(?:(?:at|on|for) )?(?:(?:the|every|each) )?weekends?\b/, "E67")
    |> replace(~r/\b(?:on )?(?:(?:every|each) (#{day})|(#{day})s)\b/, fn days ->
      "E#{Day.number(List.last(days))}"
    end)
    |> replace(~r/\b(?:(?:on|for) )?(?:this )?(#{day})\b/, fn [day] -> "D#{Day.number(day)}" end)
    |> String.replace(~r/\b(?:for )?(today|tomorrow)s?\b/, "D\\1")
    # "On Saturdays and Sundays" are the days of one alarm.
    |> replace(~r/\b(E\d+(?: and E\d+)+)\b/, fn [days] ->
      "E#{~r/\d/ |> Regex.scan(days) |> List.flatten() |> Enum.uniq() |> Enum.sort() |> Enum.join()}"
    end)
  end

  # `String.replace/3` gives a function the whole match, and here it gets the pieces in it.
  defp replace(text, regex, new),
    do:
      String.replace(text, regex, fn all ->
        regex |> Regex.run(all, capture: :all_but_first) |> new.()
      end)
end
