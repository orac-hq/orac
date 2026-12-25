defmodule Orac.House.PlayKeysTest do
  @moduledoc """
  Play, Pause, Stop and Skip for a player with no remote in Home Assistant. Each report here is one that Home Assistant
  2026.12.3 gives for such a player.
  """

  use Orac.HouseCase, async: true

  import Bitwise

  alias Orac.House.{Appliance, Key, Room, State}

  @player "media_player.attic_player"

  # What an action of Home Assistant needs in `supported_features`. Play or pause needs both.
  @needs %{
    "media_player.media_play" => 16_384,
    "media_player.media_pause" => 1,
    "media_player.media_play_pause" => 16_384 + 1,
    "media_player.media_stop" => 4_096,
    "media_player.media_previous_track" => 16,
    "media_player.media_next_track" => 32
  }

  @all 16_384 + 4_096 + 32 + 16 + 1
  @play_media 512
  @select_source 2_048
  @on_and_off 128 + 256

  # Google Cast, with nothing on it, with one video, and with a list.
  @nothing_on @play_media + @on_and_off
  @one_video @nothing_on + 16_384 + 4_096 + 1
  @list @one_video + 16 + 32

  describe "a Chromecast" do
    test "success: while it plays a list, each key goes out as an action of the player" do
      for {key, service} <- [
            play: "media_play",
            pause: "media_pause",
            play_pause: "media_play_pause",
            stop: "media_stop",
            skip_back: "media_previous_track",
            skip_forward: "media_next_track"
          ] do
        assert {:ok, [action], _state} =
                 "player" |> attic() |> says("playing", @list) |> press(key)

        assert action == %{service: "media_player.#{service}", entity: @player, data: %{}}
      end
    end

    test "failure: with nothing on it, its keys are dim, nothing goes out, and they come back by themselves" do
      silent = "player" |> attic() |> says("off", @nothing_on)
      assert playing_keys(silent) == {all(), []}
      for key <- all(), do: assert({:error, :no_such_key} = press(silent, key))

      assert playing_keys(says(silent, "playing", @list)) == {all(), all()}
    end

    test "success: with one video on it, only the two for Skip are dim" do
      video = "player" |> attic() |> says("off", @nothing_on) |> says("playing", @one_video)
      assert playing_keys(video) == {all(), all() -- [:skip_back, :skip_forward]}
    end

    test "success: its panel has the volume first, and then these keys in one row" do
      silent = "player" |> attic() |> says("off", @nothing_on, %{"volume_level" => 0.3})

      assert List.last(device(silent).panel.rows) == [
               {:block, :volume},
               {:key, :skip_back, "Skip back"},
               {:key, :play_pause, "Play or pause"},
               {:key, :skip_forward, "Skip forward"},
               {:key, :stop, "Stop"}
             ]
    end
  end

  describe "a player that takes only some of them" do
    # DLNA names only the one that fits the moment.
    test "success: the one key for both sends the one that the player takes" do
      for {state, takes, service} <- [
            {"playing", 1, "media_player.media_pause"},
            {"buffering", 1, "media_player.media_pause"},
            {"paused", 16_384, "media_player.media_play"},
            {"idle", 16_384, "media_player.media_play"}
          ] do
        attic = "player" |> attic() |> says(state, takes)
        assert {:ok, [%{service: ^service}], _state} = press(attic, :play_pause)
      end

      for {state, takes} <- [{"paused", 1}, {"playing", 16_384}],
          attic = "player" |> attic() |> says(state, takes),
          do: assert({:error, :no_such_key} = press(attic, :play_pause))
    end

    # A receiver of Onkyo has this report at any time.
    test "failure: one with sources that never takes a key does not show it" do
      never = "speaker" |> attic() |> says("on", @play_media + @select_source + @on_and_off)
      assert playing_keys(never) == {[], []}
      assert device(never).panel.rows == [[{:block, :volume}]]
    end

    # A speaker with HEOS that plays the radio has no Pause and no Skip. In a list, it has them.
    test "success: a key comes when the player says it for the first time, and it stays there" do
      quiet = @play_media + @select_source
      idle = "speaker" |> attic() |> says("idle", quiet)
      assert playing_keys(idle) == {[], []}

      radio = says(idle, "playing", quiet + 16_384 + 4_096)
      assert playing_keys(radio) == {[:play, :play_pause, :stop], [:play, :stop]}

      list = says(radio, "playing", quiet + @all)
      assert playing_keys(list) == {all(), all()}
      assert playing_keys(says(list, "idle", quiet)) == {all(), []}

      away = says(list, "unavailable", 0)
      assert playing_keys(away) == {all(), []}
      assert playing_keys(says(away, "playing", quiet + 4_096)) == {all(), [:stop]}
    end

    test "failure: one that says nothing of itself has none of them" do
      silent = "player" |> attic() |> hears(@player, "playing")
      assert playing_keys(silent) == {[], []}
    end
  end

  # A player of Music Assistant takes a Play while it is off, and it goes on then.
  test "success: only a Play goes to a player that is off, if it says that it takes one" do
    off = "speaker" |> attic() |> says("off", @all)
    assert playing_keys(off) == {all(), [:play, :play_pause]}

    for key <- [:play, :play_pause],
        do: assert({:ok, [%{service: "media_player.media_play"}], _state} = press(off, key))
  end

  test "failure: a TV that is off takes none of them" do
    off = "tv" |> attic() |> says("off", @all)
    assert playing_keys(off) == {all(), []}
    assert playing_keys(says(off, "on", @all)) == {all(), all()}
  end

  describe "a speaker with the sound of a TV" do
    # A Sonos says that it takes them, and Home Assistant drops the error of a Pause then.
    test "failure: nobody can pause that sound there, and its keys come back with its own music" do
      sound = &%{"device_class" => "speaker", "source" => &1}
      tv = "speaker" |> attic() |> says("playing", @all, sound.("TV"))
      assert playing_keys(tv) == {all(), []}
      assert device(tv).plays == nil

      music = says(tv, "playing", @all, sound.("Spotify Connect"))
      assert playing_keys(music) == {all(), all()}
      assert device(music).plays == :playing
    end

    # A TV of Vizio can have an input with this name, and a Skip changes its channel.
    test "success: a TV with an input of this name keeps its keys" do
      tuner = %{"device_class" => "tv", "source" => "TV"}
      tv = "tv" |> attic() |> says("on", 16 + 32, tuner)
      assert playing_keys(tv) == {[:skip_back, :skip_forward], [:skip_back, :skip_forward]}
    end
  end

  test "invariant: a key works only while the player says so, and it sends only what the player takes" do
    for type <- ["player", "speaker", "tv"],
        knows_all = type |> attic() |> says("playing", @all),
        state <- ~w(on off idle playing paused buffering standby unavailable),
        numbers <- some_of([1, 16, 32, 4_096, 16_384]),
        attic = says(knows_all, state, numbers) do
      sends = for key <- all(), {:ok, [one], _state} <- [press(attic, key)], do: {key, one}

      assert {all(), Keyword.keys(sends)} == playing_keys(attic)
      assert for({_key, %{entity: @player}} = one <- sends, do: one) == sends

      assert for(
               {_key, one} <- sends,
               (numbers &&& @needs[one.service]) != @needs[one.service],
               do: one
             ) == []
    end
  end

  describe "what plays" do
    test "success: a device says whether a key here can pause it, or go on with it" do
      for {state, takes, plays} <- [
            {"playing", @all, :playing},
            {"buffering", @all, :playing},
            {"playing", 4_096, :playing},
            {"paused", @all, :paused},
            {"idle", @all, nil},
            {"off", @all, nil},
            {"unavailable", @all, nil},
            {"playing", 16_384, nil},
            {"paused", 1, nil}
          ] do
        attic = "player" |> attic() |> says(state, takes)
        assert {state, takes, device(attic).plays} == {state, takes, plays}
      end
    end

    test "success: a player with a remote of its own says it too" do
      for {state, plays} <- [{"playing", :playing}, {"paused", :paused}, {"idle", nil}] do
        reports = snug_reports(:apple_tv, state)

        house =
          for {entity, report} <- reports,
              reduce: %State{linked?: true},
              do: (house -> hear(house, entity, report))

        assert [%{plays: ^plays}] = State.room(house, snug([:apple_tv])).devices
      end
    end
  end

  describe "a room" do
    @tv "media_player.attic_tv"

    # An old Samsung TV says nothing while it is off.
    test "success: a speaker has its keys while nothing else in its room answers" do
      tv = %{"tv.device" => "type: old-samsung-tv\nentity: #{@tv}\n"}
      silent = "speaker" |> attic(tv) |> says("playing", @all) |> hears(@tv, "unavailable")

      assert %Room{answering?: false, devices: [tv, %{state: nil, keys: keys}]} = room(silent)
      assert {tv.state, tv.keys} == {:no_answer, []}
      assert all() -- keys == []
      assert {:ok, [%{entity: @player}], _state} = press(silent, :pause)
      assert {:error, :no_answer} = press(silent, "home/attic/tv", :volume_up)
    end

    test "failure: nothing goes out while the link is down" do
      {house, plan} = "speaker" |> attic() |> says("playing", @all)
      down = {%{house | linked?: false}, plan}
      assert %{state: :no_answer, keys: [], plays: nil} = device(down)
      assert {:error, :no_answer} = press(down, :pause)
    end

    test "success: in an activity, these keys go to the player of that activity" do
      runs =
        "player"
        |> attic(%{"tv.device" => "type: samsung-tv\nentity: #{@tv}\n"})
        |> says("playing", @list)
        |> hears(@tv, "on")
        |> hears("remote.attic_tv", "on")

      assert %Room{remote: %{name: "Watch Thing", state: :on} = remote} = room(runs)
      assert all() -- remote.keys == []
      assert [[{:block, :volume}, {:key, :skip_back, "Skip back"} | _]] = remote.panel.rows

      for key <- all(),
          do: assert({:ok, [%{entity: @player}], _state} = press(runs, :what_runs, key))
    end

    test "success: an activity of a person's own can have a speaker as its remote" do
      runs =
        "speaker"
        |> attic(%{
          "tv.device" => "type: tv\nentity: #{@tv}\nsound: thing\n",
          "activities/music.activity" => "remote: thing\nstart:\n  - tv: On\n"
        })
        |> says("playing", @all)
        |> hears(@tv, "on")

      assert %Room{remote: %{name: "Music", state: :on, keys: keys}} = room(runs)
      assert all() -- keys == []
      assert {:ok, [%{entity: @player}], _state} = press(runs, :what_runs, :skip_forward)
    end

    # Nobody needs a Pause where nothing plays.
    test "success: a step waits until the player takes a Play, and it never waits for a Pause" do
      for {word, services} <- [{"Play", ["media_player.media_play"]}, {"Pause", []}] do
        {house, plan} =
          "player"
          |> attic(%{
            "tv.device" => "type: tv\nentity: #{@tv}\n",
            "activities/music.activity" => "start:\n  - tv: On\n  - thing: #{word}\n"
          })
          |> says("off", @nothing_on)
          |> hears(@tv, "off", %{"supported_features" => @on_and_off})

        assert {:ok, [%{service: "media_player.turn_on", entity: @tv}], asked} =
                 State.push(house, plan, "home/attic/music")

        plays = %{state: "playing", attributes: %{"supported_features" => @list}}
        {actions, _state} = State.hear(asked, @player, plays)
        assert for(action <- actions, do: action.service) == services
      end
    end
  end

  # Whoever has a command for one of these keys keeps it. A type of Orac with commands of its own gets no other key.
  describe "the types of Orac" do
    defp types do
      for path <- Path.wildcard(Application.app_dir(:orac, "priv/types/*.device")),
          type = Path.basename(path, ".device"),
          text = File.read!(path),
          text =~ ~r/^keys:$/m and type != "harmony",
          do: {type, commands(text)}
    end

    # The commands for these keys in the file of a type, by the key.
    defp commands(text) do
      for key <- Key.playing(),
          [_line, command] <- [Regex.run(~r/^  #{Key.label(key)}: (.+)$/m, text)],
          into: %{},
          do: {key, command}
    end

    defp uses(lines) do
      [%{things: [thing]}] = plans(%{"home/attic/thing.device" => lines})
      Appliance.uses(thing)
    end

    # The keys that go out as one of the six actions of a player, whatever they are.
    defp player_keys(lines) do
      keys = for {key, use} <- uses(lines), inspect(use) =~ "media_player.media_", do: key
      Enum.sort(keys)
    end

    test "invariant: a type with a command for one of these keys keeps it" do
      assert {"apple-tv", %{play: "play", pause: "pause"}} = List.keyfind(types(), "apple-tv", 0)

      for {type, commands} <- types(), {key, command} <- commands do
        use = inspect(uses("type: #{type}\nentity: #{@player}\n")[key])
        assert {type, key, use =~ inspect(command)} == {type, key, true}
        refute use =~ "media_player.media_"
      end
    end

    # Home Assistant has no remote for an LG TV. So its player takes the others.
    test "invariant: a type with commands of its own gets no other key from the player, except an LG TV" do
      with_player =
        for {type, _commands} <- types(),
            player_keys("type: #{type}\nentity: #{@player}\n") != [],
            do: type

      assert with_player == ["lg-tv"]
      lg = "type: lg-tv\nentity: #{@player}\n"
      assert player_keys(lg) == [:skip_back, :skip_forward, :stop]
      assert uses(lg).play_pause == :play_or_pause
    end

    test "invariant: a device behind a hub keeps the keys of the hub, also when it has a player of its own" do
      hub = "hub: remote.attic\nhub name: Thing\n"

      for type <- ["tv", "player" | Enum.map(types(), &elem(&1, 0))],
          text = "type: #{type}\n" <> hub,
          alone = Map.take(uses(text), Key.playing()),
          both = Map.take(uses(text <> "entity: #{@player}\n"), Key.playing()) do
        assert Enum.all?(alone, fn {_key, use} ->
                 use == :play_or_pause or use.entity == "remote.attic"
               end)

        assert {type, Map.keys(both)} == {type, Map.keys(alone)}
        assert {type, player_keys(text <> "entity: #{@player}\n")} == {type, []}
      end
    end

    test "success: a speaker behind a hub has a player of its own for them, and the hub has none for it" do
      hub = "type: speaker\nhub: remote.attic\nhub name: Thing\n"
      assert Map.take(uses(hub), Key.playing()) == %{}
      assert player_keys(hub <> "entity: #{@player}\n") == Enum.sort(all())
    end
  end

  # ---- The room of these tests, with what the house knows of it

  # A room with one player of this type, and more files.
  defp attic(type, more \\ %{}) do
    player = %{"thing.device" => "type: #{type}\nentity: #{@player}\n"}

    [plan] =
      for({file, text} <- Map.merge(player, more), into: %{}, do: {"home/attic/#{file}", text})
      |> plans()

    {%State{linked?: true}, plan}
  end

  # The player says this of itself, and which keys it takes.
  defp says(attic, state, takes, more \\ %{}),
    do: hears(attic, @player, state, Map.put(more, "supported_features", takes))

  defp hears({house, plan}, entity, state, attributes \\ %{}),
    do: {hear(house, entity, %{state: state, attributes: attributes}), plan}

  defp hear(house, entity, report), do: elem(State.hear(house, entity, report), 1)

  defp room({house, plan}), do: State.room(house, plan)
  defp device(attic), do: Enum.find(room(attic).devices, &(&1.id == "home/attic/thing"))

  defp press(attic, of \\ "home/attic/thing", key)
  defp press({house, plan}, :what_runs, key), do: State.key(house, plan, key)
  defp press({house, plan}, of, key), do: State.key(house, plan, of, key)

  # Of these keys: those that are there, and those that work.
  defp playing_keys(attic) do
    %{has: has, keys: keys} = device(attic)
    {Enum.filter(has, &(&1 in all())), Enum.filter(keys, &(&1 in all()))}
  end

  # All of these keys, in the order of a device.
  defp all, do: Enum.filter(Key.all(), &(&1 in Key.playing()))

  # Every sum of some of these numbers, also 0.
  defp some_of([]), do: [0]
  defp some_of([number | others]), do: Enum.flat_map(some_of(others), &[&1, &1 + number])
end
