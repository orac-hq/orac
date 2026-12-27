defmodule OracWeb.ErrorHTML do
  @moduledoc """
  What a browser gets when a request fails.

  When the fault is Orac's own, eg because a part of it has just ended, that is a page with the same words as each page
  that has lost Orac. It asks again until that page or the first one comes (`assets/js/failed.js`). On the Home Screen of
  a phone, a person has no button for that. Nothing of the house is on it, because the house can be what gives no answer.

  Any other fault stays there with its name, eg `Not Found`.
  """

  use OracWeb, :html

  alias OracWeb.{Doors, Layouts, Router, Screens}

  def render("5" <> _own_fault, %{conn: conn}) do
    # The request can have failed before the router knows by which door it came in.
    Doors.call(conn, Doors.init([]))
    assigns = %{again: if(page?(conn), do: "yes", else: "no")}

    ~H"""
    <Layouts.page>
      <:head>
        <title>Orac</title>
        <meta name="again" content={@again} />
        <meta name="first-page" content={~p"/"} />
        <script defer type="text/javascript" src={~p"/assets/js/failed.js"}>
        </script>
      </:head>
      <div id="lost" class="frame">
        <Screens.message id="lost-says" why={:no_answer} />
      </div>
    </Layouts.page>
    """
  end

  def render(template, _assigns), do: Phoenix.Controller.status_message_from_template(template)

  # Only a page can come a second time. What a form has sent goes out once, and so does the word that a person brings
  # from the sign-in of Home Assistant.
  defp page?(%{method: method, request_path: path, host: host}),
    do: match?(%{phoenix_live_view: _page}, Phoenix.Router.route_info(Router, method, path, host))
end
