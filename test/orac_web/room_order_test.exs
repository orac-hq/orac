defmodule OracWeb.RoomOrderTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Panel, Room}
  alias OracWeb.RoomOrder

  defp room(id, more \\ []) do
    lamp = %Panel{rows: [[{:tile, id <> "/lamp", nil}]]}
    room = %Room{id: id, name: id, answering?: true, tiles: [], remote: nil, volume: nil}
    struct!(room, [panel: lamp] ++ more)
  end

  defp empty(id), do: room(id, panel: %Panel{rows: []})
  defp ids(rooms), do: Enum.map(rooms, & &1.id)

  # As the house gives them: the whole house, the rooms with something in them, and then the empty ones.
  defp rooms, do: [room("home", house?: true), room("den"), room("attic"), empty("loft")]

  test "success: until a person moves a room, the rooms stand as the house has them" do
    assert RoomOrder.sort(rooms(), []) == rooms()
  end

  test "success: then they stand in the order of that person, below the whole house" do
    assert ids(RoomOrder.sort(rooms(), ["attic", "loft", "gone", "den"])) ==
             ["home", "attic", "loft", "den"]
  end

  test "success: a new room comes after the last one with something in it, and a new empty one at the end" do
    order = RoomOrder.move([], rooms(), "attic", "den")
    rooms = rooms() ++ [room("shed"), empty("cellar")]
    assert ids(RoomOrder.sort(rooms, order)) == ["home", "attic", "den", "shed", "loft", "cellar"]
  end

  # Else the empty rooms before it would come up with it, although nobody has moved them there.
  test "success: an empty room at the end leaves the others there when it gets its first device" do
    empty = for id <- ["loft", "shed", "cellar"], do: empty(id)
    order = RoomOrder.move([], [room("den") | empty], "shed", "loft")
    rooms = [room("den"), empty("loft"), empty("shed"), room("cellar")]
    assert ids(RoomOrder.sort(rooms, order)) == ["den", "cellar", "shed", "loft"]
  end

  test "success: one that a person has moved up keeps its place, with and without a device" do
    order = RoomOrder.move([], rooms(), "loft", "attic")
    assert ids(RoomOrder.sort(rooms(), order)) == ["home", "den", "loft", "attic"]

    rooms = [room("den"), room("attic"), room("loft")]
    assert ids(RoomOrder.sort(rooms, order)) == ["den", "loft", "attic"]
  end

  test "success: only the empty rooms at the end are apart from the others" do
    rooms = [empty("cellar"), room("den"), empty("loft"), empty("shed")]
    assert {others, empty} = RoomOrder.split(rooms)
    assert {ids(others), ids(empty)} == {["cellar", "den"], ["loft", "shed"]}
  end

  test "success: a room goes to the place of another one, up or down, and those between make room" do
    for {id, there, moved} <- [
          {"loft", "den", ["loft", "den", "attic"]},
          {"den", "loft", ["attic", "loft", "den"]},
          {"den", "attic", ["attic", "den", "loft"]}
        ] do
      order = RoomOrder.move([], rooms(), id, there)
      assert ids(RoomOrder.sort(rooms(), order)) == ["home" | moved]
    end
  end

  # A person has no other way back to it.
  test "success: rooms that stand as the house has them again have no order of their own" do
    order = RoomOrder.move([], rooms(), "attic", "den")
    assert RoomOrder.move(order, rooms(), "attic", "den") == []
  end

  test "failure: with a room that is gone by now, the order stays as it is" do
    for {id, there} <- [{"gone", "den"}, {"den", "gone"}],
        do: assert(RoomOrder.move(["attic"], rooms(), id, there) == ["attic"])
  end

  test "invariant: nobody moves the whole house, and nothing goes above it" do
    for {id, there} <- [{"home", "den"}, {"den", "home"}],
        do: assert(RoomOrder.move([], rooms(), id, there) == [])
  end
end
