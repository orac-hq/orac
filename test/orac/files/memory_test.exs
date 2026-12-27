defmodule Orac.Files.MemoryTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.Files.{Folder, Memory}

  @moduletag :tmp_dir

  @text "area: Loft\n"
  @memory %Memory{
    own: %{"home/loft/loft.room" => Folder.mark(@text)},
    rooms: %{"loft" => "home/loft"},
    things: %{
      "1" => %{entity: "light.loft_lamp", area: "loft"},
      "2" => %{entity: "switch.garden", area: nil}
    }
  }

  test "success: Orac reads again what it wrote, and nobody else can", %{tmp_dir: folder} do
    file = Path.join(folder, "data/files.json")
    assert Memory.read(file) == %Memory{}
    assert Memory.write(@memory, file) == :ok
    assert Memory.read(file) == @memory
    assert Bitwise.band(File.stat!(file).mode, 0o777) == 0o600
  end

  test "failure: a file that nobody can read is an empty memory, and the log says so", %{
    tmp_dir: folder
  } do
    file = Path.join(folder, "files.json")

    for text <- ["", "{\"own\": {}}", "[]"] do
      File.write!(file, text)
      log = capture_log(fn -> assert Memory.read(file) == %Memory{} end)
      assert log =~ "Orac cannot read what it remembers of the files of the house"
      assert log =~ file
    end
  end

  test "failure: on a disk that takes nothing, Orac goes on, and the log says so", %{
    tmp_dir: folder
  } do
    File.write!(Path.join(folder, "data"), "a file and no folder")

    log =
      capture_log(fn ->
        assert Memory.write(@memory, Path.join(folder, "data/files.json")) == :error
      end)

    assert log =~ "Orac cannot write down what it remembers of the files of the house"
  end

  test "success: a file is of Orac until somebody changes one letter" do
    assert Memory.own?(@memory, "home/loft/loft.room", @text)
    refute Memory.own?(@memory, "home/loft/loft.room", "area: loft\n")
    refute Memory.own?(@memory, "home/attic/attic.room", @text)
  end
end
