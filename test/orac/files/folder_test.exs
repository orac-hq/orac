defmodule Orac.Files.FolderTest do
  use ExUnit.Case, async: true

  import Orac.TestFolder

  alias Orac.Files
  alias Orac.Files.{Folder, Mistake}

  @moduletag :tmp_dir

  @lamp "home/loft/lamp.device"
  @light "type: light\nentity: light.loft\n"

  test "success: every file of Orac comes with its path, and no other file does", %{
    tmp_dir: folder
  } do
    write(folder, %{
      "home/home.location" => "name: Our House\n",
      "home/Guest Room/lamp.device" => "type: light\n",
      "meta/types/my-tv.DEVICE" => "type: tv\n",
      "README.md" => "# My house\n",
      "home/loft/lamp.device~" => "an old copy",
      "home/.DS_Store" => "from a Mac",
      ".git/home/loft/lamp.device" => "from git"
    })

    assert Folder.read(folder) ==
             {:ok,
              %{
                "home/home.location" => "name: Our House\n",
                "home/Guest Room/lamp.device" => "type: light\n",
                "meta/types/my-tv.DEVICE" => "type: tv\n"
              }}
  end

  describe "one file" do
    test "success: it is the text of its path", %{tmp_dir: folder} do
      write(folder, "home/loft/lamp.device", "type: light\n")
      assert Folder.read(folder, "home/loft/lamp.device") == {:ok, "type: light\n"}
    end

    test "failure: one that is not there, and a folder", %{tmp_dir: folder} do
      write(folder, "home/loft.device/lamp.device", "")
      assert Folder.read(folder, "home/loft/lamp.device") == {:error, :enoent}
      assert Folder.read(folder, "home/loft.device") == {:error, :enoent}
    end

    test "failure: a path that leads out of the folder, or to something else", %{tmp_dir: folder} do
      write(folder, "secret.device", "")
      write(folder, "config/notes.txt", "")

      for path <- ["../secret.device", "notes.txt", ".secret.device", "home//lamp.device"],
          do: assert(Folder.read(Path.join(folder, "config"), path) == {:error, :outside})
    end
  end

  describe "a folder" do
    test "success: Orac may write there, also while it is not there yet", %{tmp_dir: folder} do
      assert Folder.writable?(folder)
      assert Folder.writable?(Path.join(folder, "config/home"))
    end

    test "failure: where nobody may write, it says so", %{tmp_dir: folder} do
      read_only(folder)
      refute Folder.writable?(folder)
      refute Folder.writable?(Path.join(folder, "config"))
    end
  end

  test "success: an empty folder has no files", %{tmp_dir: folder} do
    assert Folder.read(folder) == {:ok, %{}}
    assert Folder.empty?(folder)
    assert Folder.empty?(Path.join(folder, "not-there"))

    write(folder, ".DS_Store", "")
    assert Folder.empty?(folder)

    write(folder, "home/notes.txt", "Buy bulbs.")
    refute Folder.empty?(folder)
  end

  test "success: a room can be a link to another place", %{tmp_dir: folder} do
    write(folder, %{"elsewhere/lamp.device" => "type: light\n"})
    File.mkdir_p!(Path.join(folder, "config/home"))
    File.ln_s!(Path.join(folder, "elsewhere"), Path.join(folder, "config/home/loft"))

    assert Folder.read(Path.join(folder, "config")) ==
             {:ok, %{"home/loft/lamp.device" => "type: light\n"}}
  end

  test "success: a link that leads back to its own folder has an end", %{tmp_dir: folder} do
    write(folder, %{"home/loft/lamp.device" => "type: light\n"})
    File.ln_s!(folder, Path.join(folder, "home/loft/again"))

    assert {:ok, %{"home/loft/lamp.device" => "type: light\n"}} = Folder.read(folder)
  end

  test "failure: with no folder, the answer says so", %{tmp_dir: folder} do
    assert Folder.read(Path.join(folder, "not-there")) == {:error, :enoent}
  end

  test "failure: what nobody can read has a message with its place", %{tmp_dir: folder} do
    write(folder, %{
      "home/loft/film.orac" => String.duplicate("-", 100_001),
      "home/attic/lamp.device" => "type: light\n"
    })

    File.ln_s!("nowhere", Path.join(folder, "home/loft/lamp.device"))
    File.chmod!(Path.join(folder, "home/attic"), 0o000)
    on_exit(fn -> File.chmod!(Path.join(folder, "home/attic"), 0o700) end)

    {:ok, files} = Folder.read(folder)
    {_houses, mistakes} = Files.read(files)

    assert Enum.map(mistakes, &Mistake.message/1) == [
             "attic: Orac cannot read this: permission denied",
             "loft/film.orac: Orac cannot read this: file too large",
             "loft/lamp.device: Orac cannot read this: no such file or directory"
           ]
  end

  describe "a new file" do
    test "success: it is there as a whole, with the folders that it needs", %{tmp_dir: folder} do
      config = Path.join(folder, "config")
      assert Folder.create(config, "home/loft/lamp.device", @light) == :ok
      assert Folder.read(config) == {:ok, %{"home/loft/lamp.device" => @light}}
      assert File.ls!(Path.join(config, "home/loft")) == ["lamp.device"]
    end

    # On Docker, Orac is root. In a test, one user makes everything, so this is what Orac asks the disk for.
    test "invariant: the file and each new folder get the owner of the folder around them", %{
      tmp_dir: folder
    } do
      %{uid: user, gid: group} = File.stat!(folder)
      create = fn -> assert Folder.create(folder, @lamp, @light) == :ok end

      new =
        for one <- ["home", "home/loft", "home/loft/.lamp.device.new"],
            file = Path.join(folder, one),
            step <- [{:owner, file, user}, {:group, file, group}],
            do: step

      assert on_disk([:owner, :group, :named], create) ==
               new ++ [{:named, Path.join(folder, @lamp)}]
    end

    test "failure: it writes over no file", %{tmp_dir: folder} do
      write(folder, @lamp, @light)
      assert Folder.create(folder, @lamp, "type: switch\n") == {:error, :exists}
      assert Folder.read(folder) == {:ok, %{@lamp => @light}}
      assert File.ls!(Path.join(folder, "home/loft")) == ["lamp.device"]
    end

    test "failure: a text that is too long to read again stays out", %{tmp_dir: folder} do
      write(folder, @lamp, @light)
      long = String.duplicate("-", 100_001)
      assert Folder.create(folder, "home/loft/film.orac", long) == {:error, :efbig}
      assert Folder.change(folder, @lamp, long, Folder.mark(@light)) == {:error, :efbig}
      assert Folder.read(folder) == {:ok, %{@lamp => @light}}
    end

    test "failure: where nobody can write, nothing changes", %{tmp_dir: folder} do
      write(folder, @lamp, @light)
      room = Path.join(folder, "home/loft")
      File.chmod!(room, 0o500)
      on_exit(fn -> File.chmod!(room, 0o700) end)

      assert Folder.create(folder, "home/loft/heater.device", @light) == {:error, :read_only}
      assert Folder.create(folder, "home/loft/more/heater.device", @light) == {:error, :read_only}

      assert Folder.change(folder, @lamp, "type: switch\n", Folder.mark(@light)) ==
               {:error, :read_only}

      assert Folder.delete(folder, @lamp, Folder.mark(@light)) == {:error, :read_only}
      assert Folder.move(folder, @lamp, "home/attic/lamp.device") == {:error, :read_only}
      assert Folder.read(folder) == {:ok, %{@lamp => @light}}
    end
  end

  describe "another text" do
    test "success: it takes the place of the text that a person has read", %{tmp_dir: folder} do
      write(folder, @lamp, @light)
      assert Folder.change(folder, @lamp, "type: switch\n", Folder.mark(@light)) == :ok
      assert Folder.read(folder) == {:ok, %{@lamp => "type: switch\n"}}
      assert File.ls!(Path.join(folder, "home/loft")) == ["lamp.device"]
    end

    test "failure: a text that nobody has read stays", %{tmp_dir: folder} do
      write(folder, @lamp, @light)

      for path <- [@lamp, "home/loft/gone.device"] do
        assert Folder.change(folder, path, "type: tv\n", Folder.mark("")) == {:error, :changed}
        assert Folder.delete(folder, path, Folder.mark("")) == {:error, :changed}
      end

      assert Folder.read(folder) == {:ok, %{@lamp => @light}}
    end

    # Here the draft is a pipe, so Orac writes it only as fast as another program reads it. That one saves the file after the
    # first letters. Its whole path is here, because the one process of Erlang that could look for it waits for the pipe.
    test "failure: a text that a person saves while Orac writes stays", %{tmp_dir: folder} do
      write(folder, @lamp, @light)

      [file, draft] =
        for name <- ~w(lamp.device .lamp.device.new), do: "#{folder}/home/loft/#{name}"

      {_says, 0} = System.cmd("mkfifo", [draft])
      saves = ~S({ head -c 1; echo "type: switch" > "$0"; cat; } < "$1" > /dev/null)
      person = Task.async(fn -> System.cmd("/bin/sh", ["-c", saves, file, draft]) end)

      longer = String.duplicate("# A note\n", 10_000)
      assert Folder.change(folder, @lamp, longer, Folder.mark(@light)) == {:error, :changed}
      assert Task.await(person) == {"", 0}
      assert Folder.read(folder) == {:ok, %{@lamp => "type: switch\n"}}
    end

    test "success: the file keeps its rights", %{tmp_dir: folder} do
      write(folder, @lamp, @light)
      file = Path.join(folder, @lamp)
      File.chmod!(file, 0o640)
      :ok = Folder.change(folder, @lamp, "type: switch\n", Folder.mark(@light))
      assert Bitwise.band(File.stat!(file).mode, 0o777) == 0o640
    end

    test "invariant: the file keeps its owner", %{tmp_dir: folder} do
      write(folder, @lamp, @light)
      %{uid: user, gid: group} = File.stat!(Path.join(folder, @lamp))
      change = &Folder.change(folder, @lamp, "type: switch\n", &1)
      draft = Path.join(folder, "home/loft/.lamp.device.new")

      assert on_disk([:owner, :group], fn -> assert change.(Folder.mark(@light)) == :ok end) ==
               [{:owner, draft, user}, {:group, draft, group}]
    end

    test "success: a file that is a link stays one", %{tmp_dir: folder} do
      write(folder, "elsewhere/lamp.device", @light)
      File.mkdir_p!(Path.join(folder, "home/loft"))
      File.ln_s!("../../elsewhere/lamp.device", Path.join(folder, @lamp))

      assert Folder.change(folder, @lamp, "type: switch\n", Folder.mark(@light)) == :ok
      assert File.read!(Path.join(folder, "elsewhere/lamp.device")) == "type: switch\n"
      assert File.read_link!(Path.join(folder, @lamp)) == "../../elsewhere/lamp.device"

      # From another folder, this link could lead nowhere.
      assert Folder.move(folder, @lamp, "home/attic/lamp.device") == {:error, :outside}
    end
  end

  test "success: a file goes away, and another one gets a new place", %{tmp_dir: folder} do
    write(folder, %{@lamp => @light, "home/loft/lamp.orac" => "On\n"})
    assert Folder.delete(folder, "home/loft/lamp.orac", Folder.mark("On\n")) == :ok
    assert Folder.move(folder, @lamp, "home/attic/lamp.device") == :ok
    assert Folder.read(folder) == {:ok, %{"home/attic/lamp.device" => @light}}
  end

  test "success: the names of files go to the disk with each folder on the way, also behind a link",
       %{tmp_dir: tmp} do
    folder = Path.join(tmp, "config")
    write(tmp, "elsewhere/fan.device", @light)
    write(folder, "home/loft/lamp.device", @light)
    write(folder, "home/den/tv.device", @light)
    File.ln_s!(Path.join(tmp, "elsewhere/fan.device"), Path.join(folder, "home/den/fan.device"))

    paths = ["home/loft/lamp.device", "home/den/tv.device", "home/den/fan.device"]
    kept = on_disk([:kept], fn -> assert Folder.keep_names(folder, paths) == :ok end)

    places = for one <- ["", "home", "home/loft", "home/den"], do: Path.join(folder, one)
    elsewhere = Path.join(tmp, "elsewhere")
    assert Enum.sort(kept) == Enum.sort(for one <- [elsewhere | places], do: {:kept, one})
  end

  test "failure: the names in a folder that is gone cannot go to the disk", %{tmp_dir: folder} do
    assert Folder.keep_names(folder, ["home/loft/lamp.device"]) == {:error, :enoent}
  end

  test "failure: a file that moves writes over no other one", %{tmp_dir: folder} do
    files = %{@lamp => @light, "home/attic/lamp.device" => "type: switch\n"}
    write(folder, files)
    assert Folder.move(folder, @lamp, "home/attic/lamp.device") == {:error, :exists}
    assert Folder.move(folder, "home/loft/gone.device", @lamp) == {:error, :enoent}
    assert Folder.read(folder) == {:ok, files}
  end

  # Some network drives give a file no second name, and then Orac has another way to move it. No disk gives a folder a second name, so
  # a folder with the name of a file goes that way here. The disk itself would put it in the place of the empty one.
  test "failure: on a disk that gives no second names, a move writes over nothing either", %{
    tmp_dir: folder
  } do
    [old, taken, free] = for room <- ~w(loft attic den), do: "home/#{room}/lamp.device"
    for path <- [old, taken], do: File.mkdir_p!(Path.join(folder, path))
    there? = &File.dir?(Path.join(folder, &1))

    assert Folder.move(folder, old, taken) == {:error, :exists}
    assert Enum.map([old, taken], there?) == [true, true]
    assert Folder.move(folder, old, free) == :ok
    assert Enum.map([old, free], there?) == [false, true]
  end

  # A name can come from a page, and a page can be somebody who tries things.
  test "invariant: nothing outside the folder changes, and no file that is not Orac's", %{
    tmp_dir: folder
  } do
    write(folder, %{"secret.device" => @light, "config/home/notes.txt" => "mine"})
    config = Path.join(folder, "config")
    mark = Folder.mark(@light)

    for path <- [
          "../secret.device",
          "home/../../secret.device",
          Path.join(folder, "secret.device"),
          "home/.hidden/lamp.device",
          "home//lamp.device",
          "home/notes.txt",
          "home/loft/\0.device",
          ""
        ] do
      assert Folder.create(config, path, @light) == {:error, :outside}
      assert Folder.change(config, path, "type: tv\n", mark) == {:error, :outside}
      assert Folder.delete(config, path, mark) == {:error, :outside}
      assert Folder.move(config, path, @lamp) == {:error, :outside}
    end

    assert File.read!(Path.join(folder, "secret.device")) == @light

    assert Path.wildcard(config <> "/**", match_dot: true)
           |> Enum.reject(&File.dir?/1)
           |> Enum.map(&Path.basename/1) == ["notes.txt"]
  end
end
