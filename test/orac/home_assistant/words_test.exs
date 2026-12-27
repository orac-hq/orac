defmodule Orac.HomeAssistant.WordsTest do
  use ExUnit.Case, async: true

  import Orac.TestSound

  alias Orac.{HomeAssistant, TestServer}
  alias Orac.HomeAssistant.Link

  defmodule Answer do
    @moduledoc "Home Assistant, with one answer to every sound. The test gets the request."
    @behaviour Plug

    import Plug.Conn

    @impl Plug
    def init(options), do: options

    @impl Plug
    def call(conn, {test, status, answer}) do
      {:ok, sound, conn} = read_body(conn)
      token = get_req_header(conn, "authorization")
      about = get_req_header(conn, "x-speech-content")
      send(test, {:request, conn.method, conn.request_path, token, about, sound})
      send_resp(conn, status, answer)
    end
  end

  defmodule Slow do
    @moduledoc "Home Assistant, with a speech-to-text that needs some time. The test gets the process of each request, and lets it go on."
    @behaviour Plug

    import Plug.Conn

    @impl Plug
    def init(test), do: test

    @impl Plug
    def call(conn, test) do
      {:ok, sound, conn} = read_body(conn)
      send(test, {:request, self(), byte_size(sound)})
      receive do: (:go_on -> :ok)
      send_resp(conn, 200, ~s({"text": "#{byte_size(sound)}", "result": "success"}))
    end
  end

  # As Home Assistant 2026.12 wants it. With another field, or with one less, it takes no sound.
  @about "format=wav; codec=pcm; sample_rate=16000; bit_rate=16; channel=1; language=en"

  test "success: Home Assistant gets the bare sound, what kind it is, and the token of Orac" do
    sound = quiet(0.2) <> speech(1)

    for on <- [:port, :file] do
      options = home(200, ~s({"text": "Louder.", "result": "success"}), on)
      assert Link.words(options, "stt.a_name", "en", sound) == {:ok, "Louder."}

      assert_received {:request, "POST", "/api/stt/stt.a_name", ["Bearer a-token"], [@about],
                       ^sound}
    end
  end

  # The server of the other tests takes each spelling of a name.
  test "invariant: the header about the sound has the letters that the Supervisor of Home Assistant looks for" do
    {:ok, door} = :gen_tcp.listen(0, mode: :binary, active: false, ip: :loopback)
    {:ok, port} = :inet.port(door)
    options = [api: "http://127.0.0.1:#{port}/api", token: fn -> {:ok, "a-token"} end]
    asked = Task.async(fn -> Link.words(options, "stt.a_name", "en", quiet(0.1)) end)

    {:ok, socket} = :gen_tcp.accept(door, 10_000)
    {:ok, request} = :gen_tcp.recv(socket, 0, 10_000)
    [first | headers] = request |> String.split("\r\n\r\n") |> hd() |> String.split("\r\n")
    assert first == "POST /api/stt/stt.a_name HTTP/1.1"

    assert Enum.sort(headers) == [
             "Authorization: Bearer a-token",
             "Content-Length: #{byte_size(quiet(0.1))}",
             "Content-Type: application/octet-stream",
             "Host: 127.0.0.1:#{port}",
             "User-Agent: mint/#{Application.spec(:mint, :vsn)}",
             "X-Speech-Content: #{@about}"
           ]

    answer = ~s({"text": "Louder.", "result": "success"})
    head = "HTTP/1.1 200 OK\r\ncontent-length: #{byte_size(answer)}\r\n\r\n"
    :ok = :gen_tcp.send(socket, head <> answer)
    assert Task.await(asked) == {:ok, "Louder."}
  end

  # A person takes a command back, or two people speak in two rooms. Erlang's own client puts each request behind the others
  # as soon as a first one had its answer.
  test "success: no sound waits until Home Assistant has done with another one" do
    for on <- [:port, :file] do
      options = [api: TestServer.start("http", {Slow, self()}, on) <> "/api", token: token()]

      asks =
        &Task.async(fn -> Link.words(options, "stt.a_name", "en", :binary.copy(<<1>>, &1)) end)

      first = asks.(320)
      assert_receive {:request, server, 320}, 5_000
      send(server, :go_on)
      assert Task.await(first) == {:ok, "320"}

      at_once = for size <- [640, 960, 1_280], do: asks.(size)
      servers = for _ <- at_once, do: assert_receive({:request, _server, _size}, 5_000)
      for {:request, server, _size} <- Enum.reverse(servers), do: send(server, :go_on)
      assert Task.await_many(at_once) == [{:ok, "640"}, {:ok, "960"}, {:ok, "1280"}]
    end
  end

  # Erlang's own client keeps the last requests in some of its processes for a while.
  test "invariant: when Home Assistant has answered, no process has the sound of the home any more" do
    # No other test has a sound of this length.
    size = 43_210

    for on <- [:port, :file] do
      options = [api: TestServer.start("http", {Slow, self()}, on) <> "/api", token: token()]

      asked =
        Task.async(fn -> Link.words(options, "stt.a_name", "en", :binary.copy(<<1>>, size)) end)

      assert_receive {:request, server, ^size}, 5_000
      gone = Process.monitor(server)
      assert [_at_least_one | _more] = who_has(size)
      send(server, :go_on)
      assert Task.await(asked) == {:ok, "43210"}
      assert_receive {:DOWN, ^gone, :process, ^server, _why}, 5_000
      assert {on, who_has(size)} == {on, []}
    end
  end

  test "success: with no words in the sound, the text is empty" do
    for text <- [~s(""), "null"] do
      options = home(200, ~s({"text": #{text}, "result": "success"}))
      assert Link.words(options, "stt.a_name", "en", quiet(1)) == {:ok, ""}
    end
  end

  test "failure: a speech-to-text that did not work, or that is not there, gives no words" do
    for {status, answer, why} <- [
          {200, ~s({"text": null, "result": "error"}), "no words"},
          {404, "404: Not Found", "status 404"},
          {415, "415: Unsupported Media Type", "status 415"},
          {500, "500 Internal Server Error", "status 500"}
        ] do
      options = home(status, answer)

      assert Link.words(options, "stt.a_name", "en", quiet(1)) ==
               {:error, {:unexpected, why}}
    end
  end

  test "failure: with nobody there, or with no token, Home Assistant is down" do
    options = home(200, ~s({"text": "Louder.", "result": "success"}))
    no_token = Keyword.put(options, :token, fn -> {:error, :no_token} end)
    assert Link.words(no_token, "stt.a_name", "en", quiet(1)) == {:error, :down}
    refute_received {:request, _method, _path, _token, _about, _sound}

    nobody = Keyword.put(options, :api, "http://localhost:1/api")
    assert Link.words(nobody, "stt.a_name", "en", quiet(1)) == {:error, :down}
  end

  # Home Assistant is there and has the sound, but its speech-to-text is slow.
  test "failure: when the words do not come in time, nobody says that Home Assistant is down" do
    {:ok, door} = :gen_tcp.listen(0, mode: :binary, active: false, ip: :loopback)
    {:ok, port} = :inet.port(door)
    options = [api: "http://127.0.0.1:#{port}/api", token: token(), timing: [words: 20]]
    assert Link.words(options, "stt.a_name", "en", quiet(0.1)) == {:error, :no_answer_in_time}
  end

  test "failure: in the made-up house, nobody finds words" do
    assert HomeAssistant.words("stt.a_name", "en", quiet(1)) ==
             {:error, {:unexpected, "status 404"}}
  end

  defp token, do: fn -> {:ok, "a-token"} end

  # Each process with something of this length in its memory, and what it is.
  defp who_has(size) do
    for pid <- Process.list(),
        {:binary, all} <- [Process.info(pid, :binary)],
        List.keymember?(all, size, 1),
        do: Process.info(pid, [:registered_name, :initial_call, :dictionary])
  end

  # The options of a link to a Home Assistant that has this answer.
  defp home(status, answer, on \\ :port) do
    address = TestServer.start("http", {Answer, {self(), status, answer}}, on)
    [api: address <> "/api", token: token()]
  end
end
