defmodule Orac.WeatherTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.Weather

  @entity "weather.forecast_lamp_street_7"

  # What the Norwegian Meteorological Institute gives, by the source of Home Assistant 2026.12.3.
  @now %{
    "temperature" => 7.1,
    "dew_point" => 3.0,
    "temperature_unit" => "°C",
    "humidity" => 81,
    "cloud_coverage" => 46.9,
    "uv_index" => 0.4,
    "pressure" => 1012.3,
    "pressure_unit" => "hPa",
    "wind_bearing" => 228.4,
    "wind_gust_speed" => 30.2,
    "wind_speed" => 14.0,
    "wind_speed_unit" => "km/h",
    "visibility_unit" => "km",
    "precipitation_unit" => "mm",
    "attribution" => "Weather forecast from met.no",
    "friendly_name" => "Forecast Lamp Street 7",
    "supported_features" => 3
  }

  @hour %{
    "condition" => "rainy",
    "datetime" => "2026-02-03T21:00:00+00:00",
    "wind_bearing" => 2.0,
    "cloud_coverage" => 98,
    "temperature" => 6,
    "wind_speed" => 11.2,
    "precipitation" => 0.7,
    "humidity" => 90
  }

  @day %{
    "condition" => "partlycloudy",
    "datetime" => "2026-02-04T12:00:00+00:00",
    "temperature" => 8.9,
    "templow" => 2.2,
    "precipitation" => 1.3
  }

  describe "the weather of a house" do
    test "success: it is the one of now, of the hours and of the days, with a word for each unit" do
      house =
        house([state(@entity, "cloudy", @now)], [], %{"hourly" => [@hour], "daily" => [@day]})

      assert read(house) ==
               {:ok,
                %Weather{
                  now: %{
                    sky: "cloudy",
                    temperature: 7.1,
                    humidity: 81,
                    clouds: 46.9,
                    uv_index: 0.4,
                    wind_from: "south-west",
                    gusts: 30.2,
                    wind: 14.0
                  },
                  hours: [
                    %{
                      time: ~N[2026-02-03 22:00:00],
                      sky: "rain",
                      wind_from: "north",
                      clouds: 98,
                      temperature: 6,
                      wind: 11.2,
                      rain: 0.7,
                      humidity: 90
                    }
                  ],
                  days: [
                    %{
                      time: ~N[2026-02-04 13:00:00],
                      sky: "partly cloudy",
                      temperature: 8.9,
                      lowest: 2.2,
                      rain: 1.3
                    }
                  ],
                  units: %{
                    temperature: "degrees Celsius",
                    rain: "millimetres",
                    wind: "kilometres per hour"
                  }
                }}
    end

    # Home Assistant refuses a question for a forecast that the entity does not have.
    test "success: Orac asks only for the forecasts that it has" do
      for {features, types} <- [
            {0, []},
            {1, ["daily"]},
            {2, ["hourly"]},
            {4, ["twice_daily"]},
            {7, ["daily", "hourly"]}
          ] do
        now = %{@now | "supported_features" => features}
        assert {:ok, %Weather{}} = read(house([state(@entity, "cloudy", now)]))

        assert {features, Enum.sort(asked_for())} ==
                 {features, for(type <- types, do: {@entity, type})}
      end
    end

    test "success: a forecast can have the day and the night apart" do
      day = %{"datetime" => "2026-02-04T06:00:00+00:00", "is_daytime" => true, "temperature" => 9}

      night = %{
        "datetime" => "2026-02-04T18:00:00+00:00",
        "is_daytime" => false,
        "temperature" => 1
      }

      now = %{@now | "supported_features" => 4}
      house = house([state(@entity, "cloudy", now)], [], %{"twice_daily" => [day, night]})

      assert {:ok, %{days: days}} = read(house)

      assert days == [
               %{time: ~N[2026-02-04 07:00:00], temperature: 9},
               %{time: ~N[2026-02-04 19:00:00], temperature: 1, night?: true}
             ]
    end

    test "success: a time with no zone is by the clock of the house, and a day needs no time" do
      times = ["2026-02-04T07:00:00", "2026-02-05", "tomorrow", nil]
      days = for time <- times, do: %{"datetime" => time, "temperature" => 9}
      house = house([state(@entity, "cloudy", @now)], [], %{"daily" => days})

      assert {:ok, %{days: [%{time: ~N[2026-02-04 07:00:00]}, %{time: ~N[2026-02-05 00:00:00]}]}} =
               read(house)
    end

    test "success: the wind comes from one of eight sides" do
      for {degrees, side} <- [
            {0, "north"},
            {22, "north"},
            {23, "north-east"},
            {90.0, "east"},
            {180, "south"},
            {315, "north-west"},
            {337.4, "north-west"},
            {338, "north"},
            {360, "north"}
          ] do
        house = house([state(@entity, "cloudy", %{@now | "wind_bearing" => degrees})])
        assert {:ok, %{now: now}} = read(house)
        assert {degrees, now.wind_from} == {degrees, side}
      end
    end
  end

  # A person can make a forecast of their own, and write anything into it.
  test "invariant: no text of Home Assistant comes out, and no name" do
    texts = %{
      "condition" => "Lamp Street",
      "temperature" => "Lamp Street",
      "wind_bearing" => "Lamp Street",
      "humidity" => nil,
      "temperature_unit" => "Lamp Street",
      "extra" => "Lamp Street"
    }

    hour = Map.merge(@hour, Map.put(texts, "wind_speed", 5))
    now = Map.merge(@now, texts)

    house =
      house([state(@entity, "Lamp Street", now)], [], %{"hourly" => [hour], "daily" => [hour]})

    assert {:ok, weather} = read(house)
    refute inspect(weather, limit: :infinity) =~ ~r/lamp.street/i
    refute Map.has_key?(weather.units, :temperature)

    assert weather.hours == [
             %{time: ~N[2026-02-03 22:00:00], wind: 5, clouds: 98, rain: 0.7}
           ]
  end

  describe "a house with several forecasts" do
    test "success: the first one counts that answers and that nobody has hidden" do
      for {states, entries, chosen} <- [
            {[a: "cloudy", b: "cloudy"], [:b, :a], "weather.b"},
            {[a: "cloudy", b: "cloudy"], [], "weather.a"},
            {[a: "cloudy", b: "cloudy"], [:b], "weather.b"},
            {[a: "cloudy", b: "cloudy"], [{:a, "user"}, :b], "weather.b"},
            {[a: "cloudy", b: "cloudy"], [{:a, "integration"}, :b], "weather.b"},
            {[a: "unavailable", b: "cloudy"], [:a, :b], "weather.b"},
            {[a: "unknown", b: "cloudy"], [:a, :b], "weather.b"},
            {[a: "unavailable", b: "unknown"], [:a, :b], "weather.b"}
          ] do
        now = %{@now | "supported_features" => 1}
        states = for {name, says} <- states, do: state("weather.#{name}", says, now)
        assert {:ok, _weather} = read(house(states, Enum.map(entries, &entry/1)))
        assert {entries, asked_for()} == {entries, [{chosen, "daily"}]}
      end
    end

    defp entry({name, by}), do: %{"entity_id" => "weather.#{name}", "hidden_by" => by}
    defp entry(name), do: entry({name, nil})
  end

  describe "a house with no weather" do
    test "failure: it has no forecast, or a person has hidden the only one" do
      lamp = state("light.weather", "on", %{})
      hidden = %{"entity_id" => @entity, "hidden_by" => "user"}
      assert read(house([lamp])) == {:error, :none}
      assert read(house([lamp, state(@entity, "cloudy", @now)], [hidden])) == {:error, :none}
    end

    test "failure: its forecast does not answer now, or it knows nothing" do
      away =
        state(@entity, "unavailable", %{"friendly_name" => "Forecast", "supported_features" => 3})

      empty = state(@entity, "unknown", %{"supported_features" => 3})
      assert read(house([away])) == {:error, :no_answer}
      assert read(house([empty])) == {:error, :no_answer}
    end

    test "failure: one that does not say in a number what it has can still know the weather of now" do
      for features <- [nil, "3", [3], %{}, 3.0] do
        house = house([state(@entity, "cloudy", %{@now | "supported_features" => features})])
        assert {:ok, %{now: %{sky: "cloudy"}, hours: [], days: []}} = read(house)
      end
    end

    test "success: one that does not know the weather of now can know the one of tomorrow" do
      house =
        house([state(@entity, "unknown", %{"supported_features" => 1})], [], %{"daily" => [@day]})

      assert {:ok, %{now: now, hours: [], days: [%{sky: "partly cloudy"}]}} = read(house)
      assert now == %{}
    end

    test "failure: Home Assistant does not answer, and the log says so" do
      assert capture_log(fn ->
               assert Weather.read(fn _type, _fields -> {:error, :down} end) ==
                        {:error, :no_answer}
             end) =~ "Home Assistant does not say what the weather is: :down"
    end

    test "failure: with an error for the forecast, there is the weather of now, and the log says so" do
      house = house([state(@entity, "cloudy", @now)], [], :refused)

      log =
        capture_log(fn ->
          assert {:ok, %{now: %{sky: "cloudy"}, hours: [], days: []}} = read(house)
        end)

      for type <- ["hourly", "daily"],
          do: assert(log =~ ~s(gives no #{type} forecast: "Service call failed for the forecast"))
    end
  end

  # The clock of this house is one hour before UTC.
  defp read(house),
    do: Weather.read(house, &(&1 |> DateTime.add(1, :hour) |> DateTime.to_naive()))

  defp state(entity, says, attributes),
    do: %{"entity_id" => entity, "state" => says, "attributes" => attributes}

  # Home Assistant with these states, these entries in its list of entities, and these forecasts. It tells the test for which
  # ones Orac asks.
  defp house(states, entries \\ [], forecasts \\ %{}) do
    test = self()

    fn
      "get_states", _nothing ->
        {:ok, states}

      "config/entity_registry/list", _nothing ->
        {:ok, entries}

      "call_service",
      %{domain: "weather", service: "get_forecasts", return_response: true} = asked ->
        %{target: %{entity_id: entity}, service_data: %{type: type}} = asked
        send(test, {:asked_for, {entity, type}})
        forecast(forecasts, entity, type)
    end
  end

  # The name of this one has the street, and no log gets it.
  defp forecast(:refused, entity, _type), do: {:error, "Service call failed for #{entity}"}

  # One that is still empty is `nil` there.
  defp forecast(forecasts, entity, type),
    do: {:ok, %{"context" => %{}, "response" => %{entity => %{"forecast" => forecasts[type]}}}}

  defp asked_for do
    receive do
      {:asked_for, forecast} -> [forecast | asked_for()]
    after
      0 -> []
    end
  end
end
