defmodule Orac.Chat.AlarmCall do
  @moduledoc """
  Reads what Claude wants of an alarm. `Orac.Chat.Prompt` tells Claude how to write it.

  When something does not fit, Claude gets a sentence that says what to give instead.
  """

  alias Orac.Alarms

  @wishes [:set, :list, :change, :cancel, :cancel_all, :stop, :snooze]
  @days ~w(monday tuesday wednesday thursday friday saturday sunday)
  @each_day Enum.to_list(1..7)

  # In minutes. For a longer time, a person says the time of the clock.
  @a_day 1_440

  @doc "What Claude can want of an alarm."
  @spec wishes() :: [atom()]
  def wishes, do: @wishes

  @doc "The days of the week, as Claude writes them."
  @spec days() :: [String.t()]
  def days, do: @days

  @doc "The wish in the input of a call. `room` is the id of the room that it names, or `nil`."
  @spec read(map(), room :: String.t() | nil) :: {:ok, Alarms.wish()} | {:error, String.t()}
  def read(input, room) do
    with {:ok, what} <- what(input["do"]),
         {:ok, time} <- time(input["time"]),
         {:ok, old_time} <- time(input["old_time"]),
         {:ok, minutes} <- minutes(input["minutes"]),
         {:ok, day} <- day(input["day"]),
         {:ok, old_day} <- day(input["old_day"]),
         {:ok, each} <- each(input["every"]),
         {:ok, only} <- only(input["only"]) do
      whole(%{
        do: what,
        time: time,
        old_time: old_time,
        day: day,
        old_day: old_day,
        each: each,
        only: only,
        minutes: minutes,
        room: room,
        these: nil
      })
    end
  end

  @doc """
  Whether the first wish has to come before the other one, because its alarm has the time that the other one gives. "All of them a quarter
  of an hour later" moves the one for seven onto the next one. If that one did not go first, the two would be one.
  """
  @spec before?(Alarms.wish(), Alarms.wish()) :: boolean()
  def before?(%{do: :cancel} = wish, other), do: meet?({wish.time, its_day(wish)}, new(other))
  def before?(%{do: :change} = wish, other), do: meet?({wish.old_time, its_day(wish)}, new(other))
  def before?(_it_takes_no_single_one, _other), do: false

  # The time and the day that an alarm gets.
  defp new(%{do: :change} = wish), do: {wish.time || wish.old_time, wish.day || its_day(wish)}
  defp new(_no_alarm_gets_any), do: {nil, nil}

  defp its_day(%{old_day: old_day, day: day, each: each}), do: old_day || day || each

  # The times say it. With no time, the days do.
  defp meet?({time, _day}, {new_time, _new_day}) when time != nil and new_time != nil,
    do: time == new_time

  defp meet?({_time, day}, {_new_time, new_day}), do: day not in [[], :all] and day == new_day

  defp what(word) do
    case Enum.find(@wishes, &(to_string(&1) == word)) do
      nil -> {:error, "Give `do` as one of: #{Enum.join(@wishes, ", ")}."}
      what -> {:ok, what}
    end
  end

  defp time(nil), do: {:ok, nil}

  defp time(text) do
    with "" <> text <- text,
         {:ok, time} <- Time.from_iso8601(String.pad_leading(text, 5, "0") <> ":00") do
      {:ok, time}
    else
      _no_time -> {:error, "Give a time as a clock with 24 hours shows it, eg \"07:00\"."}
    end
  end

  defp minutes(nil), do: {:ok, nil}

  defp minutes(count) when is_number(count) and count >= 1 and count <= @a_day,
    do: {:ok, round(count)}

  defp minutes(_too_many_or_none),
    do: {:error, "Give `minutes` as a number from 1 to #{@a_day}."}

  defp day(nil), do: {:ok, nil}
  defp day("today"), do: {:ok, :today}
  defp day("tomorrow"), do: {:ok, :tomorrow}
  defp day("all"), do: {:ok, :all}
  defp day(day) when day in @days, do: {:ok, number(day)}

  defp day(day) do
    with "" <> date <- day, {:ok, date} <- Date.from_iso8601(date) do
      {:ok, date}
    else
      _no_day ->
        {:error,
         "Give `day` as today, tomorrow, a day of the week, eg \"monday\", a date, eg \"2027-01-31\", or \"all\"."}
    end
  end

  defp each(nil), do: {:ok, []}

  defp each(days) when is_list(days) do
    if Enum.all?(days, &(&1 in @days)),
      do: {:ok, days |> Enum.map(&number/1) |> Enum.uniq() |> Enum.sort()},
      else: no_days()
  end

  defp each(_no_list), do: no_days()

  defp no_days,
    do: {:error, "Give `every` as a list of days of the week, eg [\"monday\", \"tuesday\"]."}

  defp only(only) when only in [nil, true, false], do: {:ok, only}
  defp only(_no_answer), do: {:error, "Give `only` as true or false."}

  defp number(day), do: Enum.find_index(@days, &(&1 == day)) + 1

  # ---- Whether it is enough, and whether all of it means something

  # Claude does not know on which days an alarm repeats. So "all" is each of these, and for a new one it is each day of the week.
  defp whole(%{old_day: :all} = wish), do: whole(%{wish | old_day: nil, day: wish.day || :all})

  defp whole(%{do: what, day: :all, each: each} = wish) do
    each =
      cond do
        what == :set and each == [] -> @each_day
        what in [:change, :cancel] and each in [[], @each_day] -> :all
        true -> each
      end

    whole(%{wish | day: nil, each: each})
  end

  # "On Fridays" is each Friday, and not only the next one.
  defp whole(%{do: what, day: day, each: [day]} = wish) when what in [:set, :change, :cancel],
    do: whole(%{wish | day: nil})

  # Else one of the two gets lost, eg tomorrow in "Wake me at seven tomorrow, and each Friday".
  defp whole(%{do: what, day: day, old_day: old_day, each: [_ | _]})
       when what in [:set, :change] and (day != nil or old_day != nil),
       do:
         {:error,
          "Give `day` for one day, or `every` for the days of the week on which it repeats, and not both. For both, make two calls."}

  defp whole(%{do: what, minutes: minutes}) when minutes != nil and what not in [:set, :snooze],
    do: {:error, "Only set and snooze take `minutes`."}

  defp whole(%{do: :set, time: nil, minutes: nil}),
    do: {:error, "Say when it rings: give `time`, or `minutes` from now on."}

  defp whole(%{do: :set, minutes: minutes} = wish) when minutes != nil do
    if wish.time || wish.day || wish.each != [],
      do: {:error, "Give `minutes` alone, or the time and the day without it."},
      else: {:ok, wish}
  end

  defp whole(%{do: :snooze, time: time}) when time != nil,
    do: {:error, "Snooze takes `minutes`. For a time of the clock, set a new alarm."}

  defp whole(%{do: :change, time: nil, day: nil, each: each}) when each in [[], :all],
    do: {:error, "Say what is new: give `time`, `day` or `every`."}

  # Else the person hears that this alarm is set already, and nothing of the new time.
  defp whole(%{do: :change, time: time, old_time: time, day: nil, old_day: nil, each: each})
       when each in [[], :all],
       do:
         {:error,
          "You gave the same time twice. `time` is the new one, and `old_time` is the one that the alarm has now."}

  # The one that a person wants to lose has only one time and one day.
  defp whole(%{do: :cancel} = wish),
    do: {:ok, %{wish | time: wish.time || wish.old_time, day: wish.day || wish.old_day}}

  defp whole(wish), do: {:ok, wish}
end
