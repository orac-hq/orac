defmodule Orac.Cameras.Picture do
  @moduledoc """
  One picture of a camera for one phone, as `Orac.Cameras.look/3` says. This process passes the words before it on.

  It has a connection to Home Assistant of its own, and that one ends with it. So whatever ends the picture here ends it there too. And
  nothing that comes from a camera can break the connection of the house.

  These words have addresses in the home and the keys of the picture, and an error can have the password of the camera. So none of them is
  in the log, and none stays here.
  """

  use GenServer

  require Logger

  alias Orac.{HomeAssistant, House, JsonSocket}
  alias Orac.HomeAssistant.Wire

  @typedoc "Who looks at which camera: `looker` gets the messages with this `ref`, and `house` hears how it went."
  @type look :: %{
          looker: pid(),
          ref: reference(),
          house: GenServer.server(),
          entity: String.t(),
          offer: String.t(),
          address: HomeAssistant.address()
        }

  @doc """
  Starts it for the process `looker`. It ends in an ordinary way when that one ends, and also when Orac stops while somebody looks. When
  this one breaks, `looker` ends too.
  """
  @spec start(look()) :: GenServer.on_start()
  def start(look), do: GenServer.start(__MODULE__, look)

  # With this flag, the end of the looker comes as a message. Without it, the connection would stay after an ordinary end. With
  # `GenServer.start_link/2`, this process would end for the same reason as the looker, and the log would call that a crash.
  @impl true
  def init(%{looker: looker} = look) do
    Process.flag(:trap_exit, true)
    Process.link(looker)
    {:ok, Map.merge(look, %{token: nil, socket: nil, answered?: false}), {:continue, :connect}}
  end

  # The token comes first, because Home Assistant logs each caller that does not sign in.
  @impl true
  def handle_continue(:connect, %{address: address} = look) do
    with {:ok, token} <- address.token.(),
         {:ok, socket} <- JsonSocket.start_link(address.url, address.patience) do
      address.clock.(:too_late, address.silence)
      {:noreply, %{look | token: token, socket: socket}}
    else
      {:error, _reason} -> over(look, "no connection for it")
    end
  end

  @impl true
  def handle_info({:from_socket, socket, message}, %{socket: socket} = look),
    do: hear(Wire.of_a_picture(message), look)

  def handle_info({:EXIT, socket, _reason}, %{socket: socket} = look),
    do: over(look, "the connection for it ended")

  def handle_info({:EXIT, looker, _reason}, %{looker: looker} = look), do: {:stop, :normal, look}

  def handle_info(:too_late, %{answered?: false} = look),
    do: no_picture(look, "no answer in time")

  def handle_info(:too_late, look), do: {:noreply, look}

  @impl true
  def terminate(_reason, %{socket: nil}), do: :ok
  def terminate(_reason, %{socket: socket}), do: Process.exit(socket, :kill)

  defp hear(:sign_in_first, look) do
    JsonSocket.send_message(look.socket, Wire.sign_in(look.token))
    {:noreply, %{look | token: nil}}
  end

  defp hear(:signed_in, look) do
    Logger.debug("To Home Assistant: the offer of a phone for #{look.entity}")
    JsonSocket.send_message(look.socket, Wire.picture(1, look.entity, look.offer))
    {:noreply, %{look | offer: nil}}
  end

  defp hear({:sign_in_refused, _its_words}, look), do: over(look, "it refused the sign-in")

  defp hear({:answer, _sdp} = answer, look) do
    House.Server.looked(look.house, look.entity, :ok)
    tell(look, answer)
    {:noreply, %{look | answered?: true}}
  end

  defp hear({:candidate, _candidate} = candidate, look) do
    tell(look, candidate)
    {:noreply, look}
  end

  defp hear({:error, code}, look), do: no_picture(look, code)
  defp hear(:of_no_use, look), do: {:noreply, look}

  defp no_picture(look, why), do: ends(look, :no_picture, why)
  defp over(look, why), do: ends(look, :over, why)

  # The phone gets only the one word, and the log says why. The error of a connection stays out of both, because it can have an address or
  # the words of Home Assistant in it.
  defp ends(look, word, why) do
    House.Server.looked(look.house, look.entity, {:error, why})
    tell(look, word)
    {:stop, :normal, look}
  end

  defp tell(%{looker: looker, ref: ref}, message), do: send(looker, {:camera, ref, message})
end
