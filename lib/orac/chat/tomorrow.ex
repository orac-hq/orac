defmodule Orac.Chat.Tomorrow do
  @moduledoc """
  Which day a person means by "tomorrow" at night.

  Who has not slept yet calls the morning that comes "tomorrow", although by the clock it is today. Until four, `Orac.Alarms.Spoken` takes
  it that way. But in "Seven today, and eight tomorrow", it is the day after that one. On the wrong day, nothing wakes them.

  Where their words are plain, the app says which day it is (`days/3`). For the others, there is a line for Claude (`line/2`). Only Claude
  can hear that "I'm staying in bed today" is about the day that comes, and that "I was up early today" is not.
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
  The days that the person means in place of those in these wishes, which are all for one message. `messages` are their words in this
  conversation, the newest first.

  - "Seven today, and eight tomorrow" is for two days, so tomorrow is the second one. Claude writes "tonight" as today too, and that
    says nothing of another day. So the person's own words have to name today.
  - "Wake me at three tonight, and at eight tomorrow" names no day but tomorrow. So that is the morning that comes, also when Claude
    gives the day after it.
  """
  @spec days([Alarms.wish()], messages :: [String.t(), ...], now :: NaiveDateTime.t()) ::
          %{Spoken.day() => Spoken.day()}
  def days(wishes, messages, now) do
    [said | _before] = messages = Enum.map(messages, &Sentence.plain/1)
    today = NaiveDateTime.to_date(now)
    next = Date.add(today, 1)

    cond do
      not Spoken.night?(now) -> %{}
      today?(said, today) and Enum.any?(wishes, &for_today?(&1, today)) -> %{tomorrow: next}
      only_tomorrow?(wishes, messages, today) -> Map.from_keys(ways(next, :tomorrow), :tomorrow)
      true -> %{}
    end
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

  # "At three tonight" is in the night, and not for the day. For "nine this morning", Claude often gives no day. And "Cancel all but
  # Friday's for good" says nothing of today, but it has today as its first day.
  defp for_today?(wish, today) do
    new? = wish.do == :set and wish.each == [] and wish.time != nil
    day = if new?, do: wish.day || :today, else: wish.day
    from = if wish.do in [:set, :change], do: wish.from
    days = [{day, wish.time}, {wish.old_day, wish.old_time}, {from, wish.time} | wish.but]

    Enum.any?(days, fn {day, time} ->
      day in ways(today, :today) and (time == nil or not Spoken.night?(time))
    end)
  end

  # "The day after" and "on Thursday" are other days. An alarm that goes from today to tomorrow does not stay on its day. And who says
  # "tomorrow" once more can mean that Orac has taken the wrong one.
  defp only_tomorrow?(wishes, [said | before] = messages, today) do
    next = today |> Date.add(1) |> name()

    said =~ "tomorrow" and not (said =~ ~r/\b(?:after|next|following|#{next}s?)\b/i) and
      not Enum.any?(wishes, &(&1.old_day in ways(today, :today))) and
      not Enum.any?(before, &(&1 =~ "tomorrow")) and
      not Enum.any?(messages, &today?(&1, today))
  end

  # All that a wish can have for this date.
  defp ways(date, word), do: [word, date, Date.day_of_week(date)]

  defp name(date), do: Calendar.strftime(date, "%A")
end
