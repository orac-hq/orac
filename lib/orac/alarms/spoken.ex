defmodule Orac.Alarms.Spoken do
  @moduledoc """
  What a person says of the time of an alarm, eg "seven", "tomorrow at eight" or "each weekday at half past six".

  Somebody who is still awake after midnight calls the next morning "tomorrow". And "tonight at one" is after midnight. So the night
  ends at four here. Orac says the day back, so the person hears which one it took.

  Each day here is the one of the person, also for an alarm at midnight (`Orac.Alarms.Day`).
  """

  alias Orac.Alarms.{Alarm, Day}

  @typedoc "A number is a day of the week, from 1 for Monday to 7 for Sunday."
  @type day :: :today | :tomorrow | 1..7 | Date.t()

  @typedoc """
  - `time`: what the clock shows.
  - `minutes`: how long from now, in place of a time.
  - `day`: the day, or `nil` when the person says none.
  - `each`: the days of the week on which it repeats.
  """
  @type words :: %{
          :time => Time.t() | nil,
          :minutes => pos_integer() | nil,
          :day => day() | nil,
          :each => [1..7],
          optional(atom()) => term()
        }

  @typedoc "The time it is, and the clock of the house: when it shows a time, and what it shows at a moment."
  @type clock :: %{
          :now => DateTime.t(),
          :moment => Alarm.moment(),
          :at => (DateTime.t() -> NaiveDateTime.t()),
          optional(atom()) => term()
        }

  @end_of_the_night 4

  # Until then, somebody can still be awake from the evening before.
  @morning 7

  # The evening before it, for an alarm that somebody moves over midnight.
  @evening 20

  # In minutes.
  @a_day 1_440

  @doc "When an alarm with these words rings. `{:over, time}` is one that would have been over by now."
  @spec rings(words(), clock()) :: {:ok, Alarm.rings()} | {:over, NaiveDateTime.t()}
  def rings(%{minutes: minutes}, clock) when minutes != nil,
    do: {:ok, {:at, DateTime.add(clock.now, minutes, :minute)}}

  def rings(%{each: [_ | _] = days, time: time}, _clock), do: {:ok, {:each, days, time}}

  def rings(%{time: time, day: day}, clock) do
    times = for date <- dates(day, time, here(clock)), do: Day.at(date, time)

    case Enum.find(times, &DateTime.after?(clock.moment.(&1), clock.now)) do
      nil -> {:over, hd(times)}
      time -> {:ok, {:once, time}}
    end
  end

  @doc """
  Whether an alarm with these words rings once, and within so many seconds. `here` is what the clock of the house shows now. In a night in
  which the clocks change, it can be an hour wrong.
  """
  @spec within?(words(), seconds :: pos_integer(), here :: NaiveDateTime.t()) :: boolean()
  def within?(%{time: nil, minutes: nil}, _seconds, _here), do: false

  def within?(words, seconds, here) do
    clock = clock_at(here)

    case rings(words, clock) do
      {:ok, {:at, at}} -> DateTime.diff(at, clock.now) <= seconds
      {:ok, {:once, time}} -> NaiveDateTime.diff(time, here) <= seconds
      _each_week_or_over -> false
    end
  end

  @doc """
  What the clock of the house shows when an alarm with this time and this day rings, also when that is over. `here` is as in `within?/3`.
  """
  @spec once(Time.t(), day(), here :: NaiveDateTime.t()) :: NaiveDateTime.t()
  def once(time, day, here) do
    case rings(%{minutes: nil, each: [], time: time, day: day}, clock_at(here)) do
      {:ok, {:once, rings}} -> rings
      {:over, rings} -> rings
    end
  end

  defp clock_at(here) do
    moment = &DateTime.from_naive!(&1, "Etc/UTC")
    %{now: moment.(here), moment: moment, at: &DateTime.to_naive/1}
  end

  @doc """
  What a person has to know of a time at which an alarm rings: in how many `days` that is, and whether the day needs its name now
  (`early?/1`).
  """
  @spec heard(rings :: NaiveDateTime.t(), here :: NaiveDateTime.t()) :: %{
          rings: NaiveDateTime.t(),
          days: integer(),
          early?: boolean()
        }
  def heard(rings, here),
    do: %{rings: rings, days: rings |> Day.of() |> Date.diff(here), early?: early?(here)}

  @doc "What the clock of the house shows now."
  @spec here(clock()) :: NaiveDateTime.t()
  def here(clock), do: clock.at.(clock.now)

  @doc "What it shows when the alarm rings next."
  @spec next(Alarm.t(), clock()) :: NaiveDateTime.t()
  def next(alarm, clock), do: alarm |> Alarm.next(clock.moment) |> clock.at.()

  @doc "What it shows each time that the alarm rings."
  @spec time(Alarm.t(), clock()) :: Time.t()
  def time(%{rings: {:each, _days, time}}, _clock), do: time
  def time(alarm, clock), do: alarm |> next(clock) |> NaiveDateTime.to_time()

  @doc """
  The day that the person means, on which this alarm rings. It is `nil` when it rings on none of those, or when somebody has taken that
  day out.
  """
  @spec day_of(Alarm.t(), day(), clock()) :: Date.t() | nil
  def day_of(alarm, day, clock) do
    date = with_each_day(alarm, day, clock)
    if date not in alarm.except, do: date
  end

  @doc "The day that the person means, when somebody has taken it out of this alarm. Else it is `nil`."
  @spec left_out(Alarm.t(), day(), clock()) :: Date.t() | nil
  def left_out(alarm, day, clock) do
    date = with_each_day(alarm, day, clock)
    if date in alarm.except, do: date
  end

  # The day that the person means, if nobody had taken any out. So "No alarm on Friday" means the same Friday when they say it twice.
  defp with_each_day(alarm, day, clock) do
    day
    |> dates_that_come(time(alarm, clock), here(clock))
    |> Enum.find(&rings_on?(alarm, &1, clock))
  end

  defp rings_on?(%{rings: {:each, days, time}, since: since}, date, clock) do
    at = clock.moment.(Day.at(date, time))

    Date.day_of_week(date) in days and DateTime.after?(at, since) and
      DateTime.after?(at, clock.now)
  end

  defp rings_on?(alarm, date, clock), do: alarm |> next(clock) |> Day.of() == date

  @doc "The day that the person means, when no alarm rings on it."
  @spec date(day(), clock()) :: Date.t()
  def date(day, clock), do: day |> dates_that_come(~T[12:00:00], here(clock)) |> hd()

  @doc "Whether it is still night at this time of the clock. Then \"tomorrow\" alone is the morning that comes."
  @spec night?(Time.t() | NaiveDateTime.t()) :: boolean()
  def night?(time), do: time.hour < @end_of_the_night

  @doc """
  Whether it is so early that nobody can be sure which day a person calls "tomorrow". Somebody who is still awake at half past four can
  mean the morning that comes. So the person hears the name of the day then.
  """
  @spec early?(NaiveDateTime.t()) :: boolean()
  def early?(time), do: time.hour < @morning

  @doc """
  Whether the alarm rings at this time of the clock. In the night in which the clock goes forward, it does not show each time. Then the
  alarm has the time that somebody has set, and also the one that the clock shows when it rings.
  """
  @spec at?(Alarm.t(), Time.t(), clock()) :: boolean()
  def at?(%{rings: rings} = alarm, time, clock) do
    times = [next(alarm, clock) | set_for(rings)]
    Enum.any?(times, &({&1.hour, &1.minute} == {time.hour, time.minute}))
  end

  defp set_for({:each, _days, time}), do: [time]
  defp set_for({:once, time}), do: [time]
  defp set_for({:at, _so_long_from_the_wish}), do: []

  @doc """
  The times that a person can mean with this one, when they speak of an alarm that is there. "Seven" can be the one in the evening too.
  "19:00" is never the one in the morning, except when they have only said "seven" (`either_half?`).
  """
  @spec can_mean(Time.t(), either_half? :: boolean()) :: [Time.t(), ...]
  def can_mean(time, either_half?) do
    if either_half? or time.hour <= 12,
      do: [time, Time.add(time, 12, :hour)],
      else: [time]
  end

  @doc """
  The day of an alarm that rings at `before`, when it gets another time of the clock. It stays on its day. But an evening and the hours
  after midnight are one night, so half past eleven on Saturday can become half past midnight, and that is on Sunday.
  """
  @spec day_at(before :: NaiveDateTime.t(), Time.t()) :: Date.t()
  def day_at(before, time) do
    days =
      case {part(before), part(time)} do
        {:evening, :night} -> 1
        {:night, :evening} -> -1
        _the_same_day -> 0
      end

    before |> Day.of() |> Date.add(days)
  end

  # Midnight ends the evening.
  defp part(time) do
    cond do
      time.hour >= @evening or Day.midnight?(time) -> :evening
      night?(time) -> :night
      true -> :day
    end
  end

  @doc """
  The new time of an alarm that rings at `at`, or has just rung then, with its day, when it is still to come on the same day. Else it is
  `nil`. After a ring at eight in the evening, half past eight is in the evening too, so it can be 12 hours later than `time`. After one
  at midnight, the next day has begun.
  """
  @spec later_that_day(Time.t(), at :: NaiveDateTime.t(), clock()) :: {Date.t(), Time.t()} | nil
  def later_that_day(time, at, clock) do
    nearer = nearer(time, at |> after_midnight() |> NaiveDateTime.to_time())
    [time, nearer] |> still_that_day(at, clock) |> List.first()
  end

  @doc """
  Of these times, the one that the clock shows next, when that is still on the day of such an alarm. It comes with its day. Else it is
  `nil`. After a ring at seven in the morning, "twelve" is noon, and after one at nine in the evening, it is midnight.
  """
  @spec next_that_day([Time.t()], at :: NaiveDateTime.t(), clock()) ::
          {Date.t(), Time.t()} | nil
  def next_that_day(times, at, clock) do
    times
    |> still_that_day(at, clock)
    |> Enum.min_by(fn {day, time} -> Day.at(day, time) end, NaiveDateTime, fn -> nil end)
  end

  defp still_that_day(times, at, clock) do
    for time <- times,
        day = at |> after_midnight() |> day_at(time),
        words = %{minutes: nil, each: [], time: time, day: day},
        match?({:ok, _rings}, rings(words, clock)),
        do: {day, time}
  end

  defp after_midnight(at),
    do: if(Day.midnight?(at), do: NaiveDateTime.add(at, 1, :minute), else: at)

  @doc "This time of the clock or the one 12 hours later: the one that is nearer to `other`."
  @spec nearer(Time.t(), other :: Time.t()) :: Time.t()
  def nearer(time, other),
    do: Enum.min_by([time, Time.add(time, 12, :hour)], &minutes_between(&1, other))

  @doc "How far apart these times of the clock are, by the shorter way. From 23:50 to 00:10, it is 20 minutes."
  @spec minutes_between(Time.t(), Time.t()) :: 0..720
  def minutes_between(time, other) do
    minutes = abs(Time.diff(time, other, :minute))
    min(minutes, @a_day - minutes)
  end

  # The days on which an alarm that is set can ring. At night, "tomorrow" is only the morning that comes. If Orac took the one after it,
  # a person could lose a day that they never named.
  defp dates_that_come(:tomorrow, _time, %{hour: hour} = here) when hour < @end_of_the_night,
    do: [day(here, 0)]

  defp dates_that_come(day, time, here), do: dates(day, time, here)

  # The days that a person can mean. The first one that is still to come counts.
  defp dates(nil, _time, here), do: [day(here, 0), day(here, 1)]
  defp dates(%Date{} = date, _time, _here), do: [date]

  # The night of today, so the clock can show the next date then.
  defp dates(:today, %{hour: hour} = time, here) when hour < @end_of_the_night,
    do: for(days <- 0..1, do: here |> day(days) |> NaiveDateTime.new!(time) |> Day.of())

  defp dates(:today, _time, here), do: [day(here, 0)]

  defp dates(:tomorrow, _time, %{hour: hour} = here) when hour < @end_of_the_night,
    do: [day(here, 0), day(here, 1)]

  defp dates(:tomorrow, _time, here), do: [day(here, 1)]

  # Today, and the same day of the next week.
  defp dates(weekday, _time, here),
    do: for(days <- 0..7, date = day(here, days), Date.day_of_week(date) == weekday, do: date)

  defp day(here, days), do: here |> NaiveDateTime.to_date() |> Date.add(days)
end
