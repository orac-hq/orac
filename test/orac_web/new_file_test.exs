defmodule OracWeb.NewFileTest do
  use ExUnit.Case, async: true

  import Orac.TestFolder
  import Orac.TestInventory

  alias Orac.{Editor, TestFiles}
  alias OracWeb.{FileOwner, NewFile}

  @moduletag :tmp_dir

  @files %{
    "home/loft/lamp.device" => "type: light\nentity: light.loft\n",
    "home/loft/kettle.device" => "type: switch\nentity: switch.kettle\n",
    "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.loft\n",
    "home/loft/tv.orac" => "On, Off\n",
    "home/attic/lamp.device" => "type: light\nentity: light.attic\n",
    "home/attic/attic.orac" => "Lamp\n",
    "home/garage/garage.room" => "",
    "meta/types/samsung-tv.orac" => "On, Off\n"
  }

  setup %{tmp_dir: folder} do
    write(folder, @files)
    files = TestFiles.start(folder)
    %{files: files, all: Editor.all(files)}
  end

  describe "what a person can make" do
    for {path, words} <- [
          {"home/loft/lamp.device", ["panel"]},
          {"home/loft/kettle.device", []},
          {"home/loft/tv.device", []},
          {"home/loft", ["panel", "group", "activity"]},
          {"home/attic", ["group"]},
          {"home/garage", []},
          {"home", ["panel", "group", "activity"]},
          {"meta/types/samsung-tv.orac", []},
          {"home/loft/new/desk.device", []}
        ] do
      test "success: on the page of #{path}: #{inspect(words)}", %{files: files, all: all} do
        assert all |> FileOwner.of(unquote(path)) |> NewFile.offers(files) == unquote(words)
      end
    end
  end

  describe "a new file" do
    test "success: a panel has its path from the start, and the text of the standard panel",
         context do
      open = start(context, "home/loft/lamp.device", "panel")
      assert %{what: {:panel, "home/loft/lamp"}, path: "home/loft/lamp.orac"} = open
      assert %{field: "the address", text: "Brightness, Colours\n", mark: nil} = open
    end

    test "success: a group has no path before it has a name", context do
      open = start(context, "home/loft", "group")
      assert %{what: {:group, "home/loft", ""}, path: nil} = open
      assert open.text == "type: group\ndevices: lamp, kettle\n"
    end

    test "success: an activity starts with the TV of the room", context do
      open = start(context, "home/loft", "activity")
      assert %{what: {:activity, "home/loft", ""}, path: nil} = open
      assert open.text =~ "tv: On"
    end

    test "success: an activity for the whole house starts with the rooms that have an Off",
         context do
      open = start(context, "home", "activity")
      assert %{what: {:activity, "home", ""}, path: nil} = open
      assert open.text =~ "- loft: Off\n"
      refute open.text =~ "- attic: Off\n"
    end

    test "success: the panel of a type comes from one of its devices", context do
      open = start(context, "home/loft/lamp.device", "type-panel")
      assert %{what: {:type_panel, "light"}, path: "meta/types/light.orac"} = open
    end

    test "failure: there is none where somebody has made it already", context do
      assert start(context, "home/loft/tv.device", "panel") == nil
      assert start(context, "home/loft/tv.device", "type-panel") == nil
      assert start(context, "home/attic", "panel") == nil
    end

    test "failure: there is none for a word that does not fit the page", context do
      assert start(context, "home/loft/lamp.device", "group") == nil
      assert start(context, "home/loft", "type-panel") == nil
      assert start(context, "home/loft", "secret") == nil
      assert start(context, "home/loft/new/desk.device", "panel") == nil
    end
  end

  describe "a camera that Home Assistant has" do
    setup %{files: files} do
      TestFiles.hear(files, [{"loft", "Loft"}, {"attic", "Attic"}], [
        thing("camera.loft_door", "Loft Door", "loft")
      ])

      :ok
    end

    test "success: a person can make its file on the page of its room", context do
      %{files: files, all: all} = context
      words = fn path -> all |> FileOwner.of(path) |> NewFile.offers(files) end
      assert words.("home/loft") == ["panel", "group", "activity", "camera"]
      for path <- ["home/attic", "home"], do: refute("camera" in words.(path))
    end

    test "success: it starts with the name that it has there, and with no path", context do
      open = start(context, "home/loft", "camera")
      assert %{what: {:camera, "home/loft", "Loft Door"}, path: nil} = open
      assert open.text == "type: camera\nentity: camera.loft_door\n"

      assert %{name: "New camera", room: "Loft", kind: :device, files: []} =
               owner(context, "home/loft", "camera")
    end

    test "failure: with a file in some room, there is none", %{tmp_dir: folder} = context do
      write(folder, "home/attic/door.device", "type: camera\nentity: camera.loft_door\n")
      TestFiles.pass(context.files)
      assert start(context, "home/loft", "camera") == nil
    end
  end

  test "success: the panel of the type of a device is there, or a person can make it", context do
    %{files: files, all: all} = context
    way = fn path -> all |> FileOwner.of(path) |> NewFile.type_panel(all, files) end
    assert way.("home/loft/tv.device") == {:there, "meta/types/samsung-tv.orac"}
    assert way.("home/loft/lamp.device") == :new
    assert way.("home/loft/kettle.device") == nil
    assert way.("home/loft") == nil
  end

  describe "what the page of a new file is about" do
    test "success: a group is new in its room", context do
      assert %{name: "New group", room: "Loft", kind: :group, files: []} =
               owner(context, "home/loft", "group")
    end

    test "success: a panel belongs to its device, beside the other file", context do
      assert %{name: "Lamp", room: "Loft", files: files} =
               owner(context, "home/loft/lamp.device", "panel")

      assert files == ["home/loft/lamp.device", "home/loft/lamp.orac"]
    end

    test "success: the panel of a type belongs to the type", context do
      assert %{name: "light", room: nil, kind: :type, files: ["meta/types/light.orac"]} =
               owner(context, "home/loft/lamp.device", "type-panel")
    end
  end

  defp start(%{files: files, all: all}, path, word),
    do: all |> FileOwner.of(path) |> NewFile.start(word, "the address", files)

  defp owner(%{all: all} = context, path, word),
    do: all |> FileOwner.of(path) |> NewFile.owner(start(context, path, word), all)
end
