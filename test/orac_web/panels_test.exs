defmodule OracWeb.PanelsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Orac.Files
  alias Orac.House.{Device, Key, Panel, Remote, Room, Tile}
  alias OracWeb.{Buttons, Panels, Screens}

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
      "speaker" => {[keys: Key.sound()], [["Volume"]]},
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

    test "success: a radio has no arrows, so its volume stands in the place of the remote" do
      radio = page(@files["player"], keys: [:play, :power | Key.sound()])
      assert drawn(radio) == [["Power", "Play"], ["Volume"]]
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
      for {state, name, yellow} <- [{:on, "Turn off", ["Turn off"]}, {:off, "Turn on", []}] do
        page = page("Brightness", blocks: [:brightness], keys: @lamp, says: [state: state])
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
        %Tile{id: "den/off", name: "Off", state: :on, turns_off?: true}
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

      assert texts(devices(den), ".thing.col-start-1") == ["Tree"]
    end

    test "success: a room whose file has no devices on its panel says that it has none" do
      den = with_rows([[{:tile, "den/watch-tv", nil}]])
      assert texts(rooms(den), ".tile, p") == ["Watch TV"]
      assert texts(devices(den), ".tile, h1") == ["Den has no devices yet."]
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
    defp rooms(room, assigns \\ []),
      do: draw(&Screens.rooms/1, room, [house: "Home"] ++ assigns, "#room-#{room.id}")

    defp devices(room, assigns \\ []),
      do: draw(&Screens.devices/1, room, assigns, ".top-room, #devices, #nothing")

    defp draw(page, room, assigns, selector) do
      common = [rooms: [room, @loft], room: room, ring: nil, refused: nil, buttons: []]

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
        thing("attic/lights", "Lights", [push: :acts, state: :on] ++ lights),
        thing("attic/lamp", "Lamp", [push: :acts, state: :on] ++ @dims),
        thing("attic/blanket", "Blanket",
          push: :acts,
          state: :on,
          off_at: ~N[2026-01-02 22:40:00]
        ),
        thing("attic/tv", "TV", panel: %Panel{rows: [[{:block, :remote}]]})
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

    test "success: all of them together stand above the tiles, between darker and brighter" do
      page = devices(attic())
      assert labels(page, ".lights > *") == ["Darker", "Lights", "Brighter"]
      assert ids(page, "#devices .tile") == ["attic/lamp", "attic/blanket", "attic/tv"]
    end

    test "success: when none of them dims, they are one key, and no button belongs to a brightness" do
      attic = attic([], has: [:power], keys: [:power])
      assert labels(devices(attic), ".lights > *") == ["Lights"]
      %{panel: panel, has: has} = attic.devices |> hd() |> Panels.of_lights()
      assert Buttons.of_panel(:devices, panel.rows, has) == []
    end

    test "success: a push acts, and an arrow opens the keys of a thing that has some" do
      page = devices(attic())
      assert labels(page, ".more") == ["Lamp, more"]
      assert [more] = attributes(page, ".more", "phx-click")
      assert more =~ ~s("href":"/devices/attic/lamp")
      assert ["push", "push", opens] = attributes(page, "#devices .tile", "phx-click")
      assert opens =~ ~s("href":"/devices/attic/tv")
    end

    test "success: a tile that opens a page says so with an arrow, and among the rooms there is none" do
      assert texts(devices(attic()), ".tile:has(> .arrow)") == ["TV"]
      page = rooms(attic(panel: %Panel{rows: [[{:tile, "attic/tv", nil}]]}))
      assert texts(page, ".tile") == ["TV"]
      assert texts(page, ".arrow") == []
    end

    test "success: a button opens the arrow of the tile that has the ring, and no other one" do
      assert attributes(devices(attic()), ".more", "data-codes") == []
      page = devices(attic(), ring: {"attic", "attic/lamp"})
      assert attributes(page, ".more", "data-codes") == ["KeyX"]
    end

    test "success: a thing that goes off by itself says when, in the place of its tick" do
      page = devices(attic())
      assert texts(page, ~s([id="tile-attic-attic/blanket"] .tile-mark)) == ["Off 22:40"]
      assert labels(page, ~s([id="tile-attic-attic/lamp"] .tile-mark > *)) == ["On"]
    end

    test "success: they are among the rooms too, and the remote has only what there is to watch" do
      assert ids(rooms(attic()), ".tile") == ["attic/watch-tv", "attic/lights"]
      assert ids(home(attic()), ".tile") == ["attic/watch-tv"]
    end

    test "failure: while the other kit of the room is silent, they work, and the rest says so" do
      attic = attic(answering?: false)
      assert texts(home(attic), "h1") == ["Attic is not answering."]
      assert texts(rooms(attic), "p") == ["Not answering"]
      assert ids(rooms(attic), ".tile") == ["attic/lights"]
      assert ids(devices(attic), ".tile.dim") == ["attic/tv"]
      assert labels(devices(attic), ".lights > .key:enabled") == ["Darker", "Brighter"]
    end

    test "failure: when no light answers, all of them together are dim" do
      page = devices(attic([], state: :no_answer, has: @lamp, keys: []))
      assert labels(page, ".lights > .key:disabled") == ["Darker", "Brighter"]
      assert ids(page, ".lights > .tile.dim") == ["attic/lights"]
      assert texts(page, ".lights .tile-mark") == ["Not answering"]
    end

    test "failure: a room where nothing answers says so" do
      attic = attic(answering?: false)
      silent = for device <- attic.devices, do: %{device | state: device.state && :no_answer}
      assert texts(devices(%{attic | devices: silent}), "h1") == ["Attic is not answering."]
    end

    test "success: a room can have lights and no other device" do
      page = devices(attic(panel: %Panel{rows: [[{:tile, "attic/lights", nil}]]}))
      assert ids(page, ".tile") == ["attic/lights"]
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
      assert attributes(rooms(house), ".room-key", "data-codes") == ["Digit0"]
    end

    test "success: the page of a light stays while the other kit of its room is silent" do
      page = lamp([state: :off], answering?: false)
      assert labels(page, ".levels > .rocker") == ["Brightness"]
      assert texts(page, "h1") == []
    end

    test "failure: the page of a light that does not answer says so" do
      assert texts(lamp(state: :no_answer, keys: []), "h1, .key") == ["Lamp is not answering."]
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
    parts = ".others > .key, .levels > .rocker, .colours, .remote, .keys > .key, .tile"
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

  defp texts(page, selector), do: for(part <- LazyHTML.query(page, selector), do: words(part))

  # Without the name of the button, which only the handheld shows.
  defp words(part) do
    name = part |> LazyHTML.query(".button-name") |> LazyHTML.text()
    part |> LazyHTML.text() |> String.trim() |> String.replace_suffix(name, "") |> String.trim()
  end

  defp attributes(page, selector, name),
    do: page |> LazyHTML.query(selector) |> LazyHTML.attribute(name)

  defp repeated(list), do: Enum.uniq(list -- Enum.uniq(list))
end
