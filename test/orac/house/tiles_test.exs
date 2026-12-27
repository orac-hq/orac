defmodule Orac.House.TilesTest do
  use Orac.HouseCase, async: true

  alias Orac.House.Plan

  @films "home/the-den/watch-films"
  @tv "home/the-den/watch-tv"
  @off "home/the-den/off"

  describe "an activity of a hub" do
    test "success: a push is one action, by the name that the hub has for it" do
      films = tile(den(watch_films: "name: Movies"), @films)
      assert {films.name, films.on} == {"Movies", {:activity, "Watch Films"}}

      assert films.action == %{
               service: "remote.turn_on",
               entity: "remote.den",
               data: %{activity: "Watch Films"}
             }

      off = tile(den(), @off)
      assert {off.name, off.on} == {"Off", {:activity, "PowerOff"}}
      assert {off.turns_off?, off.claude_asks?, off.asks?} == {true, true, false}
      assert {films.turns_off?, films.claude_asks?, films.asks?} == {false, false, false}
      assert off.action == %{service: "remote.turn_off", entity: "remote.den", data: %{}}
    end

    test "success: its power is the key for on, or for off, of its own TV" do
      assert [[on], [on], [off]] = for(id <- [@films, @tv, @off], do: tile(den(), id).power)

      assert %{
               service: "remote.send_command",
               entity: "remote.den",
               data: %{device: "Television", command: "PowerOn", delay_secs: 0}
             } = on

      assert %{entity: "remote.den", data: %{device: "Television", command: "PowerOff"}} = off
    end

    test "failure: a TV with one key for on and off gets none, because it would turn over" do
      for without <- ["On, Off", "Power, Off"] do
        attic = attic("without: #{without}")
        assert power(attic) == %{"watch-tv" => [], "music" => [], "news" => [], "off" => []}
        assert tile(attic, "home/attic/off").afterwards == []
      end
    end

    test "invariant: an activity for music alone leaves the TV as it is" do
      assert %{"music" => [], "news" => [], "watch-tv" => ["PowerOn"], "off" => ["PowerOff"]} =
               power(attic(""))
    end

    test "invariant: with two TVs, only the one that gets the keys counts" do
      more = "type: tv\nhub: remote.attic\nhub name: Old TV"
      watch = "hub: remote.attic\nhub name: Watch Old TV\nremote: old-tv"
      play = "hub: remote.attic\nhub name: Play\nremote: console"

      attic =
        attic("", %{
          "old-tv.device" => more,
          "console.device" => "type: player\nhub: remote.attic\nhub name: Console",
          "activities/watch-old-tv.activity" => watch,
          "activities/play.activity" => play
        })

      devices =
        for tile <- attic.tiles,
            do: {Path.basename(tile.id), for(a <- tile.power, do: a.data.device)}

      assert %{"watch-tv" => ["TV"], "watch-old-tv" => ["Old TV"], "play" => []} =
               Map.new(devices)
    end

    test "invariant: only off has something to send afterwards, and that is its key for off" do
      assert for(id <- [@films, @tv, @off], do: tile(den(), id).afterwards) ==
               [[], [], tile(den(), @off).power]
    end

    test "success: off has a key before it, by the activity that runs" do
      den = den(watch_films: "before off: Back")

      assert %{"Watch Films" => %{data: %{device: "Player", command: "Back"}} = back} =
               before = tile(den, @off).before

      assert before == %{"Watch Films" => back}
      assert tile(den(), @off).before == %{}
      assert [%{}, %{}] == for(id <- [@films, @tv], do: tile(den, id).before)
    end

    test "invariant: that key goes through the hub, also for a device with a remote of its own" do
      den = den(player: "entity: remote.player", watch_films: "before off: Back")
      assert %{"Watch Films" => %{entity: "remote.den"}} = tile(den, @off).before
    end

    test "success: a push connects the device that takes no key before that" do
      connect = %{service: "remote.turn_on", entity: "remote.player", data: %{}}

      assert tile(den(player: "entity: remote.player"), @films).beside ==
               [%{condition: {"remote.player", ["off"]}, action: connect, waits?: false}]
    end

    test "invariant: no other activity does that, and neither does off or a room with no such device" do
      den = den(player: "entity: remote.player")
      assert for(id <- [@tv, @off], do: tile(den, id).beside) == [[], []]
      assert tile(den(), @films).beside == []
    end

    test "success: its off also turns off what no hub reaches, and each other hub" do
      attic =
        attic("", %{
          "projector.device" => "type: samsung-tv\nentity: media_player.projector",
          "activities/watch-films.activity" => "hub: remote.other\nhub name: Watch Films"
        })

      assert %{action: %{entity: "remote.attic"}, beside: beside} = tile(attic, "home/attic/off")

      assert for(%{action: action} <- beside, do: {action.service, action.entity}) == [
               {"media_player.turn_off", "media_player.projector"},
               {"remote.turn_off", "remote.other"}
             ]
    end
  end

  describe "a TV that missed the keys of the hub" do
    test "success: where the speaker shows the TV, an activity has its key for on and its input" do
      den = den(television: "seen by: speaker")

      for id <- [@films, @tv] do
        assert %{speaker: "media_player.den", on: on} = tile(den, id).television
        assert [on] == tile(den, id).power
      end

      assert [%{entity: "remote.den", data: %{device: "Television", command: "InputHdmi1"}}] =
               tile(den, @films).television.input
    end

    test "success: the input can be in the file of the activity too, and then that one counts" do
      television = "seen by: speaker\ninputs:\n  HDMI 2: InputHdmi2"
      den = den(television: television, watch_films: "input: HDMI 2")
      assert [%{data: %{command: "InputHdmi2"}}] = tile(den, @films).television.input
    end

    test "failure: an activity with no input has the key for on alone" do
      assert tile(den(television: "seen by: speaker"), @tv).television.input == []
    end

    test "invariant: off has none of that, and neither has a room whose TV names no speaker" do
      assert tile(den(television: "seen by: speaker"), @off).television == nil
      assert for(id <- [@films, @tv], do: tile(den(), id).television) == [nil, nil]
    end

    test "failure: a TV with one key for on and off has none, because it would turn over" do
      watch_tv = &tile(attic("seen by: speaker" <> &1), "home/attic/watch-tv").television
      assert watch_tv.("\nwithout: On, Off") == nil
      assert %{on: _on} = watch_tv.("")
    end

    test "success: a TV that can sleep through its key for on has its one key for on and off too" do
      den = den(television: "seen by: speaker\nwakes by: Power")

      for id <- [@films, @tv] do
        assert %{entity: "remote.den", data: %{device: "Television", command: "PowerToggle"}} =
                 tile(den, id).television.toggle
      end
    end

    test "invariant: no other room has that key there, because it can turn a TV off" do
      assert tile(den(television: "seen by: speaker"), @films).television.toggle == nil
      assert tile(den(television: "wakes by: Power"), @films).television == nil
      assert tile(den(television: "seen by: speaker\nwakes by: Power"), @off).television == nil
    end
  end

  # The Snug in `Orac.House.ApplianceTest` has the activities that a player brings by itself.
  describe "an activity with steps" do
    @tv_on "media_player.turn_on"
    @awake ~w(on idle playing paused buffering)

    test "success: its steps go out in the order of its file, and it is on while all of them hold" do
      cosy =
        kitchen(%{
          "activities/cosy.activity" => """
          start:
            - tv: On
            - tv: HDMI
            - apple-tv: On
            - radio: Off
          """
        })
        |> tile("home/kitchen/cosy")

      assert for(%{action: action} <- cosy.steps, do: {action.service, action.data[:command]}) ==
               [
                 {@tv_on, nil},
                 {"remote.send_command", "KEY_HDMI"},
                 {"remote.turn_on", nil},
                 {"remote.send_command", "wakeup"},
                 {"media_player.turn_off", nil}
               ]

      assert cosy.on ==
               {:all,
                [
                  {"media_player.tv", @awake},
                  {"media_player.apple_tv", @awake},
                  {"media_player.radio", ["off"]}
                ]}
    end

    test "success: with no step in its file, only its own device comes on, unless that is a player" do
      files = %{
        "activities/news.activity" => "remote: tv",
        "activities/films.activity" => "remote: apple-tv",
        "old-tv.device" => "type: samsung-tv\nentity: media_player.old_tv",
        "activities/old-films.activity" => "remote: old-tv"
      }

      on =
        &for(
          {entity, _states} <- elem(tile(kitchen(files), "home/kitchen/#{&1}").on, 1),
          do: entity
        )

      assert on.("news") == ["media_player.tv"]
      assert on.("old-films") == ["media_player.old_tv"]
      assert on.("films") == ["media_player.apple_tv", "media_player.old_tv"]
    end

    test "failure: where nothing reports, it has no state" do
      files = %{
        "console.device" => "type: player\nhub: remote.kitchen\nhub name: Console",
        "activities/play.activity" => "remote: console"
      }

      play = tile(kitchen(files, ["tv", "apple-tv", "radio"]), "home/kitchen/play")
      assert play.on == nil
      assert [%{condition: {"remote.kitchen", ["on", "off"]}, action: action}] = play.steps
      assert %{entity: "remote.kitchen", data: %{device: "Console", command: "PowerOn"}} = action
    end

    test "success: Claude asks first for one that only turns things off, or where a file has a question" do
      for {steps, more, turns_off?, asks?, claude_asks?} <- [
            {["tv: Off"], "", true, false, true},
            {["tv: Off", "apple-tv: Off"], "", true, false, true},
            {["tv: Power"], "", false, false, true},
            {["tv: Power"], "wakes by: Power", false, false, false},
            {["tv: Off", "apple-tv: On"], "", false, false, false},
            {["tv: Off", "apple-tv: Play"], "", false, false, false},
            {["tv: Off", "apple-tv: On"], "ask: Off", false, true, true},
            {["tv: Off", "apple-tv: On"], "ask: Power", false, true, true},
            {["tv: Power"], "ask: Off", false, true, true}
          ] do
        tile = evening(steps, more)

        assert {steps, more, tile.turns_off?, tile.asks?, tile.claude_asks?} ==
                 {steps, more, turns_off?, asks?, claude_asks?}
      end
    end

    test "success: the tile that turns the room off asks when something that it turns off does" do
      tv = "type: samsung-tv\nentity: media_player.tv\n"
      by_hub = "type: tv\nhub: remote.kitchen\nhub name: TV\n"

      for {tv, activity, service, asks} <- [
            {tv, "remote: tv", nil, ["ask: Off"]},
            {by_hub, "remote: tv\nhub: remote.kitchen\nhub name: Watch", "remote.turn_off",
             ["ask: Off", "ask: Power"]}
          ] do
        off = fn ask ->
          files = %{"tv.device" => tv <> ask, "activities/watch.activity" => activity}
          tile(kitchen(files, ["apple-tv"]), "home/kitchen/off")
        end

        assert off.("")[:action][:service] == service
        assert %{asks?: false, claude_asks?: true} = off.("")
        assert %{asks?: false} = off.("ask: Home")
        for ask <- asks, do: assert(%{asks?: true, claude_asks?: true} = off.(ask))
      end
    end

    # The steps for the end of an activity can turn off what else stays on, eg what plays the sound.
    test "success: it asks for the end of an activity too, with a hub and with none" do
      for {tv, hub} <- [
            {"type: samsung-tv\nentity: media_player.tv", ""},
            {"type: tv\nhub: remote.kitchen\nhub name: TV",
             "hub: remote.kitchen\nhub name: Watch\n"}
          ],
          {ask, asks?} <- [{"", false}, {"ask: Off", true}] do
        files = %{
          "tv.device" => tv,
          "radio.device" => "type: receiver\nentity: media_player.radio\n" <> ask,
          "activities/watch.activity" => hub <> "remote: tv\nstop:\n  - radio: Off"
        }

        off = tile(kitchen(files, ["apple-tv"]), "home/kitchen/off")
        assert {hub, ask, off.asks?} == {hub, ask, asks?}
      end
    end

    test "failure: after the one key for on and off, nobody knows whether a TV is on" do
      assert evening(["tv: Power"]).on == nil
      assert evening(["tv: HDMI 1"]).on == {:all, [{"media_player.tv", @awake}]}
    end

    # The command of such a key says it.
    test "success: a key that only the file has can turn a TV off, and then the tile is not on while the TV is" do
      own = &evening(["tv: Good night"], "keys:\n  Good night: " <> &1)
      assert %{on: nil, again: again, claude_asks?: true} = own.("Standby")
      refute is_map_key(again, :changing)
      assert %{on: {:all, [{"media_player.tv", @awake}]}, claude_asks?: false} = own.("NightMode")
    end

    # The tile of an activity with these steps. The TV also has a key of the hub that is for on and off.
    defp evening(steps, more \\ "") do
      tv = "type: tv\nhub: remote.kitchen\nhub name: TV\nentity: media_player.tv\n"
      steps = "start:\n" <> Enum.map_join(steps, "\n", &"  - #{&1}")

      %{
        "tv.device" => tv <> more,
        "apple-tv.device" => "type: apple-tv\nentity: media_player.apple_tv",
        "activities/evening.activity" => steps
      }
      |> kitchen()
      |> tile("home/kitchen/evening")
    end

    test "success: off has the steps of the activity that runs, or else it turns everything off" do
      off =
        kitchen(%{
          "activities/news.activity" => "remote: tv\nstop:\n  - tv: Off",
          "activities/films.activity" => "remote: apple-tv"
        })
        |> tile("home/kitchen/off")

      services = fn steps ->
        for %{action: action} <- steps, do: {action.service, action.entity}
      end

      assert %{"home/kitchen/news" => news} = off.stops
      assert Map.keys(off.stops) == ["home/kitchen/news"]
      assert services.(news.steps) == [{"media_player.turn_off", "media_player.tv"}]
      assert news.on == {:all, [{"media_player.tv", ["off", "unavailable"]}]}

      assert services.(off.steps) == [
               {"media_player.turn_off", "media_player.tv"},
               {"remote.send_command", "remote.apple_tv"}
             ]
    end

    # A type of a person's own can make such a TV. A second Off can turn it on again.
    test "invariant: a TV that is a player too gets its Off once" do
      [kitchen] =
        plans(%{
          "meta/types/tv.device" => "type: player\n",
          "home/kitchen/tv.device" => "type: samsung-tv\nentity: media_player.tv\n"
        })

      assert [%{action: %{service: "media_player.turn_off"}}] =
               tile(kitchen, "home/kitchen/off").steps
    end

    test "success: a TV says whether the room is off, and with no TV each player does" do
      players = %{
        "apple-tv.device" => "type: apple-tv\nentity: media_player.apple_tv",
        "chromecast.device" => "type: player\nentity: media_player.cast"
      }

      on = fn files, without -> tile(kitchen(files, without), "home/kitchen/off").on end

      assert on.(players, []) == {:all, [{"media_player.tv", ["off", "unavailable"]}]}

      assert on.(Map.delete(players, "apple-tv.device"), ["tv", "apple-tv"]) ==
               {:all, [{"media_player.cast", ["off"]}]}

      assert on.(players, ["tv"]) ==
               {:all,
                [
                  {"media_player.apple_tv", ["unavailable", "off"]},
                  {"media_player.cast", ["unavailable", "off"]}
                ]}
    end

    test "failure: a room where nothing goes off has no tile for off" do
      kitchen =
        kitchen(%{"roku.device" => "type: roku\nentity: media_player.roku"}, [
          "tv",
          "apple-tv",
          "radio"
        ])

      assert for(tile <- kitchen.tiles, do: tile.id) == ["home/kitchen/watch-roku"]
    end

    test "failure: an activity is not there as long as none of its things is" do
      kitchen = kitchen(%{"activities/news.activity" => "remote: tv"})
      without_tv = Plan.only(kitchen, &(&1 not in ["media_player.tv", "remote.tv"]))
      ids = fn plan -> for tile <- plan.tiles, do: tile.id end
      assert "home/kitchen/news" in ids.(kitchen)
      refute "home/kitchen/news" in ids.(without_tv)
    end
  end

  defp tile(plan, id) do
    {:ok, tile} = Plan.tile(plan, id)
    tile
  end

  # The commands that each tile sends to a TV, when the hub does already what the tile wants.
  defp power(plan) do
    Map.new(plan.tiles, &{Path.basename(&1.id), for(action <- &1.power, do: action.data.command)})
  end

  # A room with a hub. Its TV has these lines too. Two of its activities are for music, one with a remote.
  defp attic(lines, more \\ %{}) do
    files = %{
      "tv.device" => "type: tv\nhub: remote.attic\nhub name: TV\n#{lines}",
      "speaker.device" => "type: speaker\nentity: media_player.attic",
      "radio.device" => "type: receiver\nhub: remote.attic\nhub name: Radio",
      "activities/watch-tv.activity" => "hub: remote.attic\nhub name: Watch TV\nremote: tv",
      "activities/music.activity" => "hub: remote.attic\nhub name: Listen to Music",
      "activities/news.activity" => "hub: remote.attic\nhub name: Hear the News\nremote: radio"
    }

    room("attic", Map.merge(files, more))
  end

  # A room with no hub for its activities, without these devices.
  defp kitchen(more, without \\ []) do
    files = %{
      "tv.device" => "type: samsung-tv\nentity: media_player.tv",
      "apple-tv.device" => "type: apple-tv\nentity: media_player.apple_tv\ninput: HDMI",
      "radio.device" => "type: receiver\nentity: media_player.radio"
    }

    room(
      "kitchen",
      files |> Map.drop(for name <- without, do: name <> ".device") |> Map.merge(more)
    )
  end

  defp room(name, files) do
    receiver = {"meta/types/receiver.device", "type: speaker\ncan: power, keys"}

    [room] =
      plans(Map.new([receiver | for({file, text} <- files, do: {"home/#{name}/#{file}", text})]))

    room
  end
end
