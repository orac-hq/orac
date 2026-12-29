defmodule OracWeb.SignedOutTest do
  # The folder of Orac is a setting of the whole app.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias OracWeb.SignedOut

  @moduletag :tmp_dir

  setup %{tmp_dir: folder} do
    before = Application.fetch_env!(:orac, :data)
    Application.put_env(:orac, :data, folder)
    on_exit(fn -> Application.put_env(:orac, :data, before) end)
  end

  test "success: a sign-in has ended after `Sign out`, and no other one has" do
    refute SignedOut.has?("signed-in-1")
    SignedOut.add("signed-in-1", 2_000, 1_000)
    assert SignedOut.has?("signed-in-1")
    refute SignedOut.has?("signed-in-2")
  end

  test "success: Orac forgets a sign-in when its cookies are too old by themselves", %{
    tmp_dir: folder
  } do
    SignedOut.add("signed-in-1", 2_000, 1_000)
    SignedOut.add("signed-in-2", 2_001, 1_001)
    SignedOut.add("signed-in-3", 5_000, 2_000)
    kept = folder |> Path.join("signed_out") |> File.ls!() |> Enum.sort()
    assert kept == ["signed-in-2", "signed-in-3"]
  end

  # A folder in its place is such a file.
  test "failure: a sign-in whose file Orac cannot read has ended too", %{tmp_dir: folder} do
    folder |> Path.join("signed_out/signed-in-1") |> File.mkdir_p!()
    assert SignedOut.has?("signed-in-1")
  end

  test "failure: with a disk that takes nothing, the log says so", %{tmp_dir: folder} do
    folder |> Path.join("signed_out") |> File.write!("no folder")
    log = capture_log(fn -> SignedOut.add("signed-in-1", 2_000, 1_000) end)
    assert log =~ "Orac cannot write down that somebody has signed out"
  end
end
