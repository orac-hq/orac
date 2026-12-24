defmodule Orac.Chat.PromptTest do
  use Orac.HouseCase, async: true

  alias Orac.Chat.{Call, Prompt}
  alias Orac.House.{Plan, State}

  describe "what Claude knows of the made-up house" do
    setup do
      path = Application.app_dir(:orac, "priv/harmony.json")
      plans = Plan.load!(path, Application.fetch_env!(:orac, :rooms))
      %{on: rooms(plans, "on"), off: rooms(plans, "off")}
    end

    test "success: it has each tile and each key of each device, with an id that a call can use",
         %{
           on: rooms
         } do
      words = Prompt.system(rooms)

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
             house(house, "the_snug")

    say(house, {:state, remote(), %{state: "unavailable", attributes: %{}}})

    assert ["No page" <> _, "The Den: the app cannot reach it now." | _snug] =
             house(house, "the_attic")
  end

  defp read(name, input, rooms),
    do: Call.read(%{"id" => "call_1", "name" => name, "input" => input}, rooms)

  # The state of the rooms, line by line, as it comes with a message.
  defp house(house, open) do
    [%{text: words}, %{text: "Hello"}] = Prompt.message("Hello", House.rooms(house), open)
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
