defmodule Orac.Clock do
  @moduledoc """
  The clock of the house.

  Inside Home Assistant OS, Orac gets the time zone from Home Assistant. On Docker, a person writes it into the variable `TZ`.
  With no such variable, it is the clock of the computer.

  A computer has a file for each time zone that it knows. For a name with no file, its clock shows UTC. Then Orac does not know the
  time of the house, and it must not take UTC for it.
  """

  require Logger

  @typedoc "The file with the time zone of the computer, and the folder with a file for each time zone."
  @type files :: %{here: Path.t(), zones: Path.t()}

  @files %{here: "/etc/localtime", zones: "/usr/share/zoneinfo"}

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
  The first moment at which this clock shows this time. In the night in which it goes forward, it jumps over an hour. For a time in
  that hour, it is the end of the jump. `to_utc` gives each moment at which it shows a time.
  """
  @spec moment(
          NaiveDateTime.t(),
          to_utc :: (:calendar.datetime() -> [:calendar.datetime()])
        ) :: DateTime.t()
  def moment(time, to_utc \\ &:calendar.local_time_to_universal_time_dst/1) do
    case time |> NaiveDateTime.to_erl() |> to_utc.() do
      [first | _an_hour_later] -> DateTime.from_naive!(NaiveDateTime.from_erl!(first), "Etc/UTC")
      [] -> moment(NaiveDateTime.add(%{time | second: 0}, 1, :minute), to_utc)
    end
  end

  @doc """
  The time zone of this clock, eg `"Europe/London"`, as `TZ` says it. When `TZ` has no such name, only the distance from UTC is known,
  eg `"UTC+01:00"`. It is `nil` when Orac does not know the time of the house. `here` is what this clock shows when it is `utc`.
  """
  @spec zone(set :: String.t(), here :: NaiveDateTime.t(), utc :: NaiveDateTime.t(), files()) ::
          String.t() | nil
  def zone(
        set \\ System.get_env("TZ", ""),
        here \\ now(),
        utc \\ NaiveDateTime.utc_now(),
        files \\ @files
      ) do
    cond do
      rule(set, files) != nil -> set
      known?(set, files) -> from_utc(here, utc)
      true -> nil
    end
  end

  # Two zones are 15 minutes apart at least, and the two clocks were not read at the same moment.
  defp from_utc(here, utc) do
    quarters = round(NaiveDateTime.diff(here, utc) / 900)
    distance = Time.add(~T[00:00:00], abs(quarters) * 15, :minute)
    "UTC#{if quarters < 0, do: "-", else: "+"}#{Calendar.strftime(distance, "%H:%M")}"
  end

  @doc "Whether Orac knows the time of the house. It does not when `TZ` has the name of a time zone that this computer has no file for."
  @spec known?(set :: String.t(), files()) :: boolean()
  def known?(set \\ System.get_env("TZ", ""), files \\ @files), do: ours(set, files) != nil

  @doc """
  Whether this clock goes by the time zone with this name. One zone can have several names, eg `Asia/Calcutta` and `Asia/Kolkata`, and
  some zones have the same clock. So it compares the rule for all years to come, eg `GMT0BST,M3.5.0/1,M10.5.0`, in the files of the two.
  """
  @spec goes_by?(zone :: String.t(), set :: String.t(), files()) :: boolean()
  def goes_by?(theirs, set \\ System.get_env("TZ", ""), files \\ @files),
    do: known?(set, files) and rule(theirs, files) == ours(set, files)

  # A computer reads `TZ` as the name of a time zone, as the path of its file, or as the rule itself. A colon can stand before it. With
  # no file for its own clock, it has UTC.
  defp ours("", files), do: last_line(files.here) || "UTC0"
  defp ours(":" <> set, files), do: ours(set, files)
  defp ours("/" <> _path = file, _files), do: last_line(file)
  defp ours(set, files), do: rule(set, files) || if(rule?(set), do: set)

  # A short name, and how far it is from UTC, eg `CET-1CEST,M3.5.0,M10.5.0/3`.
  defp rule?(set), do: set =~ ~r/^([[:alpha:]]{3,}|<[^>]+>)[+-]?\d/

  # UTC needs no file.
  defp rule("UTC", _files), do: "UTC0"

  defp rule(zone, files) do
    case Path.safe_relative(zone) do
      {:ok, path} -> last_line(Path.join(files.zones, path))
      :error -> nil
    end
  end

  defp last_line(file) do
    case File.read(file) do
      {:ok, bytes} -> bytes |> String.split("\n", trim: true) |> List.last()
      {:error, _reason} -> nil
    end
  end

  @doc """
  Says in the log when the times that Orac says are wrong: when this clock does not know its time zone, or when Home Assistant has
  another one. On Docker, that is easy to miss.
  """
  @spec compare(theirs :: String.t() | nil, set :: String.t(), files()) :: :ok
  def compare(theirs, set \\ System.get_env("TZ", ""), files \\ @files) do
    cond do
      not known?(set, files) ->
        Logger.error(
          "The variable TZ says that the time zone is #{set}, and this computer does not know that one. So its clock shows UTC. " <>
            "Orac sets no alarm until it knows the time"
        )

      theirs != nil and not goes_by?(theirs, set, files) ->
        Logger.warning("#{another(theirs, set)}. Orac goes by its own clock")

      true ->
        :ok
    end
  end

  defp another(theirs, ""),
    do: "There is no variable TZ, and Home Assistant says that the time zone is #{theirs}"

  defp another(theirs, set),
    do: "The variable TZ says that the time zone is #{set}, and Home Assistant says #{theirs}"
end
