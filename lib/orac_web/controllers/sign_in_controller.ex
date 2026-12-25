defmodule OracWeb.SignInController do
  @moduledoc """
  The way to Home Assistant's own login page, and the way back. `Orac.HomeAssistant.SignIn` does the rest.

  A person goes there for one of three things: to give Orac a login of its own, to change the files of the house, or to set up
  its devices. For the last two, Orac has to know who they are, and the browser in which they come back keeps that
  (`OracWeb.Person`). An administrator who gave Orac its login is known too.

  The person can come back in another browser: from the app on a phone, that page opens in the browser of the phone. So
  no cookie holds the sign-in. It goes along with the person, in a form that only Orac can read, and it says for which of
  the three things it is.
  """
  use OracWeb, :controller

  require Logger

  alias Orac.HomeAssistant.{Codes, SignIn}
  alias OracWeb.{Endpoint, Person}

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

  # The key for it stands on the first page of the house, and that page can say why it did not work.
  def begin_to_set_up(conn, _nothing) do
    if SignIn.possible?() and not SignIn.needed?(),
      do: go(conn, :set_up),
      else: redirect(conn, to: ~p"/rooms")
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
      {:ok, {{what_for, begun}, code}} -> for_administrator(conn, what_for, begun, code)
      {:error, reason} -> try_again(conn, wanted(conn, params), reason)
    end
  end

  # A form that is too old still says what the person wanted.
  defp wanted(conn, params) do
    case SignIn.needed?() || read(conn, params["state"], :infinity) do
      true -> :orac
      {:ok, {:set_up, _begun}} -> :set_up
      _nobody_can_say -> :files
    end
  end

  defp brought(conn, %{"code" => code, "state" => state}) do
    with {:ok, begun} <- read(conn, state, Codes.lasts()), do: {:ok, {begun, code}}
  end

  defp brought(_conn, _params), do: {:error, :no_code}

  defp read(conn, state, lasts),
    do: Phoenix.Token.decrypt(conn, "sign in", state, max_age: lasts)

  # Somebody else can have signed in for Orac meanwhile.
  defp for_orac(conn, begun, code) do
    case SignIn.needed?() && SignIn.finish(begun, code) do
      {:error, reason} -> try_again(conn, :orac, reason)
      {:ok, %{administrator?: true} = person} -> conn |> keep(person) |> redirect(to: ~p"/")
      _it_has_a_login -> redirect(conn, to: ~p"/")
    end
  end

  defp for_administrator(conn, what_for, begun, code) do
    with {:ok, id} <- SignIn.who(begun, code),
         {:ok, %{administrator?: true} = person} <- right_of_now(id) do
      conn |> keep(person) |> redirect(to: goal(what_for))
    else
      {:ok, _somebody_else} ->
        try_again(conn, what_for, {:says, "You are not an administrator of Home Assistant."})

      {:error, reason} ->
        try_again(conn, what_for, reason)
    end
  end

  defp goal(:files), do: ~p"/files"
  defp goal(:set_up), do: ~p"/set-up"

  defp keep(conn, person) do
    conn
    |> put_session("person", Person.keep(person))
    |> put_session("live_socket_id", "signed-in:#{Base.encode16(:crypto.strong_rand_bytes(8))}")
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

  # That page has the key for the next try.
  defp try_again(conn, what_for, reason) do
    Logger.warning("Nobody has signed in at Home Assistant: #{inspect(reason)}")
    conn |> put_flash(:error, in_words(reason)) |> redirect(to: with_the_key(what_for))
  end

  defp with_the_key(:orac), do: ~p"/sign-in"
  defp with_the_key(:files), do: ~p"/sign-in/files"
  defp with_the_key(:set_up), do: ~p"/rooms"

  defp in_words({:says, sentence}), do: sentence

  defp in_words({:no_answer, home_assistant, _reason}),
    do: "Orac cannot reach Home Assistant at #{home_assistant}."

  defp in_words(:too_many_codes),
    do: "Too many tries. Try again in #{div(Codes.lasts(), 60)} minutes."

  defp in_words(_reason), do: "That did not work. Try again."
end
