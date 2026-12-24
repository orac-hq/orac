defmodule OracWeb.Closing do
  @moduledoc """
  Closes the doors before anything else when Orac stops.

  Phoenix does it the other way round: it ends the live links first, and closes the port after that. An open page connects
  again at once, so it came back to an Orac that was stopping. Such a page got no answer, and it then waited for up to
  ten seconds before it loaded again. With the doors closed first, it tries until Orac is there.

  This process is the last one that starts, so it is the first one that stops.
  """
  use GenServer

  def start_link(doors), do: GenServer.start_link(__MODULE__, doors)

  @impl GenServer
  def init(doors) do
    # Without this, nobody would call `terminate/2`.
    Process.flag(:trap_exit, true)
    {:ok, doors}
  end

  @impl GenServer
  def terminate(_reason, doors) do
    # A door that nobody opened has no server.
    for door <- doors, {:ok, server} <- [Bandit.PhoenixAdapter.bandit_pid(door)] do
      :ok = ThousandIsland.suspend(server)
    end
  end
end
