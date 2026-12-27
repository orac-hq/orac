defmodule OracWeb.PhonesInHomeAssistantTest do
  # Only one test module at a time can start the door inside Home Assistant.
  use OracWeb.ConnCase, async: false

  import Orac.HomeAssistantServer, only: [anna: 1]
  import OracWeb.TestSidebar, only: [through_home_assistant: 2]
  import Phoenix.LiveViewTest

  alias Orac.Phones
  alias OracWeb.{Endpoint, Sidebar, TestHouse, TestPhones, TestSidebar}

  @endpoint Sidebar
  @moduletag :tmp_dir
  @moduletag :capture_log

  @name "Anna's iPhone"
  @administrator "system-users,system-admin"

  setup_all {TestSidebar, :start}

  setup %{conn: conn, test: test, tmp_dir: tmp} do
    phones = TestPhones.start(test, tmp)
    session = %{"house" => TestHouse.start(test), "phones" => phones}
    %{conn: init_test_session(conn, session), phones: phones}
  end

  # `group` is the one in which Home Assistant has Anna when the page asks for it. `host` is the name under which she has
  # opened Home Assistant.
  defp open(conn, group \\ "system-admin", host \\ "homeassistant.local") do
    ask = fn "config/auth/list", %{} -> {:ok, [anna(group)]} end
    conn = conn |> through_home_assistant(@administrator) |> init_test_session(%{"ask" => ask})
    {:ok, page, _html} = live(%{conn | host: host}, "/phones")
    page
  end

  defp write_name(page), do: page |> form("#new-phone", name: @name) |> render_submit()

  # She has signed in at Home Assistant itself.
  test "success: an administrator trusts a phone with no more sign-in", %{conn: conn} do
    page = open(conn)
    write_name(page)
    assert has_element?(page, "[role=dialog]", @name)
  end

  test "success: the link has Orac's own port, and only for a name at home", %{conn: conn} do
    at = "at=homeassistant.local%3A#{Endpoint.struct_url().port}&"

    for {host, there?} <- [{"homeassistant.local", true}, {"my-house.example.org", false}] do
      page = open(conn, "system-admin", host)
      write_name(page)
      assert {host, has_element?(page, "#this-one[href*='code=']")} == {host, true}
      assert {host, has_element?(page, "#this-one[href*='#{at}']")} == {host, there?}
      assert {host, has_element?(page, "#this-one[href*='at=']")} == {host, there?}
    end
  end

  test "failure: a right that somebody has taken away is gone at the next change", context do
    id = TestPhones.trusted(context.phones, "Ben's iPhone")
    sentence = "You are no longer an administrator of Home Assistant."

    page = open(context.conn, "system-users")
    write_name(page)
    assert has_element?(page, "[role=alert]", sentence)
    refute has_element?(page, "[role=dialog]")

    page = open(context.conn, "system-users")
    page |> element("[id='remove-#{id}']") |> render_click()
    page |> element("#ask-yes") |> render_click()
    assert has_element?(page, "[role=alert]", sentence)
    assert [%{id: ^id}] = Phones.all(context.phones)
  end

  test "failure: anybody else is led back to the settings", %{conn: conn} do
    conn = through_home_assistant(conn, "system-users")
    to = TestSidebar.path() <> "/settings"
    assert {:error, {:live_redirect, %{to: ^to}}} = live(conn, "/phones")
  end
end
