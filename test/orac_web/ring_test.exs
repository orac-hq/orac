defmodule OracWeb.RingTest do
  use ExUnit.Case, async: true

  alias Orac.House
  alias Orac.House.{Device, Panel, Remote, Room, Tile}
  alias OracWeb.Ring

  # A room with this id, and with a tile for each letter. All of them stand in the first row of its panel, or in the
  # rows that a test gives.
  defp room(id, letters, rows \\ nil) do
    %Room{
      id: id,
      name: id,
      answering?: true,
      tiles: for(id <- letters, do: %Tile{id: id, name: "Watch #{id}", state: :off}),
      remote: nil,
      volume: nil,
      panel: %Panel{
        rows: for(row <- rows || [letters], do: for(id <- row, do: {:tile, id, nil}))
      }
    }
  end

  defp running(room, id),
    do: %{room | remote: %Remote{id: id, name: "Watch #{id}", state: :on, keys: []}}

  defp fails(room, failed) do
    tiles =
      for tile <- room.tiles, do: if(tile.id == failed, do: %{tile | state: :failed}, else: tile)

    %{room | tiles: tiles}
  end

  # On the page of all rooms, and on the home page.
  defp rows(rooms), do: Ring.rows(:rooms, rooms, hd(rooms))
  defp home(room), do: Ring.rows(:home, [room], room)
  defp wanted(room), do: Ring.wanted(:home, [room], room)

  describe "the place of the ring" do
    test "success: it begins at the first tile, or at the activity that runs" do
      den = room("den", ~w(a b c))
      assert Ring.place(home(den), wanted(den)) == {"den", "a"}
      assert Ring.place(home(den), wanted(running(den, "b"))) == {"den", "b"}
    end

    test "success: it begins at a tile whose push failed, so that A tries it again" do
      den = "den" |> room(~w(a b c)) |> running("a") |> fails("c")
      assert Ring.place(home(den), wanted(den)) == {"den", "c"}
    end

    test "success: among more rooms, it begins in the room that this screen used last" do
      den = room("den", ~w(a b))
      attic = room("attic", ~w(a b))
      assert Ring.place(rows([den, attic]), wanted(attic)) == {"attic", "a"}
    end

    test "success: it stays on the tile that a person chose" do
      den = "den" |> room(~w(a b c)) |> running("b")
      assert Ring.place(home(den), [{"den", "c"} | wanted(den)]) == {"den", "c"}
    end

    test "failure: a tile that left the list loses the ring" do
      den = room("den", ~w(a b c))
      assert Ring.place(home(den), [{"den", "gone"} | wanted(den)]) == {"den", "a"}
    end

    test "failure: a room that does not answer has no ring, and a page without tiles has none" do
      den = %{room("den", ~w(a b)) | answering?: false}
      attic = room("attic", ~w(a b))
      assert Ring.place(rows([den, attic]), wanted(den)) == {"attic", "a"}
      assert Ring.place(rows([den]), wanted(den)) == nil
    end

    test "failure: a room without tiles has no ring" do
      den = room("den", [])
      assert Ring.place(home(den), wanted(den)) == nil
      assert Ring.place(rows([den]), wanted(den)) == nil
    end
  end

  # The den has a b c d, then e. The attic has a b.
  for {{room, tile}, direction, to} <- [
        {{"den", "a"}, :right, {"den", "b"}},
        {{"den", "b"}, :left, {"den", "a"}},
        {{"den", "a"}, :down, {"den", "e"}},
        {{"den", "e"}, :down, {"attic", "a"}},
        {{"attic", "b"}, :up, {"den", "e"}},
        # A row that is shorter ends below the tiles that stand past its end.
        {{"den", "d"}, :down, {"den", "e"}},
        # At an edge it stays.
        {{"den", "a"}, :left, {"den", "a"}},
        {{"den", "a"}, :up, {"den", "a"}},
        {{"den", "d"}, :right, {"den", "d"}},
        {{"den", "e"}, :right, {"den", "e"}},
        {{"attic", "b"}, :down, {"attic", "b"}}
      ] do
    test "success: #{direction} from #{tile} of the #{room} goes to #{inspect(to)}" do
      rows = rows([room("den", ~w(a b c d e)), room("attic", ~w(a b))])
      assert Ring.move(rows, unquote({room, tile}), unquote(direction)) == unquote(to)
    end
  end

  # The made-up house, with which the app starts.
  test "invariant: from each tile of a page, the arrows reach every other one" do
    rooms = House.rooms()
    devices = for room <- rooms, do: Ring.rows(:devices, rooms, room)

    for rows <- [rows(rooms) | devices],
        places = Enum.concat(rows),
        place <- places,
        do: assert(rows |> reach([place], []) |> Enum.sort() == Enum.sort(places))
  end

  defp reach(_rows, [], seen), do: seen

  defp reach(rows, places, seen) do
    seen = places ++ seen
    next = for place <- places, to <- [:up, :down, :left, :right], do: Ring.move(rows, place, to)
    reach(rows, Enum.uniq(next) -- seen, seen)
  end

  test "success: on the page of one room, its tiles are one row" do
    rows = home(room("den", ~w(a b c d e)))
    assert Ring.move(rows, {"den", "d"}, :right) == {"den", "e"}
    assert Ring.move(rows, {"den", "d"}, :down) == {"den", "d"}
  end

  describe "the rows of a panel" do
    test "success: on the home page, the ring goes through the activities in the order of the panel" do
      den = room("den", ~w(a b c), [~w(c a), ~w(b)])
      assert home(den) == [[{"den", "c"}, {"den", "a"}, {"den", "b"}]]
      assert Ring.place(home(den), wanted(den)) == {"den", "c"}
    end

    test "success: on the page of the devices, each row begins a new one, and a long one goes on below" do
      den = room("den", ~w(a b c d e f g), [~w(a), ~w(b c), ~w(d e f g)])

      assert Ring.rows(:devices, [den], den) == [
               [{"den", "b"}, {"den", "c"}],
               [{"den", "d"}, {"den", "e"}, {"den", "f"}],
               [{"den", "g"}]
             ]
    end

    test "success: there, all lights of the room together are above the tiles" do
      den = with_devices(room("den", ~w(a), [~w(a), ~w(lights lamp)]), ~w(lights lamp))
      den = %{den | lights: "lights"}
      assert Ring.rows(:devices, [den], den) == [[{"den", "lights"}], [{"den", "lamp"}]]
    end

    test "success: the ring goes through the tiles of a panel, and not through its keys" do
      den = with_devices(room("den", []), ~w(a b c d))
      tiles = for id <- ~w(a b c d), do: {:tile, id, nil}
      panel = %Panel{rows: [[{:block, :brightness}], [{:unknown, "Tele"} | tiles]]}

      assert Ring.rows(panel, [den], den) == [
               [{"den", "a"}, {"den", "b"}, {"den", "c"}],
               [{"den", "d"}]
             ]
    end

    test "invariant: the ring does not stop at a word that nobody knows" do
      den = room("den", ~w(a b))
      den = %{den | panel: %Panel{rows: [[{:unknown, "Tele"}, {:tile, "b", nil}]]}}
      assert home(den) == [[{"den", "b"}]]
      assert Ring.place(home(den), wanted(den)) == {"den", "b"}
    end

    test "success: a tile can stand for something in another room, and keeps its place here" do
      den = room("den", ~w(a), [~w(a lamp)])
      attic = with_devices(room("attic", []), ~w(lamp))
      assert Ring.rows(:rooms, [den, attic], den) == [[{"den", "a"}, {"den", "lamp"}]]
    end

    defp with_devices(room, ids) do
      devices =
        for id <- ids,
            do: %Device{id: id, name: id, has: [], keys: [], off?: false, volume: nil}

      %{room | devices: devices}
    end
  end
end
