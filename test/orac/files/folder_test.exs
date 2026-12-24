defmodule Orac.Files.FolderTest do
  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.{Folder, Mistake}

  @moduletag :tmp_dir

  defp write(folder, files) do
    for {path, text} <- files do
      file = Path.join(folder, path)
      File.mkdir_p!(Path.dirname(file))
      File.write!(file, text)
    end
  end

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

  test "success: an empty folder has no files", %{tmp_dir: folder} do
    assert Folder.read(folder) == {:ok, %{}}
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
end
