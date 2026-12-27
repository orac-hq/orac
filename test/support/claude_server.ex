defmodule Orac.ClaudeServer do
  @moduledoc """
  A small server that speaks the Messages API of Claude, for the tests of the link. The test says what it answers.

  The test gets `{:request, server, request}` for each request, with its headers and its body. Then it can:

  - `refuse/4`: answer with a status and an error, or with `{:page, html}`, as a machine between the two does;
  - `stream/2`: send events, the first ones with a status of 200, and `finish/1`: end that answer;
  - `hang_up/1`: end the connection in the middle;
  - `gone?/1`: wait until the link has hung up.
  """

  alias Orac.TestClock

  @doc "Starts the server for a test, and gives its address."
  def start do
    test = self()
    {:ok, listener} = :gen_tcp.listen(0, [:binary, ip: {127, 0, 0, 1}, active: false])
    {:ok, port} = :inet.port(listener)
    ExUnit.Callbacks.start_supervised!({Task, fn -> accept(listener, test) end})
    "http://127.0.0.1:#{port}/v1/messages"
  end

  @doc "The events of an answer that says this text."
  def says(text, reason \\ "end_turn") do
    [
      %{
        type: "message_start",
        message: %{
          usage: %{
            input_tokens: 20,
            cache_creation_input_tokens: 300,
            cache_read_input_tokens: 700
          }
        }
      },
      %{type: "content_block_start", index: 0, content_block: %{type: "text", text: ""}},
      piece(text),
      %{type: "message_delta", delta: %{stop_reason: reason}, usage: %{output_tokens: 9}},
      %{type: "message_stop"}
    ]
  end

  def piece(text),
    do: %{type: "content_block_delta", index: 0, delta: %{type: "text_delta", text: text}}

  def refuse(server, status, error, headers \\ []),
    do: order(server, {:refuse, status, error, headers})

  def stream(server, events), do: order(server, {:stream, events})
  def finish(server), do: order(server, :finish)
  def hang_up(server), do: order(server, :hang_up)
  def gone?(server), do: order(server, :gone?)

  # The server has done it when it answers.
  defp order(server, order) do
    ref = make_ref()
    send(server, {order, ref, self()})

    receive do
      {^ref, result} -> result
    after
      TestClock.patience() -> raise "The server did not answer"
    end
  end

  # The listener ends with the test.
  defp accept(listener, test) do
    with {:ok, socket} <- :gen_tcp.accept(listener) do
      server =
        spawn_link(fn ->
          receive do
            :go -> serve(socket, test)
          end
        end)

      :ok = :gen_tcp.controlling_process(socket, server)
      send(server, :go)
      accept(listener, test)
    end
  end

  # One connection can bring more than one request, until one of the two ends it.
  defp serve(socket, test) do
    with {:ok, headers} <- read_headers(socket, %{}) do
      {:ok, body} = :gen_tcp.recv(socket, String.to_integer(headers["content-length"]))
      send(test, {:request, self(), %{headers: headers, body: Jason.decode!(body)}})
      if answer(socket, false) == :done, do: serve(socket, test)
    end
  end

  defp read_headers(socket, headers) do
    :inet.setopts(socket, packet: :httph_bin)

    case :gen_tcp.recv(socket, 0) do
      {:ok, {:http_header, _length, name, _name, value}} ->
        read_headers(socket, Map.put(headers, String.downcase(to_string(name)), value))

      {:ok, :http_eoh} ->
        :ok = :inet.setopts(socket, packet: :raw)
        {:ok, headers}

      # The first line of a request is no header.
      {:ok, {:http_error, _first_line}} ->
        read_headers(socket, headers)

      {:error, _closed} ->
        :closed
    end
  end

  # Does what the test says, until the answer is complete (`:done`) or the connection has ended (`:closed`).
  defp answer(socket, begun?) do
    receive do
      {{:stream, events}, ref, test} ->
        head = if begun?, do: "", else: head(200, [{"transfer-encoding", "chunked"}])
        send(test, {ref, :gen_tcp.send(socket, head <> chunk(events))})
        answer(socket, true)

      {:finish, ref, test} ->
        send(test, {ref, :gen_tcp.send(socket, "0\r\n\r\n")})
        :done

      {{:refuse, status, error, headers}, ref, test} ->
        body = refusal(error)

        head =
          head(status, [{"content-length", byte_size(body)}, {"request-id", "req_1"} | headers])

        send(test, {ref, :gen_tcp.send(socket, head <> body)})
        :done

      {:hang_up, ref, test} ->
        send(test, {ref, :gen_tcp.close(socket)})
        :closed

      {:gone?, ref, test} ->
        send(test, {ref, match?({:error, _closed}, :gen_tcp.recv(socket, 0))})
        :closed
    end
  end

  defp refusal({:page, html}), do: html
  defp refusal(error), do: Jason.encode!(%{type: "error", error: error, request_id: "req_1"})

  defp head(status, headers) do
    lines = for {name, value} <- headers, do: "#{name}: #{value}\r\n"
    "HTTP/1.1 #{status} Words\r\n#{lines}\r\n"
  end

  defp chunk(events) do
    bytes = Enum.map_join(events, &"event: #{&1.type}\ndata: #{Jason.encode!(&1)}\n\n")
    "#{Integer.to_string(byte_size(bytes), 16)}\r\n#{bytes}\r\n"
  end
end
