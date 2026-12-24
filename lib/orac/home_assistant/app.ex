defmodule Orac.HomeAssistant.App do
  @moduledoc """
  Orac as an app of Home Assistant OS.

  The Supervisor is the part of Home Assistant OS that runs the apps. It starts Orac with a token in `SUPERVISOR_TOKEN`.
  That token opens Home Assistant for Orac, so nobody signs in or types one. With it, Orac also asks the Supervisor about
  itself, and changes its own port.

  `config :orac, :supervisor` says where the Supervisor is. It is set only there (config/runtime.exs).
  """

  require Logger

  alias Orac.JsonRequest

  # In the settings of the app, the port has this name.
  @port "4650/tcp"
  @port_number 4650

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
  Opens the port for the phones and the tablets at home, or closes it.

  The port changes only when Orac starts again, and the Supervisor does that at once. So every page is away for a few
  seconds, and an answer comes only when something went wrong.
  """
  @spec open_port(boolean()) :: :ok | {:error, term()}
  def open_port(open?) do
    ports = %{@port => if(open?, do: @port_number)}

    with {:ok, _nothing} <- ask(:post, "/addons/self/options", %{network: ports}) do
      Logger.info(
        "Orac starts again, and then its own port is #{if open?, do: "open", else: "closed"}"
      )

      with {:ok, _nothing} <- ask(:post, "/addons/self/restart", %{}), do: :ok
    end
  end

  defp ask(method, path, body \\ nil) do
    {:ok, token} = token()
    url = Application.fetch_env!(:orac, :supervisor) <> path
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
