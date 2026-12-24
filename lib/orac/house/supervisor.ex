defmodule Orac.House.Supervisor do
  @moduledoc """
  Runs the house and its link to Home Assistant.

  The house starts first. If the link fails, only the link starts again, and the house keeps what
  it last knew.
  """

  use Supervisor

  alias Orac.House.{Plan, Server}

  @spec start_link(keyword()) :: Supervisor.on_start()
  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    {link, link_opts} = Application.fetch_env!(:orac, :home_assistant)

    plans =
      :orac
      |> Application.app_dir("priv/harmony.json")
      |> Plan.load!(Application.fetch_env!(:orac, :rooms))

    Supervisor.init(
      [
        {Server, plans: plans, link: {link, link}},
        {link, [owner: Server, plans: plans] ++ link_opts}
      ],
      strategy: :rest_for_one
    )
  end
end
