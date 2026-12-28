defmodule Orac.Chat.ClockWords do
  @moduledoc """
  A time of the clock as people say it, to the minute, eg `"ten past seven in the evening"`.

  The app says each time in these words, and Claude gets the time of now in them for a person who speaks. With only the
  digits, it names the wrong quarter of an hour aloud. The evening begins at six here, and the night at ten. Noon and midnight
  need no part of the day.
  """

  alias Orac.Timers

  @typedoc "What has an hour and a minute, eg a `NaiveDateTime`."
  @type time :: %{
          :hour => Calendar.hour(),
          :minute => Calendar.minute(),
          optional(atom()) => term()
        }

  @doc "The time with its part of the day. Noon and midnight need none."
  @spec time_and_part(time()) :: String.t()
  def time_and_part(time) do
    case part(time) do
      nil -> time(time)
      part -> "#{time(time)} #{in_the(part)}"
    end
  end

  @doc "Eg `\"in the morning\"`, and `\"at night\"`."
  @spec in_the(part :: String.t()) :: String.t()
  def in_the("night"), do: "at night"
  def in_the(part), do: "in the #{part}"

  @doc "The part of today, eg `\"this morning\"`, and `\"tonight\"`."
  @spec this(part :: String.t()) :: String.t()
  def this("night"), do: "tonight"
  def this(part), do: "this #{part}"

  @doc "The part of the day, or `nil` for noon and for midnight."
  @spec part(time()) :: String.t() | nil
  def part(%{hour: hour, minute: 0}) when hour in [0, 12], do: nil
  def part(%{hour: hour}) when hour < 12, do: "morning"
  def part(%{hour: hour}) when hour < 18, do: "afternoon"
  def part(%{hour: hour}) when hour < 22, do: "evening"
  def part(_time), do: "night"

  @doc "The time alone, eg `\"ten past seven\"`."
  @spec time(time()) :: String.t()
  def time(%{hour: 0, minute: 0}), do: "midnight"
  def time(%{hour: 12, minute: 0}), do: "noon"
  def time(%{hour: hour, minute: 0}), do: hour(hour)
  def time(%{hour: hour, minute: 15}), do: "quarter past #{hour(hour)}"
  def time(%{hour: hour, minute: 30}), do: "half past #{hour(hour)}"
  def time(%{hour: hour, minute: 45}), do: "quarter to #{hour(hour + 1)}"

  def time(%{hour: hour, minute: minute}) when minute < 30,
    do: "#{minutes(minute)} past #{hour(hour)}"

  def time(%{hour: hour, minute: minute}), do: "#{minutes(60 - minute)} to #{hour(hour + 1)}"

  defp hour(hour) when rem(hour, 12) == 0, do: "twelve"
  defp hour(hour), do: Timers.number(rem(hour, 12))

  # "Ten past seven", but "seven minutes past seven".
  defp minutes(1), do: "one minute"
  defp minutes(count) when rem(count, 5) == 0, do: Timers.number(count)
  defp minutes(count), do: "#{Timers.number(count)} minutes"
end
