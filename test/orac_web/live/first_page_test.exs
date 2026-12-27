defmodule OracWeb.FirstPageTest do
  @moduledoc """
  What a person sees right after the first sign-in. On a slow computer, Orac needs some seconds before it knows what Home
  Assistant has.
  """

  use OracWeb.ConnCase, async: true

  import Orac.TestInventory
  import Phoenix.LiveViewTest

  alias Orac.TestFiles
  alias OracWeb.TestHouse

  @moduletag :tmp_dir
  @moduletag :capture_log

  @lamp thing("light.lamp", "Lamp", nil)

  setup %{conn: conn, test: test, tmp_dir: tmp} do
    files = TestHouse.start_unread(test, tmp)
    conn = init_test_session(conn, %{"house" => test, "files" => files})

    pages =
      for path <- [~p"/", ~p"/rooms", ~p"/devices"] do
        {:ok, page, _html} = live(conn, path)
        page
      end

    %{files: files, pages: pages}
  end

  # A browser shows the word after three seconds (`.in-turn` in assets/css/app.css).
  test "success: before that, no page says that something is not set up", %{pages: pages} do
    for page <- pages do
      assert page |> element("#nothing") |> render() |> words() == ["Reconnecting…"]
      assert has_element?(page, "#logo")
      refute has_element?(page, "#first-day, #pages, #page-chat")
    end
  end

  test "success: a push there does nothing", %{pages: pages} do
    for page <- pages, code <- ["KeyA", "ArrowRight", "Digit1"] do
      before = render(page)
      render_hook(page, "button_down", %{"code" => code})
      assert render(page) == before
    end
  end

  test "success: then each page says how many devices wait", %{pages: pages, files: files} do
    TestFiles.hear(files, [{"den", "Den"}], [@lamp])

    for page <- pages do
      assert has_element?(page, "#first-day h1", "Lamp is not set up yet.")
      refute has_element?(page, "#nothing")
    end
  end

  test "success: with each thing in its room, the rooms come at once", %{
    pages: [_home, rooms, _devices],
    files: files,
    test: test
  } do
    TestFiles.hear(files, [{"den", "Den"}], [%{@lamp | area: "den"}])
    TestHouse.switched(test, "light.lamp", "off")
    assert has_element?(rooms, tile("home/den/lights"))
    refute has_element?(rooms, "#nothing")
  end

  defp words(html), do: html |> LazyHTML.from_fragment() |> LazyHTML.text() |> String.split()
end
