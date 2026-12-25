defmodule OracWeb.ByHand do
  @moduledoc """
  Has a person opened this page by themselves, or has another site opened it?

  The person can still be busy with the other site then. So such a page waits before it takes a push
  (`assets/js/by_hand.js`), and each page says which of the two it is.

  At `http://`, a browser does not say where the person comes from. But when another site opens the page, the browser keeps
  back a cookie with `SameSite=Strict`. It sends this cookie when a person opens the page by its address, from the Home Screen
  or from another app, and when Orac's own page does.

  A browser that opens Orac for the first time has no such cookie. Safari also keeps it back when a person types Orac's
  address in a tab that shows another site. Those pages wait too.

  The cookie is the same for everybody. So it says nothing about a person or a browser.
  """
  @behaviour Plug

  import Plug.Conn

  @cookie "by_hand"
  @a_year 365 * 24 * 60 * 60

  @impl Plug
  def init(options), do: options

  @impl Plug
  def call(conn, _options) do
    conn
    |> assign(:by_hand?, Map.has_key?(conn.cookies, @cookie))
    |> put_resp_cookie(@cookie, "yes", max_age: @a_year, same_site: "Strict")
  end
end
