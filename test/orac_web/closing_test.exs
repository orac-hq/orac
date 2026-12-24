defmodule OracWeb.ClosingTest do
  # The settings of a door are for the whole app.
  use ExUnit.Case, async: false

  alias OracWeb.{Closing, Endpoint, Sidebar}

  @accepted [:thousand_island, :connection, :start]

  setup do
    :telemetry_test.attach_event_handlers(self(), [@accepted])

    settings = Application.fetch_env!(:orac, Sidebar)
    on_exit(fn -> Application.put_env(:orac, Sidebar, settings) end)
    http = settings[:http] ++ [port: 0]
    Application.put_env(:orac, Sidebar, Keyword.merge(settings, server: true, http: http))

    start_supervised!({Sidebar, secret_key_base: Endpoint.config(:secret_key_base)})

    # In a test, the app has no server for its own port.
    start_supervised!({Closing, [Endpoint, Sidebar]})

    {:ok, server} = Bandit.PhoenixAdapter.bandit_pid(Sidebar)
    {:ok, {_address, port}} = ThousandIsland.listener_info(server)
    %{port: port}
  end

  defp connect(port), do: :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false])

  defp ask(connection) do
    with :ok <- :gen_tcp.send(connection, "GET / HTTP/1.1\r\nhost: localhost\r\n\r\n"),
         do: :gen_tcp.recv(connection, 0)
  end

  test "success: when Orac stops, nobody new comes in, and an open page gets its answers", %{
    port: port
  } do
    {:ok, page} = connect(port)
    assert {:ok, "HTTP/1.1 " <> _answer} = ask(page)

    :ok = stop_supervised(Closing)

    # The system closes the port a moment after Orac does. A connection that begins in that moment is cut off.
    assert {:error, reason} = with({:ok, late} <- connect(port), do: ask(late))
    assert reason in [:econnrefused, :econnreset, :closed]
    assert {:ok, "HTTP/1.1 " <> _answer} = ask(page)
  end

  @tag timeout: 5_000
  test "success: a connection on which nobody says a word does not hold Orac up", %{port: port} do
    {:ok, spare} = connect(port)
    assert_receive {@accepted, _ref, _measurements, _about}

    :ok = stop_supervised(Closing)
    :ok = stop_supervised(Sidebar)
    assert :gen_tcp.recv(spare, 0) == {:error, :closed}
  end
end
