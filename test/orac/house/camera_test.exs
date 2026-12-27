defmodule Orac.House.CameraTest do
  use Orac.HouseCase, async: true

  alias Orac.House.{Device, Plan, State}

  @door "home/the-hut/door"
  @lamp "home/the-hut/lamp"
  @lights "home/the-hut/lights"

  # The Hut has a lamp and a camera, and the Attic has only a camera.
  @files %{
    "home/The Hut/lamp.device" => "type: light\nentity: light.hut",
    "home/The Hut/door.device" => "type: camera\nentity: camera.hut",
    "home/The Attic/The Attic.room" => "",
    "home/The Attic/roof.device" => "type: camera\nentity: camera.attic"
  }

  @says %{"light.hut" => "off", "camera.hut" => "idle", "camera.attic" => "streaming"}

  # What the house knows when each of these has said its state.
  defp known(says) do
    {[], linked} = State.link(%State{}, true)

    Enum.reduce(says, linked, fn {entity, state}, known ->
      {[], known} = State.hear(known, entity, %{state: state, attributes: %{}})
      known
    end)
  end

  # As each screen gets them.
  defp rooms(known, plans), do: known |> State.both_ways(plans) |> elem(0)

  defp room(rooms, name), do: Enum.find(rooms, &(&1.name == name))

  # The camera of the Hut, as the app gets it.
  defp door(known) do
    hut = known |> State.rooms_with_cameras(plans(@files)) |> room("The Hut")
    Enum.find(hut.devices, &(&1.id == @door))
  end

  defp row(ids), do: for(id <- ids, do: {:tile, id, nil})

  test "success: it is a device of its room with no key, and a push on its tile looks" do
    assert door(known(@says)) == %Device{
             id: @door,
             name: "Door",
             is: ["camera"],
             state: nil,
             push: :looks,
             has: [],
             keys: [],
             off?: false,
             volume: nil
           }
  end

  test "success: the link hears of it, and the house does not call it unused" do
    {[house], []} = Orac.Files.read(@files)
    assert Plan.not_yet(house) == []
    [attic, hut] = Plan.all(house)
    assert attic.entities == ["camera.attic"]
    assert Enum.sort(hut.entities) == ["camera.hut", "light.hut"]
  end

  test "success: with a type of a person's own, it is a camera all the same" do
    files = %{
      "meta/types/doorbell.device" => "can: picture",
      "home/The Hut/bell.device" => "type: doorbell\nentity: camera.hut"
    }

    assert [%{devices: [%{is: ["doorbell"], push: :looks}]}] =
             State.rooms_with_cameras(known(@says), plans(files))
  end

  test "failure: it does not answer while it is away, or while Home Assistant is" do
    {[], alone} = State.link(known(@says), false)
    assert door(alone).state == :no_answer
    assert door(known(%{@says | "camera.hut" => "unavailable"})).state == :no_answer
  end

  test "failure: one that Home Assistant does not have is in no room" do
    assert door(known(Map.delete(@says, "camera.hut"))) == nil
  end

  test "invariant: the rooms for Claude and Siri are those of a house that has no camera" do
    none = Map.reject(@files, fn {_file, text} -> text =~ "camera" end)
    rooms = rooms(known(@says), plans(@files))
    assert rooms == rooms(known(@says), plans(none))
    assert Enum.map(rooms, & &1.name) == ["The Hut", "The Attic"]
  end

  test "success: a panel can name it, and without cameras the first row stays, also when it is empty" do
    plans = plans(Map.put(@files, "home/The Hut/The Hut.orac", "Door\nLamp, Door\nDoor\nLights"))
    with_cameras = known(@says) |> State.rooms_with_cameras(plans) |> room("The Hut")
    assert with_cameras.panel.rows == [row([@door]), row([@lamp, @door]), row([@lights])]
    without = known(@says) |> rooms(plans) |> room("The Hut")
    assert without.panel.rows == [[], row([@lamp]), row([@lights])]
  end

  test "success: a room with only a camera has it below its first row" do
    rooms = State.rooms_with_cameras(known(@says), plans(@files))
    assert room(rooms, "The Attic").panel.rows == [[], row(["home/the-attic/roof"])]
  end

  # Without its camera, the Attic is empty, so it comes last.
  test "success: a room with only a camera keeps its place" do
    rooms = State.rooms_with_cameras(known(@says), plans(@files))
    assert Enum.map(rooms, & &1.name) == ["The Attic", "The Hut"]
  end

  test "success: when nobody sees a thing of the whole house, it is not there, with and without cameras" do
    lamp = %{"home/anywhere/lamp.device" => "type: light\nentity: light.hut\nshow: no"}

    assert State.both_ways(known(@says), plans(lamp)) == {[], []}
  end

  test "success: one for the whole house stands there, and without it nothing does" do
    plans = plans(%{"home/anywhere/gate.device" => "type: camera\nentity: camera.hut"})
    known = known(@says)

    assert [%{house?: true, devices: [%{id: "home/gate"}]}] =
             State.rooms_with_cameras(known, plans)

    assert rooms(known, plans) == []
  end
end
