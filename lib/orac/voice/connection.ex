defmodule Orac.Voice.Connection do
  @moduledoc """
  One connection of Home Assistant to the voice of Orac (`Orac.Voice`). They speak the protocol of `Orac.Wyoming`.

  Home Assistant opens one for each sentence, and closes it after the answer. It also closes it when the person says the wake
  word again, or pushes the button of the puck. Then this process ends, and so the chat knows that nobody waits any more.

  Over another connection, Home Assistant asks what Orac is. It is a service that does what a text says. It does not hear or
  speak itself.
  """

  use ThousandIsland.Handler

  require Logger

  alias Orac.{Files, House, Voice, Wyoming}
  alias Orac.Voice.Door
  alias ThousandIsland.Socket

  @enforce_keys [:from, :house, :files]
  defstruct [:from, :house, :files, :since, rest: ""]

  @doc "What a new connection begins with. The options are those of `Orac.Voice.Door.start_link/1`."
  @spec new(keyword()) :: %__MODULE__{}
  def new(opts) do
    %__MODULE__{
      from: Keyword.fetch!(opts, :from),
      house: Keyword.get(opts, :house, House.Server),
      files: Keyword.get(opts, :files, Files.Server)
    }
  end

  @impl ThousandIsland.Handler
  def handle_connection(socket, state) do
    {:ok, {address, _port}} = Socket.peername(socket)

    if Door.lets_in?(address, state.from) do
      {:continue, state}
    else
      Logger.warning(
        "Only Home Assistant can talk to Orac's voice, and it is at #{state.from}. " <>
          "So #{:inet.ntoa(address)} got no answer"
      )

      {:close, state}
    end
  end

  @impl ThousandIsland.Handler
  def handle_data(bytes, socket, state) do
    case Wyoming.read(state.rest <> bytes) do
      {:ok, events, rest} ->
        {:continue, Enum.reduce(events, %{state | rest: rest}, &take(&1, socket, &2))}

      :error ->
        Logger.warning("Something else than a voice assistant is at the port of Orac's voice")
        {:close, state}
    end
  end

  # What the chat of this sentence tells. After the answer, it can go on with something else.
  @impl GenServer
  def handle_info({:chat, chat}, {socket, %{since: since} = state}) when since != nil do
    case Voice.answer(chat, since) do
      :wait -> {:noreply, {socket, state}}
      answer -> {:noreply, {socket, say(answer, socket, state)}}
    end
  end

  def handle_info({:chat, _chat}, state), do: {:noreply, state}

  defp take({"describe", _nothing}, socket, state),
    do: send_out({"info", %{handle: [service()]}}, socket, state)

  defp take({"ping", data}, socket, state),
    do: send_out({"pong", Map.take(data, ["text"])}, socket, state)

  defp take({"transcript", %{"text" => "" <> text} = data}, socket, state) do
    context = data["context"] || %{}

    sentence = %{
      text: text,
      conversation: context["conversation_id"],
      satellite: context["satellite_id"]
    }

    case Voice.hear(sentence, state.house, state.files) do
      {:wait, since} -> %{state | since: since}
      answer -> say(answer, socket, state)
    end
  end

  # Each service leaves out what it does not know.
  defp take(_another_event, _socket, state), do: state

  # Home Assistant also says the text of `not-handled`.
  defp say({:says, text}, socket, state),
    do: send_out({"handled", %{text: text}}, socket, %{state | since: nil})

  defp say({:trouble, text}, socket, state),
    do: send_out({"not-handled", %{text: text}}, socket, %{state | since: nil})

  # When Home Assistant has hung up in this moment, this process hears of it next.
  defp send_out(event, socket, state) do
    _sent_or_gone = Socket.send(socket, Wyoming.write(event))
    state
  end

  # Home Assistant wants each of these fields, for the service and for its one model. With no languages, it takes each one.
  defp service do
    orac = %{
      name: "Orac",
      description: "One remote control for the whole house",
      attribution: %{name: "Orac", url: "https://github.com/builtwith-orac/orac"},
      installed: true,
      version: to_string(Application.spec(:orac, :vsn))
    }

    Map.merge(orac, %{models: [Map.put(orac, :languages, [])], supports_home_control: true})
  end
end
