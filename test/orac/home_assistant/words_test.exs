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
             "X-Speech-Content: #{@about}"
           ]

    answer = ~s({"text": "Louder.", "result": "success"})
    head = "HTTP/1.1 200 OK\r\ncontent-length: #{byte_size(answer)}\r\n\r\n"
    :ok = :gen_tcp.send(socket, head <> answer)
    assert Task.await(asked) == {:ok, "Louder."}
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

  test "failure: in the made-up house, nobody finds words" do
    assert HomeAssistant.words("stt.a_name", "en", quiet(1)) ==
             {:error, {:unexpected, "status 404"}}
  end

  # The options of a link to a Home Assistant that has this answer.
  defp home(status, answer, on \\ :port) do
    address = TestServer.start("http", {Answer, {self(), status, answer}}, on)
    [api: address <> "/api", token: fn -> {:ok, "a-token"} end]
  end
end
