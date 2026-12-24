defmodule OracWeb.Router do
  use OracWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    # Every page sends the cookie of the session again, so its end date moves on (endpoint.ex).
    plug :configure_session, renew: true
    plug :fetch_live_flash
    plug :put_root_layout, html: {OracWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/", OracWeb do
    pipe_through :browser

    live_session :house, session: {__MODULE__, :last_room, []} do
      live "/", HouseLive, :home
      live "/rooms", HouseLive, :rooms
      live "/devices", HouseLive, :devices
      live "/chat", HouseLive, :chat
      live "/devices/:room/:device", HouseLive, :device
    end
  end

  @doc "The room that this browser used last. `assets/js/last_room.js` keeps it in a cookie."
  def last_room(conn), do: %{"last_room" => conn.cookies["room"]}
end
