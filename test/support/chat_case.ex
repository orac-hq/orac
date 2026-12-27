defmodule Orac.ChatCase do
  @moduledoc """
  A chat for a test, with a Claude whose words the test gives. It brings the house of `Orac.HouseCase` too.

  `start_chat/2` starts a chat that uses the buttons of a house. The page of that chat finds it by its id. The test
  is its Claude:

  - `asked/0` waits for the next request of the chat;
  - `says/2` gives the next piece of the answer, and nothing shows that more will come;
  - `answers/2`, `calls/2` and `ends/2` end the answer: with a text, with calls of tools, or with anything else;
  - `finds/2` ends the answer of the Claude that searches the web (`Orac.Chat.Search`).

  `until/1` waits until the chat is in a state, and gives it as a page gets it. `forget_the_chat/0` drops the changes before that.
  `let_pass/2` lets time pass for the chat.

  It is always 20:00 on Tuesday, 3 February 2026. The test is Home Assistant too, for the questions of the chat about the
  weather and the shopping list: `asked_home_assistant/0` waits for the next one, `gives_weather/1` answers all of them, and
  `gives_list/1` those before a change of the list. `takes_change/1` waits for such a change.

  It has the timers too. `gives_timers/1` says which ones there are, and `takes_intent/1` waits for a new one or for a change. For the
  alarms, a chat gets the option `:alarms` with what `Orac.TestPuck.start_alarms/2` gives.
  """

  use ExUnit.CaseTemplate

  alias Orac.{Chat, House, TestClock, TestTimers}

  @behaviour Orac.Claude

  @now %{"temperature" => 7, "temperature_unit" => "°C", "supported_features" => 2}
  @forecast {"weather.lamp_street", "rainy",
             [%{"datetime" => "2026-02-03T21:00:00", "condition" => "fog", "temperature" => 5}]}

  using do
    quote do
      import Orac.HouseCase
      import Orac.ChatCase

      alias Orac.{Chat, House}
    end
  end

  @doc """
  Starts a chat with this id, and gives the test every change of it. `:house` is the name of its house. Without
  `:clock`, time stands still in the chat until the test lets it pass.
  """
  def start_chat(id, opts) do
    test = self()

    defaults = [
      id: id,
      claude: {__MODULE__, test: test},
      clock: TestClock.new(:chat),
      now: fn -> ~N[2026-02-03 20:00:00] end,
      ask: &ask(test, &1, &2),
      intent: &intent(test, &1, &2, &3)
    ]

    start_supervised!({Chat.Server, Keyword.merge(defaults, opts)}, id: {Chat.Server, id})
    %Chat{} = Chat.open(id)
    id
  end

  @impl Orac.Claude
  def there?(_opts), do: true

  @impl Orac.Claude
  def answer(request, tell, opts) do
    test = Keyword.fetch!(opts, :test)
    send(test, {:asked, self(), Map.put(request, :model, opts[:model])})
    speak(tell, test)
  end

  defp ask(test, type, fields) do
    send(test, {:asks_home_assistant, self(), type, fields})
    home_assistant_says()
  end

  defp intent(test, name, fields, device) do
    send(test, {:uses_intent, self(), {name, TestTimers.fields(fields), device}})
    home_assistant_says()
  end

  defp home_assistant_says do
    receive do
      {:home_assistant_says, answer} -> answer
    end
  end

  @doc "Waits for the next question of the chat to Home Assistant, and gives the process that waits for the answer."
  def asked_home_assistant do
    assert_receive {:asks_home_assistant, pid, _type, _fields}
    pid
  end

  @doc "Answers the questions of the chat about the weather: it rains, and at 21:00 there is fog. A house can also have none."
  def gives_weather(forecasts \\ [@forecast]) do
    states =
      for {entity, says, _hours} <- forecasts,
          do: %{"entity_id" => entity, "state" => says, "attributes" => @now}

    hours =
      for {entity, _says, hours} <- forecasts, into: %{}, do: {entity, %{"forecast" => hours}}

    for answer <- [states, []] ++ List.duplicate(%{"response" => hours}, length(forecasts)),
        do: send(asked_home_assistant(), {:home_assistant_says, {:ok, answer}})
  end

  @doc "Answers the questions of the chat about the shopping list, which has these things. A house can also have no list: `nil`."
  def gives_list(names) do
    entry = %{
      "entity_id" => "todo.what_to_buy",
      "platform" => "shopping_list",
      "disabled_by" => nil
    }

    entries = if names, do: [entry], else: []
    send(asked_home_assistant(), {:home_assistant_says, {:ok, entries}})

    if names do
      items =
        for {name, id} <- Enum.with_index(names, 1),
            do: %{"uid" => "#{id}", "summary" => name, "status" => "needs_action"}

      send(asked_home_assistant(), {:home_assistant_says, {:ok, %{"items" => items}}})
    end
  end

  @doc "Waits for the next change of the shopping list, answers it, and gives it: the action, and the thing or the ids."
  def takes_change(answer \\ {:ok, %{}}) do
    assert_receive {:asks_home_assistant, pid, "call_service", %{domain: "todo"} = fields}
    send(pid, {:home_assistant_says, answer})
    %{service: action, service_data: %{item: item}} = fields
    {action, with(%Orac.House.TypedText{text: text} <- item, do: text)}
  end

  @doc "Answers the question of the chat which timers there are. `Orac.TestTimers.timer/4` makes one."
  def gives_timers(timers) do
    assert_receive {:uses_intent, pid, {"HassTimerStatus", _fields, _device}}
    send(pid, {:home_assistant_says, {:ok, %{"timers" => timers}}})
  end

  @doc "Waits until the chat uses an intent, answers it, and gives it: its name, its fields and its device."
  def takes_intent(answer \\ {:ok, %{}}) do
    assert_receive {:uses_intent, pid, intent}
    send(pid, {:home_assistant_says, answer})
    intent
  end

  defp speak(tell, test) do
    receive do
      {:says, text} ->
        tell.(text)
        send(test, {:said, self()})
        speak(tell, test)

      {:ends, answer} ->
        answer
    end
  end

  @doc "Waits for the next request to Claude. It has the `:pid` that waits for the answer, and the `:request`."
  def asked do
    assert_receive {:asked, pid, request}
    %{pid: pid, request: request}
  end

  @doc "The results of the calls, as the request gives them to Claude."
  def results(%{request: %{messages: messages}}), do: List.last(messages).content

  def says(%{pid: pid}, text) do
    send(pid, {:says, text})
    assert_receive {:said, ^pid}
  end

  def answers(claude, text) do
    says(claude, text)

    ends(
      claude,
      {:ok, %{content: [%{"type" => "text", "text" => text}], stop_reason: "end_turn"}}
    )
  end

  @doc "Ends the answer with calls: the name of a tool and its input, each. Their ids are `\"call_1\"` and so on."
  def calls(claude, calls),
    do: ends(claude, {:ok, %{content: blocks(calls), stop_reason: "tool_use"}})

  @doc "The same, with these words before the calls."
  def says_and_calls(claude, text, calls) do
    text = %{"type" => "text", "text" => text}
    ends(claude, {:ok, %{content: [text | blocks(calls)], stop_reason: "tool_use"}})
  end

  @doc "Ends the answer. The chat has it by then, so a clock that goes on after this finds what the chat waits for."
  def ends(%{pid: pid}, answer) do
    gone = Process.monitor(pid)
    send(pid, {:ends, answer})
    assert_receive {:DOWN, ^gone, :process, ^pid, _reason}
    :ok
  end

  @doc "The blocks of an answer with these calls."
  def blocks(calls) do
    for {{name, input}, number} <- Enum.with_index(calls, 1),
        do: %{"type" => "tool_use", "id" => "call_#{number}", "name" => name, "input" => input}
  end

  def push(room, tile), do: {"push_tile", %{"room" => room, "tile" => tile}}
  def press(room, keys), do: {"press_keys", %{"room" => room, "keys" => keys}}

  def press(room, device, keys),
    do: {"press_keys", %{"room" => room, "device" => device, "keys" => keys}}

  def search(question), do: {"search", %{"question" => question}}
  def list(changes \\ %{}), do: {"shopping_list", changes}
  def timer_call(what, input \\ %{}), do: {"timer", Map.put(input, "do", what)}
  def alarm_call(what, input \\ %{}), do: {"alarm", Map.put(input, "do", what)}

  @doc "Ends the answer of the Claude that searches the web: with these words, and a page of a museum as their source."
  def finds(claude, text) do
    page = %{
      "type" => "web_search_result",
      "url" => "https://www.sciencemuseum.org.uk/visit",
      "title" => "Opening times | Science Museum",
      "encrypted_content" => "Ab1="
    }

    found = %{
      "type" => "web_search_tool_result",
      "tool_use_id" => "srvtoolu_1",
      "content" => [page]
    }

    text = %{"type" => "text", "text" => text, "citations" => [Map.take(page, ["url", "title"])]}
    ends(claude, {:ok, %{content: [found, text], stop_reason: "end_turn"}})
  end

  @doc "Waits until the chat is in this state, and gives it. It passes over the changes before that."
  def until(state) do
    assert_receive {:chat, chat}
    if chat.state == state, do: chat, else: until(state)
  end

  @doc "Drops the changes of a chat that the test has got until now. So `until/1` waits for a new one."
  def forget_the_chat do
    receive do
      {:chat, _chat} -> forget_the_chat()
    after
      0 -> :ok
    end
  end

  @doc """
  Lets this many milliseconds pass for the chat. The house of the chat is done with all that the chat has sent it by
  then, and the chat has heard of it.
  """
  def let_pass(id, time) do
    chat = Chat.Server.find(id)
    TestClock.pass(:chat, chat, time, fn -> settle(chat) end)
  end

  # A chat can end while the time passes.
  defp settle(chat) do
    %{house: house} = TestClock.settle(chat)
    _rooms = House.rooms(house)
    TestClock.settle(chat)
  catch
    :exit, {gone, _call} when gone in [:noproc, :normal] -> :gone
  end
end
