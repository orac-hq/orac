defmodule OracWeb.TilesTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Device, Panel, Remote, Room, Tile}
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

  # In a house with some hundred devices, a look through all of them for each tile makes a page slow.
  test "invariant: the look for something in its own room goes into no other room" do
    nobody_looks_here = %{@den | tiles: :nobody_looks_here}
    assert %Tiles{name: "Lamp"} = Tiles.at([nobody_looks_here, @loft], {"loft", "loft/lamp"})
  end

  test "invariant: only a device with a panel has a page" do
    paths = for id <- ["den/tv", "den/tree", "den/lamp"], do: Tiles.at(@rooms, {"den", id}).path
    assert paths == ["/devices/den/tv", nil, nil]
  end

  test "success: a tile has the language of its name, and a word of Orac has none" do
    off = %Tile{id: "den/off", name: "Off", state: :off}
    den = %{@den | language: "de", tiles: [off | @den.tiles]}
    row = [{:tile, "den/lamp", nil}, {:tile, "den/lamp", "Leselampe"}, {:tile, "den/off", nil}]
    assert for(tile <- Tiles.items([den], den, row), do: tile.lang) == ["de", "de", nil]
  end

  test "failure: what is gone has no tile, and leaves no gap" do
    assert Tiles.at(@rooms, {"den", "den/gone"}) == nil
    row = [{:tile, "den/gone", nil}, {:unknown, "Tre"}, {:tile, "den/tv", nil}]
    assert [{:unknown, "Tre"}, %Tiles{}] = items = Tiles.items(@rooms, @den, row)
    assert Tiles.places(items) == [{"den", "den/tv"}]
  end

  # A push on it asks what it switches (`OracWeb.SettingUp`).
  test "success: a switch that nobody has named has a tile, with no state, no switch and no page" do
    gate = %Device{
      id: "den/gate",
      name: "Gate",
      has: [],
      keys: [],
      off?: false,
      volume: nil,
      push: :names
    }

    assert %Tiles{name: "Gate", state: nil, path: nil, more: nil} =
             tile = Tiles.at([%{@den | devices: [gate]}], {"den", "den/gate"})

    refute Tiles.switch?(tile)
  end

  test "failure: Off has no mark while something runs in its room, eg a Roku that has no Off" do
    roku = %Remote{id: "den/watch-roku", name: "Watch Roku", state: :on, keys: []}

    shown = fn room_off?, state, remote ->
      off = %Tile{id: "den/x", name: "Off", state: state, turns_off?: true, room_off?: room_off?}
      Tiles.at([%{@den | tiles: [off], remote: remote}], {"den", off.id}).state
    end

    assert for(state <- [:on, :changing, :failed], do: shown.(true, state, roku)) ==
             [:off, :changing, :failed]

    assert shown.(true, :on, nil) == :on
    # One that turns only a part of the room off says whether that part is off.
    assert shown.(false, :on, roku) == :on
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
        members: ["hall/lamp"],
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
        [{:tile, "hall/lights", nil}, {:tile, "hall/watch-tv", nil}, {:unknown, "Tre"}],
        [{:tile, "hall/lights", nil}, {:tile, "hall/lamp", nil}],
        [{:tile, "hall/tv", "Telly"}]
      ]
    }
  }

  describe "the row of a room among all rooms" do
    test "success: it is the first row of the panel, and what goes on and off stands apart in it" do
      assert names(Tiles.among_rooms([@hall], @hall, [])) == ["Watch TV", "Tre"]
      assert names(Tiles.switches([@hall], @hall, [])) == ["Lights"]
      assert Tiles.among_rooms(@rooms, @loft, []) ++ Tiles.switches(@rooms, @loft, []) == []
    end

    # So a thumb finds the lights at the same place in each room.
    test "success: the lights of the room are the last of its switches, also when the file has them first" do
      hall = @hall |> with_devices([plug("hall/blanket", "Blanket")]) |> add(0, "hall/blanket")
      assert names(Tiles.switches([hall], hall, [])) == ["Blanket", "Lights"]
    end

    test "success: a thing that asks before it goes off has a switch too" do
      hall = @hall |> with_devices([plug("hall/freezer", "Freezer", push: :asks)])
      assert Tiles.switch?(Tiles.at([hall], {"hall", "hall/freezer"}))

      for item <- [Tiles.at([hall], {"hall", "hall/tv"}), {:unknown, "Tre"}],
          do: refute(Tiles.switch?(item))
    end

    # Mostly it is back after some seconds. An activity with only lamps works without the television.
    test "failure: while the kit of a room is silent, each tile keeps its place, and says how it is" do
      dark = %Tile{id: "hall/dark", name: "Dark", state: :off, turns_off?: true}
      hall = %{@hall | tiles: @hall.tiles ++ [dark]}
      hall = hall |> add(0, "hall/tv") |> add(0, "hall/dark")

      [watch_tv, dark] = hall.tiles
      silent = %{hall | answering?: false, tiles: [%{watch_tv | answering?: false}, dark]}
      silent = with_state(silent, "hall/tv", :no_answer)

      places = &(&1 |> Tiles.among_rooms(&2, []) |> Tiles.places())
      assert places.([silent], silent) == places.([hall], hall)

      tiles = Tiles.among_rooms([silent], silent, [])

      assert for(%Tiles{name: name, state: state} <- tiles, do: {name, state}) ==
               [{"Dark", :off}, {"TV", :no_answer}, {"Watch TV", :no_answer}]
    end

    # Else a lamp that somebody took to another house is the first thing on the page.
    test "failure: what is for the whole house and did not answer comes after the last room" do
      house = with_state(%{@hall | house?: true}, "hall/lights", :no_answer)
      silent = Tiles.silent([house, @loft])
      assert silent == [{"hall", "hall/lights"}]
      assert Tiles.switches([house, @loft], house, silent) == []
      assert names(Tiles.last([house, @loft], silent)) == ["Lights"]
    end

    test "invariant: nothing moves while the page is open" do
      house = %{@hall | house?: true}
      no_answer = with_state(house, "hall/lights", :no_answer)

      # It fell silent after the page opened, and it came back after the page opened.
      for {now, silent, in_the_row, last} <- [
            {no_answer, Tiles.silent([house]), ["Lights"], []},
            {house, Tiles.silent([no_answer]), [], ["Lights"]}
          ] do
        assert names(Tiles.switches([now], now, silent)) == in_the_row
        assert names(Tiles.last([now], silent)) == last
      end
    end

    test "failure: in a room, what does not answer keeps its place" do
      hall = with_state(@hall, "hall/lights", :no_answer)
      silent = Tiles.silent([hall])
      assert names(Tiles.switches([hall], hall, silent)) == ["Lights"]
      assert Tiles.last([hall], silent) == []
    end
  end

  describe "the remote of a room" do
    # A page asks this for each room after each change, and a room can have a hundred devices.
    test "invariant: the first activity of a room says that it has one, and nobody looks at the rest" do
      hall = with_rows(@hall, [[{:tile, "hall/watch-tv", nil}], :nobody_looks_here])
      assert Tiles.remote?([hall], hall)
    end

    test "success: it has the activities of the first row, and no device" do
      assert names(Tiles.of_remote([@hall], @hall)) == ["Watch TV", "Tre"]
    end

    # So the first line of a person's file can have only a tree, and the room keeps its remote.
    test "success: it has the activities of the other rows too, each one once" do
      [first | others] = @hall.panel.rows
      watch_tv = {:tile, "hall/watch-tv", nil}

      below =
        with_rows(@hall, [[{:tile, "hall/lamp", nil}, {:unknown, "Tre"}], [watch_tv] | others])

      assert names(Tiles.among_rooms([below], below, [])) == ["Tre"]
      assert names(Tiles.of_remote([below], below)) == ["Watch TV"]
      assert Tiles.remote?([below], below)

      twice = with_rows(@hall, [first, [watch_tv] | others])
      assert names(Tiles.of_remote([twice], twice)) == ["Watch TV", "Tre"]
    end
  end

  # `OracWeb.AppCameras.rooms/2` puts it there, in the place of its tile.
  describe "the name of a camera, on a page that cannot show its picture" do
    test "success: it stands among the devices, with the language of the home" do
      rows = [[], [{:tile, "hall/tv", nil}, {:camera, "Tür"}]]
      hall = with_rows(%{@hall | language: "de", lights: nil}, rows)

      assert [{nil, [%Tiles{name: "TV"}, {:camera, "Tür", "de"}]}] =
               Tiles.parts([hall], hall, [])
    end

    test "invariant: it is not on the remote, also when it stands beside an activity" do
      hall = with_rows(@hall, [[{:tile, "hall/watch-tv", nil}, {:camera, "Door"}]])
      assert [hall] |> Tiles.of_remote(hall) |> names() == ["Watch TV"]
    end
  end

  describe "what is away" do
    # What Orac.House says of an activity while its Apple TV is away.
    @no_apple_tv %Tile{
      id: "hall/watch-apple-tv",
      name: "Watch Apple TV",
      state: :off,
      answering?: false,
      silent: ["Apple TV"]
    }

    # And while its TV is off, and Home Assistant cannot turn it on.
    @cannot_turn_on %Tile{
      id: "hall/watch-tv",
      name: "Watch TV",
      state: :off,
      answering?: false,
      cannot_turn_on: ["TV"]
    }

    test "success: it is nothing while an activity can start" do
      assert Tiles.away([@hall], @hall) == nil
      hall = with_activity(@hall, @no_apple_tv)
      assert Tiles.away([hall], hall) == nil
    end

    test "failure: in a silent room, it is the one thing that plays there, and no lamp" do
      hall = with_state(silent_hall(), "hall/lamp", :no_answer)
      assert Tiles.away([hall], hall) == {:no_answer, "TV"}
    end

    test "failure: with a second one that plays, it is the room" do
      player = plug("hall/roku", "Roku", is: ["roku", "player"], state: :no_answer)
      hall = with_devices(silent_hall(), [player])
      assert Tiles.away([hall], hall) == {:no_answer, "Hall"}
    end

    test "failure: while its activity runs, it is what that one needs" do
      hall = with_activity(@hall, @no_apple_tv)
      runs = &%Remote{id: &1, name: "", state: :on, keys: []}
      one = %{hall | remote: runs.("hall/watch-apple-tv")}
      assert Tiles.away([one], one) == {:no_answer, "Apple TV"}
      another = %{hall | remote: runs.("hall/watch-tv")}
      assert Tiles.away([another], another) == nil
    end

    test "failure: where the rest of the room answers, it is the first of several things" do
      hall = running_hall(answering?: false, silent: ["Box", "Speaker", "Lamp"])
      assert Tiles.away([hall], hall) == {:no_answer, "Box"}
    end

    test "failure: a TV that Home Assistant cannot turn on is the reason, and not the room" do
      hall = %{@hall | tiles: [@cannot_turn_on]}
      assert Tiles.away([hall], hall) == {:cannot_turn_on, ["TV"]}
      box = %{@cannot_turn_on | id: "hall/watch-box", cannot_turn_on: ["Box", "TV"]}
      both = with_activity(hall, box)
      assert Tiles.away([both], both) == {:cannot_turn_on, ["Box", "TV"]}
    end

    test "failure: beside it, what does not answer is the reason" do
      hall = with_activity(%{@hall | tiles: [@cannot_turn_on]}, @no_apple_tv)
      assert Tiles.away([hall], hall) == {:no_answer, "Apple TV"}
    end

    test "success: it is no reason while something else can start" do
      hall = with_activity(@hall, %{@cannot_turn_on | id: "hall/watch-box"})
      assert Tiles.away([hall], hall) == nil
    end

    test "success: it is nothing while only a lamp of the activity is away" do
      hall = running_hall(answering?: true, silent: ["Lamp"])
      assert Tiles.away([hall], hall) == nil
    end

    test "success: the whole house has no remote, so there it is nothing" do
      house = %{silent_hall() | house?: true}
      assert Tiles.away([house], house) == nil
    end

    defp silent_hall do
      [watch_tv] = @hall.tiles
      hall = %{@hall | answering?: false, tiles: [%{watch_tv | answering?: false}]}
      with_device(hall, "hall/tv", &%{&1 | is: ["lg-tv", "tv"], state: :no_answer})
    end

    # Its one activity runs, and `says` is what its tile says of itself.
    defp running_hall(says) do
      [%{id: id} = watch_tv] = @hall.tiles
      remote = %Remote{id: id, name: "", state: :on, keys: []}
      %{@hall | remote: remote, tiles: [struct!(watch_tv, [state: :on] ++ says)]}
    end

    defp with_activity(hall, %Tile{id: id} = tile),
      do: add(%{hall | tiles: hall.tiles ++ [tile]}, 0, id)
  end

  describe "what a push does" do
    test "success: each kind of thing has a push of its own" do
      camera = plug("hall/camera", "Camera", push: :looks)
      gate = plug("hall/gate", "Gate", push: :names)
      heater = plug("hall/heater", "Heater", push: :asks)
      rooms = [@den, with_devices(@hall, [camera, gate, heater])]

      for {id, push} <- [
            {"hall/tv", {:open, "/devices/hall/tv"}},
            {"hall/lamp", {:push, {"hall", "hall/lamp"}}},
            {"hall/heater", {:push, {"hall", "hall/heater"}}},
            {"hall/watch-tv", {:push, {"hall", "hall/watch-tv"}}},
            {"hall/camera", {:look, camera}},
            {"hall/gate", {:name, {"hall", "hall/gate"}}}
          ],
          do: assert({id, Tiles.push(rooms, {"den", id}, nil)} == {id, push})
    end

    test "failure: a thing that does not answer does nothing. Its page and the picture of a camera still open" do
      camera = plug("hall/camera", "Camera", push: :looks, state: :no_answer)
      heater = plug("hall/heater", "Heater", push: :asks, state: :no_answer)
      gate = plug("hall/gate", "Gate", push: :names, state: :no_answer)
      silent = @hall |> with_state("hall/tv", :no_answer) |> with_devices([camera, heater, gate])

      for {id, push} <- [
            {"hall/heater", :nothing},
            {"hall/gate", :nothing},
            {"hall/camera", {:look, camera}},
            {"hall/tv", {:open, "/devices/hall/tv"}}
          ],
          do: assert({id, Tiles.push([silent], {"hall", id}, nil)} == {id, push})
    end

    test "failure: an activity that can do nothing now leads to the remote that says what is away" do
      hall = silent_hall()
      push = &Tiles.push([hall, @den], {"hall", "hall/watch-tv"}, &1)
      assert push.(nil) == {:go_to, hall}
      assert push.("den") == {:go_to, hall}
      assert push.("hall") == :point
    end

    test "failure: where another activity can start, no remote says what is away, so the house does" do
      hall = with_activity(@hall, @no_apple_tv)
      of = {"hall", "hall/watch-apple-tv"}

      for remote <- [nil, "hall"],
          do: assert({remote, Tiles.push([hall], of, remote)} == {remote, {:push, of}})
    end

    test "failure: an activity that cannot start leads to its own card, while another one can" do
      hall = with_activity(@hall, %{@cannot_turn_on | id: "hall/watch-box"})
      of = {"hall", "hall/watch-box"}

      for remote <- [nil, "hall"],
          do: assert({remote, Tiles.push([hall], of, remote)} == {remote, {:by_hand, hall, of}})

      only = %{hall | tiles: [%{@cannot_turn_on | id: "hall/watch-box"}]}
      assert Tiles.push([only], of, nil) == {:go_to, only}
      assert Tiles.push([only], of, "hall") == :point
    end

    test "failure: for a tile that is gone, the house says so" do
      gone = {"hall", "hall/gone"}
      assert Tiles.push([@hall], gone, nil) == {:push, gone}
    end
  end

  describe "the page of the devices of a room" do
    test "success: it has the lights with each lamp, and then the other rows of the panel" do
      assert parts(@hall) == [{"Lights", ["Lamp"]}, {nil, ["Telly"]}]
      assert %Tiles{place: {"hall", "hall/lights"}} = Tiles.lights([@hall], @hall)
      assert Tiles.lights(@rooms, @loft) == nil
    end

    # So a person finds each device and its panel on the page of its room.
    test "success: a device that only the first row names is there too" do
      with_tv = add(@hall, 0, "hall/tv")
      assert parts(with_tv) == [{"Lights", ["Lamp"]}, {nil, ["Telly"]}]

      no_telly = with_rows(with_tv, Enum.take(with_tv.panel.rows, 2))
      assert parts(no_telly) == [{"Lights", ["Lamp"]}, {nil, ["TV"]}]
    end

    test "success: a light that is alone in its room and just goes on and off is there once" do
      alone = with_panel(@hall, "hall/lights", @only_a_lamp)
      assert Tiles.lights([alone], alone) == nil
      assert parts(alone) == [{nil, ["Lamp"]}, {nil, ["Telly"]}]

      two =
        with_panel(@hall, "hall/lights", [[{:tile, "hall/lamp", nil}, {:tile, "hall/b", nil}]])

      assert %Tiles{name: "Lights"} = Tiles.lights([two], two)
    end

    # The file of the room can leave the light itself out.
    test "invariant: a room with a light has a tile for it" do
      hall = with_panel(@hall, "hall/lights", @only_a_lamp)
      hall = with_rows(hall, Enum.take(hall.panel.rows, 1))
      assert parts(hall) == [{"Lights", []}]
    end

    test "success: each group stands above what is in it, and that is nowhere else on the page" do
      blankets = [plug("hall/left", "Left"), plug("hall/right", "Right")]
      group = plug("hall/blankets", "Blankets", members: ["hall/right", "hall/left"])
      hall = with_devices(@hall, [group | blankets])
      hall = Enum.reduce(~w(left blankets right), hall, &add(&2, 1, "hall/" <> &1))

      assert parts(hall) == [
               {"Lights", ["Lamp"]},
               {"Blankets", ["Right", "Left"]},
               {nil, ["Telly"]}
             ]
    end

    # So the file of a room need not name what is in its group.
    test "success: a group has what is in another room too, and a push there goes to that room" do
      group = plug("hall/blankets", "Blankets", members: ["den/tree", "den/gone"])
      hall = @hall |> with_devices([group]) |> add(2, "hall/blankets")

      parts = Tiles.parts([hall, @den], hall, [])
      assert [{_lights, _lamp}, {%Tiles{name: "Blankets"}, [tree]}, _telly] = parts
      assert %Tiles{name: "Tree", place: {"hall", "den/tree"}, of: {"den", "den/tree"}} = tree
    end

    test "success: a thing that is in two groups stands below the first one" do
      groups = for name <- ~w(Warm Cosy), do: plug("hall/" <> name, name, members: ["hall/left"])
      hall = with_devices(@hall, [plug("hall/left", "Left") | groups])
      hall = hall |> add(2, "hall/Cosy") |> add(2, "hall/Warm")
      assert [_lights, {"Warm", ["Left"]}, {"Cosy", []}, {nil, ["Telly"]}] = parts(hall)
    end

    test "failure: what did not answer when the page opened is the last one in its part" do
      lamps = [plug("hall/tree", "Tree", state: :no_answer), plug("hall/desk", "Desk")]
      hall = with_devices(@hall, lamps)
      hall = Enum.reduce(~w(desk tree), hall, &add(&2, 2, "hall/" <> &1))
      silent = Tiles.silent([hall])
      assert parts(hall) == [{"Lights", ["Lamp"]}, {nil, ["Tree", "Desk", "Telly"]}]
      assert parts(hall, silent) == [{"Lights", ["Lamp"]}, {nil, ["Desk", "Telly", "Tree"]}]
    end

    test "failure: when nothing in a group answered, it comes after everything else" do
      hall = with_state(@hall, "hall/lights", :no_answer)
      assert parts(hall, Tiles.silent([hall])) == [{nil, ["Telly"]}, {"Lights", ["Lamp"]}]
    end
  end

  defp with_rows(room, rows), do: %{room | panel: %Panel{rows: rows}}

  # One more tile, at the start of this row of the panel.
  defp add(room, row, id),
    do: with_rows(room, List.update_at(room.panel.rows, row, &[{:tile, id, nil} | &1]))

  defp with_devices(room, devices), do: %{room | devices: room.devices ++ devices}
  defp with_panel(room, id, rows), do: with_device(room, id, &%{&1 | panel: %Panel{rows: rows}})
  defp with_state(room, id, state), do: with_device(room, id, &%{&1 | state: state})

  defp with_device(room, id, change) do
    devices =
      for device <- room.devices, do: if(device.id == id, do: change.(device), else: device)

    %{room | devices: devices}
  end

  # Something that just goes on and off.
  defp plug(id, name, more \\ []) do
    plug = %Device{
      id: id,
      name: name,
      state: :off,
      push: :acts,
      has: [],
      keys: [],
      off?: false,
      volume: nil
    }

    struct!(plug, more)
  end

  defp parts(room, silent \\ []) do
    for {group, items} <- Tiles.parts([room], room, silent),
        do: {group && name(group), names(items)}
  end

  defp names(items), do: Enum.map(items, &name/1)
  defp name(%Tiles{name: name}), do: name
  defp name({:unknown, word}), do: word
  defp name({:camera, name, _lang}), do: name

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

  # What is in a group stands right below it on the page of its room.
  test "success: a group has an arrow only when it has keys, eg for a level" do
    tiles = [[{:tile, "hall/lamp", nil}]]

    for {rows, more} <- [{tiles, nil}, {[[{:block, :brightness}] | tiles], "/devices/hall/warm"}] do
      group = plug("hall/warm", "Warm", members: ["hall/lamp"], panel: %Panel{rows: rows})
      assert %Tiles{more: ^more} = Tiles.at([with_devices(@hall, [group])], {"hall", "hall/warm"})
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
