defmodule OracWeb.SignInLive do
  @moduledoc """
  The one key that a person needs before all others: the sign-in at Home Assistant.

  Until somebody has signed in, every other page leads here.
  """
  use OracWeb, :live_view

  import OracWeb.Parts, only: [button_name: 1]
  import OracWeb.Screens, only: [lost: 1]

  alias Orac.HomeAssistant.SignIn

  @doc "For every other page."
  def on_mount(:first, _params, _session, socket) do
    if connected?(socket), do: :ok = SignIn.subscribe()

    if SignIn.needed?(),
      do: {:halt, redirect(socket, to: ~p"/sign-in")},
      else: {:cont, attach_hook(socket, :sign_in, :handle_info, &hear/2)}
  end

  # Somebody took the login of Orac away in Home Assistant.
  defp hear({:sign_in, true}, socket), do: {:halt, redirect(socket, to: ~p"/sign-in")}
  defp hear({:sign_in, false}, socket), do: {:halt, socket}
  defp hear(_something_else, socket), do: {:cont, socket}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: :ok = SignIn.subscribe()

    if SignIn.needed?(),
      do: {:ok, assign(socket, page_title: "Sign in", pushed?: false)},
      else: {:ok, redirect(socket, to: ~p"/")}
  end

  @impl true
  def handle_info({:sign_in, false}, socket), do: {:noreply, redirect(socket, to: ~p"/")}
  def handle_info({:sign_in, true}, socket), do: {:noreply, socket}

  # The browser alone can send the form, and `phx-trigger-action` asks it to.
  @impl true
  def handle_event("push", _button, socket), do: {:noreply, assign(socket, pushed?: true)}

  @impl true
  def render(assigns) do
    # The page hears that one button and no other key, because a person can begin to type their password too early.
    ~H"""
    <main id="screen" class="frame" phx-window-keydown="push" phx-key={Buttons.name(:push)}>
      <.form
        for={%{}}
        id="sign-in"
        action={~p"/sign-in"}
        phx-trigger-action={@pushed?}
        class="grid flex-1 place-content-center justify-items-center gap-6"
      >
        <p :if={trouble = @flash["error"]} role="alert" class="trouble">{trouble}</p>
        <button class="tile light flex-row items-center gap-3 bg-yellow px-8 py-6 text-ink">
          <span class="tile-text">Sign in with Home Assistant</span>
          <.button_name action={:push} />
        </button>
      </.form>
    </main>
    <.lost />
    """
  end
end
