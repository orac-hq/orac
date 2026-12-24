defmodule OracWeb.OldPageTest do
  use OracWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias OracWeb.TestHouse

  setup %{conn: conn, test: test},
    do: {:ok, conn: init_test_session(conn, %{"house" => TestHouse.start(test)})}

  # As the browser says it, when a page connects that has these files. `config/test.exs` has the names of now.
  defp with_files(conn, css, js) do
    files = ["http://localhost/assets/css/#{css}?vsn=d", "http://localhost/assets/js/#{js}?vsn=d"]
    put_connect_params(conn, %{"_track_static" => files})
  end

  for path <- ["/", "/rooms", "/devices/home/the-den", "/chat"] do
    test "success: after an update of Orac, an open page at #{path} loads itself again", %{
      conn: conn
    } do
      page = conn |> with_files("app-before.css", "app-before.js") |> live(unquote(path))
      assert {:error, {:redirect, %{to: "http://localhost" <> unquote(path)}}} = page
    end
  end

  test "success: another look alone is enough for that", %{conn: conn} do
    assert {:error, {:redirect, _to}} =
             conn |> with_files("app-before.css", "app-now.js") |> live("/rooms")
  end

  test "success: a page with the files of now stays", %{conn: conn} do
    {:ok, page, _html} = conn |> with_files("app-now.css", "app-now.js") |> live("/rooms")
    assert has_element?(page, "#rooms")
  end
end
