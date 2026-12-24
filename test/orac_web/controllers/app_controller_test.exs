defmodule OracWeb.AppControllerTest do
  use OracWeb.ConnCase, async: true

  alias OracWeb.ThisHouse

  defp from_the_app(conn), do: put_req_header(conn, "x-orac-app", "1.0")

  test "success: the app hears which house this is", %{conn: conn} do
    assert %{"id" => id, "name" => name} =
             conn |> from_the_app() |> get(~p"/app/house") |> json_response(200)

    assert %{id: ^id, name: ^name} = ThisHouse.about()
    assert byte_size(id) == 22
  end

  test "invariant: the id does not give the key of the cookies away" do
    refute OracWeb.Endpoint.config(:secret_key_base) =~ ThisHouse.about().id
  end

  # A browser cannot send the header for a site from outside, because it first asks Orac if it may.
  test "failure: nothing but the app gets an answer", %{conn: conn} do
    assert conn |> get(~p"/app/house") |> response(403)

    asks = %{conn | host: "localhost"} |> put_req_header("access-control-request-method", "GET")
    answer = options(asks, "/app/house")
    assert response(answer, 404)
    assert get_resp_header(answer, "access-control-allow-origin") == []
  end
end
