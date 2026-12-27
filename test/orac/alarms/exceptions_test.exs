defmodule Orac.Alarms.ExceptionsTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.{Alarm, Exceptions}
  alias Orac.TestPuck

  # A Tuesday.
  @evening ~U[2026-02-03 20:00:00Z]
  @weekdays [1, 2, 3, 4, 5]
  @each_day [1, 2, 3, 4, 5, 6, 7]
  @seven ~T[07:00:00]
  @eight ~T[08:00:00]

  describe "a new one" do
    test "success: it does not ring on a day that the person leaves out, and with a time, another one rings then" do
      for {but, out, beside} <- [
            {[tomorrow: nil], [~D[2026-02-04]], []},
            {[tomorrow: ~T[06:00:00]], [~D[2026-02-04]], [~N[2026-02-04 06:00:00]]},
            {[{5, nil}, {:tomorrow, ~T[06:00:00]}], [~D[2026-02-04], ~D[2026-02-06]],
             [~N[2026-02-04 06:00:00]]},
            {[{~D[2026-02-12], nil}], [~D[2026-02-12]], []},
            # "Tomorrow at six, and again at half past six."
            {[tomorrow: ~T[06:00:00], tomorrow: ~T[06:30:00]], [~D[2026-02-04]],
             [~N[2026-02-04 06:00:00], ~N[2026-02-04 06:30:00]]},
            # It is not different then.
            {[tomorrow: @seven], [], []},
            # That is none of its days.
            {[{6, nil}], [], []},
            {[{6, ~T[09:00:00]}], [], [~N[2026-02-07 09:00:00]]}
          ],
          do:
            assert(
              {but, set(but: but)} ==
                {but, %{new: [{@weekdays, @seven, out}], beside: beside, left: nil}}
            )
    end

    test "success: with a time for a day of each week, there is one more that repeats" do
      four_days = {[1, 2, 3, 4], @seven, []}

      for {but, new} <- [
            {[{{:each, 5}, nil}], [four_days]},
            {[{{:each, 5}, @eight}], [four_days, {[5], @eight, []}]},
            # "On Fridays at eight, and again at half past eight."
            {[{{:each, 5}, @eight}, {{:each, 5}, ~T[08:30:00]}],
             [four_days, {[5], @eight, []}, {[5], ~T[08:30:00], []}]},
            {[{{:each, 6}, ~T[09:00:00]}], [{@weekdays, @seven, []}, {[6], ~T[09:00:00], []}]},
            {[{{:each, 1}, @eight}, {{:each, 5}, @eight}, {{:each, 3}, ~T[06:00:00]}],
             [{[2, 4], @seven, []}, {[3], ~T[06:00:00], []}, {[1, 5], @eight, []}]}
          ],
          do: assert({but, set(but: but)} == {but, %{new: new, beside: [], left: nil}})
    end

    test "success: a day that comes twice counts once" do
      on_fridays = {{:each, 5}, @eight}

      assert set(but: [on_fridays, on_fridays]).new == [
               {[1, 2, 3, 4], @seven, []},
               {[5], @eight, []}
             ]

      # Tomorrow is a Wednesday.
      assert set(but: [{:tomorrow, ~T[06:00:00]}, {3, ~T[06:00:00]}]).beside == [
               ~N[2026-02-04 06:00:00]
             ]
    end

    # "Each weekday at seven, and at eight on Fridays", when somebody has taken this Friday out of the one that is there.
    test "success: beside one that is there already, another time counts on each day that the person names" do
      old = %{alarm({:each, @weekdays, @seven}) | except: [~D[2026-02-06]]}

      assert :set |> plan(old, old, but: [{{:each, 5}, @eight}]) |> short() == %{
               new: [{[1, 2, 3, 4], @seven, [~D[2026-02-06]]}, {[5], @eight, []}],
               beside: [],
               left: nil
             }
    end

    test "success: it does not ring before its first day" do
      until_monday = [~D[2026-02-04], ~D[2026-02-05], ~D[2026-02-06]]

      for {words, out, beside} <- [
            {[from: 1], until_monday, []},
            {[from: ~D[2026-02-09]], until_monday, []},
            {[from: :tomorrow], [], []},
            {[from: :today], [], []},
            # A Tuesday that can still ring is one of the next week.
            {[from: :today, but: [{2, nil}]], [~D[2026-02-10]], []},
            # From a Saturday, the first one rings on Monday too.
            {[from: 6], until_monday, []},
            {[from: 1, but: [tomorrow: ~T[06:00:00]]], until_monday, [~N[2026-02-04 06:00:00]]},
            # That is the Wednesday after the first day.
            {[from: 1, but: [{3, nil}]], until_monday ++ [~D[2026-02-11]], []}
          ],
          do:
            assert(
              {words, set(words)} ==
                {words, %{new: [{@weekdays, @seven, out}], beside: beside, left: nil}}
            )

      assert set(from: 1, but: [{{:each, 5}, @eight}]).new == [
               {[1, 2, 3, 4], @seven, [~D[2026-02-04], ~D[2026-02-05]]},
               {[5], @eight, [~D[2026-02-06]]}
             ]
    end

    # It never rings on a Tuesday, so the time that the person names says which one it is.
    test "success: on a day that is none of its own, the time of the person says whether it can still be today" do
      not_on_tuesdays = {:each, [1, 3, 4, 5], @seven}

      for {time, rings} <- [
            {~T[06:00:00], ~N[2026-02-10 06:00:00]},
            {~T[21:00:00], ~N[2026-02-03 21:00:00]}
          ],
          do: assert(set([from: :today, but: [{2, time}]], not_on_tuesdays).beside == [rings])
    end

    # Else "starting on Tuesday" would begin a week too late, or on a day on which it cannot ring any more.
    test "success: the day of the week that it is now is today only as long as it can still ring" do
      assert set([from: 2], {:each, @weekdays, ~T[21:00:00]}).new == [
               {@weekdays, ~T[21:00:00], []}
             ]

      assert set([from: 2], {:each, @weekdays, @seven}).new == [
               {@weekdays, @seven,
                [~D[2026-02-04], ~D[2026-02-05], ~D[2026-02-06], ~D[2026-02-09]]}
             ]
    end

    test "success: over midnight, it is the night of that day, and never the evening before it" do
      for {usual, day, time, out, rings} <- [
            {~T[22:30:00], :tomorrow, ~T[00:30:00], ~D[2026-02-04], ~N[2026-02-05 00:30:00]},
            {~T[22:30:00], :today, ~T[00:30:00], ~D[2026-02-03], ~N[2026-02-04 00:30:00]},
            {~T[00:30:00], :tomorrow, ~T[20:30:00], ~D[2026-02-04], ~N[2026-02-04 20:30:00]},
            # Midnight is the end of that day.
            {~T[22:30:00], :tomorrow, ~T[00:00:00], ~D[2026-02-04], ~N[2026-02-05 00:00:00]},
            {~T[00:00:00], :tomorrow, ~T[20:30:00], ~D[2026-02-04], ~N[2026-02-04 20:30:00]},
            {~T[00:00:00], :tomorrow, ~T[07:00:00], ~D[2026-02-04], ~N[2026-02-04 07:00:00]}
          ],
          do:
            assert(
              {usual, set([but: [{day, time}]], {:each, @each_day, usual})} ==
                {usual, %{new: [{@each_day, usual, [out]}], beside: [rings], left: nil}}
            )
    end
  end

  describe "one that changes" do
    test "success: on the days that the person leaves out, it stays as it was" do
      for {words, new, beside, left} <- [
            {[but: [tomorrow: nil]], [{@weekdays, @eight, [~D[2026-02-04]]}],
             [~N[2026-02-04 07:00:00]], nil},
            {[but: [tomorrow: ~T[06:00:00]]], [{@weekdays, @eight, [~D[2026-02-04]]}],
             [~N[2026-02-04 06:00:00]], nil},
            {[but: [{{:each, 5}, nil}]], [{[1, 2, 3, 4], @eight, []}], [], {[5], @seven, []}},
            {[but: [{{:each, 5}, ~T[09:00:00]}]],
             [{[1, 2, 3, 4], @eight, []}, {[5], ~T[09:00:00], []}], [], nil},
            # It has never rung on a Saturday, so this is one more.
            {[but: [{{:each, 6}, @seven}]], [{@weekdays, @eight, []}, {[6], @seven, []}], [],
             nil},
            {[from: 1], [{@weekdays, @eight, [~D[2026-02-04], ~D[2026-02-05], ~D[2026-02-06]]}],
             [~N[2026-02-04 07:00:00], ~N[2026-02-05 07:00:00], ~N[2026-02-06 07:00:00]], nil},
            # "Change it to eight on Fridays, but not this Friday."
            {[each: [5], but: [{5, nil}]], [{[5], @eight, [~D[2026-02-06]]}],
             [~N[2026-02-06 07:00:00]], {[1, 2, 3, 4], @seven, []}},
            # "Change it to eight on Fridays, and to six tomorrow."
            {[each: [5], but: [tomorrow: ~T[06:00:00]]], [{[5], @eight, []}],
             [~N[2026-02-04 06:00:00]], {[1, 2, 3, 4], @seven, [~D[2026-02-04]]}}
          ],
          do:
            assert(
              {words, change(words)} ==
                {words, %{new: new, beside: beside, left: left}}
            )
    end

    # Else nothing rings today, and nobody has said so.
    test "success: today it stays as it was, when the new time is over" do
      ten = {:each, @weekdays, ~T[22:00:00]}
      today = ~N[2026-02-03 22:00:00]

      for {time, beside} <- [{~T[19:00:00], [today]}, {~T[21:00:00], []}],
          do:
            assert(
              {time, change([], alarm(ten), time)} ==
                {time, %{new: [{@weekdays, time, []}], beside: beside, left: nil}}
            )

      # The person says what rings today.
      assert change([but: [today: ~T[23:00:00]]], alarm(ten), ~T[19:00:00]).beside == [
               ~N[2026-02-03 23:00:00]
             ]

      # It has rung today already.
      assert change([], alarm({:each, @weekdays, @seven}), ~T[06:00:00]).beside == []

      # One that goes also goes today.
      assert cancel([but: [tomorrow: nil]], ten).beside == [~N[2026-02-04 22:00:00]]
    end

    # It is eight in the evening, on a Tuesday.
    test "success: the day of the week that it is now is today as long as the new time is still ahead" do
      nine = ~T[21:00:00]

      for {words, out} <- [{[from: 2], []}, {[but: [{2, nil}]], [~D[2026-02-03]]}],
          do:
            assert(
              {words, change(words, alarm({:each, @weekdays, @seven}), nine)} ==
                {words, %{new: [{@weekdays, nine, out}], beside: [], left: nil}}
            )
    end

    test "invariant: a day that somebody has taken out of it stays out" do
      out = [~D[2026-02-05], ~D[2026-02-06]]
      old = %{alarm({:each, @weekdays, @seven}) | except: out}

      assert change([but: [{{:each, 5}, ~T[09:00:00]}]], old) == %{
               new: [{[1, 2, 3, 4], @eight, out}, {[5], ~T[09:00:00], out}],
               beside: [],
               left: nil
             }

      # With a first day too, and with one of these days once more.
      assert change([from: 5, but: [{4, nil}]], old) == %{
               new: [{@weekdays, @eight, [~D[2026-02-04] | out] ++ [~D[2026-02-12]]}],
               beside: [~N[2026-02-04 07:00:00], ~N[2026-02-12 07:00:00]],
               left: nil
             }
    end
  end

  describe "one that goes" do
    test "success: on the days that the person leaves out, it still rings" do
      for {words, beside, left} <- [
            {[but: [tomorrow: nil]], [~N[2026-02-04 07:00:00]], nil},
            {[but: [tomorrow: ~T[06:00:00]]], [~N[2026-02-04 06:00:00]], nil},
            {[but: [{{:each, 5}, nil}]], [], {[5], @seven, []}},
            {[from: 5], [~N[2026-02-04 07:00:00], ~N[2026-02-05 07:00:00]], nil},
            # "Cancel the ones on Mondays and Tuesdays, but not this Monday."
            {[each: [1, 2], but: [{1, nil}]], [~N[2026-02-09 07:00:00]], {[3, 4, 5], @seven, []}}
          ],
          do:
            assert(
              {words, cancel(words)} ==
                {words, %{new: [], beside: beside, left: left}}
            )
    end

    test "success: one that rings once stays when it is on such a day, and goes on each other one" do
      tomorrow = ~N[2026-02-04 07:00:00]

      for {words, left} <- [
            {[but: [tomorrow: nil]], tomorrow},
            {[but: [{5, nil}]], nil},
            {[from: 5], tomorrow},
            {[from: :tomorrow], nil},
            # A Wednesday.
            {[but: [{{:each, 3}, nil}]], tomorrow},
            {[but: [{{:each, 4}, nil}]], nil}
          ],
          do:
            assert(
              {words, cancel(words, {:once, tomorrow})} ==
                {words, %{new: [], beside: [], left: left}}
            )

      # With another time for its day, it does not ring at its own one.
      assert cancel([but: [tomorrow: ~T[06:00:00]]], {:once, tomorrow}) ==
               %{new: [], beside: [~N[2026-02-04 06:00:00]], left: nil}
    end
  end

  test "failure: a time that is over on that day comes back" do
    assert plan(:set, alarm({:each, @weekdays, @seven}), nil, but: [today: ~T[19:00:00]]) ==
             {:over, ~N[2026-02-03 19:00:00]}
  end

  # Until the first day, the old one needs one more alarm for each day. A new one needs none.
  test "failure: the first day can only be so far away" do
    old = alarm({:each, @weekdays, @seven})
    new = %{old | rings: {:each, @weekdays, @eight}}
    from = &plan(:change, new, old, from: &1)
    assert {:ok, %{new: [_only_one]}} = from.(~D[2026-02-17])
    assert from.(~D[2026-02-18]) == {:error, {:too_far, 14}}

    from = &plan(:set, new, nil, from: &1)
    assert {:ok, %{new: [_only_one], beside: []}} = from.(~D[2027-02-04])
    assert from.(~D[2027-02-05]) == {:error, {:too_far, 366}}

    # One that is set already goes on until then.
    assert {:ok, %{new: [_the_same], beside: []}} =
             plan(:set, old, old, from: ~D[2026-03-10], but: [{~D[2026-03-12], nil}])
  end

  test "invariant: each one is in the place of the alarm, and gets an id of its own" do
    [new, old] =
      for {time, id} <- [{@eight, nil}, {@seven, "old"}],
          do: %{alarm({:each, @weekdays, time}) | id: id, room: "attic"}

    words = [but: [{{:each, 5}, ~T[09:00:00]}, {:tomorrow, nil}]]
    {:ok, %{new: [_at_eight, friday], beside: [tomorrow]}} = plan(:change, new, old, words)

    for alarm <- [friday, tomorrow],
        do:
          assert(
            %{id: nil, device: "attic puck", room: "attic", since: @evening, snooze?: false} =
              alarm
          )
  end

  defp set(words, rings \\ {:each, @weekdays, @seven}),
    do: :set |> plan(alarm(rings), nil, words) |> short()

  defp change(words, old \\ alarm({:each, @weekdays, @seven}), new_time \\ @eight) do
    new = %{old | rings: {:each, Keyword.get(words, :each, @weekdays), new_time}}
    :change |> plan(new, old, words) |> short()
  end

  defp cancel(words, rings \\ {:each, @weekdays, @seven}),
    do: :cancel |> plan(nil, alarm(rings), words) |> short()

  defp plan(what, new, old, words) do
    each = with {:each, days, _time} <- (new || old).rings, do: days, else: (_once -> [])
    wish = Map.merge(%{do: what, each: each, from: nil, but: []}, Map.new(words))
    Exceptions.plan(new, old, wish, Map.new([now: @evening] ++ TestPuck.clock()))
  end

  defp alarm(rings), do: %Alarm{rings: rings, device: "attic puck", since: @evening}

  # An alarm as its days, its time and the days that it leaves out, or as the only time at which it rings.
  defp short({:ok, plan}) do
    %{
      new: Enum.map(plan.new, &short/1),
      beside: Enum.map(plan.beside, &short/1),
      left: plan.left && short(plan.left)
    }
  end

  defp short(%Alarm{rings: {:each, days, time}, except: except}),
    do: {days, time, Enum.sort(except, Date)}

  defp short(%Alarm{rings: {:once, time}}), do: time
end
