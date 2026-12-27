defmodule Orac.TestServer do
  @moduledoc "Starts a small server for one test, and gives the beginning of its address, eg `http://127.0.0.1:4711`."

  alias Orac.SocketFile

  @doc "It listens on a free port of this computer, or on a file, as the Supervisor of Home Assistant OS does."
  @spec start(String.t(), {module(), term()}, :port | :file) :: String.t()
  def start(scheme, plug, :port) do
    {:ok, {_address, port}} = plug |> listen(:loopback) |> ThousandIsland.listener_info()
    "#{scheme}://127.0.0.1:#{port}"
  end

  # Not in the folder of the test: the path of such a file has room for about 100 letters.
  #
  # Erlang's client knows one such file for the whole program (`Orac.JsonRequest`). So only one test at a time has one, until it
  # ends. Without this, a request of one test can go to the server of another.
  def start(scheme, plug, :file) do
    true = :global.set_lock({SocketFile, self()}, [node()])
    file = Path.join(System.tmp_dir!(), "orac-#{System.unique_integer([:positive])}.sock")
    ExUnit.Callbacks.on_exit(fn -> File.rm(file) end)
    listen(plug, {:local, file})
    SocketFile.address(scheme, file)
  end

  @doc "A port of this computer that another program has, until the end of the test."
  @spec taken_port() :: :inet.port_number()
  def taken_port do
    {:ok, other_program} = :gen_tcp.listen(0, ip: :loopback)
    {:ok, port} = :inet.port(other_program)
    port
  end

  defp listen(plug, address) do
    options = [plug: plug, port: 0, ip: address, startup_log: false]
    ExUnit.Callbacks.start_supervised!({Bandit, options})
  end
end
