defmodule OracWeb.FilesAtThePortTest do
  # Whether the house is a real one is a setting of the whole app.
  use OracWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  setup do
    before = Application.fetch_env!(:orac, :home_assistant)
    Application.put_env(:orac, :home_assistant, {Orac.HomeAssistant.Link, []})
    on_exit(fn -> Application.put_env(:orac, :home_assistant, before) end)
  end

  test "failure: nobody signs in at the port, so nobody gets the files of a real house", %{
    conn: conn
  } do
    assert {:error, {:live_redirect, %{to: "/settings"}}} = live(conn, "/files")
    {:ok, page, _html} = live(conn, "/settings")
    refute has_element?(page, "#page-files")
  end
end
