defmodule OracWeb.Router do
  use OracWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug OracWeb.Doors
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

    live_session :sign_in, on_mount: OracWeb.Doors do
      live "/sign-in", SignInLive
    end

    post "/sign-in", SignInController, :begin
    # Its address has what Home Assistant gives to Orac, and that is not for the log.
    get "/signed-in", SignInController, :finish, log: false

    live_session :house,
      on_mount: [OracWeb.Doors, {OracWeb.SignInLive, :first}],
      session: {__MODULE__, :last_room, []} do
      live "/", HouseLive, :home
      live "/rooms", HouseLive, :rooms
      live "/devices", HouseLive, :devices
      live "/chat", HouseLive, :chat
      # The id of a device is a path, eg `home/kitchen/samsung-tv`.
      live "/devices/*device", HouseLive, :device
    end
  end

  scope "/app", OracWeb do
    get "/house", AppController, :house
  end

  @doc """
  The room that this browser used last. `assets/js/last_room.js` keeps it in a cookie, and a cookie that nobody can read
  is none.
  """
  def last_room(conn) do
    cookie = Map.get(conn.cookies, "room", "")

    if cookie =~ ~r/\A([^%]|%[0-9a-f]{2})*\z/i,
      do: %{"last_room" => URI.decode(cookie)},
      else: %{}
  end
end
