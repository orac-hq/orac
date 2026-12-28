defmodule OracWeb.SignInLive do
  @moduledoc """
  The one key that a person needs before all others: the sign-in at Home Assistant.

  Until somebody has signed in for Orac, every other page leads here. Later, only the pages of an administrator do, eg Files
  with `/sign-in/files`, because they have to know who the person is (`OracWeb.OnlyAdministrators`).

  A push on the key sends a form to `OracWeb.SignInController`, and that leads to Home Assistant's own login page. So Orac
  never sees a password. Each open page hears when Orac gets its login or loses it, and then goes to where the person needs to
  be.
  """
  use OracWeb, :live_view

  import OracWeb.Parts, only: [button_name: 1]
  import OracWeb.Screens, only: [lost: 1, name_key: 1]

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

    case elsewhere(socket.assigns.live_action, SignIn.needed?()) do
      nil -> {:ok, assign(socket, page_title: "Sign in", pushed?: false)}
      page -> {:ok, redirect(socket, to: page)}
    end
  end

  @impl true
  def handle_info({:sign_in, needed?}, socket) do
    case elsewhere(socket.assigns.live_action, needed?) do
      nil -> {:noreply, socket}
      page -> {:noreply, redirect(socket, to: page)}
    end
  end

  # The page that a person needs in the place of this one, or `nil` when they are right here.
  defp elsewhere(:orac, needed?), do: if(not needed?, do: ~p"/")
  defp elsewhere(_page, true), do: ~p"/sign-in"
  defp elsewhere(_page, false), do: if(not SignIn.possible?(), do: ~p"/settings")

  # The page that the person wants to open.
  defp name(:files), do: "Files"
  defp name(:phones), do: "Trusted phones"

  @doc "Where a person signs in who wants to open this page."
  @spec way(:orac | :files | :phones) :: String.t()
  def way(:orac), do: ~p"/sign-in"
  def way(:files), do: ~p"/sign-in/files"
  def way(:phones), do: ~p"/sign-in/phones"

  # The browser alone can send the form, and `phx-trigger-action` asks it to.
  @impl true
  def handle_event("push", _button, socket), do: {:noreply, assign(socket, pushed?: true)}
  def handle_event("leave", _to, socket), do: {:noreply, redirect(socket, to: ~p"/settings")}

  @impl true
  def render(assigns) do
    # The page hears that one button and no other key, because a person can begin to type their password too early.
    ~H"""
    <main
      id="screen"
      class="frame"
      data-screen={@live_action != :orac && @live_action}
      phx-window-keydown="push"
      phx-key={Buttons.name(:push)}
    >
      <.name_key
        :if={@live_action != :orac}
        to={:settings}
        label={"#{name(@live_action)}, back to the settings"}
        asks?={true}
      >
        {name(@live_action)}
      </.name_key>
      <.form
        for={%{}}
        id="sign-in"
        action={way(@live_action)}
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
