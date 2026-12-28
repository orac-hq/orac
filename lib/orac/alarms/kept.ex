defmodule Orac.Alarms.Kept do
  @moduledoc """
  The alarms as they stand in their file, together with those that ring now and those that never rang. `Orac.Alarms.Server`
  writes the whole text after each change, and reads it once, when it starts.

  Somebody counts on each alarm in there, so one entry that Orac cannot read does no harm to the others (`read/1`). The file
  has the fields of `Orac.Alarms.Alarm` and `Orac.Alarms.Ring` by their names. So whoever gives a field another name has to
  read the old one too. Else the alarms that somebody set before an update do not ring after it.
  """

  alias Orac.Alarms.{Alarm, Ring}

  @typedoc "The alarms, and what rings or never rang."
  @type kept :: {[Alarm.t()], %{Ring.key() => Ring.t()}}

  @doc "The text for the file."
  @spec text(kept()) :: String.t()
  def text({alarms, rings}) do
    alarms = for alarm <- alarms, do: %{Map.from_struct(alarm) | rings: words(alarm.rings)}
    rings = for {_key, ring} <- rings, do: Map.from_struct(ring)
    Jason.encode!(%{alarms: alarms, rings: rings})
  end

  defp words({:once, time}), do: %{once: time}
  defp words({:each, days, time}), do: %{each: days, time: time}
  defp words({:at, moment}), do: %{at: moment}

  @doc """
  What the text of a file says, and how many of its entries Orac cannot read. Such a one takes away only itself. A text with no alarms at
  all is an `:error`, because Orac did not write it.
  """
  @spec read(text :: String.t()) :: {:ok, kept(), unread :: non_neg_integer()} | :error
  def read(text) do
    case Jason.decode(text) do
      {:ok, %{"alarms" => alarms} = kept} when is_list(alarms) ->
        entries =
          Enum.map(alarms, &alarm/1) ++ Enum.map(List.wrap(kept["rings"]), &ring/1)

        read = for {:ok, entry} <- entries, do: entry
        rings = for %Ring{} = ring <- read, into: %{}, do: {Ring.key(ring), ring}
        {:ok, {for(%Alarm{} = alarm <- read, do: alarm), rings}, length(entries) - length(read)}

      _another_text ->
        :error
    end
  end

  defp alarm(%{"id" => "" <> id, "device" => "" <> device} = entry) do
    with {:ok, rings} <- rings(entry["rings"]),
         {:ok, except} <- all(entry["except"], &Date.from_iso8601/1),
         {:ok, since} <- moment(entry["since"]) do
      {:ok,
       %Alarm{
         id: id,
         rings: rings,
         except: except,
         device: device,
         room: entry["room"],
         snooze?: entry["snooze?"] == true,
         since: since
       }}
    end
  end

  defp alarm(_no_alarm), do: :error

  defp rings(%{"once" => "" <> text}) do
    with {:ok, time} <- NaiveDateTime.from_iso8601(text), do: {:ok, {:once, time}}
  end

  # With no day, there would be no next ring to find.
  defp rings(%{"each" => [_ | _] = days, "time" => "" <> text}) do
    with {:ok, days} <- all(days, &if(&1 in 1..7, do: {:ok, &1}, else: :error)),
         {:ok, time} <- Time.from_iso8601(text),
         do: {:ok, {:each, days, time}}
  end

  defp rings(%{"at" => text}), do: with({:ok, moment} <- moment(text), do: {:ok, {:at, moment}})
  defp rings(_nothing), do: :error

  defp ring(%{"id" => "" <> id, "device" => "" <> device, "seen" => %{} = seen} = entry) do
    with {:ok, due} <- moment(entry["due"]),
         {:ok, rang} <- if(entry["rang"], do: moment(entry["rang"]), else: {:ok, nil}),
         {:ok, missed} <- missed(entry["missed"]) do
      {:ok,
       %Ring{
         id: id,
         device: device,
         room: entry["room"],
         due: due,
         rang: rang,
         seen: seen,
         over?: entry["over?"] == true,
         none_left?: entry["none_left?"] == true,
         tried?: entry["tried?"] == true,
         missed: missed
       }}
    end
  end

  defp ring(_no_ring), do: :error

  # It has rung, or it still can.
  defp missed(nil), do: {:ok, nil}

  defp missed(text) do
    why = Enum.find(Ring.whys(), &(Atom.to_string(&1) == text))
    if why, do: {:ok, why}, else: :error
  end

  defp moment("" <> text) do
    with {:ok, moment, _offset} <- DateTime.from_iso8601(text), do: {:ok, moment}
  end

  defp moment(_no_text), do: :error

  defp all(entries, read) when is_list(entries) do
    all = Enum.map(entries, read)

    if Enum.all?(all, &match?({:ok, _value}, &1)),
      do: {:ok, for({:ok, value} <- all, do: value)},
      else: :error
  end

  defp all(_no_list, _read), do: :error
end
