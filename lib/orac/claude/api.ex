defmodule Orac.Claude.Api do
  @moduledoc """
  Asks Claude over the Messages API of Anthropic.

  There is no official library for Elixir, so this module speaks HTTP itself, with the client of Erlang. That one checks
  the certificate and the name of the server by default. `Orac.Claude.Stream` reads the answer while it comes.

  The key goes into one header of the request and nowhere else. It is read for each request, so a new key works at
  once, and no process keeps it.

  A request that fails goes out again, two times at most. That happens only for a fault that can pass, and only
  before the first word of the answer. After that, a second answer would begin in the middle of the first.

  No request goes out when Claude has cost as much today as it may (`Orac.Claude.Spending`, `Orac.Claude.Limit`), or when the answers
  that are on their way can cost the rest. An answer that has begun goes on to its end, so the sum of a day can pass the limit by some
  cents.

  The text of a request costs something from the moment that it goes out, also when the chat stops the request before its first word. A
  request that the API refuses costs nothing.

  Options:

  - `:model`: the Claude that answers (`Orac.Claude.Model`). With none, it is the one of the page.
  - `:url`: another address, for a test.
  - `:key`: a function that gives the key, as `Orac.Claude.Key.read/0` does.
  - `:limit`: a function that gives the limit of a day, as `Orac.Claude.Limit.of_a_day/0` does.
  - `:spending`: the process that has the sum of the day.
  - `:timing`: other values for the times, in milliseconds.
  """

  @behaviour Orac.Claude

  require Logger

  alias Orac.Claude.{Key, Limit, Model, Prices, Spending, Stream}

  @url "https://api.anthropic.com/v1/messages"
  @version "2026-10-21"

  # When Claude has to decline a message, the API asks a second one that fits (`Orac.Claude.Model.second?/1`).
  @second_header {~c"anthropic-beta", ~c"server-side-fallback-2026-07-01"}
  @second %{fallbacks: "default"}

  # The least of all. A remote control has to answer fast, and there is little to think about.
  @effort "low"

  # In tokens, with what Claude thinks. Most answers of the chat need some hundred, and a long letter some thousand.
  @longest_answer 8_000

  # In tokens too: the pages that one search of the web brings. In our tests, that was up to 22,000.
  @pages 22_000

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
      model = Keyword.get(opts, :model, Model.of_the_page())
      headers = if Model.second?(model), do: [@second_header | headers], else: headers
      body = body(request, model)

      ask(%{
        http: {url, headers, ~c"application/json", body},
        model: model,
        text:
          Prices.of(model, %{"cache_creation_input_tokens" => Stream.tokens(byte_size(body))}),
        longest: Prices.of(model, longest(request)),
        tell: tell,
        limit: Keyword.get(opts, :limit, &Limit.of_a_day/0),
        spending: Keyword.get(opts, :spending, Spending),
        timing: Map.merge(@timing, Map.new(opts[:timing] || [])),
        try: 1
      })
    end
  end

  @impl true
  def there?(opts) do
    case opts[:key] do
      nil -> Key.there?()
      read -> match?({:ok, _key}, read.())
    end
  end

  # The mark behind `system` is for a new chat, which begins with the same words. The other one is for the conversation.
  defp body(%{system: system, tools: tools, messages: messages} = request, model) do
    second = if Model.second?(model), do: @second, else: %{}
    keep = if request[:once?], do: %{}, else: %{cache_control: @keep}

    %{
      model: model,
      max_tokens: @longest_answer,
      stream: true,
      system: [Map.merge(%{type: "text", text: system}, keep)],
      tools: tools,
      messages: messages,
      output_config: %{effort: @effort}
    }
    |> Map.merge(keep)
    |> Map.merge(second)
    |> Jason.encode!()
  end

  # The dearest answer to this request, as the API would count it.
  defp longest(%{tools: tools}) do
    searches = Enum.sum(for %{max_uses: searches} <- tools, do: searches)

    %{
      "input_tokens" => searches * @pages,
      "output_tokens" => @longest_answer,
      "server_tool_use" => %{"web_search_requests" => searches}
    }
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

  # Every request goes past here, because each one costs money.
  defp ask_once(asked) do
    limit = Prices.of_dollars(asked.limit.())

    case Spending.begin(asked.spending, asked.text, asked.longest, limit) do
      :ok ->
        outcome = send_out(asked)
        :ok = Spending.done(asked.spending)
        outcome

      {:limit, today, _aside} ->
        no_request("it has cost #{Prices.words(today)} today", limit)
        {:error, :limit}

      # Most of them end after some seconds.
      {:others, today, aside} ->
        others = "the answers on their way can cost #{Prices.words(aside)} more"
        no_request("it has cost #{Prices.words(today)} today, #{others}", limit)
        {:again, :busy, 4 * asked.timing.again}
    end
  end

  defp no_request(why, limit),
    do: Logger.warning("No request to Claude: #{why}, and the limit is #{Prices.words(limit)}")

  # The client of Erlang has a way of its own to try again. It is off, because it waits as long as the API says. It also
  # follows a server to another address, and that is off too: the key must not go there.
  defp send_out(%{http: http, timing: timing} = asked) do
    http_options = [connect_timeout: timing.connect, autoretry: 0, autoredirect: false]
    options = [sync: false, stream: :self, body_format: :binary]
    so_far = %{since: now(), first: nil, cost: asked.text}

    case :httpc.request(:post, http, http_options, options) do
      {:ok, id} ->
        stop_with_me(id)
        hear(asked, id, Stream.new(), so_far)

      {:error, reason} ->
        costs(asked, 0, so_far)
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
        costs(asked, 0, so_far)
        refused(status, headers, body)

      # Without a connection, nothing has gone out.
      {:http, {^id, {:error, {:failed_connect, _why} = reason}}} ->
        costs(asked, 0, so_far)
        lost(reason, so_far.first)

      {:http, {^id, {:error, reason}}} ->
        lost(reason, so_far.first)
    after
      asked.timing.silence ->
        :httpc.cancel_request(id)
        lost(:silence, so_far.first)
    end
  end

  defp take(asked, id, {pieces, stream}, so_far) do
    so_far = count(asked, stream, so_far)
    Enum.each(pieces, asked.tell)
    text? = Enum.any?(pieces, &(&1 != ""))
    so_far = if text?, do: %{so_far | first: so_far.first || now()}, else: so_far

    case Stream.result(stream) do
      nil ->
        hear(asked, id, stream, so_far)

      {:ok, answer} ->
        log(asked, answer, stream, so_far)
        {:ok, answer}

      {:error, error} ->
        :httpc.cancel_request(id)
        Logger.warning("Claude broke off: #{words(error)}")
        or_again(trouble(200, error), nil, so_far.first)
    end
  end

  # The chat can end this process in the middle of an answer. So the sum of the day grows with each piece of it. Until the API has said
  # what it has read, the sum has the cost of the text.
  defp count(asked, stream, so_far) do
    case Stream.usage(stream) do
      nothing when nothing == %{} -> so_far
      usage -> costs(asked, Prices.of(Stream.second(stream) || asked.model, usage), so_far)
    end
  end

  defp costs(asked, cost, %{cost: before} = so_far) do
    if cost != before, do: Spending.add(asked.spending, cost - before)
    %{so_far | cost: cost}
  end

  # What it cost, and nothing of what anybody said.
  defp log(asked, answer, stream, %{since: since, first: first, cost: cost}) do
    usage = Stream.usage(stream)

    [new, written, read, out] =
      for name <- ~w(input cache_creation_input cache_read_input output),
          do: usage["#{name}_tokens"] || 0

    searches = get_in(usage, ["server_tool_use", "web_search_requests"]) || 0
    word = if first, do: "with its first word after #{first - since} ms", else: "with no word"
    second = Stream.second(stream)
    model = if second, do: "#{second}, because #{asked.model} declined", else: asked.model

    Logger.info(
      "Claude answered in #{now() - since} ms, #{word} (#{answer.stop_reason}). Tokens in: #{new} new, " <>
        "#{written} into its cache, #{read} from its cache. Tokens out: #{out}. " <>
        if(searches > 0, do: "Searches of the web: #{searches}. ", else: "") <>
        "Model: #{model}. " <>
        "It cost #{Prices.words(cost)}, and today #{Prices.words(Spending.today(asked.spending))} in all"
    )
  end

  defp lost(reason, first) do
    Logger.warning("No answer of Claude: #{inspect(reason)}")
    or_again(:no_internet, if(no_address?(reason), do: 0), first)
  end

  # A home router can lose the question for an address now and then. It has the answer by the next moment, and no request has
  # gone out, so there is nothing to wait for.
  defp no_address?({:failed_connect, details}),
    do: Enum.any?(details, &match?({_family, _options, :nxdomain}, &1))

  defp no_address?(_reason), do: false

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
      # A key for a whole organization needs a header that names a workspace, and Orac does not know any.
      (error["message"] || "") =~ "anthropic-workspace-id" -> :no_key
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
