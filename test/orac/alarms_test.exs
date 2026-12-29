defmodule Orac.AlarmsTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.Alarms
  alias Orac.Alarms.{Alarm, Server}
  alias Orac.{TestClock, TestPuck}

  @moduletag :tmp_dir

  @an_hour 3_600_000
  @weekdays [1, 2, 3, 4, 5]
  @each_day [1, 2, 3, 4, 5, 6, 7]
  @rooms %{"loft" => "Loft", "attic" => "Attic", "cellar" => "Cellar"}

  # Somebody who speaks to the voice device in the Loft or in the Attic, to their phone, or sits at the page of the Cellar.
  @loft %{device: "puck", room: "loft", rooms: @rooms}
  @in_the_attic %{device: "attic puck", room: "attic", rooms: @rooms}
  @phone %{device: "phone", room: nil, rooms: @rooms}
  @page %{device: nil, room: "cellar", rooms: @rooms}

  @attic TestPuck.device(%{device: "attic puck", room: "attic"})
  @cellar TestPuck.device(%{device: "cellar puck", room: "cellar"})
  @two_rooms [devices: [TestPuck.device(), @attic]]
  @three_rooms [devices: [TestPuck.device(), @attic, @cellar]]

  # What a person can mean by ten when they say "I don't have to be up until ten".
  @until_ten [until: [~T[10:00:00], ~T[22:00:00]]]

  # `there` has the voice devices that Orac can reach when an alarm has to ring, and `ahead` how many hours the house is ahead of UTC.
  setup %{tmp_dir: folder} = context do
    devices = Map.get(context, :there, [TestPuck.device()])
    there = start_supervised!({Agent, fn -> devices end})
    clock = TestPuck.clock(Map.get(context, :ahead, 0))
    alarms = TestPuck.start_alarms(folder, fn -> Agent.get(there, & &1) end, clock)
    %{server: alarms[:server], there: there}
  end

  describe "a new one" do
    test "success: it is for the next time that the clock shows, on the device that heard the person",
         %{server: server} do
      assert {:set, alarm, []} = wish(server, :set, time: ~T[07:00:00])
      assert alarm == shown(~N[2026-02-04 07:00:00], 1)
      assert [%{device: "puck", room: "loft"}] = Server.book(server).alarms
    end

    test "success: it can repeat, and it can be so long from now", %{server: server} do
      assert {:set, %{each: @weekdays, rings: ~N[2026-02-04 06:30:00]}, []} =
               wish(server, :set, time: ~T[06:30:00], each: @weekdays)

      assert {:set, %{each: [], rings: ~N[2026-02-03 20:20:00.000], days: 0}, []} =
               wish(server, :set, minutes: 20)
    end

    test "success: the same one is not set twice", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      again = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)

      assert wish(server, :set, time: ~T[07:00:00]) == {:already, again, []}
      assert wish(server, :set, time: ~T[07:00:00], each: @weekdays) == {:already, again, []}
      assert [_only_one] = Server.book(server).alarms
    end

    # The one that goes can be the alarm of somebody else in the room. "No alarm tomorrow" is then for both.
    test "success: of two that ring there at the same time, only one stays, and the person hears it",
         %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)

      assert wish(server, :set, time: ~T[07:00:00], each: @weekdays) ==
               {:set, weekdays, [one_now: weekdays]}

      assert wish(server, :list) == {:alarms, [weekdays], []}

      # On Fridays, there is one already.
      assert wish(server, :set, time: ~T[07:00:00], each: [5]) == {:already, weekdays, []}
      assert wish(server, :set, time: ~T[07:00:00], day: 5) == {:already, weekdays, []}
      assert wish(server, :list) == {:alarms, [weekdays], []}

      # It is the same for one that gets this time.
      wish(server, :set, time: ~T[08:00:00])

      seven = shown(~N[2026-02-04 07:00:00], 1)

      assert {:changed, ^seven, _at_eight, [one_now: ^seven]} =
               wish(server, :change, old_time: ~T[08:00:00], time: ~T[07:00:00])

      assert wish(server, :list) == {:alarms, [weekdays], []}
    end

    # Else tomorrow stays silent, and the person has heard that it is set.
    test ~s(failure: after "No alarm tomorrow", one for each weekday rings tomorrow too), %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :cancel, day: :tomorrow)

      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)

      assert wish(server, :set, time: ~T[07:00:00], each: @weekdays) ==
               {:set, weekdays, [one_now: weekdays]}

      assert [%{except: []}] = Server.book(server).alarms
    end

    test "success: with that day left out, one for tomorrow alone comes beside the other one", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :cancel, day: :tomorrow)

      assert wish(server, :set, time: ~T[07:00:00]) ==
               {:set, shown(~N[2026-02-04 07:00:00], 1), []}

      assert [_each, _tomorrow] = Server.book(server).alarms
    end

    # "Set my alarm to eight" can also mean the one for seven.
    test "success: the person hears of the others on that day, and of no other ones", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00])
      wish(server, :set, time: ~T[09:00:00], day: 6)

      assert {:set, _alarm, [others: others]} =
               wish(server, :set, time: ~T[08:00:00], day: :tomorrow)

      assert others == [shown(~N[2026-02-04 07:00:00], 1)]
    end

    # "Make it nine on weekdays". The one for seven has rung already today, and it rings again tomorrow.
    test "success: with one that repeats, they hear of each other one that repeats on these days",
         %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :set, time: ~T[08:00:00], each: [6, 7])
      wish(server, :set, time: ~T[06:00:00], day: 4)
      seven = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)

      assert {:set, %{days: 0}, [others: [^seven]]} =
               wish(server, :set, time: ~T[21:00:00], each: @weekdays)
    end

    # Only that Thursday is silent. So it rings on each Wednesday, and one for these would only be a second one.
    test "success: with another day left out, the one that is there still rings on these days", %{
      server: server
    } do
      wish(server, :set, time: ~T[06:00:00], each: @each_day)
      wish(server, :cancel, day: 4)

      assert {:already, %{each: @each_day, except: [2]}, []} =
               wish(server, :set, time: ~T[06:00:00], each: [3])

      assert {:set, %{each: [4], days: 2}, []} =
               wish(server, :set, time: ~T[06:00:00], each: [4])
    end

    test "failure: a time that is over on that day sets nothing", %{server: server} do
      assert wish(server, :set, time: ~T[07:00:00], day: :today) ==
               {:error, {:over, shown(~N[2026-02-03 07:00:00], 0, room: nil)}}

      assert wish(server, :list) == :none
    end
  end

  # On Tuesday at 20:00 in Los Angeles, it is Wednesday at UTC. On Wednesday at 08:00 in Auckland, it is still Tuesday there. With the day
  # at UTC, nobody would wake up in time.
  describe "in a house far from UTC" do
    # So many hours after the evening of Tuesday, the person sets it.
    setup %{server: server, later: hours} do
      pass(server, hours * @an_hour)
      :ok
    end

    for {city, tags} <- [
          {"Los Angeles", [ahead: -8, later: 0, seven: ~N[2026-02-04 07:00:00]]},
          {"Auckland", [ahead: 13, later: 12, seven: ~N[2026-02-05 07:00:00]]}
        ] do
      @tag tags
      test "success: one for tomorrow rings in the next morning of #{city}", %{
        server: server,
        seven: seven
      } do
        assert wish(server, :set, time: ~T[07:00:00], day: :tomorrow) ==
                 {:set, shown(seven, 1), []}

        assert rings(server, 2 * 24) == [seven]
      end

      @tag tags
      test "success: one that repeats leaves out only the next morning of #{city}", %{
        server: server,
        seven: seven
      } do
        wish(server, :set, time: ~T[07:00:00], each: @each_day)
        a_day_later = NaiveDateTime.add(seven, 1, :day)
        next = shown(a_day_later, 2, each: @each_day, except: [1])

        assert wish(server, :cancel, day: :tomorrow) ==
                 {:skipped, [shown(seven, 1, each: @each_day)], [], next}

        assert rings(server, 2 * 24) == [a_day_later]
      end
    end
  end

  describe "where it rings" do
    # A page can show another room than the one in which the person sleeps. So they hear the room, unless they speak to the only voice
    # device of the house.
    test "success: it is the room that the person names, else their own one, else the only one there is",
         %{server: server} do
      for {person, room, devices, device, where} <- [
            {@loft, nil, [TestPuck.device()], "puck", {"Loft", true}},
            {@loft, nil, [@attic, TestPuck.device()], "puck", {"Loft", false}},
            {@loft, "attic", [@attic, TestPuck.device()], "attic puck", {"Attic", false}},
            {%{@page | room: "attic"}, nil, [@attic, TestPuck.device()], "attic puck",
             {"Attic", false}},
            {@page, nil, [TestPuck.device()], "puck", {"Loft", false}},
            {@phone, nil, [TestPuck.device()], "puck", {"Loft", false}}
          ] do
        assert {:set, alarm, _notes} =
                 wish(server, :set, [time: ~T[07:00:00], room: room], person, devices: devices)

        assert [%{device: ^device}] = Server.book(server).alarms
        assert {device, {alarm.room, alarm.here?}} == {device, where}

        assert {:already, ^alarm, _notes} =
                 wish(server, :set, [time: ~T[07:00:00], room: room], person, devices: devices)

        wish(server, :cancel_all)
      end
    end

    # The old one is still in the list of Home Assistant.
    test "failure: a broken voice device beside a new one is not the one that rings", %{
      server: server
    } do
      old = TestPuck.device(%{device: "old puck", satellite: "assist_satellite.old"})
      devices = [devices: [old, TestPuck.device()]]

      assert {:set, _alarm, []} = wish(server, :set, [time: ~T[07:00:00]], @phone, devices)
      assert [%{device: "puck"}] = Server.book(server).alarms
    end

    test "success: with several and no room, the person says which one", %{server: server} do
      for person <- [@phone, @page],
          do:
            assert(
              wish(server, :set, [time: ~T[07:00:00]], person,
                devices: [TestPuck.device(), @attic]
              ) == {:which_room, ["Loft", "Attic"]}
            )

      assert wish(server, :list) == :none
    end

    # A person could not say which one, and Orac must not take any.
    test "failure: with several in no room, nothing is set", %{server: server} do
      devices = for name <- ["one", "two"], do: TestPuck.device(%{device: name, room: nil})

      assert wish(server, :set, [time: ~T[07:00:00]], @phone, devices: devices) ==
               {:error, :no_rooms}

      assert wish(server, :list) == :none
    end

    test "failure: with no voice device in the house or in that room, nothing is set", %{
      server: server
    } do
      seven = [time: ~T[07:00:00]]
      assert wish(server, :set, seven, @phone, devices: []) == {:error, :no_device}

      assert wish(server, :set, [room: "cellar"] ++ seven, @loft) ==
               {:error, {:none_in, "Cellar"}}

      assert wish(server, :set, seven, @loft, devices: :not_known) == {:error, :not_known}
      assert wish(server, :list) == :none
    end
  end

  describe "what the person hears before they trust it" do
    test "failure: a device that does not answer now, or a Home Assistant that does not", %{
      server: server
    } do
      for states <- [TestPuck.away(), [], :not_known] do
        assert {:set, _alarm, [:away]} =
                 wish(server, :set, [time: ~T[07:00:00]], @loft, states: states)

        wish(server, :cancel_all)
      end
    end

    test "failure: a device with no sound", %{server: server} do
      for sound <- [[volume: 0], [volume: 0.0], [muted?: true]] do
        states = TestPuck.states(sound)

        assert {^sound, {:set, _alarm, [:silent]}} =
                 {sound, wish(server, :set, [time: ~T[07:00:00]], @loft, states: states)}

        wish(server, :cancel_all)
      end
    end

    test "failure: the same goes for one that is set already, and for each change", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      home = &[states: &1]

      for {states, note, now, new} <- [
            {TestPuck.away(), :away, ~T[07:00:00], ~T[08:00:00]},
            {TestPuck.states(volume: 0), :silent, ~T[08:00:00], ~T[09:00:00]}
          ] do
        assert {:already, _alarm, [^note]} =
                 wish(server, :set, [time: now], @loft, home.(states))

        assert {:already, _alarm, [^note]} =
                 wish(server, :change, [time: now], @loft, home.(states))

        assert {:changed, _alarm, _before, [^note]} =
                 wish(server, :change, [time: new, each: @weekdays], @loft, home.(states))
      end

      assert {:moved, _alarm, _each, 1, [:away]} =
               wish(
                 server,
                 :change,
                 [time: ~T[08:00:00], day: :tomorrow],
                 @loft,
                 home.(TestPuck.away())
               )
    end

    test "failure: one that does not answer when it has to show that it can ring", %{
      server: server
    } do
      deaf = TestPuck.device(%{device: "deaf puck", timers: nil})

      assert {:set, _alarm, [:away]} =
               wish(server, :set, [time: ~T[07:00:00]], @loft, devices: [deaf])
    end

    test "success: one with no list of timers has to show first that it can ring", %{
      server: server
    } do
      plain = TestPuck.device(%{timers: nil})

      assert {:set, _alarm, []} =
               wish(server, :set, [time: ~T[07:00:00]], @loft, devices: [plain])

      assert_received {:intent, "HassStartTimer", "puck"}
      assert_received {:intent, "HassCancelTimer", "puck"}
    end

    # They would trust it, and nothing would ring.
    test "failure: on one that takes no timer, no alarm is set, and the person hears so", %{
      server: server
    } do
      home = [devices: [TestPuck.device(%{device: "puck without timers", timers: nil})]]
      seven = [time: ~T[07:00:00]]

      assert wish(server, :set, seven, %{@loft | device: "puck without timers"}, home) ==
               {:error, {:cannot, nil}}

      assert wish(server, :set, seven, @phone, home) == {:error, {:cannot, "Loft"}}
      assert Server.book(server).alarms == []
    end

    # On Docker, a person writes the zone down for Orac.
    test "failure: a home with another time zone than Orac", %{server: server} do
      home = [zone: "Pacific/Apia"]
      assert {:set, alarm, [:other_zone]} = wish(server, :set, [time: ~T[07:00:00]], @loft, home)
      assert wish(server, :list, [], @loft, home) == {:alarms, [alarm], [other_zone: alarm]}
    end
  end

  # In such a house, eg one with a time zone that this computer does not know, "seven" would be hours away from the clock on the wall.
  describe "with a clock that does not know the time of the house" do
    @no_clock [clock?: false]

    test "failure: Orac sets no alarm and changes none", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])

      for {what, words} <- [
            {:set, [time: ~T[08:00:00]]},
            {:set, [minutes: 20]},
            {:change, [time: ~T[08:00:00]]}
          ],
          do: assert(wish(server, what, words, @loft, @no_clock) == {:error, :no_clock})

      assert wish(server, :list) == {:alarms, [shown(~N[2026-02-04 07:00:00], 1)], []}
    end

    test "success: the ones that are there can go, and one that has just rung can ring again", %{
      server: server
    } do
      wish(server, :set, time: ~T[21:00:00])
      wish(server, :set, time: ~T[09:00:00])
      pass(server, @an_hour)

      assert wish(server, :snooze, [], @loft, @no_clock) == {:snoozed, 540, nil, []}
      assert wish(server, :stop, [], @loft, @no_clock) == {:stopped, true, nil}

      assert {:cancelled, [%{days: 1}], nil, 0} =
               wish(server, :cancel, [time: ~T[09:00:00]], @loft, @no_clock)
    end
  end

  describe "the ones that are set" do
    setup %{server: server} do
      wish(server, :set, time: ~T[22:30:00], each: @weekdays)
      wish(server, :set, [time: ~T[07:00:00]], @phone, devices: [@attic])
      :ok
    end

    test "success: the next one comes first, each with its room", %{server: server} do
      assert wish(server, :list, [], @loft, devices: [TestPuck.device(), @attic]) ==
               {:alarms, [own(), attic()], []}
    end

    test "success: when somebody has moved the device, it is the room of now", %{server: server} do
      moved = [TestPuck.device(), %{@attic | room: "cellar"}]
      beside_it = %{device: "attic puck", room: "cellar", rooms: @rooms}

      for {person, here?} <- [{beside_it, true}, {@page, false}],
          do:
            assert(
              {:alarms, [_own, %{room: "Cellar", here?: ^here?}], []} =
                wish(server, :list, [], person, devices: moved)
            )
    end

    test "success: when a voice device is gone, it is the only one that is left", %{
      server: server
    } do
      assert {:alarms, [%{room: "Loft"}, %{room: "Loft", here?: true}], []} =
               wish(server, :list, [], @loft, devices: [TestPuck.device()])
    end

    test "success: while a voice device is broken, another one in its room rings, so it has no note",
         %{server: server} do
      broken = %{@attic | satellite: "assist_satellite.attic"}
      new = TestPuck.device(%{device: "new puck", room: "attic"})

      assert {:alarms, [_own, _attic], []} =
               wish(server, :list, [], @loft, devices: [TestPuck.device(), broken, new])
    end

    # Else it never rings, and nobody knows.
    test "failure: one that no voice device can ring says so", %{server: server} do
      cellar = TestPuck.device(%{device: "cellar puck", room: "cellar"})
      devices = [devices: [TestPuck.device(), cellar]]

      assert wish(server, :list, [], @loft, devices) ==
               {:alarms, [own(), attic()], [gone: attic()]}

      assert {:changed, _alarm, _before, [:gone]} =
               wish(server, :change, [room: "attic", time: ~T[08:00:00]], @loft, devices)
    end

    test "failure: a voice device that is away or silent says so once", %{server: server} do
      wish(server, :set, time: ~T[23:00:00])
      attic = %{@attic | satellite: "assist_satellite.attic", speakers: []}
      there = %{"entity_id" => "assist_satellite.attic", "state" => "idle"}

      for {states, note} <- [{TestPuck.away(), :away}, {TestPuck.states(muted?: true), :silent}] do
        assert {:alarms, [own, _another, _attic], notes} =
                 wish(server, :list, [], @loft,
                   devices: [TestPuck.device(), attic],
                   states: [there | states]
                 )

        assert notes == [{note, own}]
      end
    end

    test "success: one that repeats has the days to come on which it does not ring", %{
      server: server
    } do
      for day <- [5, :today], do: wish(server, :cancel, day: day, each: @weekdays)
      assert {:alarms, [_attic, %{rings: rings, except: except}], []} = list_of_two(server)
      assert {rings, except} == {~N[2026-02-04 22:30:00], [0, 3]}

      pass(server, 3 * @an_hour)
      assert {:alarms, [_attic, %{except: [3]}], []} = list_of_two(server)
    end

    # The app asks for that itself, when Claude says that something is set and has called nothing. A person can mean each half of the day.
    test "success: with times to look for, the person hears at which of them nothing rings", %{
      server: server
    } do
      {seven, half_past_ten} = {[420, 1140], [630, 1350]}
      both = {:alarms, [own(), attic()], []}
      here = [own()]

      for {times, result} <- [
            {[seven], both},
            {[half_past_ten, seven], both},
            {[[1140]], {:none_for, [[1140]], here}},
            {[[480, 1200]], {:none_for, [[480, 1200]], here}},
            {[seven, [480, 1200], [1140]], {:none_for, [[480, 1200], [1140]], here}}
          ],
          do: assert({times, list_of_two(server, times: times)} == {times, result})

      wish(server, :cancel_all)
      times = [half_past_ten, seven]
      assert list_of_two(server, times: times) == {:none_for, times, []}
    end

    defp own, do: shown(~N[2026-02-03 22:30:00], 0, each: @weekdays)
    defp attic, do: shown(~N[2026-02-04 07:00:00], 1, room: "Attic", here?: false)

    defp list_of_two(server, words \\ []),
      do: wish(server, :list, words, @loft, devices: [TestPuck.device(), @attic])
  end

  describe "to take one away" do
    test "success: with one only, the person needs no more words", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      assert wish(server, :cancel) == {:cancelled, [shown(~N[2026-02-04 07:00:00], 1)], nil, 0}
      assert wish(server, :list) == :none
      assert wish(server, :cancel) == :none
    end

    test "success: the time, the day, the days or the room say which one", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      wish(server, :set, time: ~T[18:30:00], day: :tomorrow)
      wish(server, :set, time: ~T[09:00:00], day: 5)
      wish(server, :set, time: ~T[09:00:00], each: [6, 7])
      both = [devices: [TestPuck.device(), @attic]]
      wish(server, :set, [time: ~T[08:00:00], room: "attic"], @phone, both)

      for {words, gone} <- [
            {[time: ~T[07:00:00]], ~N[2026-02-04 07:00:00]},
            {[time: ~T[06:30:00]], ~N[2026-02-04 18:30:00]},
            {[day: 5], ~N[2026-02-06 09:00:00]},
            {[each: [6, 7]], ~N[2026-02-07 09:00:00]},
            {[room: "attic"], ~N[2026-02-04 08:00:00]}
          ],
          do:
            assert(
              {^words, {:cancelled, [%{rings: ^gone}], _next, _elsewhere}} =
                {words, wish(server, :cancel, words, @loft, both)}
            )

      assert wish(server, :list) == :none
    end

    # A person can say "seven" for the evening, and nobody says "19:00" for the morning.
    test "failure: a time after noon is not the same one in the morning", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      assert {:not_there, [_seven]} = wish(server, :cancel, time: ~T[19:00:00])
    end

    # Else a person who took the wrong one oversleeps.
    test "success: they hear which one rings next there, or how many are left elsewhere", %{
      server: server
    } do
      both = [devices: [TestPuck.device(), @attic]]
      wish(server, :set, time: ~T[07:00:00])
      wish(server, :set, time: ~T[09:00:00], day: 6)
      wish(server, :set, [time: ~T[08:00:00], room: "attic"], @phone, both)
      saturday = shown(~N[2026-02-07 09:00:00], 4)

      assert {:cancelled, [_seven], ^saturday, 0} =
               wish(server, :cancel, [time: ~T[07:00:00]], @loft, both)

      assert {:cancelled, [^saturday], nil, 1} = wish(server, :cancel, [], @loft, both)
    end

    test "success: when it can be more than one, the person says which one", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      wish(server, :set, time: ~T[08:00:00])

      assert wish(server, :cancel) ==
               {:which, [shown(~N[2026-02-04 07:00:00], 1), shown(~N[2026-02-04 08:00:00], 1)]}

      assert {:alarms, [_seven, _eight], []} = wish(server, :list)
    end

    # Whoever loses the wrong one oversleeps.
    test "success: with only \"seven\", it is the one in the morning or in the evening, and with both, the person says which one",
         %{server: server} do
      seven = &[time: &1, either_half?: true]
      [morning, evening] = [~T[07:00:00], ~T[19:00:00]]

      for only <- [morning, evening], said <- [morning, evening] do
        wish(server, :set, time: only)
        assert {:cancelled, [%{rings: rings}], nil, 0} = wish(server, :cancel, seven.(said))
        assert NaiveDateTime.to_time(rings) == only
      end

      for time <- [morning, evening], do: wish(server, :set, time: time)

      for said <- [morning, evening] do
        assert {:which, [_morning, _evening]} = wish(server, :cancel, seven.(said))
        eight = [old_time: said, time: Time.add(said, 1, :hour), either_half?: true]
        assert {:which, [_morning, _evening]} = wish(server, :change, eight)
      end
    end

    test "failure: when none goes by these words, the person's words get the ones that are set",
         %{
           server: server
         } do
      wish(server, :set, time: ~T[07:00:00])
      there = [shown(~N[2026-02-04 07:00:00], 1)]
      assert wish(server, :cancel, time: ~T[09:00:00]) == {:not_there, there}
      assert wish(server, :cancel, time: ~T[07:00:00], day: 6) == {:not_there, there}
      assert wish(server, :cancel, each: [6, 7]) == {:not_there, there}
      assert wish(server, :cancel_all, room: "attic") == {:not_there, there}
    end

    # Only the next one, or each one? A person who hears "cancelled" and thinks of the other one oversleeps.
    test "success: for one that repeats, they say whether it is one day or all days", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)

      for words <- [[], [time: ~T[07:00:00]], [room: "loft"]],
          do: assert(wish(server, :cancel, words) == {:which_days, weekdays})

      assert wish(server, :list) == {:alarms, [weekdays], []}
      assert wish(server, :cancel, each: @weekdays) == {:cancelled, [weekdays], nil, 0}
    end

    test "success: \"for good\" is for each day of the one that repeats, and else for the one that is there",
         %{
           server: server
         } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :set, time: ~T[09:00:00], day: 6)
      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)
      saturday = shown(~N[2026-02-07 09:00:00], 4)

      assert wish(server, :cancel, each: :all) == {:cancelled, [weekdays], saturday, 0}
      assert wish(server, :cancel, each: :all) == {:cancelled, [saturday], nil, 0}
    end

    test "success: all days of the week are all days that it has", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert {:cancelled, [%{each: @weekdays}], nil, 0} =
               wish(server, :cancel, each: [1, 2, 3, 4, 5, 6, 7])
    end

    test "success: only some of its days can go for good", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert wish(server, :cancel, each: [5]) ==
               {:changed, shown(~N[2026-02-04 07:00:00], 1, each: [1, 2, 3, 4]),
                shown(~N[2026-02-04 07:00:00], 1, each: @weekdays), []}

      assert {:alarms, [%{each: [1, 2, 3, 4]}], []} = wish(server, :list)
    end

    test "success: with a day, one that repeats leaves out only this day", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      [wednesday, thursday, friday] =
        for day <- 4..6,
            do: shown(NaiveDateTime.new!(2026, 2, day, 7, 0, 0), day - 3, each: @weekdays)

      thursday = %{thursday | except: [1]}

      assert wish(server, :cancel, day: :tomorrow) == {:skipped, [wednesday], [], thursday}

      assert wish(server, :cancel, day: 5) ==
               {:skipped, [%{friday | except: [1]}], [], %{thursday | except: [1, 3]}}

      assert [%{except: [~D[2026-02-06], ~D[2026-02-04]]}] = Server.book(server).alarms
    end

    # They can have said it already, or they only want to be sure.
    test "success: for a day on which none rings anyway, they hear the same, and nothing changes",
         %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      assert {:skipped, _wednesday, [], thursday} = wish(server, :cancel, day: :tomorrow)
      alarms = Server.book(server).alarms

      for what <- [:cancel, :cancel_all] do
        assert {:no_alarm, [%{days: 1, each: @weekdays}], [], ^thursday} =
                 wish(server, what, day: :tomorrow)

        assert {:no_alarm, [%{days: 4, room: nil}], [], ^thursday} = wish(server, what, day: 6)
      end

      assert {:no_alarm, [%{days: 1}], [], ^thursday} =
               wish(server, :cancel, day: :tomorrow, time: ~T[07:00:00])

      assert Server.book(server).alarms == alarms
    end

    test "success: the person hears of the others that ring there on that day", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :set, time: ~T[09:00:00])
      wish(server, :set, [time: ~T[08:00:00]], @phone, devices: [@attic])
      nine = shown(~N[2026-02-04 09:00:00], 1)

      assert {:skipped, [_seven], [^nine], ^nine} =
               wish(server, :cancel, [day: :tomorrow, time: ~T[07:00:00]], @loft,
                 devices: [TestPuck.device(), @attic]
               )
    end

    # The usual one is still left out on that day.
    test "success: after a day with another time, no alarm is left on that day", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :change, time: ~T[08:00:00], day: :tomorrow)
      thursday = shown(~N[2026-02-05 07:00:00], 2, each: @weekdays, except: [1])

      assert wish(server, :cancel, day: :tomorrow) ==
               {:cancelled, [shown(~N[2026-02-04 08:00:00], 1)], thursday, 0}
    end

    test "success: all of them are those of the person's own device, and with none there, those of the house",
         %{
           server: server
         } do
      wish(server, :set, time: ~T[07:00:00])
      wish(server, :set, time: ~T[08:00:00], each: @weekdays)
      wish(server, :set, [time: ~T[09:00:00]], @phone, devices: [@attic])

      assert {:cancelled, [%{room: "Loft"}, %{room: "Loft"}], nil, 1} =
               wish(server, :cancel_all, [], @loft, @two_rooms)

      assert {:elsewhere, [%{room: "Attic"}], _wish} =
               wish(server, :cancel_all, [], @loft, @two_rooms)

      assert {:cancelled, [%{room: "Loft", here?: false}], nil, 0} =
               wish(server, :cancel_all, [], @page)

      assert wish(server, :cancel_all) == :none
    end

    # "No alarms at all tomorrow" must not take the one of the day after it.
    test "success: with a day, all of them are only those of that day", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :set, time: ~T[09:00:00])
      wish(server, :set, time: ~T[10:00:00], day: 6)

      assert {:skipped, [%{each: @weekdays, days: 1}, %{each: [], days: 1}], [], %{days: 2}} =
               wish(server, :cancel_all, day: :tomorrow)

      assert {:alarms, [%{each: @weekdays, except: [1]}, %{days: 4}], []} = wish(server, :list)
    end

    # On a Tuesday evening, one still rings today, and the other one only on the next Tuesday.
    test "invariant: with a day of the week, it is the same day for all of them", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :set, time: ~T[21:00:00], each: @each_day)

      assert {:skipped, [%{rings: ~N[2026-02-03 21:00:00]}], [],
              %{rings: ~N[2026-02-04 07:00:00]}} = wish(server, :cancel_all, day: 2)

      # They can say it twice.
      assert {:no_alarm, [%{rings: ~N[2026-02-03 21:00:00]}], [],
              %{rings: ~N[2026-02-04 07:00:00]}} = wish(server, :cancel_all, day: 2)
    end

    # At eight in the evening, the coming night is a part of today.
    test "success: with \"today\", the one after midnight goes too", %{server: server} do
      for time <- [~T[21:00:00], ~T[00:30:00], ~T[07:00:00]],
          do: wish(server, :set, time: time, each: @each_day)

      assert {:skipped, [%{rings: ~N[2026-02-03 21:00:00]}, %{rings: ~N[2026-02-04 00:30:00]}],
              [], %{rings: ~N[2026-02-04 07:00:00]}} = wish(server, :cancel_all, day: :today)
    end

    test "success: with a time or some days, all of them are only these", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :set, time: ~T[09:00:00], day: 6)

      assert {:cancelled, [%{each: @weekdays}], %{days: 4}, 0} =
               wish(server, :cancel_all, each: @weekdays)

      assert {:cancelled, [%{days: 4}], nil, 0} = wish(server, :cancel_all, time: ~T[09:00:00])
    end
  end

  describe "to change one" do
    test "success: it gets the new time, and stays on its day", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], day: 6)

      [seven, eight] =
        for hour <- [7, 8], do: shown(NaiveDateTime.new!(2026, 2, 7, hour, 0, 0), 4)

      assert wish(server, :change, time: ~T[08:00:00]) == {:changed, eight, seven, []}

      assert wish(server, :change, day: 7) ==
               {:changed, shown(~N[2026-02-08 08:00:00], 5), eight, []}

      assert {:alarms, [_only_one], []} = wish(server, :list)
    end

    # Nobody has said a word of Saturday.
    test "invariant: with none on that day, the one of another day stays, and the new one comes beside it",
         %{server: server} do
      wish(server, :set, time: ~T[09:00:00], day: 6)
      saturday = shown(~N[2026-02-07 09:00:00], 4)
      tomorrow = shown(~N[2026-02-04 08:00:00], 1)

      assert wish(server, :change, day: :tomorrow, time: ~T[08:00:00]) ==
               {:moved, tomorrow, saturday, nil, []}

      assert wish(server, :list) == {:alarms, [tomorrow, saturday], []}
    end

    # "Move my alarm to Sunday" says that it leaves its day, also when Claude gives the time that it has.
    test "success: with no new time, or with its day, it goes to the new day", %{server: server} do
      wish(server, :set, time: ~T[09:00:00], day: 6)

      for {words, rings, days} <- [
            {[day: 7], ~N[2026-02-08 09:00:00], 5},
            {[day: 5, time: ~T[09:00:00]], ~N[2026-02-06 09:00:00], 3},
            {[old_day: 5, day: 6, time: ~T[10:00:00]], ~N[2026-02-07 10:00:00], 4}
          ] do
        assert {^words, {:changed, now, _before, []}} = {words, wish(server, :change, words)}
        assert now == shown(rings, days)
        assert wish(server, :list) == {:alarms, [now], []}
      end
    end

    test "success: a new time that is over today is for tomorrow", %{server: server} do
      wish(server, :set, time: ~T[22:00:00])

      assert wish(server, :change, time: ~T[07:00:00]) ==
               {:changed, shown(~N[2026-02-04 07:00:00], 1), shown(~N[2026-02-03 22:00:00], 0),
                []}
    end

    test "success: the time of now says which one", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      wish(server, :set, time: ~T[09:00:00])

      assert {:which, [_seven, _nine]} = wish(server, :change, time: ~T[08:00:00])

      assert wish(server, :change, old_time: ~T[09:00:00], time: ~T[08:00:00]) ==
               {:changed, shown(~N[2026-02-04 08:00:00], 1), shown(~N[2026-02-04 09:00:00], 1),
                []}

      assert {:not_there, [_seven, _eight]} =
               wish(server, :change, old_time: ~T[10:00:00], time: ~T[11:00:00])
    end

    test "success: for one that repeats, they say whether it is one day or all days", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      seven = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)
      half_past_six = shown(~N[2026-02-04 06:30:00], 1, each: @weekdays)

      assert wish(server, :change, time: ~T[06:30:00]) == {:which_days, seven}
      assert wish(server, :change, time: ~T[07:00:00]) == {:already, seven, []}
      assert wish(server, :list) == {:alarms, [seven], []}

      assert wish(server, :change, time: ~T[06:30:00], each: @weekdays) ==
               {:changed, half_past_six, seven, []}
    end

    # In the place of its own days, or beside them? Who oversleeps on Monday has said "weekends" and nothing else.
    test "success: with other days alone, they say whether it is only these or these too", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)
      each_day = shown(~N[2026-02-04 07:00:00], 1, each: [1, 2, 3, 4, 5, 6, 7])

      for {each, time} <- [{[6, 7], nil}, {[6, 7], ~T[07:00:00]}, {[5, 6], nil}, {[5], nil}],
          do:
            assert(
              wish(server, :change, each: each, time: time) == {:only_these_days, weekdays, each}
            )

      assert wish(server, :list) == {:alarms, [weekdays], []}

      assert wish(server, :change, each: [5], only: false) == {:already, weekdays, []}

      assert wish(server, :change, each: [6, 7], only: false) ==
               {:changed, each_day, weekdays, []}

      assert wish(server, :change, each: [6, 7], only: true) ==
               {:changed, shown(~N[2026-02-07 07:00:00], 4, each: [6, 7]), each_day, []}
    end

    test "success: with all its days among the new ones, nobody has to say what becomes of the others",
         %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert {:changed, %{each: [1, 2, 3, 4, 5, 6]}, %{each: @weekdays}, []} =
               wish(server, :change, each: [1, 2, 3, 4, 5, 6])
    end

    # "Change my alarm to nine at the weekend."
    test "invariant: with a new time, each day that they do not name stays as it is", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)
      weekend = shown(~N[2026-02-07 09:00:00], 4, each: [6, 7])

      for only <- [nil, true] do
        assert wish(server, :change, time: ~T[09:00:00], each: [6, 7], only: only) ==
                 {:moved, weekend, weekdays, nil, []}

        assert wish(server, :list) == {:alarms, [weekdays, weekend], []}
        wish(server, :cancel, time: ~T[09:00:00], each: [6, 7])
      end

      # It has the Friday, and no Saturday.
      assert wish(server, :change, time: ~T[08:00:00], each: [5, 6]) ==
               {:moved, shown(~N[2026-02-06 08:00:00], 3, each: [5, 6]),
                %{weekdays | each: [1, 2, 3, 4]}, nil, []}
    end

    # "Wake me at weekends too", with one for tomorrow alone.
    test "invariant: one that rings once stays when they name other days of the week", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00])
      tomorrow = shown(~N[2026-02-04 07:00:00], 1)

      for {words, time} <- [
            {[], ~T[07:00:00]},
            {[only: false], ~T[07:00:00]},
            {[time: ~T[09:00:00]], ~T[09:00:00]},
            {[time: ~T[09:00:00], only: true], ~T[09:00:00]}
          ] do
        weekend = shown(NaiveDateTime.new!(~D[2026-02-07], time), 4, each: [6, 7])

        assert {words, wish(server, :change, [each: [6, 7]] ++ words)} ==
                 {words, {:moved, weekend, tomorrow, nil, []}}

        assert wish(server, :list) == {:alarms, [tomorrow, weekend], []}
        wish(server, :cancel, each: [6, 7])
      end
    end

    test "success: one that rings once repeats when its day is among these, or when it is only for these",
         %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      tomorrow = shown(~N[2026-02-04 07:00:00], 1)
      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)
      assert wish(server, :change, each: @weekdays) == {:changed, weekdays, tomorrow, []}

      wish(server, :cancel, each: :all)
      wish(server, :set, time: ~T[07:00:00])

      assert wish(server, :change, each: [6, 7], only: true) ==
               {:changed, shown(~N[2026-02-07 07:00:00], 4, each: [6, 7]), tomorrow, []}
    end

    # The person has said it, and it still counts.
    test "success: a day that somebody has taken out stays out of both", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      for day <- [:tomorrow, 5], do: wish(server, :cancel, day: day)

      assert wish(server, :change, time: ~T[06:00:00], each: [4, 5]) ==
               {:moved, shown(~N[2026-02-05 06:00:00], 2, each: [4, 5], except: [3]),
                shown(~N[2026-02-09 07:00:00], 6, each: [1, 2, 3], except: [1]), nil, []}

      assert {:already, %{each: [1, 2, 3], except: [1]}, []} =
               wish(server, :change, time: ~T[07:00:00], each: [1, 2, 3])
    end

    # After "every day", an alarm for each weekday must not ring on Saturday.
    test "success: \"for good\" keeps its days, and for one that rings once, it changes this one",
         %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      seven = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)
      half_past_six = shown(~N[2026-02-04 06:30:00], 1, each: @weekdays)

      assert wish(server, :change, time: ~T[06:30:00], each: :all) ==
               {:changed, half_past_six, seven, []}

      wish(server, :cancel, each: :all)
      wish(server, :set, time: ~T[07:00:00])

      assert wish(server, :change, time: ~T[08:00:00], each: :all) ==
               {:changed, shown(~N[2026-02-04 08:00:00], 1), shown(~N[2026-02-04 07:00:00], 1),
                []}
    end

    # "Change my Friday alarm to eight" must not take away the ones from Monday to Thursday.
    test "success: only some of its days can get another time for good", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert wish(server, :change, time: ~T[08:00:00], each: [5]) ==
               {:moved, shown(~N[2026-02-06 08:00:00], 3, each: [5]),
                shown(~N[2026-02-04 07:00:00], 1, each: [1, 2, 3, 4]), nil, []}

      assert {:alarms, [%{each: [1, 2, 3, 4]}, %{each: [5]}], []} = wish(server, :list)
    end

    # "Change my seven o'clock alarm to eight." Claude takes both for the morning.
    test "success: the one in the evening stays in the evening, when there is no other one", %{
      server: server
    } do
      wish(server, :set, time: ~T[19:00:00])

      [seven, eight, nine] =
        for time <- [~T[19:00:00], ~T[20:00:00], ~T[21:00:00]],
            do: shown(NaiveDateTime.new!(~D[2026-02-04], time), 1)

      to_eight = [old_time: ~T[07:00:00], time: ~T[08:00:00]]
      assert wish(server, :change, to_eight) == {:changed, eight, seven, []}

      # They have said "nine in the evening".
      to_nine = [old_time: ~T[08:00:00], time: ~T[21:00:00]]
      assert wish(server, :change, to_nine) == {:changed, nine, eight, []}

      wish(server, :set, time: ~T[09:00:00])
      to_ten = [old_time: ~T[09:00:00], time: ~T[10:00:00]]

      assert {:changed, %{rings: ~N[2026-02-04 10:00:00]}, _in_the_morning, []} =
               wish(server, :change, to_ten)
    end

    test "success: over midnight, it stays in the same night", %{server: server} do
      wish(server, :set, time: ~T[00:30:00])

      assert {:changed, %{rings: ~N[2026-02-03 23:30:00], days: 0}, _half_past_midnight, []} =
               wish(server, :change, time: ~T[23:30:00])

      wish(server, :cancel_all)
      wish(server, :set, time: ~T[23:00:00], each: [5])

      # This Friday, and not in the night before it.
      assert {:moved, %{rings: ~N[2026-02-07 01:00:00], days: 4}, %{each: [5], except: [3]}, 3,
              []} =
               wish(server, :change, time: ~T[01:00:00], day: 5)
    end

    # Else they still count on two.
    test "success: two that ring at the same time then are one, and the person hears it", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00])
      wish(server, :set, time: ~T[08:00:00])
      eight = shown(~N[2026-02-04 08:00:00], 1)

      assert {:changed, ^eight, _seven, [one_now: ^eight]} =
               wish(server, :change, old_time: ~T[07:00:00], time: ~T[08:00:00])

      assert wish(server, :list) == {:alarms, [eight], []}

      wish(server, :set, time: ~T[09:00:00], each: [6, 7])
      weekend = shown(~N[2026-02-07 09:00:00], 4, each: [6, 7])

      assert wish(server, :change, time: ~T[09:00:00], each: [6, 7], old_time: ~T[08:00:00]) ==
               {:moved, weekend, eight, nil, [one_now: weekend]}
    end

    # The one for each weekday rings for both then. Nobody may find out in the morning that its sound is off.
    test "failure: the one that stays can be on another voice device of the room, and its notes count",
         %{server: server} do
      parts = %{satellite: "assist_satellite.new", speakers: ["media_player.new"], timers: nil}
      new = TestPuck.device(Map.put(parts, :device, "new puck"))
      satellite = %{"entity_id" => "assist_satellite.new", "state" => "idle"}
      speaker = %{"entity_id" => "media_player.new", "state" => "idle"}
      off = Map.put(speaker, "attributes", %{"volume_level" => 0})
      home = [devices: [TestPuck.device(), new], states: [satellite, off | TestPuck.states()]]

      at_eight = [time: ~T[08:00:00], each: @weekdays]
      wish(server, :set, at_eight, %{@loft | device: "new puck"}, home)
      wish(server, :set, [time: ~T[07:00:00]], @loft, home)

      assert {:changed, eight, _seven, [{:one_now, eight}, :silent]} =
               wish(server, :change, [old_time: ~T[07:00:00], time: ~T[08:00:00]], @loft, home)

      assert [%{device: "new puck"}] = Server.book(server).alarms
    end

    # It rings on the minute then, as each other one with a time of the clock.
    test "success: one that rings after so many minutes can also go to another day", %{
      server: server
    } do
      pass(server, 10_500)
      wish(server, :set, minutes: 20)

      assert {:changed, %{rings: ~N[2026-02-04 20:20:00]}, _before, []} =
               wish(server, :change, day: :tomorrow)
    end

    # Else a person oversleeps on the days after it.
    test "success: with a day, one that repeats has another time only on this one", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert wish(server, :change, day: :tomorrow, time: ~T[08:00:00]) ==
               {:moved, shown(~N[2026-02-04 08:00:00], 1),
                shown(~N[2026-02-05 07:00:00], 2, each: @weekdays, except: [1]), 1, []}

      assert wish(server, :change, day: :tomorrow, time: ~T[08:15:00]) ==
               {:changed, shown(~N[2026-02-04 08:15:00], 1), shown(~N[2026-02-04 08:00:00], 1),
                []}

      assert {:already, %{each: @weekdays}, []} =
               wish(server, :change, day: 4, time: ~T[07:00:00])
    end

    test "success: it moves from one day to another, and keeps its time", %{server: server} do
      wish(server, :set, time: ~T[09:00:00], day: 6)
      wish(server, :set, time: ~T[08:00:00], day: 7)
      nine = shown(~N[2026-02-07 09:00:00], 4)

      # The one of Sunday is not the one that the person means.
      assert wish(server, :change, old_day: 6, day: 7) ==
               {:changed, shown(~N[2026-02-08 09:00:00], 5), nine, []}

      assert {:not_there, [_eight, _nine]} = wish(server, :change, old_day: 6, day: :tomorrow)
    end

    test "success: with the day alone on which it rings now, it stays on that day", %{
      server: server
    } do
      wish(server, :set, time: ~T[09:00:00], day: 6)
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert wish(server, :change, old_day: 6, time: ~T[10:00:00]) ==
               {:changed, shown(~N[2026-02-07 10:00:00], 4), shown(~N[2026-02-07 09:00:00], 4),
                []}

      assert {:moved, %{rings: ~N[2026-02-06 08:00:00]}, _each, 3, []} =
               wish(server, :change, old_day: 5, time: ~T[08:00:00])
    end

    test "success: one that repeats rings on another day in place of one of its own", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)

      # On Sunday it had none, so nothing else changes.
      assert wish(server, :change, day: 7) ==
               {:moved, shown(~N[2026-02-08 07:00:00], 5), weekdays, nil, []}

      assert wish(server, :change, old_day: 5, day: 6) ==
               {:moved, shown(~N[2026-02-07 07:00:00], 4), %{weekdays | except: [3]}, 3, []}
    end

    # It is over today, and it must not ring at once for that.
    test "invariant: it does not ring before its new time", %{server: server} do
      wish(server, :set, time: ~T[21:00:00], each: @weekdays)
      pass(server, 2 * @an_hour)
      assert_received {:intent, "HassStartTimer", "puck"}

      wish(server, :change, time: ~T[21:30:00], each: @weekdays)
      pass(server, @an_hour)
      refute_received {:intent, _name, _device}
    end
  end

  # "Each weekday at seven, but tomorrow at six."
  describe "one that repeats, with days that are different" do
    test "success: a new one rings then as the person says, and on each other day at its time", %{
      server: server
    } do
      assert wish(server, :set,
               time: ~T[07:00:00],
               each: @weekdays,
               but: [{:tomorrow, ~T[06:00:00]}, {5, nil}]
             ) ==
               {:set, shown(~N[2026-02-05 07:00:00], 2, each: @weekdays, except: [1, 3]),
                [instead: [shown(~N[2026-02-04 06:00:00], 1)]]}

      assert rings(server, 6 * 24) == [
               ~N[2026-02-04 06:00:00],
               ~N[2026-02-05 07:00:00],
               ~N[2026-02-09 07:00:00]
             ]
    end

    test "success: it can have another time on some days of each week, and begin later", %{
      server: server
    } do
      assert wish(server, :set,
               time: ~T[07:00:00],
               each: @weekdays,
               from: 5,
               but: [{{:each, 5}, ~T[09:00:00]}]
             ) ==
               {:set, shown(~N[2026-02-09 07:00:00], 6, each: [1, 2, 3, 4], except: [1, 2]),
                [instead: [shown(~N[2026-02-06 09:00:00], 3, each: [5])]]}

      assert rings(server, 6 * 24) == [~N[2026-02-06 09:00:00], ~N[2026-02-09 07:00:00]]
    end

    # "Wake me at seven every weekday." Then, once more: "Wake me at seven every weekday, but not tomorrow."
    test "success: when it is there already, only the days that are different change", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      weekdays = [time: ~T[07:00:00], each: @weekdays]

      assert {:already, %{days: 1, except: []}, []} = wish(server, :set, [from: 5] ++ weekdays)

      assert {:set, %{days: 2, except: [1]}, []} =
               wish(server, :set, [but: [tomorrow: nil]] ++ weekdays)

      assert {:set, %{days: 2, except: [1]}, [instead: [%{rings: ~N[2026-02-04 06:00:00]}]]} =
               wish(server, :set, [but: [tomorrow: ~T[06:00:00]]] ++ weekdays)

      # Nothing rings at seven tomorrow, but the one for six still does.
      assert {:changed, %{each: [1, 2, 3, 4], except: [1]}, %{each: @weekdays},
              [
                still: [%{rings: ~N[2026-02-04 06:00:00]}],
                instead: [%{each: [5], rings: ~N[2026-02-06 09:00:00]}]
              ]} =
               wish(server, :set, [from: 5, but: [{{:each, 5}, ~T[09:00:00]}]] ++ weekdays)

      assert rings(server, 6 * 24) == [
               ~N[2026-02-04 06:00:00],
               ~N[2026-02-05 07:00:00],
               ~N[2026-02-06 09:00:00],
               ~N[2026-02-09 07:00:00]
             ]
    end

    # Else the old one rings tomorrow. And when the person speaks of it later, Orac cannot say which one it means.
    test "success: one that is there for some of its days becomes a part of it", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert wish(server, :set, time: ~T[07:00:00], each: @each_day, but: [tomorrow: nil]) ==
               {:changed, shown(~N[2026-02-05 07:00:00], 2, each: @each_day, except: [1]),
                shown(~N[2026-02-04 07:00:00], 1, each: @weekdays), []}

      assert [_only_one] = Server.book(server).alarms
    end

    # Both ring on a Friday.
    test "success: it is the same with two of them", %{server: server} do
      for each <- [[3, 5, 6], [1, 2, 4, 5, 7]],
          do: wish(server, :set, time: ~T[07:00:00], each: each)

      wish(server, :cancel, time: ~T[07:00:00], day: 7)
      wish(server, :cancel, time: ~T[07:00:00], day: 4)

      # The person says now that it rings on each day, so it also rings on the days that they had taken out.
      assert wish(server, :set, time: ~T[07:00:00], each: @each_day, but: [{6, nil}]) ==
               {:set, shown(~N[2026-02-04 07:00:00], 1, each: @each_day, except: [4]), []}

      assert [_only_one] = Server.book(server).alarms
    end

    # "Every morning at seven. Tomorrow nine is early enough."
    test "success: it can also have another time on one day", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert {:changed, %{each: @each_day, except: [1]}, %{each: @weekdays},
              [instead: [%{rings: ~N[2026-02-04 09:00:00]}]]} =
               wish(server, :set,
                 time: ~T[07:00:00],
                 each: @each_day,
                 but: [tomorrow: ~T[09:00:00]]
               )

      assert rings(server, 48) == [~N[2026-02-04 09:00:00], ~N[2026-02-05 07:00:00]]
    end

    # The new one is for the room, and any voice device there can ring. So it stays where the person knows it.
    test "success: it stays on the voice device of the old one", %{server: server} do
      two = [devices: [TestPuck.device(), TestPuck.device(%{device: "another puck"})]]
      wish(server, :set, [time: ~T[07:00:00], each: @weekdays], @loft, two)

      wish(
        server,
        :set,
        [time: ~T[07:00:00], each: @each_day, but: [tomorrow: nil]],
        %{@loft | device: "another puck"},
        two
      )

      assert [%{device: "puck", rings: {:each, @each_day, _seven}}] = Server.book(server).alarms
    end

    test "success: before the first day of the new one, that one rings as before", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :cancel, day: 5)

      assert {:changed, %{each: @each_day, days: 1, except: [3, 4, 5]}, %{except: [3]}, []} =
               wish(server, :set, time: ~T[07:00:00], each: @each_day, from: 1)

      assert rings(server, 7 * 24) == [
               ~N[2026-02-04 07:00:00],
               ~N[2026-02-05 07:00:00],
               ~N[2026-02-09 07:00:00],
               ~N[2026-02-10 07:00:00]
             ]
    end

    # One of them does not ring this Friday, and the other one does.
    test "success: with two of them, each of their days counts until then", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :cancel, day: 5)
      wish(server, :set, time: ~T[07:00:00], each: [5, 6])
      wish(server, :set, time: ~T[07:00:00], each: @each_day, from: 1)

      assert rings(server, 6 * 24) == [
               ~N[2026-02-04 07:00:00],
               ~N[2026-02-05 07:00:00],
               ~N[2026-02-06 07:00:00],
               ~N[2026-02-07 07:00:00],
               ~N[2026-02-09 07:00:00]
             ]
    end

    # For one that is there, the first day can only be two weeks away. A new one can wait longer.
    test "success: with a first day that is further away, both stay", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert {:set, %{each: @each_day, rings: ~N[2026-03-01 07:00:00]}, []} =
               wish(server, :set, time: ~T[07:00:00], each: @each_day, from: ~D[2026-03-01])

      assert [_weekdays, _each_day] = Server.book(server).alarms
    end

    # Somebody has set this one for that day alone.
    test "success: one that rings only once on such a day stays, and the person hears of it", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00])
      seven = shown(~N[2026-02-04 07:00:00], 1)

      assert {:set, %{days: 2, except: [1]}, [still: [^seven]]} =
               wish(server, :set, time: ~T[07:00:00], each: @weekdays, but: [tomorrow: nil])
    end

    # The person has named that room, so Orac does not ask.
    test "success: the one that is there already can also be in another room", %{server: server} do
      in_the_attic = [time: ~T[07:00:00], each: @weekdays, room: "attic"]
      wish(server, :set, in_the_attic, @phone, @two_rooms)

      assert {:set, %{room: "Attic", days: 2, except: [1]}, []} =
               wish(server, :set, [but: [tomorrow: nil]] ++ in_the_attic, @loft, @two_rooms)

      # Only one of these has a room, so it is the one for somebody with a phone.
      devices = [devices: [TestPuck.device(), %{@attic | room: nil}]]
      weekdays = [time: ~T[07:00:00], each: @weekdays]
      wish(server, :set, weekdays, @phone, devices)

      assert {:set, %{room: "Loft", days: 2, except: [1]}, []} =
               wish(server, :set, [but: [tomorrow: nil]] ++ weekdays, @phone, devices)

      # It is the same when it becomes a part of the new one.
      each_day = [time: ~T[07:00:00], each: @each_day, but: [{5, nil}]]

      assert {:changed, %{room: "Loft", each: @each_day, except: [3]}, %{except: [1]}, []} =
               wish(server, :set, each_day, @phone, devices)
    end

    test "invariant: of two that ring at the same time, only one stays, and the person hears of each time",
         %{server: server} do
      wish(server, :set, time: ~T[07:00:00], day: 4)
      wish(server, :set, time: ~T[09:00:00], day: 6)
      wish(server, :set, time: ~T[06:00:00], each: @each_day)

      assert {:set, %{each: @weekdays, rings: ~N[2026-02-05 07:00:00]},
              [
                one_now: %{rings: ~N[2026-02-05 07:00:00]},
                one_now: %{rings: ~N[2026-02-07 09:00:00]},
                one_now: %{rings: ~N[2026-02-04 06:00:00]},
                others: [%{each: @each_day}],
                instead: [%{each: [6]}, %{each: [], rings: ~N[2026-02-04 06:00:00]}]
              ]} =
               wish(server, :set,
                 time: ~T[07:00:00],
                 each: @weekdays,
                 but: [{{:each, 6}, ~T[09:00:00]}, {:tomorrow, ~T[06:00:00]}]
               )

      assert [
               {:each, @each_day, ~T[06:00:00]},
               {:each, @weekdays, ~T[07:00:00]},
               {:each, [6], ~T[09:00:00]}
             ] = for(%{rings: rings} <- Server.book(server).alarms, do: rings)
    end

    test "success: until the first day of a change, it rings as before", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      until_then =
        for days <- 1..3,
            do: shown(NaiveDateTime.add(~N[2026-02-03 07:00:00], days, :day), days)

      assert wish(server, :change, time: ~T[08:00:00], each: :all, from: 1) ==
               {:changed, shown(~N[2026-02-09 08:00:00], 6, each: @weekdays, except: [1, 2, 3]),
                shown(~N[2026-02-04 07:00:00], 1, each: @weekdays), [instead: until_then]}

      assert rings(server, 7 * 24) == [
               ~N[2026-02-04 07:00:00],
               ~N[2026-02-05 07:00:00],
               ~N[2026-02-06 07:00:00],
               ~N[2026-02-09 08:00:00],
               ~N[2026-02-10 08:00:00]
             ]
    end

    # "Change it to seven", at eight in the evening. They still count on the one for nine.
    test "success: when the new time is over today, it still rings as before today", %{
      server: server
    } do
      nine = shown(~N[2026-02-03 21:00:00], 0)
      wish(server, :set, time: ~T[21:00:00], each: @each_day)

      assert {:changed, %{rings: ~N[2026-02-04 19:00:00], except: []}, %{days: 0},
              [instead: [^nine]]} = wish(server, :change, time: ~T[19:00:00], each: :all)

      assert rings(server, 24) == [~N[2026-02-03 21:00:00], ~N[2026-02-04 19:00:00]]
    end

    # It is a Tuesday.
    test "success: it is the same when only this day of the week changes", %{server: server} do
      nine = shown(~N[2026-02-03 21:00:00], 0)
      wish(server, :set, time: ~T[21:00:00], each: [1, 2])

      assert {:moved, %{rings: ~N[2026-02-10 19:00:00], each: [2], except: []}, %{each: [1]}, nil,
              [instead: [^nine]]} = wish(server, :change, time: ~T[19:00:00], each: [2])
    end

    test "success: with only some of its days, the others keep their time", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert wish(server, :change, time: ~T[08:00:00], each: [4, 5], but: [{5, ~T[09:00:00]}]) ==
               {:moved, shown(~N[2026-02-05 08:00:00], 2, each: [4, 5], except: [3]),
                shown(~N[2026-02-04 07:00:00], 1, each: [1, 2, 3]), nil,
                [instead: [shown(~N[2026-02-06 09:00:00], 3)]]}
    end

    test "success: with the time that it has already, only the days that are different change", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      to_seven = &wish(server, :change, time: ~T[07:00:00], each: :all, but: &1)

      assert {:already, %{except: []}, []} = to_seven.(tomorrow: nil)

      assert {:set, %{days: 2, except: [1]}, [instead: [%{rings: ~N[2026-02-04 06:00:00]}]]} =
               to_seven.(tomorrow: ~T[06:00:00])
    end

    test "invariant: with none of its days left to change, nothing changes", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)

      assert wish(server, :change, time: ~T[08:00:00], each: [5], but: [{{:each, 5}, nil}]) ==
               {:already, weekdays, []}

      assert wish(server, :list) == {:alarms, [weekdays], []}
    end

    test "success: one that goes still rings on the days that the person leaves out", %{
      server: server
    } do
      seven = shown(~N[2026-02-04 07:00:00], 1)
      weekdays = %{seven | each: @weekdays}
      on_fridays = shown(~N[2026-02-06 07:00:00], 3, each: [5])

      for {what, words, result} <- [
            {:cancel, [each: :all, from: :today, but: [tomorrow: nil]],
             {:cancelled, [%{weekdays | except: [1]}], seven, 0}},
            {:cancel_all, [from: :today, but: [tomorrow: nil]],
             {:cancelled, [%{weekdays | except: [1]}], seven, 0}},
            {:cancel_all, [time: ~T[07:00:00], each: :all, from: :today, but: [tomorrow: nil]],
             {:cancelled, [%{weekdays | except: [1]}], seven, 0}},
            {:cancel, [each: :all, but: [{{:each, 5}, nil}]],
             {:changed, on_fridays, weekdays, []}}
          ] do
        wish(server, :set, time: ~T[07:00:00], each: @weekdays)
        assert {what, wish(server, what, words)} == {what, result}
        assert {:alarms, [_only_what_is_left], []} = wish(server, :list)
        wish(server, :cancel_all)
      end
    end

    # "No alarms this week, except on Friday." A person who says that still counts on it in the next week.
    test "success: with only single days that stay, Orac asks before one that repeats goes for good",
         %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :set, time: ~T[09:00:00], day: 6)
      before = Server.book(server).alarms
      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)
      not_on_friday = [but: [{5, nil}]]

      for {what, words} <- [
            {:cancel_all, []},
            {:cancel_all, [time: ~T[07:00:00], each: :all]},
            {:cancel, [time: ~T[07:00:00], each: :all]},
            {:cancel, [each: @weekdays]}
          ] do
        assert {what, words, wish(server, what, words ++ not_on_friday)} ==
                 {what, words, {:for_good, [weekdays]}}
      end

      assert Server.book(server).alarms == before

      # The one of the Mondays goes, and nobody can mean that for a while.
      assert {:changed, %{each: [2, 3, 4, 5]}, %{each: @weekdays}, [instead: [%{days: 6}]]} =
               wish(server, :cancel, each: [1], but: [{1, nil}])
    end

    # Nobody says "not on Saturdays" of one week. This one does not ring then anyway.
    test "success: with a day of each week that stays, Orac does not ask", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert {:cancelled, [%{each: @weekdays, except: []}], nil, 0} =
               wish(server, :cancel, each: :all, but: [{{:each, 6}, nil}])
    end

    test "success: when all of them go, a day of each week can stay", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :set, time: ~T[09:00:00], day: 6)

      assert {:cancelled, [%{each: @weekdays, except: [{:each, 5}]}, %{days: 4, except: []}],
              %{each: [5], days: 3}, 0} = wish(server, :cancel_all, but: [{{:each, 5}, nil}])

      assert [%{rings: {:each, [5], ~T[07:00:00]}}] = Server.book(server).alarms
    end

    test "success: one that rings only once goes with no question", %{server: server} do
      for day <- [:tomorrow, 6], do: wish(server, :set, time: ~T[09:00:00], day: day)

      assert {:cancelled, [%{days: 4, except: []}], %{days: 1}, 0} =
               wish(server, :cancel_all, but: [tomorrow: nil])
    end

    # Both ring on a Wednesday.
    test "invariant: two that still ring at the same time then are one", %{server: server} do
      for each <- [[1, 2, 3], [3, 4, 5]], do: wish(server, :set, time: ~T[07:00:00], each: each)

      assert {:for_good, [_monday_to_wednesday, _wednesday_to_friday]} =
               wish(server, :cancel_all, but: [tomorrow: nil])

      assert {:cancelled, [%{except: [1]}, %{except: [1]}], %{days: 1}, 0} =
               wish(server, :cancel_all, from: :today, but: [tomorrow: nil])

      assert [%{rings: {:once, ~N[2026-02-04 07:00:00]}}] = Server.book(server).alarms
    end

    test "success: on two voice devices of one room, each day that stays is there once", %{
      server: server
    } do
      two = [devices: [TestPuck.device(), TestPuck.device(%{device: "another puck"})]]
      seven = [time: ~T[07:00:00], each: @weekdays]
      wish(server, :set, seven, @loft, devices: [TestPuck.device()])

      wish(
        server,
        :set,
        [time: ~T[07:00:00], each: [5, 6]],
        %{@loft | device: "another puck"},
        two
      )

      assert {:cancelled, [%{except: [{:each, 5}]}, %{except: [{:each, 5}]}], _next, 0} =
               wish(server, :cancel_all, [but: [{{:each, 5}, nil}]], @loft, two)
    end

    test "invariant: it is the same for those that ring each week", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :cancel, day: :tomorrow)
      wish(server, :set, time: ~T[07:00:00], each: [5, 6])
      wish(server, :cancel_all, but: [{{:each, 5}, nil}])
      assert [%{rings: {:each, [5], ~T[07:00:00]}}] = Server.book(server).alarms

      # Only the first one leaves out tomorrow. So the other one stays.
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :cancel, day: :tomorrow)
      wish(server, :set, time: ~T[09:00:00], day: 6)
      wish(server, :cancel_all, but: [{{:each, 3}, ~T[08:00:00]}])

      assert [%{rings: {:each, [3], ~T[08:00:00]}, except: []}] = Server.book(server).alarms
    end

    test "success: the person hears which one still rings on the days that stay", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :set, time: ~T[09:00:00], each: [6])

      assert {:cancelled, [%{each: @weekdays, except: [1]}, %{each: [6], except: []}], _next, 0} =
               wish(server, :cancel_all, from: :today, but: [tomorrow: nil])
    end

    test "invariant: when none of them goes, nothing changes", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      seven = shown(~N[2026-02-04 07:00:00], 1)

      for what <- [:cancel, :cancel_all],
          do: assert(wish(server, what, but: [tomorrow: nil]) == {:not_there, [seven]})

      assert wish(server, :list) == {:alarms, [seven], []}
    end

    test "success: the person hears of another one that rings on a day that they leave out", %{
      server: server
    } do
      wish(server, :set, time: ~T[06:00:00])
      wish(server, :set, time: ~T[09:00:00], day: 6)
      weekdays = [time: ~T[07:00:00], each: @weekdays]

      assert {:set, %{days: 3}, [still: [%{rings: ~N[2026-02-04 06:00:00]}]]} =
               wish(server, :set, [but: [{:tomorrow, nil}, {4, nil}]] ++ weekdays)

      # With a first day alone, they have named none of the days before it.
      wish(server, :cancel, each: @weekdays)
      assert {:set, %{days: 6}, []} = wish(server, :set, [from: 1] ++ weekdays)

      # Only when it is a single day, Orac says "but not tomorrow".
      wish(server, :cancel, each: @weekdays)

      assert {:set, %{days: 2, except: [1]}, [still: [%{rings: ~N[2026-02-04 06:00:00]}]]} =
               wish(server, :set, [from: 4] ++ weekdays)
    end

    test "success: they also hear of it when one changes, or is there already", %{server: server} do
      wish(server, :set, time: ~T[06:00:00])
      six = shown(~N[2026-02-04 06:00:00], 1)
      not_tomorrow = [each: @weekdays, but: [tomorrow: nil]]

      for {what, time, kind} <- [{:set, ~T[07:00:00], :set}, {:change, ~T[08:00:00], :changed}] do
        wish(server, :set, time: ~T[07:00:00], each: @weekdays)
        result = wish(server, what, [time: time] ++ not_tomorrow)

        assert {what, elem(result, 0), List.last(Tuple.to_list(result))[:still]} ==
                 {what, kind, [six]}

        wish(server, :cancel, each: @weekdays)
      end
    end

    # They have said it before, and Orac says it again: "each weekday, but not tomorrow".
    test "success: so it is with a day that they have taken out before, and never with the first day",
         %{
           server: server
         } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      wish(server, :cancel, day: :tomorrow)
      for day <- [:tomorrow, 4], do: wish(server, :set, time: ~T[09:00:00], day: day)
      nine = shown(~N[2026-02-04 09:00:00], 1)

      assert {:changed, %{days: 2, except: [1]}, _seven, [still: [^nine]]} =
               wish(server, :change, time: ~T[08:00:00], each: @weekdays)
    end

    # This one rings tomorrow in the place of the new one. So they know of it on that day, and on no other one.
    test "success: they hear of one that rings on two of the days", %{server: server} do
      wish(server, :set, time: ~T[09:00:00], each: @each_day)

      assert {:set, %{each: @weekdays, except: [1, 3]},
              [
                one_now: %{rings: ~N[2026-02-04 09:00:00]},
                still: [%{rings: ~N[2026-02-06 09:00:00], each: @each_day}],
                instead: [%{rings: ~N[2026-02-04 09:00:00], each: []}]
              ]} =
               wish(server, :set,
                 time: ~T[07:00:00],
                 each: @weekdays,
                 but: [{:tomorrow, ~T[09:00:00]}, {5, nil}]
               )
    end

    # "And at eight on Fridays, but not this Friday."
    test "success: each day counts that one of the new ones leaves out", %{server: server} do
      wish(server, :set, time: ~T[06:00:00], day: 5)

      assert {:set, %{each: [1, 2, 3, 4], except: []},
              [still: [%{rings: ~N[2026-02-06 06:00:00]}], instead: [%{each: [5], except: [3]}]]} =
               wish(server, :set,
                 time: ~T[07:00:00],
                 each: @weekdays,
                 but: [{{:each, 5}, ~T[08:00:00]}, {5, nil}]
               )
    end

    test "success: they hear of it with the day that they name, and only once", %{server: server} do
      wish(server, :set, time: ~T[06:00:00], each: [1, 5])
      weekdays = [time: ~T[07:00:00], each: @weekdays]

      # It rings this Friday too, but they have named the Monday.
      assert {:set, %{days: 1}, [still: [%{rings: ~N[2026-02-09 06:00:00], days: 6}]]} =
               wish(server, :set, [but: [{1, nil}]] ++ weekdays)

      # On a Saturday, the new one never rings.
      wish(server, :cancel_all)
      wish(server, :set, time: ~T[10:00:00], day: 6)

      assert {:set, %{days: 1},
              [still: [%{rings: ~N[2026-02-07 10:00:00]}], instead: [%{days: 4}]]} =
               wish(server, :set, [but: [{6, ~T[09:00:00]}]] ++ weekdays)

      # This one rings on the first day and on the one that they name.
      wish(server, :cancel_all)
      wish(server, :set, time: ~T[09:00:00], each: @each_day)

      assert {:set, %{days: 1}, [still: [%{rings: ~N[2026-02-06 09:00:00], each: @each_day}]]} =
               wish(server, :set, [but: [{5, nil}]] ++ weekdays)
    end

    test "failure: one that rings only once has no such days", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      seven = shown(~N[2026-02-04 07:00:00], 1)

      for words <- [[from: 5], [but: [tomorrow: nil]]],
          do:
            assert(
              wish(server, :change, [time: ~T[08:00:00]] ++ words) ==
                {:error, {:only_once, seven}}
            )

      assert wish(server, :list) == {:alarms, [seven], []}
    end

    test "failure: with a time that is over, or a first day that is too far away, nothing changes",
         %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      before = Server.book(server).alarms
      over = {:error, {:over, shown(~N[2026-02-03 19:00:00], 0, room: nil)}}

      for {what, words, trouble} <- [
            {:set, [time: ~T[08:00:00], each: @weekdays, but: [today: ~T[19:00:00]]], over},
            {:set, [time: ~T[07:00:00], each: @weekdays, but: [today: ~T[19:00:00]]], over},
            {:set, [time: ~T[08:00:00], each: @weekdays, from: ~D[2027-03-01]],
             {:error, {:too_far, 366}}},
            {:change, [time: ~T[08:00:00], each: :all, from: ~D[2026-03-01]],
             {:error, {:too_far, 14}}},
            {:cancel, [each: :all, from: ~D[2026-03-01]], {:error, {:too_far, 14}}},
            {:cancel_all, [from: ~D[2026-03-01]], {:error, {:too_far, 14}}}
          ],
          do: assert({what, words, wish(server, what, words)} == {what, words, trouble})

      assert Server.book(server).alarms == before
    end

    test "success: for one in another room, Orac asks first, and the yes is for the same days", %{
      server: server
    } do
      tomorrow = in_the_attic(~N[2026-02-04 07:00:00], 1)
      weekdays = %{tomorrow | each: @weekdays}

      for {what, words} <- [cancel: [each: :all], cancel_all: []] do
        in_the_attic = [time: ~T[07:00:00], each: @weekdays, room: "attic"]
        wish(server, :set, in_the_attic, @phone, @two_rooms)

        # The days come before the room.
        not_tomorrow = [but: [tomorrow: nil]] ++ words

        assert wish(server, what, not_tomorrow, @loft, @two_rooms) == {:for_good, [weekdays]}

        assert {:elsewhere, [^weekdays], wish} =
                 wish(server, what, [from: :today] ++ not_tomorrow, @loft, @two_rooms)

        assert yes(server, wish, @loft) ==
                 {:cancelled, [%{weekdays | except: [1]}], tomorrow, 0}

        wish(server, :cancel, [room: "attic"], @phone, @two_rooms)
      end
    end

    test "success: the question names only the ones that change", %{server: server} do
      for {time, each} <- [{~T[07:00:00], @weekdays}, {~T[09:00:00], [5]}],
          do: wish(server, :set, [time: time, each: each, room: "attic"], @phone, @two_rooms)

      assert {:elsewhere, [%{each: @weekdays}], %{these: [_only_this_one]}} =
               wish(server, :cancel_all, [but: [{{:each, 5}, nil}]], @loft, @two_rooms)
    end
  end

  # Somebody who sleeps in the other room could trust it.
  test "success: with a voice device in another room, the person hears in which room a changed one rings",
       %{server: server} do
    wish(server, :set, [time: ~T[07:00:00], each: @weekdays], @loft, @two_rooms)

    for {words, kind} <- [
          {[time: ~T[08:00:00], day: 5], :moved},
          {[time: ~T[08:00:00], each: [1, 2]], :moved},
          {[old_time: ~T[07:00:00], time: ~T[06:00:00], each: :all], :changed}
        ] do
      result = wish(server, :change, words, @loft, @two_rooms)

      assert {kind, "Loft", false} ==
               {elem(result, 0), elem(result, 1).room, elem(result, 1).here?}
    end
  end

  # The person can mean one of their own that is gone already, and somebody else counts on this one.
  describe "one in another room that the person has not named" do
    setup %{server: server} do
      wish(server, :set, [time: ~T[07:00:00], room: "attic"], @phone, @two_rooms)
      :ok
    end

    test "success: Orac says which alarm that is, and only a yes takes it away", %{server: server} do
      seven = in_the_attic(~N[2026-02-04 07:00:00], 1)

      for {person, words} <- [
            {@loft, []},
            {@page, []},
            {@phone, [time: ~T[07:00:00]]},
            {@loft, [day: :tomorrow]}
          ] do
        assert {:elsewhere, [^seven], wish} = wish(server, :cancel, words, person, @two_rooms)
        assert [%{room: "attic", id: id}] = Server.book(server).alarms
        assert wish.these == [id]
        assert yes(server, wish, person) == {:cancelled, [seven], nil, 0}
        wish(server, :set, [time: ~T[07:00:00], room: "attic"], @phone, @two_rooms)
      end
    end

    test "success: it is the same for a change, also when this one stays and a new one comes beside it",
         %{server: server} do
      seven = in_the_attic(~N[2026-02-04 07:00:00], 1)
      eight = in_the_attic(~N[2026-02-04 08:00:00], 1)
      on_saturday = in_the_attic(~N[2026-02-07 09:00:00], 4)

      for {words, result} <- [
            {[time: ~T[08:00:00]], {:changed, eight, seven, []}},
            {[time: ~T[09:00:00], day: 6], {:moved, on_saturday, eight, nil, []}}
          ] do
        before = Server.book(server).alarms

        assert {:elsewhere, [_seven_or_eight], wish} =
                 wish(server, :change, words, @loft, @two_rooms)

        assert Server.book(server).alarms == before
        assert yes(server, wish, @loft) == result
      end
    end

    test "success: of one that repeats, the person hears what goes or changes", %{server: server} do
      each_at_six = [time: ~T[06:00:00], each: @weekdays, room: "attic"]
      wish(server, :set, each_at_six, @phone, @two_rooms)
      tomorrow = in_the_attic(~N[2026-02-04 06:00:00], 1)
      each = %{tomorrow | each: @weekdays}

      for {what, words, shown} <- [
            {:cancel, [day: :tomorrow, time: ~T[06:00:00]], tomorrow},
            {:cancel, [each: [5, 6]], %{tomorrow | each: [5]}},
            {:cancel, [each: :all], each},
            {:change, [day: :tomorrow, old_time: ~T[06:00:00], time: ~T[06:30:00]], each}
          ],
          do: assert({:elsewhere, [^shown], _wish} = wish(server, what, words, @loft, @two_rooms))

      # The question about its days comes first, because it changes nothing.
      at_six = [time: ~T[06:00:00]]
      assert {:which_days, ^each} = wish(server, :cancel, at_six, @loft, @two_rooms)
    end

    # "Cancel all alarms, and wake me at nine": the one for nine is set before the person says yes.
    test "invariant: one question is for all of them, and the yes takes no other one away", %{
      server: server
    } do
      wish(server, :set, [time: ~T[08:00:00], room: "cellar"], @phone, @three_rooms)

      for {words, gone} <- [
            {[day: :tomorrow], :skipped},
            {[], :cancelled}
          ] do
        assert {:elsewhere, [%{room: "Attic"}, %{room: "Cellar"}], wish} =
                 wish(server, :cancel_all, words, @loft, @three_rooms)

        assert [_seven, _eight] = Server.book(server).alarms
        wish(server, :set, [time: ~T[09:00:00]], @loft, @three_rooms)
        wish(server, :set, [time: ~T[09:00:00], room: "attic"], @phone, @three_rooms)

        result = yes(server, wish, @loft, @three_rooms)
        assert {^gone, [%{room: "Attic"}, %{room: "Cellar"}], _others, _next} = result

        assert ["attic", "loft"] ==
                 Enum.sort(for alarm <- Server.book(server).alarms, do: alarm.room)

        wish(server, :cancel_all, [room: "loft"], @phone, @three_rooms)
        wish(server, :cancel_all, [room: "attic"], @phone, @three_rooms)
        wish(server, :set, [time: ~T[07:00:00], room: "attic"], @phone, @three_rooms)
        wish(server, :set, [time: ~T[08:00:00], room: "cellar"], @phone, @three_rooms)
      end
    end

    # "No alarms tomorrow, only one at nine in the attic", from a phone. The new one is set before the question.
    test "success: after the yes, the person hears what is still set there", %{server: server} do
      seven = in_the_attic(~N[2026-02-04 07:00:00], 1)
      nine = in_the_attic(~N[2026-02-04 09:00:00], 1)

      for {words, result} <- [
            {[day: :tomorrow], {:skipped, [seven], [nine], nine}},
            {[], {:cancelled, [seven], nine, 0}}
          ] do
        assert {:elsewhere, [^seven], wish} =
                 wish(server, :cancel_all, words, @phone, @two_rooms)

        wish(server, :set, [time: ~T[09:00:00], room: "attic"], @phone, @two_rooms)
        assert {words, yes(server, wish, @phone)} == {words, result}

        wish(server, :cancel_all, [room: "attic"], @phone, @two_rooms)
        wish(server, :set, [time: ~T[07:00:00], room: "attic"], @phone, @two_rooms)
      end
    end

    # Somebody in that room did not wait for the answer.
    test "failure: what has changed before the yes stays as it is", %{server: server} do
      {:elsewhere, [_seven], to_nine} =
        wish(server, :change, [time: ~T[09:00:00]], @loft, @two_rooms)

      {:elsewhere, [_seven], cancel} = wish(server, :cancel, [], @loft, @two_rooms)
      wish(server, :change, [time: ~T[08:00:00], room: "attic"], @phone, @two_rooms)
      eight = in_the_attic(~N[2026-02-04 08:00:00], 1)

      for wish <- [to_nine, cancel],
          do: assert(yes(server, wish, @loft) == {:not_there, [eight]})

      wish(server, :cancel_all, [room: "attic"], @phone, @two_rooms)
      assert yes(server, cancel, @loft) == :none

      set = [time: ~T[07:00:00], each: @weekdays, room: "attic"]
      wish(server, :set, set, @phone, @two_rooms)
      not_then = [day: :tomorrow]
      {:elsewhere, [tomorrow], wish} = wish(server, :cancel, not_then, @loft, @two_rooms)
      wish(server, :cancel, [room: "attic"] ++ not_then, @phone, @two_rooms)
      thursday = in_the_attic(~N[2026-02-05 07:00:00], 2)

      assert yes(server, wish, @loft) ==
               {:no_alarm, [%{tomorrow | each: @weekdays, except: [1]}], [],
                %{thursday | each: @weekdays, except: [1]}}
    end

    test "success: with the name of the room, Orac does it at once", %{server: server} do
      to_eight = [time: ~T[08:00:00], room: "attic"]

      assert {:changed, _eight, _seven, []} =
               wish(server, :change, to_eight, @loft, @two_rooms)

      assert {:cancelled, [_eight], nil, 0} =
               wish(server, :cancel_all, [room: "attic"], @loft, @two_rooms)
    end

    # There can be one in the room of the person.
    test "failure: while nobody knows the voice devices, Orac asks too", %{server: server} do
      assert {:elsewhere, [%{room: "Attic"}], _wish} =
               wish(server, :cancel, [], @loft, devices: :not_known)
    end

    defp in_the_attic(rings, days), do: shown(rings, days, room: "Attic", here?: false)
  end

  # Siri can put a sentence in other words. This house has one voice device, so anybody else needs no yes here.
  describe "an alarm that is there, and words that Siri has brought" do
    @siri Map.put(@phone, :siri?, true)
    @each_at_seven [time: ~T[07:00:00], each: @weekdays]

    for {set, what, words} <- [
          {[time: ~T[07:00:00]], :cancel, []},
          {[time: ~T[07:00:00]], :cancel, [room: "loft"]},
          {[time: ~T[07:00:00]], :cancel, [time: ~T[07:00:00], day: :tomorrow]},
          {[time: ~T[07:00:00]], :cancel_all, []},
          {[time: ~T[07:00:00]], :cancel_all, [room: "loft"]},
          {[time: ~T[07:00:00]], :change, [time: ~T[08:00:00]]},
          {[time: ~T[07:00:00]], :change, [time: ~T[06:00:00], room: "loft"]},
          {@each_at_seven, :cancel, [each: :all]},
          {@each_at_seven, :cancel, [day: :tomorrow]},
          {@each_at_seven, :change, [time: ~T[08:00:00], day: :tomorrow]}
        ] do
      @tag set: set, what: what, words: words
      test "invariant: only a yes takes it away or moves it: #{what} #{inspect(words)} (#{inspect(set)})",
           %{server: server, set: set, what: what, words: words} do
        wish(server, :set, set)
        before = Server.book(server).alarms
        assert {:elsewhere, [%{room: "Loft"}], wish} = wish(server, what, words, @siri)
        assert Server.book(server).alarms == before

        yes(server, wish, @siri, [])
        assert Server.book(server).alarms != before
      end
    end

    test "success: a new one beside it needs no yes", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      assert {:set, %{room: "Loft"}, _} = wish(server, :set, [time: ~T[08:00:00]], @siri)
      assert [_seven, _eight] = Server.book(server).alarms
    end

    test "invariant: so does the next ring after a snooze, also when the words say \"stop\"",
         %{server: server} do
      wish(server, :set, minutes: 1)
      pass(server, 60_000)
      wish(server, :snooze)

      for {what, words} <- [
            cancel: [],
            cancel: [room: "loft"],
            stop: [room: "loft"],
            snooze: [minutes: 60]
          ],
          do: assert({:elsewhere, [%{room: "Loft"}], _wish} = wish(server, what, words, @siri))

      assert {:alarms, [_the_next_ring], []} = wish(server, :list)
    end
  end

  # A timer rings too, and a person can say "Stop the alarm" then.
  describe "when no alarm rings" do
    test "invariant: to stop it takes nothing away, whatever they say of it", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      weekdays = shown(~N[2026-02-04 07:00:00], 1, each: @weekdays)

      for words <- [[], [time: ~T[07:00:00]], [day: :tomorrow], [each: @weekdays], [room: "loft"]],
          do: assert(wish(server, :stop, words) == {:nothing_rings, [weekdays]})

      assert wish(server, :list) == {:alarms, [weekdays], []}
    end

    test "failure: with none in that room, or none at all, there is nothing to stop", %{
      server: server
    } do
      assert wish(server, :stop) == :none
      wish(server, :set, time: ~T[07:00:00])
      assert {:not_there, [%{room: "Loft"}]} = wish(server, :stop, room: "attic")
    end

    test "success: to sleep until ten is a new one like any other", %{server: server} do
      ten = shown(~N[2026-02-04 10:00:00], 1)
      assert wish(server, :set, [time: ~T[10:00:00]] ++ @until_ten) == {:set, ten, []}
    end
  end

  describe "right after a ring" do
    setup %{server: server} do
      wish(server, :set, time: ~T[21:00:00], each: @weekdays)
      pass(server, @an_hour)
      assert_received {:intent, "HassStartTimer", "puck"}
      :ok
    end

    test "success: some more minutes let it ring once more", %{server: server} do
      assert Alarms.rang_here?(@loft, server: server, devices: devices([TestPuck.device()]))
      assert wish(server, :snooze) == {:snoozed, 540, nil, []}
      assert {:alarms, [%{rings: rings, each: []}, _tomorrow], []} = wish(server, :list)
      assert NaiveDateTime.truncate(rings, :second) == ~N[2026-02-03 21:09:00]

      pass(server, 9 * 60_000)
      assert_received {:intent, "HassStartTimer", "puck"}
      assert {:alarms, [_tomorrow], []} = wish(server, :list)
    end

    test "success: a person can say how many minutes, and the last wish counts", %{server: server} do
      wish(server, :snooze)
      assert wish(server, :snooze, minutes: 20) == {:snoozed, 1_200, nil, []}
      assert {:alarms, [%{days: 0}, %{days: 1}], []} = wish(server, :list)
    end

    test "success: from a phone, it is the only one that has just rung", %{server: server} do
      assert wish(server, :snooze, [], @phone) == {:snoozed, 540, "Loft", []}
      refute Alarms.rang_here?(@phone, server: server, devices: devices([TestPuck.device()]))
    end

    # Else they sleep on, and nothing wakes them.
    test "failure: when no voice device is left that can ring there, a person with a phone hears it",
         %{server: server} do
      with_no_loft = %{@phone | rooms: Map.delete(@rooms, "loft")}

      for {person, devices, trouble} <- [
            {@phone, [], :no_device},
            {@phone, [@attic, @cellar], {:none_in, "Loft"}},
            {with_no_loft, [@attic, @cellar], {:cannot, nil}}
          ],
          do: assert(wish(server, :snooze, [], person, devices: devices) == {:error, trouble})

      assert {:alarms, [%{days: 1}], []} = wish(server, :list)
    end

    test "failure: they also hear it when that device does not answer now, or has no sound", %{
      server: server
    } do
      for {states, note} <- [
            {TestPuck.away(), :away},
            {TestPuck.states(volume: 0), :silent},
            {TestPuck.states(ringing: "on", volume: 0), :silent}
          ],
          do:
            assert(
              wish(server, :snooze, [], @phone, states: states) ==
                {:snoozed, 540, "Loft", [note]}
            )
    end

    # Orac cannot stop it from there.
    test "failure: while it still rings, a person elsewhere hears that it needs somebody there",
         %{server: server} do
      rings = [states: TestPuck.states(ringing: "on")]
      assert wish(server, :snooze, [], @page, rings) == {:rings_on, "Loft", 540}
      assert wish(server, :cancel, [], @page, rings) == {:rings_on, "Loft", :not_again}
      assert {:alarms, [%{each: @weekdays}], []} = wish(server, :list)
    end

    # It rings again, so nobody oversleeps by that.
    test "success: also with a voice device in another room, nobody has to say yes to a second ring",
         %{server: server} do
      for _twice <- 1..2,
          do: assert(wish(server, :snooze, [], @phone, @two_rooms) == {:snoozed, 540, "Loft", []})

      assert {:alarms, [%{days: 0}, %{days: 1}], []} = wish(server, :list)
    end

    # Somebody sleeps in the Loft, and counts on the second ring.
    test "success: before one from another room makes the second ring later, Orac asks", %{
      server: server
    } do
      wish(server, :snooze)

      for person <- [@page, @phone, @in_the_attic],
          minutes <- [10, 120, 1_440] do
        assert {:elsewhere, [%{room: "Loft", days: 0, each: []}], %{minutes: ^minutes}} =
                 wish(server, :snooze, [minutes: minutes], person, @two_rooms)
      end

      assert {:alarms, [%{rings: rings}, %{days: 1}], []} = wish(server, :list)
      assert NaiveDateTime.truncate(rings, :second) == ~N[2026-02-03 21:09:00]

      {:elsewhere, [_the_second_ring], later} =
        wish(server, :snooze, [minutes: 120], @page, @two_rooms)

      assert yes(server, later, @page) == {:snoozed, 7_200, "Loft", []}
      assert {:alarms, [%{rings: rings}, %{days: 1}], []} = wish(server, :list)
      assert NaiveDateTime.truncate(rings, :second) == ~N[2026-02-03 23:00:00]
    end

    # Who has just woken up answers no question.
    test "success: nobody has to say yes who is in that room, who names it, or who makes the ring earlier",
         %{server: server} do
      for {minutes, more, person} <- [
            {20, [], @loft},
            {30, [], %{@page | room: "loft"}},
            {40, [], %{@loft | device: "new puck"}},
            {50, [room: "loft"], @page},
            {5, [], @page}
          ] do
        words = [minutes: minutes] ++ more
        assert {:snoozed, seconds, _room, []} = wish(server, :snooze, words, person, @two_rooms)
        assert seconds == minutes * 60
      end

      assert {:alarms, [%{days: 0}, %{days: 1}], []} = wish(server, :list)
    end

    # In the meantime, somebody in the Loft has said when it has to ring.
    test "invariant: a yes to a later ring is not for another one that is set there by then", %{
      server: server
    } do
      wish(server, :snooze)
      {:elsewhere, [_the_first], later} = wish(server, :snooze, [minutes: 120], @page, @two_rooms)
      wish(server, :snooze, minutes: 5)
      assert {:elsewhere, [%{rings: rings}], _later} = yes(server, later, @page)

      assert {:elsewhere, [_the_same], %{minutes: 9}} =
               wish(server, :snooze, [], @page, @two_rooms)

      assert NaiveDateTime.truncate(rings, :second) == ~N[2026-02-03 21:05:00]
      assert {:alarms, [%{rings: ^rings}, %{days: 1}], []} = wish(server, :list)
    end

    test "success: before Orac takes the second ring away from another room, it asks", %{
      server: server
    } do
      wish(server, :snooze)

      assert {:elsewhere, [%{room: "Loft", days: 0, each: []}], wish} =
               wish(server, :cancel, [], @page, @two_rooms)

      assert {:alarms, [%{days: 0}, %{days: 1}], []} = wish(server, :list)
      assert {:cancelled, [%{days: 0}], %{days: 1}, 0} = yes(server, wish, @page)
      assert {:alarms, [%{days: 1}], []} = wish(server, :list)
    end

    # Somebody in the Loft wants to sleep on once more.
    test "invariant: a yes takes no other second ring away than the one that Orac has named", %{
      server: server
    } do
      wish(server, :snooze)
      {:elsewhere, [_the_first], wish} = wish(server, :cancel, [], @page, @two_rooms)
      wish(server, :snooze, minutes: 5)

      assert {:not_there, [%{days: 0}, %{days: 1}]} = yes(server, wish, @page)
      assert {:alarms, [%{days: 0}, %{days: 1}], []} = wish(server, :list)
    end

    # It can still ring when its voice device is back.
    test "invariant: nor an alarm that waits for its voice device since then", %{
      server: server,
      there: there
    } do
      wish(server, :snooze)
      {:elsewhere, [_the_second_ring], wish} = wish(server, :cancel, [], @page, @two_rooms)
      wish(server, :set, minutes: 2)
      Agent.update(there, fn _devices -> [] end)
      capture_log(fn -> pass(server, 2 * 60_000) end)

      assert {:cancelled, [%{rings: rings}], _next, 0} = yes(server, wish, @page)
      assert NaiveDateTime.truncate(rings, :second) == ~N[2026-02-03 21:09:00]

      assert {:alarms, [%{days: 0}, %{days: 1}], [{{:late, _why}, _the_new_one}]} =
               wish(server, :list)
    end

    test "success: with the name of a room, it is the one that has just rung there", %{
      server: server
    } do
      devices = [devices: [TestPuck.device(), @attic]]

      assert wish(server, :snooze, [room: "attic"], @phone, devices) == {:error, :nothing_rang}
      assert {:alarms, [_tomorrow], []} = wish(server, :list)

      assert wish(server, :snooze, [room: "loft"], @phone, devices) == {:snoozed, 540, "Loft", []}
      assert {:alarms, [%{room: "Loft", days: 0}, %{days: 1}], []} = wish(server, :list)
    end

    test "success: when somebody has moved the device since then, it is the room of now", %{
      server: server
    } do
      moved = [%{TestPuck.device() | room: "cellar"}]
      assert Alarms.rang_here?(@page, server: server, devices: devices(moved))
      assert wish(server, :snooze, [], @page, devices: moved) == {:snoozed, 540, "Cellar", []}
      assert [%{room: "cellar"}, _tomorrow] = snoozed_first(Server.book(server).alarms)
    end

    # The one of the next morning stays.
    test "success: to stop it takes only the second ring away, and nothing that repeats", %{
      server: server
    } do
      wish(server, :snooze)
      tomorrow = shown(~N[2026-02-04 21:00:00], 1, each: @weekdays)
      assert wish(server, :cancel) == {:stopped, true, tomorrow}
      assert wish(server, :list) == {:alarms, [tomorrow], []}
      assert wish(server, :cancel) == {:nothing_rings, [tomorrow]}
    end

    test "success: one more of the same day comes with it", %{server: server} do
      wish(server, :set, time: ~T[22:00:00])
      assert wish(server, :stop) == {:stopped, false, shown(~N[2026-02-03 22:00:00], 0)}
    end

    test "success: some more minutes can also come from another wish", %{server: server} do
      home = [server: server, devices: devices([TestPuck.device()])]
      assert Alarms.ring_again(300, @loft, home) == {:snoozed, 300, nil, []}
      assert {:alarms, [%{days: 0}, %{days: 1}], []} = wish(server, :list)
    end

    # "Make it quiet here" is a wish for more sleep right after the ring. Who has said these two is up, and means eg the TV.
    test "success: after a stop and a cancel of all alarms, a person has to say plainly that it rings again",
         %{server: server} do
      wish(server, :stop)
      assert {:cancelled, [_each_weekday], nil, 0} = wish(server, :cancel_all)
      refute left_alone?(server)
      assert wish(server, :snooze, [], @loft, plain?: false) == {:error, :nothing_rang}

      assert wish(server, :snooze) == {:snoozed, 540, nil, []}
      pass(server, 9 * 60_000)
      assert left_alone?(server)
    end

    test "success: so it is when none was set any more, and not before they have said both", %{
      server: server
    } do
      assert {:cancelled, [_each_weekday], nil, 0} = wish(server, :cancel_all)
      assert left_alone?(server)
      wish(server, :stop)
      refute left_alone?(server)
    end

    test "success: so it is when they name their own room", %{server: server} do
      wish(server, :stop)
      assert {:cancelled, [_each_weekday], nil, 0} = wish(server, :cancel_all, room: "loft")
      refute left_alone?(server)
    end

    # Orac asks about that one, and they can say no.
    test "success: so it is when only another room still has one", %{server: server} do
      assert {:cancelled, _each_weekday, nil, 0} =
               wish(server, :cancel, time: ~T[21:00:00], each: :all)

      wish(server, :set, [time: ~T[06:00:00], room: "attic"], @loft, @two_rooms)
      wish(server, :stop, [], @loft, @two_rooms)
      assert left_alone?(server)

      assert {:elsewhere, [%{room: "Attic"}], _wish} =
               wish(server, :cancel_all, [], @loft, @two_rooms)

      refute left_alone?(server)
    end

    test "invariant: while one is left for some days, they do not have to say it plainly", %{
      server: server
    } do
      wish(server, :stop)

      assert {:cancelled, [%{except: [{:each, 5}]}], %{each: [5]}, 0} =
               wish(server, :cancel_all, but: [{{:each, 5}, nil}])

      assert left_alone?(server)
    end

    # Somebody else in the house has said it, or an alarm is still there.
    test "invariant: a cancel for one day, for one time or for another room does not count", %{
      server: server
    } do
      wish(server, :stop)
      wish(server, :set, time: ~T[06:00:00])

      for {words, person} <- [
            {[day: :tomorrow], @loft},
            {[time: ~T[21:00:00]], @loft},
            {[room: "loft"], @page},
            {[], @page},
            {[time: ~T[06:00:00]], @loft},
            {[room: "attic"], @loft}
          ] do
        wish(server, :cancel_all, words, person)
        assert {words, left_alone?(server)} == {words, true}
      end

      assert wish(server, :cancel_all) == :none
      refute left_alone?(server)
    end

    # Then none is left either, but the person has named days.
    test "invariant: a cancel for some days does not count, also when none is left", %{
      server: server
    } do
      wish(server, :stop)
      assert {:cancelled, [_each_weekday], nil, 0} = wish(server, :cancel_all, each: @weekdays)
      wish(server, :set, time: ~T[06:00:00])
      assert {:skipped, [%{days: 1}], [], nil} = wish(server, :cancel_all, day: :tomorrow)
      assert left_alone?(server)
    end

    # Whether the ring counts for words that ask only to be left alone.
    defp left_alone?(server), do: Alarms.rang_here?(@loft, options(server, plain?: false))

    # Orac has no way to stop it, and the alarm of the next days must stay.
    test "failure: from a page or a phone, nobody can stop it, and nothing else goes away", %{
      server: server
    } do
      rings = TestPuck.states(ringing: "on")

      for {person, words} <- [{@page, []}, {@phone, []}, {@page, [room: "loft"]}],
          do:
            assert(
              wish(server, :cancel, words, person, states: rings) == {:rings_on, "Loft", nil}
            )

      assert {:alarms, [%{each: @weekdays, days: 1}], []} = wish(server, :list)
    end

    test "success: a stop takes it away too, and a second one finds nothing", %{server: server} do
      wish(server, :snooze)
      assert wish(server, :stop) == {:stopped, true, nil}
      assert {:nothing_rings, [%{each: @weekdays}]} = wish(server, :stop)
    end

    # In the file, the second ring is still under the old one.
    test "success: it also stops at a new voice device that has come into its place", %{
      server: server
    } do
      wish(server, :snooze)
      {person, home} = at_a_new_device()
      assert wish(server, :stop, [], person, home) == {:stopped, true, nil}
      assert {:alarms, [%{each: @weekdays}], []} = wish(server, :list)
    end

    # By then, the first ring is over. The alarm of the next morning is not what they mean.
    for {word, room} <- [stop: nil, cancel: nil, stop: "loft"] do
      test "success: after a long snooze, #{word} means the second ring, #{room || "here"}", %{
        server: server
      } do
        wish(server, :snooze, minutes: 40)
        pass(server, div(@an_hour, 2))
        assert {:stopped, true, _next} = wish(server, unquote(word), room: unquote(room))
        assert {:alarms, [%{each: @weekdays}], []} = wish(server, :list)
      end
    end

    # In the Cellar, the words can be for a timer, and somebody sleeps on in the Loft.
    test "invariant: in another room, to stop takes the second ring away from nobody", %{
      server: server
    } do
      wish(server, :snooze)

      for person <- [@page, @phone] do
        assert {:nothing_rings, [%{room: "Loft", here?: false, each: [], days: 0}]} =
                 wish(server, :stop, [], person)
      end

      assert {:alarms, [%{days: 0}, %{days: 1}], []} = wish(server, :list)
    end

    test "success: in another room, a person takes it away with the word for that, and hears which one",
         %{server: server} do
      wish(server, :snooze)

      assert {:cancelled, [%{room: "Loft", here?: false, each: [], days: 0}], %{days: 1}, 0} =
               wish(server, :cancel, [], @page)

      assert {:alarms, [%{days: 1}], []} = wish(server, :list)
    end

    test "success: with the name of the room, the second ring goes away too", %{server: server} do
      wish(server, :snooze)
      assert wish(server, :stop, [room: "loft"], @page) == {:stopped, true, nil}
      assert {:alarms, [%{days: 1}], []} = wish(server, :list)
    end

    test "success: a page knows at once that somebody has stopped it", %{server: server} do
      tomorrow = shown(~N[2026-02-04 21:00:00], 1, each: @weekdays, here?: false)
      stopped = TestPuck.states(ringing: "off", rang: "2026-02-03T21:00:09+00:00")
      assert wish(server, :cancel, [], @page, states: stopped) == {:nothing_rings, [tomorrow]}
    end

    # With no switch for a ring, a device does not say that somebody has stopped it there.
    test "failure: when nobody knows whether it still rings, a person elsewhere hears that, and what is set",
         %{server: server} do
      tomorrow = shown(~N[2026-02-04 21:00:00], 1, each: @weekdays, here?: false)

      for {word, then, alarms} <- [
            {:stop, nil, [tomorrow]},
            {:snooze, 540, []},
            {:cancel, :not_again, []},
            {:cancel, nil, [tomorrow]}
          ],
          do:
            assert(
              wish(server, word, [], @page, devices: [no_switch(TestPuck.device())]) ==
                {:perhaps_rings, "Loft", then, alarms}
            )

      # It is the same while the device does not answer.
      assert wish(server, :stop, [], @page, states: TestPuck.away()) ==
               {:perhaps_rings, "Loft", nil, [tomorrow]}
    end

    test "success: after a Stop by voice, Orac knows it also with no such switch", %{
      server: server
    } do
      home = [devices: [no_switch(TestPuck.device())]]
      assert wish(server, :stop, [], @loft, home) == {:stopped, false, nil}
      assert {:nothing_rings, [%{each: @weekdays}]} = wish(server, :stop, [], @page, home)
    end

    @tag there: [TestPuck.device(), @attic]
    test "failure: with two of them, a person elsewhere hears of the one that rings for sure",
         %{server: server} do
      loft = TestPuck.device()
      wish(server, :set, [minutes: 5], @in_the_attic, @two_rooms)
      pass(server, 5 * 60_000)

      for {devices, room} <- [
            {[no_switch(loft), @attic], "Attic"},
            {[loft, no_switch(@attic)], "Loft"}
          ],
          home = [devices: devices, states: TestPuck.states(ringing: "on")],
          do: assert(wish(server, :stop, [], @page, home) == {:rings_on, room, nil})
    end

    defp no_switch(device), do: %{device | ringing: nil}

    # They have an alarm of their own, and it does not ring.
    test "failure: a person in another room hears where it rings", %{server: server} do
      devices = [TestPuck.device(), @attic]
      wish(server, :set, [time: ~T[07:00:00]], @in_the_attic, devices: devices)
      home = [devices: devices, states: TestPuck.states(ringing: "on")]
      assert wish(server, :stop, [], @in_the_attic, home) == {:rings_on, "Loft", nil}

      # The room that they name is another one.
      assert {:nothing_rings, [%{room: "Attic"}]} =
               wish(server, :stop, [room: "attic"], @page, home)
    end

    test "success: a person with an alarm of their own means that one, and with a room the one there",
         %{server: server} do
      devices = [devices: [TestPuck.device(), @attic]]
      in_the_attic = %{@page | room: "attic"}
      wish(server, :set, [time: ~T[07:00:00]], in_the_attic, devices)

      assert {:cancelled, [%{room: "Attic"}], nil, 1} =
               wish(server, :cancel, [], in_the_attic, devices)

      wish(server, :set, [time: ~T[07:00:00]], in_the_attic, devices)

      # They are in the Loft, so they hear when it rings there next.
      assert {:cancelled, [%{room: "Attic"}], %{room: "Loft", here?: true, days: 1}, 0} =
               wish(server, :cancel, [room: "attic"], @loft, devices)
    end

    test "success: with a time, the person means one that is set", %{server: server} do
      assert {:which_days, %{each: @weekdays}} = wish(server, :cancel, time: ~T[21:00:00])
    end

    defp snoozed_first(alarms), do: Enum.sort_by(alarms, &(not &1.snooze?))

    test "failure: after 15 minutes, there is nothing to ring once more", %{server: server} do
      pass(server, 15 * 60_000)
      assert wish(server, :snooze) == {:error, :nothing_rang}
      assert {:which_days, %{days: 1}} = wish(server, :cancel)
    end
  end

  # Else the person sleeps on: one that repeats would only change for the next days, and after one for a single day, none is set.
  describe "a new time right after a ring" do
    # Some seconds ago, it has rung at nine in the evening, on that day alone or each weekday. The ones in `also` were set before that.
    setup %{server: server} = context do
      each = Map.get(context, :each, @weekdays)
      also = Map.get(context, :also, [])
      for words <- [[time: ~T[21:00:00], each: each] | also], do: wish(server, :set, words)
      for time <- [@an_hour, 5_000], do: pass(server, time)
      :ok
    end

    for {said, words} <- [
          {"with nothing more", []},
          {"for today", [day: :today]},
          {"for that day of the week", [day: 2]},
          {"for that date", [day: ~D[2026-02-03]]},
          {"with the old time", [old_time: ~T[21:00:00]]},
          {"with the old time in the wrong half of the day", [old_time: ~T[09:00:00]]},
          {"with the old day", [old_day: :today]}
        ] do
      test "success: #{said}, it is for that evening, and the next days stay", %{server: server} do
        # People wake up in the morning, so Claude can take it for that.
        for time <- [~T[21:30:00], ~T[09:30:00]] do
          words = [time: time] ++ unquote(Macro.escape(words))
          assert wish(server, :change, words) == {:moved, half_past_nine(), weekdays(), nil, []}
          assert wish(server, :list) == {:alarms, [half_past_nine(), weekdays()], []}
          wish(server, :cancel, time: ~T[21:30:00])
        end
      end
    end

    for {said, words, rings, days} <- [
          {"half past nine", [time: ~T[21:30:00]], ~N[2026-02-03 21:30:00], 0},
          {"half past eight, which is over", [time: ~T[20:30:00]], ~N[2026-02-04 20:30:00], 1},
          {"tomorrow", [day: :tomorrow], ~N[2026-02-04 21:00:00], 1},
          {"Saturday", [day: 6], ~N[2026-02-07 21:00:00], 4},
          {"half past nine tomorrow", [time: ~T[21:30:00], day: :tomorrow],
           ~N[2026-02-04 21:30:00], 1},
          {"eight tomorrow", [time: ~T[08:00:00], day: :tomorrow], ~N[2026-02-04 08:00:00], 1}
        ] do
      @tag each: []
      test "success: one for a single day can get #{said}", %{server: server} do
        new = shown(unquote(Macro.escape(rings)), unquote(days))
        assert wish(server, :change, unquote(Macro.escape(words))) == {:set, new, []}
        assert wish(server, :list) == {:alarms, [new], []}
      end
    end

    test "success: half past midnight belongs to that evening", %{server: server} do
      new = shown(~N[2026-02-04 00:30:00], 1)

      assert wish(server, :change, time: ~T[00:30:00]) ==
               {:moved, new, weekdays(), nil, [others: [weekdays()]]}
    end

    @tag each: [], also: [[time: ~T[07:00:00], each: @weekdays]]
    test "success: another one that repeats is not the one that has rung", %{server: server} do
      new = shown(~N[2026-02-04 21:00:00], 1)
      assert {:set, ^new, [others: [%{days: 1}]]} = wish(server, :change, day: :tomorrow)
    end

    test "failure: with an old time at which none has rung and none is set, none is there", %{
      server: server
    } do
      words = [old_time: ~T[22:00:00], time: ~T[21:30:00]]
      assert wish(server, :change, words) == {:not_there, [weekdays()]}
    end

    # "Change my seven pm alarm to eight pm." If the second ring of the morning moved to eight, the person would sleep on.
    @tag each: [], also: [[time: ~T[07:00:00]]]
    test "failure: with a time in the evening, none is there that has rung in the morning", %{
      server: server
    } do
      pass(server, 10 * @an_hour)
      words = [old_time: ~T[19:00:00], time: ~T[20:00:00]]
      assert wish(server, :change, words) == :none

      wish(server, :snooze)
      assert {:not_there, [%{days: 0} = second_ring]} = wish(server, :change, words)
      assert wish(server, :list) == {:alarms, [second_ring], []}

      # They have only said "seven", and Claude has taken it for the evening.
      assert {:changed, %{rings: ~N[2026-02-04 08:00:00]}, ^second_ring, []} =
               wish(server, :change, [either_half?: true] ++ words)
    end

    # Nobody has said the seconds of a second ring.
    @tag each: []
    test "success: after a second ring, the same time tomorrow is a whole minute", %{
      server: server
    } do
      wish(server, :snooze)
      pass(server, 9 * 60_000)

      assert wish(server, :change, day: :tomorrow) ==
               {:set, shown(~N[2026-02-04 21:09:00], 1), []}
    end

    test "success: after a Stop, it is the same", %{server: server} do
      wish(server, :stop)
      new = {:moved, half_past_nine(), weekdays(), nil, []}
      assert wish(server, :change, time: ~T[21:30:00]) == new
    end

    @tag each: []
    test "failure: on that day, a time that is over is over", %{server: server} do
      over = shown(~N[2026-02-03 20:30:00], 0, room: nil)
      words = [time: ~T[20:30:00], day: :today]
      assert wish(server, :change, words) == {:error, {:over, over}}
      assert wish(server, :list) == :none
    end

    # The person can count on that one too.
    @tag also: [[time: ~T[22:00:00]]]
    test "success: another one of that evening stays, and the person hears of it", %{
      server: server
    } do
      ten = shown(~N[2026-02-03 22:00:00], 0)

      assert wish(server, :change, time: ~T[21:30:00]) ==
               {:moved, half_past_nine(), weekdays(), nil, [others: [ten]]}

      assert wish(server, :change, old_time: ~T[22:00:00], time: ~T[23:00:00]) ==
               {:changed, shown(~N[2026-02-03 23:00:00], 0), ten, []}
    end

    # "Snooze", and then "Make it half past nine". Or "No, make it ten".
    test "success: what is set since the ring gets the new time", %{server: server} do
      wish(server, :snooze)
      assert {:changed, new, %{days: 0}, []} = wish(server, :change, time: ~T[09:30:00])
      assert new == half_past_nine()
      ten = shown(~N[2026-02-03 22:00:00], 0)
      assert wish(server, :change, time: ~T[22:00:00]) == {:changed, ten, half_past_nine(), []}
      assert wish(server, :list) == {:alarms, [ten, weekdays()], []}
    end

    # "The nine o'clock alarm" is the one that rings again.
    test "success: with the time of the ring, only a snooze gets the new time", %{server: server} do
      wish(server, :snooze)
      wish(server, :set, time: ~T[22:00:00])
      ten = shown(~N[2026-02-03 22:00:00], 0)
      words = [old_time: ~T[21:00:00], time: ~T[21:30:00]]
      assert {:changed, new, %{days: 0}, []} = wish(server, :change, words)
      assert new == half_past_nine()
      assert wish(server, :list) == {:alarms, [half_past_nine(), ten, weekdays()], []}
    end

    @tag also: [[time: ~T[22:00:00]]]
    test "invariant: with the time of another one, the snooze stays", %{server: server} do
      wish(server, :snooze)
      [ten, eleven] = for hour <- 22..23, do: shown(NaiveDateTime.new!(2026, 2, 3, hour, 0, 0), 0)
      words = [old_time: ~T[22:00:00], time: ~T[23:00:00]]
      assert wish(server, :change, words) == {:changed, eleven, ten, []}
    end

    test "invariant: with a new time for all days, the snooze stays", %{server: server} do
      wish(server, :snooze)
      each = shown(~N[2026-02-03 21:30:00], 0, each: @weekdays)

      assert wish(server, :change, time: ~T[21:30:00], each: :all) ==
               {:changed, each, weekdays(), []}

      assert {:alarms, [%{days: 0, each: []}, ^each], []} = wish(server, :list)
    end

    test "invariant: with no new time, the snooze keeps its own", %{server: server} do
      wish(server, :snooze)
      wish(server, :change, day: :today)
      assert {:alarms, [%{rings: rings}, _each], []} = wish(server, :list)
      assert NaiveDateTime.diff(rings, ~N[2026-02-03 21:09:00], :minute) == 0
    end

    @tag each: []
    test "success: with that time, one that is set since the ring stays", %{server: server} do
      ten = shown(~N[2026-02-03 22:00:00], 0)
      assert wish(server, :set, time: ~T[22:00:00]) == {:set, ten, []}

      assert wish(server, :change, old_time: ~T[21:00:00], time: ~T[21:30:00]) ==
               {:set, half_past_nine(), [others: [ten]]}
    end

    # "Snooze", and then "Move it to tomorrow". With one more for tomorrow, the snooze would still ring.
    @tag each: []
    test "success: what is set since the ring can go to another day", %{server: server} do
      for {what, words, new} <- [
            {:snooze, [], ~N[2026-02-04 21:09:00]},
            {:change, [time: ~T[21:30:00]], ~N[2026-02-04 21:30:00]}
          ] do
        wish(server, what, words)
        new = shown(new, 1)
        assert {:changed, ^new, %{days: 0}, []} = wish(server, :change, day: :tomorrow)
        assert wish(server, :list) == {:alarms, [new], []}
        wish(server, :cancel, day: :tomorrow)
      end
    end

    # The person can still count on it.
    @tag each: []
    test "success: with a new time for another day, it stays, and the person hears of it", %{
      server: server
    } do
      wish(server, :change, time: ~T[21:30:00])
      eight = shown(~N[2026-02-04 08:00:00], 1)

      assert wish(server, :change, time: ~T[08:00:00], day: :tomorrow) ==
               {:moved, eight, half_past_nine(), nil, []}

      assert wish(server, :list) == {:alarms, [half_past_nine(), eight], []}
    end

    test "success: so does a long snooze, when the ring itself is long over", %{server: server} do
      wish(server, :snooze, minutes: 40)
      pass(server, div(@an_hour, 2))
      ten = shown(~N[2026-02-03 22:00:00], 0)
      assert {:changed, ^ten, %{days: 0}, []} = wish(server, :change, time: ~T[22:00:00])
      assert wish(server, :list) == {:alarms, [ten, weekdays()], []}
    end

    test "success: so does one for the next morning", %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      [seven, eight] = for hour <- 7..8, do: shown(NaiveDateTime.new!(2026, 2, 4, hour, 0, 0), 1)
      assert wish(server, :change, time: ~T[08:00:00]) == {:changed, eight, seven, []}
      assert wish(server, :list) == {:alarms, [eight, weekdays()], []}
    end

    test "success: when there are two of these, Orac asks", %{server: server} do
      for time <- [~T[22:00:00], ~T[23:00:00]], do: wish(server, :set, time: time)

      assert {:which, [%{rings: ~N[2026-02-03 22:00:00]}, %{rings: ~N[2026-02-03 23:00:00]}]} =
               wish(server, :change, time: ~T[23:30:00])
    end

    # The person counts on it, and the time that they say is over.
    test "invariant: a snooze stays before a time that is over", %{server: server} do
      wish(server, :snooze)
      assert {:which, [%{days: 0}, %{days: 1}]} = wish(server, :change, time: ~T[20:30:00])
    end

    # On its next days, the one for each weekday rings anyway. So this is no wish for a new one there.
    for {said, words, result} <- [
          {"a time that is over", [time: ~T[20:30:00]], quote(do: {:which_days, weekdays()})},
          {"each Friday", [time: ~T[21:30:00], each: [5]],
           quote do
             {:moved, shown(~N[2026-02-06 21:30:00], 3, each: [5]),
              %{weekdays() | each: [1, 2, 3, 4]}, nil, []}
           end},
          {"the one of this Friday", [time: ~T[21:30:00], old_day: 5],
           quote do
             {:moved, shown(~N[2026-02-06 21:30:00], 3), %{weekdays() | except: [3]}, 3, []}
           end},
          {"Saturday", [day: 6],
           quote(do: {:moved, shown(~N[2026-02-07 21:00:00], 4), weekdays(), nil, []})},
          {"each day from tomorrow on", [time: ~T[21:30:00], each: :all, from: :tomorrow],
           quote do
             {:changed, shown(~N[2026-02-04 21:30:00], 1, each: @weekdays, except: [0]),
              weekdays(), []}
           end},
          {"each day but this one", [time: ~T[21:30:00], each: :all, but: [{:today, nil}]],
           quote do
             {:changed, shown(~N[2026-02-04 21:30:00], 1, each: @weekdays, except: [0]),
              weekdays(), []}
           end}
        ] do
      test "invariant: with #{said}, it is about the one that repeats", %{server: server} do
        assert wish(server, :change, unquote(Macro.escape(words))) == unquote(result)
      end
    end

    @tag each: [], also: [[time: ~T[07:00:00], day: :tomorrow]]
    test "success: with a day, and with a time that is over, it is for one that is still to ring",
         %{server: server} do
      [six, seven, eight] =
        for hour <- 6..8, do: shown(NaiveDateTime.new!(2026, 2, 4, hour, 0, 0), 1)

      assert wish(server, :change, time: ~T[08:00:00], day: :tomorrow) ==
               {:changed, eight, seven, []}

      assert wish(server, :change, time: ~T[06:00:00]) == {:changed, six, eight, []}
    end

    @tag also: [[time: ~T[09:00:00], day: 5]]
    test "success: with an old time that another one has, it is for that one", %{server: server} do
      [nine, ten] = for hour <- 9..10, do: shown(NaiveDateTime.new!(2026, 2, 6, hour, 0, 0), 3)

      assert wish(server, :change, old_time: ~T[09:00:00], time: ~T[10:00:00]) ==
               {:changed, ten, nine, []}
    end

    # It rings once more, so nobody oversleeps by that.
    test "success: from elsewhere, it is the only one that has just rung, and nobody has to say yes",
         %{server: server} do
      for {person, words} <- [{@phone, []}, {@page, []}, {@page, [room: "loft"]}] do
        words = [time: ~T[21:30:00]] ++ words

        assert {:moved, %{rings: ~N[2026-02-03 21:30:00], room: "Loft"}, %{days: 1}, nil, []} =
                 wish(server, :change, words, person, @two_rooms)

        wish(server, :cancel, time: ~T[21:30:00])
      end
    end

    test "success: a person with an alarm of their own means that one", %{server: server} do
      wish(server, :set, [time: ~T[07:00:00]], @in_the_attic, @two_rooms)

      assert {:changed, %{rings: ~N[2026-02-04 08:00:00], room: "Attic"}, _seven, []} =
               wish(server, :change, [time: ~T[08:00:00]], @in_the_attic, @two_rooms)
    end

    test "success: before a snooze in another room gets a new time, Orac asks", %{server: server} do
      wish(server, :snooze)

      assert {:elsewhere, [%{room: "Loft", days: 0}], later} =
               wish(server, :change, [time: ~T[21:30:00]], @phone, @two_rooms)

      # The yes is for the snooze, whatever somebody sets there before it.
      wish(server, :set, time: ~T[23:00:00])

      assert {:changed, %{rings: ~N[2026-02-03 21:30:00]}, _snooze, []} =
               yes(server, later, @phone)

      assert {:alarms, [%{days: 0}, %{days: 0}, %{days: 1}], []} = wish(server, :list)
    end

    test "success: after 15 minutes, it is about the next days again", %{server: server} do
      pass(server, 15 * 60_000)
      assert wish(server, :change, time: ~T[21:30:00]) == {:which_days, weekdays()}
    end

    @tag each: []
    test "failure: after 15 minutes, the one for a single day is gone", %{server: server} do
      pass(server, 15 * 60_000)
      assert wish(server, :change, time: ~T[21:30:00]) == :none
    end

    # Somebody wants to sleep until ten, and Claude calls for a new one. People wake up in the morning, so it can take ten for that.
    for {said, words} <- [
          {"in the evening", [time: ~T[22:00:00]]},
          {"in the morning", [time: ~T[10:00:00]]},
          {"tomorrow morning", [time: ~T[10:00:00], day: :tomorrow]},
          {"tomorrow evening", [time: ~T[22:00:00], day: :tomorrow]},
          {"this morning, which is over", [time: ~T[10:00:00], day: :today]},
          {"in the morning, with the name of the room", [time: ~T[10:00:00], room: "loft"]}
        ] do
      @tag words: words
      test "success: to sleep until ten is for that evening, also with a new one #{said}", %{
        server: server,
        words: words
      } do
        assert wish(server, :set, @until_ten ++ words) == {:set, ten(), []}
        assert wish(server, :list) == {:alarms, [ten(), weekdays()], []}
      end
    end

    test "success: until one is in the night that comes", %{server: server} do
      one = shown(~N[2026-02-04 01:00:00], 1)

      for time <- [~T[13:00:00], ~T[01:00:00]] do
        words = [time: time, until: [~T[01:00:00], ~T[13:00:00]]]
        assert {:set, ^one, _notes} = wish(server, :set, words)
        wish(server, :cancel, time: ~T[01:00:00])
      end
    end

    # Two people can sleep there, and each of these can be for the other one.
    for {said, others} <- [
          {"a snooze", [snooze: []]},
          {"one that somebody has set since the ring", [set: [time: ~T[21:30:00]]]},
          {"one for a later time", [set: [time: ~T[23:00:00]]]},
          {"two of them", [snooze: [], set: [time: ~T[21:30:00]]]}
        ] do
      @tag others: others
      test "invariant: to sleep until ten takes no ring away, and the person hears of it: #{said}",
           %{server: server, others: others} do
        for {what, words} <- others, do: wish(server, what, words)
        {:alarms, before, []} = wish(server, :list)
        words = [time: ~T[10:00:00], day: :tomorrow] ++ @until_ten
        assert wish(server, :set, words) == {:set, ten(), [others: before -- [weekdays()]]}
        assert {:alarms, now, []} = wish(server, :list)
        assert now -- [ten()] == before
      end
    end

    test "success: with a long snooze, it is for the same evening also when the ring is long over",
         %{server: server} do
      wish(server, :snooze, minutes: 120)
      pass(server, div(@an_hour, 2))
      words = [time: ~T[10:00:00]] ++ @until_ten
      assert {:set, new, [others: [%{days: 0}]]} = wish(server, :set, words)
      assert new == ten()
    end

    for {said, words, rings, days} <- [
          {"on Friday", [time: ~T[10:00:00], day: 5] ++ @until_ten, ~N[2026-02-06 10:00:00], 3},
          {"until eight, which is over that evening",
           [time: ~T[08:00:00], until: [~T[08:00:00], ~T[20:00:00]]], ~N[2026-02-04 08:00:00], 1},
          {"until ten in the morning", [time: ~T[10:00:00], until: [~T[10:00:00]]],
           ~N[2026-02-04 10:00:00], 1}
        ] do
      @tag words: words, new: {rings, days}
      test "invariant: to sleep until a time of another day is a new one for that day: #{said}",
           %{server: server, words: words, new: {rings, days}} do
        assert {:set, new, _notes} = wish(server, :set, words)
        assert new == shown(rings, days)
      end
    end

    test "invariant: in another room, a wish to sleep until ten is about no ring", %{
      server: server
    } do
      words = [time: ~T[10:00:00]] ++ @until_ten

      assert {:set, %{rings: ~N[2026-02-04 10:00:00], room: "Attic"}, []} =
               wish(server, :set, words, @in_the_attic, @two_rooms)
    end

    # "Make it half past nine", and then "Cancel it".
    test "success: with no more words, a cancel takes the new one away", %{server: server} do
      wish(server, :change, time: ~T[21:30:00])
      assert wish(server, :cancel) == {:cancelled, [half_past_nine()], weekdays(), 0}
      assert wish(server, :list) == {:alarms, [weekdays()], []}
    end

    test "failure: with two new ones, Orac asks which one has to go", %{server: server} do
      for time <- [~T[22:00:00], ~T[23:00:00]], do: wish(server, :set, time: time)

      assert {:which, [%{rings: ~N[2026-02-03 22:00:00]}, %{rings: ~N[2026-02-03 23:00:00]}]} =
               wish(server, :cancel)
    end

    test "success: from elsewhere, somebody has to say yes before the new one goes", %{
      server: server
    } do
      wish(server, :change, time: ~T[21:30:00])

      assert {:elsewhere, [%{rings: ~N[2026-02-03 21:30:00]}], cancel} =
               wish(server, :cancel, [], @phone, @two_rooms)

      assert {:cancelled, [%{rings: ~N[2026-02-03 21:30:00]}], _next, _elsewhere} =
               yes(server, cancel, @phone)

      assert wish(server, :list) == {:alarms, [weekdays()], []}
    end

    # The person can still count on it.
    @tag also: [[time: ~T[22:00:00]]]
    test "invariant: a cancel takes none away that was set before the ring", %{server: server} do
      ten = shown(~N[2026-02-03 22:00:00], 0)
      assert wish(server, :cancel) == {:stopped, false, ten}
      assert wish(server, :list) == {:alarms, [ten, weekdays()], []}
    end

    defp half_past_nine, do: shown(~N[2026-02-03 21:30:00], 0)
    defp ten, do: shown(~N[2026-02-03 22:00:00], 0)
    defp weekdays, do: shown(~N[2026-02-04 21:00:00], 1, each: @weekdays)
  end

  describe "right after a ring in two rooms" do
    @describetag there: [TestPuck.device(), @attic]
    @not_plain [{:plain?, false} | @two_rooms]

    setup %{server: server} do
      for room <- ["loft", "attic"],
          do: wish(server, :set, [time: ~T[21:00:00], room: room], @phone, @two_rooms)

      pass(server, @an_hour)
      for puck <- ["puck", "attic puck"], do: assert_received({:intent, "HassStartTimer", ^puck})
      :ok
    end

    test "success: a person with a phone says which one", %{server: server} do
      assert wish(server, :snooze, [], @phone, @two_rooms) == {:which_room, ["Attic", "Loft"]}

      assert wish(server, :snooze, [room: "attic"], @phone, @two_rooms) ==
               {:snoozed, 540, "Attic", []}
    end

    # Else the other person oversleeps.
    test "invariant: some more minutes in one room take none away from the other one", %{
      server: server
    } do
      snooze_in_both(server)
      pass(server, 9 * 60_000)
      for puck <- ["puck", "attic puck"], do: assert_received({:intent, "HassStartTimer", ^puck})
    end

    test "invariant: to stop it in one room leaves the second ring of the other one", %{
      server: server
    } do
      snooze_in_both(server)
      assert wish(server, :stop, [], @loft, @two_rooms) == {:stopped, true, nil}

      pass(server, 9 * 60_000)
      assert_received {:intent, "HassStartTimer", "attic puck"}
      refute_received {:intent, "HassStartTimer", _the_one_in_the_loft}
    end

    # Else "Make it quiet here" is no wish for more sleep in the other room.
    test "invariant: who takes all alarms away in one room changes nothing for the ring in the other one",
         %{server: server} do
      for person <- [@loft, @in_the_attic], do: wish(server, :stop, [], person, @two_rooms)
      wish(server, :cancel_all, [], @loft, @two_rooms)

      assert wish(server, :snooze, [], @in_the_attic, @not_plain) == {:snoozed, 540, nil, []}
    end

    # "Leave me alone" is then no wish for more sleep in the other room either.
    test "invariant: who stops it and takes all alarms away lets none ring again in the other room",
         %{server: server} do
      had_enough(server)
      assert wish(server, :snooze, [], @loft, @not_plain) == {:error, :nothing_rang}
    end

    test "success: they can still name the other room", %{server: server} do
      had_enough(server)

      assert wish(server, :snooze, [room: "attic"], @loft, @not_plain) ==
               {:snoozed, 540, "Attic", []}
    end

    test "success: who has not stopped it themselves means the one that is left", %{
      server: server
    } do
      had_enough(server)
      assert wish(server, :snooze, [], @phone, @not_plain) == {:snoozed, 540, "Attic", []}
    end

    defp had_enough(server) do
      wish(server, :stop, [], @loft, @two_rooms)
      wish(server, :cancel_all, [], @loft, @two_rooms)
    end

    defp snooze_in_both(server) do
      for person <- [@loft, @in_the_attic],
          do: assert(wish(server, :snooze, [], person, @two_rooms) == {:snoozed, 540, nil, []})
    end
  end

  describe "one that still waits for its voice device" do
    @describetag there: []

    setup %{server: server} do
      wish(server, :set, time: ~T[21:00:00], each: @weekdays)
      capture_log(fn -> pass(server, @an_hour) end)
      :ok
    end

    test "failure: the list has it, and says why it has not rung yet", %{server: server} do
      assert wish(server, :list, [], @loft, states: TestPuck.away()) ==
               {:alarms, [late(), tomorrow()], [{{:late, :away}, late()}]}
    end

    # Home Assistant can refuse it, eg because the device takes no timer any more. Then a person can hear this from that same device.
    test "failure: of a device that answers, the list does not say that it does not", %{
      server: server
    } do
      assert wish(server, :list) ==
               {:alarms, [late(), tomorrow()], [{{:late, :cannot}, late()}]}
    end

    test "success: a person can take it away, and the ones of the next days stay", %{
      server: server
    } do
      assert wish(server, :cancel) == {:cancelled, [late()], tomorrow(), 0}
      assert wish(server, :list) == {:alarms, [tomorrow()], []}
    end

    test "success: at its device, a stop takes it away too", %{server: server} do
      assert wish(server, :stop) == {:cancelled, [late()], tomorrow(), 0}
    end

    test "success: so it does at a new voice device in its place, and then nothing rings there",
         %{server: server, there: there} do
      {person, [devices: devices] = home} = at_a_new_device()
      assert wish(server, :stop, [], person, home) == {:cancelled, [late()], tomorrow(), 0}
      Agent.update(there, fn _none -> devices end)
      pass(server, 60_000)
      refute_received {:intent, "HassStartTimer", _device}
    end

    test "invariant: in another room, to stop takes it away from nobody", %{server: server} do
      assert {:nothing_rings, [%{days: 0, here?: false}, %{days: 1}]} =
               wish(server, :stop, [], @page)

      assert {:alarms, [_late, _tomorrow], [{{:late, _why}, _late_too}]} = wish(server, :list)
    end

    test "success: with its time, it can be this one or the one that repeats", %{server: server} do
      assert wish(server, :cancel, time: ~T[21:00:00]) == {:which, [late(), tomorrow()]}

      assert wish(server, :cancel, time: ~T[21:00:00], day: :today) ==
               {:cancelled, [late()], tomorrow(), 0}
    end

    test "success: it can get a new time, and does not ring for the old one", %{server: server} do
      assert {:changed, %{rings: ~N[2026-02-03 22:00:00]}, before, []} =
               wish(server, :change, day: :today, time: ~T[22:00:00])

      assert before == late()

      assert {:alarms, [%{rings: ~N[2026-02-03 22:00:00]}, _tomorrow], []} = wish(server, :list)
    end

    # It can still ring when its device is back, and nobody has said that it must not.
    test "invariant: a change that names other days leaves it waiting", %{server: server} do
      wish(server, :cancel, each: @weekdays)
      late = late()

      assert {:moved, %{each: [6, 7]}, ^late, nil, []} =
               wish(server, :change, time: ~T[09:00:00], each: [6, 7])

      assert {:alarms, [^late, %{each: [6, 7]}], [{{:late, _why}, ^late}]} = wish(server, :list)
    end

    # The new one only rings tomorrow. So without the other one, nobody would wake up now.
    test "invariant: a new one for the same time does not take its place", %{server: server} do
      each_day = Enum.to_list(1..7)
      assert {:set, %{days: 1}, _notes} = wish(server, :set, time: ~T[21:00:00], each: each_day)

      assert {:alarms, [%{days: 0, each: []}, %{days: 1, each: ^each_day}],
              [{{:late, _why}, _the_first}]} = wish(server, :list)
    end

    test "success: the next one is another one, as long as one is there", %{server: server} do
      wish(server, :set, time: ~T[20:30:00], day: 6)

      assert {:cancelled, [%{days: 4}], next, 0} = wish(server, :cancel, time: ~T[20:30:00])
      assert next == tomorrow()

      assert {:cancelled, [_each_weekday], next, 0} = wish(server, :cancel, each: @weekdays)
      assert next == late()
    end

    test "success: it is no one that has rung, so there is nothing to ring once more", %{
      server: server
    } do
      assert wish(server, :snooze) == {:error, :nothing_rang}
    end

    defp late, do: shown(~N[2026-02-03 21:00:00], 0)
    defp tomorrow, do: shown(~N[2026-02-04 21:00:00], 1, each: @weekdays)
  end

  # For people, midnight is the end of a day, and the clock shows the next date then (`Orac.Alarms.Day`).
  describe "one at midnight" do
    test "success: it rings in the night after the day that the person names", %{
      server: server
    } do
      for {words, rings, days} <- [
            {[], ~N[2026-02-04 00:00:00], 0},
            {[day: :tomorrow], ~N[2026-02-05 00:00:00], 1},
            {[day: 5], ~N[2026-02-07 00:00:00], 3},
            {[each: [6]], ~N[2026-02-08 00:00:00], 4}
          ] do
        new = shown(rings, days, Keyword.take(words, [:each]))
        assert {words, midnight(server, words)} == {words, {:set, new, []}}
      end

      %{alarms: alarms, moment: moment} = Server.book(server)
      nexts = for alarm <- alarms, do: Alarm.next(alarm, moment)

      assert Enum.sort(nexts, DateTime) == [
               ~U[2026-02-04 00:00:00Z],
               ~U[2026-02-05 00:00:00Z],
               ~U[2026-02-07 00:00:00Z],
               ~U[2026-02-08 00:00:00Z]
             ]
    end

    test "success: \"No alarm tomorrow\" leaves the one of tonight, and \"No alarm tonight\" does not",
         %{server: server} do
      midnight(server, day: :today)
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      tonight = shown(~N[2026-02-04 00:00:00], 0)

      assert {:skipped, [%{rings: ~N[2026-02-04 07:00:00]}], [], ^tonight} =
               wish(server, :cancel_all, day: :tomorrow)

      assert {:skipped, [^tonight], [], %{days: 2}} = wish(server, :cancel_all, day: :today)
    end

    test "success: one of each week keeps its day when it goes there from the evening, and back",
         %{server: server} do
      wish(server, :set, time: ~T[23:00:00], each: [5])
      at_midnight = shown(~N[2026-02-07 00:00:00], 3, each: [5])

      assert {:changed, ^at_midnight, _at_eleven, []} =
               wish(server, :change, time: ~T[00:00:00], each: :all)

      assert {:changed, %{rings: ~N[2026-02-06 23:00:00], days: 3}, ^at_midnight, []} =
               wish(server, :change, time: ~T[23:00:00], each: :all)
    end

    test "success: a single day of it, and another alarm on a single day, stay on that day", %{
      server: server
    } do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)

      assert {:moved, %{rings: ~N[2026-02-05 00:00:00], days: 1}, %{except: [1]}, 1, []} =
               wish(server, :change, time: ~T[00:00:00], day: :tomorrow)

      wish(server, :cancel_all)
      midnight(server, each: @each_day)

      assert {:moved, %{rings: ~N[2026-02-04 07:00:00], days: 1}, %{except: [1]}, 1, []} =
               wish(server, :change, time: ~T[07:00:00], day: :tomorrow)
    end

    # Its day is over then, and the night goes on. Else Orac would change the one for six.
    test "success: right after its ring, a new time is for the morning that comes", %{
      server: server
    } do
      midnight(server, [])
      wish(server, :set, time: ~T[06:00:00])
      for time <- [4 * @an_hour, 5_000], do: pass(server, time)
      [six, seven] = for hour <- [6, 7], do: shown(at(hour), 0, early?: true)
      assert wish(server, :change, time: ~T[07:00:00]) == {:set, seven, [others: [six]]}
    end

    defp midnight(server, words), do: wish(server, :set, [time: ~T[00:00:00]] ++ words)
    defp at(hour), do: NaiveDateTime.new!(~D[2026-02-04], Time.new!(hour, 0, 0))
  end

  # Nobody can be sure then which day is "tomorrow". Orac takes the morning that comes, and never one that the person did not name.
  describe "after midnight" do
    setup %{server: server} do
      pass(server, div(9 * @an_hour, 2))
      :ok
    end

    test "success: tomorrow is only the morning that comes", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], each: @weekdays)
      this_morning = shown(~N[2026-02-04 07:00:00], 0, each: @weekdays, early?: true)
      thursday = shown(~N[2026-02-05 07:00:00], 1, each: @weekdays, early?: true, except: [0])

      assert wish(server, :cancel, day: :tomorrow) == {:skipped, [this_morning], [], thursday}
      assert {:no_alarm, [%{days: 0}], [], ^thursday} = wish(server, :cancel, day: :tomorrow)
      assert [%{except: [~D[2026-02-04]]}] = Server.book(server).alarms
    end

    # Somebody can still be awake then. So they hear which day it is.
    test "success: at half past four, tomorrow is the next day, and it has its name until seven",
         %{
           server: server
         } do
      pass(server, 4 * @an_hour)
      new = {:set, shown(~N[2026-02-05 09:00:00], 1, early?: true), []}
      assert wish(server, :set, time: ~T[09:00:00], day: :tomorrow) == new

      pass(server, div(5 * @an_hour, 2))
      assert wish(server, :list) == {:alarms, [shown(~N[2026-02-05 09:00:00], 1)], []}
    end

    test "invariant: with none then, the one of the day after it stays", %{server: server} do
      wish(server, :set, time: ~T[07:00:00], day: 4)
      thursday = shown(~N[2026-02-05 07:00:00], 1, early?: true)

      assert wish(server, :cancel, day: :tomorrow) ==
               {:no_alarm, [shown(~N[2026-02-04 09:00:00], 0, room: nil, early?: true)], [],
                thursday}

      assert wish(server, :list) == {:alarms, [thursday], []}
    end
  end

  test "failure: when something hangs, nobody knows whether an alarm is set" do
    assert Alarms.no_answer(%{do: :list}) == {:error, :no_answer}
    assert Alarms.no_answer(%{do: :snooze}) == {:error, :perhaps_not_set}
    assert Alarms.no_answer(%{do: :cancel}) == {:error, :perhaps_not_changed}
  end

  test "invariant: a trouble is about a ring too, but a question is not, and neither is a time with no ring" do
    alarms = [:some_alarm]

    about_one = [
      {:snoozed, 600, nil, []},
      {:stopped, true, nil},
      {:rings_on, "Loft", nil},
      {:perhaps_rings, "Loft", nil, alarms},
      {:error, :perhaps_not_set},
      {:error, :perhaps_not_changed}
    ]

    about_none = [
      :none,
      {:nothing_rings, alarms},
      {:not_there, alarms},
      {:error, :nothing_rang},
      {:which_room, ["Loft", "Kitchen"]},
      {:elsewhere, alarms, :the_wish}
    ]

    assert Enum.filter(about_one ++ about_none, &Alarms.about_a_ring?/1) == about_one
  end

  # It was for seven in the morning, and now it is nine.
  describe "one that never rang" do
    @describetag :capture_log

    setup %{server: server} do
      wish(server, :set, time: ~T[07:00:00])
      TestPuck.sleep_until_nine(server)
    end

    test "success: somebody at its voice device or in its room hears of it, and only once", %{
      server: server
    } do
      assert missed(server, @phone) == []
      assert missed(server, @loft) == [{shown(~N[2026-02-04 07:00:00], 0), :off}]
      assert missed(server, @loft) == []
    end

    test "success: so does somebody at another device in that room", %{server: server} do
      another = TestPuck.device(%{device: "another puck"})
      home = [devices: [TestPuck.device(), another]]
      seven = shown(~N[2026-02-04 07:00:00], 0)
      assert missed(server, %{@loft | device: "another puck"}, home) == [{seven, :off}]
    end

    # Its own person cannot hear of it there.
    test "success: while its device is away, it is for anybody, with the name of its room", %{
      server: server
    } do
      away = [states: TestPuck.away()]
      seven = shown(~N[2026-02-04 07:00:00], 0, here?: false)
      assert missed(server, @phone, away) == [{seven, :off}]
      assert missed(server, @loft, away) == []
    end

    test "success: so it is when Home Assistant has none for it any more", %{server: server} do
      assert [{%{room: "Loft"}, :off}] = missed(server, @phone, devices: [@attic, @cellar])
    end

    test "invariant: while its time is still to come, nobody hears that", %{server: server} do
      TestClock.sleep(:alarms, -3 * @an_hour)
      assert missed(server, @loft) == []
    end

    test "failure: while nobody knows which devices there are, it waits", %{server: server} do
      assert missed(server, @phone, devices: :not_known) == []
      assert [{_seven, :off}] = missed(server, @loft)
    end
  end

  test "success: when each alarm has rung, nobody has to say who hears something", %{
    server: server
  } do
    wish(server, :set, time: ~T[07:00:00])
    pass(server, 12 * @an_hour)
    assert Alarms.missed(fn -> flunk("nobody") end, options(server, [])) == []
  end

  defp missed(server, person, home \\ []),
    do: Alarms.missed(fn -> person end, options(server, home))

  defp wish(server, what, words \\ [], person \\ @loft, home \\ []) do
    nothing = %{
      time: nil,
      old_time: nil,
      day: nil,
      old_day: nil,
      each: [],
      from: nil,
      but: [],
      only: nil,
      minutes: nil,
      room: nil,
      either_half?: false,
      until: [],
      times: [],
      these: nil
    }

    wish = nothing |> Map.merge(Map.new(words)) |> Map.put(:do, what)
    Alarms.carry_out(wish, person, options(server, home))
  end

  # Somebody has put a new one into the Loft, and speaks to it.
  defp at_a_new_device,
    do: {%{@loft | device: "new puck"}, [devices: [TestPuck.device(%{device: "new puck"})]]}

  # The answer to the question about another room.
  defp yes(server, wish, person, home \\ @two_rooms),
    do: Alarms.carry_out(wish, person, options(server, home))

  defp options(server, home) do
    states = home |> Keyword.get(:states, TestPuck.states()) |> states()
    devices = Keyword.get(home, :devices, [TestPuck.device()])

    [
      server: server,
      devices: devices(devices),
      ask: fn "get_states", %{} -> states end,
      zone: fn -> home[:zone] end,
      clock?: Keyword.get(home, :clock?, true),
      plain?: Keyword.get(home, :plain?, true)
    ]
  end

  defp states(:not_known), do: {:error, :down}
  defp states(states), do: {:ok, states}

  defp devices(:not_known), do: fn -> {:error, :not_known} end
  defp devices(devices), do: fn -> {:ok, devices} end

  defp shown(rings, days, more \\ []) do
    Map.merge(
      %{
        rings: rings,
        days: days,
        early?: false,
        each: [],
        except: [],
        room: "Loft",
        here?: true
      },
      Map.new(more)
    )
  end

  defp pass(server, time), do: TestPuck.pass_for_alarms(server, time)

  # What the clock of the house shows each time that the voice device rings, in so many hours from now.
  defp rings(server, hours) do
    for _hour <- 1..hours, reduce: [] do
      rings ->
        pass(server, @an_hour)

        receive do
          {:intent, "HassStartTimer", "puck"} -> rings ++ [clock_shows(server)]
        after
          0 -> rings
        end
    end
  end

  defp clock_shows(server) do
    %{now: now, at: at} = Server.book(server)
    now |> at.() |> NaiveDateTime.truncate(:second)
  end
end
