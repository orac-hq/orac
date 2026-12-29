defmodule OracWeb.Router do
  @moduledoc """
  Which address leads where. Both doors lead here (`OracWeb.Doors`).

  The pages are live pages. While Orac has no login at Home Assistant, each of them leads to `/sign-in`
  (`OracWeb.SignInLive`). `/files` and `/phones` let only an administrator in (`OracWeb.OnlyAdministrators`). Also only an
  administrator gets the questions at `/set-up`, and everybody else sees the rooms there. All other pages are for everybody at
  home.

  Below `/app` is what the native app asks for with no page (`OracWeb.AppController`). These requests do not go through
  `:browser`. So Orac reads no cookie there, and asks for no token against a forged request. A header takes their place,
  because no web site from outside can send it.
  """

  use OracWeb, :router

  alias OracWeb.AppCameras

  # The cookies of `OracWeb.HiddenRooms` and `OracWeb.RoomOrder`.
  @about_rooms ["hidden", "room_order"]

  pipeline :browser do
    plug :accepts, ["html"]
    plug OracWeb.Doors
    plug :fetch_session
    # Every page sends the cookie of the session again, so its end date moves on (doors.ex).
    plug :configure_session, renew: true
    plug :fetch_live_flash
    plug :put_root_layout, html: {OracWeb.Layouts, :root}
    plug :protect_from_forgery

    # A browser can look up the site of a link before a person pushes it, and the name of a site can have words in it. So a
    # link that a web page has put into an answer of Claude would send them out.
    plug :put_secure_browser_headers, %{"x-dns-prefetch-control" => "off"}
    plug OracWeb.ByHand
    plug :keep_rooms
  end

  scope "/", OracWeb do
    pipe_through :browser

    live_session :sign_in, on_mount: [OracWeb.Doors, OracWeb.OldPage] do
      live "/sign-in", SignInLive, :orac
      live "/sign-in/files", SignInLive, :files
      live "/sign-in/phones", SignInLive, :phones
    end

    post "/sign-in", SignInController, :begin
    post "/sign-in/files", SignInController, :begin_for_files
    post "/sign-in/set-up", SignInController, :begin_to_set_up
    post "/sign-in/phones", SignInController, :begin_to_trust
    post "/sign-out", SignInController, :sign_out
    # Its address has what Home Assistant gives to Orac, and that is not for the log.
    get "/signed-in", SignInController, :finish, log: false

    live_session :house,
      on_mount: [OracWeb.Doors, OracWeb.OldPage, {OracWeb.SignInLive, :first}],
      session: {__MODULE__, :kept, []} do
      live "/", HouseLive, :home
      live "/rooms", HouseLive, :rooms
      live "/set-up", HouseLive, :set_up
      live "/settings", HouseLive, :settings
      live "/info", HouseLive, :info
      live "/chat", HouseLive, :chat
      # The id of a room or a device is a path, eg `home/kitchen/samsung-tv`.
      live "/devices/*id", HouseLive, :devices
      live "/files/*path", FilesLive
      live "/phones", PhonesLive
    end
  end

  scope "/app", OracWeb do
    get "/house", AppController, :house
    post "/push", AppController, :push_key
    # What a person says, and what Orac answers, is not for the log.
    post "/ask", AppController, :ask, log: false
    post "/trust", AppController, :trust, log: false
    # What the phone and a camera say to find each other has addresses of the home in it.
    post "/answer", AppController, :carry_out, log: false
  end

  @doc """
  What this browser keeps: the room that it used last, the rooms that it does not show, and the order of the rooms.
  `assets/js/last_room.js` and `assets/js/kept_rooms.js` write them into cookies. A cookie that nobody can read is none.

  With it comes whether a person can look through a camera there.
  """
  def kept(conn) do
    room = Map.get(conn.cookies, "room", "")

    kept =
      conn.cookies |> Map.take(@about_rooms) |> Map.put("cameras?", AppCameras.shows?(conn))

    if room =~ ~r/\A([^%]|%[0-9a-f]{2})*\z/i,
      do: Map.put(kept, "last_room", URI.decode(room)),
      else: kept
  end

  # Safari forgets a cookie after seven days when a script wrote it. When it comes from the app, it stays. So each page
  # brings this one back, for one more year.
  defp keep_rooms(conn, _opts) do
    for {name, value} <- Map.take(conn.cookies, @about_rooms), reduce: conn do
      conn ->
        put_resp_cookie(conn, name, value,
          max_age: 31_536_000,
          http_only: false,
          same_site: "Lax"
        )
    end
  end
end
