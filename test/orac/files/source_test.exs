defmodule Orac.Files.SourceTest do
  use ExUnit.Case, async: true

  alias Orac.Files.{Mistake, Source}

  # The kind and the id of each file, and the messages.
  defp all(paths) do
    {sources, _lost, mistakes} = Source.all(Map.new(paths, &{&1, ""}))
    {for(source <- sources, do: {source.kind, source.id}), Enum.map(mistakes, &Mistake.message/1)}
  end

  test "success: the path of a file is its id, and capitals and spaces make no difference" do
    paths = [
      "home/Guest Room/Reading Lamp.device",
      "home/guest-room/tree.DEVICE"
    ]

    assert all(paths) ==
             {[device: "home/guest-room/reading-lamp", device: "home/guest-room/tree"], []}
  end

  test "success: an id has none of the folders that Orac keeps for itself" do
    paths = [
      "home/Activities/good-night.activity",
      "home/activities/off.activity",
      "home/anywhere/blankets.device",
      "home/anywhere/blankets.orac",
      "home/loft/activities/watch-tv.activity",
      "home/loft/activities/watch-tv.orac"
    ]

    assert all(paths) ==
             {[
                activity: "home/good-night",
                activity: "home/off",
                device: "home/blankets",
                panel: "home/blankets",
                activity: "home/loft/watch-tv",
                activity_panel: "home/loft/watch-tv"
              ], []}
  end

  for {kind, id, path} <- [
        {:device, "home/loft/lamp", "home/loft/lamp"},
        {:device, "home/blankets", "home/anywhere/blankets"},
        {:activity, "home/loft/watch-tv", "home/loft/activities/watch-tv"},
        {:activity, "home/good-night", "home/activities/good-night"}
      ] do
    test "invariant: the path #{path} and the id #{id} name the same thing" do
      assert Source.path(unquote(kind), unquote(id)) == unquote(path)
      assert Source.id(unquote(path)) == unquote(id)
      assert Source.id(unquote(id)) == unquote(id)
    end
  end

  test "success: a type has its path in meta/types" do
    assert Source.path(:type, "my-tv") == "meta/types/my-tv"
  end

  test "success: a panel with the name of its folder is the one of the room or the house" do
    assert all(["home/home.orac", "home/loft/loft.orac", "home/loft/lamp.orac"]) ==
             {[panel: "home", panel: "home/loft/lamp", panel: "home/loft"], []}
  end

  test "success: the folder meta/types has the types and their panels" do
    assert all(["meta/types/my-tv.device", "Meta/Types/my-tv.orac"]) ==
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

  @in_no_room "put this file into the folder of its room, or into the folder anywhere if it belongs to the whole house"
  @no_activity "put this file into the folder activities of its room or of the house"
  @only_types "put types and their panels into meta/types, and nothing else into meta"

  for {path, says} <- [
        {"lamp.device",
         "lamp.device: put this file into the folder of a room, eg home/living-room"},
        {"home/lamp.device", "lamp.device: " <> @in_no_room},
        {"home/activities/lamp.device", "activities/lamp.device: " <> @in_no_room},
        {"home/loft/activities/lamp.device", "loft/activities/lamp.device: " <> @in_no_room},
        {"home/loft/new/lamp.device", "loft/new/lamp.device: " <> @in_no_room},
        {"home/loft/off.device",
         "loft/off.device: Off is the tile that turns the room off, so give this file another name"},
        {"home/loft/!!.device",
         "loft/!!.device: give this file and its folders a name with letters"},
        {"watch.activity",
         "watch.activity: put this file into the folder activities of a room, eg home/living-room/activities"},
        {"home/watch.activity", "watch.activity: " <> @no_activity},
        {"home/loft/watch.activity", "loft/watch.activity: " <> @no_activity},
        {"home/anywhere/watch.activity", "anywhere/watch.activity: " <> @no_activity},
        {"home/anywhere/activities/watch.activity",
         "anywhere/activities/watch.activity: " <> @no_activity},
        {"home/loft/activities/off.activity",
         "loft/activities/off.activity: Off is the tile that turns the room off, so give this file another name"},
        {"home/loft/activities/off.device",
         "loft/activities/off.device: Off is the tile that turns the room off, so give this file another name"},
        {"home/blankets.orac",
         "blankets.orac: put this file beside its device or its activity, or into the folder of its room"},
        {"home/loft/attic.room", "loft/attic.room: call this file loft.room, as its folder"},
        {"home/loft.room", "loft.room: put this file into the folder of its room"},
        {"home/anywhere/anywhere.room",
         "anywhere/anywhere.room: Orac keeps the name anywhere for itself. Give this folder and this file another name, and add the line area: Anywhere"},
        {"home/house.location", "house.location: call this file home.location, as its folder"},
        {"home/loft/home.location",
         "loft/home.location: put this file beside the folders of the rooms"},
        {"types/lg.device", "lg.device: put types and their panels into meta/types"},
        {"types/lg.orac", "lg.orac: put types and their panels into meta/types"},
        {"meta/lg.device", "meta/lg.device: " <> @only_types},
        {"meta/types/tvs/lg.device", "meta/types/tvs/lg.device: " <> @only_types},
        {"meta/types/watch.activity", "meta/types/watch.activity: " <> @only_types},
        {<<"home/k", 0xFC, "che/lamp.device">>,
         "k\uFFFDche/lamp.device: give this file and its folders a name in plain letters"}
      ] do
    test "failure: a file in a wrong place says where it goes: #{inspect(path)}" do
      assert all([unquote(path)]) == {[], [unquote(says)]}
    end
  end

  test "failure: a text that is not UTF-8 counts for nothing, but its path says what it is" do
    {sources, [lost], [mistake]} =
      Source.all(%{"home/loft/lamp.device" => <<"name: K", 0xFC, "che">>})

    assert sources == []

    assert %{kind: :device, id: "home/loft/lamp", text: "name: K\uFFFDche", readable?: false} =
             lost

    assert Mistake.message(mistake) == "loft/lamp.device: save this file as UTF-8"
  end

  test "failure: a file that the disk does not give keeps its name, and a folder is no thing" do
    files = %{"home/attic" => {:error, :eacces}, "home/loft/lamp.device" => {:error, :eacces}}
    {[], [lost], mistakes} = Source.all(files)

    assert %{kind: :device, id: "home/loft/lamp", text: "", readable?: false} = lost

    assert Enum.map(mistakes, &Mistake.message/1) == [
             "attic: Orac cannot read this: permission denied",
             "loft/lamp.device: Orac cannot read this: permission denied"
           ]
  end

  test "invariant: nothing new takes the name of a file that nobody can read, also with a panel beside it" do
    files = %{"home/loft/lamp.device" => {:error, :eacces}, "home/loft/lamp.orac" => "On\n"}
    assert Source.taken(files) == ["home/loft/lamp"]
  end

  test "invariant: a panel that nobody can read is no lost thing" do
    assert {[], [], [_mistake]} = Source.all(%{"home/loft/lamp.orac" => {:error, :eacces}})
  end

  test "failure: of two files with one name, the first one counts" do
    assert all(["home/loft/activities/watch.activity", "home/loft/watch.device"]) ==
             {[activity: "home/loft/watch"],
              [
                "loft/watch.device: loft/activities/watch.activity has this name already, so give this file another one"
              ]}
  end

  test "failure: a thing of the whole house cannot have the name of a room" do
    assert all(["home/anywhere/loft.device", "home/loft/lamp.device"]) ==
             {[device: "home/loft/lamp"],
              [
                "anywhere/loft.device: the room loft has this name already, so give this file another one"
              ]}
  end
end
