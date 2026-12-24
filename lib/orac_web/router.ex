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
    plug :keep_hidden_rooms
  end

  scope "/", OracWeb do
    pipe_through :browser

    live_session :sign_in, on_mount: [OracWeb.Doors, OracWeb.OldPage] do
      live "/sign-in", SignInLive, :orac
      live "/sign-in/files", SignInLive, :files
    end

    post "/sign-in", SignInController, :begin
    post "/sign-in/files", SignInController, :begin_for_files
    post "/sign-out", SignInController, :sign_out
    # Its address has what Home Assistant gives to Orac, and that is not for the log.
    get "/signed-in", SignInController, :finish, log: false

    live_session :house,
      on_mount: [OracWeb.Doors, OracWeb.OldPage, {OracWeb.SignInLive, :first}],
      session: {__MODULE__, :kept, []} do
      live "/", HouseLive, :home
      live "/rooms", HouseLive, :rooms
      live "/settings", HouseLive, :settings
      live "/chat", HouseLive, :chat
      # The id of a room or a device is a path, eg `home/kitchen/samsung-tv`.
      live "/devices/*id", HouseLive, :devices
      live "/files/*path", FilesLive
    end
  end

  scope "/app", OracWeb do
    get "/house", AppController, :house
    post "/push", AppController, :push_key
  end

  @doc """
  What this browser keeps: the room that it used last, and the rooms that it does not show. `assets/js/last_room.js` and
  `assets/js/hidden_rooms.js` write them into cookies. A cookie that nobody can read is none.
  """
  def kept(conn) do
    room = Map.get(conn.cookies, "room", "")
    hidden = Map.take(conn.cookies, ["hidden"])

    if room =~ ~r/\A([^%]|%[0-9a-f]{2})*\z/i,
      do: Map.put(hidden, "last_room", URI.decode(room)),
      else: hidden
  end

  # Safari forgets a cookie after seven days when a script wrote it. When it comes from the app, it stays. So each page
  # brings this one back, for one more year.
  defp keep_hidden_rooms(%{cookies: %{"hidden" => hidden}} = conn, _opts),
    do:
      put_resp_cookie(conn, "hidden", hidden,
        max_age: 31_536_000,
        http_only: false,
        same_site: "Lax"
      )

  defp keep_hidden_rooms(conn, _opts), do: conn
end
