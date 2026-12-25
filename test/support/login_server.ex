defmodule Orac.LoginServer do
  @moduledoc """
  A small server that stands in for the login page of Home Assistant and for its tokens, for the tests of the sign-in. Who
  signs in there is Anna (`Orac.HomeAssistantServer`).

  It answers as Home Assistant 2026.12.3 does in its source. The test gets `:refused_a_login` for each request that
  Home Assistant counts as an attack.

  Its address and the folder with Orac's login are settings of the whole app, so such a test runs alone.
  """
  @behaviour Plug

  use Agent

  import Plug.Conn

  alias Orac.HomeAssistantServer

  @doc """
  Starts the server. Until the end of the test, people sign in there for Orac, and Orac keeps its own login in `folder`.
  `people` are those of the house, for a test that asks which right Anna has.
  """
  def use_for_test(folder, people \\ nil) do
    lists = if people, do: %{"people" => people}, else: %{}
    kept = fn -> %{codes: %{}, logins: %{}, web_socket?: true, lists: lists} end
    Process.put(__MODULE__, ExUnit.Callbacks.start_supervised!({Agent, kept}, id: __MODULE__))

    options = [plug: {__MODULE__, %{test: self(), kept: kept()}}, port: 0, ip: :loopback]
    server = ExUnit.Callbacks.start_supervised!({Bandit, [startup_log: false] ++ options})
    {:ok, {_address, port}} = ThousandIsland.listener_info(server)

    before = Application.fetch_env!(:orac, :data)
    Application.put_env(:orac, :data, folder)
    Application.put_env(:orac, :sign_in, "http://localhost:#{port}")

    ExUnit.Callbacks.on_exit(fn ->
      Application.put_env(:orac, :data, before)
      Application.delete_env(:orac, :sign_in)
    end)
  end

  defp kept, do: Process.get(__MODULE__)

  @doc "A person signs in on this page. It gives the address to which the browser goes then."
  def sign_in(page) do
    asks = page |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
    %{"response_type" => "code", "code_challenge_method" => "S256"} = asks
    true = String.starts_with?(asks["redirect_uri"], asks["client_id"])

    code = "code-#{System.unique_integer([:positive])}"
    Agent.update(kept(), &put_in(&1.codes[code], {asks["client_id"], asks["code_challenge"]}))
    asks["redirect_uri"] <> "?" <> URI.encode_query(code: code, state: asks["state"])
  end

  @doc "The logins that Home Assistant has given and that nobody has taken away."
  def logins, do: kept() |> Agent.get(& &1.logins) |> Map.keys()

  @doc "The person takes every login away, in their profile."
  def take_away, do: Agent.update(kept(), &%{&1 | logins: %{}})

  @doc "From now on, no web socket gets through, eg because of a proxy."
  def refuse_web_sockets, do: Agent.update(kept(), &%{&1 | web_socket?: false})

  @impl Plug
  def init(options), do: options

  @impl Plug
  def call(%{method: "POST", request_path: "/auth/token"} = conn, %{test: test, kept: kept}) do
    {:ok, body, conn} = read_body(conn)

    {status, answer} =
      Agent.get_and_update(kept, fn kept -> answer(URI.decode_query(body), kept) end)

    if status >= 400, do: send(test, :refused_a_login)
    conn |> put_resp_content_type("application/json") |> send_resp(status, Jason.encode!(answer))
  end

  def call(%{method: "POST", request_path: "/auth/revoke"} = conn, %{kept: kept}) do
    {:ok, body, conn} = read_body(conn)
    %{"token" => login} = URI.decode_query(body)
    Agent.update(kept, &%{&1 | logins: Map.delete(&1.logins, login)})
    send_resp(conn, 200, "")
  end

  def call(%{request_path: "/api/websocket"} = conn, %{test: test, kept: kept}) do
    %{web_socket?: web_socket?, lists: lists} = Agent.get(kept, & &1)

    if web_socket?,
      do: HomeAssistantServer.call(conn, %{test: test, states: [], lists: lists, held: nil}),
      else: send_resp(conn, 400, "400: Bad Request")
  end

  # While Home Assistant starts, it has no such page yet.
  def call(conn, _options), do: send_resp(conn, 404, "404: Not Found")

  defp answer(%{"grant_type" => "authorization_code", "code" => code} = asks, kept) do
    {begun, codes} = Map.pop(kept.codes, code)
    secret = asks["code_verifier"]
    shown = :sha256 |> :crypto.hash(secret) |> Base.url_encode64(padding: false)

    if begun == {asks["client_id"], shown} do
      login = "login-#{System.unique_integer([:positive])}"
      logins = Map.put(kept.logins, login, asks["client_id"])
      {{200, Map.put(token(), :refresh_token, login)}, %{kept | codes: codes, logins: logins}}
    else
      {{400, %{error: "invalid_request", error_description: "Invalid code"}},
       %{kept | codes: codes}}
    end
  end

  defp answer(%{"grant_type" => "refresh_token", "refresh_token" => login} = asks, kept) do
    case kept.logins do
      %{^login => client} when client == :erlang.map_get("client_id", asks) ->
        {{200, token()}, kept}

      %{^login => _another} ->
        {{400, %{error: "invalid_request"}}, kept}

      _gone ->
        {{400, %{error: "invalid_grant"}}, kept}
    end
  end

  defp token,
    do: %{access_token: HomeAssistantServer.token(), token_type: "Bearer", expires_in: 1800}
end
