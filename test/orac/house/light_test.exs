defmodule Orac.House.LightTest do
  use ExUnit.Case, async: true

  alias Orac.House.Light

  @level [:brightness_up, :brightness_down]
  @whites [:colour_cold, :colour_warm, :colour_white]
  @colours [
    :colour_blue,
    :colour_green,
    :colour_orange,
    :colour_purple,
    :colour_red,
    :colour_yellow
  ]

  describe "what a light can do" do
    test "success: Home Assistant says it" do
      assert can(["onoff"]) == []
      assert can(["brightness"]) == Enum.sort(@level)
      assert can(["color_temp"]) == Enum.sort(@level ++ @whites)
      assert can(["color_temp", "xy"]) == Enum.sort(@level ++ @whites ++ @colours)
    end

    # Home Assistant makes a colour of the white there.
    test "success: a light with colours alone has the whites too" do
      for way <- ["hs", "xy", "rgb", "rgbw", "rgbww"],
          do: assert(can([way]) == Enum.sort(@level ++ @whites ++ @colours))
    end

    test "failure: one that does not say it has no level and no colour" do
      assert can(["unknown"]) == []
      assert can([]) == []
      assert Light.can(on(%{})) == []
      assert Light.can(on(%{"supported_color_modes" => nil})) == []
    end
  end

  describe "the level" do
    test "success: it goes from 1 to 100, and Home Assistant counts to 255" do
      assert Enum.map([1, 2, 3, 26, 128, 153, 254, 255], &Light.level(at(&1))) ==
               [1, 1, 1, 10, 50, 60, 100, 100]
    end

    test "failure: a light that is off, or that does not say it, has none" do
      assert Light.level(off()) == nil
      assert Light.level(on(%{})) == nil
      assert Light.level(on(%{"brightness" => nil})) == nil
    end

    test "success: each press goes one step, from where the light is" do
      assert after_each(1, :brightness_up, 11) == [10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 100]
      assert after_each(100, :brightness_down, 11) == [90, 80, 70, 60, 50, 40, 30, 20, 10, 1, 1]
      assert after_each(34, :brightness_down, 5) == [24, 14, 4, 1, 1]
      assert Light.step() == 10
    end

    test "invariant: no press turns a light off, and each one changes it until the end" do
      for level <- 1..99, do: assert(Light.next(level, :brightness_up) in (level + 1)..100)
      for level <- 2..100, do: assert(Light.next(level, :brightness_down) in 1..(level - 1))
    end
  end

  describe "the colour" do
    test "success: a white is a temperature, and a light can be a little beside it" do
      assert colour(%{"color_temp_kelvin" => 2_700}) == :colour_warm
      assert colour(%{"color_temp_kelvin" => 2_770}) == :colour_warm
      assert colour(%{"color_temp_kelvin" => 4_000}) == :colour_white
      assert colour(%{"color_temp_kelvin" => 6_410}) == :colour_cold
      assert colour(%{"color_temp_kelvin" => 3_200}) == nil
    end

    test "success: a light that is not so warm is warm at its own end" do
      own = %{"min_color_temp_kelvin" => 3_000, "max_color_temp_kelvin" => 5_000}
      assert colour(Map.put(own, "color_temp_kelvin", 3_000)) == :colour_warm
      assert colour(Map.put(own, "color_temp_kelvin", 5_000)) == :colour_cold
    end

    test "success: a colour is a place on the circle, and a light can be a little beside it" do
      assert colour(%{"hs_color" => [0, 100]}) == :colour_red
      assert colour(%{"hs_color" => [355.0, 98.0]}) == :colour_red
      assert colour(%{"hs_color" => [240.0, 94.1]}) == :colour_blue
      assert colour(%{"hs_color" => [180, 100]}) == nil
      assert colour(%{"hs_color" => [240, 40]}) == nil
    end

    test "success: a light with no temperatures is white by its colour" do
      assert colour(%{"color_temp_kelvin" => nil, "hs_color" => [28.4, 65.7]}) == :colour_warm
      assert colour(%{"color_temp_kelvin" => nil, "hs_color" => [55, 5]}) == :colour_cold
    end

    test "failure: a light that is off, or that does not say it, has none" do
      assert Light.colour(off(), [:colour_warm]) == nil
      assert colour(%{}) == nil
      assert colour(%{"color_temp_kelvin" => nil, "hs_color" => nil}) == nil
      assert colour(%{"color_temp_kelvin" => 0}) == nil
    end

    test "failure: a colour that the light does not offer is not its colour" do
      assert Light.colour(on(%{"hs_color" => [0, 100]}), [:colour_warm]) == nil
    end
  end

  describe "what Home Assistant gets" do
    test "success: the level in 100, and the colour in its own words" do
      assert data(level: 40) == %{brightness_pct: 40}
      assert data(colour: :colour_green) == %{hs_color: [120, 100]}
      assert data(colour: :colour_warm) == %{color_temp_kelvin: 2_700}

      assert data(level: 1, colour: :colour_blue) == %{brightness_pct: 1, hs_color: [240, 100]}
    end

    test "success: a white stays where the light can go" do
      light = on(%{"min_color_temp_kelvin" => 3_000, "max_color_temp_kelvin" => 5_000})
      assert data([colour: :colour_warm], light) == %{color_temp_kelvin: 3_000}
      assert data([colour: :colour_white], light) == %{color_temp_kelvin: 4_000}
      assert data([colour: :colour_cold], light) == %{color_temp_kelvin: 5_000}
    end

    test "success: the light has done it when it says so, also one point beside it" do
      assert Light.does?(at(102), wish(level: 40))
      assert Light.does?(at(100), wish(level: 40))
      refute Light.does?(at(153), wish(level: 40))
      refute Light.does?(off(), wish(level: 40))
      assert Light.does?(on(%{}), wish(level: 100))
      refute Light.does?(on(%{}), wish(level: 40))
    end

    test "success: a colour counts beside the level" do
      green = on(%{"brightness" => 102, "hs_color" => [120, 100]})
      assert Light.does?(green, wish(level: 40, colour: :colour_green))
      refute Light.does?(green, wish(level: 60, colour: :colour_green))
      refute Light.does?(green, wish(level: 40, colour: :colour_red))
    end
  end

  describe "two actions, and the first has not gone out" do
    test "success: the newest level and the newest colour go out together" do
      assert join(%{brightness_pct: 40}, %{brightness_pct: 50}) == %{brightness_pct: 50}

      assert join(%{brightness_pct: 40}, %{hs_color: [0, 100]}) ==
               %{brightness_pct: 40, hs_color: [0, 100]}

      assert join(%{hs_color: [0, 100]}, %{brightness_pct: 40}) ==
               %{brightness_pct: 40, hs_color: [0, 100]}

      assert join(%{brightness_pct: 40}, %{}) == %{brightness_pct: 40}
    end

    # Home Assistant refuses an action with two of these.
    test "invariant: an action has one colour" do
      assert join(%{hs_color: [0, 100]}, %{color_temp_kelvin: 2_700}) ==
               %{color_temp_kelvin: 2_700}

      assert join(%{color_temp_kelvin: 2_700}, %{hs_color: [0, 100]}) == %{hs_color: [0, 100]}
    end

    test "success: off takes the place of a level, and a level the one of off" do
      off = %{service: "light.turn_off", entity: "light.den", data: %{}}
      on = action(%{brightness_pct: 40})
      assert Light.join(on, off) == off
      assert Light.join(off, on) == on
    end
  end

  defp on(attributes), do: %{state: "on", attributes: attributes}
  defp at(brightness), do: on(%{"brightness" => brightness})

  # A light that is off can still have a word from before.
  defp off do
    %{
      state: "off",
      attributes: %{"brightness" => 128, "color_temp_kelvin" => 2_700, "hs_color" => [28, 66]}
    }
  end

  defp can(ways), do: Enum.sort(Light.can(on(%{"supported_color_modes" => ways})))
  defp colour(attributes), do: Light.colour(on(attributes), @level ++ @whites ++ @colours)
  defp wish(wish), do: Map.merge(%{level: nil, colour: nil}, Map.new(wish))
  defp data(wish, light \\ on(%{})), do: Light.data(light, wish(wish))
  defp action(data), do: %{service: "light.turn_on", entity: "light.den", data: data}
  defp join(before, now), do: Light.join(action(before), action(now)).data

  defp after_each(level, key, times) do
    {levels, _last} =
      Enum.map_reduce(1..times, level, fn _time, level ->
        next = Light.next(level, key)
        {next, next}
      end)

    levels
  end
end
