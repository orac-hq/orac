defmodule OracWeb.AppController do
  @moduledoc """
  What the native app (native/apple) asks for without a page. Each of its questions has the header `x-orac-app`.

  No web site from outside can send that header here. The browser first asks Orac if it may, and Orac never says yes. So
  only a program at home gets an answer.
  """
  use OracWeb, :controller

  alias OracWeb.ThisHouse

  plug :only_for_the_app

  @doc "The app asks this of each computer that has a Home Assistant, to find Orac."
  def house(conn, _nothing), do: json(conn, ThisHouse.about())

  defp only_for_the_app(conn, _options) do
    case get_req_header(conn, "x-orac-app") do
      [_version] -> conn
      _none -> conn |> send_resp(:forbidden, "Only the app of Orac asks here.\n") |> halt()
    end
  end
end
