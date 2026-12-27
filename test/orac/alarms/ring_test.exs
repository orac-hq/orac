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
            {stopped, :stopped},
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
      assert what_now(rung(), stopped, 1) == :stopped
    end

    test "success: after 15 minutes, a device stops by itself, and nobody has done it" do
      stopped = TestPuck.states(rang: "2026-02-04T07:15:01+00:00")
      assert what_now(rung(), stopped, 15) == :over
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
      assert what_now(ring, stopped, 5) == :stopped
    end

    # Home Assistant keeps an entity in its list that the device does not have any more. It never changes.
    test "failure: a part that Home Assistant did not reach before the ring says nothing" do
      old_part = %{
        "entity_id" => "number.puck_old",
        "state" => "unavailable",
        "last_changed" => "2026-02-01T10:00:00+00:00"
      }

      puck = TestPuck.device(%{steady: ["number.puck_old" | @puck.steady]})
      states = &Ring.states([old_part | TestPuck.states(&1)])
      ring = Ring.asked(new(), puck, states.([]), @seven)

      for {says, what} <- [
            {[here: "2026-02-04T07:04:00+00:00"], :ring},
            {[rang: "2026-02-04T07:00:09+00:00"], :stopped},
            {[], :wait}
          ],
          do: assert({says, Ring.what_now(ring, puck, states.(says), minutes(5))} == {says, what})
    end

    # Its parts come back one after the other. When its switch comes last, nobody has turned it off.
    test "failure: a switch that Home Assistant did not reach before the ring does not say that somebody has stopped it" do
      [satellite, speaker, timers, switch | steady] = TestPuck.states()
      not_yet = %{switch | "state" => "unavailable"}
      states = Ring.states([satellite, speaker, timers, not_yet | steady])
      there = TestPuck.states(rang: "2026-02-04T07:00:01+00:00")

      assert new() |> Ring.asked(@puck, states, @seven) |> what_now(there, 1) == :wait
      assert new() |> Ring.asked(@puck, states, nil) |> what_now(there, 1) == :ring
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

    # Home Assistant can refuse the ring for the first one.
    test "success: the others in the room come after it, and one that is away is none of them" do
      there = Map.merge(@there, Ring.states(TestPuck.states()))
      attic = %{@new | device: "attic puck", room: "attic"}
      away = %{@new | device: "old puck", satellite: "assist_satellite.old"}
      devices = [attic, away, @new, @puck]

      assert Ring.devices(new(), devices, there) == [@puck, @new]
      assert Ring.devices(new(), devices, @there) == [@new]
      assert Ring.devices(new(), [attic, away, @puck], @there) == [@puck]
      assert Ring.devices(new(), [attic, away], there) == [away]
      assert Ring.devices(%{new() | room: nil}, [%{@new | room: nil}, attic], there) == []
      assert Ring.devices(rung(), devices, there) == [@puck]
    end

    # It lost its power while it rang. The person sleeps beside it, so it rings once more.
    test "success: after its ring, an alarm stays with its device" do
      assert Ring.device(rung(), [@puck, @new], @there) == @puck
    end
  end

  describe "the sound" do
    @unmute {"volume_mute", "media_player.puck", %{is_volume_muted: false}}
    @turn_up {"volume_set", "media_player.puck", %{volume_level: 0.6}}

    test "success: it comes on when nobody would hear the ring, and else it stays as it is" do
      for {says, services} <- [
            {[], []},
            {[volume: 0.01], []},
            {[volume: 0], [@turn_up]},
            {[volume: 0.0], [@turn_up]},
            {[volume: 7.450580596923828e-9], [@turn_up]},
            {[muted?: true], [@unmute]},
            {[volume: 0, muted?: true], [@unmute, @turn_up]}
          ] do
        states = says |> TestPuck.states() |> Ring.states()
        assert {says, Ring.sound_on(@puck, states)} == {says, services}
        assert {says, Ring.silent?(@puck, states)} == {says, services != []}
      end
    end

    # Nobody knows from which one the ring comes.
    test "success: of several speakers, that goes for each one" do
      puck = %{
        @puck
        | speakers: ["media_player.puck", "media_player.second", "media_player.third"]
      }

      second = %{"entity_id" => "media_player.second", "attributes" => %{"volume_level" => 0}}
      states = Ring.states([second | TestPuck.states(muted?: true)])

      assert Ring.sound_on(puck, states) ==
               [@unmute, {"volume_set", "media_player.second", %{volume_level: 0.6}}]
    end

    test "success: with nothing known of it, it stays as it is" do
      assert Ring.sound_on(@puck, %{}) == []
      refute Ring.silent?(@puck, %{})
    end
  end

  test "success: for 15 minutes after a ring, a person can ask for some more minutes" do
    ring = %{new() | rang: @seven}
    assert Ring.just_now?(ring, minutes(14))
    refute Ring.just_now?(ring, minutes(15))
    refute Ring.just_now?(new(), minutes(1))

    # The clock was ahead when it rang, by a little and by much.
    assert Ring.just_now?(ring, minutes(-14))
    refute Ring.just_now?(ring, minutes(-15))
  end

  # A look that comes later than the end of the hour is the first one after a new start, and the device can be back by then.
  test "success: it says why it has not rung in its hour" do
    away = Ring.states(TestPuck.away())
    there = Ring.states(TestPuck.states())

    for {states, minutes, why} <- [
          {away, 60, :away},
          {there, 60, :cannot},
          {away, 65, :off},
          {there, 65, :off}
        ],
        do:
          assert(
            {minutes, Ring.why_not(new(), @puck, states, minutes(minutes))} == {minutes, why}
          )
  end

  test "invariant: a look that comes in time after the hour is not the first one after a new start" do
    away = Ring.states(TestPuck.away())
    now = DateTime.add(minutes(60), Ring.next_look(new()))
    assert Ring.why_not(new(), @puck, away, now) == :away
  end

  test "success: one that still waits can have a device that answers" do
    there = Ring.states(TestPuck.states())
    assert Ring.why_late(@puck, Ring.states(TestPuck.away())) == :away
    assert Ring.why_late(@puck, there) == :cannot
    assert Ring.why_late(nil, there) == :away
  end

  test "success: one whose time is still to come is there because the clock was ahead" do
    assert Ring.early?(new(), minutes(-1))
    refute Ring.early?(new(), minutes(0))
    refute Ring.early?(%{new() | rang: @seven}, minutes(-1))
  end

  test "success: of two on one device, the one that can still ring counts, then the one that is not over, then the later one" do
    rang = %{new() | id: "b", rang: @seven, due: minutes(5)}
    over = %{rang | id: "c", over?: true, due: minutes(10)}
    later = %{new() | id: "d", due: minutes(1)}

    for {one, another, counts} <- [
          {new(), rang, new()},
          {rang, over, rang},
          {new(), later, later}
        ],
        two <- [[one, another], [another, one]] do
      rings = Enum.reduce(two, %{}, &Ring.put(&2, &1, minutes(20)))
      assert {two, rings} == {two, %{"puck" => counts}}
    end

    # One that never rang does not take the place of the next one.
    missed = Ring.missed(new(), :away)

    assert %{"puck" => later} |> Ring.put(missed, minutes(70)) ==
             %{"puck" => later, {:missed, "puck"} => missed}
  end

  test "success: one that still waits for its device is an alarm that a person can take away" do
    assert Ring.late?(new())
    refute Ring.late?(%{new() | rang: @seven})
    refute Ring.late?(%{new() | over?: true})

    alarm = Ring.as_alarm(new())
    assert {alarm.id, alarm.device, alarm.room} == {"a", "puck", "loft"}
    assert Alarm.next(alarm, TestPuck.clock()[:moment]) == @seven
  end

  defp new, do: %Ring{id: "a", device: "puck", room: "loft", due: @seven}

  defp what_now(ring, states, later),
    do: Ring.what_now(ring, @puck, Ring.states(states), minutes(later))

  defp minutes(later), do: DateTime.add(@seven, later, :minute)
end
