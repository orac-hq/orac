defmodule OracWeb.LetInTest do
  # The address of the Supervisor is a setting of the whole app.
  use OracWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import Orac.HomeAssistantServer, only: [anna: 1]
  import OracWeb.TestSidebar, only: [through_home_assistant: 2]
  import Phoenix.LiveViewTest

  alias Orac.SupervisorServer
  alias OracWeb.{Endpoint, Sidebar, TestHouse, TestSidebar}

  @endpoint Sidebar
  @administrator "system-users,system-admin"

  setup_all {TestSidebar, :start}

  # What Home Assistant says of Anna when somebody pushes the switch.
  setup %{conn: conn, test: test} = context do
    answer = Map.get(context, :answer, {:ok, [anna("system-admin")]})
    ask = fn "config/auth/list", %{} -> answer end
    %{conn: init_test_session(conn, %{"house" => TestHouse.start(test), "ask" => ask})}
  end

  # Under this name, the person has opened Home Assistant.
  @at_home "homeassistant.local"

  defp open(conn, groups, path \\ "/settings", host \\ @at_home) do
    {:ok, page, _html} = live(%{through_home_assistant(conn, groups) | host: host}, path)
    page
  end

  test "success: an administrator opens the port with one push", %{conn: conn} do
    number = SupervisorServer.use_for_test()
    page = open(conn, @administrator)
    assert has_element?(page, "#let-in[role=switch][data-state=off]", "Let phones and tablets in")
    refute has_element?(page, ".address")

    capture_log(fn ->
      page |> element("#let-in") |> render_click()
      assert has_element?(page, "#let-in[data-state=changing]")

      assert_receive {:asked, "POST", "/addons/self/options",
                      %{"network" => %{"4650/tcp" => ^number}}}

      assert_receive {:asked, "POST", "/addons/self/restart", _nothing}
    end)
  end

  test "failure: when Home Assistant refuses, the switch says so", %{conn: conn} do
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

  # Anna was an administrator when the page opened.
  for {what, answer, sentence} <- [
        {"a right that somebody has taken away is gone at the next push",
         {:ok, [anna("system-users")]}, "You are no longer an administrator of Home Assistant."},
        {"without an answer of Home Assistant, nobody has the right", {:error, :down},
         "Home Assistant does not answer."}
      ] do
    @tag answer: answer
    test "failure: #{what}", %{conn: conn} do
      SupervisorServer.use_for_test()
      page = open(conn, @administrator)
      page |> element("#let-in") |> render_click()
      render_async(page)

      assert has_element?(page, "#let-in[data-state=failed]")
      assert has_element?(page, ".let-in [role=alert]", unquote(sentence))
      refute_received {:asked, "POST", _path, _body}
    end
  end

  for groups <- ["", "system-users", "system-read-only", "not-system-admin"] do
    test "failure: a person in the groups #{inspect(groups)} does not see the switch",
         %{conn: conn} do
      refute conn |> open(unquote(groups)) |> has_element?("#let-in")
    end
  end

  describe "while the port is open" do
    setup do
      Phoenix.Config.put(Endpoint, :server, true)
      on_exit(fn -> Phoenix.Config.put(Endpoint, :server, false) end)
    end

    test "success: the switch is on, and below it stands where a phone finds Orac", %{conn: conn} do
      page = open(conn, @administrator)
      address = "http://#{@at_home}:#{Endpoint.struct_url().port}"

      # A key that is yellow as a whole runs in a room.
      assert has_element?(page, "#let-in[aria-checked=true]:not(.bg-yellow)")
      assert has_element?(page, ".address[href='#{address}']", address)
    end

    test "failure: Orac does not answer under a name from outside, so no address stands there",
         %{conn: conn} do
      page = open(conn, @administrator, "/settings", "my-house.example.org")

      assert has_element?(page, "#let-in[data-state=on]")
      refute has_element?(page, ".address")
    end

    test "success: one push closes it", %{conn: conn} do
      SupervisorServer.use_for_test()
      page = open(conn, @administrator)

      capture_log(fn ->
        page |> element("#let-in") |> render_click()

        assert_receive {:asked, "POST", "/addons/self/options",
                        %{"network" => %{"4650/tcp" => nil}}}
      end)
    end
  end

  test "success: the switch comes before the rooms, and on no other page", %{conn: conn} do
    assert conn |> open(@administrator) |> has_element?("#settings > :has(#let-in) ~ h2")
    refute conn |> open(@administrator, "/rooms") |> has_element?("#let-in")
  end

  test "invariant: at the port, a person who says to be an administrator is nobody", %{conn: conn} do
    conn = conn |> through_home_assistant(@administrator) |> Map.put(:host, "localhost")
    {:ok, page, html} = conn |> dispatch(Endpoint, :get, "/settings") |> live()

    refute html =~ "Let phones"
    refute has_element?(page, "#let-in")
  end
end
