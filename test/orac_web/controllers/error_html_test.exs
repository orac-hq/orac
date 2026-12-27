defmodule OracWeb.ErrorHTMLTest do
  use OracWeb.ConnCase, async: true

  import Phoenix.Template, only: [render_to_string: 4]

  alias OracWeb.{Endpoint, ErrorHTML}

  describe "a page, when the house gives no answer" do
    # No process has this name, as when that part of Orac has just ended.
    setup %{conn: conn, test: test}, do: %{conn: init_test_session(conn, %{"house" => test})}

    test "failure: it is an error, in the words of each page that has lost Orac", %{conn: conn} do
      lines = conn |> error_at("/rooms") |> LazyHTML.query("#lost-says span")
      assert Enum.map(lines, &LazyHTML.text/1) == ["Reconnecting…", "The connection is down."]
    end

    test "success: a script asks for the same page again, and knows the first one", %{conn: conn} do
      page = error_at(conn, "/rooms")
      assert named(page, "script", "src") == ["/assets/js/failed.js"]
      assert named(page, "meta[name=again]", "content") == ["yes"]
      assert named(page, "meta[name=first-page]", "content") == ["/"]
    end

    test "invariant: it has nothing to push, and nothing of the house", %{conn: conn} do
      page = error_at(conn, "/rooms")
      assert Enum.empty?(LazyHTML.query(page, "button, a, form, input, [phx-click], [data-key]"))
      assert named(page, "meta[name=house]", "content") == []
    end

    defp error_at(conn, path) do
      {500, _headers, page} = assert_error_sent(500, fn -> get(conn, path) end)
      LazyHTML.from_document(page)
    end
  end

  # What a form sends, and the code that a person brings from Home Assistant, count only once.
  for {method, path} <- [post: "/sign-in", post: "/sign-out", get: "/signed-in?code=a-code"] do
    test "invariant: after a fault at #{method} #{path}, nobody asks for that address again" do
      conn = build_conn(unquote(method), unquote(path))
      conn = put_private(%{conn | host: "localhost"}, :phoenix_endpoint, Endpoint)
      page = render_to_string(ErrorHTML, "500", "html", %{conn: conn})

      assert page |> LazyHTML.from_document() |> named("meta[name=again]", "content") == ["no"]
    end
  end

  test "failure: any other fault has its name there" do
    assert render_to_string(ErrorHTML, "404", "html", []) == "Not Found"
  end

  defp named(page, selector, attribute),
    do: page |> LazyHTML.query(selector) |> LazyHTML.attribute(attribute)
end
