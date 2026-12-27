defmodule Orac.PrivateFileTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.{PrivateFile, TestFolder}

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

  test "failure: where Orac goes on without the file, the log has the sentence and the reason", %{
    tmp_dir: folder
  } do
    file = Path.join(folder, "a file")
    write = &PrivateFile.write(&1, "seven", "Orac cannot write the alarms down.")
    assert write.(file) == :ok

    log = capture_log(fn -> assert write.(Path.join(file, "alarms.json")) == :error end)

    assert log =~
             ~r/Orac cannot write the alarms down\. could not make directory \(with -p\) .*a file/

    assert File.read!(file) == "seven"
  end

  describe "what a file says" do
    setup %{tmp_dir: folder} do
      %{on_disk: Path.join(folder, "numbers")}
    end

    test "success: with no file yet, it says nothing, and that is no trouble", %{on_disk: file} do
      {numbers, log} = with_log(fn -> read(file) end)
      assert numbers == []
      # The log has the lines of each other test that runs at the same moment.
      refute log =~ file
    end

    test "success: a text that is right counts", %{on_disk: file} do
      PrivateFile.write!(file, "7 8 9")
      assert read(file) == [7, 8, 9]
    end

    test "failure: a text that Orac did not write gets another name", %{on_disk: file} do
      File.write!(file, "")
      {numbers, log} = with_log(fn -> read(file) end)
      assert numbers == []

      assert log =~
               "Orac cannot read the numbers, so there is none. #{file}: Orac did not write this text. " <>
                 "The file is now #{file}.old"

      assert File.ls!(Path.dirname(file)) == ["numbers.old"]
    end

    test "failure: when some entries are wrong, the others count, and the text has a copy", %{
      on_disk: file
    } do
      File.write!(file, "7 eight 9")
      {numbers, log} = with_log(fn -> read(file) end)
      assert numbers == [7, 9]

      assert log =~
               "Orac cannot read 1 of the numbers. #{file}: The whole text is now also in #{file}.old"

      for text <- [file, file <> ".old"], do: assert(File.read!(text) == "7 eight 9")
    end

    test "failure: in a folder that takes nothing, the text stays, and the log says so", %{
      on_disk: file,
      tmp_dir: folder
    } do
      other = file <> "-too"
      File.write!(file, "")
      File.write!(other, "seven")
      TestFolder.read_only(folder)

      log = capture_log(fn -> for file <- [file, other], do: assert(read(file) == []) end)
      assert log =~ "#{file}: Orac did not write this text. It stays where it is: permission"
      assert log =~ "#{other}: There is no copy of the text: permission denied"
      assert Enum.sort(File.ls!(folder)) == ["numbers", "numbers-too"]
    end

    defp read(file),
      do: PrivateFile.read(file, &numbers/1, [], {"the numbers", "there is none"})

    # Eg "7 8 9".
    defp numbers(""), do: :error

    defp numbers(text) do
      words = String.split(text)
      numbers = for word <- words, {number, ""} <- [Integer.parse(word)], do: number
      {:ok, numbers, length(words) - length(numbers)}
    end
  end
end
