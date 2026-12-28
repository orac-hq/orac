defmodule Orac.HomeAssistant.OneQuestion do
  @moduledoc """
  One question to Home Assistant's WebSocket API, with another login than the one of Orac. The connection ends with the
  answer.

  The picture of a camera has a connection of its own too (`Orac.Cameras.Picture`). Everything else on this API goes over the
  link (`Orac.HomeAssistant.Link`).
  """

  alias Orac.HomeAssistant.Wire
  alias Orac.JsonSocket

  # In milliseconds, for the connection and for each word of Home Assistant.
  @patience 3_000

  @spec ask(url :: String.t(), token :: String.t(), type :: String.t()) ::
          {:ok, term()} | {:error, term()}
  def ask(url, token, type) do
    # A socket tells everything to the process that opened it. This one lives for the question alone, so no late word of the
    # socket finds the caller.
    fn -> open(url, token, Wire.question(1, type, %{})) end
    |> Task.async()
    |> Task.await(:infinity)
  end

  defp open(url, token, question) do
    Process.flag(:trap_exit, true)

    with {:ok, socket} <- JsonSocket.start_link(url, @patience) do
      answer = hear(socket, token, question)
      Process.exit(socket, :kill)
      answer
    end
  end

  defp hear(socket, token, question) do
    receive do
      {:from_socket, ^socket, message} ->
        case Wire.read(message) do
          :sign_in_first -> say(socket, Wire.sign_in(token), token, question)
          :signed_in -> say(socket, question, token, question)
          {:answer, 1, answer} -> answer
          {:sign_in_refused, why} -> {:error, why}
        end

      {:EXIT, ^socket, reason} ->
        {:error, reason}
    after
      @patience -> {:error, :no_answer_in_time}
    end
  end

  defp say(socket, message, token, question) do
    :ok = JsonSocket.send_message(socket, message)
    hear(socket, token, question)
  end
end
