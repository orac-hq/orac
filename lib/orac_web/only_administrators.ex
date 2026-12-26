defmodule OracWeb.OnlyAdministrators do
  @moduledoc """
  Stands in front of the pages that only an administrator of Home Assistant can open: the files and the trusted phones.

  Eg in Docker, a person says first who they are. That sign-in at Orac's own port can be 30 days old, so Home Assistant says once
  more whether they are still an administrator. Inside Home Assistant, the person has their right from the Supervisor just now.

  Its argument says which page of `OracWeb.SignInLive` leads there. The page itself gets `@ask` for its own questions, because
  before each change Home Assistant has to say it again (`OracWeb.Person.now/2`).
  """
  use OracWeb, :verified_routes

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [push_navigate: 2, put_flash: 3, redirect: 2]

  alias Orac.HomeAssistant
  alias Orac.HomeAssistant.SignIn
  alias OracWeb.{Doors, Person, SignInLive}

  def on_mount(page, _params, _session, %{assigns: %{person: %{administrator?: false}}} = socket),
    do: {:halt, lead_away(socket, page)}

  def on_mount(page, _params, session, %{assigns: %{person: person}} = socket) do
    # A test answers for Home Assistant.
    ask = Map.get(session, "ask", &HomeAssistant.ask/2)

    case Doors.inside?() || Person.administrator_now(person, ask) do
      {:error, sentence} -> {:halt, socket |> put_flash(:error, sentence) |> lead_away(page)}
      _still_an_administrator -> {:cont, assign(socket, :ask, ask)}
    end
  end

  defp lead_away(socket, page) do
    if SignIn.possible?(),
      do: redirect(socket, to: SignInLive.way(page)),
      else: push_navigate(socket, to: ~p"/settings")
  end
end
