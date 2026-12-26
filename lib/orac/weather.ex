defmodule Orac.Weather do
  @moduledoc """
  The weather at the home, from the forecast that Home Assistant has.

  A house can have several forecasts. Orac takes the first one that nobody has hidden there, and one that answers comes
  before one that does not.

  Only numbers and the words of the lists here come out. A forecast can have the name of the house or of the town as its own
  name, and one that a person has made can have any text in it. So neither of them is here.
  """

  require Logger

  alias Orac.{Clock, HomeAssistant}

  @enforce_keys [:now]
  defstruct [:now, hours: [], days: [], units: %{}]

  @typedoc """
  What the forecast says of one moment, or of a whole day. It has only the fields that Home Assistant knows.

  - `time`: when that is, or when it begins, by the clock of the house. The weather of now has none.
  - `night?`: whether it is about a night. Some forecasts have the day and the night apart.
  - `sky`: eg `"partly cloudy"`.
  - `temperature`: of a day, it is the highest one, and `lowest` has the other one.
  - `rain`: how much of it falls, also as snow. `chance_of_rain` is of 100.
  - `wind_from`: eg `"south-west"`.
  - `clouds`: how much of the sky they cover, of 100.
  """
  @type report :: %{
          optional(:time) => NaiveDateTime.t(),
          optional(:night?) => boolean(),
          optional(:sky) => String.t(),
          optional(:temperature) => number(),
          optional(:lowest) => number(),
          optional(:feels_like) => number(),
          optional(:rain) => number(),
          optional(:chance_of_rain) => number(),
          optional(:wind) => number(),
          optional(:gusts) => number(),
          optional(:wind_from) => String.t(),
          optional(:humidity) => number(),
          optional(:uv_index) => number(),
          optional(:clouds) => number()
        }

  @typedoc """
  The weather now, of each hour, and of each day, as far as the forecast has them. `units` has the words for the numbers, eg
  `%{temperature: "degrees Celsius"}`.
  """
  @type t :: %__MODULE__{
          now: report(),
          hours: [report()],
          days: [report()],
          units: %{optional(:temperature | :rain | :wind) => String.t()}
        }

  # What Home Assistant calls each weather. A forecast has no other words.
  @sky %{
    "clear-night" => "clear",
    "cloudy" => "cloudy",
    "exceptional" => "exceptional weather",
    "fog" => "fog",
    "hail" => "hail",
    "lightning" => "lightning",
    "lightning-rainy" => "lightning and rain",
    "partlycloudy" => "partly cloudy",
    "pouring" => "heavy rain",
    "rainy" => "rain",
    "snowy" => "snow",
    "snowy-rainy" => "snow and rain",
    "sunny" => "sunny",
    "windy" => "windy",
    "windy-variant" => "windy and cloudy"
  }

  @numbers %{
    temperature: "temperature",
    lowest: "templow",
    feels_like: "apparent_temperature",
    rain: "precipitation",
    chance_of_rain: "precipitation_probability",
    wind: "wind_speed",
    gusts: "wind_gust_speed",
    humidity: "humidity",
    uv_index: "uv_index",
    clouds: "cloud_coverage"
  }

  @units %{
    temperature: {"temperature_unit", %{"°C" => "degrees Celsius", "°F" => "degrees Fahrenheit"}},
    rain: {"precipitation_unit", %{"mm" => "millimetres", "in" => "inches"}},
    wind:
      {"wind_speed_unit",
       %{
         "km/h" => "kilometres per hour",
         "mph" => "miles per hour",
         "m/s" => "metres per second",
         "kn" => "knots",
         "ft/s" => "feet per second",
         "Beaufort" => "Beaufort"
       }}
  }

  @winds ~w(north north-east east south-east south south-west west north-west)

  # The bits with which an entity says which forecasts it has.
  @forecasts %{"daily" => 1, "hourly" => 2, "twice_daily" => 4}

  @doc """
  Asks Home Assistant for the weather. `ask` sends one question, as `Orac.HomeAssistant.ask/2` does, and `at` gives the time
  by the clock of the house.

  It is `{:error, :none}` when the house has no forecast, and `{:error, :no_answer}` when it does not answer now.
  """
  @spec read(HomeAssistant.Registry.ask(), at :: (DateTime.t() -> NaiveDateTime.t())) ::
          {:ok, t()} | {:error, :none | :no_answer}
  def read(ask \\ &HomeAssistant.ask/2, at \\ &Clock.at/1) do
    with {:ok, states} <- answer(ask.("get_states", %{})),
         {:ok, entries} <- answer(ask.("config/entity_registry/list", %{})),
         {:ok, %{"attributes" => attributes} = state} <- choose(states, entries) do
      forecast = &forecast(ask, state, &1, at)
      now = Map.merge(report(attributes), sky(state["state"]))
      days = if has?(attributes, "daily"), do: forecast.("daily"), else: forecast.("twice_daily")
      weather = %__MODULE__{now: now, hours: forecast.("hourly"), days: days}

      if weather == %__MODULE__{now: %{}},
        do: {:error, :no_answer},
        else: {:ok, %{weather | units: units(attributes)}}
    end
  end

  defp answer({:ok, _result} = answer), do: answer

  defp answer({:error, trouble}) do
    Logger.warning("Home Assistant does not say what the weather is: #{inspect(trouble)}")
    {:error, :no_answer}
  end

  # The list has the entities in the order in which they came to Home Assistant. One that is not in it comes last.
  defp choose(states, entries) do
    hidden = for %{"entity_id" => id, "hidden_by" => "" <> _by} <- entries, do: id

    places =
      entries |> Enum.with_index() |> Map.new(fn {one, place} -> {one["entity_id"], place} end)

    forecasts =
      for %{"entity_id" => "weather." <> _name = id} = one <- states, id not in hidden, do: one

    rank = &{silence(&1["state"]), Map.get(places, &1["entity_id"], length(entries))}

    case Enum.min_by(forecasts, rank, fn -> nil end) do
      nil -> {:error, :none}
      %{"state" => "unavailable"} -> {:error, :no_answer}
      state -> {:ok, state}
    end
  end

  # One that does not know the weather of now can still have a forecast.
  defp silence("unavailable"), do: 2
  defp silence("unknown"), do: 1
  defp silence(_it_answers), do: 0

  defp has?(%{"supported_features" => features}, type) when is_integer(features),
    do: Bitwise.band(features, @forecasts[type]) != 0

  defp has?(_says_nothing, _type), do: false

  defp forecast(ask, %{"entity_id" => entity, "attributes" => attributes}, type, at) do
    if has?(attributes, type) do
      ask.("call_service", %{
        domain: "weather",
        service: "get_forecasts",
        service_data: %{type: type},
        target: %{entity_id: entity},
        return_response: true
      })
      |> entries(type, entity)
      |> Enum.flat_map(&of_a_time(&1, at))
    else
      []
    end
  end

  # The answer names the entity once more, and that name stays here. A forecast with nothing in it can be `nil`.
  defp entries({:ok, %{"response" => %{} = response}}, _type, _entity),
    do:
      for({_entity, %{"forecast" => [_ | _] = entries}} <- response, entry <- entries, do: entry)

  # The id can have the name of the home, and people put lines of the log into a public question.
  defp entries({:error, trouble}, type, entity) do
    trouble = trouble |> inspect() |> String.replace(entity, "the forecast")
    Logger.warning("Home Assistant gives no #{type} forecast: #{trouble}")
    []
  end

  defp of_a_time(entry, at) do
    case moment(entry["datetime"], at) do
      nil ->
        []

      time ->
        night = if entry["is_daytime"] == false, do: %{night?: true}, else: %{}

        [
          %{time: time}
          |> Map.merge(night)
          |> Map.merge(sky(entry["condition"]))
          |> Map.merge(report(entry))
        ]
    end
  end

  # Home Assistant wants a time with its distance from UTC. A forecast that gives none means the clock of the house, and one
  # can also give only the day.
  defp moment("" <> text, at) do
    case {DateTime.from_iso8601(text), Date.from_iso8601(text)} do
      {{:ok, moment, _distance}, _any} -> at.(moment)
      {{:error, :missing_offset}, _any} -> NaiveDateTime.from_iso8601!(text)
      {_no_time, {:ok, day}} -> NaiveDateTime.new!(day, ~T[00:00:00])
      _neither -> nil
    end
  end

  defp moment(_no_text, _at), do: nil

  defp sky(condition) when is_map_key(@sky, condition), do: %{sky: @sky[condition]}
  defp sky(_another_word), do: %{}

  defp report(entry) do
    numbers =
      for {field, name} <- @numbers,
          number = entry[name],
          is_number(number),
          into: %{},
          do: {field, number}

    Map.merge(numbers, wind_from(entry["wind_bearing"]))
  end

  # A few forecasts give a word here, eg "NW", and each has words of its own. So only the number counts.
  defp wind_from(degrees) when is_number(degrees),
    do: %{wind_from: Enum.at(@winds, rem(round(degrees / 45), length(@winds)))}

  defp wind_from(_a_word_or_nothing), do: %{}

  defp units(attributes) do
    for {field, {name, words}} <- @units,
        word = words[attributes[name]],
        into: %{},
        do: {field, word}
  end
end
