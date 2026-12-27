defmodule Orac.OneAnswer do
  @moduledoc """
  A server that gives each request the same answer, for the tests of what Orac asks over HTTP.

  The test gets `{:request, asked, body}` for each request. `asked` has its method, its path and its headers.
  """

  @behaviour Plug

  import Plug.Conn

  alias Orac.TestServer

  @doc "Starts the server for one test, on a port or on a file, and gives the beginning of its address."
  @spec start(Plug.Conn.status(), String.t(), :port | :file, Plug.Conn.headers()) :: String.t()
  def start(status, answer, on \\ :port, headers \\ []) do
    plug = {__MODULE__, %{test: self(), status: status, headers: headers, answer: answer}}
    TestServer.start("http", plug, on)
  end

  @doc "The options of a link to a Home Assistant that has this answer (`Orac.HomeAssistant.Link`)."
  @spec home(Plug.Conn.status(), String.t(), :port | :file) :: keyword()
  def home(status, answer, on \\ :port),
    do: [api: start(status, answer, on) <> "/api", token: fn -> {:ok, "a-token"} end]

  @impl Plug
  def init(options), do: options

  @impl Plug
  def call(conn, %{test: test, status: status, headers: headers, answer: answer}) do
    {:ok, body, conn} = read_body(conn)
    send(test, {:request, conn, body})
    conn |> merge_resp_headers(headers) |> send_resp(status, answer)
  end
end
