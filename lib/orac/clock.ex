defmodule Orac.Clock do
  @moduledoc """
  The clock of the house.

  Inside Home Assistant OS, Orac gets the time zone from Home Assistant. On Docker, a person writes it into the variable `TZ`.
  With no such variable, it is the clock of the computer.
  """

  require Logger

  @doc "The time now."
  @spec now() :: NaiveDateTime.t()
  def now, do: NaiveDateTime.local_now()

  @doc "What this clock showed at that moment, or will show then."
  @spec at(DateTime.t()) :: NaiveDateTime.t()
  def at(moment) do
    moment
    |> DateTime.to_unix()
    |> :calendar.system_time_to_local_time(:second)
    |> NaiveDateTime.from_erl!()
  end

  @doc """
  The time zone of this clock, eg `"Europe/London"`, as `TZ` says it. With no `TZ`, only the distance from UTC is known, eg
  `"UTC+01:00"`. `here` is what this clock shows when it is `utc`.
  """
  @spec zone(set :: String.t(), here :: NaiveDateTime.t(), utc :: NaiveDateTime.t()) :: String.t()
  def zone(set \\ System.get_env("TZ", ""), here \\ now(), utc \\ NaiveDateTime.utc_now())

  # Two zones are 15 minutes apart at least, and the two clocks were not read at the same moment.
  def zone("", here, utc) do
    quarters = round(NaiveDateTime.diff(here, utc) / 900)
    distance = Time.add(~T[00:00:00], abs(quarters) * 15, :minute)
    "UTC#{if quarters < 0, do: "-", else: "+"}#{Calendar.strftime(distance, "%H:%M")}"
  end

  def zone(set, _here, _utc), do: set

  @doc """
  Says in the log when Home Assistant has another time zone than `TZ` says. The times that Orac says are probably wrong then,
  and on Docker that is easy to miss.
  """
  @spec compare(theirs :: String.t() | nil, set :: String.t()) :: :ok
  def compare(theirs, set \\ System.get_env("TZ", "")) do
    if theirs != nil and set not in ["", theirs] do
      Logger.warning(
        "The variable TZ says that the time zone is #{set}, and Home Assistant says #{theirs}. Orac goes by TZ"
      )
    end

    :ok
  end
end
