defmodule Orac.Chat.SupervisorTest do
  # It takes every place that the app has for chats.
  use Orac.ChatCase, async: false

  alias Orac.Chat.Server

  @moduletag :capture_log

  setup %{test: test} do
    on_exit(fn ->
      for {_id, chat, _type, _modules} <- DynamicSupervisor.which_children(Chat.Chats),
          do: DynamicSupervisor.terminate_child(Chat.Chats, chat)
    end)

    house = start_house(test, activity: "Watch Films")
    places = :sys.get_state(Chat.Chats).max_children
    [first, second | others] = for n <- 1..places, do: "#{test} #{n}"

    # The pages of these two are open.
    for id <- [first, second] do
      Chat.open(id)
      :ok = Chat.say(id, "Hello", nil, house)
      assert_receive {:chat, %{state: :ready, lines: [_person, _claude]}}
    end

    for id <- others, do: {:ok, _chat} = Server.start(id, house)
    %{house: house, first: first, second: second, places: places}
  end

  test "success: a new chat takes the place of the one that nobody has used for the longest time",
       %{house: house, first: first, second: second, test: test} do
    assert [_person, _claude] = Chat.open(first).lines

    assert Chat.say({:voice, "#{test}"}, "Louder", nil, house) == :ok
    assert Server.find(second) == nil
    assert_receive {:chat, %Chat{state: :ready, lines: []}}
    assert [_person, _claude] = Chat.open(first).lines
  end

  # Several of them can find the same oldest one.
  test "invariant: when many chats begin at the same moment, each one gets its place", context do
    say = fn n -> Chat.say("#{context.test} new #{n}", "Hello", nil, context.house) end
    new = for n <- 1..context.places, do: Task.async(fn -> say.(n) end)
    assert new |> Task.await_many() |> Enum.uniq() == [:ok]
  end

  test "success: the page of that one begins a new chat with its next message", context do
    assert Chat.say("#{context.test} new", "Hello", nil, context.house) == :ok
    assert Server.find(context.first) == nil
    assert Chat.say(context.first, "Hello again", nil, context.house) == :ok
    assert [%{text: "Hello again"} | _claude] = Chat.open(context.first).lines
  end
end
