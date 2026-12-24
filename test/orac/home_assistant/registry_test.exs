defmodule Orac.HomeAssistant.RegistryTest do
  use ExUnit.Case, async: true

  import Orac.TestInventory

  alias Orac.HomeAssistant.Registry

  # Tells the test of each question, and gives this answer.
  defp ask(answer) do
    test = self()

    fn type, fields ->
      send(test, {type, fields})
      answer
    end
  end

  describe "a new area" do
    test "success: it gives the id" do
      answer = {:ok, %{"area_id" => "loft_2", "name" => "Loft"}}
      assert Registry.new_area("Loft", ask(answer)) == {:ok, "loft_2"}
      assert_received {"config/area_registry/create", %{name: "Loft"}}
    end

    test "failure: it gives the reason" do
      assert Registry.new_area("Loft", ask({:error, :down})) == {:error, :down}
    end
  end

  describe "another area" do
    test "success: the whole device goes there, and once" do
      things =
        for kind <- ["media_player", "remote"], do: thing("#{kind}.tv", "TV", "den", device: "tv")

      assert Registry.move(things, "loft", [], ask({:ok, %{}})) == :ok
      assert_received {"config/device_registry/update", %{device_id: "tv", area_id: "loft"}}
      refute_received {_type, _fields}
    end

    test "success: a thing goes alone with no device, with an area of its own, or with a device that others share" do
      for {more, others} <- [
            {[device: nil], []},
            {[device: nil], [thing("switch.other", "Other", "den")]},
            {[device: "plug", own_area?: true], []},
            {[device: "plug"], [thing("switch.other", "Other", "den", device: "plug")]}
          ] do
        assert Registry.move(
                 [thing("switch.one", "One", "den", more)],
                 "loft",
                 others,
                 ask({:ok, %{}})
               ) == :ok

        assert_received {"config/entity_registry/update",
                         %{entity_id: "switch.one", area_id: "loft"}}

        refute_received {_type, _fields}
      end
    end

    test "failure: it stops at the first one that does not go" do
      things = for n <- 1..3, do: thing("light.bulb_#{n}", "Bulb", "den")

      assert Registry.move(things, "loft", [], ask({:error, "Unauthorized"})) ==
               {:error, "Unauthorized"}

      assert_received {"config/entity_registry/update", %{entity_id: "light.bulb_1"}}
      refute_received {_type, _fields}
    end
  end
end
