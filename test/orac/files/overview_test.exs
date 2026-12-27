defmodule Orac.Files.OverviewTest do
  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.{Folder, Overview}

  @lamp "type: light\nentity: light.loft\n"
  @tv "type: samsung-tv\nentity: media_player.loft\n"
  @roku "type: roku\nentity: media_player.roku\n"
  @watch "remote: tv\nstart:\n  - tv: On\n"

  defp overview(files, names \\ nil, outlets \\ []) do
    {houses, mistakes} = Files.read(files, names, nil, outlets)
    Overview.new(files, houses, mistakes, names)
  end

  # The place of each thing, by its id.
  defp things(files, names \\ nil) do
    for %{things: things} <- overview(files, names).places,
        one <- things,
        into: %{},
        do: {one.id, one}
  end

  defp places(files, names \\ nil),
    do: Map.new(things(files, names), fn {id, one} -> {id, one.place} end)

  # The text of a file after `Show it`, and what is on no page then.
  defp show(files, id) do
    %{path: path, text: text, mark: mark} = things(files)[id].show_it
    assert mark == Folder.mark(files[path])

    {path, text,
     for({id, place} <- places(Map.put(files, path, text)), place != :on_page, do: id)}
  end

  test "success: the house comes first, and then each room with its things and the files of each" do
    files = %{
      "home/home.location" => "name: The Mill\n",
      "home/anywhere/lamps.device" => "type: group\ndevices: loft/lamp, den/lamp\n",
      "home/loft/Loft.room" => "area: Attic\n",
      "home/loft/loft.orac" => "...\n",
      "home/loft/lamp.device" => @lamp,
      "home/loft/lamp.orac" => "On, Off\n",
      "home/loft/tv.device" => @tv,
      "home/loft/activities/watch.activity" => @watch,
      "home/loft/activities/watch.orac" => "Off\n",
      "home/Den/lamp.device" => "type: light\nentity: light.den\n",
      "home/notes.txt" => "Buy bulbs."
    }

    assert %{places: [house, attic, den], types: [], mistakes: []} = overview(files)
    assert {house.id, house.name, house.files} == {"home", "The Mill", ["home/home.location"]}

    assert [%{id: "home/lamps", kind: :group, files: ["home/anywhere/lamps.device"]}] =
             house.things

    assert {attic.id, attic.name} == {"home/loft", "Attic"}
    assert attic.files == ["home/loft/Loft.room", "home/loft/loft.orac"]

    assert [
             %{
               id: "home/loft/watch",
               name: "Watch",
               kind: :activity,
               files: ["home/loft/activities/watch.activity", "home/loft/activities/watch.orac"]
             },
             %{
               id: "home/loft/lamp",
               name: "Lamp",
               kind: :device,
               files: ["home/loft/lamp.device", "home/loft/lamp.orac"]
             },
             %{id: "home/loft/tv", files: ["home/loft/tv.device"]}
           ] = attic.things

    assert {den.name, den.files} == {"Den", []}
    assert [%{id: "home/den/lamp", files: ["home/Den/lamp.device"]}] = den.things
  end

  test "success: the types of a person come with their panels, also a panel alone" do
    files = %{
      "home/loft/lamp.device" => @lamp,
      "meta/types/lava-lamp.device" => "type: light\n",
      "meta/types/lava-lamp.orac" => "On, Off\n",
      "meta/types/tv.orac" => "Off\n"
    }

    assert overview(files).types == [
             %{
               id: "lava-lamp",
               files: ["meta/types/lava-lamp.device", "meta/types/lava-lamp.orac"]
             },
             %{id: "tv", files: ["meta/types/tv.orac"]}
           ]
  end

  test "success: each mistake says which thing it is about, and one in a wrong folder says none" do
    files = %{
      "home/loft/lamp.device" => @lamp <> "colour: red\n",
      "home/loft/lamp.orac" => "On, Of\n",
      "home/loft/loft.orac" => "Lamb\n",
      "home/loft/new/tv.device" => @tv,
      "meta/types/lava-lamp.device" => "type: lihgt\n",
      "home/shed.device" => @tv
    }

    assert [
             {"home/loft/lamp.device", 3, "home/loft/lamp"},
             {"home/loft/lamp.orac", 1, "home/loft/lamp"},
             {"home/loft/loft.orac", 1, "home/loft"},
             {"home/loft/new/tv.device", nil, nil},
             {"home/shed.device", nil, "home/shed"},
             {"meta/types/lava-lamp.device", 1, nil}
           ] ==
             Enum.sort(for one <- overview(files).mistakes, do: {one.path, one.line, one.about})
  end

  describe "where a thing is" do
    test "success: a thing is on the page of its room, or on that of its group" do
      files = %{
        "home/loft/lamp.device" => @lamp,
        "home/loft/desk.device" => "type: light\nentity: light.desk\n",
        "home/loft/work.device" => "type: group\ndevices: desk\n",
        "home/loft/loft.orac" => "Work, Lamp\n"
      }

      assert places(files) == %{
               "home/loft/desk" => :on_page,
               "home/loft/lamp" => :on_page,
               "home/loft/work" => :on_page
             }
    end

    test "success: the panel of the room can leave out a device and an activity" do
      files = %{
        "home/loft/lamp.device" => @lamp,
        "home/loft/tv.device" => @tv,
        "home/loft/activities/watch.activity" => @watch,
        "home/loft/loft.orac" => "TV\n"
      }

      assert places(files) == %{
               "home/loft/lamp" => :no_page,
               "home/loft/tv" => :on_page,
               "home/loft/watch" => :no_page
             }
    end

    test "success: a thing can be hidden, and so can the whole room" do
      files = %{
        "home/loft/lamp.device" => @lamp <> "show: no\n",
        "home/loft/tv.device" => @tv,
        "home/den/den.room" => "show: no\n",
        "home/den/roku.device" => @roku
      }

      assert places(files) == %{
               "home/den/roku" => :hidden,
               "home/loft/lamp" => :hidden,
               "home/loft/tv" => :on_page
             }
    end

    test "success: a plug is on its page also when its file does not say what is in it" do
      files = %{"home/loft/plug.device" => "entity: switch.plug\n"}
      assert places(files) == %{"home/loft/plug" => :on_page}
      assert %{places: [_house, loft]} = overview(files, nil, ["switch.plug"])
      assert [%{id: "home/loft/plug", place: :on_page}] = loft.things
    end

    test "success: a camera is on the page of its room" do
      files = %{"home/loft/door.device" => "type: camera\nentity: camera.door\n"}
      assert places(files) == %{"home/loft/door" => :on_page}
    end

    test "success: Orac does not use a blind yet, and no group that has nothing to turn on and off" do
      files = %{
        "home/loft/blind.device" => "type: switch\nentity: cover.blind\n",
        "home/loft/blinds.device" => "type: group\ndevices: blind\n"
      }

      assert places(files) == %{"home/loft/blind" => :unused, "home/loft/blinds" => :unused}
    end

    test "failure: a thing can be gone from Home Assistant, but not while a hub reaches it" do
      by_hub = "hub: remote.loft\nhub name: TV\n"

      files = %{
        "home/loft/lamp.device" => @lamp,
        "home/loft/tv.device" => @tv <> by_hub,
        "home/loft/roku.device" => @roku,
        "home/loft/lamps.device" => "type: group\ndevices: lamp\n"
      }

      names = %{"remote.loft" => "Loft", "media_player.roku" => "Roku"}

      assert places(files, names) == %{
               "home/loft/lamp" => :gone,
               "home/loft/lamps" => :on_page,
               "home/loft/roku" => :on_page,
               "home/loft/tv" => :on_page
             }

      assert %{"home/loft/lamp" => :on_page} = places(files)
    end

    test "failure: a thing whose file has a mistake comes last, with the name of its file" do
      files = %{
        "home/loft/a-lamp.device" => "type: lihgt\nentity: light.loft\n",
        "home/loft/tv.device" => @tv
      }

      assert [_house, %{things: [%{id: "home/loft/tv"}, lost]}] = overview(files).places
      assert %{id: "home/loft/a-lamp", name: "A Lamp", place: :lost, show_it: nil} = lost
    end
  end

  describe "Show it" do
    test "success: a hidden thing loses its line show: no, and nothing else" do
      files = %{"home/loft/lamp.device" => "# By the window\r\nshow: no\r\n" <> @lamp}

      assert show(files, "home/loft/lamp") ==
               {"home/loft/lamp.device", "# By the window\r\n" <> @lamp, []}
    end

    test "success: a hidden room comes back in the same way" do
      files = %{"home/den/den.room" => "name: Snug\nshow: no", "home/den/roku.device" => @roku}
      assert [_house, den] = overview(files).places
      assert %{path: "home/den/den.room", text: "name: Snug\n"} = den.show_it
      assert %{"home/den/roku" => %{place: :hidden, show_it: nil}} = things(files)
    end

    test "success: the panel of the room gets one line with the name of the thing" do
      files = %{
        "home/loft/lamp.device" => @lamp,
        "home/loft/desk.device" => "type: light\nentity: light.desk\nname: Big Lamp\n",
        "home/loft/tv.device" => @tv,
        "home/loft/loft.orac" => "TV"
      }

      assert show(files, "home/loft/desk") ==
               {"home/loft/loft.orac", "TV\nBig Lamp\n", ["home/loft/lamp"]}
    end

    test "success: a thing of the whole house gets into its row on the page Rooms" do
      files = %{
        "home/anywhere/evening.device" => "type: group\ndevices: loft/lamp\n",
        "home/anywhere/lamps.device" => "type: group\ndevices: loft/lamp\n",
        "home/loft/lamp.device" => @lamp,
        "home/home.orac" => "# The rooms\r\nLoft\r\nLamps, \r\nloft/lamp\r\n"
      }

      assert show(files, "home/evening") ==
               {"home/home.orac", "# The rooms\r\nLoft\r\nLamps, Evening\r\nloft/lamp\r\n", []}
    end

    test "success: a name that the panel would read as another thing is not in that line" do
      twice = %{
        "home/loft/a.device" => "type: light\nentity: light.a\nname: Lamp\n",
        "home/loft/b.device" => "type: light\nentity: light.b\nname: Lamp\n",
        "home/loft/c.device" => "type: light\nentity: light.c\nname: Salt, Pepper\n",
        "home/loft/loft.orac" => "A\n"
      }

      assert {_panel, "A\nB\n", ["home/loft/c"]} = show(twice, "home/loft/b")
      assert {_panel, "A\nC\n", ["home/loft/b"]} = show(twice, "home/loft/c")
    end

    test "invariant: a lamp with the name Lights does not bring the group with all lights" do
      files = %{
        "home/loft/ceiling.device" => "type: light\nentity: light.ceiling\nname: Lights\n",
        "home/loft/lamp.device" => @lamp,
        "home/loft/loft.orac" => "Lamp\n"
      }

      assert {_panel, "Lamp\nCeiling\n", []} = show(files, "home/loft/ceiling")
    end

    test "success: a thing for the whole house goes into the panel of the house" do
      files = %{
        "home/anywhere/lamp.device" => @lamp,
        "home/anywhere/tree.device" => "type: switch\nentity: switch.tree\n",
        "home/home.orac" => "Tree\n"
      }

      assert show(files, "home/lamp") == {"home/home.orac", "Tree, Lamp\n", []}
    end

    test "failure: in a hidden room, no change of its own file brings a hidden thing back" do
      files = %{
        "home/den/den.room" => "show: no",
        "home/den/roku.device" => @roku <> "show: no\n"
      }

      assert %{"home/den/roku" => %{place: :hidden, show_it: nil}} = things(files)
    end

    # Nobody has said what is in this plug. So the activity has no step that Orac can do, and no tile.
    test "failure: no word on a panel brings back an activity that can do nothing" do
      for {place, panel} <- [
            {"home", %{"home/home.orac" => "Loft\n"}},
            {"home", %{"home/home.orac" => "Loft\nloft/lamp\n"}},
            {"home/loft", %{"home/loft/loft.orac" => "Lamp\n"}}
          ] do
        files = %{
          "home/loft/lamp.device" => @lamp,
          "home/loft/plug.device" => "entity: switch.plug\n",
          (place <> "/activities/evening.activity") => "start:\n  - loft/plug: On\n"
        }

        evening = things(Map.merge(files, panel))[place <> "/evening"]
        assert {panel, evening.place, evening.show_it} == {panel, :no_page, nil}
      end
    end

    test "invariant: a thing on a page has nothing to show" do
      assert %{"home/loft/lamp" => %{place: :on_page, show_it: nil}} =
               things(%{"home/loft/lamp.device" => @lamp})
    end
  end

  test "success: with no file there is nothing" do
    assert overview(%{}) == %{places: [], types: [], mistakes: []}
  end
end
