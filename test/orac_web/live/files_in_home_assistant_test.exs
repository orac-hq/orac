defmodule OracWeb.FilesInHomeAssistantTest do
  # Only one test module at a time can start the door inside Home Assistant.
  use OracWeb.ConnCase, async: false

  import Orac.TestFolder
  import Orac.TestInventory, only: [thing: 3]
  import OracWeb.TestSidebar, only: [through_home_assistant: 2]
  import Phoenix.LiveViewTest

  alias Orac.{KeptTexts, TestFiles}
  alias OracWeb.{Sidebar, TestHouse, TestSidebar}

  @endpoint Sidebar
  @path TestSidebar.path()
  @moduletag :tmp_dir
  @moduletag :capture_log

  @lamp "home/loft/lamp.device"
  @files %{@lamp => "type: light\nentity: light.loft\ncolour: red\n"}
  @administrator "system-users,system-admin"

  setup_all {TestSidebar, :start}

  setup %{conn: conn, test: test, tmp_dir: tmp} do
    folder = Path.join(tmp, "config")
    write(folder, @files)
    files = TestFiles.start(folder)
    house = TestHouse.start(test)
    session = %{"house" => house, "files" => files}
    %{conn: init_test_session(conn, session), files: files, folder: folder, house: house}
  end

  # `answer` is what Home Assistant says when the page asks who has which right now.
  defp open(conn, answer, path \\ @lamp) do
    ask = fn "config/auth/list", %{} -> answer end
    conn = conn |> through_home_assistant(@administrator) |> init_test_session(%{"ask" => ask})
    {:ok, page, _html} = live(conn, "/files/" <> path)
    page
  end

  defp anna(group),
    do:
      {:ok, [%{"id" => "anna", "is_owner" => false, "is_active" => true, "group_ids" => [group]}]}

  defp save(page, text) do
    page |> element(".file-text") |> render_hook("type", %{path: @lamp, text: text})
    page |> element("#save") |> render_click()
  end

  defp delete(page) do
    page |> element("#delete") |> render_click()
    page |> element("#ask-yes") |> render_click()
  end

  test "success: an administrator changes a file", %{conn: conn, folder: folder} do
    page = open(conn, anna("system-admin"))
    save(page, "type: light\n")
    assert TestFiles.on_the_disk(folder) == %{@lamp => "type: light\n"}
    delete(page)
    assert_patch(page, @path <> "/files")
    assert TestFiles.on_the_disk(folder) == %{}
  end

  test "failure: a right that somebody has taken away is gone at the next change", context do
    page = open(context.conn, anna("system-users"))

    for change <- [&save(&1, "type: light\n"), &delete/1] do
      change.(page)
      words = "You are no longer an administrator of Home Assistant."
      assert has_element?(page, "#trouble", words)
      assert TestFiles.on_the_disk(context.folder) == @files
    end
  end

  test "failure: without the right of now, nobody moves a thing to its other room", context do
    areas = [{"loft", "Loft"}, {"attic", "Attic"}]
    TestFiles.hear(context.files, areas, [thing("light.loft", "Lamp", "attic")])
    page = open(context.conn, anna("system-users"), "")
    question = ~s([id="difference-#{@lamp}"])
    page |> element(question <> " button", "Home Assistant") |> render_click()
    assert has_element?(page, question, "You are no longer an administrator of Home Assistant.")
    assert TestFiles.on_the_disk(context.folder) == @files
  end

  test "failure: without the right of now, nobody says that the lines for the texts are in",
       context do
    %{conn: conn, tmp_dir: texts, house: house} = context
    TestHouse.set_up_the_cellar(house)
    page = conn |> init_test_session(%{"texts" => texts}) |> open(anna("system-users"), "")
    page |> element("#kept-texts button", "Done") |> render_click()
    words = "You are no longer an administrator of Home Assistant."
    assert has_element?(page, "#kept-texts", words)
    assert KeptTexts.kept?(texts)
  end

  test "failure: while Home Assistant does not answer, nothing changes", context do
    page = open(context.conn, {:error, :down})
    save(page, "type: light\n")
    assert has_element?(page, "#trouble", "Home Assistant does not answer.")
    assert has_element?(page, "#save:not([disabled])")
    assert TestFiles.on_the_disk(context.folder) == @files
  end

  describe "a person who is no administrator" do
    setup %{conn: conn}, do: %{conn: through_home_assistant(conn, "system-users")}

    test "failure: they get the settings in the place of the files", %{conn: conn} do
      settings = @path <> "/settings"
      assert {:error, {:live_redirect, %{to: ^settings}}} = live(conn, "/files")
      assert {:error, {:live_redirect, %{to: ^settings}}} = live(conn, "/files/" <> @lamp)
    end

    test "failure: no page tells them of the files or of a mistake", %{conn: conn} do
      {:ok, settings, _html} = live(conn, "/settings")
      refute has_element?(settings, "#page-files")
      {:ok, rooms, _html} = live(conn, "/rooms")
      assert has_element?(rooms, "#page-settings[aria-label=Settings]")
      refute has_element?(rooms, "#page-settings .sign")
    end
  end
end
