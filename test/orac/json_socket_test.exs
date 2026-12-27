defmodule Orac.JsonSocketTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.JsonSocket

  # The kinds of a frame, as RFC 6455 numbers them.
  @more 0
  @text 1
  @ping 9

  # Beside many other tests, a server can take some seconds for its yes.
  @patience 30_000

  setup do
    Process.flag(:trap_exit, true)
    :ok
  end

  describe "a message" do
    test "success: the first one can come together with the yes of the server" do
      socket = connect(fn server, yes -> say(server, yes <> frame(@text, ~s({"first": 1}))) end)
      assert_receive {:from_socket, ^socket, %{"first" => 1}}
    end

    test "success: one that comes letter by letter is whole at the end" do
      socket =
        connect(fn server, yes ->
          say(server, yes)
          for <<letter <- frame(@text, ~s({"slow": 1}))>>, do: say(server, <<letter>>)
        end)

      assert_receive {:from_socket, ^socket, %{"slow" => 1}}
    end

    test "success: one in several frames is one message, also with a ping between them" do
      socket =
        connect(fn server, yes ->
          first = frame(@text, ~s({"in":), :goes_on)
          say(server, yes <> first <> frame(@ping, "?") <> frame(@more, ~s( "parts"})))
        end)

      assert_receive {:from_socket, ^socket, %{"in" => "parts"}}
    end

    # Home Assistant tells the state of each thing in one message.
    test "success: one of several megabytes comes whole" do
      long = String.duplicate("a", 5_000_000)

      # The yes comes first, because the start waits for it only for a while.
      socket =
        connect(fn server, yes ->
          say(server, yes)
          say(server, frame(@text, ~s({"long": "#{long}"})))
        end)

      assert_receive {:from_socket, ^socket, %{"long" => ^long}}, 5_000
    end
  end

  describe "a server that" do
    test "failure: ends the connection gives its reason to the owner" do
      socket =
        connect(fn server, yes ->
          say(server, yes)
          :gen_tcp.close(server)
        end)

      assert_receive {:EXIT, ^socket, {:shutdown, %Mint.TransportError{reason: :closed}}}
    end

    # The owner writes the reason into the log, and such a text can have anything of the house in it.
    test "failure: sends something else than JSON gives a reason that has nothing of it" do
      socket = connect(fn server, yes -> say(server, yes <> frame(@text, "my password")) end)
      assert_receive {:EXIT, ^socket, {:shutdown, "a message was no JSON"}}
    end

    test "failure: is no web socket gives its status, the same each time" do
      url =
        serve(fn server, _yes ->
          say(server, "HTTP/1.1 502 Bad Gateway\r\ncontent-length: 0\r\n\r\n")
        end)

      assert JsonSocket.start_link(url, @patience) ==
               {:error, "its answer was the status 502"}
    end

    test "failure: is not there gives the reason" do
      {:ok, door} = :gen_tcp.listen(0, ip: :loopback)
      {:ok, port} = :inet.port(door)
      :gen_tcp.close(door)
      closed = %Mint.TransportError{reason: :econnrefused}
      assert JsonSocket.start_link("ws://127.0.0.1:#{port}/", @patience) == {:error, closed}
    end

    test "failure: says nothing holds the caller only for a while" do
      url = serve(fn _server, _yes -> Process.sleep(:infinity) end)
      assert JsonSocket.start_link(url, 50) == {:error, %Mint.TransportError{reason: :timeout}}
    end
  end

  # The token of a person goes through this process.
  test "invariant: the report of its crash has nothing of a message" do
    socket = connect(fn server, yes -> say(server, yes) end)

    log =
      capture_log(fn ->
        JsonSocket.send_message(socket, %{access_token: "my password", no_json: self()})
        assert_receive {:EXIT, ^socket, {%Protocol.UndefinedError{}, _where}}
      end)

    assert log =~ "Orac.JsonSocket crashed: Protocol.UndefinedError"
    refute log =~ "password"
  end

  defp connect(talk) do
    {:ok, socket} = JsonSocket.start_link(serve(talk), @patience)
    socket
  end

  # A server for one connection. `talk` gets that connection, and the words that say yes to a web socket.
  defp serve(talk) do
    {:ok, door} = :gen_tcp.listen(0, [:binary, active: false, ip: :loopback])
    {:ok, port} = :inet.port(door)

    start_supervised!(
      {Task,
       fn ->
         {:ok, server} = :gen_tcp.accept(door)
         {:ok, request} = :gen_tcp.recv(server, 0)
         talk.(server, yes_to(request))
         Process.sleep(:infinity)
       end}
    )

    "ws://127.0.0.1:#{port}/"
  end

  defp yes_to(request) do
    [_line, key] = Regex.run(~r/sec-websocket-key: (\S+)/i, request)
    accept = Base.encode64(:crypto.hash(:sha, key <> "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"))

    "HTTP/1.1 101 Switching Protocols\r\nupgrade: websocket\r\nconnection: Upgrade\r\n" <>
      "sec-websocket-accept: #{accept}\r\n\r\n"
  end

  defp say(server, bytes), do: :ok = :gen_tcp.send(server, bytes)

  defp frame(kind, bytes, goes_on \\ nil) do
    last = if goes_on, do: 0, else: 1
    <<last::1, 0::3, kind::4, size(byte_size(bytes))::bitstring, bytes::binary>>
  end

  defp size(bytes) when bytes < 126, do: <<0::1, bytes::7>>
  defp size(bytes), do: <<0::1, 127::7, bytes::64>>
end
