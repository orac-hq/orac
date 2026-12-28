defmodule OracWeb do
  @moduledoc """
  The web side of Orac: the pages that a person opens, and the requests of the native app.

  `OracWeb.Router` says which address leads where. `OracWeb.Doors` has the two doors to all of that: a port for the phones and
  the tablets at home, and the page inside Home Assistant. `OracWeb.HouseLive` shows the rooms. What a push does is not
  decided on this side. It goes to `Orac.House`, and the page shows what comes of it.

  `use OracWeb, :live_view` brings what such a module needs, eg the paths at its door (`~p`) and the names on the keys
  (`OracWeb.Buttons`). There are also `:live_component`, `:html`, `:controller` and `:router`, and `:verified_routes` brings
  the paths alone. What stands in them goes into every module of that kind. So they have only imports, aliases and uses, and
  no function.
  """

  def static_paths,
    do: ~w(app.webmanifest apple-touch-icon.png assets fonts images favicon.ico robots.txt)

  @doc "How the name of each file at the top starts in a release, eg `apple-touch-icon-` before its checksum."
  def static_names,
    do: for(path <- static_paths(), name = Path.rootname(path), name != path, do: name <> "-")

  def router do
    quote do
      use Phoenix.Router, helpers: false

      # Import common connection and controller functions to use in pipelines
      import Plug.Conn
      import Phoenix.Controller
      import Phoenix.LiveView.Router
    end
  end

  def controller do
    quote do
      use Phoenix.Controller, formats: [:html, :json]

      import Plug.Conn

      unquote(verified_routes())
    end
  end

  def live_view do
    quote do
      use Phoenix.LiveView

      unquote(html_helpers())
    end
  end

  def live_component do
    quote do
      use Phoenix.LiveComponent

      unquote(html_helpers())
    end
  end

  def html do
    quote do
      use Phoenix.Component

      # Import convenience functions from controllers
      import Phoenix.Controller, only: [get_csrf_token: 0]

      # Include general helpers for rendering HTML
      unquote(html_helpers())
    end
  end

  defp html_helpers do
    quote do
      # HTML escaping functionality
      import Phoenix.HTML

      # Common modules used in templates
      alias Phoenix.LiveView.JS
      alias OracWeb.Buttons

      # Routes generation with the ~p sigil
      unquote(verified_routes())
    end
  end

  def verified_routes do
    quote do
      use Phoenix.VerifiedRoutes,
        endpoint: OracWeb.Doors,
        router: OracWeb.Router,
        statics: OracWeb.static_paths()
    end
  end

  @doc """
  When used, dispatch to the appropriate controller/live_view/etc.
  """
  defmacro __using__(which) when is_atom(which) do
    apply(__MODULE__, which, [])
  end
end
