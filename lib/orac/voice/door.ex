defmodule Orac.Voice.Door do
  @moduledoc """
  The port at which Home Assistant finds the voice of Orac.

  A person has to sign in for nothing there, so this door asks each connection where it comes from. Only the computer of
  Home Assistant gets in, and what runs on the same computer as Orac. When Orac finds Home Assistant at `localhost`, nobody
  else can reach the port at all.

  Inside Home Assistant OS, Orac also tells Home Assistant of this port. A person then finds Orac there with the other things
  that Home Assistant has discovered. Everywhere else, they type the address.
  """

  require Logger

  alias Orac.HomeAssistant.App
  alias Orac.Voice.Connection

  # A person types it in Home Assistant, so it stays the same.
  @port 10_460

  # In milliseconds. Home Assistant sends one sentence and then waits. So this is longer than each answer can take. When Orac
  # stops, a connection gets as long as one of a page.
  @timing [read_timeout: 300_000, shutdown_timeout: 500]

  @doc """
  Opens the port. When another program has it, the log says so, and Orac runs without a voice.

  - `:from`: the computer of Home Assistant, by its name or its address.
  - `:port`: another port, for a test.
  - `:measures?`: whether Home Assistant says when a command is over, and Orac only measures it (`Orac.Voice.Trial`).
  - `:house` and `:files`: other names for these two processes, and `:alarms`: the options of `Orac.Alarms.missed/2`, for a test.
    `:speech_to_text` and `:words` are another `Orac.Voice.SpeechToText` and what finds the words, also for a test.
  """
  @spec start_link(keyword()) :: Supervisor.on_start()
  def start_link(opts) do
    from = Keyword.fetch!(opts, :from)
    port = Keyword.get(opts, :port, @port)

    server = [
      port: port,
      transport_options: [ip: address(from)],
      handler_module: Connection,
      handler_options: Connection.new(opts),
      # Few people speak at the same moment.
      num_acceptors: 2
    ]

    case ThousandIsland.start_link(server ++ @timing) do
      {:ok, door} ->
        if App.here?(), do: tell_home_assistant(door)
        {:ok, door}

      {:error, reason} ->
        Logger.error("Orac has no voice, because port #{port} did not open: #{why(reason)}")
        :ignore
    end
  end

  defp why({:shutdown, {:failed_to_start_child, _listener, reason}}) when is_atom(reason),
    do: :inet.format_error(reason)

  defp why(reason), do: inspect(reason)

  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts),
    do: %{id: __MODULE__, start: {__MODULE__, :start_link, [opts]}, type: :supervisor}

  defp address(from) when from in ["localhost", "127.0.0.1"], do: {127, 0, 0, 1}
  defp address(_another_computer), do: {0, 0, 0, 0}

  defp tell_home_assistant(door) do
    {:ok, {_address, port}} = ThousandIsland.listener_info(door)

    with {:error, reason} <- App.announce_voice(port),
         do: Logger.warning("Home Assistant did not hear of Orac's voice: #{inspect(reason)}")
  end

  @doc "Whether a connection from this address can come in. A name can get another address at any time, so each one asks anew."
  @spec lets_in?(:inet.ip4_address(), from :: String.t()) :: boolean()
  def lets_in?({127, _, _, _}, _from), do: true

  def lets_in?(address, from) do
    case :inet.getaddrs(String.to_charlist(from), :inet) do
      {:ok, addresses} -> address in addresses
      {:error, _nobody_knows_this_name} -> false
    end
  end
end
