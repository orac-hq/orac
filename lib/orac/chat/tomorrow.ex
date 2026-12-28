defmodule Orac.Chat.Tomorrow do
  @moduledoc """
  Which day a person means by "tomorrow" at night.

  Who has not slept yet calls the morning that comes "tomorrow", although by the clock it is today. Until four, `Orac.Alarms.Spoken` takes
  it that way. But in "Seven today, and eight tomorrow", it is the day after that one. On the wrong day, nothing wakes them.

  Where their words are plain, the app says which day it is (`days/3`). Beside that, each message of the night with "tomorrow"
  in it brings a line for Claude (`line/2`). Only Claude can hear that "I'm staying in bed today" is about the day that comes,
  and that "I was up early today" is not.
  """

  alias Orac.Alarms
  alias Orac.Alarms.Spoken
  alias Orac.Chat.Sentence

  @doc """
  What Claude has to know for a message with "tomorrow" in it, or `nil`. `now` is what the clock of the house shows.

  It is for each such message, not only for one about an alarm: "Good night. Will it rain tomorrow?" means the same day.

  Between four and seven, "tomorrow" is the next day (`Orac.Alarms.Spoken`), but not for somebody who only comes home then. A person who
  also speaks of today has two days in mind, so there Claude gets no line.
  """
  @spec line(text :: String.t(), now :: NaiveDateTime.t()) :: String.t() | nil
  def line(text, now) do
    said = Sentence.plain(text)
    today = NaiveDateTime.to_date(now)
    {day, next} = {name(today), name(Date.add(today, 1))}

    cond do
      not (said =~ "tomorrow") -> nil
      Spoken.night?(now) -> at_night(day, next)
      Spoken.early?(now) and not today?(said, today) -> early(day, next)
      true -> nil
    end
  end

  defp at_night(today, next) do
    "It is still night, and #{today} has just begun, so by the calendar tomorrow is #{next}. But mostly, a person calls the day " <>
      "that they have had \"today\", eg in \"This morning was hard\", \"I am going to bed late today\" or \"What a day today\", and " <>
      "the coming morning \"tomorrow\". Then tomorrow is #{today}: write tomorrow, as they say it, and alarm takes it that way. But " <>
      "when their today is the day that comes, eg in \"not today, but tomorrow\", \"I am off today\" or \"keep today's alarm, and " <>
      "cancel tomorrow's\", tomorrow is #{next}: write #{String.downcase(next)} then."
  end

  defp early(today, next) do
    "It is still early in the morning of #{today}. Has the person slept yet? If not, eg with \"Good night\", \"We just got home\" or " <>
      "\"I am only going to bed now\", they call #{today} \"tomorrow\": write #{String.downcase(today)} then. If they have just got " <>
      "up, or say nothing of it, tomorrow is #{next}."
  end

  @doc """
  The days that the person means in place of those in these wishes, which are all for one message. `said` are their words.

  "Seven today, and eight tomorrow" is for two days, so tomorrow is the second one. Claude writes "tonight" as today too, and that says
  nothing of another day. So the person's own words have to name today, and Claude has to have a wish for that day.
  """
  @spec days([Alarms.wish()], said :: String.t(), now :: NaiveDateTime.t()) ::
          %{Spoken.day() => Spoken.day()}
  def days(wishes, said, now) do
    said = Sentence.plain(said)
    today = NaiveDateTime.to_date(now)

    if Spoken.night?(now) and today?(said, today) and
         Enum.any?(wishes, &for_today?(&1, said, today)),
       do: %{tomorrow: Date.add(today, 1)},
       else: %{}
  end

  @doc "The wish with these days (`days/3`)."
  @spec on(Alarms.wish(), %{Spoken.day() => Spoken.day()}) :: Alarms.wish()
  def on(wish, days) do
    that = &Map.get(days, &1, &1)
    but = for {day, time} <- wish.but, do: {that.(day), time}
    %{wish | day: that.(wish.day), old_day: that.(wish.old_day), from: that.(wish.from), but: but}
  end

  defp today?(said, today),
    do: said =~ ~r/\b(?:today|this (?:morning|afternoon)|#{name(today)})s?\b/i

  # "At three tonight" is in the night, and not for the day. So an alarm of tonight needs a time that says more. And a wish with no day
  # says nothing: "What a long day today. Wake me at five for the baby, and at nine tomorrow."
  defp for_today?(wish, said, today) do
    from = if wish.do in [:set, :change], do: wish.from
    days = [{wish.day, wish.time}, {wish.old_day, wish.old_time}, {from, wish.time} | wish.but]

    Enum.any?(days, fn {day, time} ->
      day in ways(today, :today) and in_the_day?(time, said)
    end)
  end

  defp in_the_day?(nil, said), do: not (said =~ "tonight")
  defp in_the_day?(time, _said), do: not Spoken.night?(time)

  # All that a wish can have for this date.
  defp ways(date, word), do: [word, date, Date.day_of_week(date)]

  defp name(date), do: Calendar.strftime(date, "%A")
end
