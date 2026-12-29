defmodule Orac.Files.CatalogTest do
  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.{Mistake, Type}
  alias Orac.House.Key

  # A thing of this type with these lines, as the only one of a house, and the messages.
  defp thing(type, lines \\ "") do
    text = "type: #{type}\nentity: media_player.a\n" <> lines
    {[%{rooms: [room]}], mistakes} = Files.read(%{"home/a/thing.device" => text})
    {List.last(room.devices), Enum.map(mistakes, &Mistake.message/1)}
  end

  defp type(files) do
    {_houses, mistakes} = Files.read(files)
    Enum.map(mistakes, &Mistake.message/1)
  end

  defp keys({thing, []}), do: for(%{key: key} <- thing.type.keys, do: key)

  test "success: the types of Orac have no mistake" do
    assert Files.read(%{}) == {[], []}
  end

  # Each command in the files of Orac's types, with the type.
  defp commands do
    for {path, text} <- Files.Standard.files(),
        [_line, command] <- Regex.scan(~r/^  .+: (.+)$/m, text),
        do: {Path.basename(path, ".device"), command}
  end

  # The types with keys of their own, except that of a hub.
  defp makes do
    for {path, text} <- Files.Standard.files(),
        type = Path.basename(path, ".device"),
        text =~ ~r/^keys:$/m and type != "harmony",
        do: type
  end

  # A person who adds a type reads these two when a test fails: what has to go out of its file, and what is not in it.
  defp too_much(commands),
    do: for({type, command} <- commands, do: "take #{command} out of priv/types/#{type}.device")

  defp missing(type, wanted) do
    for key <- wanted -- keys(thing(type)),
        do: "priv/types/#{type}.device has no key #{Key.label(key)}"
  end

  # A hub and a TV know such commands too. One wrong press could take a device out of the house.
  test "invariant: no type of Orac has a key that changes the set-up of a device" do
    assert {"harmony", "PowerToggle"} in commands() and {"samsung-tv", "KEY_HOME"} in commands()

    changes =
      for {_type, command} = one <- commands(),
          command =~ ~r/factory|service|pair|in-st|boot|reset|update|_arc/i,
          do: one

    assert too_much(changes) == []
  end

  # A TV can be on while Orac thinks that it is off. So On and Off are two actions of Home Assistant. A hub has one key for both
  # too, for a device that has no other.
  test "invariant: no type of Orac has one key for on and off, except that of a hub" do
    powers = for {_type, command} = one <- commands(), command =~ ~r/power|standby/i, do: one
    {hub, others} = Enum.split_with(powers, &match?({"harmony", _command}, &1))
    assert hub != []
    assert too_much(others) == []
  end

  # Some boxes with channels have no Home.
  test "invariant: a TV or a player of a make has the arrows, OK and Back" do
    assert "sony-tv" in makes() and "android-box" in makes()
    assert Enum.flat_map(makes(), &missing(&1, ~w(up down left right ok back)a)) == []
  end

  test "invariant: a TV of a make goes on and off too, and has its volume" do
    tvs = for type <- makes(), {%{type: %{is: is}}, []} = thing(type), "tv" in is, do: type
    assert "sony-tv" in tvs

    assert Enum.flat_map(tvs, &missing(&1, ~w(power_on power_off volume_up volume_down mute)a)) ==
             []
  end

  test "success: a light can do what its type says, and it has a key for each" do
    {lamp, []} = found = thing("light")

    assert lamp.type.blocks == [:brightness, :colours]

    assert keys(found) ==
             ~w(power_on power_off brightness_up power brightness_down colour_warm colour_white colour_cold)a ++
               ~w(colour_red colour_orange colour_yellow colour_green colour_blue colour_purple)a
  end

  test "success: a word is the one of the thing itself first, and then the first one of all" do
    {lamp, []} = thing("light")
    assert Type.key(lamp.type, "Red") == {:ok, :colour_red}

    {tv, []} = thing("samsung-tv")
    assert Type.key(tv.type, "Red") == {:ok, :red}

    {tree, []} = thing("switch", "keys:\n  Red: KEY_RED\n")
    assert Type.key(tree.type, "Red") == {:ok, :red}
  end

  # Without such a word, no file could give a thing that key.
  test "invariant: a thing can have each key of Orac by a word after can" do
    assert Key.all() -- Type.keys_of(Type.abilities()) == []
  end

  test "success: a file can leave out a block, and a key that is in it" do
    assert keys(thing("samsung-tv", "without: Volume, Mute\n")) ==
             keys(thing("samsung-tv", "without: Volume\n"))
  end

  test "success: without a block, a thing has none of its keys" do
    refute :brightness_up in keys(thing("light", "without: Brightness\n"))
    assert [:power_on, :power_off | _colours] = keys(thing("light", "without: Brightness\n"))
    refute Enum.any?(Key.sound(), &(&1 in keys(thing("speaker", "without: Volume\n"))))

    without_remote = keys(thing("samsung-tv", "without: Remote\n"))
    assert Enum.all?([:volume_up, :volume_down, :mute, :input_hdmi], &(&1 in without_remote))
    refute Enum.any?([:up, :ok, :guide, :digit_1], &(&1 in without_remote))

    refute Enum.any?(
             [:input, :input_tv, :input_hdmi],
             &(&1 in keys(thing("samsung-tv", "without: Inputs\n")))
           )
  end

  # The block has no place for each of these keys, eg for the Skip back of a Roku or the Last channel of a Samsung TV.
  test "invariant: without its remote, a TV or a player of a make has no key that comes with one" do
    of_a_remote = Type.keys_of(~w(keys channels))
    assert :skip_back in of_a_remote and :last_channel in of_a_remote

    left =
      for type <- makes(),
          key <- keys(thing(type, "without: Remote\n")),
          key in of_a_remote,
          do: {type, key}

    assert left == []
  end

  test "success: a type can leave out what such a thing has no key for yet" do
    files = %{
      "meta/types/robot.device" => "can: power, modes\n",
      "meta/types/old-robot.device" => "type: robot\nwithout: Modes\n"
    }

    {[%{rooms: [room]}], []} =
      Files.read(Map.put(files, "home/a/robot.device", "type: old-robot\nentity: vacuum.a\n"))

    assert [%{type: %{is: ["old-robot", "robot"], blocks: []}}] = room.devices
  end

  test "success: a TV with Roku inside goes off and has a volume, and a box with Roku has neither" do
    tv = keys(thing("roku-tv"))

    assert Enum.all?(
             [:power_on, :power_off, :volume_up, :mute, :input_hdmi_1, :home],
             &(&1 in tv)
           )

    box = keys(thing("roku"))
    assert :home in box
    refute Enum.any?([:power_on, :power_off, :volume_up, :mute, :input_hdmi_1], &(&1 in box))
  end

  test "success: an old Apple TV has the arrows and Home, and nothing that only a new one takes" do
    old = keys(thing("old-apple-tv"))
    assert Enum.all?([:up, :down, :left, :right, :ok, :back, :home, :play, :pause], &(&1 in old))
    refute Enum.any?([:power_on, :power_off, :volume_up, :volume_down, :mute], &(&1 in old))
  end

  test "success: an old Samsung TV goes on and off, and the file of one TV can leave that out" do
    assert [:power_on, :power_off | _others] = keys(thing("old-samsung-tv"))

    refute Enum.any?(
             [:power_on, :power_off],
             &(&1 in keys(thing("old-samsung-tv", "without: On, Off\n")))
           )
  end

  test "success: a type says how such a thing wakes, and how it takes its keys" do
    {apple_tv, []} = thing("apple-tv")
    assert %{connect_first?: true, more_wakes: 3, keys_at_once?: false} = apple_tv.type

    {tv, []} = thing("samsung-tv")
    assert %{connect_first?: false, more_wakes: 0, keys_at_once?: true, hold: nil} = tv.type
  end

  test "success: a type that builds on another one can change that" do
    files = %{
      "meta/types/my-player.device" => "type: apple-tv\nconnect first: no\nmore wakes: 1\n",
      "home/a/player.device" => "type: my-player\nentity: media_player.a\n"
    }

    assert {[%{rooms: [%{devices: [player]}]}], []} = Files.read(files)
    assert %{connect_first?: false, more_wakes: 1} = player.type
  end

  test "success: a type can do more than the one that it builds on, and no key comes twice" do
    # With a hub, a thing has each key that its type can have.
    files = %{
      "meta/types/cable-box.device" => "type: player\ncan: power, channels\nwithout: Volume\n",
      "home/a/box.device" => "type: cable-box\nhub: remote.a\nhub name: Box\n",
      "home/b/player.device" => "type: player\nhub: remote.a\nhub name: Player\n"
    }

    assert {[%{rooms: [%{devices: [box]}, %{devices: [player]}]}], []} = Files.read(files)
    assert box.type.is == ["cable-box", "player"]

    {box, player} = {keys({box, []}), keys({player, []})}

    assert Enum.sort(box -- player) ==
             ~w(blue channel_down channel_up digit_0 digit_1 digit_2 digit_3 digit_4 digit_5 digit_6 digit_7 digit_8)a ++
               ~w(digit_9 green guide last_channel list record red yellow)a

    assert player -- box == [:volume_up, :volume_down]
  end

  test "success: a hub holds the keys of its things as long as its own type says" do
    files = %{"home/a/tv.device" => "type: tv\nhub: remote.a\nhub name: TV\n"}
    assert {[%{rooms: [%{devices: [%{type: %{hold: 0.2}}]}]}], []} = Files.read(files)

    files = Map.put(files, "meta/types/harmony.device", "type: harmony\nhold: 1 second\n")
    assert {[%{rooms: [%{devices: [%{type: %{hold: 1.0}}]}]}], []} = Files.read(files)
  end

  test "success: another name for a key counts everywhere, and the old one still works" do
    {tv, []} = thing("samsung-tv", "rename:\n  HDMI: TV Box\n  OK: Select\nask: Select\n")

    assert tv.type.ask == [:ok]
    assert Type.input(tv.type, "TV Box") == {:ok, :input_hdmi}
    assert Type.input(tv.type, "HDMI") == {:ok, :input_hdmi}
  end

  test "success: a new key has its word as its name, and the command goes to the thing" do
    {tv, []} = thing("samsung-tv", "keys:\n  Netflix: KEY_NETFLIX\ninputs:\n  Cable: KEY_CABLE\n")

    assert Enum.take(tv.type.keys, -2) == [
             %{
               key: "Netflix",
               words: ["Netflix"],
               input?: false,
               command: "KEY_NETFLIX",
               by_hub: nil
             },
             %{key: "Cable", words: ["Cable"], input?: true, command: "KEY_CABLE", by_hub: nil}
           ]
  end

  test "success: a key that is there already gets another command, also by the name that a person gave it" do
    files = %{
      "meta/types/my-tv.device" =>
        "type: samsung-tv\nkeys:\n  Netflix: a\nrename:\n  HDMI: TV Box\n",
      "home/a/tv.device" =>
        "type: my-tv\nentity: media_player.a\nkeys:\n  netflix: b\n  TV Box: c\n"
    }

    {[%{rooms: [%{devices: [tv]}]}], []} = Files.read(files)

    assert for(
             %{key: key} = one <- tv.type.keys,
             key in ["Netflix", "netflix", :input_hdmi],
             do: {key, one.command}
           ) ==
             [{:input_hdmi, "c"}, {"Netflix", "b"}]
  end

  for {lines, says} <- [
        {"rename:\n  Remote: Keys\n",
         "Remote keeps its own words. Rename only a button or an input"},
        {"rename:\n  OK: Remote\n", "Remote is there already. Take another word"},
        {"ask: Inputs\n", "Inputs is more than one button. Write one of them"},
        {"input: HDMI\n", "there is no tv in this room"}
      ] do
    test "failure: a line that such a thing cannot have says why: #{inspect(lines)}" do
      {_thing, [message]} =
        thing("tv", "keys:\n  OK: ok\ninputs:\n  Cable: c\n" <> unquote(lines))

      assert String.ends_with?(message, ": " <> unquote(says))
    end
  end

  for {text, says} <- [
        {"fits: roku", "meta/types/a.device: write what this type builds on, eg type: player"},
        {"type: a", "meta/types/a.device, line 1: this type builds on itself"},
        {"type: player\nmore wakes: many",
         "meta/types/a.device, line 2: write a number from 0 to 9, like this: more wakes: 3"},
        {"type: player\nhold: long",
         "meta/types/a.device, line 2: write a number of seconds, like this: hold: 0.2 seconds"},
        {"type: player\nkeys at once: always", "meta/types/a.device, line 2: write yes or no"},
        {"type: playr", "meta/types/a.device, line 1: there is no type playr. Is it player?"},
        {"can: power, brightnes",
         "meta/types/a.device, line 1: nothing can brightnes. Is it brightness?"},
        {"type: player\ncan: channels, brightnes",
         "meta/types/a.device, line 2: nothing can brightnes. Is it brightness?"},
        {"type: player\ncan: text",
         "meta/types/a.device, line 2: take the word text out, because a roku and an apple-tv take a text by themselves"},
        {"type: player\nname: A", "meta/types/a.device, line 2: a type has no line name"},
        {"type: player\nask: Of", "meta/types/a.device, line 2: a player has no Of. Is it Off?"}
      ] do
    test "failure: a type with a mistake says what to write: #{inspect(text)}" do
      assert type(%{"meta/types/a.device" => unquote(text)}) == [unquote(says)]
    end
  end

  test "failure: types that build on each other in a circle say so, and one that needs them does too" do
    files = %{
      "meta/types/a.device" => "type: b\n",
      "meta/types/b.device" => "can: power\n",
      "meta/types/c.device" => "type: d\n",
      "meta/types/d.device" => "type: e\n",
      "meta/types/e.device" => "type: c\n",
      "meta/types/f.device" => "type: c\n"
    }

    assert type(files) == [
             "meta/types/c.device, line 1: c builds on d, d builds on e, and e builds on c, so one of them needs another type",
             "meta/types/d.device, line 1: d builds on e, e builds on c, and c builds on d, so one of them needs another type",
             "meta/types/e.device, line 1: e builds on c, c builds on d, and d builds on e, so one of them needs another type",
             "meta/types/f.device, line 1: the type c has a mistake in its own file"
           ]
  end

  test "failure: a panel in the folder of the types needs its type, and words of it" do
    files = %{
      "meta/types/ligth.orac" => "Brightness\n",
      "meta/types/light.orac" => "Brightness, Netflix\n",
      "meta/types/a.device" => "type: playr\n",
      "meta/types/a.orac" => "Netflix\n"
    }

    assert type(files) == [
             "meta/types/a.device, line 1: there is no type playr. Is it player?",
             "meta/types/light.orac, line 1: a light has no Netflix",
             "meta/types/ligth.orac: there is no type ligth. Is it light?"
           ]
  end

  test "failure: a broken type of a person takes only the things that need it" do
    files = %{
      "meta/types/harmony.device" => "tpye: a\n",
      "meta/types/group.device" => "tpye: a\n",
      "meta/types/switch.device" => "tpye: a\n",
      "home/a/tv.device" => "type: tv\nhub: remote.a\nhub name: TV\n",
      "home/a/plug.device" => "entity: switch.a\n",
      "home/a/lamp.device" => "type: light\nentity: light.a\n"
    }

    {[%{rooms: [room]}], mistakes} = Files.read(files)

    assert Enum.map(room.devices, & &1.name) == ["Lamp"]

    assert for(%{location: "home"} = mistake <- mistakes, do: Mistake.message(mistake)) == [
             "a/plug.device, line 1: the type switch has a mistake in its own file",
             "a/tv.device, line 2: the type harmony has a mistake in its own file"
           ]
  end
end
