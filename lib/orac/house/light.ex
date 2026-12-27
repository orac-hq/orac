defmodule Orac.House.Light do
  @moduledoc """
  What a light can do, what it does now, and what to send for another level or another colour.

  All of it comes from the report of the light. Home Assistant says there which of these the light can do.

  A level is from 1 to 100 here, and from 1 to 255 in Home Assistant. There is no 0, because that turns a light off.

  A white is a temperature. A light with colours, and with no temperature, takes a white too: Home Assistant then gives it
  the nearest colour. A light that has temperatures gets only one that it can do.
  """

  alias Orac.{HomeAssistant, House.Key}

  @lowest 1
  @highest 100
  @step 10

  # The whites, in kelvin and in the order for a screen. Behind each one is the colour that Home Assistant makes of it for a
  # light that has no temperatures.
  @whites [
    colour_warm: {2_700, {28, 66}},
    colour_white: {4_000, {27, 35}},
    colour_cold: {6_500, {49, 2}}
  ]

  # Each colour as Home Assistant takes it, also in that order: a place on the colour circle, from 0 to 360, and how full the
  # colour is, from 0 to 100.
  @colours [
    colour_red: {0, 100},
    colour_orange: {30, 100},
    colour_yellow: {55, 100},
    colour_green: {120, 100},
    colour_blue: {240, 100},
    colour_purple: {280, 100}
  ]

  # What Home Assistant calls the ways in which a light can shine.
  @no_level ~w(onoff unknown)
  @with_colours ~w(hs xy rgb rgbw rgbww)

  # A light takes a colour, and it can say a slightly different one. So a white counts within 5 in 100 of its temperature,
  # and a colour within this distance on the colour circle, whose edge is 100 from its middle.
  @near_white 0.05
  @near_colour 15

  @typedoc "What a person wants of a light that is on, or that comes on. `nil` leaves it as it is."
  @type wish :: %{level: 1..100 | nil, colour: Key.t() | nil}

  @doc "The key for each white, in the order for a screen."
  @spec whites() :: [Key.t()]
  def whites, do: Keyword.keys(@whites)

  @doc "The key for each colour, in the order for a screen."
  @spec colours() :: [Key.t()]
  def colours, do: Keyword.keys(@colours)

  @doc "The keys for the level and for the colours that this light has."
  @spec can(HomeAssistant.report()) :: [Key.t()]
  def can(%{attributes: %{"supported_color_modes" => [_ | _] = ways}}) do
    colours? = Enum.any?(ways, &(&1 in @with_colours))

    level = if Enum.all?(ways, &(&1 in @no_level)), do: [], else: Key.level()

    whites = if colours? or "color_temp" in ways, do: whites(), else: []
    level ++ whites ++ if(colours?, do: colours(), else: [])
  end

  def can(_report), do: []

  @doc "The level of a light, or `nil` while it is off or does not say it."
  @spec level(HomeAssistant.report()) :: 1..100 | nil
  def level(%{state: "on", attributes: %{"brightness" => level}}) when is_number(level),
    do: max(round(level * 100 / 255), @lowest)

  def level(_report), do: nil

  @doc "The lowest level. A light that is off comes on at it, by the key for brighter."
  @spec lowest() :: 1..100
  def lowest, do: @lowest

  @doc "The highest level. A light that is on and does not say its level counts as one at it."
  @spec highest() :: 1..100
  def highest, do: @highest

  @doc "How far one press of the key for brighter or darker goes."
  @spec step() :: 1..100
  def step, do: @step

  @doc """
  The level after one press of this key. Each press counts from where the light is, and not from the nearest ten: a light
  with few levels of its own can stay a bit below the one that it gets, and the next press must still change it.
  """
  @spec next(1..100, :brightness_up | :brightness_down) :: 1..100
  def next(@lowest, :brightness_up), do: @step
  def next(level, :brightness_up), do: min(level + @step, @highest)
  def next(level, :brightness_down), do: max(level - @step, @lowest)

  @doc "The one of these keys whose colour the light has now, or `nil` when none fits. A key for the level is none of them."
  @spec colour(HomeAssistant.report(), [Key.t()]) :: Key.t() | nil
  def colour(%{state: "on", attributes: attributes}, among) do
    case attributes do
      %{"color_temp_kelvin" => now} when is_number(now) and now > 0 ->
        among
        |> Enum.filter(&(&1 in whites()))
        |> nearest(&(abs(now - kelvin(&1, attributes)) / now), @near_white)

      %{"hs_color" => [place, full]} when is_number(place) and is_number(full) ->
        among
        |> Enum.filter(&(&1 in whites() or &1 in colours()))
        |> nearest(&distance({place, full}, on_the_circle(&1)), @near_colour)

      _it_does_not_say ->
        nil
    end
  end

  def colour(_off, _among), do: nil

  defp nearest(keys, how_far, limit) do
    case Enum.sort_by(for(key <- keys, do: {how_far.(key), key}), &elem(&1, 0)) do
      [{far, key} | _others] when far < limit -> key
      _none_is_near -> nil
    end
  end

  defp kelvin(key, attributes) do
    {kelvin, _colour} = @whites[key]

    kelvin
    |> max(number(attributes["min_color_temp_kelvin"], kelvin))
    |> min(number(attributes["max_color_temp_kelvin"], kelvin))
  end

  defp number(value, _without) when is_number(value), do: value
  defp number(_it_does_not_say, without), do: without

  defp on_the_circle(key) do
    case @whites[key] do
      {_kelvin, colour} -> colour
      nil -> @colours[key]
    end
  end

  defp distance(one, other) do
    {x, y} = point(one)
    {to_x, to_y} = point(other)
    :math.sqrt((x - to_x) ** 2 + (y - to_y) ** 2)
  end

  defp point({place, full}) do
    angle = place * :math.pi() / 180
    {full * :math.cos(angle), full * :math.sin(angle)}
  end

  @doc "What Home Assistant gets with `light.turn_on`, for this light to do it."
  @spec data(HomeAssistant.report(), wish()) :: map()
  def data(report, %{level: level, colour: colour}) do
    level = if level, do: %{brightness_pct: level}, else: %{}
    Map.merge(level, data_of_colour(colour, report))
  end

  defp data_of_colour(nil, _report), do: %{}

  defp data_of_colour(key, report) do
    case @colours[key] do
      {place, full} -> %{hs_color: [place, full]}
      nil -> %{color_temp_kelvin: kelvin(key, report.attributes)}
    end
  end

  @doc "Whether the light does all of this now. A level of its own can be one point beside it."
  @spec does?(HomeAssistant.report(), wish()) :: boolean()
  def does?(%{state: "on"} = report, %{level: level, colour: colour}) do
    (level == nil or abs((level(report) || @highest) - level) <= 1) and
      (colour == nil or colour(report, [colour]) == colour)
  end

  def does?(_off, _wish), do: false

  @doc """
  One action for a light in place of two, when the first one has not gone out. The newest level counts, and the newest
  colour.
  """
  @spec join(before :: HomeAssistant.action(), now :: HomeAssistant.action()) ::
          HomeAssistant.action()
  def join(%{service: "light.turn_on", data: before}, %{service: "light.turn_on"} = now) do
    colour? = is_map_key(now.data, :hs_color) or is_map_key(now.data, :color_temp_kelvin)
    kept = if colour?, do: Map.take(before, [:brightness_pct]), else: before
    %{now | data: Map.merge(kept, now.data)}
  end

  def join(_before, now), do: now
end
