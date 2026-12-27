defmodule Orac.House.SinceTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.House.Since

  @moduletag :tmp_dir

  @moments %{
    "switch.barn_blanket" => ~U[2026-02-03 19:30:00.123456Z],
    "light.barn_ceiling" => ~U[2026-02-03 18:00:00Z],
    "media_player.den" => ~U[2026-02-03 19:45:00.654321Z]
  }

  setup %{test: test, tmp_dir: folder} do
    %{name: test, kept: [name: test, file: Path.join(folder, "on_since.json")]}
  end

  test "success: before anything was on, there is no file, and there are no moments", context do
    start_supervised!({Since, context.kept})
    assert Since.all(context.name) == %{}
  end

  test "success: the moments are the same after a new start of Orac", context do
    start_supervised!({Since, context.kept})
    :ok = Since.keep(context.name, %{"switch.barn_blanket" => ~U[2026-02-03 12:00:00Z]})
    :ok = Since.keep(context.name, @moments)
    start_again(context.kept)
    assert Since.all(context.name) == @moments
  end

  for {what, text} <- [
        {"half a file", ~s({"switch.barn_blanket":"2026-02)},
        {"a list", ~s(["switch.barn_blanket"])},
        {"nothing", ""}
      ] do
    test "failure: with #{what} in it, the log says so, and nothing is in the way of the next moment",
         context do
      File.write!(context.kept[:file], unquote(text))

      log =
        capture_log(fn ->
          start_supervised!({Since, context.kept})
          assert Since.all(context.name) == %{}
        end)

      assert log =~ "[error] Orac cannot read the moments since when each thing is on"
      assert File.read!(context.kept[:file] <> ".old") == unquote(text)

      :ok = Since.keep(context.name, @moments)
      start_again(context.kept)
      assert Since.all(context.name) == @moments
    end
  end

  # So the blanket gets no more time because of the entry of another thing.
  for {what, wrong} <- [{"no moment", "this evening"}, {"a number", 1_770_147_000}] do
    test "failure: with #{what} for one thing, those of the others count, and the log says so",
         context do
      entries = Map.put(@moments, "light.loft_lamp", unquote(wrong))
      File.write!(context.kept[:file], Jason.encode!(entries))

      log =
        capture_log(fn ->
          start_supervised!({Since, context.kept})
          assert Since.all(context.name) == @moments
        end)

      assert log =~ "[error] Orac cannot read 1 of the moments since when each thing is on"
    end
  end

  test "failure: when the disk takes nothing, the log says so, and Orac knows the moments until it stops",
       context do
    # A folder is where the draft of the file has to go.
    File.mkdir_p!(context.kept[:file] <> ".new")

    log =
      capture_log(fn ->
        start_supervised!({Since, context.kept})
        :ok = Since.keep(context.name, @moments)
        assert Since.all(context.name) == @moments
      end)

    assert log =~ "[error] Orac cannot write down since when each thing is on"
  end

  defp start_again(kept) do
    stop_supervised!(Since)
    start_supervised!({Since, kept})
  end
end
