defmodule Orac.House.ApplianceTest do
  @moduledoc "A room with no hub: what it shows, and what a push and a key do there."

  use Orac.HouseCase, async: true

  import Orac.TestState, only: [miss: 2]

  alias Orac.House.{Key, Playing, Room, State, TypedText}

  @sound %{"volume_level" => 0.2, "is_volume_muted" => false}
  @can_be_turned_on %{"supported_features" => 128 + 256}
  @cannot_be_turned_on %{"supported_features" => 256}
  @film %{"media_title" => "Blue Door", "app_name" => "Films"}
  @watch_television "home/the-snug/watch-television"
  @watch_apple_tv "home/the-snug/watch-apple-tv"

  describe "the room" do
    test "success: it has a tile for each player, then the one for off" do
      room = room(heard(samsung_tv: "off", apple_tv: "off", roku: "idle"))

      assert Enum.map(room.tiles, &{&1.id, &1.name}) == [
               {"home/the-snug/watch-apple-tv", "Watch Apple TV"},
               {"home/the-snug/watch-roku", "Watch Roku"},
               {"home/the-snug/off", "Off"}
             ]
    end

    test "success: the television is the first of its devices" do
      room = room(heard(apple_tv: "off", samsung_tv: "off"))

      assert Enum.map(room.devices, &{&1.id, &1.name}) == [
               {"home/the-snug/television", "Television"},
               {"home/the-snug/apple-tv", "Apple TV"}
             ]
    end

    # A television can be away while it is off. Nobody knows what an Apple TV does while it is away.
    test "success: it says of each device whether the app knows that it is off" do
      for {kind, id, off, not_known} <- [
            {:samsung_tv, "home/the-snug/television", ["off", "unavailable"], ["on"]},
            {:old_samsung_tv, "home/the-snug/old-television", ["off", "unavailable"], ["on"]},
            {:apple_tv, "home/the-snug/apple-tv", ["off"], ["idle", "playing", "unavailable"]},
            {:roku, "home/the-snug/roku", ["off"], ["idle", "on", "unavailable"]}
          ],
          {states, off?, turns} <- [{off, true, :on}, {not_known, false, nil}],
          state <- states do
        room = State.room(heard([{kind, state}]), snug([kind]))
        assert [%{id: ^id} = device] = room.devices
        assert {id, state, device.off?, device.turns} == {id, state, off?, turns}
      end
    end

    test "success: the link follows both entities of each device, and the text field of an Apple TV" do
      assert snug([:apple_tv, :roku, :samsung_tv]).entities == [
               "media_player.snug_samsung_tv",
               "remote.snug_samsung_tv",
               "media_player.snug_apple_tv",
               "remote.snug_apple_tv",
               "binary_sensor.snug_apple_tv_keyboard_focus",
               "media_player.snug_roku",
               "remote.snug_roku"
             ]
    end

    test "success: a file can name each entity, where Home Assistant has other names for them" do
      entity = "entity: remote.barn_box, media_player.barn_player, binary_sensor.barn_field"
      [barn] = plans(%{"home/barn/apple-tv.device" => "type: apple-tv\n" <> entity})

      assert barn.entities ==
               ["media_player.barn_player", "remote.barn_box", "binary_sensor.barn_field"]

      awake = %State{linked?: true} |> report("media_player.barn_player", "idle")
      connected = report(awake, "remote.barn_box", "on")
      assert %{keys: []} = State.room(awake, barn).remote
      assert {:ok, [%{entity: "remote.barn_box"}], _state} = State.key(connected, barn, :ok)
    end

    test "success: an activity runs while the television is on and its player is awake" do
      for {television, player, watch, off} <- [
            {"off", "off", :off, :on},
            {"off", "idle", :off, :on},
            {"on", "off", :off, :off},
            {"on", "playing", :on, :off},
            # An old television is away while it is off.
            {"unavailable", "playing", :off, :on}
          ] do
        room = room(heard(samsung_tv: television, apple_tv: player))
        assert tiles(room) == %{"watch-apple-tv" => watch, "off" => off}
      end
    end

    test "success: the remote has the keys of the player, and the volume of the television" do
      remote = room(heard(samsung_tv: "on", apple_tv: "idle")).remote

      assert %{name: "Watch Apple TV", state: :on} = remote

      assert remote.keys == [
               :up,
               :down,
               :left,
               :right,
               :ok,
               :back,
               :home,
               :menu,
               :volume_up,
               :volume_down,
               :mute,
               :play,
               :pause,
               :play_pause
             ]
    end

    test "success: the volume is the one of the television, when it reports a level" do
      loud = room(hear(heard(apple_tv: "idle"), :samsung_tv, "on", @sound))
      silent = room(heard(samsung_tv: "on", apple_tv: "idle"))

      assert loud.volume == %{level: 20, muted?: false}
      assert for(device <- loud.devices, do: device.volume) == [loud.volume, loud.volume]
      assert silent.volume == nil
    end

    test "success: a television that goes to 0 shows that at once" do
      loud = hear(heard(apple_tv: "idle"), :samsung_tv, "on", @sound)
      silent = hear(loud, :samsung_tv, "on", %{@sound | "volume_level" => 0})
      assert room(silent).volume == %{level: 0, muted?: false}
    end

    # On for a TV that is on already is no mistake, and neither is Off for one that is off. But they send nothing.
    test "invariant: a key is on the screen when a press of it sends something, and only then" do
      for television <- ["off", "on", "unavailable"], player <- ["off", "idle", "unavailable"] do
        state = heard(samsung_tv: television, apple_tv: player)
        room = room(state)

        for {of, shown} <- [
              {:activity, keys_of(room.remote)} | Enum.map(room.devices, &{&1.id, &1.keys})
            ] do
          sends =
            Enum.filter(Key.all(), &match?({:ok, [_ | _], _}, State.key(state, snug(), of, &1)))

          assert {of, sends} == {of, shown}
        end
      end
    end

    test "invariant: a room that stops answering keeps its last known state, and takes nothing" do
      running = heard(samsung_tv: "on", apple_tv: "playing")

      away =
        running
        |> hear(:samsung_tv, "unavailable")
        |> hear(:apple_tv, "unavailable")

      {[], unlinked} = State.link(running, false)

      for state <- [away, unlinked] do
        assert %Room{answering?: false, remote: %{name: "Watch Apple TV", keys: []}} = room(state)
        assert tiles(room(state)) == tiles(room(running))
        assert State.push(state, snug(), "home/the-snug/off") == {:error, :no_answer}
      end
    end
  end

  # One look of Home Assistant that brings nothing makes a Roku unavailable until the next one, some seconds later.
  describe "a player that goes away while its room answers" do
    setup do
      playing = heard(samsung_tv: "on", roku: "playing")
      %{playing: playing, away: hear(playing, :roku, "unavailable")}
    end

    test "invariant: its activity stays, with the same remote, and only the sound works", %{
      playing: playing,
      away: away
    } do
      assert %{"watch-roku" => :on, "off" => :off} = tiles(room(away))
      sound = [:volume_up, :volume_down, :mute]
      assert room(away).remote == %{room(playing).remote | keys: sound}
      assert room(hear(away, :roku, "playing")) == room(playing)
    end

    # Home Assistant reports the player and its remote one after the other, and it promises no order.
    test "invariant: its remote stays in each step while the two go away and come back", %{
      playing: playing
    } do
      %{id: id, has: has} = room(playing).remote
      go = snug_reports(:roku, "unavailable", %{})
      come = snug_reports(:roku, "playing", %{})

      for first <- [go, Enum.reverse(go)], then <- [come, Enum.reverse(come)] do
        steps = Enum.scan(first ++ then, playing, &one_report/2)
        for step <- steps, do: assert(%{id: ^id, has: ^has} = room(step).remote)
        assert room(List.last(steps)) == room(playing)
      end
    end

    # With an input, a push could still switch the television to a player that is not there.
    test "failure: the tile names it, and a push is refused", %{away: away} do
      watch = "home/the-snug/watch-roku"

      for snug <- [snug(), snug([:samsung_tv, :roku], roku: "input: HDMI")] do
        tile = away |> State.room(snug) |> Map.fetch!(:tiles) |> Enum.find(&(&1.id == watch))
        assert %{state: :on, answering?: false, silent: ["Roku"]} = tile
        assert State.push(away, snug, watch) == {:error, :no_answer}
      end
    end

    test "success: with the television off, its activity has ended", %{away: away} do
      off = room(hear(away, :samsung_tv, "off"))
      assert %{"watch-roku" => :off, "off" => :on} = tiles(off)
      assert off.remote == nil
    end

    test "success: another activity that is on comes first, unless a person started this one last" do
      both = heard(samsung_tv: "on", apple_tv: "playing", roku: "playing")
      by_hand = room(hear(both, :apple_tv, "unavailable"))
      assert %{"watch-apple-tv" => :off, "watch-roku" => :on} = tiles(by_hand)
      assert by_hand.remote.name == "Watch Roku"

      {:ok, _actions, started} = State.push(both, snug(), "home/the-snug/watch-apple-tv")
      by_orac = room(hear(started, :apple_tv, "unavailable"))
      assert %{"watch-apple-tv" => :on, "watch-roku" => :off} = tiles(by_orac)
      assert by_orac.remote.name == "Watch Apple TV"
    end

    # A television is away while it is off.
    test "failure: a player says that it does not answer, and a television does not", %{
      away: away
    } do
      assert states(away) == %{"Television" => nil, "Roku" => :no_answer}
      no_television = heard(samsung_tv: "unavailable", roku: "idle")
      assert states(no_television) == %{"Television" => nil, "Roku" => nil}
    end

    # So does a stick that has its power from its television, while that is off.
    test "success: one that is away has no state while its On can start it" do
      away = hear(heard(apple_tv: "unavailable"), :samsung_tv, "off", @can_be_turned_on)
      assert %{devices: [_television, %{state: nil, keys: [:power_on]}]} = room(away)
    end

    defp states(state), do: Map.new(room(state).devices, &{&1.name, &1.state})

    defp one_report({entity, report}, house) do
      {[], house} = State.hear(house, entity, report)
      house
    end
  end

  # A television with a remote of its own can show something without its player, eg a channel. Home Assistant can turn some of
  # them on only with an automation.
  describe "the activity of a television, beside the one of its player" do
    setup do
      %{off: hear(heard(roku: "idle"), :samsung_tv, "off", @can_be_turned_on)}
    end

    test "success: a push turns on the television alone, and its own remote is there then", %{
      off: off
    } do
      {:ok, actions, asked} = State.push(off, snug(), @watch_television)
      assert what_each_gets(actions) == [{"media_player.snug_samsung_tv", "media_player.turn_on"}]
      assert tiles(room(asked))["watch-television"] == :changing

      # A Roku is awake at all times.
      on = hear(asked, :samsung_tv, "on")
      assert %{"watch-television" => :on, "watch-roku" => :off, "off" => :off} = tiles(room(on))
      assert {:ok, [%{entity: "remote.snug_samsung_tv"}], _state} = State.key(on, snug(), :up)
    end

    test "success: while the player shows something, a push sends nothing and changes the remote" do
      both = hear(heard(apple_tv: "playing"), :samsung_tv, "on", @can_be_turned_on)
      assert room(both).remote.name == "Watch Apple TV"

      {:ok, [], pushed} = State.push(both, snug(), @watch_television)
      assert %{"watch-television" => :on, "watch-apple-tv" => :off} = tiles(room(pushed))
      assert room(pushed).remote.name == "Watch Television"

      {:ok, [], back} = State.push(pushed, snug(), "home/the-snug/watch-apple-tv")
      assert room(back).remote.name == "Watch Apple TV"
    end

    test "invariant: Off is the same, whichever of the two is on" do
      both = hear(heard(apple_tv: "playing"), :samsung_tv, "on", @can_be_turned_on)
      {:ok, [], pushed} = State.push(both, snug(), @watch_television)

      for state <- [both, pushed] do
        {:ok, actions, _asked} = State.push(state, snug(), "home/the-snug/off")

        assert what_each_gets(actions) == [
                 {"media_player.snug_samsung_tv", "media_player.turn_off"},
                 {"remote.snug_apple_tv", "suspend"}
               ]
      end
    end

    test "failure: the room does not have it while Home Assistant cannot turn the television on" do
      for state <- ["on", "off", "unavailable"], says <- [%{}, @cannot_be_turned_on] do
        cannot = hear(heard(roku: "idle"), :samsung_tv, state, says)
        refute is_map_key(tiles(room(cannot)), "watch-television")
        assert State.push(cannot, snug(), @watch_television) == {:error, :unknown_tile}
      end
    end

    test "success: its tile names the television, and no other tile does", %{off: off} do
      said = for %{beside_a_player: "" <> id} = tile <- room(off).tiles, do: {tile.id, id}
      assert said == [{@watch_television, "home/the-snug/television"}]
    end

    test "success: it comes when Home Assistant can do that for the first time" do
      cannot = hear(heard(roku: "idle"), :samsung_tv, "off", @cannot_be_turned_on)
      can = hear(cannot, :samsung_tv, "off", @can_be_turned_on)
      assert tiles(room(can))["watch-television"] == :off
    end

    test "invariant: it stays while the television is off, or away", %{off: off} do
      on = hear(off, :samsung_tv, "on", @can_be_turned_on)

      for state <- ["off", "unavailable"] do
        assert is_map_key(tiles(room(hear(on, :samsung_tv, state))), "watch-television")
      end
    end

    # A restart takes the link away. Then the television is away, and its automation is the last to come back.
    test "invariant: it stays while Home Assistant starts", %{off: off} do
      {[], down} = State.link(off, false)
      {[], up} = State.link(down, true)
      away = hear(up, :samsung_tv, "unavailable")
      without = hear(away, :samsung_tv, "off", @cannot_be_turned_on)

      for state <- [down, up, away, without] do
        assert is_map_key(tiles(room(state)), "watch-television")
      end
    end
  end

  # For a TV of Samsung or LG, that needs an automation, and most homes have none.
  describe "a television that is off, and that Home Assistant cannot turn on" do
    setup do
      off = hear(%State{linked?: true}, :samsung_tv, "off", @cannot_be_turned_on)
      %{off: off, alone: snug([:samsung_tv]), beside: snug([:samsung_tv, :apple_tv])}
    end

    test "failure: its tile and its page say so, and nothing goes out", %{off: off, alone: alone} do
      assert %{state: :off, answering?: false, silent: [], cannot_turn_on: ["Television"]} =
               tile(off, alone, @watch_television)

      assert [%{state: nil, cannot_turn_on?: true, keys: keys}] = State.room(off, alone).devices
      assert :power_on not in keys
      assert State.push(off, alone, @watch_television) == {:error, :no_answer}
    end

    test "success: it is over when the television is on, or when Home Assistant can turn it on",
         %{off: off, alone: alone} do
      for {says, more} <- [{"on", @cannot_be_turned_on}, {"off", @can_be_turned_on}] do
        state = hear(off, :samsung_tv, says, more)
        assert %{answering?: true, cannot_turn_on: []} = tile(state, alone, @watch_television)
        assert [%{cannot_turn_on?: false}] = State.room(state, alone).devices
      end
    end

    test "invariant: one that is away, or of which nobody knows what it does, only does not answer",
         %{off: off, alone: alone} do
      for says <- ["unavailable", "unknown"] do
        state = hear(off, :samsung_tv, says)

        assert %{answering?: false, silent: ["The Snug"], cannot_turn_on: []} =
                 tile(state, alone, @watch_television)

        assert [%{cannot_turn_on?: false}] = State.room(state, alone).devices
      end
    end

    # The player can turn it on over HDMI.
    test "success: no name is there while its player can start, or is on its way", %{
      off: off,
      beside: beside
    } do
      asleep = hear(off, :apple_tv, "off")
      {:ok, [_wake], asked} = State.push(asleep, beside, @watch_apple_tv)
      awake = hear(asked, :apple_tv, "idle")

      for state <- [asleep, asked, awake] do
        assert %{answering?: true, cannot_turn_on: []} = tile(state, beside, @watch_apple_tv)
      end

      says = for state <- [asleep, asked, awake], do: television(state, beside).cannot_turn_on?
      assert says == [true, false, false]
    end

    test "failure: when it alone stayed off after a push, the tile names it", %{
      off: off,
      beside: beside
    } do
      {:ok, [_wake], asked} = off |> hear(:apple_tv, "off") |> State.push(beside, @watch_apple_tv)
      {_more_wakes, failed} = asked |> hear(:apple_tv, "idle") |> in_vain()

      assert %{state: :failed, silent: [], cannot_turn_on: ["Television"]} =
               tile(failed, beside, @watch_apple_tv)
    end

    test "failure: when its player did not wake either, that can be the reason", %{
      off: off,
      beside: beside
    } do
      {:ok, [_wake], asked} = off |> hear(:apple_tv, "off") |> State.push(beside, @watch_apple_tv)
      {_more_wakes, failed} = in_vain(asked)

      assert %{state: :failed, silent: ["The Snug"], cannot_turn_on: []} =
               tile(failed, beside, @watch_apple_tv)
    end

    test "failure: a player that is away is what does not answer, also when only its remote is",
         %{off: off, beside: beside} do
      away = hear(off, :apple_tv, "unavailable")
      no_remote = off |> hear(:apple_tv, "idle") |> report("remote.snug_apple_tv", "unavailable")

      for state <- [away, no_remote] do
        assert %{answering?: false, silent: ["Apple TV"], cannot_turn_on: []} =
                 tile(state, beside, @watch_apple_tv)
      end
    end

    test "failure: the tile of a player that Home Assistant cannot turn on either names both", %{
      off: off
    } do
      snug = snug([:samsung_tv, :chromecast])
      state = hear(off, :chromecast, "off", @cannot_be_turned_on)

      assert %{answering?: false, silent: [], cannot_turn_on: ["Chromecast", "Television"]} =
               tile(state, snug, "home/the-snug/watch-chromecast")
    end

    # Home Assistant does not have to turn on what a hub turns on.
    test "invariant: one behind a hub is never there" do
      barn = behind_hub("type: tv\nhub: remote.barn\nhub name: TV\nentity: media_player.barn_tv")
      state = report(barn_with_hub(), "media_player.barn_tv", "off")
      {:ok, [_by_hub], asked} = State.push(state, barn, "home/barn/news")
      {[], failed} = State.give_up(asked, barn.id)

      for {state, shows} <- [{state, :off}, {asked, :changing}, {failed, :failed}] do
        assert %{state: ^shows, cannot_turn_on: []} = tile(state, barn, "home/barn/news")
        assert [%{cannot_turn_on?: false}] = State.room(state, barn).devices
      end
    end

    defp tile(state, plan, id),
      do: state |> State.room(plan) |> Map.fetch!(:tiles) |> Enum.find(&(&1.id == id))

    defp television(state, plan) do
      Enum.find(State.room(state, plan).devices, &(&1.id == "home/the-snug/television"))
    end
  end

  describe "what a device plays" do
    setup do
      %{plays: hear(heard(samsung_tv: "on"), :apple_tv, "playing", @film)}
    end

    test "success: it is what the player says, and the television beside it says nothing", %{
      plays: plays
    } do
      assert %{
               "home/the-snug/apple-tv" => %Playing{title: "Blue Door", app: "Films"},
               "home/the-snug/television" => nil
             } == plays |> room() |> playing()
    end

    # What a player said last can be hours old.
    test "failure: a player that is away, or that nobody can reach, says nothing", %{plays: plays} do
      {[], unlinked} = State.link(plays, false)

      for state <- [hear(plays, :apple_tv, "unavailable"), unlinked],
          do: assert(playing(room(state))["home/the-snug/apple-tv"] == nil)
    end

    test "success: a device that only a hub reaches says nothing" do
      barn = behind_hub("type: tv\nhub: remote.barn\nhub name: TV")
      assert barn_with_hub() |> State.room(barn) |> playing() == %{"home/barn/tv" => nil}
    end

    defp playing(room), do: Map.new(room.devices, &{&1.id, &1.playing})
  end

  describe "a room that is not set up" do
    test "success: it is empty, and it answers while Home Assistant does" do
      nothing = %State{linked?: true}

      assert %Room{answering?: true, tiles: [], devices: [], remote: nil, volume: nil} =
               room(nothing)

      assert %Room{answering?: false, tiles: [], devices: []} = room(%State{})
    end

    test "success: a room can be there with only a name" do
      [garden] = plans(%{"home/The Garden/The Garden.room" => ""})

      assert %Room{id: "home/the-garden", answering?: true, tiles: [], devices: []} =
               State.room(%State{linked?: true}, garden)
    end

    test "success: a room with a part of its devices has what those can do" do
      for {kind, state, devices, tiles} <- [
            {:samsung_tv, "on", ["television"], []},
            {:apple_tv, "off", ["apple-tv"], ["watch-apple-tv", "off"]},
            {:roku, "idle", ["roku"], ["watch-roku"]}
          ] do
        room = room(heard([{kind, state}]))
        assert Enum.map(room.devices, &Path.basename(&1.id)) == devices
        assert Enum.map(room.tiles, &Path.basename(&1.id)) == tiles
      end
    end

    test "success: a device that comes later joins the room" do
      player = heard(apple_tv: "idle")
      both = hear(player, :samsung_tv, "off")
      assert tiles(room(player)) == %{"watch-apple-tv" => :on, "off" => :off}
      assert tiles(room(both)) == %{"watch-apple-tv" => :off, "off" => :on}
    end

    test "failure: a push on a tile that is not there yet is refused" do
      assert State.push(%State{linked?: true}, snug(), "home/the-snug/watch-apple-tv") ==
               {:error, :unknown_tile}
    end
  end

  describe "a push" do
    test "success: it wakes the player, and it is done when the television is on too" do
      off = heard(samsung_tv: "off", apple_tv: "off")

      assert {:ok, actions, asked} = State.push(off, snug(), "home/the-snug/watch-apple-tv")
      assert what_each_gets(actions) == [{"remote.snug_apple_tv", "wakeup"}]

      awake = hear(asked, :apple_tv, "idle")
      on = hear(awake, :samsung_tv, "on")

      shown = for state <- [off, asked, awake, on], do: tiles(room(state))["watch-apple-tv"]
      assert shown == [:off, :changing, :changing, :on]
      assert %{name: "Watch Apple TV", state: :changing} = room(asked).remote
    end

    test "success: a Roku gets a key, because each key turns the television on" do
      {:ok, actions, asked} =
        State.push(heard(samsung_tv: "off", roku: "idle"), snug(), "home/the-snug/watch-roku")

      assert what_each_gets(actions) == [{"remote.snug_roku", "home"}]

      assert tiles(room(hear(asked, :samsung_tv, "on"))) == %{"watch-roku" => :on, "off" => :off}
    end

    # For Home Assistant, an old one is awake at all times.
    test "success: an old Apple TV gets Home in place of a wake, and the Off is only for its television" do
      text = "type: old-apple-tv\nentity: media_player.snug_apple_tv\n"
      television = "type: samsung-tv\nentity: media_player.snug_samsung_tv\n"

      [room] =
        plans(%{
          "home/The Snug/apple-tv.device" => text,
          "home/The Snug/television.device" => television
        })

      {:ok, start, asked} =
        State.push(
          heard(samsung_tv: "off", apple_tv: "idle"),
          room,
          "home/the-snug/watch-apple-tv"
        )

      on = hear(asked, :samsung_tv, "on", @can_be_turned_on)
      {:ok, off, _asked} = State.push(on, room, "home/the-snug/off")
      assert what_each_gets(start) == [{"remote.snug_apple_tv", "top_menu"}]
      assert %{"watch-apple-tv" => :on, "off" => :off} = tiles(State.room(on, room))
      assert what_each_gets(off) == [{"media_player.snug_samsung_tv", "media_player.turn_off"}]
    end

    test "success: Home Assistant first connects to an Apple TV that it left alone at its start" do
      off = %{state: "off", attributes: %{}}
      state = heard(samsung_tv: "off", apple_tv: "off")
      {[], alone} = State.hear(state, "remote.snug_apple_tv", off)

      {:ok, first, asked} = State.push(alone, snug(), "home/the-snug/watch-apple-tv")
      {second, _asked} = State.hear(asked, "remote.snug_apple_tv", %{off | state: "on"})
      assert what_each_gets(first) == [{"remote.snug_apple_tv", "remote.turn_on"}]
      assert what_each_gets(second) == [{"remote.snug_apple_tv", "wakeup"}]
    end

    test "success: a Roku in standby takes that key too" do
      state = heard(samsung_tv: "off", roku: "off")
      {:ok, actions, asked} = State.push(state, snug(), "home/the-snug/watch-roku")
      awake = hear(asked, :samsung_tv, "on")
      assert what_each_gets(actions) == [{"remote.snug_roku", "home"}]
      assert %{"watch-roku" => :changing} = tiles(room(awake))
      assert %{"watch-roku" => :on} = tiles(room(hear(awake, :roku, "idle")))
    end

    test "success: it also turns the television on, where Home Assistant can" do
      for {attributes, actions} <- [
            {@can_be_turned_on,
             [
               {"remote.snug_apple_tv", "wakeup"},
               {"media_player.snug_samsung_tv", "media_player.turn_on"}
             ]},
            {@cannot_be_turned_on, [{"remote.snug_apple_tv", "wakeup"}]}
          ] do
        state = hear(heard(apple_tv: "off"), :samsung_tv, "off", attributes)
        assert {:ok, sent, _asked} = State.push(state, snug(), "home/the-snug/watch-apple-tv")
        assert what_each_gets(sent) == actions
      end
    end

    # A Chromecast wakes such a television over HDMI. That takes some seconds, and nothing is left to send then.
    test "success: while a television that only its player turns on wakes up, the tile waits for it" do
      snug = snug([:samsung_tv, :chromecast])

      for off <- ["off", "unavailable"] do
        {:ok, first, asked} =
          State.push(chromecast_and_tv(off), snug, "home/the-snug/watch-chromecast")

        awake = hear(asked, :chromecast, "idle")
        on = hear(awake, :samsung_tv, "on")

        assert what_each_gets(first) == [{"media_player.snug_chromecast", "media_player.turn_on"}]
        assert State.push(awake, snug, "home/the-snug/watch-chromecast") == {:ok, [], awake}

        assert for(state <- [awake, on], do: watch_chromecast(State.room(state, snug))) == [
                 %{state: :changing, answering?: true},
                 %{state: :on, answering?: true}
               ]
      end
    end

    test "failure: when that television never comes on, the tile says so in the end" do
      snug = snug([:samsung_tv, :chromecast])

      {:ok, _first, asked} =
        State.push(chromecast_and_tv("off"), snug, "home/the-snug/watch-chromecast")

      {[], failed} = asked |> hear(:chromecast, "idle") |> in_vain()
      assert %{state: :failed} = watch_chromecast(State.room(failed, snug))
    end

    test "invariant: it turns the television on at the push, and never against a person later" do
      state = hear(heard(apple_tv: "off"), :samsung_tv, "on", @can_be_turned_on)
      {:ok, actions, asked} = State.push(state, snug(), "home/the-snug/watch-apple-tv")
      assert what_each_gets(actions) == [{"remote.snug_apple_tv", "wakeup"}]
      assert {[], _state} = tell(asked, :samsung_tv, "off", @can_be_turned_on)
    end

    test "success: a key for the input waits until the television is on" do
      snug = snug([:samsung_tv, :apple_tv], apple_tv: "input: HDMI")
      state = heard(samsung_tv: "off", apple_tv: "off")

      {:ok, first, asked} = State.push(state, snug, "home/the-snug/watch-apple-tv")
      {none, awake} = tell(asked, :apple_tv, "idle")
      {second, on} = tell(awake, :samsung_tv, "on")
      {no_more, _still_on} = tell(on, :samsung_tv, "on")

      assert Enum.map([first, none, second, no_more], &what_each_gets/1) == [
               [{"remote.snug_apple_tv", "wakeup"}],
               [],
               [{"remote.snug_samsung_tv", "KEY_HDMI"}],
               []
             ]
    end

    test "success: a player that has no power yet wakes as soon as it is there" do
      state = hear(heard(roku: "unavailable"), :samsung_tv, "off", @can_be_turned_on)
      {:ok, first, asked} = State.push(state, snug(), "home/the-snug/watch-roku")
      {none, television_on} = tell(asked, :samsung_tv, "on")
      {second, done} = tell(television_on, :roku, "idle")

      assert Enum.map([first, none, second], &what_each_gets/1) == [
               [{"media_player.snug_samsung_tv", "media_player.turn_on"}],
               [],
               [{"remote.snug_roku", "home"}]
             ]

      assert %{"watch-roku" => :changing} = tiles(room(television_on))
      assert %{"watch-roku" => :on} = tiles(room(done))
    end

    test "success: a person can push again while nothing happens" do
      state = heard(samsung_tv: "off", apple_tv: "off")
      {:ok, actions, asked} = State.push(state, snug(), "home/the-snug/watch-apple-tv")
      assert State.push(asked, snug(), "home/the-snug/watch-apple-tv") == {:ok, actions, asked}
    end

    test "invariant: a push on an activity that plays sends nothing" do
      state = heard(samsung_tv: "on", roku: "playing")
      assert State.push(state, snug(), "home/the-snug/watch-roku") == {:ok, [], state}
    end

    test "success: while nothing plays, it goes out again, because the television can show a channel" do
      state = heard(samsung_tv: "on", roku: "idle")
      assert {:ok, actions, ^state} = State.push(state, snug(), "home/the-snug/watch-roku")
      assert what_each_gets(actions) == [{"remote.snug_roku", "home"}]
    end

    test "success: it starts an old television that was on, and is away now" do
      state = hear(heard(samsung_tv: "on", apple_tv: "off"), :samsung_tv, "unavailable")
      {:ok, actions, asked} = State.push(state, snug(), "home/the-snug/watch-apple-tv")
      on = asked |> hear(:apple_tv, "idle") |> hear(:samsung_tv, "on")

      assert what_each_gets(actions) == [{"remote.snug_apple_tv", "wakeup"}]

      assert for(state <- [asked, on], do: tiles(room(state))["watch-apple-tv"]) == [
               :changing,
               :on
             ]
    end

    test "success: with no television to see, a push on what runs goes out again" do
      state = heard(roku: "playing")
      assert {:ok, actions, ^state} = State.push(state, snug(), "home/the-snug/watch-roku")
      assert what_each_gets(actions) == [{"remote.snug_roku", "home"}]
    end

    test "failure: it is refused when nothing can go out" do
      state = heard(samsung_tv: "off", roku: "unavailable")
      assert State.push(state, snug(), "home/the-snug/watch-roku") == {:error, :no_answer}
    end

    test "failure: the tile says that nobody answered, until the television comes on after all" do
      {:ok, _actions, asked} =
        State.push(
          heard(samsung_tv: "off", apple_tv: "off"),
          snug(),
          "home/the-snug/watch-apple-tv"
        )

      {_more_wakes, failed} = in_vain(asked)
      late = failed |> hear(:apple_tv, "idle") |> hear(:samsung_tv, "on")

      assert %{"watch-apple-tv" => :failed, "off" => :on} = tiles(room(failed))
      assert %{"watch-apple-tv" => :on, "off" => :off} = tiles(room(late))
    end

    test "invariant: after it failed, nothing goes out any more" do
      snug = snug([:samsung_tv, :apple_tv], apple_tv: "input: HDMI")
      state = heard(samsung_tv: "off", apple_tv: "off")
      {:ok, _actions, asked} = State.push(state, snug, "home/the-snug/watch-apple-tv")

      {_more_wakes, failed} = in_vain(asked)
      assert {[], _state} = tell(failed, :samsung_tv, "on")
    end

    test "failure: it fails at once when Home Assistant refuses a part of it" do
      {:ok, [wake], asked} =
        State.push(heard(samsung_tv: "off", roku: "idle"), snug(), "home/the-snug/watch-roku")

      other = %{wake | entity: "remote.attic_roku"}
      {[], refused} = State.refuse(asked, wake)
      assert %{"watch-roku" => :failed} = tiles(room(refused))
      assert State.refuse(asked, other) == {[], asked}
    end

    test "failure: it also fails when Home Assistant refuses a step that waited" do
      snug = snug([:samsung_tv, :apple_tv], apple_tv: "input: HDMI")
      state = heard(samsung_tv: "off", apple_tv: "off")
      {:ok, _actions, asked} = State.push(state, snug, "home/the-snug/watch-apple-tv")
      {[choose_input], waiting} = tell(asked, :samsung_tv, "on")
      {[], refused} = State.refuse(waiting, choose_input)
      assert %{"watch-apple-tv" => :failed} = tiles(room(refused))
    end

    test "success: what waited goes out when Home Assistant is back" do
      snug = snug([:samsung_tv, :apple_tv], apple_tv: "input: HDMI")
      state = heard(samsung_tv: "off", apple_tv: "off")
      {:ok, _actions, asked} = State.push(state, snug, "home/the-snug/watch-apple-tv")

      {[], unlinked} = State.link(asked, false)
      {none, on} = tell(unlinked, :samsung_tv, "on")
      {actions, _linked} = State.link(on, true)
      assert {none, what_each_gets(actions)} == {[], [{"remote.snug_samsung_tv", "KEY_HDMI"}]}
    end
  end

  # After its "off", an Apple TV takes no wake for some seconds, and it does not say so.
  describe "an Apple TV that sleeps on after a wake" do
    setup do
      {:ok, [wake], asked} =
        State.push(heard(apple_tv: "off"), snug(), "home/the-snug/watch-apple-tv")

      %{wake: wake, asked: asked}
    end

    test "success: the push wakes it three more times, and after that the tile says that it failed",
         %{wake: wake, asked: asked} do
      {sent, failed} = in_vain(asked)
      assert sent == [wake, wake, wake]
      assert tiles(room(failed)) == %{"watch-apple-tv" => :failed, "off" => :on}
    end

    test "success: the tile is on its way until it is awake, also by a later wake", %{
      asked: asked
    } do
      {[_wake], later} = State.give_up(asked, snug().id)
      awake = hear(later, :apple_tv, "idle")

      for {state, watch, off} <- [
            {asked, :changing, :off},
            {later, :changing, :off},
            {awake, :on, :off}
          ],
          do: assert(tiles(room(state)) == %{"watch-apple-tv" => watch, "off" => off})
    end

    test "invariant: no wake follows after it was awake once, also when somebody turns it off again" do
      for others <- [[], [samsung_tv: "off"]] do
        {:ok, [_wake], asked} =
          State.push(heard([{:apple_tv, "off"} | others]), snug(), "home/the-snug/watch-apple-tv")

        off_again = asked |> hear(:apple_tv, "idle") |> hear(:apple_tv, "off")
        assert {^others, {[], _state}} = {others, in_vain(off_again)}
      end
    end

    test "invariant: a push while it is awake sends one wake, also when the television is off" do
      state = heard(samsung_tv: "off", apple_tv: "idle")
      {:ok, [_wake], asked} = State.push(state, snug(), "home/the-snug/watch-apple-tv")
      assert {[], failed} = in_vain(asked)
      assert %{"watch-apple-tv" => :failed} = tiles(room(failed))
    end

    test "success: a push right behind Off wakes it too, although it still says that it is awake" do
      off = %{state: "off", attributes: %{}}

      # The report of a television does not count for its player.
      for {others, reports} <- [
            {[], []},
            {[samsung_tv: "off"], ["media_player.snug_samsung_tv"]}
          ] do
        awake = heard([{:apple_tv, "idle"} | others])
        {:ok, [_suspend], asleep} = State.push(awake, snug(), "home/the-snug/off")
        {:ok, [wake], asked} = State.push(asleep, snug(), "home/the-snug/watch-apple-tv")

        asked =
          for entity <- reports ++ ["media_player.snug_apple_tv"], reduce: asked do
            asked -> asked |> State.hear(entity, off) |> elem(1)
          end

        assert {[^wake, ^wake, ^wake], _failed} = in_vain(asked)
      end
    end

    test "invariant: a push on Off ends it at any time, although the room is off already", %{
      asked: asked
    } do
      for state <- until_it_fails(asked) do
        assert {:ok, [], off} = State.push(state, snug(), "home/the-snug/off")
        assert {[], done} = in_vain(off)

        for {state, shown} <- [{off, :changing}, {done, :on}],
            do: assert(tiles(room(state)) == %{"watch-apple-tv" => :off, "off" => shown})
      end
    end

    test "invariant: so does the key for off on the page of a device, and no other key does", %{
      asked: asked
    } do
      {:ok, [_suspend], off} = State.key(asked, snug(), "home/the-snug/apple-tv", :power_off)
      assert State.push(asked, snug(), "home/the-snug/off") == {:ok, [], off}

      for key <- [:home, :ok, :power_on] do
        {:ok, [_action], state} = State.key(asked, snug(), "home/the-snug/apple-tv", key)
        assert {key, in_vain(state)} == {key, in_vain(asked)}
      end
    end

    test "invariant: the key for off of the television ends it too", %{wake: wake} do
      state = heard(samsung_tv: "on", apple_tv: "off")
      {:ok, [^wake], asked} = State.push(state, snug(), "home/the-snug/watch-apple-tv")
      {:ok, [_off], off} = State.key(asked, snug(), "home/the-snug/television", :power_off)
      assert {[], _state} = in_vain(off)
    end

    test "invariant: a new push takes the place of the one before, with wakes of its own", %{
      wake: wake,
      asked: asked
    } do
      for state <- until_it_fails(asked) do
        assert State.push(state, snug(), "home/the-snug/watch-apple-tv") == {:ok, [wake], asked}
      end
    end

    test "failure: a wake that ends with an error ends the push only when it is the last one", %{
      wake: wake,
      asked: asked
    } do
      {more, [last]} = asked |> until_it_fails() |> Enum.split(-1)
      for state <- more, do: assert(State.refuse(state, wake) == {[], state})

      {[], failed} = State.refuse(last, wake)
      assert %{"watch-apple-tv" => :failed} = tiles(room(failed))
    end

    test "invariant: no wake goes out while Home Assistant is not connected to it, and a later one does",
         %{wake: wake, asked: asked} do
      {[], lost} = connection(asked, "off")
      {[], still_lost} = State.give_up(lost, snug().id)
      {[], back} = connection(still_lost, "on")
      assert in_vain(back) == {[wake, wake], elem(in_vain(asked), 1)}
      assert {[], failed} = in_vain(lost)
      assert %{"watch-apple-tv" => :failed} = tiles(room(failed))
    end

    test "invariant: none follows when Home Assistant or the Apple TV was away meanwhile", %{
      asked: asked
    } do
      away = fn state ->
        for entity <- snug([:apple_tv]).entities, reduce: state do
          state -> miss(state, entity)
        end
      end

      for {what, after_it} <- [
            the_link: asked |> link(false) |> link(true),
            the_link_with_no_word: link(asked, true),
            the_apple_tv: asked |> hear(:apple_tv, "unavailable") |> hear(:apple_tv, "off"),
            its_entities: asked |> away.() |> hear(:apple_tv, "off")
          ] do
        assert {^what, {[], failed}} = {what, in_vain(after_it)}
        assert %{"watch-apple-tv" => :failed} = tiles(room(failed))
      end
    end

    test "success: the first wake can wait for the connection, and only then do the others follow",
         %{wake: wake} do
      {[], alone} = connection(heard(apple_tv: "off"), "off")
      {:ok, [_connect], waiting} = State.push(alone, snug(), "home/the-snug/watch-apple-tv")
      {[], failed} = State.give_up(waiting, snug().id)
      assert %{"watch-apple-tv" => :failed} = tiles(room(failed))

      {[^wake], asked} = connection(waiting, "on")
      assert {[^wake, ^wake, ^wake], _failed} = in_vain(asked)
    end

    test "invariant: a Roku gets one key, because a second one takes away what a person has chosen" do
      state = heard(samsung_tv: "off", roku: "idle")
      {:ok, [_home], asked} = State.push(state, snug(), "home/the-snug/watch-roku")
      assert {[], failed} = in_vain(asked)
      assert %{"watch-roku" => :failed} = tiles(room(failed))
    end
  end

  # An Apple TV says only some seconds after a wake that it is awake. So an "off" in that time finds it asleep, and it
  # wakes after that.
  describe "an off that comes while a wake is on its way" do
    setup do
      {:ok, [_wake], asked} =
        State.push(heard(apple_tv: "off", roku: "idle"), snug(), "home/the-snug/watch-apple-tv")

      {:ok, [], off} = State.push(asked, snug(), "home/the-snug/off")
      %{asked: asked, off: off, woken: hear(off, :apple_tv, "idle")}
    end

    test "success: it goes out once more when the Apple TV wakes, and the tile is on its way until then",
         %{off: off, woken: woken} do
      assert {suspend, again} = State.give_up(woken, snug().id)
      assert what_each_gets(suspend) == [{"remote.snug_apple_tv", "suspend"}]

      for {state, shown} <- [
            {off, :changing},
            {woken, :changing},
            {again, :changing},
            {hear(again, :apple_tv, "off"), :on}
          ],
          do: assert(%{"watch-apple-tv" => :off, "off" => ^shown} = tiles(room(state)))
    end

    test "invariant: it goes out once more at most", %{woken: woken} do
      {[_suspend], again} = State.give_up(woken, snug().id)
      off = hear(again, :apple_tv, "off")

      for state <- [again, off],
          do: assert({[], _state} = state |> hear(:apple_tv, "idle") |> in_vain())
    end

    test "invariant: an Apple TV that wakes later stays on", %{off: off} do
      {[], over} = State.give_up(off, snug().id)
      later = hear(over, :apple_tv, "idle")
      assert %{"watch-apple-tv" => :on, "off" => :off} = tiles(room(later))
      assert in_vain(later) == {[], later}
    end

    test "invariant: so does one that wakes when no wake was on its way", %{asked: asked} do
      {_wakes, failed} = in_vain(asked)
      {[], alone} = connection(heard(apple_tv: "off"), "off")
      {:ok, [_connect], not_connected} = State.push(alone, snug(), "home/the-snug/watch-apple-tv")

      for state <- [heard(apple_tv: "off"), failed, not_connected] do
        {:ok, [], off} = State.push(state, snug(), "home/the-snug/off")
        later = hear(off, :apple_tv, "idle")
        assert in_vain(later) == {[], later}
      end
    end

    test "invariant: whatever else a person uses in the room takes it back", %{
      off: off,
      woken: woken
    } do
      for state <- [off, woken],
          {what, use} <- [
            the_same_tile: &State.push(&1, snug(), "home/the-snug/watch-apple-tv"),
            another_tile: &State.push(&1, snug(), "home/the-snug/watch-roku"),
            its_key_for_on: &State.key(&1, snug(), "home/the-snug/apple-tv", :power_on),
            another_key: &State.key(&1, snug(), "home/the-snug/apple-tv", :home),
            a_key_of_another_device: &State.key(&1, snug(), "home/the-snug/roku", :up)
          ] do
        {:ok, [_action], used} = use.(state)
        awake = hear(used, :apple_tv, "idle")
        assert {^what, {[], _state}} = {what, in_vain(awake)}
        assert {what, tiles(room(awake))["watch-apple-tv"]} == {what, :on}
      end
    end

    test "success: a push on the activity shows at once that the Apple TV is awake", %{
      woken: woken
    } do
      {:ok, [_wake], on} = State.push(woken, snug(), "home/the-snug/watch-apple-tv")
      assert %{"watch-apple-tv" => :on, "off" => :off} = tiles(room(on))
      assert in_vain(on) == {[], on}
    end

    test "success: an Apple TV that goes away for a moment and comes back awake counts too", %{
      off: off
    } do
      away = hear(off, :apple_tv, "unavailable")
      assert {suspend, _state} = away |> hear(:apple_tv, "idle") |> State.give_up(snug().id)
      assert what_each_gets(suspend) == [{"remote.snug_apple_tv", "suspend"}]
    end

    test "invariant: a second one leaves it as it is, by the tile and by the key", %{
      off: off,
      woken: woken
    } do
      for state <- [off, woken] do
        assert State.push(state, snug(), "home/the-snug/off") == {:ok, [], state}

        {:ok, sent, then} = State.key(state, snug(), "home/the-snug/apple-tv", :power_off)
        assert what_each_gets(sent) == [{"remote.snug_apple_tv", "suspend"}]
        assert then.asked == state.asked
      end
    end

    test "success: it is done when somebody else turns the Apple TV off", %{woken: woken} do
      asleep = hear(woken, :apple_tv, "off")
      assert %{"off" => :on} = tiles(room(asleep))
      assert in_vain(asleep) == {[], asleep}
    end

    test "success: so it is when Home Assistant does not have the Apple TV any more", %{
      woken: woken
    } do
      gone = miss(woken, "media_player.snug_apple_tv")
      assert {[], over} = State.give_up(gone, snug().id)
      assert in_vain(over) == {[], over}
    end

    test "invariant: a break in the link to Home Assistant ends it", %{off: off, woken: woken} do
      for state <- [off, woken] do
        back = state |> link(false) |> link(true) |> hear(:apple_tv, "idle")
        assert in_vain(back) == {[], back}
      end
    end

    test "failure: the tile says when the Apple TV does not take the last one", %{woken: woken} do
      {[suspend], again} = State.give_up(woken, snug().id)

      for {actions, failed} <- [State.refuse(again, suspend), in_vain(again)],
          do: assert({actions, tiles(room(failed))["off"]} == {[], :failed})
    end

    test "success: a television that is on goes off at once, and again with the Apple TV that turned it on" do
      %{turn_off: turn_off, off: off} = television_on()

      assert what_each_gets(turn_off) == [
               {"media_player.snug_samsung_tv", "media_player.turn_off"}
             ]

      woken =
        off |> hear(:samsung_tv, "off") |> hear(:apple_tv, "idle") |> hear(:samsung_tv, "on")

      {both, again} = State.give_up(woken, snug().id)

      assert what_each_gets(both) == [
               {"media_player.snug_samsung_tv", "media_player.turn_off"},
               {"remote.snug_apple_tv", "suspend"}
             ]

      shown = for state <- [off, woken, again], do: tiles(room(state))["off"]
      assert shown == [:changing, :changing, :changing]
      assert %{"off" => :on} = tiles(room(hear(again, :samsung_tv, "off")))
    end

    test "failure: the tile says when that television stays on, and nothing goes out twice" do
      %{turn_off: [turn_off], off: off} = television_on()
      {[], waiting} = State.give_up(off, snug().id)
      assert %{"off" => :changing} = tiles(room(waiting))

      for {actions, failed} <- [in_vain(waiting), State.refuse(off, turn_off)],
          do: assert({actions, tiles(room(failed))["off"]} == {[], :failed})
    end
  end

  describe "the push that turns the room off" do
    test "success: the television goes off first, then the player sleeps" do
      state = heard(samsung_tv: "on", apple_tv: "playing")
      {:ok, actions, asked} = State.push(state, snug(), "home/the-snug/off")

      assert what_each_gets(actions) == [
               {"media_player.snug_samsung_tv", "media_player.turn_off"},
               {"remote.snug_apple_tv", "suspend"}
             ]

      off = hear(asked, :samsung_tv, "off")

      assert for(state <- [state, asked, off], do: tiles(room(state))["off"]) == [
               :off,
               :changing,
               :on
             ]
    end

    test "success: an old television is done when it is away" do
      {:ok, _actions, asked} =
        State.push(heard(samsung_tv: "on", apple_tv: "playing"), snug(), "home/the-snug/off")

      assert tiles(room(hear(asked, :samsung_tv, "unavailable")))["off"] == :on
    end

    # Somebody can take a television out of Home Assistant at any time.
    test "success: so it is when Home Assistant does not have the television any more" do
      {:ok, _actions, asked} =
        State.push(heard(samsung_tv: "on", apple_tv: "playing"), snug(), "home/the-snug/off")

      gone = miss(asked, "media_player.snug_samsung_tv")
      assert tiles(room(gone))["off"] == :on
      refute is_map_key(State.waits(gone), snug().id)
    end

    test "success: with the television off, one more push sends a player to sleep" do
      for {player, sent} <- [
            {"idle", [{"remote.snug_apple_tv", "suspend"}]},
            {"off", []}
          ] do
        state = heard(samsung_tv: "off", apple_tv: player)
        {:ok, actions, pushed} = State.push(state, snug(), "home/the-snug/off")
        assert {what_each_gets(actions), State.waits(pushed)} == {sent, %{}}
      end
    end

    test "success: with two players and no television, it is done when both sleep or are away" do
      snug = snug([:apple_tv, :chromecast])
      off = fn state -> tiles(State.room(state, snug))["off"] end
      plays = heard(apple_tv: "off", chromecast: "playing")
      {:ok, actions, asked} = State.push(plays, snug, "home/the-snug/off")

      assert what_each_gets(actions) == [
               {"media_player.snug_chromecast", "media_player.turn_off"}
             ]

      assert {off.(plays), off.(asked)} == {:off, :changing}
      assert off.(hear(asked, :chromecast, "off")) == :on
      assert off.(hear(asked, :chromecast, "unavailable")) == :on
    end

    test "invariant: only a television that is on gets it, because its key also turns it on" do
      television_off = heard(samsung_tv: "off", apple_tv: "playing")
      {:ok, _wake, asked} = State.push(television_off, snug(), "home/the-snug/watch-apple-tv")
      {:ok, actions, off} = State.push(asked, snug(), "home/the-snug/off")
      assert what_each_gets(actions) == [{"remote.snug_apple_tv", "suspend"}]
      assert {[], _state} = tell(off, :samsung_tv, "on")
    end

    test "invariant: a second push sends nothing, because the first can be on its way" do
      {:ok, _actions, asked} =
        State.push(heard(samsung_tv: "on", apple_tv: "playing"), snug(), "home/the-snug/off")

      assert State.push(asked, snug(), "home/the-snug/off") == {:ok, [], asked}
    end

    test "invariant: a Roku stays awake, so only the television goes off" do
      {:ok, actions, _asked} =
        State.push(heard(samsung_tv: "on", roku: "playing"), snug(), "home/the-snug/off")

      assert what_each_gets(actions) == [
               {"media_player.snug_samsung_tv", "media_player.turn_off"}
             ]
    end
  end

  describe "an old television, which only its player turns on and off" do
    @its_keys [
      up: "KEY_UP",
      down: "KEY_DOWN",
      left: "KEY_LEFT",
      right: "KEY_RIGHT",
      ok: "KEY_ENTER",
      back: "KEY_RETURN",
      home: "KEY_CONTENTS",
      menu: "KEY_MENU",
      exit: "KEY_EXIT",
      volume_up: "KEY_VOLUP",
      volume_down: "KEY_VOLDOWN",
      mute: "KEY_MUTE",
      input: "KEY_SOURCE"
    ]

    setup do
      %{plan: snug([:apple_tv, :old_samsung_tv], apple_tv: "without: Volume")}
    end

    test "success: the sound goes to it, on each page of the room", %{plan: plan} do
      state = heard(old_samsung_tv: "on", apple_tv: "idle")

      for of <- [:activity, "home/the-snug/old-television", "home/the-snug/apple-tv"],
          {key, command} <- [
            volume_up: "KEY_VOLUP",
            volume_down: "KEY_VOLDOWN",
            mute: "KEY_MUTE"
          ] do
        assert {:ok, [action], ^state} = State.key(state, plan, of, key)
        assert {of, what_each_gets([action])} == {of, [{"remote.snug_old_samsung_tv", command}]}
      end
    end

    test "success: it is the first device of the room, with the keys for its own menus", %{
      plan: plan
    } do
      state = heard(old_samsung_tv: "on", apple_tv: "idle")

      assert [%{id: "home/the-snug/old-television", has: has, keys: keys}, _apple_tv] =
               State.room(state, plan).devices

      assert {has, keys} == {Keyword.keys(@its_keys), Keyword.keys(@its_keys)}

      for {key, command} <- @its_keys do
        assert {:ok, [action], ^state} =
                 State.key(state, plan, "home/the-snug/old-television", key)

        assert what_each_gets([action]) == [{"remote.snug_old_samsung_tv", command}]
      end
    end

    test "invariant: the remote of the room and the page of its player stay with the player", %{
      plan: plan
    } do
      alone = State.room(heard(apple_tv: "idle"), plan)
      state = heard(old_samsung_tv: "on", apple_tv: "idle")
      room = State.room(state, plan)
      [_television, player] = room.devices
      [player_alone] = alone.devices

      for {of, keys, keys_alone} <- [
            {:activity, room.remote.keys, alone.remote.keys},
            {"home/the-snug/apple-tv", player.keys, player_alone.keys}
          ] do
        assert keys -- Key.sound() == keys_alone

        for key <- keys -- Key.sound() do
          {:ok, [action], _state} = State.key(state, plan, of, key)
          assert {of, key, action.entity} == {of, key, "remote.snug_apple_tv"}
        end
      end
    end

    test "invariant: the tiles go by the player alone, whatever this television says", %{
      plan: plan
    } do
      for television <- ["on", "unavailable"],
          {player, watch, off} <- [{"idle", :on, :off}, {"off", :off, :on}] do
        room = State.room(heard(old_samsung_tv: television, apple_tv: player), plan)
        assert tiles(room) == %{"watch-apple-tv" => watch, "off" => off}
      end
    end

    test "invariant: no push sends it anything", %{plan: plan} do
      for television <- ["on", "unavailable"],
          {player, tile, command} <- [
            {"off", "home/the-snug/watch-apple-tv", "wakeup"},
            {"idle", "home/the-snug/off", "suspend"}
          ] do
        state = heard(old_samsung_tv: television, apple_tv: player)
        {:ok, actions, _asked} = State.push(state, plan, tile)
        assert what_each_gets(actions) == [{"remote.snug_apple_tv", command}]
      end
    end

    test "failure: its keys do nothing while it is off, and they stay in their places", %{
      plan: plan
    } do
      state = heard(old_samsung_tv: "unavailable", apple_tv: "idle")

      for of <- [:activity, "home/the-snug/old-television", "home/the-snug/apple-tv"],
          key <- Key.sound(),
          do: assert(State.key(state, plan, of, key) == {:error, :no_answer})

      [television, player] = State.room(state, plan).devices
      assert {television.has, television.keys} == {Keyword.keys(@its_keys), []}
      assert Enum.filter(player.has, &(&1 in Key.sound())) == Key.sound()
      assert Enum.filter(player.keys, &(&1 in Key.sound())) == []
    end

    test "failure: nobody knows its level, and not whether it is mute", %{plan: plan} do
      state = heard(old_samsung_tv: "on", apple_tv: "idle")
      quiet = hear(state, :old_samsung_tv, "on", %{"is_volume_muted" => false})
      assert %{volume: nil, devices: [%{volume: nil}, %{volume: nil}]} = State.room(quiet, plan)
    end

    test "success: until Home Assistant has it, the room has its player alone", %{plan: plan} do
      room = State.room(heard(apple_tv: "idle"), plan)
      assert [%{id: "home/the-snug/apple-tv", has: has}] = room.devices
      assert Enum.filter(has, &(&1 in Key.sound())) == []
      assert %{"watch-apple-tv" => :on} = tiles(room)
    end
  end

  # That key turns off a television that is on.
  describe "a television with one key for on and off" do
    @one_key "type: tv\nhub: remote.barn\nhub name: TV\nwithout: On, Off\nwakes by: Power\n"

    test "success: a push sends it while the television says that it is off, and at no other time" do
      barn = behind_hub(@one_key <> "entity: media_player.barn_tv")

      for {says, sent} <- [{"off", ["PowerToggle"]}, {"unavailable", ["PowerToggle"]}, {"on", []}] do
        house = barn_with_hub() |> report("media_player.barn_tv", says)
        {:ok, actions, _asked} = State.push(house, barn, "home/barn/news")
        assert {says, commands(actions)} == {says, sent}
      end
    end

    test "invariant: with no report, nobody knows what that key would do, and no push sends it" do
      assert {:ok, [], _house} =
               State.push(barn_with_hub(), behind_hub(@one_key), "home/barn/news")
    end

    test "success: a person can press it on the page of the television at any time" do
      barn = behind_hub(@one_key <> "entity: media_player.barn_tv")

      for says <- ["off", "unavailable", "on"] do
        house = report(barn_with_hub(), "media_player.barn_tv", says)
        {:ok, actions, _house} = State.key(house, barn, "home/barn/tv", :power)
        assert {says, commands(actions)} == {says, ["PowerToggle"]}
      end
    end
  end

  # Eg Good Night. The television of the Barn takes a second key for off as one for on.
  describe "an activity that turns something off" do
    @tv_and_player %{
      "home/barn/tv.device" => "type: samsung-tv\nentity: media_player.barn_tv",
      "home/barn/apple-tv.device" => "type: apple-tv\nentity: media_player.barn_apple_tv"
    }

    # The Barn with this activity, and all its devices on.
    defp barn_with(steps) do
      activity = "start:\n" <> Enum.map_join(steps, "\n", &"  - #{&1}")

      [barn] =
        @tv_and_player |> Map.put("home/barn/activities/evening.activity", activity) |> plans()

      {barn, house_that_heard(for entity <- barn.entities, do: {entity, "on"})}
    end

    test "success: with no other step, nothing runs by it, while it is on its way and after that" do
      {barn, house} = barn_with(["tv: Off", "apple-tv: Off"])
      {:ok, actions, asked} = State.push(house, barn, "home/barn/evening")

      assert what_each_gets(actions) == [
               {"media_player.barn_tv", "media_player.turn_off"},
               {"remote.barn_apple_tv", "suspend"}
             ]

      off =
        asked
        |> report("media_player.barn_tv", "off")
        |> report("media_player.barn_apple_tv", "off")

      rooms = for state <- [asked, off], do: State.room(state, barn)
      assert for(room <- rooms, do: tiles(room)["evening"]) == [:changing, :on]
      assert for(room <- rooms, do: room.remote) == [nil, nil]
    end

    test "invariant: while it is on its way, a second push sends nothing more" do
      for steps <- [["tv: Off"], ["tv: Off", "apple-tv: Home"]] do
        {barn, house} = barn_with(steps)
        {:ok, [_turn_off | _others], asked} = State.push(house, barn, "home/barn/evening")
        assert State.push(asked, barn, "home/barn/evening") == {:ok, [], asked}
      end
    end

    test "success: a player that still wakes after it goes to sleep once more" do
      {barn, house} = barn_with(["apple-tv: Off"])
      asleep = report(house, "media_player.barn_apple_tv", "off")
      {:ok, [_wake | _tv], woken} = State.push(asleep, barn, "home/barn/watch-apple-tv")
      {:ok, [], off} = State.push(woken, barn, "home/barn/evening")
      awake = report(off, "media_player.barn_apple_tv", "idle")
      assert {[suspend], _state} = State.give_up(awake, "home/barn")
      assert what_each_gets([suspend]) == [{"remote.barn_apple_tv", "suspend"}]
    end

    test "invariant: the key Off of a player that still wakes turns the room off, and not such an activity" do
      {barn, house} = barn_with(["tv: Off"])
      asleep = report(house, "media_player.barn_apple_tv", "off")
      {:ok, [_wake | _tv], woken} = State.push(asleep, barn, "home/barn/watch-apple-tv")
      {:ok, _suspend, off} = State.key(woken, barn, "home/barn/apple-tv", :power_off)
      awake = report(off, "media_player.barn_apple_tv", "idle")
      assert {both, _state} = State.give_up(awake, "home/barn")

      assert what_each_gets(both) == [
               {"media_player.barn_tv", "media_player.turn_off"},
               {"remote.barn_apple_tv", "suspend"}
             ]
    end

    test "invariant: a second push on the off of a hub sends none to a television that no hub reaches" do
      [barn] =
        plans(%{
          "home/barn/tv.device" => "type: samsung-tv\nentity: media_player.barn_tv",
          "home/barn/activities/listen.activity" => "hub: remote.barn\nhub name: Listen"
        })

      {[], hub} = State.hear(%State{linked?: true}, "remote.barn", hub_report("Listen"))

      house =
        for entity <- ["remote.barn_tv", "media_player.barn_tv"], reduce: hub do
          house -> report(house, entity, "on")
        end

      {:ok, actions, asked} = State.push(house, barn, "home/barn/off")

      assert what_each_gets(actions) == [
               {"media_player.barn_tv", "media_player.turn_off"},
               {"remote.barn", "remote.turn_off"}
             ]

      assert State.push(asked, barn, "home/barn/off") == {:ok, [], asked}
    end
  end

  # The page has no such key then. But a press can have two keys, eg On and then an input, and the second one has to go out.
  describe "on for what is on already, and off for what is off" do
    @its_tv "home/the-snug/television"

    test "success: there is nothing to send" do
      for {on_and_off, of, key} <- [
            {[samsung_tv: "on", apple_tv: "playing"], @its_tv, :power_on},
            {[samsung_tv: "off", apple_tv: "playing"], @its_tv, :power_off}
          ],
          do: assert({of, key, pressed(heard(on_and_off), of, key)} == {of, key, []})
    end

    test "failure: a television that is off, and that nothing can turn on, refuses on" do
      off = hear(heard(apple_tv: "playing"), :samsung_tv, "off", @cannot_be_turned_on)
      assert pressed(off, @its_tv, :power_on) == :no_answer
    end

    test "failure: one that does not say whether it is on refuses both" do
      for says <- ["unavailable", "unknown"], key <- [:power_on, :power_off] do
        house = heard(samsung_tv: says, apple_tv: "playing")
        assert {says, key, pressed(house, @its_tv, key)} == {says, key, :no_answer}
      end
    end

    # Home Assistant says "off" of it then, and it can be on.
    test "failure: an Apple TV that Home Assistant is not connected to refuses off" do
      {[], alone} = connection(heard(apple_tv: "off"), "off")
      assert pressed(alone, "home/the-snug/apple-tv", :power_off) == :no_answer
    end

    test "success: one that a hub turns on and off gets the key each time, whatever it says" do
      barn = barn_with_tv("\nhub: remote.barn\nhub name: TV")

      for says <- ["on", "off", "unavailable"], key <- [:power_on, :power_off] do
        house = in_barn("Listen", says)
        {:ok, sent, _state} = State.key(house, barn, "home/barn/tv", key)
        assert {says, key, for(%{entity: of} <- sent, do: of)} == {says, key, ["remote.barn"]}
      end
    end

    # The chat then waits, and sends the key when the television has done it.
    test "failure: a start or an off that is on its way can still change it" do
      for {now, pushed, key} <- [
            {[samsung_tv: "off", apple_tv: "off"], "watch-apple-tv", :power_off},
            {[samsung_tv: "on", apple_tv: "playing"], "off", :power_on}
          ] do
        {:ok, _actions, house} = State.push(heard(now), snug(), "home/the-snug/" <> pushed)
        assert {pushed, pressed(house, @its_tv, key)} == {pushed, :no_answer}
      end
    end

    test "failure: so can one of a hub, also while it waits until the hub is free" do
      barn = barn_with_tv("")

      for {says, activity, starting, pushed, key} <- [
            {"off", "PowerOff", nil, "listen", :power_off},
            {"on", "Listen", nil, "off", :power_on},
            {"off", "Listen", "PowerOff", "listen", :power_off},
            {"on", "PowerOff", "Listen", "off", :power_on}
          ] do
        house = in_barn(activity, says, starting)
        {:ok, _actions, house} = State.push(house, barn, "home/barn/" <> pushed)

        refused = {pushed, starting, {:error, :no_answer}}
        assert {pushed, starting, State.key(house, barn, "home/barn/tv", key)} == refused
      end
    end

    test "failure: so can a step for it, in an activity of its room or of the whole house" do
      for {place, step, says, key} <- [
            {"home/barn", "tv: Off", "on", :power_on},
            {"home", "barn/tv: Off", "on", :power_on},
            {"home", "barn/tv: On", "off", :power_off}
          ] do
        plans =
          plans(%{
            "home/barn/tv.device" => "type: samsung-tv\nentity: media_player.barn_tv",
            "#{place}/activities/evening.activity" => "start:\n  - #{step}"
          })

        [barn, of] = for id <- ["home/barn", place], do: Enum.find(plans, &(&1.id == id))
        tv = %{state: says, attributes: @can_be_turned_on}
        house = house_that_heard([{"remote.barn_tv", "on"}, {"media_player.barn_tv", tv}])
        {:ok, [_the_step], pushed} = State.push(house, of, place <> "/evening")

        refused = {place, step, {:error, :no_answer}}
        assert {place, step, State.key(pushed, barn, "home/barn/tv", key)} == refused
      end
    end

    test "failure: so can a step beside a hub, when the hub is off already" do
      barn = barn_with_tv("", "\nstop:\n  - tv: Off")
      {:ok, _actions, pushed} = State.push(in_barn("Listen", "on"), barn, "home/barn/off")
      {_more, off} = State.hear(pushed, "remote.barn", hub_report("PowerOff"))
      assert State.key(off, barn, "home/barn/tv", :power_on) == {:error, :no_answer}
    end

    test "failure: so can its own last on or off, until it says that it did that" do
      for {says, first, then, key} <- [
            {"off", :power_on, "on", :power_off},
            {"on", :power_off, "off", :power_on}
          ] do
        house = hear(heard(apple_tv: "playing"), :samsung_tv, says, @can_be_turned_on)
        {:ok, [_it_goes_out], house} = State.key(house, snug(), @its_tv, first)
        {:ok, [_goes_out_too], house} = State.key(house, snug(), "home/the-snug/apple-tv", :up)
        still = hear(house, :samsung_tv, says)
        assert {key, pressed(still, @its_tv, key)} == {key, :no_answer}

        done = still |> hear(:samsung_tv, then) |> hear(:samsung_tv, says)
        assert {key, pressed(done, @its_tv, key)} == {key, []}
      end
    end

    # A television with its own command for on gets it each time. One that is on already does nothing for it, and says nothing.
    test "success: an on for one that is on already does not count when it goes off later" do
      keys = "\nkeys:\n  On: turn_on\n  Off: turn_off"
      files = %{"home/barn/tv.device" => "type: tv\nentity: media_player.a, remote.a" <> keys}
      [barn] = plans(files)
      house = house_that_heard([{"remote.a", "on"}, {"media_player.a", "on"}])
      {:ok, [%{entity: "remote.a"}], house} = State.key(house, barn, "home/barn/tv", :power_on)
      {[], off} = State.hear(house, "media_player.a", %{state: "off", attributes: %{}})
      assert {:ok, [], _state} = State.key(off, barn, "home/barn/tv", :power_off)
    end

    # A room with a hub, and with a television that can also have a way of its own.
    defp barn_with_tv(more, steps \\ "") do
      [barn] =
        plans(%{
          "home/barn/tv.device" => "type: samsung-tv\nentity: media_player.barn_tv" <> more,
          "home/barn/activities/listen.activity" => "hub: remote.barn\nhub name: Listen" <> steps
        })

      barn
    end

    defp in_barn(activity, television, starting \\ nil) do
      hub = hub_report(activity, starting)

      house_that_heard([
        {"remote.barn", hub},
        {"remote.barn_tv", television},
        {"media_player.barn_tv", television}
      ])
    end

    # What goes out for this key, or why nothing does.
    defp pressed(house, of, key) do
      case State.key(house, snug(), of, key) do
        {:ok, actions, _state} -> what_each_gets(actions)
        {:error, why} -> why
      end
    end
  end

  # No device of the room reports anything, because only a hub reaches them.
  describe "an activity with steps where nothing reports" do
    @console "type: player\nhub: remote.barn\nhub name: Console"

    setup do
      %{barn: behind_hub(@console, "remote: tv")}
    end

    test "success: a push is done as soon as it is out, and the next one goes out too", %{
      barn: barn
    } do
      {:ok, first, pushed} = State.push(barn_with_hub(), barn, "home/barn/news")
      {:ok, second, _again} = State.push(pushed, barn, "home/barn/news")
      assert [commands(first), commands(second)] == [["PowerOn"], ["PowerOn"]]
      assert State.waits(pushed) == %{}
      assert %{"news" => nil} = tiles(State.room(pushed, barn))
    end

    test "failure: it is refused while the hub is away", %{barn: barn} do
      away = report(barn_with_hub(), "remote.barn", "unavailable")
      assert State.push(away, barn, "home/barn/news") == {:error, :no_answer}
    end
  end

  describe "a key" do
    test "success: it goes straight to its own device, by the name that this one knows" do
      state = heard(samsung_tv: "on", roku: "idle")

      for {of, key, action} <- [
            {:activity, :back, {"remote.snug_roku", "back"}},
            {:activity, :volume_up, {"remote.snug_samsung_tv", "KEY_VOLUP"}},
            {"home/the-snug/television", :back, {"remote.snug_samsung_tv", "KEY_RETURN"}}
          ] do
        assert {:ok, [sent], ^state} = State.key(state, snug(), of, key)
        assert what_each_gets([sent]) == [action]
        # Without this, Home Assistant waits after each command.
        assert sent.data.delay_secs == 0
      end
    end

    test "invariant: the volume and the mute go to the television, on each page of the room" do
      state = heard(samsung_tv: "on", apple_tv: "idle")

      for of <- [:activity, "home/the-snug/television", "home/the-snug/apple-tv"],
          {key, command} <- [
            volume_up: "KEY_VOLUP",
            volume_down: "KEY_VOLDOWN",
            mute: "KEY_MUTE"
          ] do
        assert {:ok, [action], ^state} = State.key(state, snug(), of, key)
        assert {of, what_each_gets([action])} == {of, [{"remote.snug_samsung_tv", command}]}
      end
    end

    test "success: an Apple TV passes the volume on when its television is not in Home Assistant" do
      state = heard(apple_tv: "idle")

      for of <- [:activity, "home/the-snug/apple-tv"], key <- [:volume_up, :volume_down] do
        assert {:ok, [action], ^state} = State.key(state, snug(), of, key)

        assert {of, what_each_gets([action])} ==
                 {of, [{"remote.snug_apple_tv", Atom.to_string(key)}]}
      end
    end

    test "failure: there is no mute then, and nobody reports the level" do
      state = heard(apple_tv: "idle")
      assert %{volume: nil, devices: [%{volume: nil}]} = room(state)

      for of <- [:activity, "home/the-snug/apple-tv"],
          do: assert(State.key(state, snug(), of, :mute) == {:error, :no_such_key})
    end

    test "failure: one whose volume keys do nothing has none, on each page" do
      plan = snug([:apple_tv], apple_tv: "without: Volume")
      room = State.room(heard(apple_tv: "idle"), plan)

      for keys <- [room.remote.keys | Enum.flat_map(room.devices, &[&1.keys, &1.has])] do
        assert :home in keys
        assert Enum.filter(keys, &(&1 in Key.sound())) == []
      end
    end

    test "success: it has them all the same when its television is in Home Assistant" do
      plan = snug([:samsung_tv, :apple_tv], apple_tv: "without: Volume")
      state = heard(samsung_tv: "on", apple_tv: "idle")

      for of <- [:activity, "home/the-snug/apple-tv"] do
        assert {:ok, [action], ^state} = State.key(state, plan, of, :volume_up)
        assert {of, what_each_gets([action])} == {of, [{"remote.snug_samsung_tv", "KEY_VOLUP"}]}
      end
    end

    test "failure: a Roku alone has no volume to change" do
      state = heard(roku: "idle")

      for of <- [:activity, "home/the-snug/roku"],
          key <- [:volume_up, :volume_down, :mute],
          do: assert(State.key(state, snug(), of, key) == {:error, :no_such_key})
    end

    test "success: Play or pause takes turns on a television, and begins with Pause after an off" do
      on = heard(samsung_tv: "on")

      {:ok, [first], paused} = State.key(on, snug(), "home/the-snug/television", :play_pause)

      {:ok, [second], playing} =
        State.key(paused, snug(), "home/the-snug/television", :play_pause)

      {:ok, [third], _paused} =
        State.key(playing, snug(), "home/the-snug/television", :play_pause)

      assert what_each_gets([first, second, third]) |> Enum.map(&elem(&1, 1)) ==
               ~w(KEY_PAUSE KEY_PLAY KEY_PAUSE)

      again = paused |> hear(:samsung_tv, "off") |> hear(:samsung_tv, "on")
      {:ok, [action], _paused} = State.key(again, snug(), "home/the-snug/television", :play_pause)
      assert action.data.command == "KEY_PAUSE"
    end

    test "success: Play or pause is one key of an Apple TV and of a Roku" do
      state = heard(apple_tv: "playing", roku: "playing")

      for {of, command} <- [
            {"home/the-snug/apple-tv", "play_pause"},
            {"home/the-snug/roku", "play"}
          ] do
        assert {:ok, [action], after_it} = State.key(state, snug(), of, :play_pause)
        assert {:ok, [^action], _state} = State.key(after_it, snug(), of, :play_pause)
        assert action.data.command == command
      end
    end

    test "success: it works while the activity is on its way, because no hub holds it back" do
      {:ok, _actions, asked} =
        State.push(
          heard(samsung_tv: "off", apple_tv: "off"),
          snug(),
          "home/the-snug/watch-apple-tv"
        )

      assert {:ok, [%{data: %{command: "up"}}], _state} = State.key(asked, snug(), :up)
      assert State.key(asked, snug(), :volume_up) == {:error, :no_answer}
    end

    test "failure: a television that is off takes none, because Home Assistant loses it" do
      state = heard(samsung_tv: "off", apple_tv: "off")
      assert State.key(state, snug(), "home/the-snug/television", :home) == {:error, :no_answer}
    end

    test "success: only a television that is off and can be turned on has a key for that" do
      for {television, attributes, power} <- [
            {"off", @can_be_turned_on, [:power_on]},
            {"off", @cannot_be_turned_on, []},
            {"off", %{}, []},
            {"on", @can_be_turned_on, [:power_off]}
          ] do
        room = room(hear(heard([]), :samsung_tv, television, attributes))
        assert [%{keys: keys}] = room.devices
        assert Enum.filter(keys, &(&1 in [:power_on, :power_off])) == power
      end
    end

    test "success: the key for on of an Apple TV does what its tile does, at each moment" do
      asleep = heard(apple_tv: "off")
      {[], not_connected} = connection(asleep, "off")
      {:ok, _actions, asked} = State.push(asleep, snug(), "home/the-snug/watch-apple-tv")

      for {state, sent} <- [
            {asleep, [{"remote.snug_apple_tv", "wakeup"}]},
            {not_connected, [{"remote.snug_apple_tv", "remote.turn_on"}]},
            {asked, [{"remote.snug_apple_tv", "wakeup"}]},
            {heard(apple_tv: "idle"), [{"remote.snug_apple_tv", "wakeup"}]},
            {heard(samsung_tv: "on", apple_tv: "playing"), []}
          ] do
        assert {:ok, actions, _state} =
                 pushed = State.push(state, snug(), "home/the-snug/watch-apple-tv")

        assert what_each_gets(actions) == sent
        assert State.key(state, snug(), "home/the-snug/apple-tv", :power_on) == pushed
      end
    end

    test "failure: it is refused while the Apple TV is away" do
      away = heard(apple_tv: "unavailable", roku: "idle")
      assert State.key(away, snug(), "home/the-snug/apple-tv", :power_on) == {:error, :no_answer}
    end

    test "success: the key for off of an Apple TV sends it to sleep, also while it says that it sleeps" do
      for player <- ["idle", "off"] do
        {:ok, actions, _state} =
          State.key(heard(apple_tv: player), snug(), "home/the-snug/apple-tv", :power_off)

        assert what_each_gets(actions) == [{"remote.snug_apple_tv", "suspend"}]
      end
    end
  end

  describe "a typed text" do
    setup do
      {:ok, text} = TypedText.new("the news")
      %{text: text}
    end

    test "success: the remote says whether an app on the Apple TV has a text field open" do
      for {says, field} <- [
            {"on", :open},
            {"off", :closed},
            {"unknown", :closed},
            {"unavailable", :closed}
          ] do
        room = room(text_field(heard(apple_tv: "idle"), says))
        assert room.remote.text == %{device: "Apple TV", field: field}
      end
    end

    test "success: a Roku does not say it" do
      assert room(heard(roku: "idle")).remote.text == %{device: "Roku", field: :unknown}
    end

    test "success: each kind of device gets it in its own way", %{text: text} do
      apple_tv = text_field(heard(apple_tv: "idle"), "on")

      assert State.type(apple_tv, snug(), text) ==
               {:ok,
                %{
                  service: "apple_tv.set_keyboard_text",
                  entity: "remote.snug_apple_tv",
                  data: %{text: text}
                }, apple_tv}

      roku = heard(roku: "idle")
      letters = TypedText.behind(text, "Lit_")

      assert State.type(roku, snug(), text) ==
               {:ok,
                %{
                  service: "remote.send_command",
                  entity: "remote.snug_roku",
                  data: %{command: letters, delay_secs: 0}
                }, roku}
    end

    test "failure: an Apple TV takes none while no text field is open", %{text: text} do
      open = text_field(heard(apple_tv: "idle"), "on")

      for state <- [
            text_field(open, "off"),
            text_field(open, "unavailable"),
            miss(open, "binary_sensor.snug_apple_tv_keyboard_focus")
          ] do
        assert room(state).remote.text.field == :closed
        assert State.type(state, snug(), text) == {:error, :closed}
      end
    end

    test "failure: one with nothing in Home Assistant that says it takes none at all", %{
      text: text
    } do
      state = heard(apple_tv: "idle")
      assert room(state).remote.text == nil
      assert State.type(state, snug(), text) == {:error, :no_such_key}
    end

    test "failure: nothing goes out while nothing runs, or while the room does not answer", %{
      text: text
    } do
      open = text_field(heard(apple_tv: "idle"), "on")
      asleep = hear(open, :apple_tv, "off")
      assert State.type(asleep, snug(), text) == {:error, :nothing_runs}

      for state <- [hear(open, :apple_tv, "unavailable"), link(open, false)],
          do: assert(State.type(state, snug(), text) == {:error, :no_answer})
    end

    test "failure: nor to a Roku that is away while its room starts", %{text: text} do
      away = hear(heard(roku: "unavailable"), :samsung_tv, "off", @can_be_turned_on)
      {:ok, [_turn_on], starting} = State.push(away, snug(), "home/the-snug/watch-roku")
      assert %{state: :changing, text: %{field: :unknown}} = room(starting).remote
      assert State.type(starting, snug(), text) == {:error, :no_answer}
    end

    test "failure: nor while the room goes off, also when the Apple TV wakes after that", %{
      text: text
    } do
      {:ok, [_wake], asked} =
        State.push(heard(apple_tv: "off"), snug(), "home/the-snug/watch-apple-tv")

      {:ok, [], off} = State.push(asked, snug(), "home/the-snug/off")

      for state <- [off, hear(off, :apple_tv, "idle")],
          do: assert(State.type(text_field(state, "on"), snug(), text) == {:error, :nothing_runs})
    end
  end

  defp room(state), do: State.room(state, snug())

  # The keys of what runs, if anything does.
  defp keys_of(nil), do: []
  defp keys_of(remote), do: remote.keys

  defp chromecast_and_tv(tv) do
    []
    |> heard()
    |> hear(:chromecast, "off", @can_be_turned_on)
    |> hear(:samsung_tv, tv, @cannot_be_turned_on)
  end

  defp watch_chromecast(room) do
    tile = Enum.find(room.tiles, &(&1.id == "home/the-snug/watch-chromecast"))
    Map.take(tile, [:state, :answering?])
  end

  # What the Apple TV says of its text field, by the sensor that it has for that in Home Assistant.
  defp text_field(house, says) do
    report = %{state: says, attributes: %{}}
    {[], house} = State.hear(house, "binary_sensor.snug_apple_tv_keyboard_focus", report)
    house
  end

  # The files of the Snug have every kind of device. Home Assistant has these.
  defp heard(devices) do
    Enum.reduce(devices, %State{linked?: true}, fn {kind, state}, house ->
      hear(house, kind, state)
    end)
  end

  # Most reports set nothing off.
  defp hear(house, kind, state, attributes \\ %{}) do
    {[], house} = tell(house, kind, state, attributes)
    house
  end

  defp tell(house, kind, state, attributes \\ %{}) do
    {actions, house} =
      kind
      |> snug_reports(state, attributes)
      |> Enum.flat_map_reduce(house, fn {entity, report}, house ->
        State.hear(house, entity, report)
      end)

    {actions, house}
  end

  # Nobody answers a push in the Snug, until its tile says so. Gives what goes out in that time.
  defp in_vain(house) do
    states = until_it_fails(house)
    Enum.flat_map_reduce(states, house, fn state, _last -> State.give_up(state, snug().id) end)
  end

  # What the app knows while a push in the Snug is on its way: now, and after each wait that brings nothing.
  defp until_it_fails(house) do
    if is_map_key(State.waits(house), snug().id) do
      {_actions, later} = State.give_up(house, snug().id)
      [house | until_it_fails(later)]
    else
      []
    end
  end

  # A push on Off while the Apple TV wakes. The television shows something else at that moment.
  defp television_on do
    on = heard(samsung_tv: "on", apple_tv: "off")
    {:ok, [_wake], asked} = State.push(on, snug(), "home/the-snug/watch-apple-tv")
    {:ok, turn_off, off} = State.push(asked, snug(), "home/the-snug/off")
    %{turn_off: turn_off, off: off}
  end

  # The remote of an Apple TV is on while Home Assistant is connected to it.
  defp connection(house, on_or_off),
    do: State.hear(house, "remote.snug_apple_tv", %{state: on_or_off, attributes: %{}})

  defp link(house, linked?) do
    {[], house} = State.link(house, linked?)
    house
  end

  # A room with this one device, behind a hub, and one activity with it.
  defp behind_hub(device, activity \\ "remote: tv") do
    [barn] =
      plans(%{
        "home/barn/tv.device" => device,
        "home/barn/activities/news.activity" => activity
      })

    barn
  end

  defp barn_with_hub, do: report(%State{linked?: true}, "remote.barn", "off")

  defp report(house, entity, says) do
    {[], house} = State.hear(house, entity, %{state: says, attributes: %{}})
    house
  end

  defp commands(actions), do: for(%{data: %{command: command}} <- actions, do: command)
end
