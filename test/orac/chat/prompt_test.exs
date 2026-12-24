defmodule Orac.Chat.PromptTest do
  use Orac.HouseCase, async: true

  alias Orac.Chat.{Call, Prompt}
  alias Orac.House.State

  @no_page "No page of a room is open."

  describe "what Claude knows of the made-up house" do
    setup do
      %{on: rooms(made_up(), "on"), off: rooms(made_up(), "off")}
    end

    test "success: it has each tile and each key of each device, with an id that a call can use",
         %{
           on: rooms
         } do
      words = Prompt.system(rooms) <> "\n"

      for room <- rooms, tile <- room.tiles do
        input = %{"room" => room.id, "tile" => tile.id}
        assert words =~ "#{tile.name} (#{tile.id})"
        assert %{act: :push, room: ^room, tile: ^tile} = read("push_tile", input, rooms)
      end

      for room <- rooms, device <- room.devices do
        assert words =~ "  #{device.name} (#{device.id}): #{Enum.join(device.has, " ")}\n"

        for keys <- Enum.chunk_every(device.has, Call.most_keys()) do
          names = Enum.map(keys, &Atom.to_string/1)
          input = %{"room" => room.id, "device" => device.id, "keys" => names}
          assert %{act: :press, device: ^device, keys: ^keys} = read("press_keys", input, rooms)
        end
      end
    end

    # The API then has it in its cache for the next conversation too.
    test "invariant: this stays the same whatever happens in the rooms", %{on: on, off: off} do
      assert on != off
      assert Prompt.system(on) == Prompt.system(off)
    end

    # Claude could say such a name to the person.
    test "invariant: the systems behind the rooms have no name there", %{on: rooms} do
      look = Prompt.result("call_1", {:rooms, rooms})
      [%{text: house}, _hello] = Prompt.message("Hello", rooms, nil)
      words = [Prompt.system(rooms), Jason.encode!(Prompt.tools()), look.content, house]

      for text <- words,
          name <- ["home assistant", "harmony", "logitech", "hub", "entity", "sonos"],
          do: refute(String.downcase(text) =~ name)
    end
  end

  test "invariant: the app can read a call of each tool" do
    for %{name: name} <- Prompt.tools() do
      call = read(name, %{}, [])
      refute (call.why || "") =~ "no tool"
    end
  end

  test "success: with each message, Claude hears what it can expect of each room", %{test: test} do
    house = start_house(test, rooms: [snug([:roku])])

    assert house(house, nil) == [
             "No page of a room is open.",
             "The Den: off, volume 30.",
             "The Snug: not set up yet."
           ]

    for {entity, report} <- snug_reports(:roku, "standby"),
        do: say(house, {:state, entity, report})

    say(house, {:state, remote(), hub_report("PowerOff", "PowerOff")})

    assert [
             "The page of The Snug is open.",
             "The Den: it is turning off, volume 30.",
             "The Snug: nothing runs."
           ] =
             house(house, "home/the-snug")

    say(house, {:state, remote(), %{state: "unavailable", attributes: %{}}})

    assert ["No page" <> _, "The Den: the app cannot reach it now." | _snug] =
             house(house, "home/the-attic")
  end

  test "success: a room is off only when all of it is, also with an activity that turns a part off" do
    [barn] =
      plans(%{
        "home/barn/tv.device" => "type: samsung-tv\nentity: media_player.tv",
        "home/barn/apple-tv.device" => "type: apple-tv\nentity: media_player.apple_tv",
        "home/barn/activities/evening.activity" => "start:\n  - apple-tv: Off"
      })

    for {tv, says} <- [{"on", "Barn: nothing runs."}, {"off", "Barn: off."}] do
      house =
        for {entity, state} <- [
              {"remote.tv", tv},
              {"media_player.tv", tv},
              {"remote.apple_tv", "on"},
              {"media_player.apple_tv", "off"}
            ],
            reduce: %State{linked?: true} do
          house -> house |> State.hear(entity, %{state: state, attributes: %{}}) |> elem(1)
        end

      assert lines([State.room(house, barn)], nil) == ["No page of a room is open.", says]
    end
  end

  describe "what plays" do
    setup do
      snug = snug([:samsung_tv, :apple_tv, :roku])

      song = %{"media_title" => "Blue Door", "media_artist" => "The Lamps", "app_name" => "Music"}
      episode = %{"media_title" => "Say \"yes\"", "media_series_title" => "The Long Night"}

      reports =
        snug_reports(:samsung_tv, "on") ++
          snug_reports(:apple_tv, "playing", song) ++ snug_reports(:roku, "paused", episode)

      [room] = with_reports([snug], reports)
      %{room: room}
    end

    test "success: a look at one room has the words of each device that names them", %{room: room} do
      assert plays(room) == [
               ~S(  now on Apple TV: title "Blue Door", artist "The Lamps", app "Music"),
               ~S(  now on Roku: title "Say \"yes\"", series "The Long Night", paused)
             ]
    end

    test "success: when no device names it, the look says so" do
      [room] = with_reports([snug([:samsung_tv])], snug_reports(:samsung_tv, "on"))
      assert plays(room) == ["  No device here says what it plays."]
    end

    # It goes out only when a person asks for it.
    test "invariant: nothing else that Claude reads has these words", %{room: room} do
      all = Prompt.result("call_1", {:rooms, [room]}).content
      message = [room] |> lines(room.id) |> Enum.join("\n")

      for text <- [Prompt.system([room]), message, all],
          word <- ["Blue Door", "The Lamps", "Long Night", "now on"],
          do: refute(text =~ word)
    end

    # What a look at this room has more than a look at all rooms.
    defp plays(room) do
      all = Prompt.result("call_1", {:rooms, [room]}).content
      one = Prompt.result("call_1", {:room, room}).content
      String.split(one, "\n") -- String.split(all, "\n")
    end
  end

  describe "the lights and the plugs" do
    test "success: with each message, Claude hears which ones are on, and at which level" do
      on = %{"light.barn_ceiling" => %{"brightness" => 153}, "switch.barn_coffee_machine" => %{}}
      assert lines(lit(barn(), %{}), nil) == [@no_page, "The Barn: nothing runs."]

      # The same moment in another time zone can be another day. So the words come from the house here.
      heater = "type: heater\nentity: switch.barn_coffee_machine"
      since = %{state: "on", attributes: %{}, since: ~U[2026-02-03 19:00:00Z]}
      reports = Map.put(barn_reports(), "switch.barn_coffee_machine", since)
      rooms = with_reports(barn(%{"home/The Barn/coffee-machine.device" => heater}), reports)
      off_at = Enum.find_value(hd(rooms).devices, & &1.off_at)
      until = Calendar.strftime(off_at, "%a %H:%M")

      assert lines(rooms, nil) == [
               @no_page,
               "The Barn: nothing runs. On: Coffee Machine until #{until}."
             ]

      assert lines(lit(barn(), on), nil) == [
               @no_page,
               "The Barn: nothing runs. On: Ceiling at 60, Coffee Machine."
             ]
    end

    test "success: what belongs to the whole house has a line of its own" do
      plans =
        barn(%{
          "home/anywhere/porch.device" => "type: light\nentity: light.barn_stairs",
          "home/anywhere/outside.device" => "type: group\ndevices: porch"
        })

      assert [@no_page, "Home: the whole house. On: Porch.", "The Barn: nothing runs." <> _] =
               plans |> lit(%{"light.barn_stairs" => %{}}) |> lines(nil)

      assert Prompt.system(lit(plans, %{})) =~
               "Home (home), the whole house\n  Outside (home/outside): power_on power_off\n"
    end

    # The hub or the TV of a room can be away, and a lamp has nothing to do with that.
    test "success: one can be on in a room that does not answer" do
      plans =
        plans(%{
          "home/The Loft/tv.device" => "type: samsung-tv\nentity: media_player.loft_tv",
          "home/The Loft/lamp.device" => "type: light\nentity: light.loft"
        })

      away = %{state: "unavailable", attributes: %{}}
      reports = %{"media_player.loft_tv" => away, "light.loft" => switched("light.loft", "on")}

      assert plans |> with_reports(reports) |> lines(nil) ==
               [@no_page, "The Loft: the app cannot reach it now. On: Lamp."]
    end

    test "success: a look says of each one what it does, and the keys that work now" do
      words =
        Prompt.result("call_1", {:rooms, lit(barn(), %{"light.barn_stairs" => %{}})}).content

      assert words =~ "\n  Stairs (home/the-barn/stairs) is on: power_on power_off\n"

      assert words =~
               "\n  Ceiling (home/the-barn/ceiling) is off: power power_on power_off brightness_up\n"

      assert words =~ "\n  Freezer (home/the-barn/freezer) is off: power_on"
      refute words =~ "tiles:"

      gone =
        Map.put(barn_reports(), "light.barn_stairs", %{state: "unavailable", attributes: %{}})

      words = Prompt.result("call_1", {:rooms, with_reports(barn(), gone)}).content
      assert words =~ "\n  Stairs (home/the-barn/stairs) does not answer: \n"
    end

    # A light can be away at the start of a conversation, and no word of before may change later.
    test "invariant: the start of a conversation says what a light can do, and not whether it is on" do
      on = lit(barn(), %{"light.barn_ceiling" => %{"brightness" => 153}})
      assert Prompt.system(on) == Prompt.system(lit(barn(), %{}))
    end

    test "failure: the next message says that a push did nothing" do
      [barn] = barn()
      {:ok, _action, pushed} = State.push(state(barn_reports()), barn, "home/the-barn/stairs")
      {[], failed} = State.give_up(pushed, {:wanted, "light.barn_stairs"})

      assert lines([State.room(failed, barn)], nil) ==
               [@no_page, "The Barn: nothing runs. The last push on Stairs failed."]
    end

    defp lit(plans, on), do: with_reports(plans, barn_reports(on))

    defp with_reports(plans, reports) do
      state = state(reports)
      Enum.map(plans, &State.room(state, &1))
    end

    defp state(reports) do
      for {entity, report} <- reports, reduce: %State{linked?: true} do
        state -> state |> State.hear(entity, report) |> elem(1)
      end
    end
  end

  defp read(name, input, rooms),
    do: Call.read(%{"id" => "call_1", "name" => name, "input" => input}, rooms)

  # The state of the rooms, line by line, as it comes with a message.
  defp house(house, open), do: house |> House.rooms() |> lines(open)

  defp lines(rooms, open) do
    [%{text: words}, %{text: "Hello"}] = Prompt.message("Hello", rooms, open)
    ["<house>" | lines] = String.split(words, "\n")
    ["</house>" | lines] = Enum.reverse(lines)
    Enum.reverse(lines)
  end

  # The rooms with all their devices, each one in this state.
  defp rooms(plans, state) do
    attributes = %{"volume_level" => 0.3, "is_volume_muted" => false}

    house =
      for plan <- plans, entity <- plan.entities, reduce: %State{linked?: true} do
        house -> house |> State.hear(entity, %{state: state, attributes: attributes}) |> elem(1)
      end

    Enum.map(plans, &State.room(house, &1))
  end
end
