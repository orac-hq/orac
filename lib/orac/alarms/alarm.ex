defmodule Orac.Alarms.Alarm do
  @moduledoc """
  An alarm, eg for seven tomorrow morning, or for half past six on each weekday.

  It keeps the time of the clock, and not the moment at which it rings. So it is right after the clocks change, and after a
  person gives Orac another time zone. Only one that rings so long from now keeps the moment, eg in nine minutes.

  - `id`: what no other alarm has. A new one gets it when it is in the file.
  - `rings`: when it rings.
  - `except`: the days on which one that repeats does not ring, as people call them (`Orac.Alarms.Day`).
  - `device`: the voice device that rings, by its ID in Home Assistant.
  - `room`: the id of its room, or `nil` when nobody knows it.
  - `snooze?`: whether it is the second ring of another one, because the person wanted some more minutes.
  - `since`: all that was before this moment is over.
  """

  alias Orac.Alarms.Day
  alias Orac.Clock
  alias Orac.HomeAssistant.Inventory

  @enforce_keys [:rings, :device, :since]
  defstruct [:id, :rings, :device, :room, :since, except: [], snooze?: false]

  @typedoc """
  `{:once, time}` is what the clock of the house shows then. The days of `{:each, days, time}` are days of the week, from 1 for
  Monday to 7 for Sunday, and one at midnight rings at the end of each of them (`Orac.Alarms.Day`). `{:at, moment}` is so long from the
  wish.
  """
  @type rings ::
          {:once, NaiveDateTime.t()}
          | {:each, [1..7, ...], Time.t()}
          | {:at, DateTime.t()}

  @type t :: %__MODULE__{
          id: String.t() | nil,
          rings: rings(),
          except: [Date.t()],
          device: String.t(),
          room: String.t() | nil,
          snooze?: boolean(),
          since: DateTime.t()
        }

  @typedoc "The moment at which a clock shows this time, as `Orac.Clock.moment/1` gives it."
  @type moment :: (NaiveDateTime.t() -> DateTime.t())

  @doc "When it rings next, or `nil` when it has rung and does not repeat."
  @spec next(t(), moment()) :: DateTime.t() | nil
  def next(alarm, moment \\ &Clock.moment/1)
  def next(%{rings: {:at, at}} = alarm, _moment), do: if(still_comes?(at, alarm), do: at)

  def next(%{rings: {:once, time}} = alarm, moment) do
    at = moment.(time)
    if still_comes?(at, alarm), do: at
  end

  # The day before counts too, because in another time zone it is the day of `since`.
  def next(%{rings: {:each, days, time}} = alarm, moment) do
    alarm.since
    |> DateTime.to_date()
    |> Date.add(-1)
    |> Stream.iterate(&Date.add(&1, 1))
    |> Stream.filter(&(Date.day_of_week(&1) in days and &1 not in alarm.except))
    |> Stream.map(&moment.(Day.at(&1, time)))
    |> Enum.find(&still_comes?(&1, alarm))
  end

  defp still_comes?(at, %{since: since}), do: DateTime.after?(at, since)

  @doc """
  The voice device that rings for an alarm now, or `nil`. When its own one is gone, somebody can have put a new one into the same room.
  And when the house has only one, it is that one. It is the same for an `Orac.Alarms.Ring`.
  """
  @spec device(
          %{:device => String.t(), :room => String.t() | nil, optional(atom()) => term()},
          [Inventory.voice_device()]
        ) :: Inventory.voice_device() | nil
  def device(%{device: device, room: room}, devices) do
    Enum.find(devices, &(&1.device == device)) ||
      Enum.find(devices, &(room != nil and &1.room == room)) ||
      the_only_one(devices)
  end

  defp the_only_one([device]), do: device
  defp the_only_one(_none_or_several), do: nil

  @doc "Whether it is still to ring at exactly this moment."
  @spec rings_at?(t(), DateTime.t(), moment()) :: boolean()
  def rings_at?(%{since: since} = alarm, at, moment \\ &Clock.moment/1) do
    next = next(%{alarm | since: DateTime.add(at, -1)}, moment)
    DateTime.before?(since, at) and next != nil and DateTime.compare(next, at) == :eq
  end

  @doc """
  What is left of an alarm when it is `now`, and the last ring until then. There is no alarm left after the only ring of one
  that does not repeat.
  """
  @spec until(t(), now :: DateTime.t(), moment()) :: {t() | nil, ring :: DateTime.t() | nil}
  def until(alarm, now, moment \\ &Clock.moment/1),
    do: alarm |> back_to(now) |> until(now, moment, nil)

  # The clock of the computer was a day ahead for a while, for example. Else one that repeats would stay silent until that day.
  defp back_to(%{since: since} = alarm, now),
    do: if(DateTime.diff(since, now, :hour) > 0, do: %{alarm | since: now}, else: alarm)

  defp until(alarm, now, moment, ring) do
    case next(alarm, moment) do
      nil ->
        {nil, ring}

      next ->
        if DateTime.after?(next, now),
          do: {alarm, ring},
          else: until(over(alarm, next), now, moment, next)
    end
  end

  # A day that is over needs no exception any more. Its date here can be one more than in UTC.
  defp over(alarm, ring) do
    day = ring |> DateTime.to_date() |> Date.add(-1)
    except = Enum.reject(alarm.except, &Date.before?(&1, day))
    %{alarm | since: ring, except: except}
  end
end
