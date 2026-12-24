defmodule OracWeb.HomeScreenTest do
  use OracWeb.ConnCase, async: true

  alias OracWeb.TestHouse

  describe "a phone that puts the page on its Home Screen" do
    test "success: it gets the name, the way to open, and the icon", %{conn: conn, test: test} do
      manifest = conn |> page(test) |> named("manifest")

      assert %{"name" => "Orac", "start_url" => "/", "display" => "standalone", "icons" => [icon]} =
               conn |> get(manifest) |> response(200) |> JSON.decode!()

      assert type(conn, icon["src"]) == "image/png"
    end

    # It asks for this path by itself too, when a page does not name it.
    test "success: an iPhone gets the icon at the path that it knows", %{conn: conn, test: test} do
      page = page(conn, test)
      assert named(page, "apple-touch-icon") == "/apple-touch-icon.png"
      assert type(conn, "/apple-touch-icon.png") == "image/png"
      assert type(conn, named(page, "icon")) == "image/svg+xml"
    end
  end

  # Else an iPhone gives the page the click alone, and nobody can hold a key. No browser of a computer
  # shows that.
  test "success: the page listens for a finger before its script runs", %{conn: conn, test: test} do
    body = conn |> page(test) |> LazyHTML.query("body")
    assert LazyHTML.attribute(body, "onpointerdown") == [""]
  end

  # Else an iPhone can take the finger that holds a key, and the key goes on.
  test "invariant: a phone starts no gesture of its own on a key", %{conn: conn, test: test} do
    keys = conn |> page(test) |> LazyHTML.query("[data-key]")
    assert keys |> LazyHTML.attribute("ontouchstart") |> Enum.uniq() == ["event.preventDefault()"]
    assert Enum.count(LazyHTML.attribute(keys, "ontouchstart")) == Enum.count(keys)
  end

  defp page(conn, test) do
    conn
    |> init_test_session(%{"house" => TestHouse.start(test)})
    |> get(~p"/")
    |> html_response(200)
    |> LazyHTML.from_document()
  end

  # What the head of the page names, eg its manifest.
  defp named(page, rel) do
    [href] = page |> LazyHTML.query(~s(link[rel="#{rel}"])) |> LazyHTML.attribute("href")
    href
  end

  defp type(conn, path) do
    conn = get(conn, path)
    assert response(conn, 200) != ""
    conn |> get_resp_header("content-type") |> hd()
  end
end
