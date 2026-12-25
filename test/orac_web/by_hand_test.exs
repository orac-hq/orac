defmodule OracWeb.ByHandTest do
  use OracWeb.ConnCase, async: true

  alias OracWeb.TestHouse

  setup %{conn: conn, test: test} do
    %{conn: init_test_session(conn, %{"house" => TestHouse.start(test)})}
  end

  test "success: a page that a person opens by themselves says so", %{conn: conn} do
    page = conn |> get(~p"/rooms") |> recycle() |> get(~p"/rooms")

    assert by_hand(page) == ["yes"]
  end

  # The browser keeps the cookie back then. It has none when it opens Orac for the first time.
  test "success: a page that another site opens says so", %{conn: conn} do
    assert conn |> get(~p"/rooms") |> by_hand() == ["no"]
  end

  test "invariant: each page gives the browser the same cookie, for a year and for Orac's own pages alone",
       %{conn: conn} do
    first = get(conn, ~p"/rooms")
    next = first |> recycle() |> get(~p"/chat")

    for page <- [first, next] do
      assert %{value: "yes", max_age: 31_536_000, same_site: "Strict"} =
               page.resp_cookies["by_hand"]
    end
  end

  defp by_hand(conn) do
    conn
    |> html_response(200)
    |> LazyHTML.from_document()
    |> LazyHTML.query("meta[name=by-hand]")
    |> LazyHTML.attribute("content")
  end
end
