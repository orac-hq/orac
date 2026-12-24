defmodule Orac.House.OnSinceTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.House.OnSince

  @moduletag :tmp_dir

  @moments %{
    "switch.barn_blanket" => ~U[2026-02-03 19:30:00.123456Z],
    "light.barn_ceiling" => ~U[2026-02-03 18:00:00Z]
  }

  setup %{test: test, tmp_dir: folder} do
    %{name: test, kept: [name: test, file: Path.join(folder, "on_since.json")]}
  end

  test "success: before anything was on, there is no file, and there are no moments", context do
    start_supervised!({OnSince, context.kept})
    assert OnSince.all(context.name) == %{}
  end

  test "success: the moments are the same after a new start of Orac", context do
    start_supervised!({OnSince, context.kept})
    :ok = OnSince.keep(context.name, %{"switch.barn_blanket" => ~U[2026-02-03 12:00:00Z]})
    :ok = OnSince.keep(context.name, @moments)
    start_again(context.kept)
    assert OnSince.all(context.name) == @moments
  end

  for {what, text} <- [
        {"half a file", ~s({"switch.barn_blanket":"2026-02)},
        {"no moment", ~s({"switch.barn_blanket":"this evening"})},
        {"a number", ~s({"switch.barn_blanket":1770147000})},
        {"a list", ~s(["switch.barn_blanket"])},
        {"nothing", ""}
      ] do
    test "failure: with #{what} in it, the log says so, and nothing is in the way of the next moment",
         context do
      File.write!(context.kept[:file], unquote(text))

      log =
        capture_log(fn ->
          start_supervised!({OnSince, context.kept})
          assert OnSince.all(context.name) == %{}
        end)

      assert log =~ "[error] Orac cannot read since when each thing is on"

      :ok = OnSince.keep(context.name, @moments)
      start_again(context.kept)
      assert OnSince.all(context.name) == @moments
    end
  end

  test "failure: when the disk takes nothing, the log says so, and Orac knows the moments until it stops",
       context do
    # A folder is where the draft of the file has to go.
    File.mkdir_p!(context.kept[:file] <> ".new")

    log =
      capture_log(fn ->
        start_supervised!({OnSince, context.kept})
        :ok = OnSince.keep(context.name, @moments)
        assert OnSince.all(context.name) == @moments
      end)

    assert log =~ "[error] Orac cannot write down since when each thing is on"
  end

  defp start_again(kept) do
    stop_supervised!(OnSince)
    start_supervised!({OnSince, kept})
  end
end
