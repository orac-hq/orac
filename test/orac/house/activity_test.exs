defmodule Orac.House.ActivityTest do
  @moduledoc """
  An activity that turns more on and off than what plays in its room: lights, plugs, groups and whole rooms. One for the whole
  house has only that.
  """

  use Orac.HouseCase, async: true

  alias Orac.House.State

  @loft "home/the-loft"
  @attic "home/the-attic"
  @watch "home/the-loft/watch-apple-tv"
  @film_night "home/the-loft/film-night"
  @good_night "home/good-night"

  # The loft has a television with its player, the attic has a hub, and the shed has only a lamp.
  @files %{
    "home/The Loft/tv.device" => "type: samsung-tv\nentity: media_player.loft_tv",
    "home/The Loft/apple-tv.device" => "type: apple-tv\nentity: media_player.loft_apple_tv",
    "home/The Loft/lamp.device" => "type: light\nentity: light.loft",
    "home/The Attic/tv.device" => "type: tv\nhub: remote.attic\nhub name: TV",
    "home/The Attic/lamp.device" => "type: light\nentity: light.attic",
    "home/The Attic/activities/films.activity" =>
      "hub: remote.attic\nhub name: Films\nremote: tv\nstart:\n  - lamp: Off",
    "home/The Shed/lamp.device" => "type: light\nentity: light.shed",
    "home/anywhere/pump.device" => "type: switch\nentity: switch.pump",
    "home/anywhere/freezer.device" => "type: switch\nentity: switch.freezer\nask: Off",
    "home/anywhere/outside.device" => "type: group\ndevices: pump, freezer, the-shed/lamp"
  }

  @plays "remote: apple-tv\nstart:\n  - tv: On\n  - apple-tv: On\n"
  @ends "stop:\n  - apple-tv: Off\n  - tv: Off\n"
  @darker @plays <> "  - lamp: Off\n" <> @ends <> "  - lamp: On\n"

  # Home Assistant can turn this television on and off.
  @tv_off %{state: "off", attributes: %{"supported_features" => 128 + 256}}

  # What each of these says while everything is off, but the freezer.
  @off %{
    "remote.loft_tv" => "off",
    "media_player.loft_tv" => @tv_off,
    "remote.loft_apple_tv" => "on",
    "media_player.loft_apple_tv" => "off",
    "light.loft" => "off",
    "light.attic" => "off",
    "light.shed" => "off",
    "switch.pump" => "off",
    "switch.freezer" => "on"
  }

  @lamps_on %{"light.loft" => "on", "light.attic" => "on", "light.shed" => "on"}

  # The apple TV shows something on the television of the loft.
  @loft_on %{
    "remote.loft_tv" => "on",
    "media_player.loft_tv" => "on",
    "media_player.loft_apple_tv" => "playing"
  }

  defp film_night(text \\ @darker), do: %{"home/The Loft/activities/film-night.activity" => text}

  defp good_night(steps) do
    text = "start:\n" <> Enum.map_join(steps, "\n", &"  - #{&1}")
    %{"home/activities/good-night.activity" => text}
  end

  # The television of this room asks before its Off.
  defp asks(@loft), do: asks_first("home/The Loft/tv.device")
  defp asks(@attic), do: asks_first("home/The Attic/tv.device")
  defp asks_first(file), do: %{file => @files[file] <> "\nask: Off"}

  # The plan of the house or of a room, with these files beside the others.
  defp plan(files, id), do: @files |> Map.merge(files) |> plans() |> Enum.find(&(&1.id == id))

  # `hub` is what the hub of the attic says.
  defp heard(says \\ %{}, hub \\ hub_report("PowerOff")),
    do: @off |> Map.merge(says) |> Map.put("remote.attic", hub) |> house_that_heard()

  defp hear(state, says) do
    for {entity, says} <- says, reduce: state do
      state -> hear(state, entity, says)
    end
  end

  defp hear(state, entity, says) do
    report = if is_map(says), do: says, else: %{state: says, attributes: %{}}
    {_actions, state} = State.hear(state, entity, report)
    state
  end

  defp push(state, plan, id) do
    {:ok, actions, state} = State.push(state, plan, id)
    {what_each_gets(actions), state}
  end

  defp tile(state, plan, id), do: state |> State.room(plan) |> tile(id)
  defp tile(%{tiles: tiles}, id), do: Enum.find(tiles, &(&1.id == id))

  describe "a light, a plug or a group" do
    test "success: it goes on or off with the push, and the other steps work as before" do
      state = heard(@lamps_on)
      {without, _state} = push(state, plan(film_night(@plays <> @ends), @loft), @film_night)
      {actions, _state} = push(state, plan(film_night(), @loft), @film_night)
      assert [{"media_player.loft_tv", _on}, {"remote.loft_apple_tv", "wakeup"}] = without
      assert actions == without ++ [{"light.loft", "light.turn_off"}]
    end

    test "success: what is as the step wants it gets nothing" do
      state = heard()
      {without, _state} = push(state, plan(film_night(@plays <> @ends), @loft), @film_night)
      assert {^without, _state} = push(state, plan(film_night(), @loft), @film_night)
    end

    test "success: the Off of the room does the steps for the end, also those" do
      loft = plan(film_night(), @loft)
      {_actions, state} = push(heard(), loft, @film_night)
      {actions, _state} = state |> hear(@loft_on) |> push(loft, @loft <> "/off")

      assert actions == [
               {"remote.loft_apple_tv", "suspend"},
               {"media_player.loft_tv", "media_player.turn_off"},
               {"light.loft", "light.turn_on"}
             ]
    end

    test "success: beside a hub, it goes out with the activity of the hub" do
      attic = plan(%{}, @attic)
      {actions, state} = push(heard(@lamps_on), attic, @attic <> "/films")
      assert [{"remote.attic", "remote.turn_on"}, {"light.attic", "light.turn_off"}] = actions
      assert %{state: :changing} = tile(state, attic, @attic <> "/films")
    end

    test "success: the steps can be for any room, and the last one for a lamp counts" do
      steps = ["the-shed/lamp: On", "pump: On", "the-loft/lamp: Off", "outside: Off", "pump: On"]
      home = plan(good_night(steps), "home")

      assert {[
                {"light.loft", "light.turn_off"},
                {"light.shed", "light.turn_off"},
                {"switch.pump", "switch.turn_on"}
              ], _state} = push(heard(@lamps_on), home, @good_night)
    end

    # A fan heater gets hot, so only its own push turns it on.
    test "success: a group with what asks only before its On turns that off, and never on" do
      warm = fn step ->
        %{
          "home/anywhere/heater.device" => "type: heater\nentity: switch.heater\nask: On",
          "home/anywhere/warm.device" => "type: group\ndevices: heater, the-shed/lamp"
        }
        |> Map.merge(good_night([step]))
        |> plan("home")
      end

      {on, off} = {warm.("warm: On"), warm.("warm: Off")}
      hot = heard(%{"switch.heater" => "on"})
      assert %{state: :off, asks?: false} = tile(hot, on, @good_night)
      assert {[{"light.shed", "light.turn_on"}], state} = push(hot, on, @good_night)
      assert %{state: :changing} = tile(state, on, @good_night)
      assert %{state: :on} = state |> hear(%{"light.shed" => "on"}) |> tile(on, @good_night)

      assert %{state: :off, asks?: false} = tile(hot, off, @good_night)
      assert {[{"switch.heater", "switch.turn_off"}], state} = push(hot, off, @good_night)
      assert %{state: :on} = state |> hear(%{"switch.heater" => "off"}) |> tile(off, @good_night)
    end

    test "invariant: a group leaves alone what asks before its Off, and so nobody is asked" do
      home = plan(good_night(["outside: Off"]), "home")
      state = heard(%{"light.shed" => "on", "switch.pump" => "on"})
      assert %{asks?: false, claude_asks?: false, goes_off: []} = tile(state, home, @good_night)
      {actions, _state} = push(state, home, @good_night)

      assert Enum.sort(actions) == [
               {"light.shed", "light.turn_off"},
               {"switch.pump", "switch.turn_off"}
             ]
    end

    # A person who only wants the player on did not ask for the dark.
    test "invariant: the key On of the player turns no lamp off" do
      loft = plan(film_night(), @loft)
      state = heard(@lamps_on)
      {:ok, actions, _state} = State.key(state, loft, @loft <> "/apple-tv", :power_on)
      assert {"remote.loft_apple_tv", "wakeup"} in what_each_gets(actions)
      refute {"light.loft", "light.turn_off"} in what_each_gets(actions)
    end
  end

  describe "a room that goes off" do
    # The hub can be busy, and an activity of it can need a key before its Off. All that is the same.
    test "invariant: a step for it does exactly what its own tile Off does, at each moment" do
      before = %{
        "home/The Attic/activities/films.activity" =>
          "hub: remote.attic\nhub name: Films\nremote: tv\nbefore off: Home"
      }

      files = Map.merge(film_night(), before)

      for {name, room} <- [{"The Loft", @loft}, {"The Attic", @attic}],
          hub <- [
            hub_report("PowerOff"),
            hub_report("Films", "Films"),
            hub_report("Films"),
            hub_report("PowerOff", "PowerOff")
          ],
          says <- [%{}, @loft_on, Map.put(@loft_on, "media_player.loft_tv", "off")] do
        home = plan(Map.merge(files, good_night(["#{name}: Off"])), "home")
        there = plan(files, room)
        state = heard(says, hub)
        assert {:ok, _actions, _state} = its_own = State.push(state, there, room <> "/off")
        assert {room, State.push(state, home, @good_night)} == {room, its_own}
      end
    end

    test "success: several rooms go off with one push, and their lamps stay" do
      home = plan(good_night(["The Attic: Off", "the-shed/lamp: Off", "The Loft: Off"]), "home")
      state = @lamps_on |> Map.merge(@loft_on) |> heard(hub_report("Films"))
      {actions, state} = push(state, home, @good_night)

      # The rooms come first, because the end of what runs there can turn a lamp on.
      assert actions == [
               {"remote.attic", "remote.turn_off"},
               {"media_player.loft_tv", "media_player.turn_off"},
               {"remote.loft_apple_tv", "suspend"},
               {"light.shed", "light.turn_off"}
             ]

      assert %{state: :changing} = tile(state, home, @good_night)
    end

    # A second Off can turn it on again.
    test "invariant: a television gets its Off once, also when a step names it beside its room" do
      home = plan(good_night(["the-loft/tv: Off", "The Loft: Off"]), "home")
      {actions, _state} = push(heard(@loft_on), home, @good_night)

      assert Enum.sort(actions) == [
               {"media_player.loft_tv", "media_player.turn_off"},
               {"remote.loft_apple_tv", "suspend"}
             ]
    end

    test "success: a lamp that comes on at the end of what runs there stays off with its own step" do
      files = Map.merge(film_night(), good_night(["the-loft/lamp: Off", "The Loft: Off"]))
      {_actions, state} = push(heard(@lamps_on), plan(files, @loft), @film_night)
      state = hear(state, Map.put(@loft_on, "light.loft", "off"))
      assert %{name: "Film Night"} = State.room(state, plan(files, @loft)).remote

      {actions, _state} = push(state, plan(files, "home"), @good_night)
      assert {"media_player.loft_tv", "media_player.turn_off"} in actions
      refute {"light.loft", "light.turn_on"} in actions
    end
  end

  describe "whether it is on" do
    test "invariant: where something plays, a lamp says nothing about that" do
      loft = plan(film_night(), @loft)
      {_actions, state} = push(heard(), loft, @film_night)
      state = hear(state, @loft_on)

      for lamp <- ["off", "on", "unavailable"] do
        room = state |> hear("light.loft", lamp) |> State.room(loft)
        assert %{state: :on, answering?: true} = tile(room, @film_night)
        assert %{id: @film_night, state: :on} = room.remote
        assert %{state: :off} = tile(room, @loft <> "/off")
      end
    end

    test "success: with only lamps and rooms, it is on while each of them is as it wants it" do
      home = plan(good_night(["The Loft: Off", "The Attic: Off", "outside: Off"]), "home")
      off = heard()
      assert %{state: :on, turns_off?: true} = tile(off, home, @good_night)

      for says <- [
            @loft_on,
            %{"remote.attic" => hub_report("Films")},
            %{"switch.pump" => "on"},
            %{"light.shed" => "on"}
          ],
          do: assert({says, tile(hear(off, says), home, @good_night).state} == {says, :off})

      # Nobody wants these off.
      for entity <- ["light.loft", "light.attic"],
          do: assert(tile(hear(off, entity, "on"), home, @good_night).state == :on)
    end

    test "success: on its way, it is changing until the last one has said it" do
      home = plan(good_night(["The Loft: Off", "the-shed/lamp: Off"]), "home")

      {_actions, state} =
        @loft_on |> Map.put("light.shed", "on") |> heard() |> push(home, @good_night)

      assert tile(state, home, @good_night).state == :changing
      state = hear(state, "light.shed", "off")
      assert tile(state, home, @good_night).state == :changing

      state =
        hear(state, %{"media_player.loft_tv" => "off", "media_player.loft_apple_tv" => "off"})

      assert tile(state, home, @good_night).state == :on
    end

    test "success: one that turns lamps on has no remote, and is on with them" do
      loft = plan(film_night("start:\n  - lamp: On\n  - the-shed/lamp: On\n"), @loft)
      {actions, state} = push(heard(), loft, @film_night)
      assert actions == [{"light.loft", "light.turn_on"}, {"light.shed", "light.turn_on"}]
      state = hear(state, %{"light.loft" => "on", "light.shed" => "on"})
      room = State.room(state, loft)
      assert %{state: :on, turns_off?: false} = tile(room, @film_night)
      assert room.remote == nil
      assert %{keys: []} = Enum.find(State.remotes(state, loft), &(&1.id == @film_night))
    end
  end

  describe "something that does not answer" do
    test "success: the rest goes on, and the tile is not on after that" do
      home = plan(good_night(["The Loft: Off", "the-shed/lamp: Off", "pump: Off"]), "home")
      gone = %{"light.shed" => "unavailable", "switch.pump" => "on"}
      {actions, state} = @loft_on |> Map.merge(gone) |> heard() |> push(home, @good_night)

      assert actions == [
               {"media_player.loft_tv", "media_player.turn_off"},
               {"remote.loft_apple_tv", "suspend"},
               {"switch.pump", "switch.turn_off"}
             ]

      done = Map.take(@off, ["switch.pump", "media_player.loft_tv", "media_player.loft_apple_tv"])
      state = hear(state, done)
      assert %{state: :off, answering?: true, silent: ["Lamp"]} = tile(state, home, @good_night)
      state = hear(state, "light.shed", "off")
      assert %{state: :on, silent: []} = tile(state, home, @good_night)
    end

    test "success: a room that is away stops no other one" do
      home = plan(good_night(["The Attic: Off", "The Loft: Off"]), "home")
      state = heard(@loft_on, %{state: "unavailable", attributes: %{}})
      {actions, state} = push(state, home, @good_night)

      assert actions == [
               {"media_player.loft_tv", "media_player.turn_off"},
               {"remote.loft_apple_tv", "suspend"}
             ]

      state = hear(state, Map.take(@off, ["media_player.loft_tv", "media_player.loft_apple_tv"]))
      assert %{state: :off, silent: ["The Attic"]} = tile(state, home, @good_night)
    end

    test "failure: when nothing of it answers, a push says so" do
      home = plan(good_night(["The Attic: Off", "pump: Off"]), "home")
      gone = %{state: "unavailable", attributes: %{}}
      state = heard(%{"switch.pump" => gone}, gone)

      assert %{answering?: false, silent: ["The Attic", "Pump"]} =
               tile(state, home, @good_night)

      assert State.push(state, home, @good_night) == {:error, :no_answer}
    end

    # The player of the attic has a way of its own, so its room still answers.
    test "failure: a hub that is away takes no push, also while another device in its room answers" do
      player = %{
        "home/The Attic/apple-tv.device" => "type: apple-tv\nentity: media_player.attic_apple_tv"
      }

      gone = %{state: "unavailable", attributes: %{}}
      state = heard(%{"media_player.attic_apple_tv" => "playing"}, gone)
      attic = plan(player, @attic)
      assert %{answering?: true} = State.room(state, attic)

      assert %{answering?: false, silent: ["The Attic"]} =
               tile(state, attic, @attic <> "/films")

      assert State.push(state, attic, @attic <> "/films") == {:error, :no_answer}
      home = plan(Map.merge(player, good_night(["The Attic: Off"])), "home")
      assert %{answering?: false, silent: ["The Attic"]} = tile(state, home, @good_night)
    end

    # Its remote takes the keys, and its player says what they did.
    test "failure: a player of which only the remote answers has its name there" do
      home = plan(good_night(["the-loft/apple-tv: Off", "pump: Off"]), "home")
      away = %{"media_player.loft_apple_tv" => "unavailable", "switch.pump" => "on"}
      {actions, state} = push(heard(away), home, @good_night)
      assert actions == [{"switch.pump", "switch.turn_off"}]
      state = hear(state, "switch.pump", "off")
      assert %{state: :off, silent: ["Apple TV"]} = tile(state, home, @good_night)
    end

    # A person who wants to know why gets one sentence, so the lamp has to wait.
    test "failure: a TV that Home Assistant cannot turn on has its name there, and nothing of it goes out" do
      steps = ["the-loft/tv: On", "the-shed/lamp: On"]
      home = plan(good_night(steps), "home")
      cannot = %{state: "off", attributes: %{"supported_features" => 256}}
      state = heard(%{"media_player.loft_tv" => cannot, "light.shed" => "unavailable"})

      assert %{answering?: false, silent: [], cannot_turn_on: ["TV"], hidden: []} =
               tile(state, home, @good_night)

      assert State.push(state, home, @good_night) == {:error, :no_answer}

      hidden = %{"home/The Loft/tv.device" => @files["home/The Loft/tv.device"] <> "\nshow: no"}
      home = plan(Map.merge(hidden, good_night(steps)), "home")
      assert %{cannot_turn_on: ["TV"], hidden: ["TV"]} = tile(state, home, @good_night)
    end

    # The lamp of the loft, which a person sees, has the same name as the one of the attic. The loft still answers, because an Apple TV
    # that is away takes its Off all the same.
    test "invariant: the tile says which of its names a file hides" do
      hidden = %{
        "home/The Attic/The Attic.room" => "show: no",
        "home/anywhere/pump.device" => "type: switch\nentity: switch.pump\nshow: no"
      }

      steps = ["The Loft: Off", "The Attic: Off", "the-attic/lamp: Off", "the-loft/lamp: Off"]
      state = @off |> Map.new(fn {entity, _off} -> {entity, away()} end) |> heard(away())

      for {files, names} <- [{%{}, []}, {hidden, ["The Attic", "Lamp", "Pump"]}] do
        home = files |> Map.merge(good_night(steps ++ ["pump: Off"])) |> plan("home")

        assert %{silent: ["The Attic", "Lamp", "Pump"], hidden: ^names} =
                 tile = tile(state, home, @good_night)

        assert tile.goes_off == ["The Loft", "The Attic"]
      end
    end

    # A person who gets no film does not want the dark either.
    test "failure: when what plays cannot start, nothing else happens" do
      loft = plan(film_night(), @loft)
      away = for {entity, _off} <- @loft_on, into: %{}, do: {entity, "unavailable"}
      state = @lamps_on |> Map.merge(away) |> heard()
      assert %{answering?: false, silent: ["The Loft"]} = tile(state, loft, @film_night)
      assert State.push(state, loft, @film_night) == {:error, :no_answer}
    end

    # Its remote wakes it, also while Home Assistant has no connection to it.
    test "success: an Apple TV that is not connected starts all the same" do
      loft = plan(film_night("remote: apple-tv\nstart:\n  - apple-tv: On"), @loft)
      state = heard(%{"media_player.loft_apple_tv" => "unavailable"})
      assert %{answering?: true, silent: []} = tile(state, loft, @film_night)
      {actions, _state} = push(state, loft, @film_night)
      assert actions == [{"remote.loft_apple_tv", "wakeup"}]
    end

    test "failure: when only the television is away, the tile names it, and a push starts the rest" do
      loft = plan(film_night(), @loft)
      away = %{"media_player.loft_tv" => "unavailable", "remote.loft_tv" => "unavailable"}
      state = @lamps_on |> Map.merge(away) |> heard()
      assert %{answering?: true, silent: ["TV"], hidden: []} = tile(state, loft, @film_night)
      {actions, _state} = push(state, loft, @film_night)
      assert actions == [{"remote.loft_apple_tv", "wakeup"}, {"light.loft", "light.turn_off"}]

      tv = "home/The Loft/tv.device"
      loft = film_night() |> Map.put(tv, @files[tv] <> "\nshow: no") |> plan(@loft)
      assert %{silent: ["TV"], hidden: ["TV"]} = tile(state, loft, @film_night)
    end

    # Its player does not say that it is off, and nobody waits for that.
    test "success: with its player away, the room goes off by its television, and the lamp does what the end says" do
      loft = plan(film_night(), @loft)
      {_actions, state} = push(heard(), loft, @film_night)

      gone = %{
        "media_player.loft_apple_tv" => "unavailable",
        "remote.loft_apple_tv" => "unavailable"
      }

      off = @loft <> "/off"
      {actions, state} = state |> hear(@loft_on) |> hear(gone) |> push(loft, off)

      assert actions == [
               {"media_player.loft_tv", "media_player.turn_off"},
               {"light.loft", "light.turn_on"}
             ]

      assert %{state: :on} = state |> hear("media_player.loft_tv", "off") |> tile(loft, off)
    end
  end

  describe "a question before it" do
    test "success: a step for something that asks before its Off asks too, and names it" do
      home = plan(good_night(["The Loft: Off", "freezer: Off"]), "home")

      assert %{asks?: true, claude_asks?: true, goes_off: ["The Loft", "Freezer"]} =
               tile(heard(), home, @good_night)

      # Its Off does nothing any more.
      assert %{asks?: false, claude_asks?: true, goes_off: ["The Loft"]} =
               tile(heard(%{"switch.freezer" => "off"}), home, @good_night)
    end

    # A person reads the name in the question, and Claude never gets it.
    test "invariant: such a thing that a file hides has a mark" do
      freezer = %{
        "home/anywhere/freezer.device" => @files["home/anywhere/freezer.device"] <> "\nshow: no"
      }

      home = plan(Map.merge(freezer, good_night(["The Loft: Off", "freezer: Off"])), "home")

      assert %{goes_off: ["The Loft", "Freezer"], hidden: ["Freezer"]} =
               tile(heard(), home, @good_night)
    end

    test "success: the end of an activity asks too, when it turns such a thing off" do
      loft = plan(film_night(@plays <> @ends <> "  - freezer: Off\n"), @loft)
      {_actions, state} = push(heard(), loft, @film_night)
      state = hear(state, @loft_on)
      assert %{asks?: true} = tile(state, loft, @loft <> "/off")
      assert State.push(state, loft, @loft <> "/off") == {:error, :asks}
    end

    test "success: a step that turns a whole room off asks too, when that room has such a thing" do
      home = ["The Loft: Off"] |> good_night() |> Map.merge(asks(@loft)) |> plan("home")
      assert %{asks?: true} = tile(heard(@loft_on), home, @good_night)
      assert State.push(heard(@loft_on), home, @good_night) == {:error, :asks}
    end

    test "success: nobody has to say yes to the Off of a room in which all is off, or nothing answers" do
      files = Map.merge(good_night(["The Loft: Off", "the-shed/lamp: Off"]), asks(@loft))
      home = plan(files, "home")
      away = for {entity, _says} <- @off, entity =~ "loft", into: %{}, do: {entity, "unavailable"}

      for says <- [%{}, away] do
        state = @lamps_on |> Map.merge(says) |> heard()
        assert {^says, %{asks?: false}} = {says, tile(state, home, @good_night)}
        assert {[{"light.shed", "light.turn_off"}], _state} = push(state, home, @good_night)
      end
    end

    test "invariant: somebody has to say yes to an Off that sends nothing now and waits" do
      for {room, activity} <- [{@loft, @watch}, {@attic, "home/the-attic/films"}] do
        plan = plan(asks(room), room)
        {_actions, state} = push(heard(), plan, activity)

        assert {room, State.push(state, plan, room <> "/off")} == {room, {:error, :asks}}
        assert {:ok, [], _state} = State.push(state, plan, room <> "/off", true)
      end
    end

    # While it does not answer, nobody knows whether it is on.
    test "invariant: somebody has to say yes for a television that is off or does not answer, when its player goes off" do
      loft = plan(asks(@loft), @loft)

      for says <- ["off", "unavailable"] do
        state = @loft_on |> Map.put("media_player.loft_tv", says) |> heard()
        assert {says, State.push(state, loft, @loft <> "/off")} == {says, {:error, :asks}}
      end
    end

    test "success: after a yes, the same push once more needs no other one" do
      loft = plan(asks(@loft), @loft)
      {:ok, _actions, state} = State.push(heard(@loft_on), loft, @loft <> "/off", true)
      assert %{asks?: false} = tile(state, loft, @loft <> "/off")
      assert {:ok, [], _state} = State.push(state, loft, @loft <> "/off")
    end

    test "success: so nothing goes out before a person has said yes", %{test: test} do
      home = plan(good_night(["the-shed/lamp: Off", "freezer: Off"]), "home")
      house = start_house(test, rooms: [home])

      for entity <- ["light.shed", "switch.freezer"],
          do: say(house, {:state, entity, switched(entity, "on")})

      assert House.push("home", @good_night, house) == {:error, :asks}
      assert sent() == []
      assert House.confirm_push("home", @good_night, house) == :ok

      assert what_each_gets(sent()) == [
               {"light.shed", "light.turn_off"},
               {"switch.freezer", "switch.turn_off"}
             ]
    end

    test "success: Claude asks before a whole room goes off, and not for lamps alone" do
      for {steps, asks?, names} <- [
            {["The Loft: Off", "The Attic: Off", "pump: Off"], true, ["The Loft", "The Attic"]},
            {["the-loft/lamp: Off", "outside: Off", "pump: Off"], false, []},
            {["the-loft/lights: Off", "the-shed/lamp: On"], false, []}
          ] do
        home = plan(good_night(steps), "home")
        assert %{asks?: false} = tile = tile(heard(@lamps_on), home, @good_night)
        assert {steps, tile.claude_asks?, tile.goes_off} == {steps, asks?, names}
      end
    end

    test "success: an activity that starts something and turns another room off names that room" do
      loft = plan(film_night(@plays <> "  - The Attic: Off\n"), @loft)

      assert %{claude_asks?: true, turns_off?: false, goes_off: ["The Attic"]} =
               tile(heard(), loft, @film_night)
    end
  end

  # `Orac.Chat.Call` says who asks before that.
  describe "something in it that gets hot" do
    @heater %{"home/The Loft/heater.device" => "type: heater\nentity: switch.loft_heater"}

    defp with_heater(text), do: Map.merge(film_night(text), @heater)

    test "success: its tile says so while a push turns that on" do
      loft = plan(with_heater(@plays <> "  - heater: On\n"), @loft)

      for {says, heats?} <- [{"off", true}, {"on", false}, {"unavailable", false}] do
        state = heard(%{"switch.loft_heater" => says})
        assert {says, tile(state, loft, @film_night).heats?} == {says, heats?}
      end
    end

    test "success: a step that turns it off is none of these" do
      loft = plan(with_heater(@plays <> "  - heater: Off\n"), @loft)

      for says <- ["on", "off"] do
        state = heard(%{"switch.loft_heater" => says})
        assert {says, tile(state, loft, @film_night).heats?} == {says, false}
      end
    end

    test "success: the end of an activity can turn it on too, also from the whole house" do
      files = with_heater(@plays <> @ends <> "  - heater: On\n")
      loft = plan(files, @loft)
      home = plan(Map.merge(files, good_night(["The Loft: Off"])), "home")
      state = heard(%{"switch.loft_heater" => "off"})
      assert %{heats?: false} = tile(state, loft, @loft <> "/off")

      {_actions, state} = push(state, loft, @film_night)
      state = hear(state, @loft_on)
      assert %{heats?: true} = tile(state, loft, @loft <> "/off")
      assert %{heats?: true} = tile(state, home, @good_night)
    end
  end

  # Film Night and Watch Apple TV are on by the same television and the same player.
  describe "two activities that nobody can tell apart" do
    setup do
      %{loft: plan(film_night(), @loft)}
    end

    test "success: the one counts that a person started last", %{loft: loft} do
      for {first, second} <- [{@film_night, @watch}, {@watch, @film_night}] do
        {_actions, state} = push(heard(), loft, first)
        state = hear(state, @loft_on)
        assert {first, runs(state, loft)} == {first, [first]}
        {_actions, state} = push(state, loft, second)
        assert {second, runs(state, loft)} == {second, [second]}
      end
    end

    test "success: when nobody started one here, it is the one that does the least", %{loft: loft} do
      assert runs(heard(@loft_on), loft) == [@watch]
    end

    test "invariant: with the television off it has ended, and the next start counts alone", %{
      loft: loft
    } do
      {_actions, state} = push(heard(), loft, @film_night)
      state = hear(state, @loft_on)
      off = hear(state, "media_player.loft_tv", "off")
      assert runs(off, loft) == []
      assert runs(hear(off, "media_player.loft_tv", "on"), loft) == [@watch]
    end

    test "invariant: a lamp of the other one does not go on at the end", %{loft: loft} do
      {_actions, state} = push(heard(), loft, @film_night)
      {_actions, state} = state |> hear(@loft_on) |> push(loft, @watch)
      {actions, _state} = push(state, loft, @loft <> "/off")
      refute {"light.loft", "light.turn_on"} in actions
    end

    # The tiles that are on, and the activity whose remote the room has is the same one.
    defp runs(state, plan) do
      room = State.room(state, plan)
      on = for %{state: :on, id: id} <- room.tiles, id != plan.place.off, do: id
      assert List.wrap(room.remote && room.remote.id) == on
      on
    end
  end

  describe "the whole house" do
    test "success: it is there with only an activity, and that stands in its first row", %{
      test: test
    } do
      files = %{
        "home/The Shed/lamp.device" => "type: light\nentity: light.shed",
        "home/activities/good-night.activity" => "start:\n  - the-shed/lamp: Off"
      }

      house = start_house(test, rooms: plans(files))
      say(house, {:state, "light.shed", switched("light.shed", "on")})
      assert [_den, home, _shed] = House.rooms(house)
      assert %{id: "home", house?: true, devices: [], remote: nil, volume: nil} = home
      assert [%{id: @good_night, name: "Good Night", state: :off}] = home.tiles
      assert [[{:tile, @good_night, nil}] | _below] = home.panel.rows

      assert House.push("home", @good_night, house) == :ok
      assert what_each_gets(sent()) == [{"light.shed", "light.turn_off"}]
      say(house, {:state, "light.shed", switched("light.shed", "off")})
      assert [_den, %{tiles: [%{state: :on}]}, _shed] = House.rooms(house)
    end

    @tag :capture_log
    test "failure: a lamp that refuses says so on its own tile, and the activity is not on", %{
      test: test
    } do
      files = Map.take(@files, ["home/The Shed/lamp.device", "home/anywhere/pump.device"])
      rooms = files |> Map.merge(good_night(["the-shed/lamp: Off", "pump: Off"])) |> plans()
      house = start_house(test, rooms: rooms, answers: :by_hand)

      for entity <- ["light.shed", "switch.pump"],
          do: say(house, {:state, entity, switched(entity, "on")})

      :ok = House.push("home", @good_night, house)
      [shed, pump] = sent()
      say(house, {:refused, shed, "It does not answer"})
      say(house, {:done, pump})
      say(house, {:state, "switch.pump", switched("switch.pump", "off")})
      assert [_den, %{tiles: [%{state: :off}]}, %{devices: devices}] = House.rooms(house)
      assert %{state: :failed} = Enum.find(devices, &(&1.id == "home/the-shed/lamp"))
    end
  end
end
