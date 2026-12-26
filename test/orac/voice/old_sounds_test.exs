defmodule Orac.Voice.OldSoundsTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.TestClock
  alias Orac.Voice.OldSounds

  @moduletag :tmp_dir

  @an_hour 3_600_000
  @a_day 24 * @an_hour
  @evening ~N[2026-02-03 20:00:00]

  setup %{tmp_dir: folder} do
    %{voice_days: Path.join(folder, "voice_days")}
  end

  test "success: each night, Orac asks once, and always with the number of days", %{
    voice_days: file
  } do
    sounds = start(file, @evening)
    half_past_three = 7 * @an_hour + div(@an_hour, 2)
    pass(sounds, half_past_three - 1)
    refute_received {:asked, _type, _fields}
    pass(sounds, 1)

    assert_received {:asked, "call_service", fields}
    assert fields == %{domain: "tts", service: "clear_cache", service_data: %{days: 90}}

    pass(sounds, @a_day - 1)
    refute_received {:asked, _type, _fields}
    pass(sounds, 1)
    assert_received {:asked, "call_service", ^fields}
  end

  test "success: after midnight, it is still this night", %{voice_days: file} do
    sounds = start(file, ~N[2026-02-03 03:00:00])
    pass(sounds, div(@an_hour, 2))
    assert_received {:asked, "call_service", _fields}
  end

  # When the time is over, the clock shows 02:30. An hour later, it is 03:30 for the first time.
  test "success: when the clocks go back an hour, this night has one question too", %{
    voice_days: file
  } do
    sounds = start(file, ~N[2026-10-24 20:00:00], goes_back_after: 7 * @an_hour)
    pass(sounds, 8 * @an_hour)
    assert_received {:asked, "call_service", _fields}
    pass(sounds, @a_day)
    refute_received {:asked, _type, _fields}
    pass(sounds, @an_hour)
    assert_received {:asked, "call_service", _fields}
  end

  test "success: the number stands alone in a file from the start on, and a new one from the next night on",
       %{voice_days: file} do
    days = start_supervised!({Agent, fn -> {:ok, 90} end})
    sounds = start(file, @evening, days: fn -> Agent.get(days, & &1) end)
    pass(sounds, 0)
    assert File.read!(file) == "90\n"

    Agent.update(days, fn _ninety -> {:ok, 7} end)
    pass(sounds, 8 * @an_hour)
    assert_received {:asked, "call_service", %{service_data: %{days: 7}}}
    assert File.read!(file) == "7\n"
  end

  # Else the number of a new house could delete what a person wants to keep for longer.
  test "failure: while nobody knows the number, nothing goes, and the file stays as it is", %{
    voice_days: file
  } do
    File.write!(file, "400\n")
    days = start_supervised!({Agent, fn -> :not_known end})
    sounds = start(file, @evening, days: fn -> Agent.get(days, & &1) end)
    pass(sounds, 8 * @an_hour)
    refute_received {:asked, _type, _fields}
    assert File.read!(file) == "400\n"

    Agent.update(days, fn :not_known -> {:ok, 400} end)
    pass(sounds, @a_day)
    assert_received {:asked, "call_service", %{service_data: %{days: 400}}}
  end

  for {trouble, words} <- [
        {:down, "Home Assistant does not answer."},
        {"Unauthorized", "Orac itself is not signed in as an administrator of Home Assistant."}
      ] do
    test "failure: after #{inspect(trouble)}, the log says why, and the next night has its own question",
         %{voice_days: file} do
      sounds = start(file, @evening, says: {:error, unquote(trouble)})
      log = capture_log(fn -> pass(sounds, 8 * @an_hour) end)
      assert_received {:asked, "call_service", _fields}

      assert log =~
               "The old sounds of the voice are still there, and Orac asks again in the next night. " <>
                 unquote(words)

      capture_log(fn -> pass(sounds, @a_day) end)
      assert_received {:asked, "call_service", _fields}
    end
  end

  # Then it has no such action.
  test "success: where Home Assistant has no voice at all, the log says nothing", %{
    voice_days: file
  } do
    sounds = start(file, @evening, says: {:error, "Service tts.clear_cache not found."})
    log = capture_log(fn -> pass(sounds, 8 * @an_hour) end)
    assert_received {:asked, "call_service", _fields}
    refute log =~ "sounds of the voice"
  end

  test "failure: when the disk does not take the number, the log says so, and the sounds go all the same",
       %{tmp_dir: folder} do
    no_folder = Path.join(folder, "a file")
    File.write!(no_folder, "")

    log =
      capture_log(fn ->
        sounds = start(Path.join(no_folder, "voice_days"), @evening)
        pass(sounds, 8 * @an_hour)
      end)

    assert log =~ "Orac cannot write down for how many days the sound of the voice stays"
    assert_received {:asked, "call_service", _fields}
  end

  # The test is Home Assistant here, and the clock too.
  defp start(file, evening, opts \\ []) do
    test = self()
    {says, opts} = Keyword.pop(opts, :says, {:ok, %{"context" => %{}}})
    {goes_back_after, opts} = Keyword.pop(opts, :goes_back_after, :infinity)
    start = DateTime.from_naive!(evening, "Etc/UTC")
    passed = TestClock.now(:sounds, start)

    # A time that never comes is later than each number.
    now = fn ->
      moment = passed.()
      back? = DateTime.diff(moment, start, :millisecond) >= goes_back_after
      moment |> DateTime.add(if(back?, do: -1, else: 0), :hour) |> DateTime.to_naive()
    end

    ask = fn type, fields ->
      send(test, {:asked, type, fields})
      says
    end

    of_a_test = [file: file, days: fn -> {:ok, 90} end, now: now, clock: TestClock.new(:sounds)]
    start_supervised!({OldSounds, Keyword.merge([{:ask, ask} | of_a_test], opts)})
  end

  defp pass(sounds, time),
    do: TestClock.pass(:sounds, sounds, time, fn -> TestClock.settle(sounds) end)
end
