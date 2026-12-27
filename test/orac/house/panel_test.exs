defmodule Orac.House.PanelTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Key, Panel}

  @tv [
    [{:key, :power_on, nil}, {:key, :power_off, nil}, {:block, :inputs}, :rest],
    [{:block, :remote}]
  ]
  @on_and_off [{:key, :power_on, "On"}, {:key, :power_off, "Off"}]

  # A television with a remote, two inputs and one key that no remote has.
  defp tv(more \\ []) do
    keys = [
      up: "Up",
      volume_up: "Volume up",
      power_on: "On",
      power_off: "Off",
      sleep: "Sleep",
      input_hdmi_1: "TV Box",
      input_hdmi_2: "HDMI 2"
    ]

    %{keys: keys ++ more, inputs: [:input_hdmi_1, :input_hdmi_2]}
  end

  describe "a standard panel" do
    test "success: it has its rows in their order, and each input as a key with its word" do
      assert Panel.new(@tv, @tv, tv()) == %Panel{
               rows: [
                 @on_and_off ++
                   [{:key, :input_hdmi_1, "TV Box"}, {:key, :input_hdmi_2, "HDMI 2"}] ++
                   [{:key, :sleep, "Sleep"}],
                 [{:block, :remote}]
               ]
             }
    end

    test "success: a key that a person added stands in the place for the rest" do
      %{rows: [first | _remote]} = Panel.new(@tv, @tv, tv([{"Prime Video", "Prime Video"}]))
      assert List.last(first) == {:key, "Prime Video", "Prime Video"}
    end

    test "invariant: what the thing does not have is left out, and an empty row closes" do
      light = [[{:block, :brightness}, {:block, :colours}]]

      assert Panel.new(light, light, %{blocks: [:brightness]}).rows == [[{:block, :brightness}]]
      assert Panel.new(light, light, %{keys: [power_on: "On", power_off: "Off"]}).rows == []
    end

    test "invariant: in place of the remote, each key for what plays has its place" do
      keys = for {:key, key, _word} <- Panel.in_place_of_remote([[]]), do: key
      assert Enum.sort(keys) == Enum.sort(Key.playing())
    end

    test "invariant: without an arrow or OK, the volume and the keys for what plays stand in its place" do
      radio = [volume_up: "Volume up", mute: "Mute", play: "Play", power: "Power"]

      assert Panel.new(@tv, @tv, %{keys: radio}).rows == [
               [{:key, :power, "Power"}],
               [{:block, :volume}, {:key, :play, "Play"}]
             ]

      for key <- [:up, :down, :left, :right, :ok] do
        keys = [{key, Key.label(key)} | radio]

        assert Panel.new(@tv, @tv, %{keys: keys}).rows == [
                 [{:key, :power, "Power"}],
                 [{:block, :remote}]
               ]
      end
    end

    test "success: these keys have an order of their own, and the one for both takes the place of two" do
      keys = [
        stop: "Stop",
        play: "Play",
        pause: "Pause",
        skip_back: "Back 10 s",
        skip_forward: "Skip forward"
      ]

      has = &%{keys: &1 ++ keys, blocks: [:volume]}

      assert Panel.new(@tv, @tv, has.([])).rows == [
               [
                 {:block, :volume},
                 {:key, :skip_back, "Back 10 s"},
                 {:key, :play, "Play"},
                 {:key, :pause, "Pause"},
                 {:key, :skip_forward, "Skip forward"},
                 {:key, :stop, "Stop"}
               ]
             ]

      assert Panel.new(@tv, @tv, has.(play_pause: "Play or pause")).rows == [
               [
                 {:block, :volume},
                 {:key, :skip_back, "Back 10 s"},
                 {:key, :play_pause, "Play or pause"},
                 {:key, :skip_forward, "Skip forward"},
                 {:key, :stop, "Stop"}
               ]
             ]
    end

    test "invariant: what has a place of its own does not come again there, and an empty place closes" do
      own = [[{:key, :play, nil}, {:block, :volume}], [{:block, :remote}, :rest]]
      radio = [volume_up: "Volume up", play: "Play", power: "Power"]

      assert Panel.new(own, @tv, %{keys: radio}).rows == [
               [{:key, :play, "Play"}, {:block, :volume}],
               [{:key, :power, "Power"}]
             ]

      renamed = [[{:key, :skip_back, "Again"}, {:block, :remote}]]
      skip = [skip_back: "Skip back", skip_forward: "Skip forward"]

      assert Panel.new(renamed, @tv, %{keys: skip}).rows == [
               [{:key, :skip_back, "Again"}, {:key, :skip_forward, "Skip forward"}]
             ]

      assert Panel.new(@tv, @tv, %{keys: [power: "Power"]}).rows == [[{:key, :power, "Power"}]]
    end

    for block <- [:brightness, :speed, :temperature, :position, :colours] do
      test "invariant: with the block for the #{block} on a panel, its keys do not come again" do
        keys = for key <- Panel.keys(unquote(block)), do: {key, Key.label(key)}
        has = %{blocks: [unquote(block)], keys: keys ++ [sleep: "Sleep"]}
        rows = [[{:block, unquote(block)}, :rest]]

        assert Panel.new(rows, rows, has).rows == [
                 [{:block, unquote(block)}, {:key, :sleep, "Sleep"}]
               ]
      end
    end
  end

  describe "a panel of a person's own" do
    test "success: a row with the rest alone brings the rows of the standard panel" do
      own = [[{:key, :input_hdmi_2, "PlayStation"}], [:rest]]

      assert Panel.new(own, @tv, tv()).rows == [
               [{:key, :input_hdmi_2, "PlayStation"}],
               @on_and_off ++ [{:key, :input_hdmi_1, "TV Box"}, {:key, :sleep, "Sleep"}],
               [{:block, :remote}]
             ]
    end

    test "success: beside other parts, the rest goes into their row" do
      own = [[{:block, :remote}, :rest]]

      assert Panel.new(own, @tv, tv()).rows == [
               [{:block, :remote} | @on_and_off] ++
                 [{:key, :input_hdmi_1, "TV Box"}, {:key, :input_hdmi_2, "HDMI 2"}] ++
                 [{:key, :sleep, "Sleep"}]
             ]
    end

    test "success: with no place for the rest, only what the rows name is there" do
      own = [[{:key, :power_off, nil}], [{:block, :volume}]]
      assert Panel.new(own, @tv, tv()).rows == [[{:key, :power_off, "Off"}], [{:block, :volume}]]
    end

    test "success: an input that a row names does not come again among all inputs" do
      own = [[{:key, :input_hdmi_2, nil}, {:block, :inputs}]]

      assert Panel.new(own, @tv, tv()).rows ==
               [[{:key, :input_hdmi_2, "HDMI 2"}, {:key, :input_hdmi_1, "TV Box"}]]
    end

    test "success: with one key for play and pause, the other two come only when a row names them" do
      keys = [play: "Play", pause: "Pause", play_pause: "Play or pause"]

      assert Panel.new([[:rest]], [], %{keys: keys}).rows == [
               [{:key, :play_pause, "Play or pause"}]
             ]

      assert Panel.new([[{:key, :pause, nil}, :rest]], [], %{keys: keys}).rows ==
               [[{:key, :pause, "Pause"}, {:key, :play_pause, "Play or pause"}]]
    end

    # Two of the same block would show the same thing twice, and each key can have only one place there.
    test "invariant: a block comes once, and a key can come again with another word" do
      own = [
        [{:block, :volume}, {:key, :sleep, nil}],
        [{:block, :volume}, {:key, :sleep, "Doze"}, {:key, :sleep, nil}]
      ]

      assert Panel.new(own, @tv, tv()).rows ==
               [[{:block, :volume}, {:key, :sleep, "Sleep"}], [{:key, :sleep, "Doze"}]]
    end

    test "success: a word that nobody knows keeps its place" do
      own = [[{:key, :power_on, nil}, {:unknown, "Brightnes"}, {:key, :power_off, nil}]]

      assert Panel.new(own, @tv, tv()).rows ==
               [[{:key, :power_on, "On"}, {:unknown, "Brightnes"}, {:key, :power_off, "Off"}]]
    end
  end

  describe "the panel of a room" do
    @tiles ["den/watch-tv", "den/lamp", "den/tree", "den/tv"]

    test "success: it has the tiles that are there, and the rest in the standard order" do
      own = [
        [{:tile, "den/watch-tv", nil}, {:tile, "den/gone", nil}],
        [{:tile, "den/tree", "Tree"}, :rest]
      ]

      assert Panel.room(own, [], @tiles).rows == [
               [{:tile, "den/watch-tv", nil}],
               [{:tile, "den/tree", "Tree"}, {:tile, "den/lamp", nil}, {:tile, "den/tv", nil}]
             ]
    end

    # Else the devices of a room without activities would be its row among all rooms.
    test "invariant: its first row stays, also with nothing in it, and any other one closes" do
      own = [[{:tile, "den/gone", nil}], [{:tile, "den/gone", nil}], [{:tile, "den/tv", nil}]]
      assert Panel.room(own, [], @tiles).rows == [[], [{:tile, "den/tv", nil}]]
    end

    # Its first row and its other rows are on two pages.
    test "invariant: a tile comes once on each page, also with another word" do
      own = [
        [{:tile, "den/lamp", nil}, {:tile, "den/lamp", "Lamp"}],
        [{:tile, "den/lamp", "Reading"}, {:tile, "den/tv", nil}],
        [{:tile, "den/lamp", nil}]
      ]

      assert Panel.room(own, [], @tiles).rows == [
               [{:tile, "den/lamp", nil}],
               [{:tile, "den/lamp", "Reading"}, {:tile, "den/tv", nil}]
             ]
    end

    test "success: a room with nothing to show has no rows" do
      assert Panel.room([[], [:rest]], [[], [:rest]], []) == %Panel{rows: []}
      assert Panel.room([], [], @tiles) == %Panel{rows: []}
    end
  end
end
