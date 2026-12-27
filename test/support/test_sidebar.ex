defmodule OracWeb.TestSidebar do
  @moduledoc """
  Orac's page inside Home Assistant, for a test. The app itself starts this door only in Home Assistant OS.

  A test module that uses it says `@endpoint OracWeb.Sidebar`.
  """

  alias OracWeb.{Endpoint, Sidebar}

  @path "/api/hassio_ingress/a-token"

  @doc "How each path starts there."
  def path, do: @path

  @doc "Starts the door for all tests of a module, for `setup_all`."
  def start(_context) do
    key = Endpoint.config(:secret_key_base)
    ExUnit.Callbacks.start_supervised!({Sidebar, url: [path: @path], secret_key_base: key})
    :ok
  end

  @doc """
  A request as it comes from the Supervisor, for a person with the id `"anna"` in these groups of Home Assistant. The name is
  the one that the person typed for their Home Assistant.
  """
  def through_home_assistant(conn, groups \\ "system-users") do
    %{conn | remote_ip: {172, 30, 32, 2}, host: "my-house.example.org"}
    |> Plug.Conn.put_req_header("x-remote-user-groups", groups)
    |> Plug.Conn.put_req_header("x-remote-user-id", "anna")
  end

  @doc """
  A request at Orac's own port from somebody who only says to be Anna, an administrator. Nobody takes these words out there, and
  everybody with a login at Home Assistant can read her id.
  """
  def says_to_be_anna(conn),
    do: %{through_home_assistant(conn, "system-users,system-admin") | host: "localhost"}
end
