defmodule Orac.Alarms.Day do
  @moduledoc """
  The day of an alarm, as people call it, and what the clock of the house shows then.

  For people, midnight is the end of a day: "midnight on Friday" is in the night from Friday to Saturday, and "midnight tonight" is still to
  come. The clock shows the next date then. So Orac keeps the day of the person, and each such day goes through here on its way to the
  clock and back.
  """

  # The first one has the number 1, as `Date.day_of_week/1` gives it.
  @names ~w(monday tuesday wednesday thursday friday saturday sunday)

  @doc "The days of the week in small letters, from Monday on."
  @spec names() :: [String.t(), ...]
  def names, do: @names

  @doc "The number of the day with this name, from 1 for \"monday\" to 7 for \"sunday\"."
  @spec number(name :: String.t()) :: 1..7
  def number(name), do: Enum.find_index(@names, &(&1 == name)) + 1

  @doc "The name of the day with this number, in small letters."
  @spec name(1..7) :: String.t()
  def name(number), do: Enum.at(@names, number - 1)

  @doc "What the clock shows at this time of that day."
  @spec at(Date.t(), Time.t()) :: NaiveDateTime.t()
  def at(day, time) do
    date = if midnight?(time), do: Date.add(day, 1), else: day
    NaiveDateTime.new!(date, time)
  end

  @doc "The day of an alarm that rings when the clock shows that."
  @spec of(NaiveDateTime.t()) :: Date.t()
  def of(rings) do
    date = NaiveDateTime.to_date(rings)
    if midnight?(rings), do: Date.add(date, -1), else: date
  end

  @doc "Whether people call this time of the clock midnight."
  @spec midnight?(Time.t() | NaiveDateTime.t()) :: boolean()
  def midnight?(time), do: {time.hour, time.minute} == {0, 0}
end
