defmodule OracWeb.TilesTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Device, Panel, Room, Tile}
  alias OracWeb.Tiles

  # In the Den, a television has a panel and a tree has none. Both rooms have a lamp.
  @den %Room{
    id: "den",
    name: "Den",
    answering?: true,
    tiles: [%Tile{id: "lamp", name: "Reading Lamp", state: :on}],
    remote: nil,
    volume: nil,
    devices: [
      %Device{
        id: "tv",
        name: "TV",
        has: [:ok],
        keys: [],
        off?: false,
        volume: nil,
        panel: %Panel{rows: [[{:block, :remote}]]}
      },
      %Device{id: "tree", name: "Tree", has: [], keys: [], off?: false, volume: nil}
    ]
  }

  @loft %Room{
    id: "loft",
    name: "Loft",
    answering?: true,
    tiles: [%Tile{id: "lamp", name: "Lamp", state: :off}],
    remote: nil,
    volume: nil
  }

  @rooms [@loft, @den]

  test "success: an id counts first in the room whose panel has it" do
    assert %Tiles{of: {"den", "lamp"}, name: "Reading Lamp"} = Tiles.at(@rooms, {"den", "lamp"})
    assert %Tiles{of: {"loft", "lamp"}, name: "Lamp"} = Tiles.at(@rooms, {"loft", "lamp"})
  end

  test "success: something of another room keeps its place here, and its page is the one that it has there" do
    assert %Tiles{place: {"loft", "tv"}, of: {"den", "tv"}, path: "/devices/den/tv"} =
             Tiles.at(@rooms, {"loft", "tv"})
  end

  test "invariant: only a device with a panel has a page" do
    paths = for id <- ["tv", "tree", "lamp"], do: Tiles.at(@rooms, {"den", id}).path
    assert paths == ["/devices/den/tv", nil, nil]
  end

  test "failure: what is gone has no tile, and leaves no gap" do
    assert Tiles.at(@rooms, {"den", "gone"}) == nil

    items =
      Tiles.items(@rooms, @den, [{:tile, "gone", nil}, {:unknown, "Tre"}, {:tile, "tv", nil}])

    assert [{:unknown, "Tre"}, %Tiles{place: {"den", "tv"}}] = items
    assert Tiles.places(items) == [{"den", "tv"}]
  end

  test "success: the first row is the one among all rooms, and the others are the page of the room" do
    rows = [[], [{:tile, "tv", "Telly"}], [{:tile, "tree", nil}]]
    den = %{@den | panel: %Panel{rows: rows}}
    assert {[], [[%Tiles{name: "Telly"}], [%Tiles{name: "Tree"}]]} = Tiles.rows([den, @loft], den)
    assert Tiles.rows(@rooms, @loft) == {[], []}
  end
end
