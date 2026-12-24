defmodule OracWeb.FromHomeAssistant do
  @moduledoc """
  Lets in only what comes through Home Assistant.

  The Supervisor, the part of Home Assistant OS that runs the apps, brings each request for the sidebar. It lets in only a
  person who has signed in, and it says who that is. It alone has the address here. Another app on the same computer can
  reach this door too, and it gets a refusal.
  """
  @behaviour Plug

  import Plug.Conn

  @supervisor {172, 30, 32, 2}

  @impl Plug
  def init(options), do: options

  @impl Plug
  def call(%Plug.Conn{remote_ip: @supervisor} = conn, _options), do: conn

  def call(conn, _options) do
    conn
    |> put_resp_content_type("text/plain")
    |> send_resp(403, "This door of Orac is only for Home Assistant.\n")
    |> halt()
  end
end
