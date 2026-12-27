defmodule Orac.House.ControlsTest do
  use Orac.HouseCase, async: true

  alias Orac.House.{Key, Plan}

  @sound [:volume_up, :volume_down, :mute]

  describe "the sound" do
    test "success: it is that of the speaker which the file of the TV names, on each page of the room" do
      den = den()

      for page <- den.activities ++ den.devices do
        assert {page.id, page.level} == {page.id, "media_player.den"}

        assert Map.take(page.uses, @sound) ==
                 Map.from_keys(@sound, {:speaker, "media_player.den"})
      end
    end

    test "success: a player plays it on the TV of its room" do
      snug = snug([:old_samsung_tv, :apple_tv])
      television = device(snug, "home/the-snug/old-television")
      apple_tv = device(snug, "home/the-snug/apple-tv")
      assert Map.take(apple_tv.uses, @sound) == Map.take(television.uses, @sound)
      assert {:if, _while_it_is_on, %{data: %{command: "KEY_VOLUP"}}} = apple_tv.uses.volume_up
    end

    test "success: beside a TV that has no sound, a player has the keys of its own" do
      snug = snug([:samsung_tv, :apple_tv], samsung_tv: "without: Volume, Mute")
      assert {:if, _condition, action} = device(snug, "home/the-snug/apple-tv").uses.volume_up
      assert action.entity == "remote.snug_apple_tv"
      assert device(snug, "home/the-snug/television").level == nil
    end

    test "failure: while the speaker is not in Home Assistant, no page has the keys of another device" do
      den = Plan.only(den(player: "entity: remote.player"), &(&1 != "media_player.den"))

      assert for(page <- den.activities ++ den.devices, key <- @sound, key in page.has, do: key) ==
               []
    end

    test "failure: two files that name each other have no sound" do
      [room] =
        plans(%{
          "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.tv\nsound: speaker",
          "home/loft/speaker.device" => "type: speaker\nentity: media_player.speaker\nsound: tv"
        })

      assert for(page <- room.devices, do: {page.level, page.has -- @sound == page.has}) ==
               [{nil, true}, {nil, true}]
    end

    # A type in `meta/types` can have the name of one of Orac.
    test "failure: a type that makes a TV of each player plays its own sound" do
      [room] =
        plans(%{
          "meta/types/player.device" => "type: tv",
          "home/loft/roku.device" => "type: player\nentity: media_player.roku",
          "home/loft/box.device" => "type: player\nentity: media_player.box"
        })

      assert for(page <- room.devices, do: {page.id, page.level}) == [
               {"home/loft/box", "media_player.box"},
               {"home/loft/roku", "media_player.roku"}
             ]
    end

    test "success: it can come from another room" do
      [attic, loft] =
        plans(%{
          "home/attic/tv.device" =>
            "type: samsung-tv\nentity: media_player.tv\nsound: loft/speaker",
          "home/loft/speaker.device" => "type: speaker\nentity: media_player.speaker"
        })

      assert device(attic, "home/attic/tv").uses.mute == {:speaker, "media_player.speaker"}
      assert "media_player.speaker" in attic.entities

      assert for(%{devices: devices} <- [attic, loft], do: for(one <- devices, do: one.id)) ==
               [["home/attic/tv"], ["home/loft/speaker"]]
    end
  end

  describe "an activity" do
    test "success: it has the keys of a remote that its own device has, and no others" do
      [films, tv] = den().activities

      assert films.has ==
               [:up, :ok, :back, :volume_up, :volume_down, :mute, :play, :pause, :play_pause]

      assert tv.has == [:up, :back, :volume_up, :volume_down, :mute, :channel_up]
      assert "home/the-den/television" |> then(&device(den(), &1).has) |> Enum.member?(:sleep)
    end

    test "success: it has each other key that its panel names" do
      [loft] =
        plans(%{
          "home/loft/tv.device" => "type: roku-tv\nentity: media_player.tv",
          "home/loft/activities/watch-tv.activity" => "remote: tv",
          "home/loft/activities/watch-tv.orac" => "Sleep, HDMI 1\nInputs, On\nRemote"
        })

      [watch] = loft.activities
      assert Enum.reject(watch.has, &(&1 in Key.remote())) == [:power_on, :sleep | inputs(loft)]
    end

    # The own keys of the Roku TV for its inputs.
    defp inputs(plan) do
      for key <- device(plan, "home/loft/tv").has, key in Key.inputs(), do: key
    end

    test "success: one with no device for the remote, eg for music, has the volume of its room" do
      files = %{
        "home/loft/speaker.device" => "type: speaker\nentity: media_player.speaker",
        "home/loft/activities/listen.activity" => "hub: remote.loft\nhub name: Listen"
      }

      [%{activities: [listen]}] = plans(files)
      assert {listen.has, listen.level} == {@sound, "media_player.speaker"}
      [%{activities: [silent]}] = plans(Map.delete(files, "home/loft/speaker.device"))
      assert {silent.has, silent.level} == {[], nil}
    end

    test "invariant: it has the one key for play and pause only when it has both" do
      [films, tv] = den().activities
      assert films.uses.play_pause == :play_or_pause
      refute is_map_key(tv.uses, :play_pause)
    end
  end

  describe "a device" do
    test "success: it has a key for on and one for off, or else one for both" do
      power = fn id ->
        for key <- device(den(), id).has, key in [:power, :power_on, :power_off], do: key
      end

      assert power.("home/the-den/television") == [:power_on, :power_off]
      assert power.("home/the-den/box") == [:power]
    end

    test "success: the On of a player does what its tile does, because that turns the TV on too" do
      on = &device(snug(&1), &2).uses.power_on

      assert on.([:samsung_tv, :apple_tv], "home/the-snug/apple-tv") ==
               {:push, "home/the-snug/watch-apple-tv"}

      assert {:if, {:can_turn_on, _player}, _action} =
               on.([:samsung_tv], "home/the-snug/television")
    end

    test "failure: behind a hub, it goes to the player alone, because the hub has the activity" do
      [attic] =
        plans(%{
          "home/attic/box.device" => "type: tv-box\nhub: remote.attic\nhub name: Box",
          "home/attic/activities/watch-tv.activity" =>
            "hub: remote.attic\nhub name: Watch TV\nremote: box"
        })

      assert %{service: "remote.send_command", data: %{command: "PowerOn"}} =
               device(attic, "home/attic/box").uses.power_on
    end

    test "success: a key and an input can have another word, and a new key has its own" do
      box =
        "type: tv-box\nhub: remote.attic\nhub name: Box\nrename:\n  List: Recordings\nkeys:\n  Shuffle: Random"

      tv = "type: tv\nhub: remote.attic\nhub name: TV\nrename:\n  HDMI 1: TV Box"
      [attic] = plans(%{"home/attic/box.device" => box, "home/attic/tv.device" => tv})

      assert device(attic, "home/attic/tv").words == %{input_hdmi_1: "TV Box"}
      box = device(attic, "home/attic/box")
      assert box.words == %{:list => "Recordings", "Shuffle" => "Shuffle"}
      assert List.last(box.has) == "Shuffle"
      assert %{data: %{device: "Box", command: "Random"}} = box.uses["Shuffle"]
    end

    test "failure: a key that its type does not have is not there, also when its hub has it" do
      assert :channel_up in device(den(), "home/the-den/television").has
      refute :channel_up in device(den(), "home/the-den/player").has
    end

    # The Radio has two keys that only its file has.
    test "success: a key asks where the file says so, and Claude asks before one that can turn it off too" do
      [attic] =
        plans(%{
          "home/attic/radio.device" => """
          type: tv
          hub: remote.attic
          hub name: Radio
          ask: Record
          keys:
            Sleep now: Standby
            Shuffle: Random
          """,
          "home/attic/activities/listen.activity" => "remote: radio",
          "home/attic/activities/listen.orac" => "Sleep now, Shuffle\nRemote"
        })

      radio = device(attic, "home/attic/radio")
      assert radio.asks == [:record]
      assert Enum.sort(radio.claude_asks) == [:power_off, :record, :sleep, "Sleep now"]
      assert [listen] = attic.activities
      assert listen.asks == [:record]
      assert Enum.sort(listen.claude_asks) == [:record, "Sleep now"]
    end

    test "success: with Power after ask, On and Off of a TV ask too, as those of a lamp do" do
      tv = "type: tv\nhub: remote.attic\nhub name: TV\n"
      asks = &device(hd(plans(%{"home/attic/tv.device" => tv <> &1})), "home/attic/tv").asks

      assert asks.("ask: Power") == [:power_on, :power_off]
      assert asks.("ask: Off") == [:power_off]
      assert asks.("without: On, Off\nask: Power") == [:power]
    end

    # The volume keys of the TV go to the speaker.
    test "success: what plays the sound says whether the volume keys ask, on each page that has them" do
      [attic] =
        plans(%{
          "home/attic/tv.device" =>
            "type: samsung-tv\nentity: media_player.tv\nsound: speaker\nask: Mute, Home",
          "home/attic/speaker.device" =>
            "type: speaker\nentity: media_player.speaker\nask: Volume up",
          "home/attic/activities/watch-tv.activity" => "remote: tv"
        })

      assert [watch] = attic.activities

      for page <- [device(attic, "home/attic/tv"), device(attic, "home/attic/speaker"), watch],
          do: assert({page.id, page.asks -- [:home]} == {page.id, [:volume_up]})
    end
  end

  describe "a device that is off" do
    test "success: its report says so, and a TV can be away then" do
      snug = snug([:samsung_tv, :apple_tv])

      assert for(one <- snug.devices, do: one.asleep) == [
               [{"media_player.snug_samsung_tv", ["off", "unavailable"]}],
               [{"media_player.snug_apple_tv", ["off"]}]
             ]
    end

    # Home Assistant also says "off" of an Apple TV that it is not connected to, and the hub reaches that one.
    test "success: behind a hub, an Apple TV is off only while Home Assistant is connected to it" do
      den = den(player: "entity: media_player.player")

      assert device(den, "home/the-den/player").asleep ==
               [{"remote.player", ["on"]}, {"media_player.player", ["off"]}]
    end

    test "failure: nobody knows it of a device with no report" do
      assert device(den(), "home/the-den/television").asleep == []
    end
  end

  defp device(plan, id) do
    {:ok, device} = Plan.device(plan, id)
    device
  end
end
