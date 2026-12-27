defmodule Orac.Chat.ForecastTest do
  use ExUnit.Case, async: true

  alias Orac.Chat.Forecast
  alias Orac.Weather

  @now ~N[2026-02-03 20:40:00]

  test "success: it is the weather now, by the hour up to the end of tomorrow, and by the day" do
    weather = %Weather{
      now: %{
        sky: "cloudy",
        temperature: 7.1,
        feels_like: 4,
        chance_of_rain: 20,
        wind: 14.0,
        wind_from: "south-west",
        gusts: 30.25,
        humidity: 81,
        uv_index: 0,
        clouds: 46.9
      },
      hours: [
        %{time: ~N[2026-02-03 19:00:00], sky: "sunny", temperature: 9},
        %{time: ~N[2026-02-03 20:00:00], sky: "cloudy", temperature: 7, humidity: 81},
        %{time: ~N[2026-02-03 21:00:00], sky: "rain", temperature: -0.5, rain: 0.7, wind: 11.2},
        %{time: ~N[2026-02-04 00:00:00], sky: "clear", temperature: 0.0, wind_from: "north"},
        %{time: ~N[2026-02-05 00:00:00], sky: "fog", temperature: 1}
      ],
      days: [
        %{time: ~N[2026-02-02 12:00:00], sky: "snow", temperature: 0, lowest: -9},
        %{time: ~N[2026-02-03 12:00:00], sky: "rain", temperature: 9.2, lowest: -3, rain: 2.4},
        %{time: ~N[2026-02-14 12:00:00], sky: "sunny", temperature: 11, lowest: 4}
      ],
      units: %{temperature: "degrees Celsius", rain: "millimetres", wind: "miles per hour"}
    }

    assert Forecast.words(weather, @now) <> "\n" == """
           The weather at this home, with temperature in degrees Celsius, rain and snow in millimetres, wind in miles per hour.
           Now: cloudy, temperature 7.1, feels like 4, chance of rain 20%, wind 14, from the south-west, gusts 30.25, humidity 81%, UV index 0, clouds 46.9%
           Today, Tuesday 3 February, by the hour:
             20:00 cloudy, temperature 7
             21:00 rain, temperature -0.5, rain 0.7, wind 11.2
           Tomorrow, Wednesday 4 February, by the hour:
             00:00 clear, temperature 0
           By the day:
             Tuesday 3 February: rain, temperature -3 to 9.2, rain 2.4
             Saturday 14 February: sunny, temperature 4 to 11
           """
  end

  # "Good night. Will it rain tomorrow?" is about the morning that comes, also at one in the night.
  test "success: until seven in the morning, no day is called today or tomorrow" do
    hours = for day <- [4, 5], do: %{time: NaiveDateTime.new!(2026, 2, day, 9, 0, 0), sky: "rain"}
    words = &Forecast.words(%Weather{now: %{}, hours: hours}, &1)

    for now <- [~N[2026-02-04 01:00:00], ~N[2026-02-04 06:59:00]] do
      assert words.(now) == """
             The weather at this home.
             Wednesday 4 February, by the hour:
               09:00 rain
             Thursday 5 February, by the hour:
               09:00 rain\
             """
    end

    assert words.(~N[2026-02-04 07:00:00]) == """
           The weather at this home.
           Today, Wednesday 4 February, by the hour:
             09:00 rain
           Tomorrow, Thursday 5 February, by the hour:
             09:00 rain\
           """
  end

  test "success: what the forecast does not have, the words leave out" do
    assert Forecast.words(%Weather{now: %{temperature: 7}}, @now) == """
           The weather at this home.
           Now: temperature 7\
           """

    days = [
      %{time: ~N[2026-02-04 06:00:00], temperature: 9},
      %{time: ~N[2026-02-04 18:00:00], temperature: 1, night?: true}
    ]

    assert Forecast.words(%Weather{now: %{}, days: days}, @now) == """
           The weather at this home.
           By the day:
             Wednesday 4 February: temperature 9
             Wednesday 4 February, the night: temperature 1\
           """
  end
end
