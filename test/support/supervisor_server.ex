defmodule Orac.SupervisorServer do
  @moduledoc """
  A small server that stands in for the Supervisor of Home Assistant OS, for the tests of Orac as an app there.

  It answers as the Supervisor does in its source. The test gets `{:asked, method, path, body}` for each request that has
  the right token.
  """
  @behaviour Plug

  import Plug.Conn

  @token "a-token-of-the-supervisor"

  @doc """
  Starts the server, and tells the app of it until the end of the test. `about` is what the Supervisor says about Orac.
  Its `:settings` are what a person typed on the page of the app, and its `:numbers` are the ones that Orac's own port can
  get. With none, it can get the number that this function gives back: no other program has it. With `on: :file`, the
  server listens on a file. The address and the token are settings of the whole app, so such a test runs alone.
  """
  def use_for_test(about \\ %{}, token \\ @token) do
    {on, about} = Map.pop(about, :on, :port)
    url = Orac.TestServer.start("http", {__MODULE__, %{test: self(), about: about}}, on)
    free = free_number()

    Application.put_env(:orac, :supervisor,
      url: url,
      machine: "127.0.0.1",
      numbers: Map.get(about, :numbers, [free])
    )

    System.put_env("SUPERVISOR_TOKEN", token)

    ExUnit.Callbacks.on_exit(fn ->
      Application.delete_env(:orac, :supervisor)
      System.delete_env("SUPERVISOR_TOKEN")
    end)

    free
  end

  # The system gives a new number to each program that asks for one.
  defp free_number do
    {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, number} = :inet.port(socket)
    :ok = :gen_tcp.close(socket)
    number
  end

  @impl Plug
  def init(options), do: options

  @impl Plug
  def call(conn, %{test: test, about: about}) do
    {:ok, body, conn} = read_body(conn)

    if get_req_header(conn, "authorization") == ["Bearer " <> @token] do
      send(test, {:asked, conn.method, conn.request_path, body != "" && Jason.decode!(body)})
      answer(conn, conn.request_path, about)
    else
      say(conn, 401, %{result: "error", message: "Unauthorized"})
    end
  end

  defp answer(conn, "/addons/self/info", about) do
    orac = %{
      ingress_entry: "/api/hassio_ingress/a-token",
      ingress_port: 8099,
      network: %{"4650/tcp" => nil}
    }

    say(conn, 200, %{
      result: "ok",
      data: orac |> Map.merge(about) |> Map.drop([:settings, :numbers])
    })
  end

  defp answer(conn, "/addons/self/options/config", %{settings: :broken}),
    do: say(conn, 400, %{result: "error", message: "Invalid configuration data for the app"})

  defp answer(conn, "/addons/self/options/config", about),
    do: say(conn, 200, %{result: "ok", data: Map.get(about, :settings, %{})})

  defp answer(conn, "/addons/self/options", %{refuses: message}),
    do: say(conn, 400, %{result: "error", message: message})

  defp answer(conn, path, _about) when path in ["/addons/self/options", "/addons/self/restart"],
    do: say(conn, 200, %{result: "ok", data: %{}})

  defp answer(conn, "/discovery", %{discovery: :refused}),
    do: say(conn, 403, %{result: "error", message: "Apps must list services they provide"})

  defp answer(conn, "/discovery", _about),
    do: say(conn, 200, %{result: "ok", data: %{uuid: "the-id-of-the-message"}})

  defp say(conn, status, answer) do
    conn |> put_resp_content_type("application/json") |> send_resp(status, Jason.encode!(answer))
  end
end
