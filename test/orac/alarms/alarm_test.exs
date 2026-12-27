defmodule Orac.Alarms.AlarmTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.Alarm
  alias Orac.TestPuck

  # A Tuesday.
  @evening ~U[2026-02-03 20:00:00Z]

  describe "the next ring" do
    test "success: one for a single time rings then, and never again" do
      alarm = alarm({:once, ~N[2026-02-04 07:00:00]})
      assert next(alarm) == ~U[2026-02-04 07:00:00Z]
      assert next(%{alarm | since: ~U[2026-02-04 07:00:00Z]}) == nil
    end

    test "success: one so long from now rings at that moment" do
      alarm = alarm({:at, ~U[2026-02-03 20:09:00Z]})
      assert next(alarm) == ~U[2026-02-03 20:09:00Z]
      assert next(%{alarm | since: ~U[2026-02-03 20:09:00Z]}) == nil
    end

    test "success: one that repeats rings on the next of its days" do
      for {days, time, next} <- [
            {[3], ~T[07:00:00], ~U[2026-02-04 07:00:00Z]},
            {[2], ~T[22:00:00], ~U[2026-02-03 22:00:00Z]},
            {[2], ~T[20:00:00], ~U[2026-02-10 20:00:00Z]},
            {[6, 7], ~T[09:00:00], ~U[2026-02-07 09:00:00Z]},
            # At the end of that day.
            {[2], ~T[00:00:00], ~U[2026-02-04 00:00:00Z]},
            {[5], ~T[00:00:00], ~U[2026-02-07 00:00:00Z]}
          ],
          do: assert({days, time, next(alarm({:each, days, time}))} == {days, time, next})
    end

    # Tuesday at 20:00 in Los Angeles is Wednesday at UTC, and Wednesday at 09:00 in Auckland is still Tuesday there.
    test "success: far from UTC, that is a day of the house" do
      for {ahead, since, time, next} <- [
            {-8, ~U[2026-02-04 04:00:00Z], ~T[22:00:00], ~U[2026-02-04 06:00:00Z]},
            {13, ~U[2026-02-03 20:00:00Z], ~T[10:00:00], ~U[2026-02-03 21:00:00Z]}
          ] do
        alarm = %{alarm({:each, [1, 2, 3, 4, 5, 6, 7], time}) | since: since}
        assert {ahead, Alarm.next(alarm, TestPuck.clock(ahead)[:moment])} == {ahead, next}
      end
    end

    test "success: it leaves out the days that a person has taken out" do
      alarm = alarm({:each, [1, 2, 3, 4, 5], ~T[07:00:00]})
      without = %{alarm | except: [~D[2026-02-04], ~D[2026-02-05]]}
      assert next(without) == ~U[2026-02-06 07:00:00Z]
      assert next(%{without | rings: {:each, [3, 5], ~T[00:00:00]}}) == ~U[2026-02-07 00:00:00Z]
    end

    defp next(alarm), do: Alarm.next(alarm, TestPuck.clock()[:moment])
  end

  describe "what is left of it later" do
    test "success: before its time, it is as it was" do
      alarm = alarm({:once, ~N[2026-02-04 07:00:00]})
      assert until(alarm, ~U[2026-02-04 06:59:59Z]) == {alarm, nil}
    end

    test "success: at its time, it rings, and one for a single time is gone" do
      alarm = alarm({:once, ~N[2026-02-04 07:00:00]})
      ring = ~U[2026-02-04 07:00:00Z]
      assert until(alarm, ring) == {nil, ring}
    end

    test "success: one that repeats goes on, and only its last ring counts" do
      alarm = alarm({:each, [1, 2, 3, 4, 5], ~T[07:00:00]})
      assert {left, ~U[2026-02-06 07:00:00Z]} = until(alarm, ~U[2026-02-07 12:00:00Z])
      assert next(left) == ~U[2026-02-09 07:00:00Z]
    end

    test "success: a day that is over needs no exception any more" do
      alarm = alarm({:each, [1, 2, 3, 4, 5], ~T[07:00:00]})
      without = %{alarm | except: [~D[2026-02-10], ~D[2026-02-04]]}
      assert {left, ~U[2026-02-06 07:00:00Z]} = until(without, ~U[2026-02-07 12:00:00Z])
      assert left.except == [~D[2026-02-10]]
    end

    test "success: so it is at midnight, and the exception of the next day stays" do
      each_day = alarm({:each, [1, 2, 3, 4, 5, 6, 7], ~T[00:00:00]})
      without = %{each_day | except: [~D[2026-02-03], ~D[2026-02-05]]}
      assert {left, ~U[2026-02-05 00:00:00Z]} = until(without, ~U[2026-02-05 12:00:00Z])
      assert next(left) == ~U[2026-02-07 00:00:00Z]
    end

    # The clock of the computer was a day ahead for a while, and the alarm of the next days has rung for that.
    test "failure: after a clock that was ahead, it does not stay silent until then" do
      alarm = alarm({:each, [1, 2, 3, 4, 5], ~T[07:00:00]})
      ahead = %{alarm | since: ~U[2026-02-05 07:00:00Z]}
      assert until(ahead, @evening) == {alarm, nil}

      # A clock that goes back by some minutes must not let it ring twice.
      a_bit_ahead = %{alarm | since: ~U[2026-02-03 20:59:59Z]}
      assert until(a_bit_ahead, @evening) == {a_bit_ahead, nil}
    end

    defp until(alarm, now), do: Alarm.until(alarm, now, TestPuck.clock()[:moment])
  end

  test "success: it says whether it is still to ring at one moment" do
    seven = ~U[2026-02-04 07:00:00Z]
    moment = TestPuck.clock()[:moment]
    without = %{alarm({:each, [3, 4], ~T[07:00:00]}) | except: [~D[2026-02-04]]}

    for {rings_then?, alarm} <- [
          {true, alarm({:once, ~N[2026-02-04 07:00:00]})},
          {true, alarm({:at, seven})},
          {true, alarm({:each, [3, 4], ~T[07:00:00]})},
          {false, alarm({:once, ~N[2026-02-04 07:00:01]})},
          {false, alarm({:each, [4], ~T[07:00:00]})},
          {false, without},
          {false, %{alarm({:each, [3, 4], ~T[07:00:00]}) | since: seven}}
        ],
        do: assert({alarm, Alarm.rings_at?(alarm, seven, moment)} == {alarm, rings_then?})
  end

  describe "its voice device" do
    test "success: when its own one is gone, it is the one in its room, or the only one there is" do
      own = TestPuck.device()
      new = TestPuck.device(%{device: "new puck"})
      attic = TestPuck.device(%{device: "attic puck", room: "attic"})
      cellar = TestPuck.device(%{device: "cellar puck", room: "cellar"})
      alarm = alarm({:once, ~N[2026-02-04 07:00:00]})

      for {devices, device} <- [
            {[attic, new, own], own},
            {[attic, new], new},
            {[attic], attic},
            {[attic, cellar], nil},
            {[], nil}
          ],
          do: assert({devices, Alarm.device(alarm, devices)} == {devices, device})
    end

    test "success: with no room, it is only its own one, or the only one there is" do
      alarm = %{alarm({:once, ~N[2026-02-04 07:00:00]}) | device: "old puck", room: nil}
      [one, another] = for name <- ["one", "two"], do: TestPuck.device(%{device: name, room: nil})
      assert Alarm.device(alarm, [one]) == one
      assert Alarm.device(alarm, [one, another]) == nil
    end
  end

  test "invariant: it rings at the same time of the clock after the clocks change" do
    moment = TestPuck.summer_time()[:moment]
    alarm = alarm({:each, [1, 2, 3, 4, 5, 6, 7], ~T[07:00:00]})
    before = %{alarm | since: ~U[2026-03-27 20:00:00Z]}

    assert Alarm.next(before, moment) == ~U[2026-03-28 07:00:00Z]
    {later, _ring} = Alarm.until(before, ~U[2026-03-28 08:00:00Z], moment)
    assert Alarm.next(later, moment) == ~U[2026-03-29 06:00:00Z]
  end

  defp alarm(rings), do: %Alarm{rings: rings, device: "puck", room: "loft", since: @evening}
end
