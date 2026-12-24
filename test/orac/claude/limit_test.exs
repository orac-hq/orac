defmodule Orac.Claude.LimitTest do
  @moduledoc "The real link to Claude in a chat, when Claude has cost as much today as it may."

  use Orac.ChatCase, async: true

  alias Orac.Claude.{Api, Prices, Spending}
  alias Orac.ClaudeServer

  @moduletag :tmp_dir
  @moduletag :capture_log

  setup %{test: test, tmp_dir: folder} do
    spending = :"What #{test} costs"
    start_supervised!({Spending, name: spending, file: Path.join(folder, "spending.json")})
    :ok = Spending.add(spending, Prices.of_dollars(2))

    link = [
      url: ClaudeServer.start(),
      key: fn -> {:ok, "sk-ant-made-up"} end,
      limit: fn -> 2.0 end,
      spending: spending
    ]

    house = start_house(test, activity: "Watch Films")
    %{house: house, chat: start_chat(to_string(test), house: house, claude: {Api, link})}
  end

  test "failure: the chat says so to each message, and Claude gets none of them", %{chat: chat} do
    :ok = Chat.say(chat, "Louder", "home/the-den")
    assert [%{kind: :person}, %{kind: :trouble, reason: :limit}] = until(:ready).lines

    :ok = Chat.say(chat, "Louder!", "home/the-den")
    assert %{kind: :trouble, reason: :limit} = List.last(until(:ready).lines)
    refute_received {:request, _server, _request}
  end

  test "success: a tile and a key still work", %{chat: chat, house: house} do
    :ok = Chat.say(chat, "Louder", "home/the-den")
    until(:ready)
    assert sent() == []

    :ok = House.press("home/the-den", :up, house)
    :ok = House.release("home/the-den", :up, house)
    assert [%{service: "remote.send_command", data: %{command: "DirectionUp"}}] = sent()

    :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
    assert [%{service: "remote.turn_on", data: %{activity: "Watch TV"}}] = sent()
  end
end
