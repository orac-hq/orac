defmodule Orac.PrivateFileTest do
  use ExUnit.Case, async: true

  alias Orac.PrivateFile

  @moduletag :tmp_dir

  test "success: the new text is in the file, and only its user can read it", %{tmp_dir: folder} do
    file = Path.join([folder, "data", "alarms.json"])
    assert PrivateFile.write!(file, "one") == :ok
    assert PrivateFile.write!(file, ["two", " and three"]) == :ok

    assert File.read!(file) == "two and three"
    assert Bitwise.band(File.stat!(file).mode, 0o777) == 0o600
    assert File.ls!(Path.dirname(file)) == ["alarms.json"]
  end

  # No test can take the power away. So this one looks at the order: after its new name, the folder goes to the disk. Without
  # that, a power cut right after "Alarm set" takes the alarm away.
  test "invariant: when it is done, the name of the file is on the disk too", %{tmp_dir: folder} do
    file = Path.join(folder, "alarms.json")

    writer =
      Task.async(fn ->
        receive do
          :write -> PrivateFile.write!(file, "seven")
        end
      end)

    session = :trace.session_create(:orac_private_file, self(), [])

    for {name, arity} <- [rename: 2, sync: 1],
        do: :trace.function(session, {:file, name, arity}, true, [])

    :trace.process(session, writer.pid, true, [:call])
    send(writer.pid, :write)
    assert Task.await(writer) == :ok

    assert_receive {:trace, _writer, :call, {:file, first, _files}}
    assert_receive {:trace, _writer, :call, {:file, second, _folder}}
    assert [first, second] == [:rename, :sync]
    :trace.session_destroy(session)
  end

  test "failure: a folder that takes no file is an error with the reason", %{tmp_dir: folder} do
    file = Path.join(folder, "a file")
    File.write!(file, "")

    assert_raise File.Error, ~r/could not make directory \(with -p\) .*a file/, fn ->
      PrivateFile.write!(Path.join(file, "alarms.json"), "seven")
    end
  end
end
