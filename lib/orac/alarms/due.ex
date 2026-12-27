defmodule Orac.Alarms.Due do
  @moduledoc """
  What the time makes of the alarms: which one has to ring now, which one never can any more, and what is over.

  It only works that out. `Orac.Alarms.Server` knows the time, lets the alarms ring, and keeps them.
  """

  alias Orac.Alarms.{Alarm, Kept, Ring}

  @doc """
  The alarms and the rings of this moment. `never` has the reason of each alarm that cannot ring any more.

  - An alarm whose time has come has a ring. One that does not repeat is gone then.
  - A ring whose time is still to come is an alarm again, because the clock of the computer was ahead for a while.
  - A ring that is over stays for some minutes, because a person can want some more sleep. One that never rang stays until somebody has
    heard of it.

  `moment` is the clock of the house, and `new_id` gives each new ring its id.
  """
  @spec look(Kept.kept(), now :: DateTime.t(), Alarm.moment(), new_id :: (-> String.t())) ::
          {Kept.kept(), never :: [Ring.why()]}
  def look({alarms, rings}, now, moment, new_id) do
    {early, rings} =
      rings
      |> Map.filter(fn {_key, ring} -> stays?(ring, now) end)
      |> Map.split_with(fn {_key, ring} -> Ring.early?(ring, now) end)

    {left, new} = alarms |> Enum.map(&take(&1, now, moment, new_id)) |> Enum.unzip()
    {alarms, new} = {Enum.concat(left), Enum.concat(new)}

    again =
      for {_key, ring} <- early,
          not Enum.any?(alarms, &rings_then?(&1, ring, moment)),
          do: Ring.as_alarm(ring)

    never = for %{missed: why} when why != nil <- new, do: why
    {{again ++ alarms, Enum.reduce(new, rings, &Ring.put(&2, &1, now))}, never}
  end

  defp stays?(ring, now), do: not ring.over? or ring.missed != nil or Ring.just_now?(ring, now)

  # What is left of an alarm, and its ring.
  defp take(alarm, now, moment, new_id) do
    case Alarm.until(alarm, now, moment) do
      # The clock of the house has changed, eg to another time zone, and its time was over at once.
      {nil, nil} ->
        due = Alarm.next(%{alarm | since: DateTime.from_unix!(0)}, moment)
        {[], [alarm |> ring(due, new_id) |> Ring.missed(:clock)]}

      {left, nil} ->
        {[left], []}

      {left, due} ->
        ring = ring(alarm, due, new_id)
        ring = if Ring.can_still?(due, now), do: ring, else: Ring.missed(ring, :off)
        {List.wrap(left), [ring]}
    end
  end

  defp ring(%{device: device, room: room}, due, new_id),
    do: %Ring{id: new_id.(), device: device, room: room, due: due}

  # One that repeats is still there, and it rings then by itself.
  defp rings_then?(%{device: device} = alarm, %{device: device, due: due}, moment),
    do: Alarm.rings_at?(alarm, due, moment)

  defp rings_then?(_alarm, _ring_of_another_device, _moment), do: false
end
