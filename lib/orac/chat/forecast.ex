defmodule Orac.Chat.Forecast do
  @moduledoc """
  The weather in words, as Claude reads it (`Orac.Weather`).

  It is the weather now, each hour up to the end of tomorrow, and each day. What is over is not in it.

  An hour has fewer things in it than a day, because the text gets long otherwise. Early in the morning, "tomorrow" is mostly
  the day that has just begun (`Orac.Alarms.Spoken.early?/1`). So each day has only its name and its date then.

  What the forecast does not know stays out of the text. A new thing goes into `parts/1`, and for the hours into `@of_an_hour`
  too.
  """

  alias Orac.Alarms.Spoken
  alias Orac.Weather

  # The same for each hour would be a long text, and nobody asks for the humidity at 15:00.
  @of_an_hour [:sky, :temperature, :rain, :chance_of_rain, :wind, :gusts]

  @units [temperature: "temperature in", rain: "rain and snow in", wind: "wind in"]

  @doc "The words. `now` is the time by the clock of the house."
  @spec words(Weather.t(), now :: NaiveDateTime.t()) :: String.t()
  def words(weather, now) do
    today = NaiveDateTime.to_date(now)
    this_hour = %{now | minute: 0, second: 0, microsecond: {0, 0}}
    hours = Enum.reject(weather.hours, &NaiveDateTime.before?(&1.time, this_hour))
    days = Enum.reject(weather.days, &Date.before?(day(&1), today))

    lines =
      ["The weather at this home#{units(weather.units)}."] ++
        at_once(weather.now) ++
        by_the_hour(today, now, hours) ++
        by_the_hour(Date.add(today, 1), now, hours) ++ by_the_day(days)

    Enum.join(lines, "\n")
  end

  defp at_once(now) when now == %{}, do: []
  defp at_once(now), do: ["Now: #{parts(now)}"]

  defp day(%{time: time}), do: NaiveDateTime.to_date(time)

  defp units(units) do
    case for({field, words} <- @units, unit = units[field], do: "#{words} #{unit}") do
      [] -> ""
      words -> ", with " <> Enum.join(words, ", ")
    end
  end

  defp by_the_hour(date, now, hours) do
    lines =
      for hour <- hours,
          day(hour) == date,
          do:
            "  #{Calendar.strftime(hour.time, "%H:%M")} #{hour |> Map.take(@of_an_hour) |> parts()}"

    if lines == [], do: [], else: ["#{called(date, now)}, by the hour:" | lines]
  end

  # At one in the night, "tomorrow" is mostly the day that has just begun. So early, only its name is sure.
  defp called(date, now) do
    cond do
      Spoken.early?(now) -> name_of(date)
      date == NaiveDateTime.to_date(now) -> "Today, #{name_of(date)}"
      true -> "Tomorrow, #{name_of(date)}"
    end
  end

  defp by_the_day([]), do: []

  defp by_the_day(days) do
    lines =
      for day <- days do
        night = if day[:night?], do: ", the night", else: ""
        "  #{name_of(day(day))}#{night}: #{parts(day)}"
      end

    ["By the day:" | lines]
  end

  defp name_of(date), do: Calendar.strftime(date, "%A %-d %B")

  defp parts(report) do
    [
      report[:sky],
      temperature(report),
      part("feels like", report[:feels_like]),
      part("rain", report[:rain]),
      part("chance of rain", report[:chance_of_rain], "%"),
      part("wind", report[:wind]),
      report[:wind_from] && "from the #{report[:wind_from]}",
      part("gusts", report[:gusts]),
      part("humidity", report[:humidity], "%"),
      part("UV index", report[:uv_index]),
      part("clouds", report[:clouds], "%")
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(", ")
  end

  defp temperature(%{temperature: highest, lowest: lowest}),
    do: "temperature #{number(lowest)} to #{number(highest)}"

  defp temperature(report), do: part("temperature", report[:temperature])

  defp part(name, number, sign \\ "")
  defp part(_name, nil, _sign), do: nil
  defp part(name, number, sign), do: "#{name} #{number(number)}#{sign}"

  # "7.0" would be read aloud as it stands.
  defp number(number) when trunc(number) == number, do: Integer.to_string(trunc(number))
  defp number(number), do: to_string(number)
end
