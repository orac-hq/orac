defmodule Orac.Claude.ApiTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.Claude.Api
  alias Orac.ClaudeServer, as: Server

  @key "sk-ant-api03-not-a-real-one"
  @request %{
    system: "You are a remote control.",
    tools: [%{name: "look", description: "Looks.", input_schema: %{type: "object"}}],
    messages: [%{role: "user", content: [%{type: "text", text: "Lauter, für mich"}]}]
  }

  # A server that is busy says one of these, and it can answer a moment later.
  @busy [
    {429, "rate_limit_error"},
    {500, "api_error"},
    {504, "timeout_error"},
    {529, "overloaded_error"}
  ]

  setup do
    %{url: Server.start()}
  end

  describe "a request" do
    test "success: it asks as the API wants it, with the key in its header alone", %{url: url} do
      ask(url)
      %{headers: headers, body: body} = served(Server.says("Yes."))

      assert %{
               "x-api-key" => @key,
               "anthropic-version" => "2026-10-21",
               "content-type" => "application/json"
             } = headers

      assert body == %{
               "model" => "claude-opus-5-6",
               "max_tokens" => 4_000,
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
               "cache_control" => %{"type" => "ephemeral", "ttl" => "1h"}
             }
    end

    test "success: each piece of the text comes as soon as the API has said it", %{url: url} do
      ask(url)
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

    test "failure: with no key it asks nobody", %{url: url} do
      ask(url, key: fn -> {:error, :no_key} end)
      assert_receive {:answer, {:error, :no_key}}
      refute_received {:request, _server, _request}
    end

    test "invariant: the log says what the answer cost, and nothing that anybody said", %{
      url: url
    } do
      # The tests keep the log to warnings.
      Logger.put_module_level(Api, :info)
      on_exit(fn -> Logger.delete_module_level(Api) end)

      log =
        capture_log([level: :info], fn ->
          ask(url)
          served(Server.says("Es wird lauter."))
          assert_receive {:answer, {:ok, _answer}}
        end)

      assert log =~
               ~r/in \d+ ms, with its first word after \d+ ms \(end_turn\)/

      assert log =~
               "Tokens in: 20 new, 300 into its cache, 700 from its cache. Tokens out: 9"

      for secret <- [@key, "lauter", "Lauter", "remote control"], do: refute(log =~ secret)
    end
  end

  describe "a request that the API refuses" do
    @describetag :capture_log

    test "failure: the chat hears why, and the same request does not go out again", %{url: url} do
      for {status, error, trouble} <- [
            {401, %{type: "authentication_error", message: "invalid x-api-key"}, :no_key},
            {403, %{type: "permission_error", message: "Your key cannot use this model"},
             :no_key},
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
        ask(url)
        assert_receive {:request, server, _request}
        :ok = Server.refuse(server, status, error)
        assert_receive {:answer, answer}
        assert {status, error.type, answer} == {status, error.type, {:error, trouble}}
        refute_received {:request, _server, _again}
      end
    end

    test "failure: so it hears of an answer that is no error of the API, eg of a machine between",
         %{
           url: url
         } do
      for error <- ["Bad", ["Bad"], nil] do
        ask(url)
        assert_receive {:request, server, _request}
        :ok = Server.refuse(server, 400, error)
        assert_receive {:answer, {:error, :other}}
      end
    end

    test "success: a fault that can pass gets two more tries", %{url: url} do
      for {status, type} <- @busy do
        ask(url)

        for _try <- 1..2 do
          assert_receive {:request, server, _request}
          :ok = Server.refuse(server, status, %{type: type, message: "Busy"})
        end

        served(Server.says("Yes."))
        assert_receive {:answer, {:ok, %{stop_reason: "end_turn"}}}
        assert_receive {:told, "Yes."}
      end
    end

    test "failure: and no more than that", %{url: url} do
      ask(url)

      for _try <- 1..3 do
        assert_receive {:request, server, _request}
        :ok = Server.refuse(server, 529, %{type: "overloaded_error", message: "Overloaded"})
      end

      assert_receive {:answer, {:error, :other}}
      refute_received {:request, _server, _a_fourth}
    end

    test "failure: there is no new try where the API says so, or when it wants a long pause", %{
      url: url
    } do
      for headers <- [[{"x-should-retry", "false"}], [{"retry-after", "6"}]] do
        ask(url)
        assert_receive {:request, server, _request}
        :ok = Server.refuse(server, 529, %{type: "overloaded_error", message: "Busy"}, headers)
        assert_receive {:answer, {:error, :other}}
        refute_received {:request, _server, _again}
      end
    end

    test "invariant: the key goes to no other address, also when the server names one", %{
      url: url
    } do
      ask(url)
      assert_receive {:request, server, _request}
      :ok = Server.refuse(server, 307, %{type: "moved"}, [{"location", url}])
      assert_receive {:answer, {:error, :other}}
      refute_received {:request, _server, _again}
    end
  end

  describe "an answer that breaks off" do
    @describetag :capture_log

    test "success: before the first word, the request goes out again", %{url: url} do
      ask(url)
      [start, block | _words] = Server.says("Yes.")
      overloaded = %{type: "error", error: %{type: "overloaded_error", message: "Overloaded"}}

      assert_receive {:request, first, _request}
      :ok = Server.stream(first, [start, block, overloaded])
      Server.finish(first)
      assert_receive {:request, second, _request}
      :ok = Server.stream(second, [start, block])
      :ok = Server.hang_up(second)
      served(Server.says("Yes."))
      assert_receive {:answer, {:ok, _answer}}
    end

    test "failure: after the first word it does not, because the page has that word already", %{
      url: url
    } do
      overloaded = %{type: "error", error: %{type: "overloaded_error", message: "Overloaded"}}

      for {break_off, trouble} <- [
            {&Server.stream(&1, [overloaded]), :other},
            {&Server.finish/1, :no_internet},
            {&Server.hang_up/1, :no_internet}
          ] do
        ask(url)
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
         %{url: url} do
      opts = opts(url, timing: [silence: 50, again: 0])

      log =
        capture_log(fn ->
          assert Api.answer(@request, &send(self(), {:told, &1}), opts) == {:error, :no_internet}
        end)

      assert [_before, _once, _twice, _three_times] = String.split(log, "Claude: :silence")
      for server <- asked(), do: assert(Server.gone?(server))
    end

    test "invariant: a request ends with the process that asked, so that it costs no more", %{
      url: url
    } do
      asker = ask(url)
      assert_receive {:request, server, _request}
      :ok = Server.stream(server, Enum.take(Server.says("Once upon"), 3))
      hears(server, "Once upon")
      Process.exit(asker, :kill)
      assert Server.gone?(server)
    end

    test "failure: where nobody answers, there is no internet" do
      {:ok, socket} = :gen_tcp.listen(0, ip: :loopback)
      {:ok, port} = :inet.port(socket)
      :ok = :gen_tcp.close(socket)
      ask("http://127.0.0.1:#{port}/v1/messages")
      assert_receive {:answer, {:error, :no_internet}}
    end
  end

  # Asks in a process of its own, as the chat does. The test gets each piece, and then the answer.
  defp ask(url, more \\ []) do
    {test, opts} = {self(), opts(url, more)}
    spawn(fn -> send(test, {:answer, Api.answer(@request, &send(test, {:told, &1}), opts)}) end)
  end

  defp opts(url, more),
    do: Keyword.merge([url: url, key: fn -> {:ok, @key} end, timing: [again: 0]], more)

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
