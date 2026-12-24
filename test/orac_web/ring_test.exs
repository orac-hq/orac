defmodule OracWeb.RingTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Remote, Room, Tile}
  alias OracWeb.Ring

  # A room with this id, and with a tile for each letter.
  defp room(id, letters) do
    %Room{
      id: id,
      name: id,
      answering?: true,
      tiles: for(id <- letters, do: %Tile{id: id, name: "Watch #{id}", state: :off}),
      remote: nil,
      volume: nil
    }
  end

  defp running(room, id), do: %{room | remote: %Remote{name: "Watch #{id}", state: :on, keys: []}}

  defp fails(room, failed) do
    tiles =
      for tile <- room.tiles, do: if(tile.id == failed, do: %{tile | state: :failed}, else: tile)

    %{room | tiles: tiles}
  end

  defp rows(rooms), do: Ring.rows(rooms, & &1.tiles)

  describe "the place of the ring" do
    test "success: it begins at the first tile, or at the activity that runs" do
      den = room("den", ~w(a b c))
      assert Ring.place(Ring.rows(den), Ring.wanted(den)) == {"den", "a"}
      assert Ring.place(Ring.rows(den), Ring.wanted(running(den, "b"))) == {"den", "b"}
    end

    test "success: it begins at a tile whose push failed, so that A tries it again" do
      den = "den" |> room(~w(a b c)) |> running("a") |> fails("c")
      assert Ring.place(Ring.rows(den), Ring.wanted(den)) == {"den", "c"}
    end

    test "success: among more rooms, it begins in the room that this screen used last" do
      den = room("den", ~w(a b))
      attic = room("attic", ~w(a b))
      assert Ring.place(rows([den, attic]), Ring.wanted(attic)) == {"attic", "a"}
    end

    test "success: it stays on the tile that a person chose" do
      den = "den" |> room(~w(a b c)) |> running("b")
      assert Ring.place(Ring.rows(den), [{"den", "c"} | Ring.wanted(den)]) == {"den", "c"}
    end

    test "failure: a tile that left the list loses the ring" do
      den = room("den", ~w(a b c))
      assert Ring.place(Ring.rows(den), [{"den", "gone"} | Ring.wanted(den)]) == {"den", "a"}
    end

    test "failure: a room that does not answer has no ring, and a page without tiles has none" do
      den = %{room("den", ~w(a b)) | answering?: false}
      attic = room("attic", ~w(a b))
      assert Ring.place(rows([den, attic]), Ring.wanted(den)) == {"attic", "a"}
      assert Ring.place(rows([den]), Ring.wanted(den)) == nil
    end

    test "failure: a room without tiles has no ring" do
      den = room("den", [])
      assert Ring.place(Ring.rows(den), Ring.wanted(den)) == nil
      assert Ring.place(rows([den]), Ring.wanted(den)) == nil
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

  test "success: on the page of one room, its tiles are one row" do
    rows = Ring.rows(room("den", ~w(a b c d e)))
    assert Ring.move(rows, {"den", "d"}, :right) == {"den", "e"}
    assert Ring.move(rows, {"den", "d"}, :down) == {"den", "d"}
  end
end
