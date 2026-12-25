defmodule Orac.Voice.DaysTest do
  # The variables and the address of the Supervisor are settings of the whole app.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Orac.SupervisorServer
  alias Orac.Voice.OldSounds

  setup do
    before = System.get_env("ORAC_VOICE_DAYS")
    on_exit(fn -> System.put_env(%{"ORAC_VOICE_DAYS" => before}) end)
    System.delete_env("ORAC_VOICE_DAYS")
  end

  test "success: it is the number on the page of the app in Home Assistant" do
    SupervisorServer.use_for_test(%{settings: %{voice_days: 7}})
    assert OldSounds.days() == {:ok, 7}
  end

  # An older version of Orac had no such setting, so the ones that a person saved there do not have it.
  test "success: with no word on it, it is the number that the page of the app begins with" do
    SupervisorServer.use_for_test(%{settings: %{claude_key: "", claude_limit: 2}})
    log = capture_log(fn -> assert OldSounds.days() == {:ok, new_house()} end)
    refute log =~ "The sound of the voice"
  end

  # The page is empty only for a moment, eg while Home Assistant updates itself in the night.
  test "failure: when Home Assistant does not give the settings, nobody knows the number" do
    SupervisorServer.use_for_test(%{settings: :broken})
    log = capture_log(fn -> assert OldSounds.days() == :not_known end)
    assert log =~ "Home Assistant does not give Orac its settings"
  end

  test "success: with Docker, it is a variable, and with an empty one the number of a new house" do
    System.put_env("ORAC_VOICE_DAYS", "30")
    assert OldSounds.days() == {:ok, 30}
    System.put_env("ORAC_VOICE_DAYS", "")
    assert OldSounds.days() == {:ok, new_house()}
  end

  test "invariant: the page of the app takes the numbers that Orac takes, and no other one" do
    {least, most} = range()
    assert days("#{least}") == {{:ok, least}, ""}
    assert days("#{most}") == {{:ok, most}, ""}

    for wrong <- ["#{least - 1}", "#{most + 1}", "-7", "7.5", "a week"] do
      {days, log} = days(wrong)
      assert days == {:ok, new_house()}

      assert log =~
               "from #{least} to #{most}, and not for #{inspect(wrong)}. So it is #{new_house()}"
    end
  end

  defp days(text) do
    System.put_env("ORAC_VOICE_DAYS", text)
    with_log(fn -> OldSounds.days() end)
  end

  # What the page of the app begins with, and what a person can type there.
  defp new_house, do: number(~r/^  voice_days: (\d+)$/m)

  defp range,
    do:
      {number(~r/^  voice_days: int\((\d+),\d+\)$/m),
       number(~r/^  voice_days: int\(\d+,(\d+)\)$/m)}

  defp number(line) do
    [_line, number] = Regex.run(line, File.read!("packaging/app/app.yaml"))
    String.to_integer(number)
  end
end
