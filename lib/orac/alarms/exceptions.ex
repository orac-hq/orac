defmodule Orac.Alarms.Exceptions do
  @moduledoc """
  The days on which an alarm that repeats is different, when the person says so in the same sentence, eg "each weekday at seven, but not
  tomorrow", "but tomorrow at six", "but at eight on Fridays" or "starting on Monday".

  An alarm has only one time of the clock. So it leaves such a day out, and another alarm rings then, if one has to. It is the same with
  the days before the first one.

  On such a day, it rings at the time that the person names. When they name none, a new alarm does not ring then, and one that is set
  already stays as it was: "Change it to eight, but not tomorrow" lets it ring at the old time tomorrow.
  """

  alias Orac.Alarms
  alias Orac.Alarms.{Alarm, Spoken}

  @typedoc "One day, or a day of each week, with the time at which it rings then, or `nil` when the person names none."
  @type but :: {Spoken.day() | {:each, 1..7}, Time.t() | nil}

  @typedoc """
  - `new`: the new alarm without these days. After it, there is one for each other time that a day of each week has.
  - `beside`: what rings only once, on such a day.
  - `left`: what is left of the old alarm, or `nil`.
  """
  @type plan :: %{new: [Alarm.t()], beside: [Alarm.t()], left: Alarm.t() | nil}

  # In days. Until the first one, the old alarm still has to ring, and that is one more alarm for each day.
  @most_until_then 14

  # Nobody plans a new one for a later day.
  @a_year 366

  @doc """
  What comes of a wish with such days. `new` is the alarm as it would be without them, or `nil` when one only goes. `old` is the one that
  changes or goes, or `nil`. The wish has the days of the week in `each`, and never `:all`.

  `{:over, time}` is a time of the person that is over, and `:too_far` gives the most days until the first one.
  """
  @spec plan(new :: Alarm.t() | nil, old :: Alarm.t() | nil, Alarms.wish(), Spoken.clock()) ::
          {:ok, plan()} | {:over, NaiveDateTime.t()} | {:error, {:too_far, pos_integer()}}
  def plan(new, old, wish, clock) do
    {weekly, single} = wish |> named() |> Enum.split_with(&match?({{:each, _day}, _time}, &1))
    {days, week} = weekly |> week(wish.each, new, old) |> Map.pop(:new, [])
    {days_left, others} = Map.pop(week, :old, [])

    # The days that somebody has taken out of the old one stay out. A new one rings on each day that the person names.
    out = if wish.do == :set, do: [], else: old.except

    others =
      for {time, days} <- Enum.sort_by(others, &elem(&1, 0), Time),
          do: %{like(new || old, {:each, days, time}, clock) | except: out}

    news = on_days(new, days) ++ others
    alarms = news ++ List.wrap(old)
    most = if old in [nil | news], do: @a_year, else: @most_until_then

    with {:ok, first} <- first_day(wish.from, alarms, most, clock),
         {:ok, named} <- single_days(single, alarms, first, clock) do
      then = first |> as_it_was(news, clock) |> Map.merge(named) |> what_rings(old, clock)
      left = old |> on_days(days_left) |> Enum.filter(&stays?(&1, then, weekly, clock))

      beside =
        for {date, rings} <- then,
            ring <- rings,
            not Enum.any?(news ++ left, &(ring(&1, date, clock) == ring)),
            do: like(new || old, {:once, ring}, clock)

      without = fn alarms -> Enum.map(alarms, &without(&1, then, clock)) end
      {:ok, %{new: without.(news), beside: beside, left: List.first(without.(left))}}
    end
  end

  # With no time, a new alarm does not ring on such a day, and each other one stays as it was then.
  defp named(%{do: :set, but: but}), do: for({day, time} <- but, do: {day, time || :none})
  defp named(%{but: but}), do: but

  # In the same place.
  defp like(alarm, rings, clock),
    do: %Alarm{rings: rings, device: alarm.device, room: alarm.room, since: clock.now}

  # ---- The days of the week

  # The days of the week for each alarm: the new one, the old one, and each other time of the clock.
  defp week(weekly, each, new, old) do
    named =
      Enum.group_by(weekly, fn {{:each, day}, _} -> day end, fn {_each_week, time} -> time end)

    rings =
      for day <- 1..7,
          time <- times(day, named, each, new),
          alarm = whose(time, old_time(day, old), time_of(new)),
          uniq: true,
          do: {alarm, day}

    Enum.group_by(rings, &elem(&1, 0), &elem(&1, 1))
  end

  # `nil` is for the time that it had, and that is also so on a day that the wish is not about.
  defp times(day, named, each, new) do
    cond do
      is_map_key(named, day) -> named[day]
      day not in each -> [nil]
      new == nil -> []
      true -> [time_of(new)]
    end
  end

  defp whose(:none, _old_time, _new_time), do: nil
  defp whose(nil, nil, _new_time), do: nil
  defp whose(nil, old_time, new_time), do: whose(old_time, old_time, new_time)
  defp whose(new_time, _old_time, new_time), do: :new
  defp whose(old_time, old_time, _new_time), do: :old
  defp whose(time, _old_time, _new_time), do: time

  defp old_time(day, %{rings: {:each, days, time}}), do: if(day in days, do: time)
  defp old_time(_day, _once_or_none), do: nil

  defp time_of(%{rings: {:each, _days, time}}), do: time
  defp time_of(_once_or_none), do: nil

  defp on_days(nil, _days), do: []
  defp on_days(%{rings: {:each, _days, _time}}, []), do: []

  defp on_days(%{rings: {:each, _, time}} = alarm, days),
    do: [%{alarm | rings: {:each, days, time}}]

  defp on_days(once, _days), do: [once]

  # ---- The single days

  defp first_day(nil, _alarms, _most, _clock), do: {:ok, nil}

  # "Starting on Tuesday" is today only while one of them can still ring today.
  defp first_day(day, alarms, most, clock) do
    rings =
      for alarm <- alarms, {_ok_or_over, at} = at(day, Spoken.time(alarm, clock), clock), do: at

    first = rings |> Enum.min(NaiveDateTime) |> NaiveDateTime.to_date()

    if Date.diff(first, Spoken.here(clock)) > most,
      do: {:error, {:too_far, most}},
      else: {:ok, first}
  end

  # On each day before the first one, it stays as it was. It is the same today, when the new time is over there: somebody who says "Change
  # it to six" at half past six still counts on the one for seven.
  defp as_it_was(first, news, clock) do
    today = clock |> Spoken.here() |> NaiveDateTime.to_date()
    over? = news != [] and not Enum.any?(news, &ring(&1, today, clock))
    first = Enum.max([first || today, if(over?, do: Date.add(today, 1), else: today)], Date)
    Map.new(Date.range(today, Date.add(first, -1), 1), &{&1, [nil]})
  end

  # The times of each one that the person names.
  defp single_days(single, alarms, first, clock) do
    days =
      for {day, time} <- single, do: on_its_day(day, time, alarms, from_then(day, first, clock))

    case Enum.find(days, &match?({:over, _time}, &1)) do
      nil -> {:ok, days |> Enum.reject(&is_nil/1) |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))}
      over -> over
    end
  end

  # "From next week on, but not on Wednesday" is not about the Wednesday of this week.
  defp from_then(day, first, clock) when is_integer(day) and first != nil do
    begins = clock.moment.(NaiveDateTime.new!(first, ~T[00:00:00]))
    %{clock | now: Enum.max([begins, clock.now], DateTime)}
  end

  defp from_then(_day, _first, clock), do: clock

  # The day is the one of the alarm. For an alarm in the evening, half past midnight is after that evening, as in
  # `Orac.Alarms.Spoken.day_at/2`. But "tomorrow at eleven in the evening" is never the evening before.
  defp on_its_day(day, time, alarms, clock) do
    usual =
      for alarm <- alarms, date = Spoken.day_of(alarm, day, clock), do: ring(alarm, date, clock)

    case {Enum.min(usual, NaiveDateTime, fn -> nil end), time} do
      {nil, none} when none in [nil, :none] ->
        nil

      {usual, none} when none in [nil, :none] ->
        {NaiveDateTime.to_date(usual), none}

      {nil, time} ->
        with {:ok, at} <- at(day, time, clock), do: {NaiveDateTime.to_date(at), at}

      {usual, time} ->
        date = NaiveDateTime.to_date(usual)
        then = Enum.max([date, Spoken.day_at(usual, time)], Date)
        with {:ok, at} <- at(then, time, clock), do: {date, at}
    end
  end

  defp at(day, time, clock) do
    with {:ok, {:once, at}} <-
           Spoken.rings(%{minutes: nil, each: [], day: day, time: time}, clock),
         do: {:ok, at}
  end

  # ---- What rings on such a day

  defp what_rings(days, old, clock) do
    for {date, times} <- Enum.sort_by(days, &elem(&1, 0), Date) do
      {date, for(time <- times, ring = ring_then(time, old, date, clock), uniq: true, do: ring)}
    end
  end

  defp ring_then(:none, _old, _date, _clock), do: nil
  defp ring_then(nil, old, date, clock), do: ring(old, date, clock)
  defp ring_then(at, _old, _date, _clock), do: at

  defp ring(nil, _date, _clock), do: nil

  defp ring(alarm, date, clock) do
    if Spoken.day_of(alarm, date, clock) != nil,
      do: NaiveDateTime.new!(date, Spoken.time(alarm, clock))
  end

  # One that rings only once goes, except when it is on a day that stays as it was.
  defp stays?(%{rings: {:each, _days, _time}}, _then, _weekly, _clock), do: true

  defp stays?(once, then, weekly, clock) do
    ring = Spoken.next(once, clock)
    date = NaiveDateTime.to_date(ring)

    case List.keyfind(then, date, 0) do
      {_date, rings} -> ring in rings
      nil -> {{:each, Date.day_of_week(date)}, nil} in weekly
    end
  end

  defp without(%{rings: {:each, _days, _time}} = alarm, then, clock) do
    out = for {date, rings} <- then, ring = ring(alarm, date, clock), ring not in rings, do: date
    %{alarm | except: alarm.except ++ out}
  end

  defp without(once, _then, _clock), do: once
end
