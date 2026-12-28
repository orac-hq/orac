defmodule Orac.Alarms.ServerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Orac.HouseCase, only: [log_from: 2]

  alias Orac.Alarms.{Alarm, Ring, Server}
  alias Orac.{TestClock, TestFolder, TestPuck}

  @moduletag :tmp_dir

  # A Tuesday.
  @evening ~U[2026-02-03 20:00:00Z]
  @a_minute 60_000
  @an_hour 60 * @a_minute
  @until_seven 11 * @an_hour
  @weekdays [1, 2, 3, 4, 5]
  @seven {:once, ~N[2026-02-04 07:00:00]}

  setup %{tmp_dir: folder} do
    home = start_supervised!({Agent, fn -> {:ok, TestPuck.states()} end})
    %{kept: Path.join(folder, "alarms.json"), home: home}
  end

  describe "at its time" do
    test "success: Home Assistant starts a timer of one second on the device, and the alarm is over",
         context do
      server = start(context)
      set(server, @seven)

      pass(server, @until_seven - 1)
      refute_received {:intent, _name, _fields, _device}
      pass(server, 1)
      assert_received {:intent, "HassStartTimer", %{name: "Alarm", seconds: 1}, "puck"}
      assert Server.book(server).alarms == []
    end

    test "success: one for each weekday rings on each of them", context do
      server = start(context)
      set(server, {:each, @weekdays, ~T[07:00:00]})

      assert rings(server, 7) == [
               ~U[2026-02-04 07:00:00Z],
               ~U[2026-02-05 07:00:00Z],
               ~U[2026-02-06 07:00:00Z],
               ~U[2026-02-09 07:00:00Z],
               ~U[2026-02-10 07:00:00Z]
             ]

      assert [_the_same_one] = Server.book(server).alarms
    end

    test "invariant: it is the same time of the clock after the clocks change", context do
      server = start(context, [start: ~U[2026-03-27 20:00:00Z]] ++ TestPuck.summer_time())
      set(server, {:each, [6, 7], ~T[07:00:00]})
      assert rings(server, 2) == [~U[2026-03-28 07:00:00Z], ~U[2026-03-29 06:00:00Z]]
    end

    test "success: two of one device at the same time ring once", context do
      server = start(context)
      set(server, @seven)
      set(server, {:each, @weekdays, ~T[07:00:00]})
      pass(server, @until_seven)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
      refute_received {:intent, _name, _fields, _device}
    end

    # The timers of a computer stand still then.
    test "success: when the computer slept, it rings within a minute", context do
      server = start(context)
      set(server, @seven)
      pass(server, @an_hour)
      TestClock.sleep(:alarms, 10 * @an_hour + 5 * @a_minute)
      pass(server, @a_minute)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
    end

    test "failure: when its time was over before it began, the log says that it does not ring",
         context do
      server = start(context)
      set(server, {:once, ~N[2026-02-03 19:30:00]})
      log = TestPuck.log_of([server], fn -> pass(server, @a_minute) end)
      assert log =~ "the time of an alarm is over now. So it does not ring"
      refute_received {:intent, _name, _fields, _device}
      assert Server.book(server).alarms == []
    end
  end

  describe "when the device does not ring at once" do
    test "failure: one that is away rings when it is back", context do
      server = start(context)
      set(server, @seven)
      says(context, TestPuck.away())

      log = TestPuck.log_of([server], fn -> pass(server, @until_seven + 20 * @a_minute) end)
      refute_received {:intent, _name, _fields, _device}
      assert [_one, _after_it] = String.split(log, "An alarm cannot ring yet")

      says(context, TestPuck.states(here: "2026-02-04T07:20:00+00:00"))
      pass(server, 10_000)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
    end

    # Eg when it starts again in that minute.
    test "failure: while Home Assistant itself is away, the alarm waits, and it rings when that is back",
         context do
      server = start(context)
      set(server, @seven)
      is_away(context)

      log = TestPuck.log_of([server], fn -> pass(server, @until_seven + @a_minute) end)
      refute_received {:intent, _name, _fields, _device}
      assert [_one, _after_it] = String.split(log, "An alarm cannot ring yet")

      says(context, TestPuck.states(here: "2026-02-04T07:01:00+00:00"))
      pass(server, 10_000)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
    end

    # The process that says it can have started again, or it waits for a disk that hangs.
    test "failure: while nobody says which devices there are, it rings on the one that was there",
         context do
      says = start_supervised!({Agent, fn -> {:ok, [TestPuck.device()]} end}, id: :devices)
      server = start(context, devices: fn -> Agent.get(says, & &1) end)
      set(server, @seven)
      pass(server, @an_hour)
      Agent.update(says, fn _devices -> {:error, :not_known} end)
      pass(server, @until_seven - @an_hour)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
    end

    test "failure: after an hour it is too late, and the log says so", context do
      server = start(context)
      set(server, @seven)
      says(context, TestPuck.away())

      log = TestPuck.log_of([server], fn -> pass(server, @until_seven + @an_hour) end)
      assert log =~ "An alarm did not ring for an hour, and now it is too late"

      says(context, TestPuck.states())
      pass(server, @an_hour)
      refute_received {:intent, _name, _fields, _device}
    end

    for {what, does} <- [
          refuses: quote(do: {:error, "failed_to_handle"}),
          crashes: quote(do: raise("Home Assistant is gone")),
          hangs: quote(do: Process.exit(self(), :kill))
        ] do
      test "failure: when Home Assistant #{what}, Orac tries it again", context do
        does = fn -> unquote(does) end
        answers = start_supervised!({Agent, fn -> [does, fn -> {:ok, %{}} end] end}, id: :answers)
        next = fn -> Agent.get_and_update(answers, fn [next | others] -> {next, others} end) end
        server = start(context, answer: fn -> next.().() end)
        set(server, @seven)

        capture_log(fn -> pass(server, @until_seven) end)
        assert_received {:intent, "HassStartTimer", _fields, "puck"}
        pass(server, 10_000)
        assert_received {:intent, "HassStartTimer", _fields, "puck"}
        assert to_the_second(Server.book(server).rings["puck"].rang) == ~U[2026-02-04 07:00:10Z]
      end
    end

    # No answer has to come here within that millisecond.
    test "failure: when Home Assistant never answers, Orac does not wait for it", context do
      server = start(context, states: fn -> Process.sleep(:infinity) end, patience: 1)
      set(server, @seven)
      log = TestPuck.log_of([server], fn -> pass(server, @until_seven) end)
      assert log =~ "An alarm cannot ring yet"
      refute_received {:intent, _name, _fields, _device}
    end

    test "failure: when Home Assistant answers too late, the alarm does not ring twice",
         context do
      server = start(context, answer: &gets_none/0)
      set(server, @seven)
      log = TestPuck.log_of([server], fn -> pass(server, @until_seven) end)
      assert log =~ "An alarm cannot ring yet"
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
      assert Server.book(server).rings["puck"].rang == nil

      says(context, TestPuck.states(ringing: "on", rang: "2026-02-04T07:00:01+00:00"))
      pass(server, 10_000)
      assert to_the_second(Server.book(server).rings["puck"].rang) == ~U[2026-02-04 07:00:10Z]
      says(context, TestPuck.states(rang: "2026-02-04T07:00:20+00:00"))
      pass(server, @an_hour)
      refute_received {:intent, _name, _fields, _device}
    end

    # The one of eight can ring until nine, and the one of half past seven only until half past eight.
    test "failure: of two that wait for their device, the later one counts", context do
      server = start(context)
      set(server, {:once, ~N[2026-02-04 08:00:00]})
      set(server, {:once, ~N[2026-02-04 07:30:00]})
      says(context, TestPuck.away())

      capture_log(fn ->
        server = start_again(context, ~U[2026-02-04 08:20:00Z])
        pass(server, 20 * @a_minute)
        refute_received {:intent, _name, _fields, _device}
        says(context, TestPuck.states(here: "2026-02-04T08:40:00+00:00"))
        pass(server, 10_000)
        assert_received {:intent, "HassStartTimer", _fields, "puck"}
      end)
    end

    test "success: a person can take away one that still waits for its device", context do
      server = start(context)
      set(server, {:each, @weekdays, ~T[07:00:00]})
      says(context, TestPuck.away())
      capture_log(fn -> pass(server, @until_seven) end)

      %{alarms: [of_each_day], rings: %{"puck" => ring}} = Server.book(server)
      assert Server.change(server, [Ring.as_alarm(ring)], []) == :ok
      assert %{alarms: [^of_each_day], rings: rings} = Server.book(server)
      assert rings == %{}

      says(context, TestPuck.states())
      pass(server, @an_hour)
      refute_received {:intent, _name, _fields, _device}
    end

    # The broken one is still in the list of Home Assistant.
    test "failure: while a device is away, another one in the same room rings", context do
      new = TestPuck.device(%{device: "new puck"})
      old = TestPuck.device(%{satellite: "assist_satellite.old"})
      server = start(context, devices: fn -> {:ok, [old, new]} end)
      set(server, @seven)
      pass(server, @until_seven)
      assert_received {:intent, "HassStartTimer", _fields, "new puck"}
      assert %{"new puck" => %{device: "new puck"}} = Server.book(server).rings
    end

    # Somebody has put other software on it, for example.
    test "failure: when Home Assistant refuses it for one device, another one in the room rings at once",
         context do
      server = start_two(context, %{"puck" => &refuses/0})
      set(server, @seven)
      pass(server, @until_seven)
      assert rung() == ["puck", "second puck"]
      assert %{"second puck" => %{room: "loft"}} = Server.book(server).rings

      pass(server, @an_hour)
      assert rung() == []
    end

    # It can have the timer all the same. Then two would ring.
    test "failure: when Home Assistant does not say whether one device rings, no other one does",
         context do
      server = start_two(context, %{"puck" => &gets_none/0})
      set(server, @seven)
      capture_log(fn -> pass(server, @until_seven) end)
      assert rung() == ["puck"]
      assert %{"puck" => %{rang: nil}} = Server.book(server).rings
    end

    test "failure: when the other one refuses it too, the own one rings as soon as it is back",
         context do
      server = start_two(context, %{"second puck" => &refuses/0})
      set(server, @seven)
      says(context, second_there() ++ TestPuck.away())

      log = TestPuck.log_of([server], fn -> pass(server, @until_seven) end)
      assert rung() == ["second puck"]
      assert %{"puck" => %{device: "puck", rang: nil}} = Server.book(server).rings
      assert log =~ ~s(Home Assistant did not start its timer: "failed_to_handle")

      says(context, second_there() ++ TestPuck.states(here: "2026-02-04T07:00:05+00:00"))
      pass(server, 10_000)
      assert rung() == ["puck"]
    end

    # `answers` has a function for each device that does not simply ring.
    defp start_two(context, answers) do
      test = self()
      second = TestPuck.device(%{device: "second puck", satellite: "assist_satellite.second"})
      says(context, second_there() ++ TestPuck.states())

      intent = fn "HassStartTimer", _fields, device ->
        send(test, {:rung, device})
        Map.get(answers, device, fn -> {:ok, %{}} end).()
      end

      devices = fn -> {:ok, [TestPuck.device(), second]} end
      start(context, devices: devices, intent: intent)
    end

    defp refuses, do: {:error, "failed_to_handle"}

    defp second_there, do: [%{"entity_id" => "assist_satellite.second", "state" => "idle"}]

    # The devices that Home Assistant had to let ring, one after the other.
    defp rung do
      receive do
        {:rung, device} -> [device | rung()]
      after
        0 -> []
      end
    end

    test "success: a new device in the same room rings in place of one that is gone", context do
      new = TestPuck.device(%{device: "new puck"})
      server = start(context, devices: fn -> {:ok, [new]} end)
      set(server, @seven)
      pass(server, @until_seven)
      assert_received {:intent, "HassStartTimer", _fields, "new puck"}
    end
  end

  describe "when the sound of the device is off" do
    @unmute {"volume_mute", "media_player.puck", %{is_volume_muted: false}}
    @up {"volume_set", "media_player.puck", %{volume_level: 0.6}}

    test "success: it comes on, and then the alarm rings", context do
      server = start(context)
      set(server, @seven)
      says(context, TestPuck.states(volume: 0, muted?: true))
      log = TestPuck.log_of([server], fn -> pass(server, @until_seven) end)

      assert went_out() == [@unmute, @up, "puck"]
      refute log =~ "The sound of its device is off"
    end

    test "success: so it does before a ring that comes late, and before one that comes once more",
         context do
      server = start(context)
      set(server, @seven)
      says(context, TestPuck.away())
      pass(server, @until_seven + @a_minute)
      assert went_out() == []

      says(context, TestPuck.states(here: "2026-02-04T07:01:00+00:00", volume: 0))
      pass(server, 10_000)
      assert went_out() == [@up, "puck"]

      says(context, TestPuck.states(here: "2026-02-04T07:02:00+00:00", volume: 0))
      pass(server, @a_minute)
      assert went_out() == [@up, "puck"]
    end

    test "success: when it is on, only the ring goes out", context do
      server = start(context)
      set(server, @seven)
      pass(server, @until_seven)
      assert went_out() == ["puck"]
    end

    test "failure: when Home Assistant refuses a part of it, the alarm rings all the same, and the log says so",
         context do
      refuses = fn
        "volume_mute" -> {:ok, %{}}
        "volume_set" -> {:error, "This player has no volume."}
      end

      server = start(context, sound: refuses)
      set(server, @seven)
      says(context, TestPuck.states(volume: 0, muted?: true))
      log = TestPuck.log_of([server], fn -> pass(server, @until_seven) end)
      assert went_out() == [@unmute, @up, "puck"]
      assert log =~ "The sound of its device is off"
    end

    # Else it would ring a minute late.
    test "failure: when Home Assistant hangs there, the alarm does not wait for it", context do
      never = fn _service ->
        receive do
          :never -> {:ok, %{}}
        end
      end

      server = start(context, sound: never, patience: @a_minute)
      set(server, @seven)
      says(context, TestPuck.states(volume: 0))
      capture_log(fn -> pass(server, @until_seven) end)
      assert went_out() == [@up, "puck"]
      assert %{rang: %DateTime{}} = Server.book(server).rings["puck"]
    end

    # What Home Assistant had to do, one after the other.
    defp went_out do
      receive do
        {:service, "media_player", service, speaker, data} ->
          [{service, speaker, data} | went_out()]

        {:intent, "HassStartTimer", _fields, device} ->
          [device | went_out()]
      after
        0 -> []
      end
    end
  end

  describe "after it has rung" do
    test "failure: a device that lost its power rings once more", context do
      server = start(context)
      set(server, @seven)
      pass(server, @until_seven)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}

      says(context, TestPuck.away())
      pass(server, 4 * @a_minute)
      refute_received {:intent, _name, _fields, _device}
      says(context, TestPuck.states(here: "2026-02-04T07:04:00+00:00"))
      pass(server, 15_000)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
    end

    # It has only lost its connection, and rings on. All its parts have changed when it is back.
    test "failure: when somebody stops it after a short loss of the connection, it rings no more",
         context do
      server = start(context)
      set(server, @seven)
      pass(server, @until_seven)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}

      back = "2026-02-04T07:01:00+00:00"

      for states <- [
            TestPuck.states(ringing: "on", rang: "2026-02-04T07:00:01+00:00"),
            TestPuck.away(),
            TestPuck.states(here: back, ringing: "on"),
            TestPuck.states(here: back, rang: "2026-02-04T07:02:00+00:00")
          ] do
        says(context, states)
        pass(server, 15_000)
      end

      pass(server, @an_hour)
      refute_received {:intent, _name, _fields, _device}
    end

    test "success: when somebody has stopped it, it rings no more", context do
      server = start(context)
      set(server, @seven)
      pass(server, @until_seven)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}

      assert Server.stop_ring(server, "puck", [], nil) == :ok
      says(context, TestPuck.states(here: "2026-02-04T07:04:00+00:00"))
      pass(server, @an_hour)
      refute_received {:intent, _name, _fields, _device}
      assert Server.book(server).rings == %{}
    end

    test "success: some more minutes ring once more, and only the last wish counts", context do
      server = start(context)
      set(server, @seven)
      pass(server, @until_seven)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}

      for minutes <- [5, 9] do
        again = %{
          alarm({:at, DateTime.add(~U[2026-02-04 07:00:00Z], minutes, :minute)})
          | snooze?: true
        }

        assert Server.stop_ring(server, "puck", [], again) == :ok
      end

      pass(server, 9 * @a_minute - 1)
      refute_received {:intent, _name, _fields, _device}
      pass(server, 1)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
      assert Server.book(server).alarms == []
    end
  end

  # A person can still wait for it.
  describe "one that never rang" do
    @describetag :capture_log

    test "success: it stays until somebody has heard of it, also over a new start", context do
      server = start(context)
      set(server, @seven)
      says(context, TestPuck.away())
      pass(server, @until_seven + @an_hour)
      assert [%{due: ~U[2026-02-04 07:00:00Z], room: "loft", missed: :away}] = never_rang(server)

      says(context, TestPuck.states())
      server = start_again(context, ~U[2026-02-06 07:00:00Z])
      assert [%{id: id, missed: :away}] = never_rang(server)

      Server.told(server, [id])
      assert never_rang(server) == []
      assert never_rang(start_again(context, ~U[2026-02-06 08:00:00Z])) == []
      refute_received {:intent, _name, _fields, _device}
    end

    test "failure: when the device is there and Home Assistant lets nothing ring, it says so",
         context do
      server = start(context, answer: fn -> {:error, "failed_to_handle"} end)
      set(server, @seven)
      pass(server, @until_seven + @an_hour)
      assert [%{missed: :cannot}] = never_rang(server)
    end

    # For one that repeats, the last time counts.
    test "failure: so it is when Orac did not run at that time", context do
      server = start(context)
      set(server, {:each, @weekdays, ~T[07:00:00]})
      server = start_again(context, ~U[2026-02-06 12:00:00Z])
      assert [%{due: ~U[2026-02-06 07:00:00Z], missed: :off}] = never_rang(server)
      assert [_for_the_next_days] = Server.book(server).alarms
    end

    test "failure: so it is when the clock has changed, and the time is over at once", context do
      server = start(context)
      set(server, {:once, ~N[2026-02-03 19:30:00]})
      pass(server, @a_minute)
      assert [%{due: ~U[2026-02-03 19:30:00Z], missed: :clock}] = never_rang(server)
    end

    test "success: of several on one device, only the last one counts", context do
      server = start(context)
      set(server, {:once, ~N[2026-02-04 07:30:00]})
      set(server, @seven)
      server = start_again(context, ~U[2026-02-04 12:00:00Z])
      assert [%{due: ~U[2026-02-04 07:30:00Z]}] = never_rang(server)
    end

    # Somebody who has overslept can find out why, also on the next day.
    test "success: a later ring on that device does not hide it", context do
      server = start(context)
      set(server, {:each, @weekdays, ~T[07:00:00]})
      says(context, TestPuck.away())
      pass(server, @until_seven + @an_hour)

      says(context, TestPuck.states())
      pass(server, 23 * @an_hour)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
      assert [%{due: ~U[2026-02-04 07:00:00Z], missed: :away}] = never_rang(server)
    end

    test "success: when only the clock was ahead, the alarm is still to ring", context do
      server = start(context)
      set(server, @seven)
      ahead(server, 13 * @an_hour, fn -> assert [%{missed: :off}] = never_rang(server) end)

      assert never_rang(server) == []

      assert [%{rings: {:at, ~U[2026-02-04 07:00:00Z]}, room: "loft"}] =
               Server.book(server).alarms

      set(server, {:once, ~N[2026-02-04 06:00:00]})

      for time <- [@until_seven - @an_hour, @an_hour] do
        pass(server, time)
        assert_received {:intent, "HassStartTimer", _fields, "puck"}
      end

      assert Server.book(server).alarms == []
    end

    # It rang on the day after tomorrow, by that clock.
    test "failure: a ring from the time when the clock was ahead does not hide it", context do
      server = start(context)

      ahead(server, 48 * @an_hour, fn ->
        set(server, {:once, ~N[2026-02-05 20:05:00]})
        pass(server, 5 * @a_minute)
        assert_received {:intent, "HassStartTimer", _fields, "puck"}
      end)

      set(server, @seven)
      server = start_again(context, ~U[2026-02-04 12:00:00Z])
      assert [%{due: ~U[2026-02-04 07:00:00Z], missed: :off}] = never_rang(server)
    end

    test "success: one that repeats then rings on each of its days, and it is still one",
         context do
      server = start(context)
      set(server, {:each, @weekdays, ~T[07:00:00]})
      ahead(server, 37 * @an_hour, fn -> assert [%{missed: :off}] = never_rang(server) end)

      assert never_rang(server) == []
      assert [%{rings: {:each, _weekdays, _seven}}] = Server.book(server).alarms

      for time <- [@until_seven, 24 * @an_hour] do
        pass(server, time)
        assert_received {:intent, "HassStartTimer", _fields, "puck"}
        refute_received {:intent, _name, _fields, _device}
      end
    end

    # The first one waited for its device when Orac stopped.
    test "success: so it is when Orac did not run for the rest of the morning", context do
      server = start(context)
      set(server, @seven)
      set(server, {:once, ~N[2026-02-04 08:30:00]})
      says(context, TestPuck.away())
      pass(server, @until_seven + 20 * @a_minute)
      server = start_again(context, ~U[2026-02-04 12:00:00Z])
      assert [%{due: ~U[2026-02-04 08:30:00Z], missed: :off}] = never_rang(server)
    end

    # Its time was over before it began, and that is later than the time of the one that waits.
    test "success: it does not take the place of one that can still ring", context do
      server = start(context)
      set(server, @seven)
      says(context, TestPuck.away())
      pass(server, @until_seven + 20 * @a_minute)
      set(server, {:once, ~N[2026-02-04 07:10:00]})
      says(context, TestPuck.states())
      pass(server, @a_minute)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
    end

    # The clock of the computer is wrong for a minute.
    defp ahead(server, time, then) do
      TestClock.sleep(:alarms, time)
      pass(server, @a_minute)
      then.()
      TestClock.sleep(:alarms, -time)
      pass(server, @a_minute)
    end

    defp never_rang(server),
      do:
        for(
          {_device, %{missed: why} = ring} when why != nil <- Server.book(server).rings,
          do: ring
        )
  end

  describe "the log" do
    setup do: log_from(Server, :info)

    test "invariant: it says what becomes of an alarm, and nothing of the time or the room",
         context do
      server = start(context)

      log =
        TestPuck.log_of([server], fn ->
          set(server, @seven)
          pass(server, @until_seven)
          Server.stop_ring(server, "puck", [], nil)
        end)

      assert log =~ "Alarms: 0 before, and 1 now"
      assert log =~ "An alarm rings"
      assert log =~ "Somebody has stopped an alarm"
      refute log =~ ~r/07:00|loft/i
    end

    test "success: it says that Orac has turned the sound of a device on", context do
      server = start(context)
      set(server, @seven)
      says(context, TestPuck.states(volume: 0))
      log = TestPuck.log_of([server], fn -> pass(server, @until_seven) end)
      assert log =~ "Orac has turned on the sound of a voice device for an alarm"
    end

    # With the wake word, for example. A word to Orac can come after that.
    test "success: it says once that somebody has stopped a ring, also when they did it at the device",
         context do
      server = start(context)
      set(server, @seven)

      log =
        TestPuck.log_of([server], fn ->
          pass(server, @until_seven)
          says(context, TestPuck.states(rang: "2026-02-04T07:00:09+00:00"))
          pass(server, 15_000)
          Server.stop_ring(server, "puck", [], nil)
        end)

      assert [_before, _after_it] = String.split(log, "Somebody has stopped an alarm")
      assert %{"puck" => %{over?: true}} = Server.book(server).rings
    end
  end

  describe "the file" do
    test "success: after a new start, each alarm is still there", context do
      server = start(context)
      set(server, @seven)
      set(server, {:each, @weekdays, ~T[09:00:00]})
      %{alarms: alarms} = Server.book(server)

      server = start_again(context, ~U[2026-02-04 06:59:00Z])
      assert Server.book(server).alarms == alarms
      pass(server, @a_minute)
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
    end

    test "success: after a new start, a ring still says that a person has taken all alarms away",
         context do
      server = start(context)
      set(server, @seven)
      pass(server, @until_seven)
      %{rings: %{"puck" => %{id: id, none_left?: false}}} = Server.book(server)

      Server.none_left(server, [id])
      assert %{rings: %{"puck" => %{none_left?: true}}} = Server.book(server)
      server = start_again(context, ~U[2026-02-04 07:01:00Z])
      assert %{rings: %{"puck" => %{id: ^id, none_left?: true}}} = Server.book(server)
    end

    test "success: one that was due while Orac was away rings at the start, for up to an hour",
         context do
      server = start(context)
      set(server, {:each, @weekdays, ~T[07:00:00]})

      start_again(context, ~U[2026-02-04 07:59:59Z])
      assert_received {:intent, "HassStartTimer", _fields, "puck"}

      log = capture_log(fn -> start_again(context, ~U[2026-02-05 08:00:00Z]) end)
      refute_received {:intent, _name, _fields, _device}
      assert log =~ "Orac was away for more than an hour after the time of an alarm"
    end

    test "success: only the user of this Orac can read it", context do
      server = start(context)
      set(server, @seven)
      assert Bitwise.band(File.stat!(context.kept).mode, 0o777) == 0o600
    end

    test "failure: what is not in the file is not set, and a person hears so", context do
      TestFolder.write(context.tmp_dir, %{"a file" => ""})
      no_file = Path.join([context.tmp_dir, "a file", "alarms.json"])

      log =
        capture_log(fn ->
          server = start(%{context | kept: no_file})
          assert Server.change(server, [], [alarm(@seven)]) == {:error, :not_kept}
          assert Server.book(server).alarms == []
        end)

      assert log =~ "Orac cannot write the alarms down"
    end

    test "failure: one that Orac did not write stays beside the new one", context do
      File.write!(context.kept, "no alarms")
      log = capture_log(fn -> start(context) end)

      assert log =~
               "Orac cannot read the alarms, so none is set. #{context.kept}: Orac did not write this text. " <>
                 "The file is now #{context.kept}.old"

      assert File.read!(context.kept <> ".old") == "no alarms"
    end

    test "failure: one alarm that Orac cannot read does not take the others with it", context do
      server = start(context)
      set(server, @seven)
      [alarm] = Server.book(server).alarms
      text = context.kept |> File.read!() |> String.replace(~s("alarms":[), ~s("alarms":[{},))
      File.write!(context.kept, text)

      log =
        capture_log(fn ->
          assert [^alarm] = Server.book(start_again(context, @evening)).alarms
        end)

      assert log =~
               "Orac cannot read 1 of the alarms. #{context.kept}: The whole text is now also in"

      assert File.read!(context.kept <> ".old") == text
    end

    # The next alarm would write over it.
    test "failure: one that Orac cannot open stays beside the new one too", context do
      File.mkdir!(context.kept)
      log = capture_log(fn -> start(context) end)
      assert log =~ "illegal operation on a directory. The file is now #{context.kept}.old"
      assert File.dir?(context.kept <> ".old")
    end
  end

  describe "the trial of a device" do
    # When Orac cannot end it, it must not ring in the night that comes.
    test "success: a timer of more than twelve hours starts there and ends at once", context do
      server = start(context)
      assert Server.try_out(server, "puck") == :ok
      assert_received {:intent, "HassStartTimer", %{name: name, seconds: length}, "puck"}
      assert length > 12 * 3_600
      assert_received {:intent, "HassCancelTimer", %{name: ^name, start_seconds: ^length}, "puck"}
    end

    test "failure: one that takes no timer says so, and there is nothing to end", context do
      server = start(context, answer: fn -> {:error, "failed_to_handle"} end)
      assert Server.try_out(server, "puck") == {:error, :cannot}
      assert_received {:intent, "HassStartTimer", _fields, "puck"}
      refute_received {:intent, _name, _fields, _device}
    end

    # The timer can run all the same.
    test "failure: with no answer, Orac ends it too, and says in the log when that does not work",
         context do
      server = start(context, answer: fn -> {:error, :down} end)
      try_out = fn -> assert Server.try_out(server, "puck") == {:error, :no_answer} end
      log = TestPuck.log_of([server], try_out)
      assert_received {:intent, "HassCancelTimer", _fields, "puck"}
      assert_received {:intent, "HassCancelTimer", _fields, "puck"}
      assert log =~ "could not stop the timer for that"
    end
  end

  # The test is Home Assistant here, and the clock too. `home` has its answer to the question for all states.
  defp start(%{kept: file, home: home}, opts \\ []) do
    test = self()
    {start, opts} = Keyword.pop(opts, :start, @evening)
    {states, opts} = Keyword.pop(opts, :states, fn -> Agent.get(home, & &1) end)
    {answer, opts} = Keyword.pop(opts, :answer, fn -> {:ok, %{}} end)
    {sound, opts} = Keyword.pop(opts, :sound, fn _service -> {:ok, %{}} end)

    ask = fn
      "get_states", %{} ->
        states.()

      "call_service",
      %{domain: domain, service: service, target: %{entity_id: entity}} = fields ->
        send(test, {:service, domain, service, entity, fields.service_data})
        sound.(service)
    end

    of_a_test =
      [
        name: nil,
        file: file,
        devices: fn -> {:ok, [TestPuck.device()]} end,
        ask: ask,
        intent: fn name, fields, device ->
          send(test, {:intent, name, fields, device})
          answer.()
        end,
        now: TestClock.now(:alarms, start),
        clock: TestClock.new(:alarms)
      ] ++ TestPuck.clock()

    server = start_supervised!({Server, Keyword.merge(of_a_test, opts)})
    TestClock.settle(server)
    server
  end

  defp start_again(context, now) do
    stop_supervised!(Server)
    Process.delete({TestClock, :alarms})
    start(context, start: now)
  end

  # The question ends with no answer, as when its time is over. So nobody has to wait for that.
  defp gets_none, do: exit(:normal)

  defp says(%{home: home}, states), do: Agent.update(home, fn _before -> {:ok, states} end)
  defp is_away(%{home: home}), do: Agent.update(home, fn _before -> {:error, :down} end)

  defp set(server, rings),
    do: :ok = Server.change(server, [], [%{alarm(rings) | since: Server.book(server).now}])

  defp alarm(rings), do: %Alarm{rings: rings, device: "puck", room: "loft", since: @evening}

  # The moments of all rings in so many days.
  defp rings(server, days) do
    for _quarter <- 1..(days * 96), reduce: [] do
      rings ->
        pass(server, 15 * @a_minute)

        receive do
          {:intent, "HassStartTimer", _fields, "puck"} ->
            rings ++ [to_the_second(Server.book(server).now)]
        after
          0 -> rings
        end
    end
  end

  defp to_the_second(moment), do: DateTime.truncate(moment, :second)

  defp pass(server, time), do: TestClock.pass(:alarms, server, time)
end
