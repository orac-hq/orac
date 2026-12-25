defmodule Orac.Alarms.RingTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.{Alarm, Ring}
  alias Orac.TestPuck

  @seven ~U[2026-02-04 07:00:00Z]
  @puck TestPuck.device()

  describe "at the time of the alarm" do
    test "success: it rings when the device is there" do
      assert what_now(new(), TestPuck.states(), 0) == :ring
    end

    test "failure: while the device is away, it waits for up to an hour" do
      for states <- [TestPuck.away(), []] do
        assert what_now(new(), states, 0) == :wait
        assert what_now(new(), states, 59) == :wait
        assert what_now(new(), states, 60) == :too_late
      end

      assert what_now(new(), TestPuck.states(), 59) == :ring
      assert Ring.what_now(new(), nil, %{}, @seven) == :wait
    end

    # Home Assistant can start its timer and answer too late.
    test "failure: when no answer came, it can have rung all the same" do
      asked = Ring.asked(new(), @puck, Ring.states(TestPuck.states()), nil)
      stopped = [ringing: "off", rang: "2026-02-04T07:00:05+00:00"]

      for {says, what} <- [
            {[], :ring},
            {[ringing: "on", rang: "2026-02-04T07:00:01+00:00"], :rings},
            {stopped, :over},
            {[here: "2026-02-04T07:00:05+00:00"], :ring}
          ],
          do: assert({says, what_now(asked, TestPuck.states(says), 1)} == {says, what})

      # With one part only, nobody knows whether it was away, and one ring too many is better than none.
      small = TestPuck.device(%{steady: ["light.puck"]})
      states = stopped |> TestPuck.states() |> Ring.states()
      assert Ring.what_now(asked, small, states, minutes(1)) == :ring
    end
  end

  describe "after it has rung" do
    test "success: its switch says that it rings" do
      rings = TestPuck.states(ringing: "on", rang: "2026-02-04T07:00:01+00:00")
      assert what_now(rung(), rings, 1) == :rings
      assert what_now(rung(), rings, 20) == :rings
    end

    test "success: when somebody has stopped it, it is over" do
      stopped = TestPuck.states(rang: "2026-02-04T07:00:09+00:00")
      assert what_now(rung(), stopped, 1) == :over
    end

    test "success: with nothing to see, it is over after 15 minutes, because the device has stopped by itself" do
      assert what_now(rung(), TestPuck.states(), 14) == :wait
      assert what_now(rung(), TestPuck.states(), 15) == :over
    end

    # All its parts have changed when it comes back, also the switch for the ring.
    test "failure: a device that lost its power rings once more when it is back" do
      assert what_now(rung(), TestPuck.away(), 3) == :wait

      back = TestPuck.states(here: "2026-02-04T07:04:00+00:00")
      assert what_now(rung(), back, 4) == :ring
      assert what_now(rung(), back, 59) == :ring
      assert what_now(rung(), back, 60) == :over
    end

    # It rings on, and all its parts have changed.
    test "failure: after a short loss of the connection, a person can still stop it" do
      back = "2026-02-04T07:04:00+00:00"
      rings = TestPuck.states(here: back, ringing: "on")
      assert what_now(rung(), rings, 4) == :rings

      ring = Ring.asked(rung(), @puck, Ring.states(rings), @seven)
      stopped = TestPuck.states(here: back, rang: "2026-02-04T07:05:00+00:00")
      assert what_now(ring, stopped, 5) == :over
    end

    test "success: a person who only changes one thing of the device has not lost its power" do
      states =
        for state <- TestPuck.states(),
            do: if(state["entity_id"] == "light.puck", do: lamp_on(state), else: state)

      assert what_now(rung(), states, 5) == :wait
    end

    test "success: a device that says nothing of its ring is over after 15 minutes" do
      plain = TestPuck.device(%{ringing: nil, steady: []})
      states = Ring.states(TestPuck.states())
      ring = Ring.asked(new(), plain, states, @seven)

      assert Ring.what_now(ring, plain, states, minutes(14)) == :wait
      assert Ring.what_now(ring, plain, states, minutes(15)) == :over
    end

    test "success: one that a person has stopped by a word stays over" do
      back = TestPuck.states(here: "2026-02-04T07:04:00+00:00")
      assert what_now(%{rung() | over?: true}, back, 4) == :over
    end

    defp rung, do: Ring.asked(new(), @puck, Ring.states(TestPuck.states()), @seven)

    defp lamp_on(state),
      do: %{state | "state" => "on", "last_changed" => "2026-02-04T07:03:00+00:00"}
  end

  describe "the device that rings" do
    @new TestPuck.device(%{device: "new puck", satellite: "assist_satellite.new"})
    @there Ring.states([%{"entity_id" => "assist_satellite.new", "state" => "idle"}])

    test "success: it is the one of the alarm, also beside another one" do
      states = Map.merge(@there, Ring.states(TestPuck.states()))
      assert Ring.device(new(), [@new, @puck], states) == @puck
      assert Ring.device(Ring.as_alarm(new()), [@new, @puck], states) == @puck
    end

    test "failure: while it does not answer, another one in the same room rings" do
      assert Ring.device(new(), [@puck, @new], @there) == @new
      assert Ring.device(new(), [@puck, %{@new | room: "attic"}], @there) == @puck
      assert Ring.device(new(), [@puck], @there) == @puck
      assert Ring.device(new(), [], @there) == nil
    end

    # It lost its power while it rang. The person sleeps beside it, so it rings once more.
    test "success: after its ring, an alarm stays with its device" do
      assert Ring.device(rung(), [@puck, @new], @there) == @puck
    end
  end

  test "success: a device with no sound says so" do
    for {says, silent?} <- [
          {[], false},
          {[volume: 0], true},
          {[volume: 0.0], true},
          {[muted?: true], true}
        ],
        do:
          assert(
            {says, says |> TestPuck.states() |> Ring.states() |> then(&Ring.silent?(@puck, &1))} ==
              {says, silent?}
          )

    refute Ring.silent?(@puck, %{})
  end

  test "success: for 15 minutes after a ring, a person can ask for some more minutes" do
    ring = %{new() | rang: @seven}
    assert Ring.just_now?(ring, minutes(14))
    refute Ring.just_now?(ring, minutes(15))
    refute Ring.just_now?(new(), minutes(1))
  end

  test "success: one that still waits for its device is an alarm that a person can take away" do
    assert Ring.late?(new())
    refute Ring.late?(%{new() | rang: @seven})
    refute Ring.late?(%{new() | over?: true})

    alarm = Ring.as_alarm(new())
    assert {alarm.id, alarm.device, alarm.room} == {"a", "puck", "loft"}
    assert Alarm.next(alarm) == @seven
  end

  defp new, do: %Ring{id: "a", device: "puck", room: "loft", due: @seven}

  defp what_now(ring, states, later),
    do: Ring.what_now(ring, @puck, Ring.states(states), minutes(later))

  defp minutes(later), do: DateTime.add(@seven, later, :minute)
end
