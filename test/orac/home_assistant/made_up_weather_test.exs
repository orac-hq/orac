defmodule Orac.HomeAssistant.MadeUpWeatherTest do
  use ExUnit.Case, async: true

  alias Orac.Clock
  alias Orac.HomeAssistant.MadeUpWeather

  # In July, so that the clock in Great Britain does not show UTC.
  defp at(time), do: Clock.moment(NaiveDateTime.new!(~D[2026-07-01], time))

  defp entries(type, now) do
    %{"response" => %{"weather.forecast_home" => %{"forecast" => entries}}} =
      MadeUpWeather.forecast(type, now)

    for %{"datetime" => time, "condition" => sky} <- entries do
      {:ok, moment, 0} = DateTime.from_iso8601(time)
      {Clock.at(moment), sky}
    end
  end

  test "success: the sky now goes by the clock of the house" do
    for {time, sky} <- [
          {~T[06:59:00], "clear-night"},
          {~T[07:00:00], "cloudy"},
          {~T[11:00:00], "rainy"},
          {~T[13:00:00], "sunny"},
          {~T[17:00:00], "clear-night"}
        ] do
      assert [%{"state" => now}] = MadeUpWeather.states(at(time))
      assert {time, now} == {time, sky}
    end
  end

  test "success: the next hours go by it too" do
    hours = entries("hourly", at(~T[12:20:00]))
    assert Enum.uniq(for {time, sky} <- hours, time.hour in 13..16, do: sky) == ["sunny"]
    assert Enum.uniq(for {time, sky} <- hours, time.hour in 0..5, do: sky) == ["clear-night"]
  end

  test "success: the first day is today, also just after midnight" do
    for time <- [~T[00:10:00], ~T[23:50:00]] do
      assert [{first, "rainy"} | _later] = entries("daily", at(time))
      assert {time, first} == {time, ~N[2026-07-01 12:00:00]}
    end
  end
end
