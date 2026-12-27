defmodule Orac.HomeAssistant.App do
  @moduledoc """
  Orac as an app of Home Assistant OS.

  The Supervisor is the part of Home Assistant OS that runs the apps. It starts Orac with a token in `SUPERVISOR_TOKEN`.
  That token opens Home Assistant for Orac, so nobody signs in or types one. With it, Orac also asks the Supervisor about
  itself, and changes its own port.

  `config :orac, :supervisor` is set only there (config/runtime.exs):

  - `:url`: where the Supervisor is
  - `:machine`: the name of the computer that Home Assistant runs on. Home Assistant shares each port with its computer, so
    its own name leads there.
  - `:numbers`: the numbers that Orac's own port can get
  """

  require Logger

  alias Orac.{JsonRequest, Wyoming}

  # In the settings of the app, the port has this name.
  @port "4650/tcp"

  # In milliseconds. The computer is not further away than the Supervisor, so it answers at once.
  @patience 1_000

  @typedoc """
  - `:path`: how each path of Orac's pages starts inside Home Assistant
  - `:sidebar_port`: where the Supervisor brings the requests for them
  - `:port`: the number of Orac's own port, which the phones and the tablets at home open, or `nil` while it is closed
  """
  @type about :: %{
          path: String.t(),
          sidebar_port: :inet.port_number(),
          port: :inet.port_number() | nil
        }

  @doc "Does Home Assistant OS run this Orac?"
  @spec here?() :: boolean()
  def here?, do: Application.get_env(:orac, :supervisor) != nil

  @doc "The token, from where the Supervisor put it. Read it at the moment of use, and keep it nowhere."
  @spec token() :: {:ok, String.t()} | {:error, :no_token}
  def token do
    with :error <- System.fetch_env("SUPERVISOR_TOKEN"), do: {:error, :no_token}
  end

  @doc "What the Supervisor says about Orac."
  @spec about() :: {:ok, about()} | {:error, term()}
  def about do
    with {:ok, about} <- ask(:get, "/addons/self/info") do
      %{"ingress_entry" => path, "ingress_port" => sidebar_port, "network" => ports} = about
      {:ok, %{path: path, sidebar_port: sidebar_port, port: ports[@port]}}
    end
  end

  @doc "What a person typed on the page `Configuration` of the app. A key can be in it, so keep none of it."
  @spec settings() :: {:ok, map()} | {:error, term()}
  def settings, do: ask(:get, "/addons/self/options/config")

  @doc """
  At its first start in Home Assistant, Orac puts itself into the sidebar, and asks for a new start after each crash.

  It does that once. So a person who takes Orac out of the sidebar keeps it out. `folder` is where Orac keeps what is its
  own.
  """
  @spec move_in(Path.t()) :: :ok
  def move_in(folder) do
    mark = Path.join(folder, "moved_in")

    with false <- File.exists?(mark),
         {:ok, _nothing} <-
           ask(:post, "/addons/self/options", %{ingress_panel: true, watchdog: true}) do
      File.mkdir_p!(folder)
      File.write!(mark, "")
    else
      true -> :ok
      {:error, reason} -> Logger.warning("Orac is not in the sidebar yet: #{inspect(reason)}")
    end
  end

  @doc """
  Tells Home Assistant that Orac answers a voice assistant at this port. A person then finds it there with the things that
  Home Assistant has discovered, and nothing happens until they add it.

  This goes out at each start, because Orac can have another name in the network of the apps then. The Supervisor knows a
  message that it has already.
  """
  @spec announce_voice(:inet.port_number()) :: :ok | {:error, term()}
  def announce_voice(port) do
    {:ok, name} = :inet.gethostname()
    message = %{service: Wyoming.integration(), config: %{uri: "tcp://#{name}:#{port}"}}
    with {:ok, _its_id} <- ask(:post, "/discovery", message), do: :ok
  end

  @doc """
  Opens the port for the phones and the tablets at home, or closes it.

  The port changes only when Orac starts again, and the Supervisor does that at once. So every page is away for a few
  seconds, and an answer comes only when something went wrong.

  The port gets the first number that no other program has. With a number that is in use, Orac would not start again, and
  nobody could push the tile a second time.
  """
  @spec open_port(boolean()) :: :ok | {:error, term()}
  def open_port(true) do
    with {:ok, number} <- free_number(),
         do: change_port(number, "open, with the number #{number}")
  end

  def open_port(false), do: change_port(nil, "closed")

  defp change_port(number, so) do
    with {:ok, _nothing} <- ask(:post, "/addons/self/options", %{network: %{@port => number}}) do
      Logger.info("Orac starts again, and then its own port is #{so}")
      with {:ok, _nothing} <- ask(:post, "/addons/self/restart", %{}), do: :ok
    end
  end

  defp free_number do
    machine = String.to_charlist(setting(:machine))

    case Enum.find(setting(:numbers), &nobody_answers?(machine, &1)) do
      nil -> {:error, :no_free_number}
      number -> {:ok, number}
    end
  end

  defp nobody_answers?(machine, number) do
    case :gen_tcp.connect(machine, number, [], @patience) do
      {:ok, socket} ->
        :gen_tcp.close(socket)
        false

      {:error, _reason} ->
        true
    end
  end

  defp setting(name), do: :orac |> Application.fetch_env!(:supervisor) |> Keyword.fetch!(name)

  defp ask(method, path, body \\ nil) do
    {:ok, token} = token()
    url = setting(:url) <> path
    headers = [{"authorization", "Bearer " <> token}]

    answer =
      case method do
        :get -> JsonRequest.get(url, headers)
        :post -> JsonRequest.post(url, {:json, body}, headers)
      end

    case answer do
      {:ok, {200, %{"data" => data}}} -> {:ok, data}
      {:ok, {status, json}} -> {:error, {status, json["message"]}}
      {:error, reason} -> {:error, reason}
    end
  end
end
