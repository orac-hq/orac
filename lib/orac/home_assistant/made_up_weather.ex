defmodule Orac.HomeAssistant.MadeUpWeather do
  @moduledoc """
  The weather of the made-up house, in the words of Home Assistant. `Orac.HomeAssistant.StandIn` answers with it.

  Every day is the same: clouds in the morning, some rain at noon, sun in the afternoon, and a clear night. It goes by the clock of the
  house (`Orac.Clock`).
  """

  alias Orac.Clock

  @entity "weather.forecast_home"

  @doc "The state of its forecast, as the only entity of a house."
  @spec states(DateTime.t()) :: [map()]
  def states(now) do
    {sky, temperature, _rain} = at(now)

    attributes = %{
      "friendly_name" => "Forecast Home",
      "temperature" => temperature,
      "temperature_unit" => "°C",
      "humidity" => 81,
      "wind_speed" => 13.7,
      "wind_bearing" => 228.4,
      "wind_speed_unit" => "km/h",
      "precipitation_unit" => "mm",
      "supported_features" => 3
    }

    [%{"entity_id" => @entity, "state" => sky, "attributes" => attributes}]
  end

  @doc "The answer to the action `weather.get_forecasts` with this type."
  @spec forecast(type :: String.t(), DateTime.t()) :: map()
  def forecast(type, now), do: %{"response" => %{@entity => %{"forecast" => entries(type, now)}}}

  defp entries("hourly", now) do
    this_hour = %{now | minute: 0, second: 0, microsecond: {0, 0}}

    for hours <- 1..48 do
      time = DateTime.add(this_hour, hours, :hour)
      {sky, temperature, rain} = at(time)
      entry(time, sky, %{"temperature" => temperature, "precipitation" => rain})
    end
  end

  defp entries("daily", now) do
    today = now |> Clock.at() |> NaiveDateTime.to_date()

    for days <- 0..5 do
      noon = today |> Date.add(days) |> NaiveDateTime.new!(~T[12:00:00]) |> Clock.moment()
      numbers = %{"temperature" => 9.2, "templow" => 2.8, "precipitation" => 2.4}
      entry(noon, "rainy", numbers)
    end
  end

  defp entry(time, sky, numbers) do
    Map.merge(numbers, %{
      "datetime" => DateTime.to_iso8601(time),
      "condition" => sky,
      "wind_speed" => 13.7,
      "wind_bearing" => 228.4
    })
  end

  defp at(moment), do: by_the_hour(Clock.at(moment).hour)

  defp by_the_hour(hour) when hour in 7..10, do: {"cloudy", 5.1, 0.0}
  defp by_the_hour(hour) when hour in 11..12, do: {"rainy", 7.4, 1.2}
  defp by_the_hour(hour) when hour in 13..16, do: {"sunny", 9.2, 0.0}
  defp by_the_hour(_of_the_night), do: {"clear-night", 2.8, 0.0}
end
