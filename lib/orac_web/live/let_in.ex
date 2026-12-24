defmodule OracWeb.LetIn do
  @moduledoc """
  The tile that opens Orac's own port for the phones and the tablets at home, and closes it again.

  It is for an administrator, on Orac's page inside Home Assistant (`OracWeb.Doors`). The port changes only when Orac
  starts again, so after a push every page is away for a few seconds.
  """
  use OracWeb, :live_component

  import OracWeb.Parts

  require Logger

  alias Orac.HomeAssistant.App
  alias OracWeb.Doors

  @impl true
  def mount(socket), do: {:ok, assign(socket, state: if(Doors.port_open?(), do: :on, else: :off))}

  @impl true
  def handle_event("push", _nothing, socket) do
    open? = not Doors.port_open?()

    {:noreply,
     socket |> assign(state: :changing) |> start_async(:port, fn -> App.open_port(open?) end)}
  end

  # Orac now goes away, and this page with it.
  @impl true
  def handle_async(:port, {:ok, :ok}, socket), do: {:noreply, socket}

  def handle_async(:port, {_how, reason}, socket) do
    Logger.error("Home Assistant did not change Orac's port: #{inspect(reason)}")
    {:noreply, assign(socket, state: :failed)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex-none">
      <.tile
        id="let-in"
        name="Let phones and tablets in"
        state={@state}
        ring?={false}
        class="w-full min-h-14"
        phx-click="push"
        phx-target={@myself}
      />
    </div>
    """
  end
end
