defmodule OracWeb.FileOwnerTest do
  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.Overview
  alias OracWeb.FileOwner

  @files %{
    "home/home.orac" => "...\n",
    "home/loft/loft.room" => "",
    "home/loft/loft.orac" => "Lamp\n",
    "home/loft/lamp.device" => "type: light\nentity: light.loft\n",
    "home/loft/lamp.orac" => "On, Off\n",
    "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.loft\n",
    "home/loft/fan.device" => "type: switch\nentity: switch.loft_fan\nshow: no\n",
    "home/loft/new/desk.device" => "type: light\nentity: light.desk\n",
    "home/attic/attic.room" => "show: no\n",
    "home/kitchen/kettle.device" => "type: switch\nentity: switch.kettle\n",
    "meta/types/light.orac" => "On, Off\n"
  }

  setup_all do
    {houses, mistakes} = Files.read(@files)
    %{all: Overview.new(@files, houses, mistakes, nil)}
  end

  test "success: a thing has its room, and its own file comes before its panel", %{all: all} do
    lamp = %FileOwner{
      id: "home/loft/lamp",
      name: "Lamp",
      room: "Loft",
      kind: :device,
      type: "light",
      place: :on_page,
      files: ["home/loft/lamp.device", "home/loft/lamp.orac"]
    }

    assert FileOwner.of(all, "home/loft/lamp.device") == lamp
    assert FileOwner.of(all, "home/loft/lamp.orac") == lamp
  end

  test "success: a room, the whole house and a type stand alone", %{all: all} do
    assert %{name: "Loft", room: nil, kind: :room, files: [_room, "home/loft/loft.orac"]} =
             FileOwner.of(all, "home/loft/loft.room")

    assert %{name: "Home", room: nil, kind: :room} = FileOwner.of(all, "home/home.orac")
    assert %{name: "light", room: nil, kind: :type} = FileOwner.of(all, "meta/types/light.orac")
  end

  test "success: the id of a room or of the house does it too, also with no file", %{all: all} do
    assert FileOwner.of(all, "home/loft") == FileOwner.of(all, "home/loft/loft.room")
    assert FileOwner.of(all, "home") == FileOwner.of(all, "home/home.orac")

    assert %{id: "home/kitchen", name: "Kitchen", kind: :room, files: []} =
             FileOwner.of(all, "home/kitchen")
  end

  test "failure: the id of a thing is no address", %{all: all} do
    assert %{kind: nil, files: ["home/loft/lamp"]} = FileOwner.of(all, "home/loft/lamp")
  end

  test "success: a type is there by its name, also when nobody has a file for it", %{all: all} do
    assert FileOwner.of_type(all, "light") == FileOwner.of(all, "meta/types/light.orac")

    assert FileOwner.of_type(all, "plug") ==
             %FileOwner{id: "plug", name: "plug", kind: :type, files: []}
  end

  test "failure: a file in a wrong folder has its own name, and that of the folder", %{all: all} do
    assert FileOwner.of(all, "home/loft/new/desk.device") ==
             %FileOwner{
               name: "desk.device",
               room: "home/loft/new",
               files: ["home/loft/new/desk.device"]
             }
  end

  test "success: what no page shows, with the change that shows it", %{all: all} do
    assert %{show_it: %{path: "home/loft/loft.orac"}} =
             tv = FileOwner.of(all, "home/loft/tv.device")

    assert %{show_it: %{path: "home/loft/fan.device"}} =
             fan = FileOwner.of(all, "home/loft/fan.device")

    assert %{show_it: %{path: "home/attic/attic.room"}} =
             attic = FileOwner.of(all, "home/attic/attic.room")

    assert Enum.all?([tv, fan, attic], &FileOwner.on_no_page?(&1, nil))
  end

  test "success: a text without the line that hides it brings a thing back", %{all: all} do
    shows = {:device, "home/loft", "home/loft/fan"}
    refute all |> FileOwner.of("home/loft/fan.device") |> FileOwner.on_no_page?(shows)
  end

  test "failure: its own text does not bring back what the panel of the room leaves out", %{
    all: all
  } do
    shows = {:device, "home/loft", "home/loft/tv"}
    assert all |> FileOwner.of("home/loft/tv.device") |> FileOwner.on_no_page?(shows)
  end

  test "failure: a thing on a page, a room that shows, and a file in a wrong folder", %{all: all} do
    for path <- ["home/loft/lamp.device", "home/loft/loft.room", "home/loft/new/desk.device"],
        do: refute(all |> FileOwner.of(path) |> FileOwner.on_no_page?(nil))
  end
end
