defmodule Orac.ClockTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.Clock

  @noon ~N[2026-02-03 12:00:00]

  test "success: a moment is by the same clock as the time of now" do
    before = Clock.at(DateTime.utc_now())
    assert NaiveDateTime.diff(Clock.now(), before) in 0..1
  end

  describe "the time zone" do
    test "success: it is what TZ says" do
      assert Clock.zone("Europe/London", @noon, @noon) == "Europe/London"
    end

    test "success: with no TZ, it is how far the clock is from UTC, to a quarter of an hour" do
      for {here, zone} <- [
            {@noon, "UTC+00:00"},
            {~N[2026-02-03 12:59:59], "UTC+01:00"},
            {~N[2026-02-03 17:45:00], "UTC+05:45"},
            {~N[2026-02-04 01:00:00], "UTC+13:00"},
            {~N[2026-02-03 08:29:59], "UTC-03:30"}
          ],
          do: assert({here, Clock.zone("", here, @noon)} == {here, zone})
    end
  end

  describe "the time zone of Home Assistant" do
    test "failure: when it is another one, the log names both" do
      log = capture_log(fn -> Clock.compare("Pacific/Apia", "Europe/Riga") end)

      assert log =~
               "TZ says that the time zone is Europe/Riga, and Home Assistant says Pacific/Apia"
    end

    test "success: nothing is in the log when it is the same one, or when one of them is not known" do
      log =
        capture_log(fn ->
          for {theirs, set} <- [{"Asia/Hovd", "Asia/Hovd"}, {nil, "Asia/Hovd"}, {"Asia/Hovd", ""}],
              do: assert(Clock.compare(theirs, set) == :ok)
        end)

      refute log =~ "Hovd"
    end
  end
end
