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

  # The Hall has something to watch, a lamp and a television. All its lights together stand in both rows.
  @only_a_lamp [[{:tile, "hall/lamp", nil}]]
  @hall %Room{
    id: "hall",
    name: "Hall",
    answering?: true,
    tiles: [%Tile{id: "hall/watch-tv", name: "Watch TV", state: :off}],
    remote: nil,
    volume: nil,
    lights: "hall/lights",
    devices: [
      %Device{
        id: "hall/lights",
        name: "Lights",
        state: :on,
        push: :acts,
        has: [],
        keys: [],
        off?: false,
        volume: nil,
        panel: %Panel{rows: [[{:block, :brightness}] | @only_a_lamp]}
      },
      %Device{
        id: "hall/lamp",
        name: "Lamp",
        state: :on,
        push: :acts,
        has: [:power],
        keys: [:power],
        off?: false,
        volume: nil,
        panel: %Panel{rows: [[{:block, :brightness}]]}
      },
      %Device{
        id: "hall/tv",
        name: "TV",
        has: [:ok],
        keys: [:ok],
        off?: false,
        volume: nil,
        panel: %Panel{rows: [[{:block, :remote}]]}
      }
    ],
    panel: %Panel{
      rows: [
        [{:tile, "hall/watch-tv", nil}, {:tile, "hall/lights", nil}, {:unknown, "Tre"}],
        [{:tile, "hall/lights", nil}, {:tile, "hall/lamp", nil}],
        [{:tile, "hall/tv", "Telly"}]
      ]
    }
  }

  describe "the rows of a page" do
    test "success: the first one is the row of the room among all rooms" do
      assert names(:rooms, @hall) == [["Watch TV", "Lights", "Tre"]]
      assert Tiles.rows(:rooms, @rooms, @loft) == []
    end

    test "success: the remote has the activities of that row, and no device" do
      assert names(:home, @hall) == [["Watch TV", "Tre"]]
    end

    # So the first line of a person's file can have only a tree, and the room keeps its remote.
    test "success: the remote has the activities of the other rows too, each one once" do
      [first | others] = @hall.panel.rows
      watch_tv = {:tile, "hall/watch-tv", nil}

      below =
        with_rows(@hall, [[{:tile, "hall/lamp", nil}, {:unknown, "Tre"}], [watch_tv] | others])

      assert names(:rooms, below) == [["Lamp", "Tre"]]
      assert names(:home, below) == [["Watch TV"]]
      assert Tiles.remote?([below], below)
      assert names(:home, with_rows(@hall, [first, [watch_tv] | others])) == [["Watch TV", "Tre"]]
    end

    test "success: the others are the page of the room, without all its lights together" do
      assert names(:devices, @hall) == [["Lamp"], ["Telly"]]
      assert %Tiles{name: "Lights", place: {"hall", "hall/lights"}} = Tiles.lights([@hall], @hall)
      assert Tiles.lights(@rooms, @loft) == nil
    end

    # So a person finds each device and its panel on the page of its room.
    test "success: a device that only the first row names comes first on the page of the room" do
      [first | others] = @hall.panel.rows
      more = [first ++ [{:tile, "hall/tv", nil}, {:tile, "hall/lamp", nil}] | others]
      assert names(:devices, with_rows(@hall, more)) == [["Lamp"], ["Telly"]]
      assert names(:devices, with_rows(@hall, Enum.take(more, 2))) == [["TV"], ["Lamp"]]
      assert names(:devices, with_rows(@hall, Enum.take(more, 1))) == [["TV", "Lamp"]]
    end

    test "success: a light that is alone in its room and just goes on and off is there once" do
      alone = with_panel(@hall, "hall/lights", @only_a_lamp)

      two =
        with_panel(@hall, "hall/lights", [[{:tile, "hall/lamp", nil}, {:tile, "hall/tv", nil}]])

      assert Tiles.lights([alone], alone) == nil
      assert %Tiles{name: "Lights"} = Tiles.lights([two], two)
    end

    # The file of the room can leave the light itself out.
    test "invariant: a room with a light has a tile for it" do
      hall = with_panel(@hall, "hall/lights", @only_a_lamp)
      hall = with_rows(hall, Enum.take(hall.panel.rows, 1))
      assert names(:devices, hall) == []
      assert %Tiles{name: "Lights"} = Tiles.lights([hall], hall)
    end

    test "failure: while the kit of a room is silent, only what speaks for itself stays in its row" do
      silent = %{@hall | answering?: false}
      assert names(:rooms, silent) == [["Lights"]]

      assert [%Tiles{state: :on}, %Tiles{state: :no_answer}] =
               Enum.concat(Tiles.rows(:devices, [silent], silent))
    end

    defp with_rows(room, rows), do: %{room | panel: %Panel{rows: rows}}

    defp with_panel(room, id, rows) do
      devices =
        for device <- room.devices,
            do: if(device.id == id, do: %{device | panel: %Panel{rows: rows}}, else: device)

      %{room | devices: devices}
    end

    defp names(page, room),
      do: for(row <- Tiles.rows(page, [room], room), do: Enum.map(row, &name/1))

    defp name(%Tiles{name: name}), do: name
    defp name({:unknown, word}), do: word
  end

  test "success: a push on a light acts, and an arrow opens its page. A television opens its own" do
    for {id, path, more} <- [
          {"hall/lamp", nil, "/devices/hall/lamp"},
          {"hall/tv", "/devices/hall/tv", nil},
          {"hall/watch-tv", nil, nil},
          # On the page of the room, each of these lights has a tile of its own.
          {"hall/lights", nil, nil}
        ] do
      assert %Tiles{path: ^path, more: ^more} = Tiles.at([@hall], {"hall", id})
    end
  end

  test "success: a room has a remote when it has something to watch. The whole house has none" do
    lights = %{@hall | tiles: [], panel: %Panel{rows: [[{:tile, "hall/lights", nil}]]}}
    house = %{@hall | house?: true}

    assert for(room <- [@hall, lights, house], do: Tiles.remote?([room], room)) == [
             true,
             false,
             false
           ]
  end
end
