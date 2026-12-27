defmodule OracWeb.SidebarTest do
  use OracWeb.ConnCase, async: true

  import OracWeb.TestSidebar, only: [through_home_assistant: 1]
  import Phoenix.LiveViewTest

  alias OracWeb.{Endpoint, Sidebar, TestHouse, TestSidebar}

  @endpoint Sidebar
  @path TestSidebar.path()

  setup_all {TestSidebar, :start}

  setup %{conn: conn, test: test} do
    house = TestHouse.start(test)
    conn = conn |> through_home_assistant() |> init_test_session(%{"house" => house})
    %{conn: conn, house: house}
  end

  test "success: each path in the page starts as Home Assistant says", %{conn: conn} do
    paths = conn |> get("/") |> html_response(200) |> paths()
    assert "#{@path}/live" in paths
    assert "#{@path}/assets/js/app.js" in paths
    assert Enum.reject(paths, &String.starts_with?(&1, @path <> "/")) == []
  end

  test "success: so does each one in the page that comes when the house gives no answer",
       %{conn: conn} do
    # No process has this name, as when that part of Orac has just ended.
    conn = init_test_session(conn, %{"house" => :no_house})
    {500, _headers, page} = assert_error_sent(500, fn -> get(conn, "/rooms") end)
    paths = paths(page)

    assert "#{@path}/" in paths
    assert "#{@path}/assets/js/failed.js" in paths
    assert Enum.reject(paths, &String.starts_with?(&1, @path <> "/")) == []
  end

  defp paths(page) do
    ~r/(?:href|src|content)="(\/[^"]*)"/
    |> Regex.scan(page, capture: :all_but_first)
    |> List.flatten()
  end

  test "success: the page says that it is inside Home Assistant, which leaves room for the clock",
       %{conn: conn, house: house} do
    port = init_test_session(%{build_conn() | host: "localhost"}, %{"house" => house})

    assert says_inside?(get(conn, "/"))
    refute says_inside?(dispatch(port, Endpoint, :get, "/"))
  end

  test "success: a live page moves to the next one under that path", %{conn: conn} do
    {:ok, page, _html} = live(conn, "/")

    page |> element("button", "Rooms") |> render_click()
    assert_patch(page, "#{@path}/rooms")
    assert render(page) =~ "Attic"
  end

  test "success: a push at one door shows at the other", %{conn: conn, house: house} do
    port = init_test_session(%{build_conn() | host: "localhost"}, %{"house" => house})
    {:ok, sidebar, _html} = live(conn, "/")
    {:ok, phone, _html} = port |> dispatch(Endpoint, :get, "/") |> live()
    tile = tile("home/the-den/watch-tv")
    starts = tile <> "[data-state=changing]"

    refute has_element?(phone, starts)
    sidebar |> element(tile) |> render_click()
    assert has_element?(phone, starts)

    phone |> element(tile("home/the-den/off")) |> render_click()
    refute has_element?(sidebar, starts)
  end

  # The names here are the ones of Home Assistant. A person can have one of their own, also for the way in from outside.
  for site <- [
        "http://homeassistant.local:8123",
        "http://10.0.0.5:8123",
        "https://house.example.org",
        "https://a1b2c3.ui.nabu.casa"
      ] do
    test "success: the page and its live link open under #{site}", %{conn: conn} do
      conn = %{conn | host: URI.parse(unquote(site)).host}
      assert conn |> get("/rooms") |> html_response(200) =~ "Attic"

      conn = put_req_header(conn, "origin", unquote(site))
      assert ask_for_link(conn, Sidebar).state == :upgraded
    end
  end

  test "failure: a live page has no second way to Orac here either", %{conn: conn} do
    assert conn |> get("/live/longpoll?vsn=2.0.0") |> response(404)
  end

  for address <- [{127, 0, 0, 1}, {172, 30, 32, 1}, {172, 30, 33, 2}, {10, 0, 0, 5}] do
    test "failure: a request from #{:inet.ntoa(address)} gets no page, no file and no live link",
         %{
           conn: conn
         } do
      conn = %{conn | remote_ip: unquote(Macro.escape(address))}

      for answer <- [get(conn, "/"), get(conn, "/favicon.ico"), ask_for_link(conn, Sidebar)] do
        assert response(answer, 403) =~ "only for Home Assistant"
      end
    end
  end

  defp says_inside?(conn) do
    page = conn |> html_response(200) |> LazyHTML.from_document()
    Enum.any?(LazyHTML.query(page, "html.in-home-assistant"))
  end
end
