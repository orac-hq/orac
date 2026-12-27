defmodule Orac.Claude.ApiTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Orac.HouseCase, only: [log_from: 2]

  alias Orac.Claude.{Api, Prices, Spending, Stream}
  alias Orac.ClaudeServer, as: Server
  alias Orac.TestClock

  @key "sk-ant-api03-not-a-real-one"
  @request %{
    system: "You are a remote control.",
    tools: [%{name: "look", description: "Looks.", input_schema: %{type: "object"}}],
    messages: [%{role: "user", content: [%{type: "text", text: "Lauter, für mich"}]}]
  }

  # A server that is busy says one of these, and it can answer a moment later. A machine between has a page for people.
  @busy [
    {429, %{type: "rate_limit_error"}},
    {500, %{type: "api_error"}},
    {502, {:page, "<html><h1>Bad Gateway</h1></html>"}},
    {504, %{type: "timeout_error"}},
    {529, %{type: "overloaded_error"}}
  ]

  @moduletag :tmp_dir

  # In tokens, as each request asks for it.
  @longest_answer 8_000

  # An answer can break off with this.
  @overloaded %{type: "error", error: %{type: "overloaded_error", message: "Overloaded"}}

  # The answer to a key that is for a whole organization.
  @needs_a_workspace "This API key is not scoped to a workspace, so this request must include the " <>
                       "anthropic-workspace-id header with the ID of the workspace to use. Add the header, or " <>
                       "use an API key that is scoped to a workspace."

  setup %{test: test, tmp_dir: folder} do
    day = start_supervised!({Agent, fn -> ~D[2031-02-28] end})
    file = Path.join(folder, "spending.json")
    start_supervised!({Spending, name: test, file: file, date: fn -> Agent.get(day, & &1) end})
    %{claude: [url: Server.start(), spending: test], day: day}
  end

  describe "a request" do
    test "success: it asks as the API wants it, with the key in its header alone", %{
      claude: claude
    } do
      ask(claude)
      %{headers: headers, body: body} = served(Server.says("Yes."))

      assert %{
               "x-api-key" => @key,
               "anthropic-version" => "2026-10-21",
               "content-type" => "application/json"
             } = headers

      assert body == %{
               "model" => "claude-opus-5-6",
               "max_tokens" => @longest_answer,
               "stream" => true,
               "system" => [
                 %{
                   "type" => "text",
                   "text" => "You are a remote control.",
                   "cache_control" => %{"type" => "ephemeral", "ttl" => "1h"}
                 }
               ],
               "tools" => [
                 %{
                   "name" => "look",
                   "description" => "Looks.",
                   "input_schema" => %{"type" => "object"}
                 }
               ],
               "messages" => [
                 %{
                   "role" => "user",
                   "content" => [%{"type" => "text", "text" => "Lauter, für mich"}]
                 }
               ],
               "output_config" => %{"effort" => "low"},
               "cache_control" => %{"type" => "ephemeral", "ttl" => "1h"},
               "fallbacks" => "default"
             }
    end

    # What goes into the cache costs more than what does not.
    test "success: a request with no later one like it puts nothing into the cache", %{
      claude: claude
    } do
      ask(claude, request: Map.put(@request, :once?, true))
      %{body: body} = served(Server.says("Yes."))
      refute Jason.encode!(body) =~ "cache_control"
      assert [%{"type" => "text", "text" => "You are a remote control."}] = body["system"]
      refute is_map_key(body, "once?")
    end

    test "success: the log says how often it searched the web, and the sum of the day has the price",
         %{claude: claude} do
      [start, block, text, delta, stop] = Server.says("Yes.")
      delta = put_in(delta.usage[:server_tool_use], %{web_search_requests: 2})

      log =
        info(fn ->
          ask(claude, model: "claude-sonnet-5-6")
          served([start, block, text, delta, stop])
          assert_receive {:answer, {:ok, _answer}}
        end)

      assert log =~ "Searches of the web: 2. Model: claude-sonnet-5-6."
      # 20 new tokens, 300 into the cache, 700 from it, 9 written, and one cent for each search.
      assert today(claude) == 20 * 2_000 + 300 * 4_000 + 700 * 100 + 9 * 10_000 + 2 * 10_000_000
    end

    # The API has no second one for the smallest Claude, and it refuses a request that asks for it.
    test "success: it asks for a second Claude, in case that this one declines, and the smallest has none",
         %{claude: claude} do
      for {model, header, second} <- [
            {"claude-opus-5-6", "server-side-fallback-2026-07-01", "default"},
            {"claude-sonnet-5-6", "server-side-fallback-2026-07-01", "default"},
            {"claude-haiku-5-5", nil, nil}
          ] do
        ask(claude, model: model)
        %{headers: headers, body: body} = served(Server.says("Yes."))
        assert {model, headers["anthropic-beta"], body["fallbacks"]} == {model, header, second}
        assert_receive {:answer, {:ok, _answer}}
      end
    end

    test "success: the log and the sum of the day count the one that took over", %{claude: claude} do
      takes_over = %{
        type: "fallback",
        from: %{model: "claude-opus-5-6"},
        to: %{model: "claude-opus-5"},
        trigger: %{type: "refusal", category: "cyber"}
      }

      [start, block, text, delta, stop] = Server.says("Yes.")

      tries = [
        %{type: "message", model: "claude-opus-5-6", input_tokens: 20, output_tokens: 0},
        %{type: "fallback_message", model: "claude-opus-5", input_tokens: 20, output_tokens: 9}
      ]

      events = [
        start,
        %{type: "content_block_start", index: 0, content_block: takes_over},
        %{block | index: 1},
        %{text | index: 1},
        put_in(delta.usage[:iterations], tries),
        stop
      ]

      log =
        info(fn ->
          ask(claude)
          served(events)

          assert_receive {:answer,
                          {:ok, %{content: [%{"type" => "fallback"}, %{"text" => "Yes."}]}}}
        end)

      assert log =~ "Model: claude-opus-5, because claude-opus-5-6 declined. It cost US$0.0004"
      assert today(claude) == 20 * 4_000 + 20 * 5_000 + 9 * 25_000
    end

    test "success: it can ask another Claude, and that one has its own price", %{claude: claude} do
      log =
        info(fn ->
          ask(claude, model: "claude-haiku-5-5")
          assert %{body: %{"model" => "claude-haiku-5-5"}} = served(Server.says("Yes."))
          assert_receive {:answer, {:ok, _answer}}
        end)

      # 20 tokens are new, 300 go into the cache, 700 come from it, and Claude writes 9.
      assert today(claude) == 20 * 100 + 300 * 200 + 700 * 10 + 9 * 500
      assert log =~ "Model: claude-haiku-5-5. It cost US$0.0001"
    end

    test "success: each piece of the text comes as soon as the API has said it", %{claude: claude} do
      ask(claude)
      assert_receive {:request, server, _request}
      [start, block, first, delta, stop] = Server.says("Es wird ")
      :ok = Server.stream(server, [start, block, first])
      hears(server, "Es wird ")
      :ok = Server.stream(server, [Server.piece("lauter.")])
      assert_receive {:told, "lauter."}
      refute_received {:answer, _too_soon}
      :ok = Server.stream(server, [delta, stop])

      assert_receive {:answer,
                      {:ok,
                       %{
                         stop_reason: "end_turn",
                         content: [%{"type" => "text", "text" => "Es wird lauter."}]
                       }}}
    end

    test "failure: with no key it asks nobody", %{claude: claude} do
      refute Api.there?(key: fn -> {:error, :no_key} end)
      ask(claude, key: fn -> {:error, :no_key} end)
      assert_receive {:answer, {:error, :no_key}}
      refute_received {:request, _server, _request}
    end

    test "invariant: the log says what the answer cost, and nothing that anybody said", %{
      claude: claude
    } do
      log =
        info(fn ->
          ask(claude)
          served(Server.says("Es wird lauter."))
          assert_receive {:answer, {:ok, _answer}}
        end)

      assert log =~
               ~r/in \d+ ms, with its first word after \d+ ms \(end_turn\)/

      assert log =~
               "Tokens in: 20 new, 300 into its cache, 700 from its cache. Tokens out: 9. " <>
                 "Model: claude-opus-5-6. It cost US$0.0028, and today US$0.0028 in all"

      for secret <- [@key, "lauter", "Lauter", "remote control"], do: refute(log =~ secret)
    end
  end

  # An answer of the server costs 20 * 4,000 + 300 * 8,000 + 700 * 200 for what it reads, and 9 * 20,000 for its words.
  describe "what Claude costs" do
    test "success: the sum of the day grows with each answer", %{claude: claude} do
      for sum <- [2_800_000, 5_600_000] do
        ask(claude)
        served(Server.says("Yes."))
        assert_receive {:answer, {:ok, _answer}}
        assert today(claude) == sum
      end
    end

    test "success: an answer that the chat stops counts too, up to its last word", %{
      claude: claude
    } do
      asker = ask(claude)
      assert_receive {:request, server, _request}
      :ok = Server.stream(server, Enum.take(Server.says("Once upon"), 3))
      hears(server, "Once upon")
      Process.exit(asker, :kill)
      assert Server.gone?(server)
      # Nobody knows the exact number of tokens in nine letters.
      assert_in_delta today(claude), 2_620_000 + 3 * 20_000, 20_000
    end

    test "success: at the end, the count of the API replaces the one of Orac", %{claude: claude} do
      ask(claude)
      assert_receive {:request, server, _request}
      story = String.duplicate("Once upon a time. ", 20)
      [start, block, piece, delta, stop] = Server.says(story)
      :ok = Server.stream(server, [start, block, piece])
      hears(server, story)
      assert today(claude) > 2_800_000
      :ok = Server.stream(server, [delta, stop])
      assert_receive {:answer, {:ok, _answer}}
      assert today(claude) == 2_800_000
    end

    @tag :capture_log
    test "failure: at the limit no request goes out, and an answer that has begun goes on to its end",
         %{claude: claude} do
      below_one_answer = [limit: fn -> 0.0028 end]
      ask(claude, below_one_answer)
      served(Server.says("Yes."))
      assert_receive {:answer, {:ok, %{stop_reason: "end_turn"}}}

      ask(claude, below_one_answer)
      assert_receive {:answer, {:error, :limit}}
      refute_received {:request, _server, _request}
    end

    @tag :capture_log
    test "failure: with 0 for the limit, no request goes out at all", %{claude: claude} do
      ask(claude, limit: fn -> 0.0 end)
      assert_receive {:answer, {:error, :limit}}
      refute_received {:request, _server, _request}
    end

    @tag :capture_log
    test "failure: a new try costs money again, so it does not go past the limit", %{
      claude: claude
    } do
      ask(claude, limit: fn -> 0.0001 end)
      assert_receive {:request, server, _request}
      [start, block | _words] = Server.says("Yes.")
      :ok = Server.stream(server, [start, block, @overloaded])
      :ok = Server.finish(server)
      assert_receive {:answer, {:error, :limit}}
      refute_received {:request, _server, _again}
    end

    @tag :capture_log
    test "success: after midnight, a request goes out again", %{claude: claude, day: day} do
      :ok = Spending.add(claude[:spending], Prices.of_dollars(2))
      ask(claude)
      assert_receive {:answer, {:error, :limit}}

      Agent.update(day, &Date.add(&1, 1))
      ask(claude)
      served(Server.says("Yes."))
      assert_receive {:answer, {:ok, _answer}}
    end

    @tag :capture_log
    test "invariant: many chats at the same moment pass the limit by one answer at most", %{
      claude: claude
    } do
      ask(claude)
      served(longest_answer())
      assert_receive {:answer, {:ok, _answer}}
      one = today(claude)
      limit = 5 * one

      asked = for _n <- 1..50, do: ask(claude, limit: fn -> limit / Prices.of_dollars(1) end)
      {out, held} = asked |> Enum.map(&what_comes/1) |> Enum.split_with(&is_pid/1)
      assert Enum.uniq(held) == [{:error, :busy}]

      for server <- out do
        :ok = Server.stream(server, longest_answer())
        :ok = Server.finish(server)
        assert_receive {:answer, {:ok, _answer}}
      end

      assert today(claude) in (limit - one)..(limit + one)
    end

    # The person at the other tab waits a moment, and hears nothing of a limit.
    @tag :capture_log
    test "success: a request waits until the answers on their way leave enough", %{claude: claude} do
      test = self()

      limit = fn ->
        send(test, {:looks, self()})
        receive do: (:now -> 0.1)
      end

      ask(claude)
      assert_receive {:request, first, _request}
      ask(claude, limit: limit)
      assert_receive {:looks, second}
      send(second, :now)
      assert_receive {:looks, ^second}
      refute_received {:request, _server, _request}

      :ok = Server.stream(first, Server.says("Yes."))
      :ok = Server.finish(first)
      assert_receive {:answer, {:ok, _answer}}
      send(second, :now)
      served(Server.says("Yes."))
      assert_receive {:answer, {:ok, _answer}}
    end

    # Each search costs money, and so do the pages that it brings. A request with no search would leave enough here.
    @tag :capture_log
    test "success: what the searches of a request can cost is set aside too", %{claude: claude} do
      search = %{type: "web_search_20260318", name: "web_search", max_uses: 3}
      ask(claude, request: %{@request | tools: [search]})
      assert_receive {:request, _server, _request}
      ask(claude, limit: fn -> 0.3 end)
      assert_receive {:answer, {:error, :busy}}
    end

    test "success: a request that the chat stops before its first word costs its text", %{
      claude: claude
    } do
      asker = ask(claude)
      assert_receive {:request, server, %{body: body}}
      Process.exit(asker, :kill)
      assert Server.gone?(server)
      assert today(claude) == price_of_text(body)
    end

    # The API has shown that it is there, and has not said yet what it counts. It goes out three times.
    test "success: so does each try that falls silent before its first word", %{claude: claude} do
      asker = ask(claude)
      assert_receive {:request, _server, _request}
      Process.exit(asker, :kill)
      text = today(claude)
      ask(claude, timing: [silence: 50, again: 0])
      assert pinged() == {:error, :no_internet}
      assert today(claude) == 4 * text
    end

    # An answer could cost more than this limit, and the first try is over.
    test "success: a request that goes out again does not wait for itself", %{claude: claude} do
      ask(claude, limit: fn -> 0.1 end)
      assert_receive {:request, server, _request}
      :ok = Server.refuse(server, 529, %{type: "overloaded_error", message: "Overloaded"})
      served(Server.says("Yes."))
      assert_receive {:answer, {:ok, _answer}}
    end

    test "failure: the log says that Claude is at its limit", %{claude: claude} do
      :ok = Spending.add(claude[:spending], 2_013_249_000)

      log =
        capture_log(fn ->
          ask(claude)
          assert_receive {:answer, {:error, :limit}}
        end)

      assert log =~ "it has cost US$2.0132 today, and the limit is US$2.0000"
    end
  end

  describe "a request that the API refuses" do
    @describetag :capture_log

    test "failure: the chat hears why, and the same request does not go out again", %{
      claude: claude
    } do
      for {status, error, trouble} <- [
            {401, %{type: "authentication_error", message: "invalid x-api-key"}, :no_key},
            {403, %{type: "permission_error", message: "Your key cannot use this model"},
             :no_key},
            {400, %{type: "invalid_request_error", message: @needs_a_workspace}, :no_key},
            {402, %{type: "billing_error", message: "Add a card"}, :no_money},
            {400,
             %{
               type: "invalid_request_error",
               message: "Your credit balance is too low to access the API"
             }, :no_money},
            {400,
             %{
               type: "invalid_request_error",
               message: "You have reached your specified API usage limits."
             }, :no_money},
            {429,
             %{
               type: "rate_limit_error",
               message: "This month is over",
               details: %{error_code: "enforced_spend_limit_reached"}
             }, :no_money},
            {413, %{type: "request_too_large", message: "Too large"}, :too_much},
            {400, %{type: "invalid_request_error", message: "messages: wrong", details: nil},
             :other}
          ] do
        ask(claude)
        assert_receive {:request, server, _request}
        :ok = Server.refuse(server, status, error)
        assert_receive {:answer, answer}
        assert {status, error.type, answer} == {status, error.type, {:error, trouble}}
        refute_received {:request, _server, _again}
        assert today(claude) == 0
      end
    end

    test "failure: with a key for a whole organization, the log says that it needs a workspace",
         %{claude: claude} do
      log =
        capture_log(fn ->
          ask(claude)
          assert_receive {:request, server, _request}
          error = %{type: "invalid_request_error", message: @needs_a_workspace}
          :ok = Server.refuse(server, 400, error)
          assert_receive {:answer, {:error, :no_key}}
        end)

      assert log =~ "use an API key that is scoped to a workspace"
      refute log =~ @key
    end

    test "failure: so it hears of an answer that is no error of the API, eg of a machine between",
         %{
           claude: claude
         } do
      for error <- ["Bad", ["Bad"], nil, {:page, "<html><h1>Bad Request</h1></html>"}] do
        ask(claude)
        assert_receive {:request, server, _request}
        :ok = Server.refuse(server, 400, error)
        assert_receive {:answer, {:error, :other}}
      end
    end

    test "success: a fault that can pass gets two more tries", %{claude: claude} do
      for {status, says} <- @busy do
        ask(claude)

        for _try <- 1..2 do
          assert_receive {:request, server, _request}
          :ok = Server.refuse(server, status, says)
        end

        served(Server.says("Yes."))
        assert_receive {:answer, {:ok, %{stop_reason: "end_turn"}}}
        assert_receive {:told, "Yes."}
      end
    end

    test "failure: and no more than that", %{claude: claude} do
      ask(claude)

      for _try <- 1..3 do
        assert_receive {:request, server, _request}
        :ok = Server.refuse(server, 529, %{type: "overloaded_error", message: "Overloaded"})
      end

      assert_receive {:answer, {:error, :other}}
      refute_received {:request, _server, _a_fourth}
    end

    # Without a word of the API, the pause would be longer than this test can be.
    test "success: the new try comes after the pause that the API asks for", %{claude: claude} do
      ask(claude, timing: [again: 3_600_000])
      assert_receive {:request, server, _request}
      :ok = Server.refuse(server, 529, %{type: "overloaded_error"}, [{"retry-after", "0"}])
      served(Server.says("Yes."))
      assert_receive {:answer, {:ok, _answer}}
    end

    # After a 503, Erlang's client can wait by itself, and nobody hears of it.
    test "failure: there is no new try where the API says so, or when it wants a long pause", %{
      claude: claude
    } do
      for {status, header} <- [
            {529, {"x-should-retry", "false"}},
            {529, {"retry-after", "6"}},
            {503, {"retry-after", "6"}}
          ] do
        ask(claude)
        assert_receive {:request, server, _request}
        :ok = Server.refuse(server, status, %{type: "overloaded_error"}, [header])
        assert_receive {:answer, {:error, :other}}
        refute_received {:request, _server, _again}
      end
    end

    test "invariant: the key goes to no other address, also when the server names one", %{
      claude: claude
    } do
      ask(claude)
      assert_receive {:request, server, _request}
      :ok = Server.refuse(server, 307, %{type: "moved"}, [{"location", claude[:url]}])
      assert_receive {:answer, {:error, :other}}
      refute_received {:request, _server, _again}
    end
  end

  describe "an answer that breaks off" do
    @describetag :capture_log

    test "success: before the first word, the request goes out again", %{claude: claude} do
      ask(claude)
      [start, block | _words] = Server.says("Yes.")
      assert_receive {:request, first, _request}
      :ok = Server.stream(first, [start, block, @overloaded])
      Server.finish(first)
      assert_receive {:request, second, _request}
      :ok = Server.stream(second, [start, block])
      :ok = Server.hang_up(second)
      served(Server.says("Yes."))
      assert_receive {:answer, {:ok, _answer}}
    end

    test "failure: after the first word it does not, because the page has that word already", %{
      claude: claude
    } do
      for {break_off, trouble} <- [
            {&Server.stream(&1, [@overloaded]), :other},
            {&Server.finish/1, :no_internet},
            {&Server.hang_up/1, :no_internet}
          ] do
        ask(claude)
        assert_receive {:request, server, _request}
        :ok = Server.stream(server, Enum.take(Server.says("Ye"), 3))
        hears(server, "Ye")
        :ok = break_off.(server)
        assert_receive {:answer, {:error, ^trouble}}
        refute_received {:request, _server, _again}
      end
    end

    # The test itself asks here. So it is still there afterwards, and only the link can end a request. On a busy
    # machine, a request can be over before the server has read it. So the log counts them.
    test "failure: with no word for too long, the link hangs up and asks again, three times in all",
         %{claude: claude} do
      opts = opts(claude, timing: [silence: 50, again: 0])

      log =
        capture_log(fn ->
          assert Api.answer(@request, &send(self(), {:told, &1}), opts) == {:error, :no_internet}
        end)

      assert [_before, _once, _twice, _three_times] = String.split(log, "Claude: :silence")
      for server <- asked(), do: assert(Server.gone?(server))
    end

    test "invariant: a request ends with the process that asked, so that it costs no more", %{
      claude: claude
    } do
      asker = ask(claude)
      assert_receive {:request, server, _request}
      :ok = Server.stream(server, Enum.take(Server.says("Once upon"), 3))
      hears(server, "Once upon")
      Process.exit(asker, :kill)
      assert Server.gone?(server)
    end

    test "failure: where nobody answers, there is no internet", %{claude: claude} do
      ask(claude, url: "http://127.0.0.1:1/v1/messages")
      assert_receive {:answer, {:error, :no_internet}}
      assert today(claude) == 0
    end

    # A name that ends like this never has an address (RFC 2606). A pause here would be longer than this test can be.
    test "success: after a lookup that failed, the next try does not wait", %{claude: claude} do
      log =
        capture_log(fn ->
          ask(claude, url: "http://claude.invalid/v1/messages", timing: [again: 3_600_000])
          assert_receive {:answer, {:error, :no_internet}}
        end)

      assert [_before, _once, _twice, _three_times] = String.split(log, ":nxdomain")
    end
  end

  # Asks in a process of its own, as the chat does. The test gets each piece, and then the answer.
  defp ask(claude, more \\ []) do
    {request, more} = Keyword.pop(more, :request, @request)
    {test, opts} = {self(), opts(claude, more)}
    spawn(fn -> send(test, {:answer, Api.answer(request, &send(test, {:told, &1}), opts)}) end)
  end

  defp opts(claude, more) do
    [key: fn -> {:ok, @key} end, limit: fn -> 2.0 end, timing: [again: 0]]
    |> Keyword.merge(claude)
    |> Keyword.merge(more)
  end

  defp today(claude), do: Spending.today(claude[:spending])

  defp price_of_text(body) do
    tokens = body |> Jason.encode!() |> byte_size() |> Stream.tokens()
    Prices.of(body["model"], %{"cache_creation_input_tokens" => tokens})
  end

  # The next request at the server, or the next answer that needed none.
  defp what_comes(_asker) do
    receive do
      {:request, server, _request} -> server
      {:answer, answer} -> answer
    after
      TestClock.patience() -> flunk("Nothing came")
    end
  end

  # It costs as much as an answer can.
  defp longest_answer do
    [start, block, piece, delta, stop] = Server.says("A long letter.")
    [start, block, piece, put_in(delta.usage.output_tokens, @longest_answer), stop]
  end

  # What the link writes into the log.
  defp info(work) do
    log_from(Api, :info)
    capture_log([level: :info], work)
  end

  # Answers the next request with these events. Gives the request.
  defp served(events) do
    assert_receive {:request, server, request}
    :ok = Server.stream(server, events)
    :ok = Server.finish(server)
    request
  end

  # The servers of all requests that have come until now.
  defp asked do
    receive do
      {:request, server, _request} -> [server | asked()]
    after
      0 -> []
    end
  end

  # The answer to a request whose servers give only two signs of life each.
  defp pinged do
    receive do
      {:answer, answer} ->
        answer

      {:request, server, _request} ->
        for _sign <- 1..2, do: Server.stream(server, [%{type: "ping"}])
        pinged()
    end
  end

  # Waits for a piece of the text. The client of Erlang can hold the first bytes of an answer back until more come. So
  # the server sends a sign of life meanwhile, as the real one does every few seconds.
  defp hears(server, text) do
    receive do
      {:told, ^text} -> :ok
    after
      10 ->
        :ok = Server.stream(server, [%{type: "ping"}])
        hears(server, text)
    end
  end
end
