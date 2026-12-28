defmodule OracWeb.PanelsTest do
  use ExUnit.Case, async: true

  import OracWeb.TestPage, only: [attributes: 3, parts: 2, text: 1, text: 2]
  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Orac.Files
  alias Orac.House.{Device, Key, Panel, Remote, Room, Tile}
  alias OracWeb.{Buttons, Panels, Parts, Screens}

  @lamp Panel.keys(:brightness)
  @whites [:colour_warm, :colour_white, :colour_cold]
  @colours Panel.keys(:colours)
  @remote Panel.keys(:remote, Key.remote())
  @on_and_off [:power_on, :power_off]
  @blocks for {block, word} <- Files.Panel.blocks(),
              block not in [:inputs, :modes],
              do: {block, word}

  describe "a standard panel" do
    @files for {"meta/types/" <> file, text} <- Files.Standard.files(),
               Path.extname(file) == ".orac",
               into: %{},
               do: {Path.rootname(file), text}

    # What a thing of each type has, and what its page then shows, row by row. The first row of a television and of a
    # player stands beside the name.
    @types %{
      "light" => {
        [blocks: [:brightness, :colours], keys: @lamp ++ @colours],
        [["Brightness", "Colours"]]
      },
      "group" => {
        [
          blocks: [:brightness, :colours],
          keys: @lamp ++ @colours ++ Key.sound(),
          tiles: ["Ceiling", "Tree"]
        ],
        [["Brightness", "Colours", "Volume"], ["Ceiling", "Tree"]]
      },
      "speaker" => {
        [keys: [:stop, :skip_forward, :play_pause, :skip_back | Key.sound()]],
        [["Volume"], ["Skip back", "Play or pause", "Skip forward", "Stop"]]
      },
      "tv" => {
        [
          keys: @on_and_off ++ [:subtitles, :input_hdmi_1, :input_hdmi_2, :sleep | @remote],
          inputs: [:input_hdmi_1, :input_hdmi_2]
        ],
        [["On", "Off", "Sleep", "HDMI 1", "HDMI 2", "Subtitles"], ["Remote"]]
      },
      "player" => {
        [keys: @on_and_off ++ [:skip_forward | @remote]],
        [["On", "Off", "Skip forward"], ["Remote"]]
      }
    }

    test "invariant: each one that comes with Orac is here" do
      assert Map.keys(@files) == Map.keys(@types)
    end

    for {type, {has, rows}} <- @types do
      test "success: the one of a #{type} has its rows and its blocks in the order of the file" do
        assert @files[unquote(type)] |> page(unquote(has)) |> drawn() == unquote(rows)
      end
    end

    # Types that are still to come, with the panel that each one will have.
    for {type, text, has, rows} <- [
          {"thermostat", "Temperature, Modes",
           [
             blocks: [:temperature],
             keys: Panel.keys(:temperature) ++ ["Heat", "Cool"],
             modes: ["Heat", "Cool"]
           ], [["Temperature", "Heat", "Cool"]]},
          {"fan", "Speed", [blocks: [:speed], keys: Panel.keys(:speed)], [["Speed"]]},
          {"blind", "Position", [blocks: [:position], keys: Panel.keys(:position)],
           [["Position"]]},
          {"vacuum", "Start, Pause, Home", [keys: ["Start", "Pause", "Home"]],
           [["Start", "Pause", "Home"]]}
        ] do
      test "success: the one of a #{type} too" do
        assert unquote(text) |> page(unquote(has)) |> drawn() == unquote(rows)
      end
    end

    test "success: the one of a light serves every lamp" do
      dims = page(@files["light"], blocks: [:brightness], keys: @lamp)
      assert drawn(dims) == [["Brightness"]]

      whites = page(@files["light"], blocks: [:brightness, :colours], keys: @lamp ++ @whites)
      assert drawn(whites) == [["Brightness", "Colours"]]
      assert labels(whites, ".colours .key") == ["Warm", "White", "Cold"]
    end

    test "success: a radio has no arrows, so its volume and its Play stand in the place of the remote" do
      radio = page(@files["player"], keys: [:play, :power | Key.sound()])
      assert drawn(radio) == [["Power"], ["Volume"], ["Play"]]
    end
  end

  describe "a panel of a person's own" do
    test "success: its rows and its words are the person's" do
      page =
        page("Prime Video, [PlayStation](HDMI 2)\nRemote\nVolume, Off",
          keys: ["Prime Video", :input_hdmi_2, :power_off | @remote]
        )

      assert drawn(page) == [["Prime Video", "PlayStation"], ["Remote"], ["Volume", "Off"]]

      assert attributes(page, ".others .key", "data-key") == ["Prime Video", "input_hdmi_2"]
      assert texts(page, ".others .key") == ["Prime Video", "PlayStation"]
    end

    test "success: a word that the device does not have is left out, and an empty row closes" do
      page = page("On, HDMI 4, Off\nSubtitles\nColours\nRemote", keys: @on_and_off ++ @remote)
      assert drawn(page) == [["On", "Off"], ["Remote"]]
    end

    test "success: below a volume, the keys for what plays are pictures, as on a remote" do
      page = page("Volume, Skip back, Stop", keys: [:skip_back, :stop | Key.sound()])
      assert drawn(page) == [["Volume"], ["Skip back", "Stop"]]
      assert texts(page, ".plays > .key") == ["", ""]
    end

    test "success: such a key shows a word of the person's own, in the place that they gave it" do
      page = page("Volume, [Halt](Stop)", keys: [:stop | Key.sound()])
      assert drawn(page) == [["Volume", "Halt"]]
      assert texts(page, "[data-key=stop]") == ["Halt"]
    end

    test "success: such a key shows its word beside a remote, and on a thing with no volume" do
      skip = [:skip_back, :skip_forward]
      box = page("Remote\nSkip back, Skip forward", keys: skip ++ @remote)
      assert texts(box, ".keys > .key") == ["Skip back", "Skip forward"]
      cleaner = page("Start, Pause", keys: ["Start", :pause])
      assert texts(cleaner, ".keys > .key") == ["Start", "Pause"]
    end

    test "failure: a word that nobody knows is a dim key in its place, and the others work" do
      page = page("On, Brightnes, Off\nRemote", keys: @on_and_off ++ @remote)
      assert drawn(page) == [["On", "Brightnes", "Off"], ["Remote"]]
      assert labels(page, ".key:disabled") == ["Brightnes"]
    end

    test "success: the first row stands beside the name, if it has only keys and a block comes after it" do
      for {text, beside} <- [
            {"On, Off\nVolume", ["On", "Off"]},
            {"On, Off, Volume", []},
            {"On, Volume\nBrightness", []},
            {"Volume\nOn, Off", []},
            {"On\nOff", []}
          ] do
        page =
          page(text, blocks: [:brightness], keys: @on_and_off ++ Key.sound() ++ @lamp)

        assert labels(page, ".others .key") == beside
      end
    end

    # The button of the handheld that stands on it does the same.
    test "success: a key can be there twice, and both work" do
      page = page("Mute, [Quiet](Mute)\nVolume", keys: Key.sound())
      assert labels(page, "[data-key=mute]") == ["Mute", "Quiet", "Mute"]
      assert page |> attributes("[data-key=mute]", "id") |> repeated() == []
      assert page |> attributes("[data-key=mute]", "data-codes") |> Enum.uniq() == ["KeyM"]
    end
  end

  # A person who looks at such a key sees nothing else. Its name is for a screen reader.
  describe "a key with no word on it" do
    @levels [:brightness, :speed, :temperature, :position]

    @pictures %{
      "up" => ~w(up position_up),
      "down" => ~w(down position_down),
      "left" => ~w(left),
      "right" => ~w(right),
      "plus" => ~w(volume_up channel_up brightness_up speed_up temperature_up),
      "minus" => ~w(volume_down channel_down brightness_down speed_down temperature_down),
      "play_pause" => ~w(play_pause),
      "play" => ~w(play),
      "pause" => ~w(pause),
      "rewind" => ~w(rewind),
      "fast_forward" => ~w(fast_forward),
      "skip_back" => ~w(skip_back),
      "skip_forward" => ~w(skip_forward),
      "stop" => ~w(stop),
      "record" => ~w(record)
    }

    test "success: it has the picture of what it does" do
      levels = Enum.map_join(@levels, ", ", &@blocks[&1])
      keys = @remote ++ Enum.flat_map(@levels, &Panel.keys/1)
      remote = page("Remote\n" <> levels, blocks: @levels, keys: keys)

      plays = [:skip_back, :play, :pause, :skip_forward | Key.sound()]
      speaker = page("Volume, Skip back, Play, Pause, Skip forward", keys: plays)

      wanted = for {picture, keys} <- @pictures, key <- keys, do: {key, picture(picture)}
      assert Map.merge(pictures(remote), pictures(speaker)) == Map.new(wanted)
    end

    test "success: one with a colour for a name has a bar of that colour" do
      page = page("Remote", keys: @remote)

      for colour <- ~w(red green yellow blue),
          do: assert([_one] = attributes(page, "[data-key=#{colour}] > .bg-#{colour}", "class"))
    end

    # The style sheet has three columns for them, and fills one row after the other.
    test "success: each arrow stands on its side of OK" do
      arrows = "Remote" |> page(keys: @remote) |> attributes(".arrows > .key", "data-key")

      assert Enum.chunk_every(arrows, 3) == [
               ~w(back up home),
               ~w(left ok right),
               ~w(menu down info)
             ]
    end

    # The picture on each key that has one.
    defp pictures(page) do
      for key <- LazyHTML.query(page, "[data-key]"),
          [_one] = drawn <- [key |> LazyHTML.query(".key-icon") |> LazyHTML.to_tree()],
          [name] = LazyHTML.attribute(key, "data-key"),
          into: %{},
          do: {name, drawn}
    end

    defp picture(name) do
      (&Parts.icon/1)
      |> render_component(name: name, class: "key-icon")
      |> LazyHTML.from_fragment()
      |> LazyHTML.to_tree()
    end
  end

  describe "a block" do
    for {block, word} <- @blocks do
      test "invariant: each key of #{word} is there once, and a finger and a button can press it" do
        page =
          page(unquote(word), blocks: [unquote(block)], keys: Panel.keys(unquote(block)))

        assert drawn(page) == [[unquote(word)]]
        keys = Panel.keys(unquote(block), Panel.keys(unquote(block)))
        works = attributes(page, "[data-key]:enabled", "data-key")
        assert Enum.sort(works) == keys |> Enum.map(&to_string/1) |> Enum.sort()

        codes = attributes(page, "[data-key]", "data-codes")
        assert "" not in codes
        assert codes |> Enum.flat_map(&String.split/1) |> repeated() == []
        assert page |> attributes("[id]", "id") |> repeated() == []
      end
    end

    test "success: the middle of a level is a key, if the thing has the key that stands there" do
      for {block, keys, middle} <- [
            {:volume, Key.sound(), ["mute"]},
            {:volume, [:volume_up, :volume_down], []},
            {:brightness, @lamp, ["power"]},
            {:speed, [:speed_up, :speed_down], []},
            {:temperature, Panel.keys(:temperature), []}
          ] do
        page = page(@blocks[block], blocks: [block], keys: keys)
        assert attributes(page, ".rocker > :nth-child(2)", "data-key") == middle
      end
    end

    test "success: a fan with a lamp has one power, and it stands in the middle of both levels" do
      keys = Enum.uniq(@lamp ++ Panel.keys(:speed))
      page = page("Brightness, Speed", blocks: [:brightness, :speed], keys: keys)
      assert attributes(page, ".rocker > :nth-child(2)", "data-key") == ["power", "power"]
      assert page |> attributes("[data-key]", "id") |> repeated() == []
    end

    test "success: a position always has its stop, and it is dim when the thing cannot stop" do
      page = page("Position", blocks: [:position], keys: [:position_up, :position_down])
      assert attributes(page, ".rocker > :nth-child(2)", "data-key") == ["position_stop"]
      assert attributes(page, "[data-key]:disabled", "data-key") == ["position_stop"]
    end

    test "success: a level shows what it is at, and another one beside it does not" do
      has = [blocks: [:brightness], keys: Key.sound() ++ @lamp]
      volume = page("Volume, Brightness", [volume: 35] ++ has)
      assert texts(volume, "[aria-label=Volume] .level") == ["35"]
      assert texts(volume, "[aria-label=Brightness] .level") == [""]

      brightness = page("Volume, Brightness", [says: [levels: %{brightness: 60}]] ++ has)
      assert texts(brightness, "[aria-label=Volume] .level") == [""]
      assert texts(brightness, "[aria-label=Brightness] .level") == ["60"]
    end

    test "success: the middle of a light is yellow while it is on, and its name says what a press does" do
      for {state, turns, name, yellow} <- [
            {:on, :off, "Turn off", ["Turn off"]},
            {:off, :on, "Turn on", []},
            # After an Off that failed, and while one is on its way, the next push is an Off too.
            {:failed, :off, "Turn off", []},
            {:changing, :off, "Turn off", []}
          ] do
        says = [state: state, turns: turns]
        page = page("Brightness", blocks: [:brightness], keys: @lamp, says: says)
        assert labels(page, "[data-key=power]") == [name]
        assert labels(page, ".key.is-on") == yellow
      end
    end

    test "success: the colour that a light has now is marked" do
      page = page("Colours", blocks: [:colours], keys: @colours, says: [chosen: [:colour_warm]])
      assert labels(page, ".chosen") == ["Warm"]
      assert labels(page, "[aria-pressed=true]") == ["Warm"]
    end

    test "success: the one key for play and pause stands in the remote, or the only one that the thing has" do
      for {has, there} <- [
            {[:play_pause, :play, :pause], "play_pause"},
            {[:play], "play"},
            {[:pause], "pause"},
            {[], "play_pause"}
          ] do
        page = page("Remote", keys: [:ok | has])
        assert attributes(page, "[data-key^=pla], [data-key=pause]", "data-key") == [there]
      end
    end

    test "success: a key with another word on this device shows it, also in the remote" do
      page =
        page("Remote", keys: @remote, words: %{menu: "Settings", ok: "Select", red: "Delete"})

      assert texts(page, "[data-key=menu]") == ["Settings"]
      assert labels(page, "[data-key=ok]") == ["Select"]
      assert texts(page, "[data-key=red]") == ["Delete"]
      assert texts(page, "[data-key=green]") == [""]
    end
  end

  describe "the tiles of a room" do
    # The Den has something to watch and three devices. The switch has no panel. In the Loft there is a lamp.
    @den %Room{
      id: "den",
      name: "Den",
      answering?: true,
      tiles: [
        %Tile{id: "den/watch-tv", name: "Watch TV", state: :off},
        %Tile{id: "den/off", name: "Off", state: :on, turns_off?: true, room_off?: true}
      ],
      remote: nil,
      volume: nil,
      devices: [
        %Device{
          id: "den/tv",
          name: "TV",
          has: [:ok],
          keys: [:ok],
          off?: false,
          volume: nil,
          panel: %Panel{rows: [[{:block, :remote}]]}
        },
        %Device{id: "den/tree", name: "Tree", has: [], keys: [], off?: false, volume: nil}
      ],
      panel: %Panel{
        rows: [
          [{:tile, "den/watch-tv", nil}, {:tile, "den/off", nil}],
          [{:tile, "den/tv", nil}, {:tile, "den/tree", nil}]
        ]
      }
    }

    @loft %Room{
      id: "loft",
      name: "Loft",
      answering?: true,
      tiles: [],
      remote: nil,
      volume: nil,
      devices: [
        %Device{id: "loft/lamp", name: "Lamp", has: [], keys: [], off?: false, volume: nil}
      ],
      panel: %Panel{rows: [[], [{:tile, "loft/lamp", nil}]]}
    }

    test "success: the first row is on the remote and among the rooms, and the others among the devices" do
      assert texts(home(@den), ".tile") == ["Watch TV", "Off"]
      assert texts(rooms(@den), ".tile") == ["Watch TV", "Off"]
      assert texts(devices(@den), ".tile") == ["TV", "Tree"]
    end

    test "success: a row of the file begins a new line" do
      den =
        with_rows([
          [],
          [{:tile, "den/tv", nil}],
          [{:tile, "den/tree", nil}, {:tile, "den/off", nil}]
        ])

      assert for(line <- LazyHTML.query(devices(den), ".things"), do: texts(line, ".tile")) == [
               ["TV"],
               ["Tree", "Off"]
             ]
    end

    test "success: a room whose file has no devices on its panel says that it has none" do
      den = with_rows([[{:tile, "den/watch-tv", nil}]])
      assert texts(rooms(den), ".tile, p") == ["Watch TV"]
      assert texts(devices(den), ".tile, h1") == ["Den has no devices yet."]
    end

    test "success: a room with nothing in it says the same on both of its pages" do
      den = with_rows([])

      for page <- [home(den), devices(den)],
          do: assert(texts(page, ".tile, h1") == ["Den has no devices yet."])
    end

    test "success: a camera is a device too, also on a page that cannot show its picture" do
      den = with_rows([[], [{:camera, "Door"}]])
      assert texts(devices(den), "#nothing") == []
      assert texts(home(den), "#nothing") == ["Den has no activities yet."]
    end

    test "success: a push opens the page of a device, and does the whole job of anything else" do
      page = devices(with_rows([[], [{:tile, "den/tv", nil}, {:tile, "den/tree", nil}]]))
      assert [opens, "push"] = attributes(page, ".tile", "phx-click")
      assert opens =~ ~s("href":"/devices/den/tv")
      assert attributes(page, ".tile", "phx-value-tile") == ["den/tree"]
    end

    test "failure: a word that nobody knows is a dim tile in its place, and the others work" do
      den =
        with_rows([
          [{:tile, "den/watch-tv", nil}, {:unknown, "Lihgts"}, {:tile, "den/off", nil}],
          [{:unknown, "Tre"}, {:tile, "den/tv", nil}]
        ])

      for page <- [home(den), rooms(den)] do
        assert texts(page, ".tile") == ["Watch TV", "Lihgts", "Off"]
        assert texts(page, ".tile:disabled") == ["Lihgts"]
      end

      assert texts(devices(den), ".tile") == ["Tre", "TV"]
      assert texts(devices(den), ".tile:disabled") == ["Tre"]
    end

    test "success: a panel can name something of another room, with a word of a person's own" do
      den = with_rows([[{:tile, "den/watch-tv", nil}, {:tile, "loft/lamp", "Upstairs"}]])
      page = rooms(den, refused: {"loft", "loft/lamp"})
      assert texts(page, ".tile") == ["Watch TV", "Upstairs"]
      assert attributes(page, ~s([id="tile-den-loft/lamp"]), "data-state") == ["failed"]
    end

    test "success: the remote of what runs can have tiles too" do
      remote = %Remote{
        id: "den/watch-tv",
        name: "Watch TV",
        state: :on,
        has: @remote,
        keys: @remote,
        panel: %Panel{rows: [[{:block, :remote}], [{:tile, "den/tree", nil}, {:unknown, "Tre"}]]}
      }

      page = home(%{@den | remote: remote})
      assert drawn(page) == [["Remote"], ["Tree", "Tre"]]
      assert attributes(page, "#panel .tile", "phx-value-tile") == ["den/tree"]
    end

    defp with_rows(rows), do: %{@den | panel: %Panel{rows: rows}}

    defp home(room) do
      buttons = Buttons.of_panel(:remote, [[{:block, :remote}]], [])
      draw(&Screens.home/1, room, [buttons: buttons], ".top, #panel, #nothing")
    end

    # This page has every room. Here is the part with this one.
    defp rooms(room, assigns \\ [], selector \\ nil) do
      assigns = [house: "Home", shown: [room, @loft]] ++ assigns
      draw(&Screens.rooms/1, room, assigns, selector || "#room-#{room.id}")
    end

    defp devices(room, assigns \\ []),
      do: draw(&Screens.devices/1, room, assigns, ".top-room, #devices, #nothing")

    defp draw(page, room, assigns, selector) do
      common = [
        rooms: [room, @loft],
        room: room,
        silent: [],
        ring: nil,
        refused: nil,
        buttons: []
      ]

      page
      |> render_component(Keyword.merge(common, assigns))
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(selector)
    end
  end

  # The Attic has something to watch, a lamp, a plug and a television. `Lights` is all of its lights together.
  describe "the lights of a room" do
    @dims [has: @lamp, keys: @lamp, panel: %Panel{rows: [[{:block, :brightness}]]}]

    defp attic(more \\ [], lights \\ @dims) do
      devices = [
        thing(
          "attic/lights",
          "Lights",
          [push: :acts, state: :on, members: ["attic/lamp"]] ++ lights
        ),
        thing("attic/lamp", "Lamp", [push: :acts, state: :on] ++ @dims),
        thing("attic/blanket", "Blanket",
          push: :acts,
          state: :on,
          off_at: ~N[2026-01-02 22:40:00]
        ),
        thing("attic/tv", "TV", is: ["tv"], panel: %Panel{rows: [[{:block, :remote}]]})
      ]

      first = [{:tile, "attic/watch-tv", nil}, {:tile, "attic/lights", nil}]

      room = %Room{
        id: "attic",
        name: "Attic",
        answering?: true,
        tiles: [%Tile{id: "attic/watch-tv", name: "Watch TV", state: :off}],
        remote: nil,
        volume: nil,
        lights: "attic/lights",
        devices: devices,
        panel: %Panel{rows: [first, for(%{id: id} <- devices, do: {:tile, id, nil})]}
      }

      struct!(room, more)
    end

    defp thing(id, name, more),
      do: struct!(%Device{id: id, name: name, has: [], keys: [], off?: false, volume: nil}, more)

    # What does not answer, as Orac.House says it: a television and a hub are silent with their room.
    defp silent(room, ids) do
      devices =
        for device <- room.devices,
            do: if(device.id in ids, do: %{device | state: :no_answer, keys: []}, else: device)

      tiles = for tile <- room.tiles, do: %{tile | answering?: false}
      %{room | answering?: false, devices: devices, tiles: tiles}
    end

    test "success: all of them together stand above the lamps, between darker and brighter" do
      page = devices(attic())
      assert labels(page, ".together > *") == ["Darker", "Lights", "Brighter"]
      assert ids(page, "#devices .tile") == ["attic/lamp", "attic/blanket", "attic/tv"]
    end

    test "success: when none of them dims, they are one key, and no button belongs to a brightness" do
      attic = attic([], has: [:power], keys: [:power])
      assert labels(devices(attic), ".together > *") == ["Lights"]
      %{panel: panel, has: has} = attic.devices |> hd() |> Panels.of_lights()
      assert Buttons.of_panel(:devices, panel.rows, has) == []
    end

    test "success: what goes on and off has a switch, and what opens a page has an arrow" do
      page = devices(attic())
      switches = ["attic/lights", "attic/lamp", "attic/blanket"]
      assert ids(page, "[role=switch]") == switches
      assert ids(page, "button:has(> .switch)") == switches
      assert texts(page, ".tile:has(> .opens)") == ["TV"]
    end

    # A person who cannot see the page hears the state too.
    test "success: a switch says what is so now" do
      for {state, checked} <- [on: "true", off: "false", changing: "false", no_answer: "false"] do
        page = devices(attic([], state: state))
        assert attributes(page, ".wide", "aria-checked") == [checked]
        assert attributes(page, ".wide", "data-state") == [to_string(state)]
      end
    end

    test "success: a push acts, and an arrow opens the keys of a thing that has some" do
      page = devices(attic())
      assert labels(page, ".more") == ["Lamp, more"]
      assert [more] = attributes(page, ".more", "phx-click")
      assert more =~ ~s("href":"/devices/attic/lamp")
      assert ["push", "push", opens] = attributes(page, "#devices .tile", "phx-click")
      assert opens =~ ~s("href":"/devices/attic/tv")
    end

    test "success: among the rooms there is no arrow" do
      page = rooms(attic(panel: %Panel{rows: [[{:tile, "attic/tv", nil}]]}))
      assert texts(page, ".tile") == ["TV"]
      assert texts(page, ".opens, .more") == []
    end

    test "success: a button opens the arrow of the tile that has the ring, and no other one" do
      assert attributes(devices(attic()), ".more", "data-codes") == []
      page = devices(attic(), ring: {"attic", "attic/lamp"})
      assert attributes(page, ".more", "data-codes") == ["KeyX"]
    end

    test "success: a thing that goes off by itself says until when it is on" do
      page = devices(attic())
      assert texts(page, ~s([id="tile-attic-attic/blanket"] .says)) == ["On until 22:40"]
      assert texts(page, ~s([id="tile-attic-attic/lamp"] .says)) == []
    end

    test "success: when that is more than a day away, it says the day too" do
      time = NaiveDateTime.add(Orac.Clock.now(), 2, :day)
      blanket = &if(&1.id == "attic/blanket", do: %{&1 | off_at: time}, else: &1)
      attic = attic()
      page = devices(%{attic | devices: Enum.map(attic.devices, blanket)})

      assert texts(page, ~s([id="tile-attic-attic/blanket"] .says)) ==
               [Calendar.strftime(time, "On until %a %H:%M")]
    end

    test "success: they are among the rooms too, and the remote has only what there is to watch" do
      page = rooms(attic())
      assert ids(page, ".tile") == ["attic/watch-tv"]
      assert ids(page, ".switches > [role=switch]") == ["attic/lights"]
      assert ids(home(attic()), ".tile, [role=switch]") == ["attic/watch-tv"]
    end

    test "failure: while the other kit of the room is silent, they work, and the rest says so" do
      attic = silent(attic(), ["attic/tv"])
      assert texts(home(attic), "#away") == ["TV is not answering."]
      assert ids(rooms(attic), ".tile.dim") == ["attic/watch-tv"]
      assert ids(rooms(attic), "[role=switch]:not([disabled])") == ["attic/lights"]
      assert ids(devices(attic), ".tile.dim") == ["attic/tv"]
      assert labels(devices(attic), ".together > .key:enabled") == ["Darker", "Brighter"]
    end

    # A switch would say that they are off, and nobody knows that.
    test "failure: when no light answers, all of them together are dim, and have no switch" do
      page = devices(attic([], state: :no_answer, has: @lamp, keys: []))
      assert labels(page, ".together > .key:disabled") == ["Darker", "Brighter"]
      assert ids(page, ".together > .dim") == ["attic/lights"]
      assert texts(page, ".together .says") == ["Not answering"]
      assert texts(page, ".together .switch") == []
    end

    test "failure: a room where nothing answers keeps all its tiles, and each one says so" do
      attic = silent(attic(), for(%{id: id} <- attic().devices, do: id))

      assert ids(devices(attic), ".tile, [role=switch]") ==
               ids(devices(attic()), ".tile, [role=switch]")

      assert attic |> devices() |> texts(".says") |> Enum.uniq() == ["Not answering"]
    end

    test "success: a room can have lights and no other device" do
      page = devices(attic(panel: %Panel{rows: [[{:tile, "attic/lights", nil}]]}))
      assert ids(page, ".tile, [role=switch]") == ["attic/lights"]
      assert texts(page, "h1") == []
    end

    test "success: the name of a room with nothing to watch opens its devices" do
      hall = %{attic() | tiles: [], panel: %Panel{rows: [[{:tile, "attic/lights", nil}]]}}
      assert labels(rooms(attic()), ".room-key") == ["Attic, the remote"]
      assert labels(rooms(hall), ".room-key") == ["Attic, the devices"]
    end

    test "success: the whole house comes first in the list, and has the number 0" do
      house = attic(house?: true)
      assert Screens.numbered([house, @loft]) == [{house, 0}, {@loft, 1}]
      assert Screens.numbered([@loft, house]) == [{@loft, 1}, {house, 2}]
      page = rooms(house, [], ".top-rooms")
      assert labels(page, ".room-key") == ["Attic, the devices"]
      assert attributes(page, ".room-key", "data-codes") == ["Digit0"]
    end

    test "success: the first line of the page of the rooms has the logo" do
      page = rooms(attic(), [], ".top-rooms")
      assert attributes(page, "#logo", "alt") == ["Orac"]
      assert [src] = attributes(page, "#logo", "src")
      assert File.exists?(Application.app_dir(:orac, "priv/static" <> src))
    end

    # There is no room for more on a phone (`.beside-long` in assets/css/app.css).
    test "success: beside a long name of the whole house, the logo can do without its word" do
      for {name, logos} <- [{"Home", 0}, {"The Old Mill", 1}] do
        page = rooms(attic(house?: true, name: name), [], ".top-rooms")
        assert length(attributes(page, "#logo.beside-long", "id")) == logos
      end
    end

    test "success: the page of a light stays while the other kit of its room is silent" do
      page = lamp([state: :off], answering?: false)
      assert labels(page, ".levels > .rocker") == ["Brightness"]
      assert texts(page, "h1") == []
    end

    test "failure: the page of a light that does not answer says so, and its keys stay" do
      page = lamp(state: :no_answer, keys: [])
      assert texts(page, "#away") == ["Not answering."]
      assert attributes(page, ".key:disabled", "id") == attributes(lamp(state: :on), ".key", "id")
    end

    test "success: while a light changes, its page says so in the place of the room" do
      assert texts(lamp(state: :on), ".device-room") == ["Attic"]
      changing = lamp(state: :changing, keys: [])
      assert texts(changing, ".device-room, h1") == []
      assert labels(changing, ".levels > .rocker") == ["Brightness"]
    end

    test "success: the page of a group has its things, also when it has no key" do
      panel = %Panel{rows: [[{:tile, "attic/blanket", nil}, {:tile, "attic/lamp", "Night Lamp"}]]}
      blankets = thing("attic/blankets", "Blankets", push: :acts, state: :off, panel: panel)
      page = of_thing(attic(), blankets)
      assert ids(page, ".tile") == ["attic/blanket", "attic/lamp"]
      assert labels(page, ".more") == ["Night Lamp, more"]
      assert texts(page, "h1") == []
    end

    # A card over the keys that stays would also lie over the way to its lamps.
    test "failure: the page of a silent group says so only after a push on one of its dim keys" do
      panel = %Panel{rows: [[{:block, :brightness}], [{:tile, "attic/lamp", nil}]]}
      warm = thing("attic/warm", "Warm", push: :acts, state: :no_answer, panel: panel)
      page = of_thing(attic(), warm)
      assert texts(page, "#away-now[hidden]") == ["Not answering."]
      assert attributes(page, "#away", "id") == []
      assert ids(page, ".tile") == ["attic/lamp"]
    end

    test "success: a group stands above what is in it, on the page of the room too" do
      group = [push: :acts, state: :off, members: ["attic/blanket"]]
      panel = %Panel{rows: [[{:block, :brightness}], [{:tile, "attic/blanket", nil}]]}

      for {more, arrows} <- [{[], ["Lamp, more"]}, {[panel: panel], ["Lamp, more", "Warm, more"]}] do
        room = attic()
        warm = thing("attic/warm", "Warm", group ++ more)
        first = [{:tile, "attic/warm", nil} | hd(room.panel.rows)]
        rows = [first | tl(room.panel.rows)]
        room = %{room | devices: [warm | room.devices], panel: %Panel{rows: rows}}
        page = devices(room)

        in_parts =
          for part <- LazyHTML.query(page, ".part"), do: ids(part, "[role=switch], .tile")

        warm = ["attic/warm", "attic/blanket"]
        assert in_parts == [["attic/lights", "attic/lamp"], warm, ["attic/tv"]]
        assert labels(page, ".more") == arrows
        assert ids(rooms(room), "[role=switch]") == ["attic/warm", "attic/lights"]
      end
    end

    # The page of the lamp, with what it says of itself, and what its room does.
    defp lamp(says, room \\ []) do
      %{devices: [_lights, lamp | _others]} = attic = attic(room)
      of_thing(attic, struct!(lamp, says))
    end

    defp of_thing(room, device),
      do: draw(&Screens.device/1, room, [device: device], ".top-device, #panel, #nothing")

    # The things behind these tiles, by the id of each one.
    defp ids(page, selector),
      do:
        page
        |> attributes(selector, "id")
        |> Enum.map(&String.replace_prefix(&1, "tile-attic-", ""))
  end

  # The page of a thing with this panel. `has` is what the thing has, and in `says` what it says of itself.
  defp page(text, has) do
    keys = has[:keys] || []
    tiles = for name <- has[:tiles] || [], do: %Tile{id: name, name: name, state: :off}
    own = for key <- keys, is_binary(key), do: {key, {:key, key, nil}}
    members = for %{id: id} <- tiles, do: {id, {:tile, id, nil}}

    {rows, _wrong} =
      text
      |> Files.Panel.read()
      |> Files.Panel.parts(own ++ members ++ Files.Panel.words(), "this thing")

    panel =
      Panel.new(rows, rows, %{
        blocks: has[:blocks] || [],
        keys: for(key <- keys, do: {key, if(is_binary(key), do: key, else: Key.label(key))}),
        inputs: has[:inputs] || [],
        modes: has[:modes] || [],
        tiles: for(%{id: id} <- tiles, do: id)
      })

    volume = if level = has[:volume], do: %{level: level, muted?: false}

    device = %Device{
      id: "it",
      name: "It",
      has: keys,
      keys: keys,
      off?: false,
      volume: volume,
      panel: panel,
      words: has[:words] || %{}
    }

    device = struct!(device, has[:says] || [])

    room = %Room{
      id: "den",
      name: "Den",
      answering?: true,
      tiles: tiles,
      remote: nil,
      volume: nil,
      devices: [device],
      panel: %Panel{rows: [[], [{:tile, "it", nil}]]}
    }

    (&Screens.device/1)
    |> render_component(
      rooms: [room],
      room: room,
      device: device,
      refused: nil,
      buttons: Buttons.of_panel(:device, panel.rows, keys)
    )
    |> LazyHTML.from_fragment()
  end

  # What stands in each row, from the top to the bottom: a block by its name, and a key or a tile by its word.
  defp drawn(page) do
    parts =
      ".others > .key, .levels > .rocker, .colours, .remote, .plays > .key, .keys > .key, .tile"

    for row <- LazyHTML.query(page, ".others, .panel-row"), do: labels(row, parts)
  end

  defp labels(page, selector) do
    for part <- LazyHTML.query(page, selector) do
      [{_tag, attributes, _children}] = LazyHTML.to_tree(part)
      label(Map.new(attributes), part)
    end
  end

  defp label(%{"class" => "remote"}, _part), do: "Remote"
  defp label(%{"aria-label" => label}, _part), do: label
  defp label(_no_label, part), do: words(part)

  defp texts(page, selector), do: for(part <- parts(page, selector), do: words(part))

  # Without the name of the button, which only the handheld shows.
  defp words(part),
    do: part |> text() |> String.replace_suffix(text(part, ".button-name"), "") |> String.trim()

  defp repeated(list), do: Enum.uniq(list -- Enum.uniq(list))
end
