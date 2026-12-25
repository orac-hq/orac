defmodule OracWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.

  Such tests rely on `Phoenix.ConnTest` and also
  import other functionality to make it easier
  to build common data structures and query the data layer.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use OracWeb.ConnCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      use OracWeb, :verified_routes

      # The door that a test opens, when it names no other one. `~p` has put its own word here before.
      @endpoint OracWeb.Endpoint

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import OracWeb.ConnCase
    end
  end

  setup _tags do
    # The app answers only under a name of a home network (OracWeb.AtHome).
    {:ok, conn: %{Phoenix.ConnTest.build_conn() | host: "localhost"}}
  end

  @doc "Asks for the live link of a page, as a browser does. When it opens, the answer has the state `:upgraded`."
  def ask_for_link(conn, door \\ OracWeb.Endpoint) do
    asks = [
      {"host", conn.host},
      {"connection", "Upgrade"},
      {"upgrade", "websocket"},
      {"sec-websocket-version", "13"},
      {"sec-websocket-key", Base.encode64("a made-up number")}
    ]

    %{conn | req_headers: asks ++ conn.req_headers}
    |> Phoenix.ConnTest.dispatch(door, :get, "/live/websocket?vsn=2.0.0")
  end

  # An id of the house has slashes, so these selectors have it in quotes. What a test puts behind it stays as it is.

  @doc "The id on a page of the tile of a thing, in the row of its own room."
  def dom_id(id), do: OracWeb.Tiles.dom_id({Path.dirname(id), id})

  @doc "The selector of that tile, eg `tile(\"home/the-den/watch-tv\", \"[data-state=on]\")`."
  def tile(id, rest \\ ""), do: ~s([id="#{dom_id(id)}"]) <> rest

  @doc "The selector of the arrow beside that tile. It opens the page with the rest of the thing, eg with the colours of a light."
  def more(id), do: ~s([id="more-#{dom_id(id)}"])

  @doc "The selector of the row of a room, or of something in it."
  def row(room_id, inside \\ ""), do: ~s([id="room-#{room_id}"] ) <> inside

  @doc "The selector of the key that opens the remote of a room."
  def room_key(room_id, rest \\ ""), do: ~s([id="remote-#{room_id}"]) <> rest

  @doc "The selector of the field for a text to a room."
  def text_field(room_id), do: ~s([id="type-#{room_id}"])
end
