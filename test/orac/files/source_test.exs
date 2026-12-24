defmodule Orac.Files.SourceTest do
  use ExUnit.Case, async: true

  alias Orac.Files.{Mistake, Source}

  # The kind and the id of each file, and the messages.
  defp all(paths) do
    {sources, mistakes} = Source.all(Map.new(paths, &{&1, ""}))
    {for(source <- sources, do: {source.kind, source.id}), Enum.map(mistakes, &Mistake.message/1)}
  end

  test "success: the path of a file is its id, and capitals and spaces make no difference" do
    paths = [
      "home/Guest Room/Reading Lamp.device",
      "home/guest-room/tree.DEVICE",
      "home/lights.device"
    ]

    assert all(paths) ==
             {[
                device: "home/guest-room/reading-lamp",
                device: "home/guest-room/tree",
                device: "home/lights"
              ], []}
  end

  test "success: a panel with the name of its folder is the one of the room or the house" do
    assert all(["home/home.orac", "home/loft/loft.orac", "home/loft/lamp.orac"]) ==
             {[panel: "home", panel: "home/loft/lamp", panel: "home/loft"], []}
  end

  test "success: the folder types has the types and their panels" do
    assert all(["types/my-tv.device", "Types/my-tv.orac"]) ==
             {[type_panel: "my-tv", type: "my-tv"], []}
  end

  test "success: a file that is none of ours makes no message" do
    paths = [
      "README.md",
      "home/.DS_Store",
      "home/loft/._lamp.device",
      ".git/home/loft/lamp.device",
      "home/loft/lamp.device~",
      "home/loft/.device"
    ]

    assert all(paths) == {[], []}
  end

  for {path, says} <- [
        {"lamp.device",
         "lamp.device: put this file into the folder of a room, eg home/living-room"},
        {"home/loft/new/lamp.device",
         "loft/new/lamp.device: the folder of a room has no folders in it, so put this file one folder up"},
        {"home/loft/off.device",
         "loft/off.device: Off is the tile that turns the room off, so give this file another name"},
        {"home/loft/!!.device",
         "loft/!!.device: give this file and its folders a name with letters"},
        {"home/loft/attic.room", "loft/attic.room: call this file loft.room, as its folder"},
        {"home/loft.room", "loft.room: put this file into the folder of its room"},
        {"home/house.location", "house.location: call this file home.location, as its folder"},
        {"home/loft/home.location",
         "loft/home.location: put this file beside the folders of the rooms"},
        {"types/tvs/lg.device",
         "types/tvs/lg.device: the folder types has only types and their panels, and no other folders"},
        {"types/watch.activity",
         "types/watch.activity: the folder types has only types and their panels, and no other folders"},
        {<<"home/k", 0xFC, "che/lamp.device">>,
         "k\uFFFDche/lamp.device: give this file and its folders a name in plain letters"}
      ] do
    test "failure: a file in a wrong place says where it goes: #{inspect(path)}" do
      assert all([unquote(path)]) == {[], [unquote(says)]}
    end
  end

  test "failure: a text that is not UTF-8 cannot be read" do
    {sources, [mistake]} = Source.all(%{"home/loft/lamp.device" => <<"name: K", 0xFC, "che">>})

    assert sources == []
    assert Mistake.message(mistake) == "loft/lamp.device: save this file as UTF-8"
  end

  test "failure: of two files with one name, the first one counts" do
    assert all(["home/loft/watch.activity", "home/loft/watch.device", "home/loft/Watch.orac"]) ==
             {[panel: "home/loft/watch", activity: "home/loft/watch"],
              [
                "loft/watch.device: loft/watch.activity has this name already, so give this file another one"
              ]}
  end

  test "failure: a thing beside the rooms cannot have the name of a room" do
    assert all(["home/loft.device", "home/loft/lamp.device"]) ==
             {[device: "home/loft/lamp"],
              ["loft.device: the room loft has this name already, so give this file another one"]}
  end
end
