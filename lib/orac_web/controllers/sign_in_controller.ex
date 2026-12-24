defmodule OracWeb.SignInController do
  @moduledoc """
  The way to Home Assistant's own login page, and the way back. `Orac.HomeAssistant.SignIn` does the rest.

  The person can come back in another browser: from the app on a phone, that page opens in the browser of the phone. So
  no cookie holds the sign-in. It goes along with the person, in a form that only Orac can read.
  """
  use OracWeb, :controller

  require Logger

  alias Orac.HomeAssistant.SignIn

  # In seconds. A person can have to look for their password.
  @lasts 600

  plug :only_when_needed

  # The browser says under which address it has opened Orac. Orac cannot know that, because something can stand in front
  # of it, eg for https.
  def begin(conn, _nothing) do
    [orac] = get_req_header(conn, "origin")
    begun = SignIn.begin(orac)
    redirect(conn, external: SignIn.page(begun, Phoenix.Token.encrypt(conn, "sign in", begun)))
  end

  # Whatever went wrong, the page has the key for the next try.
  def finish(conn, params) do
    with {:error, reason} <- finish_with(conn, params),
         do: Logger.warning("Nobody has signed in for Orac at Home Assistant: #{inspect(reason)}")

    redirect(conn, to: ~p"/")
  end

  defp finish_with(conn, %{"code" => code, "state" => state}) do
    with {:ok, begun} <- Phoenix.Token.decrypt(conn, "sign in", state, max_age: @lasts),
         do: SignIn.finish(begun, code)
  end

  defp finish_with(_conn, _params), do: {:error, :no_code}

  # Nobody at home changes the login that Orac has.
  defp only_when_needed(conn, _options) do
    if SignIn.needed?(), do: conn, else: conn |> redirect(to: ~p"/") |> halt()
  end
end
