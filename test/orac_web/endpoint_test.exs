defmodule OracWeb.EndpointTest do
  use OracWeb.ConnCase, async: true

  alias OracWeb.TestHouse

  # An open page connects with this cookie. A phone that puts the browser away drops a cookie with no
  # end date. The page then loads again when the person comes back, and does not hear a push meanwhile.
  test "success: each page gives the cookie of the session an end date, also when it has one", %{
    conn: conn,
    test: test
  } do
    first = conn |> init_test_session(%{"house" => TestHouse.start(test)}) |> get(~p"/")
    assert %{max_age: a_long_time} = first.resp_cookies["_orac_key"]
    # This cookie also says who has signed in, and that lasts 30 days (`OracWeb.Person`).
    assert a_long_time > 30 * 24 * 60 * 60

    next = first |> recycle() |> get(~p"/rooms")
    assert %{max_age: ^a_long_time} = next.resp_cookies["_orac_key"]
  end

  for {what, type, body} <- [
        {"JSON", "application/json", ~s({"id": "})},
        {"a form", "application/x-www-form-urlencoded", "id="}
      ] do
    test "failure: nobody can send very much of #{what}", %{conn: conn} do
      conn = put_req_header(conn, "content-type", unquote(type))
      body = unquote(body) <> String.duplicate("a", 100_000)
      assert_error_sent 413, fn -> post(conn, "/app/push", body) end
    end
  end
end
