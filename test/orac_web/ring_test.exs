defmodule OracWeb.RingTest do
  use ExUnit.Case, async: true

  alias Orac.Files.Waiting
  alias Orac.House
  alias Orac.House.{Device, Panel, Remote, Room, Tile}
  alias OracWeb.{NewDevices, Ring, Tiles}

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
  defp rows(rooms), do: Ring.among_rooms(rooms, rooms, [])
  defp home(room), do: Ring.of_remote([room], room)
  defp wanted(room), do: Ring.wanted([room], room)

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

    # Else the next push would start something in another room.
    test "failure: the ring stays in a room that does not answer" do
      den = "den" |> room(~w(a b)) |> running("b")
      silent = for tile <- den.tiles, do: %{tile | answering?: false}
      den = %{den | answering?: false, tiles: silent}
      attic = room("attic", ~w(a b))
      assert Ring.place(rows([den, attic]), wanted(den)) == {"den", "b"}
    end

    test "failure: a room without tiles has no ring" do
      den = room("den", [])
      assert Ring.place(home(den), wanted(den)) == nil
      assert Ring.place(rows([den]), wanted(den)) == nil
    end
  end

  # The den has a b c, then d. The attic has a b.
  for {{room, tile}, direction, to} <- [
        {{"den", "a"}, :right, {"den", "b"}},
        {{"den", "b"}, :left, {"den", "a"}},
        {{"den", "a"}, :down, {"den", "d"}},
        {{"den", "d"}, :down, {"attic", "a"}},
        {{"attic", "b"}, :up, {"den", "d"}},
        # A row that is shorter ends below the tiles that stand past its end.
        {{"den", "c"}, :down, {"den", "d"}},
        # At an edge it stays.
        {{"den", "a"}, :left, {"den", "a"}},
        {{"den", "a"}, :up, {"den", "a"}},
        {{"den", "c"}, :right, {"den", "c"}},
        {{"den", "d"}, :right, {"den", "d"}},
        {{"attic", "b"}, :down, {"attic", "b"}}
      ] do
    test "success: #{direction} from #{tile} of the #{room} goes to #{inspect(to)}" do
      rows = rows([room("den", ~w(a b c d)), room("attic", ~w(a b))])
      assert Ring.move(rows, unquote({room, tile}), unquote(direction)) == unquote(to)
    end
  end

  test "success: on a card about a new device, the answers stand in rows of four" do
    rooms = for id <- ~w(a b c), do: room(id, [])

    lamp = %Waiting{
      id: nil,
      entity: "light.lamp",
      name: "Lamp",
      full_name: "Lamp",
      kind: :light,
      room: nil,
      what?: false
    }

    rows = [lamp] |> NewDevices.start(rooms) |> Ring.on_a_card()
    assert Ring.move(rows, {"light.lamp", "c"}, :right) == {"light.lamp", "new-room"}
    assert Ring.move(rows, {"light.lamp", "new-room"}, :right) == {"light.lamp", "new-room"}
    assert Ring.move(rows, {"light.lamp", "a"}, :down) == {"light.lamp", "hidden"}
  end

  # The made-up house, with which the app starts.
  test "invariant: from each tile of a page, the arrows reach every other one" do
    rooms = House.rooms()
    devices = for room <- rooms, do: Ring.devices(rooms, room, [])

    for rows <- [rows(rooms), Ring.settings(rooms) | devices],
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

  test "success: on the remote of one room, its tiles are one row" do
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

      assert Ring.devices([den], den, []) == [
               [{"den", "b"}, {"den", "c"}],
               [{"den", "d"}, {"den", "e"}, {"den", "f"}],
               [{"den", "g"}]
             ]
    end

    test "success: there, the lights and each group are a row above what is in them" do
      den = with_devices(room("den", ~w(a), [~w(a), ~w(lamp group plug)]), ~w(lamp plug))
      den = with_devices(%{den | lights: "lights"}, ~w(lights), members: ["lamp"])
      den = with_devices(den, ~w(group), members: ["plug"])

      assert Ring.devices([den], den, []) == [
               [{"den", "lights"}],
               [{"den", "lamp"}],
               [{"den", "group"}],
               [{"den", "plug"}]
             ]
    end

    test "success: the ring goes through the tiles of a panel, and not through its keys" do
      den = with_devices(room("den", []), ~w(a b c d))
      tiles = for id <- ~w(a b c d), do: {:tile, id, nil}
      panel = %Panel{rows: [[{:block, :brightness}], [{:unknown, "Tele"} | tiles]]}

      assert Ring.of_panel(panel, [den], den) == [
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

    # The rows of the ring are those that a person sees.
    test "invariant: it does not stop at the name of a camera either, and that name takes its place in the line" do
      row = [{:tile, "a", nil}, {:camera, "Door"}, {:tile, "b", nil}, {:tile, "c", nil}]
      den = %{room("den", ~w(a b c)) | panel: %Panel{rows: [row]}}
      assert rows([den]) == [[{"den", "a"}, {"den", "b"}], [{"den", "c"}]]

      den = with_devices(%{den | tiles: [], panel: %Panel{rows: [[], row]}}, ~w(a b c))
      assert Ring.devices([den], den, []) == [[{"den", "a"}, {"den", "b"}], [{"den", "c"}]]
    end

    test "success: a line with nothing to push is no row for the ring" do
      doors = for name <- ~w(Door Gate Garden), do: {:camera, name}
      den = with_devices(room("den", []), ~w(a))
      den = %{den | panel: %Panel{rows: [[], doors ++ [{:tile, "a", nil}]]}}
      assert Ring.devices([den], den, []) == [[{"den", "a"}]]
    end

    test "success: a tile can stand for something in another room, and keeps its place here" do
      den = room("den", ~w(a), [~w(a lamp)])
      attic = with_devices(room("attic", []), ~w(lamp))
      assert rows([den, attic]) == [[{"den", "a"}, {"den", "lamp"}]]
    end
  end

  # On the page they stand below each other, at the right.
  describe "what goes on and off, on the page of the rooms" do
    test "success: each of these ends one line of the activities, and the lights are the last one" do
      den = room("den", ~w(a b c off), [~w(a b c off lights warm)])
      den = with_devices(%{den | lights: "lights"}, ~w(lights warm), push: :acts)

      assert rows([den]) == [
               [{"den", "a"}, {"den", "b"}, {"den", "c"}, {"den", "warm"}],
               [{"den", "off"}, {"den", "lights"}]
             ]
    end

    test "success: a room with more of these than lines has one alone in each further line" do
      den = with_devices(room("den", ~w(a), [~w(a b c)]), ~w(b c), push: :acts)
      hall = with_devices(room("hall", [], [~w(d)]), ~w(d), push: :acts)
      assert rows([den, hall]) == [[{"den", "a"}, {"den", "b"}], [{"den", "c"}], [{"hall", "d"}]]
    end

    test "success: what is for the whole house is one row, and what did not answer is the last one" do
      house = with_devices(room("house", ~w(night), [~w(a night b c)]), ~w(a b), push: :acts)
      house = with_devices(%{house | house?: true}, ~w(c), push: :acts, state: :no_answer)
      den = room("den", ~w(watch))

      assert Ring.among_rooms([house, den], [house, den], Tiles.silent([house, den])) == [
               [{"house", "night"}, {"house", "a"}, {"house", "b"}],
               [{"den", "watch"}],
               [{"house", "c"}]
             ]
    end

    test "success: the ring leaves out a room that this screen does not show" do
      [den, attic] = rooms = [room("den", ~w(a)), room("attic", ~w(a))]
      assert Ring.among_rooms(rooms, [attic], []) == [[{"attic", "a"}]]
      assert Ring.among_rooms(rooms, [den], []) == [[{"den", "a"}]]
    end
  end

  test "success: in the settings, two rooms stand beside each other, and Info is below them" do
    rooms = for id <- ~w(den attic hall), do: room(id, [])

    assert Ring.settings(rooms) == [
             [{"settings", "den"}, {"settings", "attic"}],
             [{"settings", "hall"}],
             [Ring.info()]
           ]
  end

  defp with_devices(room, ids, more \\ []) do
    devices =
      for id <- ids do
        device = %Device{id: id, name: id, has: [], keys: [], off?: false, volume: nil}
        struct!(device, more)
      end

    %{room | devices: room.devices ++ devices}
  end
end
