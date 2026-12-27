defmodule Orac.Alarms.SpokenTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.{Alarm, Spoken}
  alias Orac.TestPuck

  # A Tuesday.
  @evening ~U[2026-02-03 20:00:00Z]
  @one_in_the_night ~U[2026-02-04 01:00:00Z]
  @weekdays [1, 2, 3, 4, 5]

  describe "when a new one rings" do
    test "success: with no day, it is the next time that the clock shows this" do
      assert rings(%{time: ~T[07:00:00]}) == {:once, ~N[2026-02-04 07:00:00]}
      assert rings(%{time: ~T[22:30:00]}) == {:once, ~N[2026-02-03 22:30:00]}
      assert rings(%{time: ~T[20:00:00]}) == {:once, ~N[2026-02-04 20:00:00]}
    end

    test "success: with a day, it is on that one" do
      for {day, rings} <- [
            {:today, ~N[2026-02-03 21:00:00]},
            {:tomorrow, ~N[2026-02-04 21:00:00]},
            {6, ~N[2026-02-07 21:00:00]},
            {2, ~N[2026-02-03 21:00:00]},
            {~D[2026-03-01], ~N[2026-03-01 21:00:00]}
          ],
          do: assert({day, rings(%{time: ~T[21:00:00], day: day})} == {day, {:once, rings}})
    end

    # On Tuesday at 20:00 in Los Angeles, it is Wednesday at UTC. On Wednesday at 09:00 in Auckland, it is still Tuesday there.
    test "success: far from UTC, that is the day of the house" do
      for {ahead, now, day, date} <- [
            {-8, ~U[2026-02-04 04:00:00Z], :today, ~D[2026-02-03]},
            {-8, ~U[2026-02-04 04:00:00Z], :tomorrow, ~D[2026-02-04]},
            {-8, ~U[2026-02-04 04:00:00Z], 2, ~D[2026-02-03]},
            {13, ~U[2026-02-03 20:00:00Z], :today, ~D[2026-02-04]},
            {13, ~U[2026-02-03 20:00:00Z], :tomorrow, ~D[2026-02-05]},
            {13, ~U[2026-02-03 20:00:00Z], 3, ~D[2026-02-04]}
          ] do
        clock = Map.new([now: now] ++ TestPuck.clock(ahead))
        nine = NaiveDateTime.new!(date, ~T[21:00:00])

        assert {ahead, day, Spoken.rings(words(%{time: ~T[21:00:00], day: day}), clock)} ==
                 {ahead, day, {:ok, {:once, nine}}}
      end
    end

    # The clock shows the next date then (`Orac.Alarms.Day`).
    test "success: midnight is the end of the day that the person names" do
      for {day, rings} <- [
            {nil, ~N[2026-02-04 00:00:00]},
            {:today, ~N[2026-02-04 00:00:00]},
            {:tomorrow, ~N[2026-02-05 00:00:00]},
            {2, ~N[2026-02-04 00:00:00]},
            {5, ~N[2026-02-07 00:00:00]},
            {~D[2026-02-28], ~N[2026-03-01 00:00:00]}
          ],
          do: assert({day, rings(%{time: ~T[00:00:00], day: day})} == {day, {:once, rings}})

      # In the night, that is the coming one, whatever they call it.
      for day <- [nil, :today, :tomorrow, 3],
          words = %{time: ~T[00:00:00], day: day},
          do:
            assert(
              {day, rings(words, @one_in_the_night)} == {day, {:once, ~N[2026-02-05 00:00:00]}}
            )
    end

    test "success: today's day of the week is the one of next week, when the time is over" do
      assert rings(%{time: ~T[07:00:00], day: 2}) == {:once, ~N[2026-02-10 07:00:00]}
    end

    test "success: tonight at one is after midnight" do
      assert rings(%{time: ~T[01:00:00], day: :today}) == {:once, ~N[2026-02-04 01:00:00]}
    end

    test "success: for somebody who is awake after midnight, tomorrow is this morning" do
      assert rings(%{time: ~T[07:00:00], day: :tomorrow}, @one_in_the_night) ==
               {:once, ~N[2026-02-04 07:00:00]}

      assert rings(%{time: ~T[00:30:00], day: :tomorrow}, @one_in_the_night) ==
               {:once, ~N[2026-02-05 00:30:00]}
    end

    test "success: one that repeats keeps its days, and one so long from now its moment" do
      assert rings(%{time: ~T[06:30:00], each: @weekdays}) == {:each, @weekdays, ~T[06:30:00]}
      assert rings(%{minutes: 20}) == {:at, ~U[2026-02-03 20:20:00Z]}
    end

    test "failure: a time that is over on that day comes back" do
      assert Spoken.rings(words(%{time: ~T[07:00:00], day: :today}), clock()) ==
               {:over, ~N[2026-02-03 07:00:00]}

      assert Spoken.rings(words(%{time: ~T[07:00:00], day: ~D[2026-02-01]}), clock()) ==
               {:over, ~N[2026-02-01 07:00:00]}
    end

    test "success: whether it rings within some hours goes by its next time" do
      for {words, within?} <- [
            {%{time: ~T[02:00:00]}, true},
            {%{time: ~T[02:01:00]}, false},
            {%{time: ~T[01:00:00], day: :tomorrow}, true},
            {%{time: ~T[21:00:00], day: 2}, true},
            {%{time: ~T[21:00:00], day: 3}, false},
            # Just over, so it is the one of tomorrow.
            {%{time: ~T[20:00:00]}, false},
            {%{time: ~T[19:00:00], day: :today}, false},
            {%{time: ~T[21:00:00], each: [2]}, false},
            {%{minutes: 360}, true},
            {%{minutes: 361}, false},
            {%{}, false}
          ] do
        here = DateTime.to_naive(@evening)
        assert {words, Spoken.within?(words(words), 6 * 3_600, here)} == {words, within?}
      end
    end

    test "success: a person hears in how many days it rings, also when that is over" do
      evening = DateTime.to_naive(@evening)
      night = DateTime.to_naive(@one_in_the_night)

      for {time, day, here, rings, days, early?} <- [
            {~T[07:00:00], :tomorrow, evening, ~N[2026-02-04 07:00:00], 1, false},
            {~T[07:00:00], :tomorrow, night, ~N[2026-02-04 07:00:00], 0, true},
            {~T[03:00:00], :today, evening, ~N[2026-02-04 03:00:00], 1, false},
            {~T[00:00:00], :today, evening, ~N[2026-02-04 00:00:00], 0, false},
            {~T[07:00:00], :today, evening, ~N[2026-02-03 07:00:00], 0, false},
            {~T[07:00:00], ~D[2026-02-01], evening, ~N[2026-02-01 07:00:00], -2, false}
          ] do
        heard = time |> Spoken.once(day, here) |> Spoken.heard(here)
        assert {time, day, heard} == {time, day, %{rings: rings, days: days, early?: early?}}
      end
    end

    defp rings(words, now \\ @evening) do
      {:ok, rings} = Spoken.rings(words(words), clock(now))
      rings
    end

    defp words(words), do: Map.merge(%{time: nil, minutes: nil, day: nil, each: []}, words)
  end

  describe "when an alarm gets another time" do
    # An evening and the hours after midnight are one night.
    test "success: it stays on its day, or in its night" do
      for {before, time, day} <- [
            {~N[2026-02-07 07:00:00], ~T[23:30:00], ~D[2026-02-07]},
            {~N[2026-02-07 23:30:00], ~T[00:30:00], ~D[2026-02-08]},
            {~N[2026-02-07 20:00:00], ~T[03:59:00], ~D[2026-02-08]},
            {~N[2026-02-07 19:59:00], ~T[03:59:00], ~D[2026-02-07]},
            {~N[2026-02-07 23:30:00], ~T[04:00:00], ~D[2026-02-07]},
            {~N[2026-02-08 00:30:00], ~T[23:30:00], ~D[2026-02-07]},
            {~N[2026-02-08 00:30:00], ~T[07:00:00], ~D[2026-02-08]},
            # Midnight is the end of an evening.
            {~N[2026-02-07 07:00:00], ~T[00:00:00], ~D[2026-02-07]},
            {~N[2026-02-07 23:00:00], ~T[00:00:00], ~D[2026-02-07]},
            {~N[2026-02-08 00:30:00], ~T[00:00:00], ~D[2026-02-07]},
            {~N[2026-02-08 00:00:00], ~T[00:30:00], ~D[2026-02-08]},
            {~N[2026-02-08 00:00:00], ~T[23:30:00], ~D[2026-02-07]},
            {~N[2026-02-08 00:00:00], ~T[07:00:00], ~D[2026-02-07]}
          ],
          do: assert({before, time, Spoken.day_at(before, time)} == {before, time, day})
    end

    test "success: of the two times that a clock with 12 hours shows alike, the nearer one counts" do
      for {time, other, nearer} <- [
            {~T[08:00:00], ~T[19:00:00], ~T[20:00:00]},
            {~T[20:00:00], ~T[19:00:00], ~T[20:00:00]},
            {~T[08:00:00], ~T[07:00:00], ~T[08:00:00]},
            {~T[13:00:00], ~T[23:00:00], ~T[01:00:00]},
            # Both are six hours away.
            {~T[01:00:00], ~T[19:00:00], ~T[01:00:00]}
          ],
          do: assert({time, other, Spoken.nearer(time, other)} == {time, other, nearer})
    end

    # "Let me sleep until twelve", some minutes after the ring.
    test "success: of the times that a person can mean, the one counts that the clock shows next" do
      for {rang, time, next} <- [
            {~N[2026-02-03 07:00:00], ~T[08:00:00], {~D[2026-02-03], ~T[08:00:00]}},
            {~N[2026-02-03 07:00:00], ~T[00:00:00], {~D[2026-02-03], ~T[12:00:00]}},
            {~N[2026-02-03 11:30:00], ~T[01:00:00], {~D[2026-02-03], ~T[13:00:00]}},
            {~N[2026-02-03 21:00:00], ~T[10:00:00], {~D[2026-02-03], ~T[22:00:00]}},
            # Midnight is the end of the day of the ring.
            {~N[2026-02-03 21:00:00], ~T[00:00:00], {~D[2026-02-03], ~T[00:00:00]}},
            {~N[2026-02-03 23:30:00], ~T[01:00:00], {~D[2026-02-04], ~T[01:00:00]}},
            {~N[2026-02-04 00:00:00], ~T[01:00:00], {~D[2026-02-04], ~T[01:00:00]}},
            {~N[2026-02-04 02:00:00], ~T[10:00:00], {~D[2026-02-04], ~T[10:00:00]}},
            # That is only the next morning.
            {~N[2026-02-03 21:00:00], ~T[08:00:00], nil}
          ] do
        times = [time, Time.add(time, 12, :hour)]
        now = rang |> DateTime.from_naive!("Etc/UTC") |> DateTime.add(5, :minute)
        assert {rang, time, Spoken.next_that_day(times, rang, clock(now))} == {rang, time, next}
      end
    end
  end

  describe "one that is set" do
    test "success: it rings on the day that the person means, or on none of those" do
      once = alarm({:once, ~N[2026-02-07 09:00:00]})
      weekdays = alarm({:each, @weekdays, ~T[07:00:00]})

      for {alarm, day, date} <- [
            {once, 6, ~D[2026-02-07]},
            {once, ~D[2026-02-07], ~D[2026-02-07]},
            {once, :tomorrow, nil},
            {weekdays, :tomorrow, ~D[2026-02-04]},
            {weekdays, 5, ~D[2026-02-06]},
            {weekdays, 2, ~D[2026-02-10]},
            {weekdays, 7, nil},
            {weekdays, :today, nil}
          ],
          do: assert({day, Spoken.day_of(alarm, day, clock())} == {day, date})
    end

    test "success: one at midnight is on the day that ends then" do
      each_day = {:each, [1, 2, 3, 4, 5, 6, 7], ~T[00:00:00]}

      for {rings, day, date} <- [
            {{:once, ~N[2026-02-07 00:00:00]}, 5, ~D[2026-02-06]},
            {{:once, ~N[2026-02-07 00:00:00]}, 6, nil},
            {{:once, ~N[2026-02-04 00:00:00]}, :today, ~D[2026-02-03]},
            {{:once, ~N[2026-02-04 00:00:00]}, :tomorrow, nil},
            {{:once, ~N[2026-02-05 00:00:00]}, :today, nil},
            {{:once, ~N[2026-02-05 00:00:00]}, :tomorrow, ~D[2026-02-04]},
            {each_day, :today, ~D[2026-02-03]},
            {each_day, :tomorrow, ~D[2026-02-04]},
            {each_day, 5, ~D[2026-02-06]}
          ],
          do:
            assert({rings, day, Spoken.day_of(alarm(rings), day, clock())} == {rings, day, date})

      # An hour later, one that still waits for its voice device is still the one of tonight.
      waits = alarm({:once, ~N[2026-02-04 00:00:00]})
      assert Spoken.day_of(waits, :today, clock(@one_in_the_night)) == ~D[2026-02-03]
    end

    test "success: a day that a person has taken out is none of them, and Orac knows which one it is" do
      weekdays = %{alarm({:each, @weekdays, ~T[07:00:00]}) | except: [~D[2026-02-04]]}
      assert Spoken.day_of(weekdays, :tomorrow, clock()) == nil
      assert Spoken.left_out(weekdays, :tomorrow, clock()) == ~D[2026-02-04]
      # "No alarm on Wednesday" means the same day when they say it twice.
      assert Spoken.day_of(weekdays, 3, clock()) == nil
      assert Spoken.left_out(weekdays, 3, clock()) == ~D[2026-02-04]
      assert Spoken.left_out(weekdays, 4, clock()) == nil
      assert Spoken.next(weekdays, clock()) == ~N[2026-02-05 07:00:00]
    end

    test "success: each one has its time of the clock" do
      for {rings, time} <- [
            {{:once, ~N[2026-02-07 09:00:00]}, ~T[09:00:00]},
            {{:each, @weekdays, ~T[07:00:00]}, ~T[07:00:00]},
            {{:at, ~U[2026-02-03 20:20:00Z]}, ~T[20:20:00]}
          ],
          do: assert(Spoken.time(alarm(rings), clock()) == time)
    end

    # A person who is awake after midnight can mean both days. If Orac took the second one, they would lose a day that they did not name.
    test "invariant: after midnight, tomorrow is never the day after the coming morning" do
      clock = clock(@one_in_the_night)
      thursday = alarm({:once, ~N[2026-02-05 07:00:00]})
      assert Spoken.day_of(thursday, :tomorrow, clock) == nil
      assert Spoken.day_of(thursday, 4, clock) == ~D[2026-02-05]

      weekdays = alarm({:each, @weekdays, ~T[07:00:00]})
      assert Spoken.day_of(weekdays, :tomorrow, clock) == ~D[2026-02-04]
    end

    # At half past four, somebody can still be awake.
    test "success: the night ends at four, and early in the morning is until seven" do
      for {time, night?, early?} <- [
            {~N[2026-02-03 23:59:59], false, false},
            {~N[2026-02-04 00:00:00], true, true},
            {~N[2026-02-04 03:59:59], true, true},
            {~N[2026-02-04 04:00:00], false, true},
            {~N[2026-02-04 06:59:59], false, true},
            {~N[2026-02-04 07:00:00], false, false}
          ],
          do: assert({time, Spoken.night?(time), Spoken.early?(time)} == {time, night?, early?})
    end

    test "success: a day on which none rings has a date too" do
      for {day, now, date} <- [
            {:today, @evening, ~D[2026-02-03]},
            {:tomorrow, @evening, ~D[2026-02-04]},
            {:tomorrow, @one_in_the_night, ~D[2026-02-04]},
            {6, @evening, ~D[2026-02-07]},
            {~D[2026-03-01], @evening, ~D[2026-03-01]}
          ],
          do: assert({day, Spoken.date(day, clock(now))} == {day, date})
    end

    test "success: its time is what the clock shows then" do
      in_the_summer = Map.new([{:now, ~U[2026-03-30 05:00:00Z]} | TestPuck.summer_time()])
      alarm = %{alarm({:each, @weekdays, ~T[07:00:00]}) | since: in_the_summer.now}

      assert Spoken.here(in_the_summer) == ~N[2026-03-30 06:00:00]
      assert Spoken.at?(alarm, ~T[07:00:00], in_the_summer)
      refute Spoken.at?(alarm, ~T[06:00:00], in_the_summer)
    end

    # At one, that clock goes to two. So a person can say the time that they have set, or the one that Orac says then.
    test "success: in the night in which the clock goes forward, an alarm has two times" do
      clock = Map.new([{:now, ~U[2026-03-28 22:00:00Z]} | TestPuck.summer_time()])

      for rings <- [{:each, [7], ~T[01:30:00]}, {:once, ~N[2026-03-29 01:30:00]}] do
        alarm = %{alarm(rings) | since: clock.now}
        shows = alarm |> Spoken.next(clock) |> NaiveDateTime.to_time()
        times = [~T[01:30:00], shows, ~T[03:30:00]]
        assert Enum.map(times, &Spoken.at?(alarm, &1, clock)) == [true, true, false]
        assert shows != ~T[01:30:00]
      end
    end

    defp alarm(rings), do: %Alarm{rings: rings, device: "puck", since: @evening}
  end

  defp clock(now \\ @evening), do: Map.new([{:now, now} | TestPuck.clock()])
end
