defmodule Orac.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    Orac.SecretFreeFormatter.install()
    Orac.CrashReports.install()

    children = [
      OracWeb.Telemetry,
      {DNSCluster, query: Application.get_env(:orac, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Orac.PubSub},
      Orac.House.Supervisor,
      Orac.Chat.Supervisor,
      {OracWeb.Endpoint,
       secret_key_base: OracWeb.SigningKey.read!(Application.fetch_env!(:orac, :data))}
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Orac.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    OracWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
