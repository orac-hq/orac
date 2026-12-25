defmodule Orac.Claude.StandInTest do
  use Orac.ChatCase, async: true

  alias Orac.{Chat.Prompt, Claude.StandIn}

  # The Snug has a Roku that is awake.
  setup %{test: test} do
    house = start_house(test, activity: "Watch Films", rooms: [snug([:roku])])
    for {entity, report} <- snug_reports(:roku, "idle"), do: say(house, {:state, entity, report})
    %{chat: start_chat(to_string(test), house: house, claude: {StandIn, word_time: 0})}
  end

  test "success: a word from the name of a tile pushes it, in the room whose page is open", %{
    chat: chat
  } do
    :ok = Chat.say(chat, "Some roku, please", "home/the-snug")

    assert [
             %{kind: :person},
             %{kind: :claude, text: "One moment."},
             %{kind: :did, text: "Watch Roku", room: "The Snug"},
             %{kind: :claude, text: "All right."}
           ] = until(:ready).lines
  end

  test "success: so it does in the room that the text names, also when another page is open", %{
    chat: chat
  } do
    :ok = Chat.say(chat, "Films in the den", "home/the-snug")

    assert [_person, _moment, %{text: "Watch Films", room: "The Den"}, _right] =
             until(:ready).lines
  end

  test "success: off brings the question of the app", %{chat: chat} do
    :ok = Chat.say(chat, "Turn it off", "home/the-den")
    assert %{kind: :ask, room: "The Den", device: nil} = List.last(until(:asking).lines)
  end

  test "success: it presses the keys for the sound, and the arrows in a row", %{chat: chat} do
    for {text, pressed} <- [
          {"Louder", "Volume up × 3"},
          {"Quieter", "Volume down × 3"},
          {"Mute", "Mute"},
          {"up up ok", "Up × 2, OK"}
        ] do
      :ok = Chat.say(chat, text, "home/the-den")
      assert %{text: ^pressed, room: "The Den", device: nil} = pressing()
      let_pass(chat, 3 * 300)
      assert %{kind: :claude, text: "All right."} = List.last(until(:ready).lines)
    end
  end

  test "success: it says what is on, and it can tell a long story", %{chat: chat} do
    :ok = Chat.say(chat, "What is on?", "home/the-den")
    assert %{kind: :claude, text: words} = List.last(until(:ready).lines)
    assert words =~ "The Den: Watch Films is on, volume 30."
    :ok = Chat.say(chat, "A story", "home/the-den")
    assert %{text: "Once upon a time" <> _story} = List.last(until(:ready).lines)
  end

  test "success: it says what time it is, and what the app has of the weather", %{chat: chat} do
    :ok = Chat.say(chat, "What time is it?", nil)

    assert %{text: "It is Tuesday, 3 February 2026, 20:00, in the time zone" <> _name} =
             List.last(until(:ready).lines)

    :ok = Chat.say(chat, "How is the weather?", nil)
    gives_weather()

    assert [%{kind: :person}, %{text: "One moment."}, %{text: "Now: rain, temperature 7"}] =
             Enum.take(until(:ready).lines, -3)
  end

  test "success: it changes the shopping list, and says what is on it", %{chat: chat} do
    :ok = Chat.say(chat, "Put milk and 6 eggs on the shopping list", nil)
    gives_list([])
    assert takes_change() == {"add_item", "milk"}
    assert takes_change() == {"add_item", "6 eggs"}

    assert [
             %{text: "One moment."},
             %{kind: :did, text: "Added milk and 6 eggs"},
             %{text: "New on the shopping list: milk and 6 eggs."}
           ] =
             Enum.take(until(:ready).lines, -3)

    :ok = Chat.say(chat, "Take milk off the shopping list", nil)
    gives_list(["Milk"])
    assert takes_change() == {"remove_item", ["1"]}
    assert %{text: "Taken off: Milk."} = List.last(until(:ready).lines)

    :ok = Chat.say(chat, "What is on the shopping list?", nil)
    gives_list(["Bread", ~s(6 "big" eggs [brown])])

    assert %{text: ~s(On the shopping list now: Bread and 6 "big" eggs [brown].)} =
             List.last(until(:ready).lines)
  end

  test "failure: for a thing that is not on the shopping list, it says so", %{chat: chat} do
    :ok = Chat.say(chat, "Take coffee off the shopping list", nil)
    gives_list(["Bread"])
    assert %{text: "Not on it by this name: coffee."} = List.last(until(:ready).lines)
  end

  # By voice, a person would hear them.
  test "invariant: it never says what the app tells Claude to do next" do
    result = %{
      type: "tool_result",
      content:
        ~s(On the shopping list now: ["Bread"].\n\nThe person has heard nothing of you yet.)
    }

    request = %{system: "", messages: [%{role: "user", content: [result]}]}
    {:ok, %{content: [words]}} = StandIn.answer(request, fn _word -> :ok end, word_time: 0)
    assert words["text"] == "On the shopping list now: Bread."
  end

  test "success: it searches a web with one page", %{chat: chat} do
    :ok = Chat.say(chat, "Search for the museum", nil)

    assert [
             %{kind: :person},
             %{text: "One moment."},
             %{kind: :searched, text: "search for the museum", result: :ok},
             %{text: "This answer is made up" <> _words, sources: [%{site: "example.org"}]}
           ] = until(:ready).lines
  end

  test "failure: each thing that can go wrong has a word", %{chat: chat} do
    for {text, reason} <- [
          {"no key", :no_key},
          {"no money", :no_money},
          {"limit", :limit},
          {"no internet", :no_internet},
          {"too much", :too_much},
          {"trouble", :other}
        ] do
      :ok = Chat.say(chat, text, nil)
      assert %{kind: :trouble, reason: ^reason} = List.last(until(:ready).lines)
    end
  end

  test "failure: where it knows no word, it says which ones it knows", %{chat: chat} do
    :ok = Chat.say(chat, "Open the window", "home/the-den")
    assert %{text: "I am only a stand-in for Claude." <> _words} = List.last(until(:ready).lines)
  end

  test "failure: in a house with no room, it says so" do
    assert {:ok, %{content: [%{"text" => "There is no room yet."}], stop_reason: "end_turn"}} =
             hears("Louder", [], {:page, nil})
  end

  # Orac speaks each word of Claude aloud.
  test "success: by voice, it does what it can, and says nothing beside it", %{test: test} do
    rooms = Orac.House.rooms(test)

    for room_id <- ["home/the-den", nil] do
      assert {:ok, %{content: content, stop_reason: "tool_use"}} =
               hears("Louder", rooms, {:voice, room_id})

      assert [%{"text" => ""}, %{"name" => "press_keys", "input" => input}] = content
      assert %{"room" => "home/the-den", "keys" => ["volume_up" | _twice_more]} = input
    end
  end

  # Its answer to the first message of a conversation.
  defp hears(text, rooms, {medium, _room_id} = person) do
    moment = %{
      time: ~N[2026-02-03 20:00:00],
      zone: "Europe/London",
      country: "GB",
      stopped?: false
    }

    said = %{role: "user", content: Prompt.message(text, rooms, person, moment)}
    request = %{system: Prompt.system(rooms, medium), messages: [said]}
    StandIn.answer(request, fn _word -> :ok end, word_time: 0)
  end

  # Waits until keys go out, and gives their line.
  defp pressing do
    assert_receive {:chat, %{lines: lines}}

    case List.last(lines) do
      %{kind: :did} = line -> line
      _before_that -> pressing()
    end
  end
end
