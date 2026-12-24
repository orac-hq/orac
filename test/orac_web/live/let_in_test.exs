defmodule OracWeb.LetInTest do
  # The address of the Supervisor is a setting of the whole app.
  use OracWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import OracWeb.TestSidebar, only: [through_home_assistant: 2]
  import Phoenix.LiveViewTest

  alias Orac.SupervisorServer
  alias OracWeb.{Endpoint, Sidebar, TestHouse, TestSidebar}

  @endpoint Sidebar
  @administrator "system-users,system-admin"

  setup_all {TestSidebar, :start}

  setup %{conn: conn, test: test},
    do: %{conn: init_test_session(conn, %{"house" => TestHouse.start(test)})}

  defp open(conn, groups, path \\ "/rooms") do
    {:ok, page, _html} = conn |> through_home_assistant(groups) |> live(path)
    page
  end

  test "success: an administrator opens the port with one push", %{conn: conn} do
    SupervisorServer.use_for_test()
    page = open(conn, @administrator)
    assert has_element?(page, "#let-in[data-state=off]", "Let phones and tablets in")

    capture_log(fn ->
      page |> element("#let-in") |> render_click()
      assert has_element?(page, "#let-in[data-state=changing]")

      assert_receive {:asked, "POST", "/addons/self/options",
                      %{"network" => %{"4650/tcp" => 4650}}}

      assert_receive {:asked, "POST", "/addons/self/restart", _nothing}
    end)
  end

  test "failure: when Home Assistant refuses, the tile says so", %{conn: conn} do
    SupervisorServer.use_for_test(%{refuses: "No"})
    page = open(conn, @administrator)

    log =
      capture_log(fn ->
        page |> element("#let-in") |> render_click()
        render_async(page)
      end)

    assert has_element?(page, "#let-in[data-state=failed]")
    assert log =~ "did not change Orac's port"
  end

  for groups <- ["", "system-users", "system-read-only", "not-system-admin"] do
    test "failure: a person in the groups #{inspect(groups)} does not see the tile", %{conn: conn} do
      refute conn |> open(unquote(groups)) |> has_element?("#let-in")
    end
  end

  test "success: the tile is on the page of the rooms alone", %{conn: conn} do
    refute conn |> open(@administrator, "/") |> has_element?("#let-in")
  end

  test "invariant: at the port, a person who says to be an administrator is nobody", %{conn: conn} do
    conn = conn |> through_home_assistant(@administrator) |> Map.put(:host, "localhost")
    {:ok, page, html} = conn |> dispatch(Endpoint, :get, "/rooms") |> live()

    refute html =~ "Let phones"
    refute has_element?(page, "#let-in")
  end
end
