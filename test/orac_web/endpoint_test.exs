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

    next = first |> recycle() |> get(~p"/rooms")
    assert %{max_age: ^a_long_time} = next.resp_cookies["_orac_key"]
  end
end
