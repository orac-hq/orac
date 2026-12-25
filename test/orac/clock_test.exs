defmodule Orac.ClockTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.{Clock, TestFolder}

  @noon ~N[2026-02-03 12:00:00]

  test "success: a moment is by the same clock as the time of now" do
    before = Clock.at(DateTime.utc_now())
    assert NaiveDateTime.diff(Clock.now(), before) in 0..1
  end

  describe "the time zone" do
    @describetag :tmp_dir
    setup :files

    test "success: it is what TZ says", %{files: files} do
      assert Clock.zone("Europe/London", @noon, @noon, files) == "Europe/London"
    end

    test "success: with no name in TZ, it is how far the clock is from UTC, to a quarter of an hour",
         %{files: files} do
      for {set, here, zone} <- [
            {"", @noon, "UTC+00:00"},
            {"", ~N[2026-02-03 12:59:59], "UTC+01:00"},
            {"", ~N[2026-02-03 17:45:00], "UTC+05:45"},
            {"", ~N[2026-02-04 01:00:00], "UTC+13:00"},
            {"", ~N[2026-02-03 08:29:59], "UTC-03:30"},
            {"CET-1CEST,M3.5.0,M10.5.0/3", ~N[2026-02-03 13:00:00], "UTC+01:00"},
            {":#{files.here}", @noon, "UTC+00:00"}
          ],
          do: assert({set, here, Clock.zone(set, here, @noon, files)} == {set, here, zone})
    end

    # The clock of a computer shows UTC then, and nothing says so.
    test "failure: for a name that this computer does not know, Orac does not know the time", %{
      files: files
    } do
      for set <- ["Europe/Nowhere", "Europe", "../here", "\"Europe/London\"", "/nowhere"],
          do:
            assert(
              {set, Clock.known?(set, files), Clock.zone(set, @noon, @noon, files)} ==
                {set, false, nil}
            )
    end

    test "success: each other form of TZ is good", %{files: files} do
      for set <- [
            "Europe/London",
            ":Europe/London",
            files.here,
            "CET-1CEST,M3.5.0,M10.5.0/3",
            "<+0545>-5:45",
            "UTC",
            ""
          ],
          do: assert({set, Clock.known?(set, files)} == {set, true})
    end

    test "success: UTC needs no file" do
      nothing = %{here: "/nowhere", zones: "/nowhere"}
      assert Clock.known?("UTC", nothing)
      assert Clock.known?("", nothing)
      refute Clock.known?("Europe/London", nothing)
    end
  end

  describe "the time zone of Home Assistant" do
    @describetag :tmp_dir
    setup :files

    test "success: it is the same one when both have the same clock all year", %{files: files} do
      for {theirs, set, same?} <- [
            {"Europe/London", "Europe/London", true},
            {"Europe/London", "GB", true},
            {"Europe/Berlin", "Europe/London", false},
            {"Europe/Berlin", "CET-1CEST,M3.5.0,M10.5.0/3", true},
            # The clock of the computer counts when there is no TZ.
            {"Europe/London", "", true},
            {"Europe/Berlin", "", false}
          ],
          do: assert({theirs, set, Clock.goes_by?(theirs, set, files)} == {theirs, set, same?})
    end

    # In a container with no such file, the clock is at UTC. A name that is not known can be a new zone.
    test "failure: with no file for the clock it is UTC, and a zone that is not known is another one",
         %{files: files} do
      in_a_container = %{files | here: "/nowhere"}
      assert Clock.goes_by?("UTC", "", in_a_container)
      refute Clock.goes_by?("Europe/London", "", in_a_container)
      refute Clock.goes_by?("Europe/Nowhere", "", files)
      refute Clock.goes_by?("../here", "", files)
    end

    # Home Assistant can have the old name of a zone, and give it to Orac. The clock then shows UTC, and only a file shows that.
    test "failure: the same name is no proof that the clock goes by it", %{files: files} do
      refute Clock.goes_by?("Asia/Nowhere", "Asia/Nowhere", files)

      log = capture_log(fn -> Clock.compare("Asia/Nowhere", "Asia/Nowhere", files) end)
      assert log =~ "[error]"
      assert log =~ "TZ says that the time zone is Asia/Nowhere, and this computer does not know"
      assert log =~ "Orac sets no alarm"
    end

    test "failure: when it is another one, the log names both", %{files: files} do
      log = capture_log(fn -> Clock.compare("Europe/Berlin", "GB", files) end)
      assert log =~ "TZ says that the time zone is GB, and Home Assistant says Europe/Berlin"

      log = capture_log(fn -> Clock.compare("Europe/Berlin", "", files) end)

      assert log =~
               "There is no variable TZ, and Home Assistant says that the time zone is Europe/Berlin"
    end

    test "success: nothing is in the log when it is the same one, or when Home Assistant does not say it",
         %{files: files} do
      log =
        capture_log(fn ->
          for {theirs, set} <- [
                {"Asia/Hovd", "Asia/Hovd"},
                {nil, "Asia/Hovd"},
                {"Asia/Hovd", ":Asia/Hovd"}
              ],
              do: assert(Clock.compare(theirs, set, files) == :ok)
        end)

      refute log =~ "Hovd"
    end
  end

  # As in the files of a computer, where one zone can have several names.
  defp files(%{tmp_dir: folder}) do
    london = "TZif2 ...\nGMT0BST,M3.5.0/1,M10.5.0\n"

    TestFolder.write(folder, %{
      "Europe/London" => london,
      "GB" => london,
      "Europe/Berlin" => "TZif2 ...\nCET-1CEST,M3.5.0,M10.5.0/3\n",
      "Asia/Hovd" => "TZif2 ...\n<+07>-7\n",
      "UTC" => "TZif2 ...\nUTC0\n",
      "here" => london
    })

    %{files: %{here: Path.join(folder, "here"), zones: folder}}
  end
end
