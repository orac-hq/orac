defmodule Orac.HomeAssistant.RegistryTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Orac.HouseCase, only: [log_from: 2]
  import Orac.TestInventory

  alias Orac.HomeAssistant.Registry

  @loft %{id: "loft", name: "Loft"}

  # Tells the test of each question, and gives this answer.
  defp ask(answer) do
    test = self()

    fn type, fields ->
      send(test, {type, fields})
      answer
    end
  end

  # The log is one for all tests, so no other one has a room with this name.
  test "success: the log says what has changed in Home Assistant, and nothing when it refuses" do
    log_from(Registry, :info)
    things = for name <- ["lantern", "heater"], do: thing("switch.orangery_#{name}", name, nil)
    move = &Registry.move(things, %{id: nil, name: "Orangery"}, [], ask(&1))

    log = capture_log(fn -> move.({:ok, %{"area_id" => "orangery"}}) end)
    assert log =~ "Home Assistant has a new area: Orangery"
    assert log =~ "of Home Assistant: switch.orangery_lantern, switch.orangery_heater"

    refute capture_log(fn -> move.({:error, "Unauthorized"}) end) =~ "rangery"
  end

  describe "another area" do
    test "success: the whole device goes there, and once" do
      things =
        for kind <- ["media_player", "remote"], do: thing("#{kind}.tv", "TV", "den", device: "tv")

      assert Registry.move(things, @loft, [], ask({:ok, %{}})) == {:ok, @loft}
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
                 @loft,
                 others,
                 ask({:ok, %{}})
               ) == {:ok, @loft}

        assert_received {"config/entity_registry/update",
                         %{entity_id: "switch.one", area_id: "loft"}}

        refute_received {_type, _fields}
      end
    end

    # Home Assistant refuses an area of its own for such a thing.
    test "success: one with no name of its own takes its device along, and the others stay in their area" do
      one = thing("switch.strip", "Strip", "den", device: "strip", main?: true)
      two = thing("switch.strip_2", "Strip 2", "den", device: "strip")
      own = thing("switch.strip_3", "Strip 3", "attic", device: "strip", own_area?: true)
      other = thing("switch.other", "Other", "den", device: "other")

      assert Registry.move([one], @loft, [two, own, other], ask({:ok, %{}})) == {:ok, @loft}

      assert received() == [
               {"config/entity_registry/update", %{entity_id: "switch.strip_2", area_id: "den"}},
               {"config/device_registry/update", %{device_id: "strip", area_id: "loft"}}
             ]
    end

    # An older version of Home Assistant takes such an area.
    test "success: one with no name of its own first loses an area that it has all the same" do
      one = thing("light.lamp", "Lamp", "den", device: "lamp", main?: true, own_area?: true)
      assert Registry.move([one], @loft, [], ask({:ok, %{}})) == {:ok, @loft}

      assert received() == [
               {"config/entity_registry/update", %{entity_id: "light.lamp", area_id: nil}},
               {"config/device_registry/update", %{device_id: "lamp", area_id: "loft"}}
             ]
    end

    # Each question so far, in its order.
    defp received do
      receive do
        {type, fields} -> [{type, fields} | received()]
      after
        0 -> []
      end
    end

    test "failure: it stops at the first one that does not go" do
      things = for n <- 1..3, do: thing("light.bulb_#{n}", "Bulb", "den")

      assert Registry.move(things, @loft, [], ask({:error, "Unauthorized"})) ==
               {:error, "Unauthorized"}

      assert_received {"config/entity_registry/update", %{entity_id: "light.bulb_1"}}
      refute_received {_type, _fields}
    end

    test "success: one that is not there yet comes first, and Home Assistant gives it its id" do
      answer = ask({:ok, %{"area_id" => "loft_2", "name" => "Loft"}})
      new = %{id: nil, name: "Loft"}

      assert Registry.move([thing("light.one", "One", nil)], new, [], answer) ==
               {:ok, %{id: "loft_2", name: "Loft"}}

      assert_received {"config/area_registry/create", %{name: "Loft"}}
      assert_received {"config/entity_registry/update", %{area_id: "loft_2"}}
    end

    test "failure: without the new one, nothing goes anywhere" do
      things = [thing("light.one", "One", nil)]

      assert Registry.move(things, %{id: nil, name: "Loft"}, [], ask({:error, :down})) ==
               {:error, :down}

      assert_received {"config/area_registry/create", %{name: "Loft"}}
      refute_received {_type, _fields}
    end
  end

  describe "what Home Assistant has after that" do
    defp done(things, others, at \\ 1),
      do: %{things: things, others: others, area: @loft, at: at}

    defp areas_after(things, moved, others \\ []) do
      before = inventory([{"den", "Den"}], things)
      {now, _moves} = Registry.with_moves(before, [done(moved, others)])
      assert now.areas == [%{id: "den", name: "Den"}, @loft]
      for thing <- now.things, do: {thing.entity, thing.area, thing.own_area?}
    end

    test "success: each part of the device is there, but not one with an area of its own" do
      tv = thing("media_player.tv", "TV", "den", device: "tv")
      light = thing("light.tv", "Light", "den", device: "tv")
      own = thing("switch.tv", "Socket", "den", device: "tv", own_area?: true)
      other = thing("light.other", "Other", "den", device: "other")

      assert areas_after([tv, light, own, other], [tv]) == [
               {"media_player.tv", "loft", false},
               {"light.tv", "loft", false},
               {"switch.tv", "den", true},
               {"light.other", "den", false}
             ]
    end

    test "success: a thing that goes alone has this area as its own" do
      [one, two] = for n <- 1..2, do: thing("switch.plug_#{n}", "Plug", nil, device: "plug")

      assert areas_after([one, two], [one], [two]) ==
               [{"switch.plug_1", "loft", true}, {"switch.plug_2", nil, false}]
    end

    test "success: one with no name of its own takes along what has no area, and nothing else" do
      one = thing("switch.strip", "Strip", nil, device: "strip", main?: true)
      two = thing("switch.strip_2", "Strip 2", nil, device: "strip")
      own = thing("switch.strip_3", "Strip 3", "den", device: "strip", own_area?: true)

      assert areas_after([one, two, own], [one], [two, own]) == [
               {"switch.strip", "loft", false},
               {"switch.strip_2", "loft", false},
               {"switch.strip_3", "den", true}
             ]

      [one, two] = for one <- [one, two], do: %{one | area: "den"}

      assert areas_after([%{one | own_area?: true}, two], [%{one | own_area?: true}], [two]) ==
               [{"switch.strip", "loft", false}, {"switch.strip_2", "den", true}]
    end

    test "success: an area that was there before is there once" do
      lamp = thing("light.lamp", "Lamp", nil)
      before = inventory([{"loft", "Loft"}], [lamp])
      {now, _moves} = Registry.with_moves(before, [done([lamp], [])])
      assert now == inventory([{"loft", "Loft"}], [%{lamp | area: "loft", own_area?: true}])
    end

    # The person can have put the lamp somewhere else since then.
    test "invariant: a move counts only on top of lists that are older" do
      [lamp, fan] = for name <- ["lamp", "fan"], do: thing("switch.#{name}", name, nil)
      before = %{inventory([{"loft", "Loft"}], [lamp, fan]) | asked: 5}
      [older, newer] = for {one, at} <- [{lamp, 4}, {fan, 6}], do: done([one], [], at)

      assert {now, [^newer]} = Registry.with_moves(before, [older, newer])
      assert for(thing <- now.things, do: thing.area) == [nil, "loft"]
    end
  end
end
