defmodule Orac.JsonSocket do
  @moduledoc """
  One web socket that carries JSON. It passes messages both ways and ends when the connection ends. The link to Home Assistant
  has one all the time (`Orac.HomeAssistant.Link`). A question with the login of a person (`Orac.HomeAssistant.OneQuestion`)
  and the picture of a camera (`Orac.Cameras.Picture`) have one of their own, for as long as they need it.

  The process that starts it gets each message as `{:from_socket, socket, message}`. If it traps exits, it gets
  `{:EXIT, socket, {:shutdown, reason}}` at the end. This module does not know what a message means, and after the end it does
  not connect again. Both are for its owner.

  The address can also be a file on this computer (`Orac.SocketFile`).
  """

  use GenServer

  alias Mint.{HTTP, WebSocket}
  alias Orac.OwnConnection

  @doc """
  Opens the connection. The caller waits for it, but no longer than its `patience`, in milliseconds, because a server can hang.
  """
  @spec start_link(String.t(), patience :: pos_integer()) :: {:ok, pid()} | {:error, term()}
  def start_link(url, patience) do
    with {:error, {:shutdown, reason}} <-
           GenServer.start_link(__MODULE__, {url, self(), patience}),
         do: {:error, reason}
  end

  @doc "Sends a message. It does not wait, because a connection that hangs must not stop the caller."
  @spec send_message(pid(), map()) :: :ok
  def send_message(socket, message), do: GenServer.cast(socket, {:send, message})

  @impl true
  def init({url, owner, patience}) do
    case open(URI.parse(url), now() + patience) do
      {:ok, conn, ref, websocket, first} ->
        state = %{owner: owner, conn: conn, ref: ref, websocket: websocket}
        {:ok, state, {:continue, {:read, first}}}

      # A server that is away is ordinary, so it is no crash.
      {:error, reason} ->
        {:stop, {:shutdown, reason}}
    end
  end

  @impl true
  def handle_continue({:read, bytes}, state), do: read(bytes, state)

  @impl true
  def handle_cast({:send, message}, state), do: write({:text, Jason.encode!(message)}, state)

  @impl true
  def handle_info(message, state) do
    case WebSocket.stream(state.conn, message) do
      {:ok, conn, parts} ->
        read(OwnConnection.body(parts), %{state | conn: conn})

      {:error, conn, reason, parts} ->
        with {:noreply, state} <- read(OwnConnection.body(parts), %{state | conn: conn}),
             do: finish(reason, state)

      :unknown ->
        {:noreply, state}
    end
  end

  # While it opens, the socket asks for each part of the answer. From then on, each part comes as a message.
  defp open(uri, until) do
    with {:ok, conn} <- OwnConnection.open(uri),
         {:ok, conn, ref} <- WebSocket.upgrade(web_socket(uri), conn, uri.path, []),
         {:ok, conn, parts} <- OwnConnection.answer(conn, until),
         {:ok, conn, websocket} <- accept(conn, ref, parts),
         {:ok, conn} <- HTTP.set_mode(conn, :active) do
      {:ok, conn, ref, websocket, OwnConnection.body(parts)}
    else
      {:error, reason} -> {:error, reason}
      {:error, _conn, reason} -> {:error, reason}
      {:error, _conn, reason, _parts} -> {:error, reason}
    end
  end

  defp web_socket(%{scheme: "wss"}), do: :wss
  defp web_socket(_uri), do: :ws

  # The error of the library has all headers of the answer, also the time. The owner compares each reason with the last
  # one, so it gets the status alone.
  defp accept(conn, ref, parts) do
    {:status, ^ref, status} = List.keyfind(parts, :status, 0)
    {:headers, ^ref, headers} = List.keyfind(parts, :headers, 0)

    if status == 101,
      do: WebSocket.new(conn, ref, status, headers),
      else: {:error, "its answer was the status #{status}"}
  end

  defp read(bytes, state) do
    case WebSocket.decode(state.websocket, bytes) do
      {:ok, websocket, frames} -> take(frames, %{state | websocket: websocket})
      {:error, websocket, reason} -> finish(reason, %{state | websocket: websocket})
    end
  end

  defp take([], state), do: {:noreply, state}

  defp take([{:text, text} | frames], state) do
    case Jason.decode(text) do
      {:ok, message} ->
        send(state.owner, {:from_socket, self(), message})
        take(frames, state)

      # The error of the library has the text in it, and the owner writes the reason into the log.
      {:error, _with_the_text} ->
        finish("a message was no JSON", state)
    end
  end

  # A server that hears nothing after its ping ends the connection.
  defp take([{:ping, bytes} | frames], state) do
    with {:noreply, state} <- write({:pong, bytes}, state), do: take(frames, state)
  end

  defp take([{:pong, _bytes} | frames], state), do: take(frames, state)

  defp take([{:close, code, words} | _frames], state) do
    with {:noreply, state} <- write(:close, state), do: finish({:remote, code, words}, state)
  end

  defp take([{:error, reason} | _frames], state), do: finish(reason, state)

  defp write(frame, state) do
    {:ok, websocket, bytes} = WebSocket.encode(state.websocket, frame)
    state = %{state | websocket: websocket}

    case WebSocket.stream_request_body(state.conn, state.ref, bytes) do
      {:ok, conn} -> {:noreply, %{state | conn: conn}}
      {:error, conn, reason} -> finish(reason, %{state | conn: conn})
    end
  end

  # A connection that ends is ordinary, so it is no crash. The owner decides what it means.
  defp finish(reason, state), do: {:stop, {:shutdown, reason}, state}

  defp now, do: System.monotonic_time(:millisecond)
end
