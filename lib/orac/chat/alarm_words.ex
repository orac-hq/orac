defmodule Orac.Chat.AlarmWords do
  @moduledoc """
  What Orac says about alarms (`Orac.Alarms`), aloud and on a page. Claude reads the same words as the result of its call.

  A time goes as people say it, eg `"half past seven tomorrow morning"`. The room is there when the person needs it: for an
  alarm in another room, for a new or a changed one in a house with voice devices in several places, and when they ask which
  alarms are set.

  A person hears a sentence once, and they sleep by it. So it says what they have not said themselves, eg the day, how the
  alarm was before, and which others are still set. But nobody wants to hear the same thing twice. Results that differ only in
  their day become one sentence, and what is left is there only when no later wish of the same message changes it
  (`sentences/1`).

  Each result of `Orac.Alarms` needs a sentence here, and one that is missing ends the chat. `lines/1` shows nothing for a
  result that it does not know.
  """

  import Orac.Chat.Sentence

  alias Orac.{Alarms, Timers}
  alias Orac.Alarms.{Day, Ring, Spoken}
  alias Orac.Chat.{ClockWords, Words}

  # Nobody wants to hear more alarms than that.
  @most 5

  @months ~w(January February March April May June July August September October November December)

  @doc "What a line of the chat calls an alarm, in the place of a device."
  @spec name() :: String.t()
  def name, do: "Alarm"

  @doc "What a page shows of a change, eg `\"Set for seven tomorrow morning\"`, with the name of the room, or `nil`."
  @spec lines(Alarms.result()) :: [{room :: String.t() | nil, String.t()}]
  def lines({:set, alarm, notes}),
    do: [{alarm.room, "Set for #{rings(alarm)}#{but(alarm, instead(notes))}"}]

  def lines({:changed, alarm, before, notes}) do
    {different, stay} = new_and_old(alarm, before, notes)

    from =
      cond do
        same_days?(alarm, before) -> " from #{time_beside(before, alarm)}"
        same_time?(alarm, before) -> ""
        true -> " from #{rings(before)}"
      end

    still =
      if same_time?(alarm, before) and stay != [], do: ", and still #{these_days(stay)}", else: ""

    [{alarm.room, "Changed#{from} to #{rings(alarm)}#{different}#{still}"}]
  end

  def lines({:moved, %{days: days} = alarm, _each, days, _notes}),
    do: [{alarm.room, "Changed to #{time(alarm)}, only #{day(alarm)}"}]

  def lines({:moved, alarm, each, nil, notes}) do
    {different, _until_then} = new_and_old(alarm, whole(each, alarm, notes), notes)
    [{alarm.room, "Set for #{rings(alarm)}#{different}"}]
  end

  def lines({:moved, alarm, each, days, _notes}),
    do: lines({:set, alarm, []}) ++ [{each.room, without_the_day(each, days)}]

  def lines({:skipped, alarms, _others, _next}), do: for(alarm <- alarms, do: skipped(alarm))
  def lines({:cancelled, alarms, _next, _elsewhere}), do: Enum.map(alarms, &cancelled/1)
  def lines({:snoozed, seconds, room, _notes}), do: [{room, again(seconds)}]
  def lines({:stopped, true, _next}), do: [{nil, "Does not ring again"}]
  def lines({:rings_on, room, :not_again}), do: [{room, "Does not ring again"}]
  def lines({:rings_on, room, seconds}) when seconds != nil, do: [{room, again(seconds)}]
  def lines({:perhaps_rings, room, then, _alarms}), do: lines({:rings_on, room, then})
  def lines(_nothing_has_changed), do: []

  defp again(seconds), do: "Rings again in #{Timers.in_words(seconds)}"

  defp cancelled(alarm) do
    each = for day <- each_week(alarm), do: "on #{weekday_name(day)}s"
    {alarm.room, "Cancelled: #{rings(alarm)}#{but_in_words(single_days([alarm]) ++ each, [])}"}
  end

  defp skipped(%{each: []} = alarm), do: cancelled(alarm)
  defp skipped(alarm), do: {alarm.room, "Does not ring #{only_the_day(alarm)}"}

  @doc """
  What Orac asks before it changes an alarm, aloud or on a page, eg `"Set an alarm for seven in the morning, each weekday"`.
  `room` is the name of the room that the wish names, or `nil`. `now` is what the clock of the house shows: a time with a day
  has the same words as in the answer after a yes.
  """
  @spec wish(Alarms.wish(), room :: String.t() | nil, now :: NaiveDateTime.t()) :: String.t()
  def wish(%{do: :set, minutes: nil, each: days} = wish, room, now),
    do:
      "Set an alarm for #{wished(wish, now)}#{in_its_room(%{each: days, room: room})}#{different(wish)}"

  def wish(%{do: :set, minutes: minutes}, room, _now),
    do: "Set an alarm#{in_room(room)} that rings#{after_that(minutes)}"

  def wish(%{do: :change, old_time: time, old_day: day} = wish, room, now) do
    old = %{time: time, day: day, each: []}
    which = if time || day, do: " for #{wished(old, now)}", else: ""
    "Change the alarm#{which}#{in_room(room)} to #{new(wish, now)}"
  end

  def wish(%{do: :cancel, time: nil, day: nil, each: []}, room, _now),
    do: "Cancel the alarm#{in_room(room)}"

  def wish(%{do: :cancel, each: days} = wish, room, now),
    do:
      "Cancel the alarm for #{wished(wish, now)}#{in_its_room(%{each: days, room: room})}#{different(wish)}"

  def wish(%{do: :cancel_all, time: nil, day: nil, each: []} = wish, room, _now),
    do: "Cancel all alarms#{in_room(room)}#{different(wish)}"

  def wish(%{do: :cancel_all, each: days} = wish, room, now),
    do:
      "Cancel all alarms for #{wished(wish, now)}#{in_its_room(%{each: days, room: room})}#{different(wish)}"

  def wish(%{do: :stop}, room, _now), do: "Stop the alarm#{in_room(room)}"

  def wish(%{do: :snooze, minutes: minutes}, room, _now),
    do: "Set the alarm#{in_room(room)} to ring again#{after_that(minutes)}"

  @doc """
  The same for alarms in another room, which Orac has found, eg `"Cancel the alarm for seven tomorrow morning in Barn"`. So the person
  hears which ones these are.
  """
  @spec wish_for(Alarms.wish(), [Alarms.shown(), ...], now :: NaiveDateTime.t()) :: String.t()
  def wish_for(%{do: :cancel_all} = wish, alarms, now) do
    rooms = for alarm <- alarms, uniq: true, do: alarm.room
    # A voice device can also be in no room.
    wish(wish, if(nil not in rooms, do: Words.join(rooms)), now)
  end

  # "Stop the alarm" is about one that rings, and what it can take away is the next ring after a snooze.
  def wish_for(%{do: what} = wish, [alarm], _now) when what in [:cancel, :stop],
    do: "Cancel the alarm for #{rings(alarm)}#{in_its_room(alarm)}#{different(wish)}"

  # One can ring again after a snooze, while another one waits for its voice device.
  def wish_for(%{do: what}, [%{room: room} | _others] = alarms, _now)
      when what in [:cancel, :stop],
      do: "Cancel the alarms for #{alarms |> each_of(alarms) |> in_a_row("and")}#{in_room(room)}"

  def wish_for(%{do: :snooze, minutes: minutes}, [%{room: room} = alarm | others] = alarms, _now) do
    set =
      if others == [],
        do: "alarm for #{rings(alarm)}",
        else: "alarms for #{alarms |> each_of(alarms) |> in_a_row("and")}"

    "Change the #{set}#{in_room(room)} to ring#{after_that(minutes)}"
  end

  def wish_for(%{do: :change} = wish, [alarm], now) do
    each = if wish.each != alarm.each, do: wish.each, else: []
    new = new(%{wish | each: each}, now)
    "Change the alarm for #{rings(alarm)}#{in_its_room(alarm)} to #{new}"
  end

  defp new(%{only: only} = wish, now),
    do: wished(wish, now) <> if(only == false, do: " too", else: "") <> different(wish)

  # What the person says of single days, eg ", starting this Monday, but not tomorrow".
  defp different(%{do: what, from: :today} = wish) when what in [:cancel, :cancel_all],
    do: ", for good#{different(%{wish | from: nil})}"

  defp different(%{from: from, but: but} = wish) do
    out = for {day, nil} <- but, do: wished_on(day, from)

    at =
      for {day, %Time{} = time} <- but,
          do:
            "#{wished_on(day, from)} at #{time_beside(%{rings: time}, %{rings: wish.time || time})}"

    if(from, do: ", starting #{wished_on(from, nil)}", else: "") <> but_in_words(out, at)
  end

  defp wished_on({:each, day}, _from), do: "on #{weekday_name(day)}s"
  defp wished_on(%Date{} = date, _from), do: on(date)
  # After a first day, it is the one that comes then.
  defp wished_on(day, nil) when is_integer(day), do: "this #{weekday_name(day)}"
  defp wished_on(day, _from) when is_integer(day), do: "on #{weekday_name(day)}"
  defp wished_on(today_or_tomorrow, _from), do: to_string(today_or_tomorrow)

  defp after_that(nil), do: ""
  defp after_that(minutes), do: " in #{Timers.in_words(minutes * 60)}"

  defp wished(%{time: nil, day: nil, each: days}, _now), do: each_of_them(days)
  defp wished(%{time: nil, day: day}, _now), do: wished_day(day)

  defp wished(%{time: time, day: day, each: days}, now) do
    each = if days == [], do: "", else: ", #{each_of_them(days)}"
    wished_time(time, day, now) <> each
  end

  # At one in the morning, "seven tomorrow" is "seven this morning", and at ten in the evening, "three tonight" is "three tomorrow
  # morning".
  defp wished_time(time, nil, _now), do: time_and_part(%{rings: time})

  defp wished_time(time, day, now),
    do: time |> Spoken.once(day, now) |> Spoken.heard(now) |> moment()

  defp each_of_them(:all), do: "each of its days"
  defp each_of_them(days), do: "each #{days(days)}"

  defp wished_day(%Date{} = date), do: weekday(date)
  defp wished_day(number) when is_integer(number), do: weekday_name(number)
  defp wished_day(today_or_tomorrow), do: to_string(today_or_tomorrow)

  @doc "The sentences about what came of some wishes. There is none for an alarm that is not there, because Claude looks for it."
  @spec sentences([Alarms.result()]) :: [String.t()]
  def sentences(results) do
    new = for {:set, alarm, _notes} <- results, do: alarm
    runs = results |> Enum.map(&without_the_others(&1, results)) |> in_runs()

    # "Wake me at seven every day this week" finds the one of each weekday on each of these days.
    for {run, number} <- Enum.with_index(runs, 1),
        later = runs |> Enum.drop(number) |> Enum.concat(),
        sentence = of_a_run(run, later, new),
        uniq: true,
        do: sentence
  end

  # Beside another sentence about alarms, nobody needs to hear which others are set.
  defp without_the_others({:none_for, times, _alarms}, [_one, _another | _more]),
    do: {:none_for, times, []}

  defp without_the_others(result, _results), do: result

  # "No alarms this week" comes as one wish for each day, and the person wants to hear one sentence.
  defp in_runs(results) do
    results
    |> Enum.with_index()
    |> Enum.chunk_by(fn {result, number} -> only_the_day_differs(result) || number end)
    |> Enum.map(fn run -> for {result, _number} <- run, do: result end)
  end

  # What two results have in common when only their day is another one. It is `nil` for one that always stands alone.
  defp only_the_day_differs({kind, alarms, [], _next}) when kind in [:skipped, :no_alarm],
    do: {:no_alarm, in_rooms(alarms, " ")}

  defp only_the_day_differs({:set, %{each: []} = alarm, _notes}),
    do: {:set, time_and_part(alarm), elsewhere(alarm)}

  defp only_the_day_differs({:moved, %{days: days} = alarm, each, days, _notes}),
    do: {:moved, time_and_part(alarm), rings(each), in_its_room(alarm)}

  defp only_the_day_differs(_result), do: nil

  defp of_a_run([result], later, new), do: sentence(result, later, new)

  defp of_a_run([{:set, alarm, _notes} | _more] = run, _later, new) do
    notes = for {:set, alarm, notes} <- run, do: for(note <- notes, do: note(note, alarm, new))
    days = days_of(for {:set, alarm, _notes} <- run, do: alarm)
    words = "#{count(run)} alarms set#{elsewhere(alarm)} for #{time_and_part(alarm)}"
    in_all("#{words}: #{in_a_row(days, "and")}.", notes)
  end

  defp of_a_run([{:moved, alarm, _each, _days, _notes} | _more] = run, _later, _new) do
    {:moved, _alarm, each, _days, _notes} = List.last(run)
    alarms = for {:moved, alarm, _each, _days, _notes} <- run, do: alarm
    words = "Alarm changed to #{time_and_part(alarm)}#{elsewhere(alarm)}"
    days = alarms |> days_of() |> in_a_row("and")
    notes = for {:moved, _, _, _, notes} <- run, do: Enum.map(notes, &of_its_device/1)
    in_all("#{words}: #{days}. #{as_usual(each, alarms)}", notes)
  end

  defp of_a_run([{_kind, alarms, _others, _next} | _more] = run, later, _new) do
    days = days_of(for {_kind, [alarm | _more], _others, _next} <- run, do: alarm)
    days = in_a_row(days, "or")
    where = in_rooms(alarms, " ")

    gone =
      for {:skipped, alarms, _others, _next} <- run, alarm <- alarms, do: time_and_part(alarm)

    # A later wish can set another one for one of these days.
    case {Enum.all?(later, &(lines(&1) == [])), Enum.uniq(gone)} do
      {true, _gone} -> "No alarm#{where} #{days}.#{run |> List.last() |> elem(3) |> next()}"
      {false, []} -> "No alarm#{where} #{days}."
      {false, [time]} -> "The alarm for #{time}#{where} does not ring #{days}."
      {false, _several} -> "The alarms#{where} do not ring #{days}."
    end
  end

  defp days_of(alarms) do
    alarms
    |> Enum.uniq_by(& &1.days)
    |> Enum.sort_by(& &1.days)
    |> Enum.map(&only_the_day/1)
    |> at_most("days")
  end

  defp in_all(words, notes),
    do: Enum.join([words | notes |> Enum.concat() |> Enum.reject(&is_nil/1) |> Enum.uniq()], " ")

  # The wishes of one message come one after the other. What is left after this one counts only when no later one changes it.
  defp sentence({kind, _gone, _left, _next} = result, later, new)
       when kind in [:cancelled, :skipped, :no_alarm] do
    if Enum.all?(later, &(lines(&1) == [])), do: sentence(result, new), else: gone(result)
  end

  defp sentence(result, _later, new), do: sentence(result, new)

  # `new` has the ones that the person has set with this message. They know of these.
  defp sentence({:set, alarm, notes}, new) do
    begins = but(alarm, instead(notes), begins?: true)
    noted("Alarm set for #{rings(alarm)}#{elsewhere(alarm)}#{begins}.", notes, alarm, new)
  end

  defp sentence({:already, alarm, notes}, _new),
    do: noted("The alarm for #{in_full(alarm)} is set already#{but(alarm)}.", notes)

  # The person can have thought of another one. So they hear how it was before.
  defp sentence({:changed, alarm, before, notes}, new) do
    # Nobody has to hear when it begins, if it rings at the same time as before.
    same_time? = same_time?(alarm, before)
    {different, stay} = new_and_old(alarm, before, notes, begins?: not same_time?)

    words =
      cond do
        same_days?(alarm, before) ->
          "Alarm changed from #{time_beside(before, alarm)} to #{rings(alarm)}#{elsewhere(alarm)}"

        same_time? ->
          "The alarm for #{time_and_part(alarm)}#{elsewhere(%{alarm | each: []})} now rings each #{days(alarm.each)}" <>
            no_longer(before.each, Enum.flat_map([alarm | instead(notes)], & &1.each))

        true ->
          "The alarm for #{in_full(before)} is now for #{rings(alarm)}"
      end

    noted("#{words}#{different}.#{until_then(stay, alarm, before)}", notes, alarm, new)
  end

  # Only this day has another time.
  defp sentence({:moved, %{days: days} = alarm, each, days, notes}, _new) do
    words = "Alarm changed to #{rings(alarm)}#{elsewhere(alarm)}."
    noted("#{words} #{as_usual(each, [alarm])}", notes)
  end

  # The person did not name the day of the other one.
  defp sentence({:moved, alarm, %{each: []} = other, nil, notes}, _new) do
    words = "Alarm set for #{rings(alarm)}#{elsewhere(alarm)}."
    noted("#{words} The one for #{rings(other)} is still set.", notes)
  end

  defp sentence({:moved, %{each: [_ | _]} = alarm, each, nil, notes}, new) do
    {different, stay} =
      new_and_old(alarm, whole(each, alarm, notes), notes, begins?: true)

    noted(
      "Alarm changed to #{rings(alarm)}#{elsewhere(alarm)}#{different}.#{until_then(stay, alarm, each)} " <>
        "The other days stay at #{time_beside(each, alarm)}#{but(each)}.",
      notes,
      alarm,
      new
    )
  end

  defp sentence({:moved, alarm, each, days, notes}, new) do
    other = if days, do: without_the_day(each, days), else: "#{the_one_for(each)} stays as it is"
    noted("Alarm set for #{rings(alarm)}#{elsewhere(alarm)}. #{other}.", notes, alarm, new)
  end

  defp sentence({:alarms, [alarm], notes}, _new) do
    noted(
      "One alarm is set, for #{rings(alarm)}#{in_its_room(alarm)}#{but(alarm)}.",
      for({note, _this_one} <- notes, do: note)
    )
  end

  defp sentence({:alarms, [%{room: room} | _others] = alarms, notes}, _new) do
    {next, more} = Enum.split(alarms, @most)
    more = if more == [], do: [], else: ["#{Timers.number(length(more))} more"]
    place = if Enum.all?(alarms, &(&1.room == room)), do: in_room(room), else: ""

    each =
      for {alarm, words} <- Enum.zip(next, each_of(next, alarms)), do: words <> but(alarm)

    words = "#{count(alarms)} alarms are set#{place}: #{in_a_row(each ++ more, "and")}."
    Enum.join([words | notes |> Enum.map(&of_one_device/1) |> Enum.uniq()], " ")
  end

  defp sentence({:none_for, times, alarms}, _new),
    do: "No alarm is set for #{Words.times(times, "or")}.#{others_are_set(alarms)}"

  defp sentence({kind, alarms, [], next}, _new) when kind in [:skipped, :no_alarm],
    do: no_alarm(alarms) <> next(next)

  defp sentence({kind, [alarm | _more] = alarms, others, next}, _new)
       when kind in [:skipped, :no_alarm] do
    # The next one can be one of these.
    next = if next not in others, do: next(next), else: ""
    "#{do_not_ring(alarms)} #{still_set(others, alarm)}#{next}"
  end

  # The person knows of the days that they have left out.
  defp sentence({:cancelled, alarms, next, elsewhere} = result, _new) do
    known? = &(next.days in &1.except and time_and_part(next) == time_and_part(&1))

    if next != nil and Enum.any?(alarms, known?),
      do: gone(result),
      else: gone(result) <> what_is_left(next, elsewhere)
  end

  defp sentence({:snoozed, seconds, room, notes}, _new),
    do: noted("It rings again in #{Timers.in_words(seconds)}#{in_room(room)}.", notes)

  defp sentence({:stopped, true, next}, _new), do: "It does not ring again.#{next(next)}"
  defp sentence({:stopped, false, next}, _new), do: "The alarm has stopped.#{next(next)}"

  defp sentence({:nothing_rings, alarms}, _new), do: "No alarm rings now.#{are_set(alarms)}"

  defp sentence({:rings_on, room, then}, _new) do
    then =
      case then do
        nil -> ""
        :not_again -> ", and then not again"
        seconds -> ", and again in #{Timers.in_words(seconds)}"
      end

    "It rings until somebody stops it at the voice device#{in_room(room)}#{then}."
  end

  defp sentence({:perhaps_rings, room, then, alarms}, _new) do
    then =
      case then do
        nil -> are_set(alarms)
        :not_again -> " It does not ring again."
        seconds -> " It rings again in #{Timers.in_words(seconds)}."
      end

    "If it still rings, stop it at the voice device#{in_room(room)}.#{then}"
  end

  defp sentence({:which_days, alarm}, _new),
    do: asked(alarm, "only #{only_the_day(alarm)}, or each #{days(alarm.each)}?")

  defp sentence({:only_these_days, %{each: days} = alarm, each}, _new) do
    others = if each -- days == [], do: "still each #{days(days)}", else: "each #{days(days)} too"
    asked(alarm, "only each #{days(each)}, or #{others}?")
  end

  defp sentence({:for_good, [alarm]}, _new),
    do: asked(alarm, "only for a while, or for good?")

  defp sentence({:for_good, _several}, _new), do: "Only for a while, or for good?"

  defp sentence({:which, alarms}, _new) when length(alarms) > @most,
    do: "There are #{Timers.number(length(alarms))} alarms. Which one?"

  defp sentence({:which, alarms}, _new),
    do: "Which one: #{alarms |> each_of(alarms) |> in_a_row("or")}?"

  defp sentence({:which_room, rooms}, _new), do: "Which room: #{in_a_row(rooms, "or")}?"
  defp sentence({:not_there, _alarms}, _new), do: nil
  defp sentence(:none, _new), do: "No alarm is set."

  defp sentence({:error, :no_clock}, _new),
    do:
      "Orac does not know the time here, so it cannot set an alarm. Use the alarm of your phone."

  defp sentence({:error, :no_device}, _new),
    do: "Only a voice device can ring, and this home has none. Use the alarm of your phone."

  defp sentence({:error, {:none_in, room}}, _new),
    do: "There is no voice device in #{room}, so the alarm is not set."

  defp sentence({:error, :no_rooms}, _new),
    do: "The voice devices need a room in Home Assistant first, so the alarm is not set."

  defp sentence({:error, {:cannot, nil}}, _new),
    do: "The voice device cannot ring, so the alarm is not set."

  defp sentence({:error, {:cannot, room}}, _new),
    do: "The voice device in #{room} cannot ring, so the alarm is not set."

  defp sentence({:error, {:over, alarm}}, _new), do: "#{capital(rings(alarm))} is over already."

  defp sentence({:error, {:too_far, days}}, _new) do
    weeks = div(days, 7)
    far = if weeks < 52, do: "#{Timers.number(weeks)} weeks", else: "a year"
    "That is more than #{far} away, so nothing has changed."
  end

  defp sentence({:error, {:only_once, alarm}}, _new),
    do: "The alarm for #{in_full(alarm)} does not repeat, so nothing has changed."

  defp sentence({:error, :nothing_rang}, _new), do: "No alarm has just rung."

  defp sentence({:error, :not_kept}, _new),
    do: "Orac cannot write the alarms down, so nothing has changed."

  defp sentence({:error, :not_known}, _new),
    do: "The voice devices do not answer now, so the alarm is not set."

  defp sentence({:error, :no_answer}, _new), do: "The alarms do not answer now."
  defp sentence({:error, :perhaps_not_set}, _new), do: "The alarm may not be set."
  defp sentence({:error, :perhaps_not_changed}, _new), do: "The alarm may not have changed."

  @doc "What a person has to hear of an alarm that never rang."
  @spec missed({Alarms.shown(), Ring.why()}) :: String.t()
  def missed({alarm, why}),
    do: "The alarm for #{in_full(alarm)} did not ring, because #{because(why)}."

  defp because(:away), do: "its voice device did not answer"
  defp because(:cannot), do: "its voice device could not"
  defp because(:off), do: "Orac was not running then"
  defp because(:clock), do: "the clock of the house has changed"

  # What becomes of the other days, when only these have another time.
  defp as_usual(each, [alarm | _more] = alarms) do
    usual = time_beside(each, alarm)

    if Enum.all?(alarms, &(&1.days < each.days)),
      do: "From #{name_of_day(each)}, it rings at #{usual} again.",
      else: "On the other days, it rings at #{usual}."
  end

  # `new` are the ones that the same message has set.
  defp noted(words, notes, alarm \\ nil, new \\ []) do
    notes = for note <- notes, words = note(note, alarm, new), do: words
    Enum.join([words | notes], " ")
  end

  # Somebody with several alarms has to hear which one it is.
  defp asked(alarm, question),
    do: "The alarm for #{time_and_part(alarm)}#{elsewhere(%{alarm | each: []})}: #{question}"

  defp note({:others, others}, alarm, new),
    do: if(others -- new != [], do: still_set(others -- new, alarm))

  # The person does not expect these on that day. One that repeats is still set for its other days too.
  defp note({:still, others}, alarm, new) do
    {once, each} = Enum.split_with(others -- new, &(&1.each == []))
    one_alarm = &{&1.each, NaiveDateTime.to_time(&1.rings)}

    also =
      for [one | _others] = days <- each |> Enum.sort_by(one_alarm) |> Enum.chunk_by(one_alarm),
          do: "The one for #{time_beside(one, alarm)} is still set, also #{these_days(days)}."

    once =
      case Enum.map(once, &moment/1) do
        [] -> []
        [one] -> ["The one for #{one} is still set."]
        several -> ["The ones for #{in_a_row(several, "and")} are still set."]
      end

    if once ++ also != [], do: Enum.join(once ++ also, " ")
  end

  defp note(note, _alarm, _new), do: of_its_device(note)

  # It stands beside the days.
  defp of_its_device({:instead, _alarms}), do: nil

  defp of_its_device({:one_now, alarm}),
    do: "Another one was set for #{time(alarm)} already, so it is one alarm now."

  defp of_its_device(:away), do: "Its voice device does not answer now."
  defp of_its_device(:gone), do: "Its voice device is gone, so it cannot ring."

  defp of_its_device(:silent),
    do: "Its sound is off now, so Orac turns it on when the alarm rings."

  defp of_its_device({:late, why}), do: "It #{has_not_rung(why)}."

  defp of_its_device(:other_zone),
    do: "Orac has another time zone than Home Assistant, so it can ring at the wrong time."

  # The same when the person hears of several alarms.
  defp of_one_device({:away, %{room: room}}),
    do: "The voice device#{in_room(room)} does not answer now."

  defp of_one_device({:gone, %{room: room}}),
    do: "The voice device#{in_room(room)} is gone, so no alarm rings there."

  defp of_one_device({:silent, %{room: room}}),
    do:
      "The sound of the voice device#{in_room(room)} is off now, so Orac turns it on when the alarm rings."

  defp of_one_device({{:late, why}, alarm}),
    do: "The one for #{in_full(alarm)} #{has_not_rung(why)}."

  defp of_one_device({:other_zone, _alarm}),
    do: "Orac has another time zone than Home Assistant, so they can ring at the wrong time."

  # Its device can still answer, so nobody says of it that it did not.
  defp has_not_rung(:away),
    do: "has not rung yet, because its voice device does not answer"

  defp has_not_rung(why), do: "has not rung yet, because #{because(why)}"

  defp are_set([]), do: ""
  defp are_set([alarm]), do: " The one for #{in_full(alarm)} is still set#{but(alarm)}."
  defp are_set(alarms), do: " #{count(alarms)} are still set."

  # Behind "No alarm is set for seven", "Two are still set" could mean two for seven.
  defp others_are_set([_one, _another | _more] = alarms),
    do: " #{count(alarms)} others are still set."

  defp others_are_set(alarms), do: are_set(alarms)

  defp still_set(others, alarm) do
    case Enum.map(others, &time_beside(&1, alarm)) do
      [one] -> "The one for #{one} is still set."
      several -> "The ones for #{Words.join(several)} are still set."
    end
  end

  # The other one rings on the same day.
  defp time_beside(other, alarm),
    do: if(part(other) == part(alarm), do: time(other), else: time_and_part(other))

  # What has gone, without a word on what is left.
  defp gone({:cancelled, [alarm], _next, _elsewhere}),
    do: "Alarm for #{in_full(alarm)} cancelled.#{last_rings([alarm])}"

  defp gone({:cancelled, alarms, _next, _elsewhere}),
    do: "#{count(alarms)} alarms cancelled#{in_rooms(alarms, ", ")}.#{last_rings(alarms)}"

  defp gone({:skipped, alarms, _others, _next}), do: do_not_ring(alarms)
  defp gone({:no_alarm, alarms, _others, _next}), do: no_alarm(alarms)

  # The days that the person keeps. "Cancelled, but not on Monday" sounds right to somebody who only wants no alarm until Monday. So they
  # hear that this one is gone for good. One that keeps a day of each week goes on then, and it has a sentence of its own, because "They
  # still ring each Friday" is for all of them.
  defp last_rings(alarms) do
    stay = Enum.filter(alarms, &(&1.except != []))
    each_week? = Enum.any?(stay, &(each_week(&1) != []))
    sentence_of = fn alarm -> if each_week?, do: alarm.except, else: :all_of_them end

    for sentence <- stay |> Enum.map(sentence_of) |> Enum.uniq(), into: "" do
      some = Enum.filter(stay, &(sentence_of.(&1) == sentence))
      " #{who_still_rings(some, alarms)} #{until_when(some)}."
    end
  end

  defp who_still_rings([_it], [_and_no_other]), do: "It still rings"
  defp who_still_rings([one], _all), do: "The one for #{time_and_part(one)} still rings"
  defp who_still_rings(all, all), do: "They still ring"

  defp who_still_rings(some, _all),
    do: "The ones for #{some |> Enum.map(&time_and_part/1) |> Words.join()} still ring"

  defp until_when([one | _others] = alarms) do
    days = alarms |> single_days() |> at_most("days")

    case each_week(one) do
      [] -> "#{in_a_row(days, "and")}, and then no more"
      each -> in_a_row(days ++ ["each #{days(each)}"], "and")
    end
  end

  # After a cancel, `except` has the days on which an alarm still rings.
  defp each_week(%{except: stays}), do: for({:each, day} <- stays, do: day)

  defp single_days(alarms) do
    days =
      for alarm <- alarms, days when is_integer(days) <- alarm.except, do: on_the_day(alarm, days)

    days |> Enum.uniq_by(& &1.days) |> Enum.sort_by(& &1.days) |> Enum.map(&this_day/1)
  end

  defp do_not_ring([alarm]),
    do:
      "The alarm for #{time(alarm)}#{elsewhere(%{alarm | each: []})} does not ring #{day(alarm)}."

  defp do_not_ring([alarm | _more] = alarms),
    do: "#{count(alarms)} alarms#{in_rooms(alarms, " ")} do not ring #{only_the_day(alarm)}."

  defp no_alarm([alarm | _more] = alarms),
    do: "No alarm #{only_the_day(alarm)}#{in_rooms(alarms, " ")}."

  # A person hears it when Orac took the wrong one.
  defp what_is_left(nil, 0), do: " No alarm is set now."
  defp what_is_left(nil, 1), do: " One more is set in another room."

  defp what_is_left(nil, more),
    do: " #{capital(Timers.number(more))} more are set in other rooms."

  defp what_is_left(next, _elsewhere), do: next(next)

  defp next(nil), do: ""

  defp next(alarm),
    do: " The next one is at #{moment(alarm)}#{elsewhere(%{alarm | each: []})}."

  defp count(alarms), do: alarms |> length() |> Timers.number() |> capital()

  # ---- When and where an alarm rings

  # The same alarm on another day.
  defp on_the_day(alarm, days),
    do: %{alarm | rings: NaiveDateTime.add(alarm.rings, days - alarm.days, :day), days: days}

  defp without_the_day(each, days),
    do: "#{the_one_for(each)} does not ring #{this_day(on_the_day(each, days))}"

  defp the_one_for(%{each: days}), do: "The one for each #{days(days)}"

  # Whether only the time of the clock is another one.
  defp same_days?(%{each: []} = alarm, before), do: {[], alarm.days} == {before.each, before.days}
  defp same_days?(%{each: days}, before), do: days == before.each

  # Whether one that repeats only has other days.
  defp same_time?(%{each: [_ | _]} = alarm, %{each: [_ | _]} = before),
    do: time_and_part(alarm) == time_and_part(before)

  defp same_time?(_alarm, _before), do: false

  # A day that is gone wakes nobody. So the person always hears it.
  defp no_longer(before, now) do
    gone = before -- now
    if gone == [], do: "", else: ", and no longer each #{days(gone)}"
  end

  # The days on which one that repeats is different, eg ", starting tomorrow, but not this Friday". `instead` are the ones that ring then.
  # With `begins?`, the person hears the first day, except when only one day before it is different. So they notice at once when a word of
  # theirs got lost. With `:always`, they hear it in any case.
  defp but(alarm, instead \\ [], opts \\ [])
  defp but(%{each: [], except: []}, _instead, _opts), do: ""

  defp but(alarm, instead, opts) do
    {weekly, once} = Enum.split_with(instead, &(&1.each != []))
    first = first_of([alarm | weekly])
    out = for one <- [alarm | weekly], days <- one.except, do: on_the_day(one, days)
    {before, later} = out |> Enum.sort_by(& &1.days) |> Enum.split_with(&(&1.days < first.days))

    begins? =
      match?([_one, _another | _more], before) or opts[:begins?] == :always or
        (opts[:begins?] == true and before == [])

    out = if begins?, do: later, else: before ++ later
    not_on = for day <- out, not Enum.any?(once, &(&1.days == day.days)), do: this_day(day)
    at = for one <- once, do: "#{this_day(one)} at #{time_beside(one, alarm)}"

    Enum.map_join(weekly, &", and each #{days(&1.each)} at #{time_beside(&1, alarm)}") <>
      if(begins?, do: ", starting #{this_day(first)}", else: "") <>
      but_in_words(not_on, at)
  end

  defp but_in_words([], []), do: ""

  defp but_in_words(not_on, at) do
    not_on = if not_on == [], do: [], else: ["not #{not_on |> at_most("days") |> in_a_row("or")}"]
    ", but #{Enum.join(not_on ++ at_most(at, "times"), ", and ")}"
  end

  # Where only one is left, its day is as short as "on one more day".
  defp at_most(days, what) do
    case Enum.split(days, @most) do
      {_next, more} when length(more) < 2 -> days
      {next, more} -> next ++ ["on #{Timers.number(length(more))} more #{what}"]
    end
  end

  # What stands behind the days of the new one, and the ones that still ring as before. On several days before the first one, it stays at
  # the time that it had. That is one sentence, and not one for each day, and it needs the first day. One single day is only different.
  defp new_and_old(alarm, before, notes, opts \\ []) do
    {each, once} = notes |> instead() |> Enum.split_with(&(&1.each != []))
    as_before = Enum.filter(once, &rings_then?(before, &1))
    until_then = Enum.filter(as_before, &(&1.days < first_of([alarm | each]).days))

    case {same_time?(alarm, before), until_then} do
      {true, _some} ->
        {but(alarm, each ++ (once -- as_before), opts), as_before}

      {false, [_one, _another | _more]} ->
        {but(alarm, each ++ (once -- until_then), begins?: :always), until_then}

      {false, _one_or_none} ->
        {but(alarm, each ++ once, opts), []}
    end
  end

  # Whether one that repeats rings then too.
  defp rings_then?(%{each: each, except: out} = alarm, once) do
    time_and_part(alarm) == time_and_part(once) and
      Date.day_of_week(Day.of(once.rings)) in each and once.days not in out
  end

  # What only some days of an alarm have left of it, with these days: so it rang before.
  defp whole(each, alarm, notes),
    do: %{each | each: Enum.flat_map([each, alarm | instead(notes)], & &1.each)}

  defp until_then([], _alarm, _before), do: ""

  defp until_then(stay, alarm, before) do
    if same_time?(alarm, before),
      do: " It still rings #{these_days(stay)}.",
      else: " Until then, it stays at #{time_beside(before, alarm)}."
  end

  defp first_of(alarms), do: Enum.min_by(alarms, & &1.days)

  defp instead(notes), do: for({:instead, alarms} <- notes, alarm <- alarms, do: alarm)

  defp these_days(alarms),
    do: alarms |> Enum.map(&this_day/1) |> at_most("days") |> in_a_row("and")

  # Beside "each weekday", "on Friday" sounds like each Friday.
  defp this_day(alarm),
    do: alarm |> only_the_day() |> String.replace(~r/\Aon (\w+)\z/, "this \\1")

  # `among` are all that the person hears of together. When these are in several rooms, each one has its room.
  defp each_of(alarms, among) do
    several? = among |> Enum.uniq_by(& &1.room) |> length() > 1
    for alarm <- alarms, do: rings(alarm) <> if(several?, do: in_its_room(alarm), else: "")
  end

  # In the middle of a sentence. After the days, a voice has to stop for a moment.
  defp in_full(%{each: days} = alarm),
    do: rings(alarm) <> elsewhere(alarm) <> if(days == [], do: "", else: ",")

  defp elsewhere(%{here?: true}), do: ""
  defp elsewhere(alarm), do: in_its_room(alarm)

  # Somebody who hears of several at once has to know when they were somebody else's.
  defp in_rooms(alarms, before) do
    rooms = for %{here?: false, room: "" <> room} <- alarms, uniq: true, do: room
    if rooms == [], do: "", else: "#{before}in #{Words.join(rooms)}"
  end

  defp in_its_room(%{each: [_ | _], room: "" <> room}), do: ", in #{room}"
  defp in_its_room(%{room: room}), do: in_room(room)

  defp in_room(nil), do: ""
  defp in_room(room), do: " in #{room}"

  defp rings(%{each: []} = alarm), do: moment(alarm)
  defp rings(%{each: days} = alarm), do: "#{time_and_part(alarm)}, each #{days(days)}"

  defp moment(alarm), do: "#{time(alarm)} #{day(alarm)}"

  defp days([1, 2, 3, 4, 5]), do: "weekday"
  defp days([1, 2, 3, 4, 5, 6, 7]), do: "day"

  defp days(days) do
    case {Enum.to_list(1..7) -- days, in_one_run(days)} do
      {[the_other_one], _run} -> "day except #{weekday_name(the_other_one)}"
      {_others, [first, _, _ | _] = run} -> day_from_to(first, List.last(run))
      _several -> days |> Enum.map(&weekday_name/1) |> Words.join()
    end
  end

  defp day_from_to(first, last), do: "day from #{weekday_name(first)} to #{weekday_name(last)}"

  # The days in a row, eg Friday to Sunday, also over the end of the week. It is `nil` when there is a gap.
  defp in_one_run(days) do
    in_a_row? = fn run -> run |> Enum.chunk_every(2, 1, :discard) |> Enum.all?(&next_day?/1) end

    0..(length(days) - 1)
    |> Enum.map(&(Enum.drop(days, &1) ++ Enum.take(days, &1)))
    |> Enum.find(in_a_row?)
  end

  defp next_day?([day, next]), do: rem(day, 7) + 1 == next

  defp weekday_name(number), do: number |> Day.name() |> String.capitalize()

  # The day with its part, eg "tomorrow morning".
  defp day(%{rings: rings, days: days} = alarm) do
    case part(alarm) do
      nil -> only_the_day(alarm)
      part when days == 0 -> ClockWords.this(part)
      "night" when days == -1 -> "last night"
      part when days in -1..6 -> "#{only_the_day(alarm)} #{part}"
      part -> "#{ClockWords.in_the(part)} #{on(Day.of(rings))}"
    end
  end

  # Midnight is at the end of this day.
  defp only_the_day(%{rings: %{hour: 0, minute: 0}, days: 0}), do: "tonight"

  # At night and early in the morning, a person calls the same day "today", "tomorrow" and "the morning". So they hear its name.
  defp only_the_day(%{early?: true, days: 0} = alarm) do
    case part(alarm) do
      nil -> "today"
      part -> ClockWords.this(part)
    end
  end

  defp only_the_day(%{early?: true, days: 1, rings: rings}), do: on_the_weekday(rings)
  defp only_the_day(%{days: -1}), do: "yesterday"
  defp only_the_day(%{days: 0}), do: "today"
  defp only_the_day(%{days: 1}), do: "tomorrow"
  defp only_the_day(%{rings: rings, days: days}) when days in 2..6, do: on_the_weekday(rings)
  defp only_the_day(%{rings: rings}), do: on(Day.of(rings))

  # As in "from Thursday".
  defp name_of_day(alarm), do: alarm |> only_the_day() |> String.replace_prefix("on ", "")

  defp on_the_weekday(rings),
    do: "on #{rings |> Day.of() |> Date.day_of_week() |> weekday_name()}"

  # A day of another week.
  defp on(date), do: "on #{weekday(date)}"

  defp weekday(%{day: day, month: month} = date) do
    "#{weekday_name(Date.day_of_week(date))} the #{day}#{ending(day)} of #{Enum.at(@months, month - 1)}"
  end

  defp ending(day) when day in [1, 21, 31], do: "st"
  defp ending(day) when day in [2, 22], do: "nd"
  defp ending(day) when day in [3, 23], do: "rd"
  defp ending(_day), do: "th"

  defp time_and_part(%{rings: rings}), do: ClockWords.time_and_part(rings)
  defp part(%{rings: rings}), do: ClockWords.part(rings)
  defp time(%{rings: rings}), do: ClockWords.time(rings)
end
