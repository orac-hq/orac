defmodule Orac.Alarms.DueTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.{Alarm, Due, Ring}
  alias Orac.TestPuck

  # A Wednesday.
  @seven ~U[2026-02-04 07:00:00Z]

  @once %Alarm{
    id: "once",
    rings: {:once, ~N[2026-02-04 07:00:00]},
    device: "puck",
    room: "loft",
    since: ~U[2026-02-03 20:00:00Z]
  }

  @each %{@once | id: "each", rings: {:each, [3, 4], ~T[07:00:00]}}
  @ring %Ring{id: "new", device: "puck", room: "loft", due: @seven}

  test "success: an alarm rings at its time, and only one that repeats is still there" do
    assert look([@once], %{}, -1) == {{[@once], %{}}, []}
    assert look([@once], %{}, 0) == {{[], %{"puck" => @ring}}, []}
    assert look([@each], %{}, 0) == {{[%{@each | since: @seven}], %{"puck" => @ring}}, []}
  end

  test "failure: one that Orac sees an hour too late never rings, and neither does one that the clock has gone past" do
    never = &%{{:missed, "puck"} => Ring.missed(@ring, &1)}
    assert look([@once], %{}, 59) == {{[], %{"puck" => @ring}}, []}
    assert look([@once], %{}, 60) == {{[], never.(:off)}, [:off]}

    set_too_late = %{@once | since: minutes(1)}
    assert look([set_too_late], %{}, 1) == {{[], never.(:clock)}, [:clock]}
  end

  test "success: a ring that is over stays for a quarter of an hour, and one that never rang stays until somebody knows" do
    over = %{@ring | rang: @seven, over?: true}
    assert look([], %{"puck" => over}, 14) == {{[], %{"puck" => over}}, []}
    assert look([], %{"puck" => over}, 15) == {{[], %{}}, []}

    missed = %{{:missed, "puck"} => Ring.missed(@ring, :away)}
    assert look([], missed, 10_000) == {{[], missed}, []}
  end

  # The clock was ahead when it had to ring.
  test "success: a ring whose time is still to come is an alarm again, but not beside the one that repeats" do
    rings = %{"puck" => @ring}
    again = Ring.as_alarm(@ring)
    assert look([], rings, -1) == {{[again], %{}}, []}
    assert look([@each], rings, -1) == {{[@each], %{}}, []}

    elsewhere = %{@each | device: "another puck"}
    assert look([elsewhere], rings, -1) == {{[again, elsewhere], %{}}, []}
  end

  test "success: two alarms at the same time on one device ring once" do
    assert look([@once, @each], %{}, 0) ==
             {{[%{@each | since: @seven}], %{"puck" => @ring}}, []}
  end

  defp look(alarms, rings, later),
    do: Due.look({alarms, rings}, minutes(later), TestPuck.clock()[:moment], fn -> "new" end)

  defp minutes(later), do: DateTime.add(@seven, later, :minute)
end
