defmodule Orac.OwnConnection do
  @moduledoc """
  A connection to a server that belongs to the process that opens it. It ends with that process at the latest, and then
  nothing is left of what went over it. Each web socket has one (`Orac.JsonSocket`), and so has each request with a sound
  (`Orac.JsonRequest.post_bytes/4`).

  A server on this computer can listen on a file in place of a port (Orac.SocketFile).
  """

  alias Mint.HTTP
  alias Orac.SocketFile

  # In milliseconds. A server that hangs must not hold anybody for long.
  @patience 3_000

  @doc "Opens it, also for a web socket. The options are those of Mint."
  @spec open(URI.t(), keyword()) :: {:ok, HTTP.t()} | {:error, term()}
  def open(%URI{} = uri, options \\ []) do
    scheme = if uri.scheme in ["https", "wss"], do: :https, else: :http
    ways = [timeout: @patience, send_timeout: @patience]
    options = [mode: :passive, protocols: [:http1], transport_opts: ways] ++ options

    case SocketFile.of(uri) do
      nil -> HTTP.connect(scheme, uri.host, uri.port, options)
      file -> HTTP.connect(scheme, {:local, file}, 0, [hostname: "localhost"] ++ options)
    end
  end

  @doc "Waits for all parts of an answer, until this moment of `System.monotonic_time(:millisecond)`."
  @spec answer(HTTP.t(), until :: integer()) ::
          {:ok, HTTP.t(), [Mint.Types.response()]}
          | {:error, HTTP.t(), Mint.Types.error(), [Mint.Types.response()]}
  def answer(conn, until), do: answer(conn, until, [])

  defp answer(conn, until, parts) do
    left = max(until - System.monotonic_time(:millisecond), 0)

    with {:ok, conn, more} <- HTTP.recv(conn, 0, left) do
      parts = parts ++ more

      if List.keymember?(parts, :done, 0),
        do: {:ok, conn, parts},
        else: answer(conn, until, parts)
    end
  end

  @doc "The body of an answer, or as much of it as these parts have."
  @spec body([Mint.Types.response()]) :: binary()
  def body(parts), do: for({:data, _request, bytes} <- parts, into: "", do: bytes)
end
