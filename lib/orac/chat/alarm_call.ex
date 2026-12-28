defmodule Orac.Chat.AlarmCall do
  @moduledoc """
  Reads what Claude wants of an alarm, and makes a wish for `Orac.Alarms` of it. `Orac.Chat.Prompt` tells Claude how to write
  it.

  A wrong wish costs a person their sleep, and the smaller Claude, which answers a voice, can put a day or a time into the
  wrong field. So this module checks each field alone, and then all of them together: whether it is enough, and whether each
  part of it means something. What does not fit changes no alarm. Claude gets a sentence that says what to give instead.

  Claude does not know on which days an alarm repeats. So it can give "all" as the day. For a new alarm, that is each day of
  the week, and for one that is there, each of its own days. Which alarm a wish means, only `Orac.Alarms` finds out.

  For a change here: a new field goes into `@words` too, because `same?/2` compares only those. And `whole/1` makes a wish
  simpler step by step, so the order of its clauses counts.
  """

  alias Orac.Alarms
  alias Orac.Alarms.Day

  @wishes [:set, :list, :change, :cancel, :cancel_all, :stop, :snooze]
  @days Day.names()
  @each_day Enum.to_list(1..7)

  # In minutes. For a longer time, a person says the time of the clock.
  @a_day 1_440

  # What a wish says of its alarm. With `:only` and `:these`, a person only answers a question of the app about the same one.
  @words [:time, :old_time, :day, :old_day, :each, :from, :but, :minutes, :room]

  @doc "What Claude can want of an alarm."
  @spec wishes() :: [atom()]
  def wishes, do: @wishes

  @doc "The wish in the input of a call. `what` is one of `wishes/0`, and `room` is the id of the room that it names, or `nil`."
  @spec read(what :: atom(), map(), room :: String.t() | nil) ::
          {:ok, Alarms.wish()} | {:error, String.t()}
  def read(what, input, room) do
    with {:ok, time} <- time(input["time"]),
         {:ok, old_time} <- time(input["old_time"]),
         {:ok, minutes} <- minutes(input["minutes"]),
         {:ok, day} <- day(input["day"]),
         {:ok, old_day} <- day(input["old_day"]),
         {:ok, each} <- each(input["every"]),
         {:ok, from} <- one_day(input["first_day"]),
         {:ok, but} <- but(input["except"]),
         {:ok, only} <- only(input["only"]) do
      %{
        do: what,
        time: time,
        old_time: old_time,
        day: day,
        old_day: old_day,
        each: each,
        from: from,
        but: but,
        only: only,
        minutes: minutes,
        room: room,
        either_half?: false,
        until: [],
        times: [],
        these: nil
      }
      |> with_nothing_new()
      |> with_exceptions()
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

  @doc """
  Whether a person says the same again with the other wish. Often they leave something out in one of the two sentences. To cancel all
  alarms is for each single one too.
  """
  @spec same?(Alarms.wish(), Alarms.wish()) :: boolean()
  def same?(%{do: :cancel}, %{
        do: :cancel_all,
        time: nil,
        day: nil,
        each: [],
        from: nil,
        but: [],
        room: nil
      }),
      do: true

  def same?(%{do: what} = wish, %{do: what} = other) do
    Enum.all?(@words, fn word ->
      case {Map.fetch!(wish, word), Map.fetch!(other, word)} do
        {same, same} -> true
        {nothing, value} when nothing in [nil, []] -> can_be_missing?(what, word, value)
        {value, nothing} when nothing in [nil, []] -> can_be_missing?(what, word, value)
        _two_values -> false
      end
    end)
  end

  def same?(_wish, _another_kind), do: false

  # With no day, a new alarm rings today or tomorrow. A person can want one for another day too, so that is not the same.
  defp can_be_missing?(:cancel_all, _word, _value), do: false
  defp can_be_missing?(_what, :room, _room), do: true
  defp can_be_missing?(:set, :day, day), do: day in [:today, :tomorrow]
  defp can_be_missing?(:change, word, _value), do: word in [:old_time, :old_day]
  defp can_be_missing?(:cancel, word, _value), do: word in [:time, :day, :each]
  defp can_be_missing?(:snooze, :minutes, _minutes), do: true
  defp can_be_missing?(_what, _word, _value), do: false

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
  defp day(day) when day in @days, do: {:ok, Day.number(day)}

  defp day(day) do
    with "" <> date <- day, {:ok, date} <- Date.from_iso8601(date) do
      {:ok, date}
    else
      _no_day ->
        {:error,
         "Give `day` as today, tomorrow, a day of the week, eg \"monday\", a date, eg \"2027-01-31\", or \"all\"."}
    end
  end

  defp one_day("all"), do: {:error, "Give `first_day` and each day in `except` as one day."}
  defp one_day(day), do: day(day)

  # The days that are different, each with its time or with none.
  defp but(nil), do: {:ok, []}

  # The smaller Claude writes that when it has the day in the wrong place: "All of them except tomorrow's" with tomorrow as `day`. Then
  # just this alarm would go.
  defp but([]) do
    {:error,
     "`except` was empty. Give each day that is different there, and not in `day`. When no day is different, leave `except` out."}
  end

  defp but(days) when is_list(days) do
    read = Enum.map(days, &different/1)
    Enum.find(read, {:ok, for({:ok, day} <- read, do: day)}, &match?({:error, _why}, &1))
  end

  defp but(_no_list), do: no_exceptions()

  # Only a day of the week can come each week.
  defp different(%{"day" => day} = entry) do
    with {:ok, day} when day != nil <- one_day(day),
         {:ok, time} <- time(entry["time"]) do
      if entry["each_week"] == true and is_integer(day),
        do: {:ok, {{:each, day}, time}},
        else: {:ok, {day, time}}
    else
      {:ok, nil} -> no_exceptions()
      trouble -> trouble
    end
  end

  defp different(_no_day), do: no_exceptions()

  defp no_exceptions do
    {:error,
     "Give `except` as a list of days, eg [{\"day\": \"tomorrow\", \"each_week\": false}], and with a time when it rings at " <>
       "another time then."}
  end

  defp each(nil), do: {:ok, []}

  defp each(days) when is_list(days) do
    if Enum.all?(days, &(&1 in @days)),
      do: {:ok, days |> Enum.map(&Day.number/1) |> Enum.uniq() |> Enum.sort()},
      else: no_days()
  end

  defp each(_no_list), do: no_days()

  defp no_days,
    do: {:error, "Give `every` as a list of days of the week, eg [\"monday\", \"tuesday\"]."}

  defp only(only) when only in [nil, true, false], do: {:ok, only}
  defp only(_no_answer), do: {:error, "Give `only` as true or false."}

  # ---- Whether it is enough, and whether all of it means something

  # What goes away gets no new time and no new day. So the old ones say which one it is, also for "all my alarms for seven". If they got
  # lost, each alarm would go.
  defp with_nothing_new(%{do: what} = wish) when what in [:cancel, :cancel_all] do
    %{
      wish
      | time: wish.time || wish.old_time,
        old_time: nil,
        day: wish.day || wish.old_day,
        old_day: nil
    }
  end

  defp with_nothing_new(wish), do: wish

  defp with_exceptions(%{from: nil, but: []} = wish), do: whole(wish)

  # Only one that repeats has days that can be different.
  defp with_exceptions(%{do: what})
       when what not in [:set, :change, :cancel, :cancel_all],
       do: {:error, "Only set, change, cancel and cancel_all take `first_day` and `except`."}

  defp with_exceptions(%{do: what, day: day, old_day: old_day, minutes: minutes})
       when day not in [nil, :all] or old_day not in [nil, :all] or minutes != nil do
    with_them =
      if what in [:set, :change],
        do: "give `every` with them, and no `day`",
        else: "give no `day` with them"

    {:error,
     "`first_day` and `except` are for an alarm that repeats: #{with_them}. For one day alone, give only `day`."}
  end

  defp with_exceptions(%{do: :set, each: [], day: nil}),
    do:
      {:error,
       "`first_day` and `except` are for an alarm that repeats: give `every` too. For one day alone, give only `day`."}

  defp with_exceptions(%{do: :change, time: nil}),
    do:
      {:error,
       "With `first_day` or `except`, a change needs the new `time`. For other days, make the change without these first."}

  defp with_exceptions(wish) do
    with :ok <- only_days(wish),
         {:ok, wish} <- wish |> with_no_end() |> on_all_days() |> whole(),
         do: with_a_day_left(wish)
  end

  # "All of them except the one for nine" names an alarm, and no new time. If Orac took it for one, this alarm would go too.
  defp only_days(%{do: what, but: but}) when what in [:cancel, :cancel_all] do
    if Enum.all?(but, &match?({_day, nil}, &1)),
      do: :ok,
      else:
        {:error,
         "For cancel and cancel_all, `except` takes only days, and no `time`: the alarm stays as it is then. To keep one alarm by its " <>
           "time, look at the list, and cancel each other one."}
  end

  defp only_days(_one_with_a_new_time), do: :ok

  # "For good" says that it goes on with no end, and so does a first day.
  defp with_no_end(%{do: what, from: nil, day: :all} = wish) when what in [:cancel, :cancel_all],
    do: %{wish | from: :today}

  defp with_no_end(wish), do: wish

  # Nobody says "but not tomorrow" of one day. So this is about each of its days, and the app does not ask which ones.
  defp on_all_days(%{do: what, each: [], day: nil, time: time} = wish)
       when what in [:change, :cancel] or (what == :cancel_all and time != nil),
       do: %{wish | each: :all}

  defp on_all_days(wish), do: wish

  defp with_a_day_left(%{do: :set, each: each, but: but} = wish) do
    if each -- for({{:each, day}, _time} <- but, do: day) == [],
      do:
        {:error,
         "That leaves no day on which it rings. Make one call for each time, with its days in `every`."},
      else: {:ok, wish}
  end

  defp with_a_day_left(wish), do: {:ok, wish}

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

  # These are all of its days, so it is each alarm.
  defp whole(%{do: :cancel_all, day: nil, each: @each_day} = wish),
    do: whole(%{wish | each: if(wish.time, do: :all, else: [])})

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

  defp whole(wish), do: {:ok, wish}
end
