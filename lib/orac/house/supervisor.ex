defmodule Orac.House.Supervisor do
  @moduledoc """
  Runs the house and its link to Home Assistant.

  The house starts first. If the link fails, only the link starts again, and the house keeps what it last knew. If the house
  fails, both start again, because the new one has heard nothing yet.
  """

  use Supervisor

  alias Orac.Files
  alias Orac.House.{Server, Since}

  @spec start_link(keyword()) :: Supervisor.on_start()
  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    {link, link_opts} = Application.fetch_env!(:orac, :home_assistant)

    Supervisor.init(
      [
        {Server, files: Files.Server, link: {link, link}, since: Since},
        {link, [owner: Server, plans: &Server.plans/0] ++ link_opts}
      ],
      strategy: :rest_for_one
    )
  end
end
