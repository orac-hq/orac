defmodule Orac.Files.ExampleTest do
  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.Example
  alias Orac.House.Plan

  @lamp "type: light\nentity: light.lamp\n"
  @desk "type: light\nentity: light.desk\n"
  @kettle "type: switch\nentity: switch.kettle\n"
  @heater "type: heater\nentity: switch.heater\n"
  @freezer "type: switch\nentity: switch.freezer\nask: Off\n"
  @tv "type: samsung-tv\nentity: media_player.tv\n"
  @apple_tv "type: apple-tv\nentity: media_player.apple_tv\n"
  @roku "type: roku\nentity: media_player.roku\n"

  defp example(files, what) do
    {[house | _others], _mistakes} = Files.read(files)
    Example.text(what, files, house)
  end

  # The text for the panel of the only thing in the loft.
  defp panel(text, more \\ %{}),
    do:
      %{"home/loft/thing.device" => text}
      |> Map.merge(more)
      |> example({:panel, "home/loft/thing"})

  # The files of the loft, by their names.
  defp loft(files), do: Map.new(files, fn {name, text} -> {"home/loft/" <> name, text} end)

  # What goes out for the Apple TV in the loft, and what goes out for the Off while it runs.
  defp watch(files) do
    {[house], []} = Files.read(files)
    loft = house |> Plan.all() |> Enum.find(&(&1.id == "home/loft"))
    {:ok, watch} = Plan.tile(loft, "home/loft/watch-apple-tv")
    {:ok, off} = Plan.tile(loft, "home/loft/off")
    %{start: watch.steps, on: watch.on, stop: Map.get(off.stops, watch.id, off).steps}
  end

  describe "the panel of a thing" do
    for {what, file, text} <- [
          {"a light has its level and its colours", @lamp, "Brightness, Colours\n"},
          {"a light whose file takes the colours away", @lamp <> "without: Colours\n",
           "Brightness\n"},
          {"a TV has its inputs", @tv, "On, Off, Inputs, ...\nRemote\n"},
          {"a player has none", @apple_tv, "On, Off, ...\nRemote\n"},
          {"a player with no arrows has the volume in place of the remote",
           "type: player\nentity: media_player.radio\nkeys:\n  Volume up: up\n",
           "On, Off, ...\nVolume\n"},
          {"a player with no remote has the keys for what plays there too",
           "type: player\nentity: media_player.stick\n",
           "On, Off, ...\nVolume, Skip back, Play or pause, Skip forward, Stop\n"},
          {"a speaker has its volume and the keys for what plays",
           "type: speaker\nentity: media_player.sonos\n",
           "Volume, Skip back, Play or pause, Skip forward, Stop, ...\n"},
          {"a speaker whose file takes these away has its volume",
           "type: speaker\nentity: media_player.bar\nwithout: Skip back, Play or pause, Skip forward, Stop, Play, Pause\n",
           "Volume, ...\n"},
          {"a receiver has On and Off on top", "type: receiver\nentity: media_player.denon\n",
           "On, Off\nVolume, Skip back, Play or pause, Skip forward, Stop, ...\n"}
        ] do
      test "success: #{what}", do: assert(panel(unquote(file)) == unquote(text))
    end

    for {what, file} <- [
          {"a plug", @kettle},
          {"a light in a plug", "type: light\nentity: switch.lamp\n"},
          {"a camera", "type: camera\nentity: camera.door\n"},
          {"a thing that nobody sees", @lamp <> "show: no\n"},
          {"a switch that does not say what it is", "entity: switch.gate\n"},
          {"a thing whose file has a mistake that it cannot do without", "type: lamp\n"}
        ] do
      test "failure: there is none for #{what}", do: assert(panel(unquote(file)) == nil)
    end

    test "success: it has the keys that the panel of a person's own type names" do
      with_type = &panel(&1, %{"meta/types/light.orac" => &2})
      assert with_type.(@lamp, "On, Off\nBrightness\n") == "On, Off\nBrightness\n"
      assert with_type.(@lamp, "On, Off\n") == "On, Off\n"

      assert with_type.(@lamp <> "without: Brightness\n", "Off, Brighter\nBrightness\n") ==
               "Off\n"

      assert with_type.("type: light\nentity: switch.lamp\n", "On, Off\nBrightness\n") ==
               "On, Off\n"
    end

    test "failure: there is none for a thing that has its panel already, and for no thing" do
      assert panel(@lamp, %{"home/loft/thing.orac" => "On\n"}) == nil
      assert example(%{"home/loft/lamp.device" => @lamp}, {:panel, "home/loft/gone"}) == nil
    end

    test "success: a group names its things" do
      files =
        loft(%{
          "lamp.device" => @lamp,
          "kettle.device" => @kettle,
          "work.device" => "type: group\ndevices: lamp, kettle\n",
          "drinks.device" => "type: group\ndevices: kettle\n"
        })

      assert example(files, {:panel, "home/loft/work"}) ==
               "Brightness, Colours, Lamp, Kettle, ...\n"

      assert example(files, {:panel, "home/loft/drinks"}) == "Kettle, ...\n"
    end

    test "success: the rows of a person's own type count, with their own words" do
      own = %{
        "meta/types/tv.orac" => "[Games](HDMI 2), Sleep, Netflix\n# The rest\nOff, HDMI 1\n",
        "meta/types/roku-tv.device" => "type: roku-tv\nrename:\n  HDMI 1: Radio\n"
      }

      assert panel("type: roku-tv\nentity: media_player.tv\n", own) ==
               "[Games](HDMI 2), Sleep\nOff, Radio\n"
    end

    test "success: an activity has the remote, or the volume of the room when it has no remote" do
      files =
        loft(%{
          "tv.device" => @tv,
          "sonos.device" => "type: speaker\nentity: media_player.sonos\n",
          "activities/watch.activity" => "remote: tv\nstart:\n  - tv: On\n",
          "activities/music.activity" => "start:\n  - tv: On\n"
        })

      assert example(files, {:panel, "home/loft/watch"}) == "Remote\n"
      assert example(files, {:panel, "home/loft/music"}) == "Volume\n"
    end

    test "failure: there is none for an activity that only turns something off, and for one with a panel" do
      files =
        loft(%{
          "tv.device" => @tv,
          "activities/watch.activity" => "remote: tv\nstart:\n  - tv: On\n",
          "activities/watch.orac" => "Off\n",
          "activities/good-night.activity" => "start:\n  - tv: Off\n"
        })

      assert example(files, {:panel, "home/loft/watch"}) == nil
      assert example(files, {:panel, "home/loft/good-night"}) == nil
    end

    test "failure: there is none for what Orac makes by itself, because that has no file" do
      files = loft(%{"lamp.device" => @lamp, "roku.device" => @roku})
      assert example(files, {:panel, "home/loft/lights"}) == nil
      assert example(files, {:panel, "home/loft/watch-roku"}) == nil
    end
  end

  describe "the panel of a room or of the house" do
    test "success: a room names what stands on its pages, in the same order" do
      files =
        loft(%{
          "lamp.device" => @lamp,
          "kettle.device" => @kettle,
          "apple-tv.device" => @apple_tv,
          "gate.device" => "entity: switch.gate\n",
          "heater.device" => @heater <> "show: no\n"
        })

      assert example(files, {:panel, "home/loft"}) ==
               "Watch Apple TV, Off, Lights\nLamp, Gate, Kettle, Apple TV\n...\n"
    end

    test "invariant: each word means its own thing, whatever name a person gives to another one" do
      files =
        loft(%{
          "one.device" => @lamp <> "name: Lamp, big\n",
          "two.device" => @desk <> "name: Desk\n",
          "three.device" => @kettle <> "name: Desk\n",
          "four.device" => "type: light\nentity: light.four\nname: Lights\n"
        })

      text = example(files, {:panel, "home/loft"})
      assert text == "Lights\nTwo, One, Four, Desk\n...\n"

      {[%{rooms: [loft]}], []} = files |> Map.put("home/loft/loft.orac", text) |> Files.read()
      tiles = &for(name <- &1, do: {:tile, "home/loft/" <> name, nil})
      assert loft.rows == [tiles.(["lights"]), tiles.(["two", "one", "four", "three"]), [:rest]]
    end

    test "success: the house has its things in one row, and then each room that people see" do
      files = %{
        "home/anywhere/all.device" => "type: group\nall: light\n",
        "home/loft/lamp.device" => @lamp,
        "home/den/den.room" => "name: The Den\n",
        "home/attic/attic.room" => "show: no\n"
      }

      assert example(files, {:panel, "home"}) == "All, ...\nLoft\nThe Den\n"

      assert example(Map.delete(files, "home/anywhere/all.device"), {:panel, "home"}) ==
               "Loft\nThe Den\n"
    end

    test "failure: there is none for an empty room, for one that nobody sees, and for one with a panel" do
      files = %{
        "home/loft/loft.room" => "area: Loft\n",
        "home/attic/attic.room" => "show: no\n",
        "home/attic/roku.device" => @roku,
        "home/den/lamp.device" => @lamp,
        "home/den/Den.orac" => "Lamp\n",
        "home/home.orac" => "Den\n"
      }

      assert example(files, {:panel, "home/loft"}) == nil
      assert example(files, {:panel, "home/attic"}) == nil
      assert example(files, {:panel, "home/den"}) == nil
      assert example(files, {:panel, "home"}) == nil
    end
  end

  describe "the panel of a type" do
    test "success: it has the text that counts for the type now" do
      files = %{
        "home/loft/lamp.device" => @lamp,
        "meta/types/lava-lamp.device" => "type: light\n",
        "meta/types/tv.orac" => "# Mine\nOff\n"
      }

      assert example(files, {:type_panel, "light"}) == "Brightness, Colours\n"
      assert example(files, {:type_panel, "lava-lamp"}) == "Brightness, Colours\n"
      assert example(files, {:type_panel, "samsung-tv"}) == "# Mine\nOff\n"
    end

    test "failure: there is none for a plug, for a type with its panel, and for no type" do
      files = %{"home/loft/lamp.device" => @lamp, "meta/types/tv.orac" => "Off\n"}
      assert example(files, {:type_panel, "switch"}) == nil
      assert example(files, {:type_panel, "tv"}) == nil
      assert example(files, {:type_panel, "tower"}) == nil
    end
  end

  describe "a group" do
    test "success: it has the lamps and the plugs of the room, by the names of their files" do
      files =
        loft(%{
          "Big Lamp.device" => @lamp <> "name: Sun\n",
          "kettle.device" => @kettle,
          "tv.device" => @tv,
          "work.device" => "type: group\ndevices: kettle\n"
        })

      assert example(files, {:group, "home/loft"}) == "type: group\ndevices: big-lamp, kettle\n"
    end

    test "invariant: what asks first is never in it, and what gets hot only alone" do
      hot = loft(%{"heater.device" => @heater, "freezer.device" => @freezer})
      assert example(hot, {:group, "home/loft"}) == "type: group\ndevices: heater\n"

      assert example(Map.put(hot, "home/loft/lamp.device", @lamp), {:group, "home/loft"}) ==
               "type: group\ndevices: lamp\n"
    end

    test "success: one for the whole house has the things of all rooms" do
      files = %{
        "home/anywhere/porch.device" => @desk,
        "home/loft/lamp.device" => @lamp,
        "home/den/kettle.device" => @kettle
      }

      assert example(files, {:group, "home"}) ==
               "type: group\ndevices: porch, den/kettle, loft/lamp\n"
    end

    test "failure: there is none for a room with nothing to turn on and off" do
      files =
        loft(%{
          "freezer.device" => @freezer,
          "tv.device" => @tv,
          "gate.device" => "entity: switch.gate\n",
          "lamp.device" => @lamp <> "show: no\n"
        })

      assert example(files, {:group, "home/loft"}) == nil
      assert example(files, {:group, "home/den"}) == nil
    end
  end

  describe "an activity" do
    test "success: a player comes with its TV, and the TV gets the input that the player is plugged into" do
      files = loft(%{"tv.device" => @tv, "apple-tv.device" => @apple_tv <> "input: HDMI\n"})

      assert example(files, {:activity, "home/loft"}) == """
             remote: apple-tv
             start:
               - apple-tv: On
               - tv: On
               - tv: HDMI
             stop:
               - tv: Off
               - apple-tv: Off
             """
    end

    # A person starts with this text and changes a few words in it.
    test "invariant: with this text, Orac does what it does with no file" do
      files = loft(%{"tv.device" => @tv, "apple-tv.device" => @apple_tv <> "input: HDMI\n"})
      text = example(files, {:activity, "home/loft"})
      with_file = Map.put(files, "home/loft/activities/watch-apple-tv.activity", text)
      assert [_connect, _wake, _on, _input] = watch(files).start
      assert watch(with_file) == watch(files)
    end

    test "success: a TV can be alone, and so can a player" do
      assert example(loft(%{"tv.device" => @tv}), {:activity, "home/loft"}) ==
               "remote: tv\nstart:\n  - tv: On\nstop:\n  - tv: Off\n"

      # A Roku has no On and no Off.
      assert example(loft(%{"roku.device" => @roku}), {:activity, "home/loft"}) ==
               "remote: roku\n"
    end

    test "invariant: in a room with a hub, the hub does the Off" do
      files =
        loft(%{
          "tv.device" => @tv,
          "activities/watch.activity" => "hub: remote.hub\nhub name: Watch TV\n"
        })

      assert example(files, {:activity, "home/loft"}) == "remote: tv\nstart:\n  - tv: On\n"
    end

    test "success: a key has the word of the thing itself" do
      files = loft(%{"tv.device" => @tv <> "rename:\n  On: \"Wake: now\"\n"})

      assert example(files, {:activity, "home/loft"}) ==
               "remote: tv\nstart:\n  - tv: \"Wake: now\"\nstop:\n  - tv: Off\n"
    end

    test "success: one for the whole house turns off what plays in each room, and the lights there" do
      files = %{
        "home/loft/tv.device" => @tv,
        "home/loft/lamp.device" => @lamp,
        "home/den/desk.device" => @desk,
        "home/shed/kettle.device" => @kettle,
        "home/attic/tv.device" => "type: samsung-tv\nentity: media_player.attic\n"
      }

      assert example(files, {:activity, "home"}) == """
             start:
               - attic: Off
               - den/lights: Off
               - loft: Off
               - loft/lights: Off
             """

      assert example(%{"home/shed/kettle.device" => @kettle}, {:activity, "home"}) == nil
    end

    test "failure: there is none for a room with nothing to watch" do
      files =
        loft(%{
          "lamp.device" => @lamp,
          "sonos.device" => "type: speaker\nentity: media_player.sonos\n",
          "old.device" => @tv <> "without: On\n",
          "roku.device" => @roku <> "show: no\n"
        })

      assert example(files, {:activity, "home/loft"}) == nil
    end
  end
end
