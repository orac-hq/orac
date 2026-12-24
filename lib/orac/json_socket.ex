defmodule Orac.JsonSocket do
  @moduledoc """
  One web socket that carries JSON. It passes messages both ways and ends when the connection ends.

  The process that starts it gets each message as `{:from_socket, socket, message}`. If it traps
  exits, it gets `{:EXIT, socket, {:shutdown, reason}}` at the end.
  """

  use WebSockex

  @connect_timeout 3_000

  @spec start_link(String.t()) :: {:ok, pid()} | {:error, term()}
  def start_link(url),
    do: WebSockex.start_link(url, __MODULE__, self(), socket_connect_timeout: @connect_timeout)

  @doc "Sends a message. It does not wait, because a connection that hangs must not stop the caller."
  @spec send_message(pid(), map()) :: :ok
  def send_message(socket, message), do: WebSockex.cast(socket, {:send, message})

  @impl true
  def handle_cast({:send, message}, owner),
    do: {:reply, {:text, Jason.encode!(message)}, owner}

  @impl true
  def handle_frame({:text, text}, owner) do
    send(owner, {:from_socket, self(), Jason.decode!(text)})
    {:ok, owner}
  end

  # A connection that ends is ordinary, so it is no crash. The owner decides what it means.
  @impl true
  def terminate(reason, _owner), do: exit({:shutdown, reason})
end
