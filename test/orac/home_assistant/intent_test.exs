defmodule Orac.HomeAssistant.IntentTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.{HomeAssistant, TestServer}
  alias Orac.HomeAssistant.Link
  alias Orac.House.TypedText

  # What Home Assistant 2026.12 says after a new timer, and on a device that cannot take one.
  @done %{
    speech: %{},
    card: %{},
    language: "en",
    response_type: "action_done",
    data: %{success: [], failed: []}
  }

  @cannot %{
    @done
    | speech: %{plain: %{speech: "Device does not support timers: device_id=phone"}},
      response_type: "error",
      data: %{code: "failed_to_handle"}
  }

  defmodule Answer do
    @moduledoc "Home Assistant, with one answer to every request. The test gets the request."
    @behaviour Plug

    import Plug.Conn

    @impl Plug
    def init(options), do: options

    @impl Plug
    def call(conn, {test, status, answer}) do
      {:ok, body, conn} = read_body(conn)
      token = get_req_header(conn, "authorization")
      send(test, {:request, conn.method, conn.request_path, token, Jason.decode!(body)})
      send_resp(conn, status, answer)
    end
  end

  test "success: Home Assistant gets the intent, its fields, the device and the token of Orac" do
    for on <- [:port, :file] do
      options = home(200, Jason.encode!(@done), on)
      assert Link.intent(options, "HassStartTimer", pasta(), "phone") == {:ok, %{}}

      assert_received {:request, "POST", "/api/intent/handle", ["Bearer a-token"], request}

      assert request == %{
               "name" => "HassStartTimer",
               "data" => %{"name" => "Pasta", "seconds" => 480},
               "device_id" => "phone"
             }
    end
  end

  test "success: the answer has the fields that its own assistant would say" do
    answer = Map.put(@done, :speech_slots, %{timers: [%{name: "Pasta"}]})
    options = home(200, Jason.encode!(answer))

    assert Link.intent(options, "HassTimerStatus", %{}, nil) ==
             {:ok, %{"timers" => [%{"name" => "Pasta"}]}}
  end

  test "failure: what Home Assistant cannot do has its code, also when the status is fine" do
    options = home(200, Jason.encode!(@cannot))

    assert Link.intent(options, "HassStartTimer", pasta(), "phone") ==
             {:error, "failed_to_handle"}
  end

  test "failure: a device that takes no timer is another trouble than a Home Assistant that does not answer" do
    options = home(200, Jason.encode!(@cannot))
    {:error, cannot} = Link.intent(options, "HassStartTimer", pasta(), "phone")
    assert HomeAssistant.takes_no_timer?(cannot)

    for trouble <- [:down, :no_answer, {:unexpected, "status 500"}, "timer_not_found"],
        do: refute(HomeAssistant.takes_no_timer?(trouble))
  end

  test "failure: an answer that is no JSON, or that says no, is one that Orac does not expect" do
    for {status, answer} <- [
          {500, "500 Internal Server Error\n\nServer got itself in trouble"},
          {401, "401: Unauthorized"},
          {200, "[]"}
        ] do
      options = home(status, answer)

      assert Link.intent(options, "HassStartTimer", pasta(), "phone") ==
               {:error, {:unexpected, "status #{status}"}}
    end
  end

  test "failure: with nobody there, or with no token, Home Assistant is down, and the log says why" do
    options = home(200, Jason.encode!(@done))
    no_token = Keyword.put(options, :token, fn -> {:error, :no_token} end)
    nobody = Keyword.put(options, :api, "http://localhost:1/api")

    for {options, why} <- [{no_token, "nobody has signed in there"}, {nobody, "econnrefused"}] do
      log =
        capture_log(fn ->
          assert Link.intent(options, "HassStartTimer", pasta(), "phone") == {:error, :down}
        end)

      assert log =~ "HassStartTimer did not get there: "
      assert log =~ why
      refute log =~ "Pasta"
    end

    refute_received {:request, _method, _path, _token, _body}
  end

  # Its address takes each intent, and this one opens a lock.
  test "invariant: any other intent does not even get to the link" do
    log =
      capture_log(fn ->
        front_door = %{name: %TypedText{text: "Casablanca"}}
        assert HomeAssistant.intent("HassTurnOff", front_door, "puck") == {:error, :not_allowed}

        order = %{seconds: 5, conversation_command: "open Casablanca"}
        assert HomeAssistant.intent("HassStartTimer", order, "puck") == {:error, :not_allowed}
      end)

    assert log =~ "Orac does not use the intent HassTurnOff with [:name]"
    assert log =~ "Orac does not use the intent HassStartTimer with "
    refute log =~ "Casablanca"
  end

  test "success: in the made-up house, no device can take a timer" do
    assert HomeAssistant.intent("HassTimerStatus", %{}, nil) == {:ok, %{"timers" => []}}

    assert HomeAssistant.intent("HassStartTimer", pasta(), "phone") ==
             {:error, "failed_to_handle"}
  end

  defp pasta, do: %{name: %TypedText{text: "Pasta"}, seconds: 480}

  # The options of a link to a Home Assistant that has this answer.
  defp home(status, answer, on \\ :port) do
    address = TestServer.start("http", {Answer, {self(), status, answer}}, on)
    [api: address <> "/api", token: fn -> {:ok, "a-token"} end]
  end
end
