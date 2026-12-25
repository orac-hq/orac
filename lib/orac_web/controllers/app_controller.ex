defmodule OracWeb.AppController do
  @moduledoc """
  What the native app (native/apple) asks for without a page. Each of its requests has the header `x-orac-app`. A page in the
  app asks too which house answers, before it opens its link (assets/js/link.js).

  No web site from outside can send that header here. The browser first asks Orac if it may, and Orac never says yes. So
  only a program at home gets an answer.
  """
  use OracWeb, :controller

  alias Orac.House
  alias OracWeb.{AppKeys, Siri, ThisHouse}

  plug :only_for_the_app

  # How long a push waits until the thing has done it, in milliseconds. A lamp needs a part of a second.
  @waits :timer.seconds(2)

  @doc """
  Which house this is, and the keys of each of its rooms (`OracWeb.AppKeys`).

  The app also asks this of each computer that has a Home Assistant, to find Orac.
  """
  def house(conn, _nothing) do
    rooms = conn |> its_house() |> House.rooms() |> AppKeys.of_rooms()
    json(conn, Map.put(ThisHouse.about(), :rooms, rooms))
  end

  @doc """
  A push on one of these keys. `house` and `id` say which one. `turn` is `on` or `off`, or it is not there
  (`t:OracWeb.AppKeys.turn/0`).

  `by` is who does it: the `hand` of a person, or `siri` (`OracWeb.Siri`). For Siri, the answer also has what it `says`. When
  that is a question, the answer has `asks`. After a yes of the person, the push comes once more, with the question as `yes`.
  """
  def push_key(conn, %{"turn" => "on"} = push), do: push_key(conn, push, :power_on)
  def push_key(conn, %{"turn" => "off"} = push), do: push_key(conn, push, :power_off)
  def push_key(conn, push) when not is_map_key(push, "turn"), do: push_key(conn, push, nil)

  defp push_key(conn, %{"house" => house, "id" => id, "by" => "hand"}, turn),
    do: answer(conn, house, &AppKeys.push(id, turn, &1, &2))

  defp push_key(conn, %{"house" => house, "id" => id, "by" => "siri"} = push, turn),
    do: answer(conn, house, &Siri.push(id, turn, push["yes"], &1, &2))

  defp answer(conn, house, push) do
    case push_in(house, push, conn) do
      {:ok, key} -> json(conn, key)
      {:asks, key} -> json(conn, Map.put(key, :asks, true))
      {:error, :gone} -> send_resp(conn, :not_found, "This house has no such key.\n")
      {:error, :no_switch} -> send_resp(conn, :bad_request, "This key has no on and off.\n")
    end
  end

  # On the network of a second house, its Orac can have the address that this one has here. A push for that house does nothing
  # in this one, also when both have a kitchen with a lamp.
  defp push_in(house, push, conn) do
    if house == ThisHouse.about().id,
      do: push.(its_house(conn), Map.get(conn.assigns, :waits, @waits)),
      else: {:error, :gone}
  end

  # A test gives its own house.
  defp its_house(conn), do: Map.get(conn.assigns, :house, House.Server)

  defp only_for_the_app(conn, _options) do
    case get_req_header(conn, "x-orac-app") do
      [_version] -> conn
      _none -> conn |> send_resp(:forbidden, "Only the app of Orac asks here.\n") |> halt()
    end
  end
end
