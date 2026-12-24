defmodule Orac.House.PanelTest do
  use ExUnit.Case, async: true

  alias Orac.House.Panel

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

    test "invariant: the keys for the sound alone make no remote" do
      rows = [[{:block, :remote}, {:block, :volume}]]

      assert Panel.new(rows, rows, %{keys: [volume_up: "Volume up"]}).rows == [
               [{:block, :volume}]
             ]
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

    test "success: a word that nobody knows keeps its place" do
      own = [[{:key, :power_on, nil}, {:unknown, "Brightnes"}, {:key, :power_off, nil}]]

      assert Panel.new(own, @tv, tv()).rows ==
               [[{:key, :power_on, "On"}, {:unknown, "Brightnes"}, {:key, :power_off, "Off"}]]
    end
  end

  test "success: the panel of a room has the tiles that are there, and the rest in the standard order" do
    own = [
      [{:tile, "den/watch-tv", nil}, {:tile, "den/gone", nil}],
      [{:tile, "den/tree", "Tree"}, :rest]
    ]

    tiles = ["den/watch-tv", "den/lamp", "den/tree", "den/tv"]

    assert Panel.new(own, [], %{tiles: tiles}).rows == [
             [{:tile, "den/watch-tv", nil}],
             [{:tile, "den/tree", "Tree"}, {:tile, "den/lamp", nil}, {:tile, "den/tv", nil}]
           ]
  end
end
