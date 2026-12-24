defmodule Orac.Files.CatalogTest do
  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.{Mistake, Type}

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

  test "success: without a block, a thing has none of its keys" do
    refute :brightness_up in keys(thing("light", "without: Brightness\n"))
    assert [:power_on, :power_off | _colours] = keys(thing("light", "without: Brightness\n"))
    assert keys(thing("speaker", "without: Volume\n")) == []

    without_remote = keys(thing("samsung-tv", "without: Remote\n"))
    assert Enum.all?([:volume_up, :volume_down, :mute, :input_hdmi], &(&1 in without_remote))
    refute Enum.any?([:up, :ok, :guide, :digit_1], &(&1 in without_remote))

    refute Enum.any?(
             [:input, :input_tv, :input_hdmi],
             &(&1 in keys(thing("samsung-tv", "without: Inputs\n")))
           )
  end

  test "success: a type can leave out what such a thing has no key for yet" do
    files = %{
      "types/robot.device" => "can: power, modes\n",
      "types/old-robot.device" => "type: robot\nwithout: Modes\n"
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

  test "success: an old Samsung TV goes on and off, and the file of one TV can leave that out" do
    assert [:power_on, :power_off | _others] = keys(thing("old-samsung-tv"))

    refute Enum.any?(
             [:power_on, :power_off],
             &(&1 in keys(thing("old-samsung-tv", "without: On, Off\n")))
           )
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
      "types/my-tv.device" => "type: samsung-tv\nkeys:\n  Netflix: a\nrename:\n  HDMI: TV Box\n",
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
         "Remote keeps its own words. Rename only a key or an input"},
        {"ask: Inputs\n", "Inputs is more than one key. Write one of them"},
        {"input: HDMI\n", "there is no tv in this room"}
      ] do
    test "failure: a line that such a thing cannot have says why: #{inspect(lines)}" do
      {_thing, [message]} =
        thing("tv", "keys:\n  OK: ok\ninputs:\n  Cable: c\n" <> unquote(lines))

      assert String.ends_with?(message, ": " <> unquote(says))
    end
  end

  for {text, says} <- [
        {"fits: roku", "types/a.device: write what this type builds on, eg type: player"},
        {"type: a", "types/a.device, line 1: this type builds on itself"},
        {"type: playr", "types/a.device, line 1: there is no type playr. Is it player?"},
        {"can: power, brightnes",
         "types/a.device, line 1: nothing can brightnes. Is it brightness?"},
        {"type: player\ncan: power",
         "types/a.device, line 2: take this line out, because the line type says it already"},
        {"type: player\nname: A", "types/a.device, line 2: a type has no line name"},
        {"type: player\nask: Of", "types/a.device, line 2: a player has no Of. Is it Off?"}
      ] do
    test "failure: a type with a mistake says what to write: #{inspect(text)}" do
      assert type(%{"types/a.device" => unquote(text)}) == [unquote(says)]
    end
  end

  test "failure: a panel in the folder of the types needs its type, and words of it" do
    files = %{
      "types/ligth.orac" => "Brightness\n",
      "types/light.orac" => "Brightness, Netflix\n",
      "types/a.device" => "type: playr\n",
      "types/a.orac" => "Netflix\n"
    }

    assert type(files) == [
             "types/a.device, line 1: there is no type playr. Is it player?",
             "types/light.orac, line 1: a light has no Netflix",
             "types/ligth.orac: there is no type ligth. Is it light?"
           ]
  end

  test "failure: a broken type of a person takes only the things that need it" do
    files = %{
      "types/harmony.device" => "tpye: a\n",
      "types/group.device" => "tpye: a\n",
      "types/switch.device" => "tpye: a\n",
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
