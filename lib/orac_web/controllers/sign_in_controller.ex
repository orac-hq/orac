defmodule OracWeb.SignInController do
  @moduledoc """
  The way to Home Assistant's own login page, and the way back. `Orac.HomeAssistant.SignIn` does the rest.

  A person goes there for one of two things: to give Orac a login of its own, or to change the files of the house. For the
  files, Orac has to know who they are, and the browser in which they come back keeps that (`OracWeb.Person`).

  The person can come back in another browser: from the app on a phone, that page opens in the browser of the phone. So
  no cookie holds the sign-in. It goes along with the person, in a form that only Orac can read, and it says for which of
  the two things it is.
  """
  use OracWeb, :controller

  require Logger

  alias Orac.HomeAssistant.SignIn
  alias OracWeb.{Endpoint, Person}

  # In seconds. A person can have to look for their password.
  @lasts 600

  # Nobody at home changes the login that Orac has.
  def begin(conn, _nothing) do
    if SignIn.needed?(), do: go(conn, :orac), else: redirect(conn, to: ~p"/")
  end

  # That page knows where a person has to go who cannot do this now.
  def begin_for_files(conn, _nothing) do
    if SignIn.possible?() and not SignIn.needed?(),
      do: go(conn, :files),
      else: redirect(conn, to: ~p"/sign-in/files")
  end

  # The browser says under which address it has opened Orac. Orac cannot know that, because something can stand in front
  # of it, eg for https.
  #
  # Before the person types a password, Orac tries to reach Home Assistant itself.
  defp go(conn, what_for) do
    [orac] = get_req_header(conn, "origin")

    case SignIn.reach() do
      :ok ->
        begun = SignIn.begin(orac)
        state = Phoenix.Token.encrypt(conn, "sign in", {what_for, begun})
        redirect(conn, external: SignIn.page(begun, state))

      {:error, reason} ->
        try_again(conn, what_for, reason)
    end
  end

  def finish(conn, params) do
    case brought(conn, params) do
      {:ok, {{:orac, begun}, code}} -> for_orac(conn, begun, code)
      {:ok, {{:files, begun}, code}} -> for_files(conn, begun, code)
      {:error, reason} -> try_again(conn, if(SignIn.needed?(), do: :orac, else: :files), reason)
    end
  end

  defp brought(conn, %{"code" => code, "state" => state}) do
    with {:ok, begun} <- Phoenix.Token.decrypt(conn, "sign in", state, max_age: @lasts),
         do: {:ok, {begun, code}}
  end

  defp brought(_conn, _params), do: {:error, :no_code}

  # Somebody else can have signed in for Orac meanwhile.
  defp for_orac(conn, begun, code) do
    case SignIn.needed?() && SignIn.finish(begun, code) do
      {:error, reason} -> try_again(conn, :orac, reason)
      _it_has_a_login -> redirect(conn, to: ~p"/")
    end
  end

  defp for_files(conn, begun, code) do
    with {:ok, id} <- SignIn.who(begun, code),
         {:ok, %{administrator?: true} = person} <- right_of_now(id) do
      conn
      |> put_session("person", Person.keep(person))
      |> put_session("live_socket_id", "signed-in:#{Base.encode16(:crypto.strong_rand_bytes(8))}")
      |> redirect(to: ~p"/files")
    else
      {:ok, _somebody_else} ->
        try_again(conn, :files, {:says, "You are not an administrator of Home Assistant."})

      {:error, reason} ->
        try_again(conn, :files, reason)
    end
  end

  # Orac asks for it as before each change. So a login of Orac that is too weak for that question shows itself here, and not
  # when the person has typed something.
  defp right_of_now(id) do
    with {:error, sentence} <- Person.now(%{id: id, administrator?: false}),
         do: {:error, {:says, sentence}}
  end

  # The other open pages of this browser lose the right too: each one connects again. The answer goes first, because it takes
  # the person out of the cookie.
  def sign_out(conn, _nothing) do
    pages = get_session(conn, "live_socket_id")

    conn =
      conn
      |> delete_session("person")
      |> delete_session("live_socket_id")
      |> redirect(to: ~p"/settings")

    if pages, do: Endpoint.broadcast(pages, "disconnect", %{})
    conn
  end

  # The page has the key for the next try.
  defp try_again(conn, what_for, reason) do
    Logger.warning("Nobody has signed in at Home Assistant: #{inspect(reason)}")
    page = if what_for == :files, do: ~p"/sign-in/files", else: ~p"/sign-in"
    conn |> put_flash(:error, in_words(reason)) |> redirect(to: page)
  end

  defp in_words({:says, sentence}), do: sentence

  defp in_words({:no_answer, home_assistant, _reason}),
    do: "Orac cannot reach Home Assistant at #{home_assistant}."

  defp in_words(_reason), do: "That did not work. Try again."
end
