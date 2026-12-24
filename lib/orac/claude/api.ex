defmodule Orac.Claude.Api do
  @moduledoc """
  Asks Claude over the Messages API of Anthropic.

  There is no official library for Elixir, so this module speaks HTTP itself, with the client of Erlang. That one checks
  the certificate and the name of the server by default. `Orac.Claude.Stream` reads the answer while it comes.

  The key goes into one header of the request and nowhere else. It is read for each request, so a new key works at
  once, and no process keeps it.

  A request that fails goes out again, two times at most. That happens only for a fault that can pass, and only
  before the first word of the answer. After that, a second answer would begin in the middle of the first.

  Options:

  - `:url`: another address, for a test.
  - `:key`: a function that gives the key, as `Orac.Claude.Key.read/0` does.
  - `:timing`: other values for the times, in milliseconds.
  """

  @behaviour Orac.Claude

  require Logger

  alias Orac.Claude.{Key, Stream}

  @url "https://api.anthropic.com/v1/messages"
  @version "2026-10-21"
  @model "claude-opus-5-6"

  # The least of all. A remote control has to answer fast, and there is little to think about.
  @effort "low"

  # In tokens, with what Claude thinks. An answer of the chat needs some hundred.
  @longest_answer 4_000

  # The API keeps what comes before such a mark in its cache, and the next request then costs much less. One hour costs
  # more at first than five minutes, but a remote control gets its messages here and there in an evening. A chat lives
  # for one hour after its last use too, so a long one is never written into the cache again.
  @keep %{type: "ephemeral", ttl: "1h"}

  # In milliseconds. `silence` is the longest time with no word from the API. It sends a sign of life every few
  # seconds. The first pause before a new try is `again`, and the next one is twice as long.
  @timing %{connect: 5_000, silence: 30_000, again: 500}
  @tries 3

  # The API can say how long to wait. A person does not wait longer than this for a remote control.
  @longest_pause 5_000

  @impl true
  def answer(request, tell, opts) do
    with {:ok, key} <- Keyword.get(opts, :key, &Key.read/0).() do
      # Each request has a connection of its own. When a connection that brought an answer before breaks in the middle
      # of the next one, the client of Erlang says nothing: it sends the request again by itself.
      headers = [
        {~c"x-api-key", String.to_charlist(key)},
        {~c"anthropic-version", ~c"#{@version}"},
        {~c"connection", ~c"close"}
      ]

      url = String.to_charlist(Keyword.get(opts, :url, @url))

      ask(%{
        http: {url, headers, ~c"application/json", body(request)},
        tell: tell,
        timing: Map.merge(@timing, Map.new(opts[:timing] || [])),
        try: 1
      })
    end
  end

  # The mark behind `system` is for a new chat, which begins with the same words. The other one is for the conversation.
  defp body(%{system: system, tools: tools, messages: messages}) do
    Jason.encode!(%{
      model: @model,
      max_tokens: @longest_answer,
      stream: true,
      system: [%{type: "text", text: system, cache_control: @keep}],
      tools: tools,
      messages: messages,
      output_config: %{effort: @effort},
      cache_control: @keep
    })
  end

  defp ask(%{try: try, timing: timing} = asked) do
    case ask_once(asked) do
      {:again, _trouble, pause} when try < @tries ->
        :timer.sleep(pause || timing.again * 2 ** (try - 1))
        ask(%{asked | try: try + 1})

      {:again, trouble, _pause} ->
        {:error, trouble}

      answer_or_error ->
        answer_or_error
    end
  end

  # The client of Erlang has a way of its own to try again. It is off, because it waits as long as the API says. It also
  # follows a server to another address, and that is off too: the key must not go there.
  defp ask_once(%{http: http, timing: timing} = asked) do
    http_options = [connect_timeout: timing.connect, autoretry: 0, autoredirect: false]
    options = [sync: false, stream: :self, body_format: :binary]

    case :httpc.request(:post, http, http_options, options) do
      {:ok, id} ->
        stop_with_me(id)
        hear(asked, id, Stream.new(), %{since: now(), first: nil})

      {:error, reason} ->
        lost(reason, nil)
    end
  end

  # The chat can end this process at any time. The request must end with it, because each word of Claude costs money.
  defp stop_with_me(id) do
    me = self()

    spawn(fn ->
      ref = Process.monitor(me)

      receive do
        {:DOWN, ^ref, :process, ^me, _reason} -> :httpc.cancel_request(id)
      end
    end)
  end

  defp hear(asked, id, stream, so_far) do
    receive do
      {:http, {^id, :stream_start, _headers}} ->
        hear(asked, id, stream, so_far)

      {:http, {^id, :stream, bytes}} ->
        take(asked, id, Stream.add(stream, bytes), so_far)

      {:http, {^id, :stream_end, _headers}} ->
        lost(:ended_too_soon, so_far.first)

      {:http, {^id, {{_version, status, _phrase}, headers, body}}} ->
        refused(status, headers, body)

      {:http, {^id, {:error, reason}}} ->
        lost(reason, so_far.first)
    after
      asked.timing.silence ->
        :httpc.cancel_request(id)
        lost(:silence, so_far.first)
    end
  end

  defp take(asked, id, {pieces, stream}, so_far) do
    Enum.each(pieces, asked.tell)
    so_far = if pieces == [], do: so_far, else: %{so_far | first: so_far.first || now()}

    case Stream.result(stream) do
      nil ->
        hear(asked, id, stream, so_far)

      {:ok, answer} ->
        log(answer, Stream.usage(stream), so_far)
        {:ok, answer}

      {:error, error} ->
        :httpc.cancel_request(id)
        Logger.warning("Claude broke off: #{words(error)}")
        or_again(trouble(200, error), nil, so_far.first)
    end
  end

  # What it cost, and nothing of what anybody said. Each of the four kinds of tokens has a price of its own.
  defp log(answer, usage, %{since: since, first: first}) do
    [new, written, read, out] =
      for name <- ~w(input cache_creation_input cache_read_input output),
          do: usage["#{name}_tokens"] || 0

    word = if first, do: "with its first word after #{first - since} ms", else: "with no word"

    Logger.info(
      "Claude answered in #{now() - since} ms, #{word} (#{answer.stop_reason}). Tokens in: #{new} new, " <>
        "#{written} into its cache, #{read} from its cache. Tokens out: #{out}"
    )
  end

  defp lost(reason, first) do
    Logger.warning("No answer of Claude: #{inspect(reason)}")
    or_again(:no_internet, nil, first)
  end

  defp refused(status, headers, body) do
    error = error(Jason.decode(body))
    id = header(headers, ~c"request-id")
    Logger.warning("Claude refused a request with #{status}: #{words(error)} (#{id})")

    trouble = trouble(status, error)
    pause = pause(header(headers, ~c"retry-after"))

    if passes?(status, header(headers, ~c"x-should-retry"), trouble) and
         (pause || 0) <= @longest_pause,
       do: or_again(trouble, pause, nil),
       else: {:error, trouble}
  end

  # After the first word it is too late for a new try.
  defp or_again(trouble, pause, nil), do: {:again, trouble, pause}
  defp or_again(trouble, _pause, _first_word), do: {:error, trouble}

  defp error({:ok, %{"error" => %{} = error}}), do: error
  defp error(_no_words_of_the_api), do: %{}

  defp words(error), do: "#{error["type"]}: #{error["message"]}"

  # An account can have no money left, or be at a limit that its owner or Anthropic has set. The API has no code
  # for the first one, and it can say so with the same status as for a request that is wrong.
  defp trouble(status, error) do
    code = is_map(error["details"]) and error["details"]["error_code"]

    cond do
      status == 402 or error["type"] == "billing_error" -> :no_money
      code == "enforced_spend_limit_reached" -> :no_money
      (error["message"] || "") =~ ~r/credit balance|(spend|usage) limit/i -> :no_money
      status in [401, 403] -> :no_key
      status == 413 -> :too_much
      true -> :other
    end
  end

  # Whether the same request can work a moment later.
  defp passes?(_status, _should_retry, :no_money), do: false
  defp passes?(_status, ~c"false", _trouble), do: false
  defp passes?(_status, ~c"true", _trouble), do: true
  defp passes?(status, _not_said, _trouble), do: status in [408, 409, 429] or status >= 500

  defp pause(nil), do: nil

  defp pause(seconds) do
    case Integer.parse(to_string(seconds)) do
      {seconds, _rest} -> seconds * 1_000
      :error -> nil
    end
  end

  defp header(headers, name) do
    case List.keyfind(headers, name, 0) do
      {_name, value} -> value
      nil -> nil
    end
  end

  defp now, do: System.monotonic_time(:millisecond)
end
