defmodule Orac.TestPuck do
  @moduledoc """
  A made-up voice device in the Loft, and what Home Assistant says of it. It has the parts of a Home Assistant Voice.

  `start_alarms/3` starts the process that keeps the alarms of a house with it, on 2026-02-03 at 20:00, a Tuesday. Time stands still
  there until `pass_for_alarms/2` lets it pass.

  `clock/1` is the clock of a house that is always so many hours ahead of UTC, or at UTC. `summer_time/0` is the one of a house where it
  changes in the night to 2026-03-29.
  """

  alias Orac.Alarms.Server
  alias Orac.{Clock, TestClock}

  @evening ~N[2026-02-03 20:00:00]

  @doc """
  Starts it with these voice devices, and gives the options for `Orac.Alarms.carry_out/3`. The alarms are in a file in this folder. The
  test gets each intent as `{:intent, name, device}`, and each one works. Only the device "deaf puck" never answers, and for "puck
  without timers" Home Assistant refuses it. For devices that come and go, `devices` is a function that gives them.

  An answer by voice waits for these alarms for as long as a busy machine needs.
  """
  def start_alarms(folder, devices \\ [device()], clock \\ clock())

  def start_alarms(folder, devices, clock) when is_list(devices),
    do: start_alarms(folder, fn -> devices end, clock)

  def start_alarms(folder, devices, clock) do
    test = self()

    intent = fn name, _fields, device ->
      send(test, {:intent, name, device})
      answer_of(device)
    end

    here = [
      devices: fn -> {:ok, devices.()} end,
      ask: fn "get_states", %{} -> {:ok, states()} end
    ]

    opts = [
      name: nil,
      file: Path.join(folder, "alarms.json"),
      intent: intent,
      now: TestClock.now(:alarms, clock[:moment].(@evening)),
      clock: TestClock.new(:alarms)
    ]

    server = ExUnit.Callbacks.start_supervised!({Server, opts ++ here ++ clock})
    [server: server, zone: fn -> nil end, patience: TestClock.patience()] ++ here
  end

  defp answer_of("deaf puck"), do: {:error, :no_answer}
  defp answer_of("puck without timers"), do: {:error, "failed_to_handle"}
  defp answer_of(_another_one), do: {:ok, %{}}

  @doc "Lets this many milliseconds pass for the alarms."
  def pass_for_alarms(server, time), do: TestClock.pass(:alarms, server, time)

  @doc "Orac does not run from the evening until nine in the next morning. So an alarm in between never rings."
  def sleep_until_nine(server) do
    TestClock.sleep(:alarms, 13 * 3_600_000)
    pass_for_alarms(server, 60_000)
  end

  @doc "What these processes say in the log while `run` runs. Other tests say something there at the same time."
  def log_of(processes, run) do
    theirs = for process <- processes, do: "pid=#{:erlang.pid_to_list(process)} "

    [level: :info, format: "$metadata$message\n", metadata: [:pid]]
    |> ExUnit.CaptureLog.capture_log(run)
    |> String.split("\n")
    |> Enum.filter(&String.starts_with?(&1, theirs))
    |> Enum.join("\n")
  end

  @doc "The voice device, as `Orac.Files.Server.voice_devices/0` gives it."
  def device(more \\ %{}) do
    Map.merge(
      %{
        device: "puck",
        room: "loft",
        satellite: "assist_satellite.puck",
        speakers: ["media_player.puck"],
        timers: "timer_list.puck",
        ringing: "switch.puck_timer_ringing",
        steady: ["light.puck", "switch.puck_mute"]
      },
      more
    )
  end

  @doc """
  What Home Assistant says of all its parts, as it answers `get_states`.

  - `:ringing`: the state of the switch for a ring, and `:rang`: when that has changed.
  - `:here`: when it came back. All its parts have changed then.
  - `:volume`, `:muted?`: of its sound.
  """
  def states(says \\ []) do
    here = Keyword.get(says, :here, "2026-02-01T10:00:00+00:00")
    sound = %{"volume_level" => says[:volume] || 0.5, "is_volume_muted" => says[:muted?] == true}

    [
      state("assist_satellite.puck", "idle", here),
      state("media_player.puck", "idle", here, sound),
      state("timer_list.puck", "0", here),
      state("switch.puck_timer_ringing", says[:ringing] || "off", says[:rang] || here),
      state("light.puck", "off", here),
      state("switch.puck_mute", "off", here)
    ]
  end

  @doc "The same while Home Assistant does not reach the device."
  def away do
    for state <- states(here: "2026-02-04T06:50:00+00:00"),
        do: %{state | "state" => "unavailable", "attributes" => %{"restored" => true}}
  end

  defp state(entity, state, changed, attributes \\ %{}) do
    %{
      "entity_id" => entity,
      "state" => state,
      "last_changed" => changed,
      "attributes" => attributes
    }
  end

  # Eight hours behind UTC is -8.
  def clock(ahead \\ 0) do
    [
      moment: &(&1 |> DateTime.from_naive!("Etc/UTC") |> DateTime.add(-ahead, :hour)),
      at: &(&1 |> DateTime.add(ahead, :hour) |> DateTime.to_naive())
    ]
  end

  # At 01:00, this clock goes to 02:00.
  def summer_time do
    summer? = &DateTime.after?(&1, ~U[2026-03-29 00:59:59Z])
    at = &(&1 |> DateTime.add(if(summer?.(&1), do: 1, else: 0), :hour) |> DateTime.to_naive())

    # Each moment at which it shows this time: none for one that it jumps over.
    to_utc = fn time ->
      time = NaiveDateTime.from_erl!(time)

      for ahead <- [1, 0],
          moment = time |> DateTime.from_naive!("Etc/UTC") |> DateTime.add(-ahead, :hour),
          at.(moment) == time,
          do: moment |> DateTime.to_naive() |> NaiveDateTime.to_erl()
    end

    [moment: &Clock.moment(&1, to_utc), at: at]
  end
end
