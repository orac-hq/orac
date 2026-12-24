defmodule OracWeb.TilesTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Device, Panel, Room, Tile}
  alias OracWeb.Tiles

  # In the Den, a television has a panel and a tree has none. Both rooms have a lamp.
  @den %Room{
    id: "den",
    name: "Den",
    answering?: true,
    tiles: [%Tile{id: "den/lamp", name: "Reading Lamp", state: :on}],
    remote: nil,
    volume: nil,
    devices: [
      %Device{
        id: "den/tv",
        name: "TV",
        has: [:ok],
        keys: [],
        off?: false,
        volume: nil,
        panel: %Panel{rows: [[{:block, :remote}]]}
      },
      %Device{id: "den/tree", name: "Tree", has: [], keys: [], off?: false, volume: nil}
    ]
  }

  @loft %Room{
    id: "loft",
    name: "Loft",
    answering?: true,
    tiles: [%Tile{id: "loft/lamp", name: "Lamp", state: :off}],
    remote: nil,
    volume: nil
  }

  @rooms [@loft, @den]

  test "success: something of another room keeps its place here, and its page is its own" do
    assert %Tiles{place: {"loft", "den/tv"}, of: {"den", "den/tv"}, path: "/devices/den/tv"} =
             Tiles.at(@rooms, {"loft", "den/tv"})
  end

  test "invariant: only a device with a panel has a page" do
    paths = for id <- ["den/tv", "den/tree", "den/lamp"], do: Tiles.at(@rooms, {"den", id}).path
    assert paths == ["/devices/den/tv", nil, nil]
  end

  test "failure: what is gone has no tile, and leaves no gap" do
    assert Tiles.at(@rooms, {"den", "den/gone"}) == nil
    row = [{:tile, "den/gone", nil}, {:unknown, "Tre"}, {:tile, "den/tv", nil}]
    assert [{:unknown, "Tre"}, %Tiles{}] = items = Tiles.items(@rooms, @den, row)
    assert Tiles.places(items) == [{"den", "den/tv"}]
  end

  test "success: the first row is the one among all rooms, and the others are the page of the room" do
    rows = [[], [{:tile, "den/tv", "Telly"}], [{:tile, "den/tree", nil}]]
    den = %{@den | panel: %Panel{rows: rows}}
    assert {[], [[%Tiles{name: "Telly"}], [%Tiles{name: "Tree"}]]} = Tiles.rows([den, @loft], den)
    assert Tiles.rows(@rooms, @loft) == {[], []}
  end
end
