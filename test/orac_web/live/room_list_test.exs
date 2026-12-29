defmodule OracWeb.RoomListTest do
  # The list of the rooms that a person gets with a push on the name of a room (OracWeb.Screens.room_list/1). A long push brings
  # it too: the browser knows what that is, and then it says `open_list` (assets/js/hands.js).
  use OracWeb.ConnCase, async: true

  import OracWeb.TestPage
  import Phoenix.LiveViewTest

  alias OracWeb.{HiddenRooms, TestHouse}

  @den "/devices/home/the-den"
  @television @den <> "/television"
  @pages ["/", @den, @television, "/chat"]

  @freezer "home/the-barn/freezer"

  # The two keys at the top left.
  @name "#list-key"
  @way_back ".name-key > :first-child"

  describe "a push on the name" do
    test "success: it brings the names of the page of the rooms, and the open room has a mark",
         context do
      house = TestHouse.start(context.test)
      rooms = context.conn |> open(house, "/rooms") |> texts("#rooms .room-key .line-clamp-2")
      assert ["The Den", "The Attic" | _others] = rooms

      for path <- @pages do
        page = open(context.conn, house, path)
        refute has_element?(page, "#room-list")
        push_name(page)
        assert {path, listed(page)} == {path, rooms}

        assert {path, texts(page, ".room-list [aria-current] .line-clamp-2")} ==
                 {path, ["The Den"]}
      end
    end

    test "success: the list has the order of this screen, and no room that is hidden on it",
         context do
      page =
        context.conn
        |> put_connect_params(%{
          "room_order" => HiddenRooms.write(["home/the-shed", "home/the-attic", "home/the-den"]),
          "hidden" => HiddenRooms.write(["home/the-attic", "home/the-loft"])
        })
        |> open(TestHouse.start(context.test), "/")

      hold_name(page)
      assert listed(page) == ["The Shed", "The Den", "The Cellar"]
    end

    test "success: the whole house comes first, and it opens its devices", context do
      page = open(context.conn, TestHouse.start_made_up(context.test), "/")
      hold_name(page)
      assert ["Home", "Living Room" | _others] = listed(page)
      button(page, "Digit0")
      assert_patched(page, "/devices/home")
    end

    # There is nothing to watch in the Shed.
    for {from, id, name, leads_to, path} <- [
          {"/", "home/the-attic", "The Attic", "the remote", "/"},
          {"/", "home/the-den", "The Den", "the remote", "/"},
          {"/chat", "home/the-attic", "The Attic", "the remote", "/"},
          {"/", "home/the-shed", "The Shed", "the devices", "/devices/home/the-shed"},
          {"/chat", "home/the-shed", "The Shed", "the devices", "/devices/home/the-shed"},
          {@den, "home/the-attic", "The Attic", "the devices", "/devices/home/the-attic"},
          {@den, "home/the-den", "The Den", "the devices", @den},
          {@television, "home/the-attic", "The Attic", "the devices", "/devices/home/the-attic"}
        ] do
      test "success: from #{from}, a push on #{name} opens #{leads_to} of that room", context do
        page = open(context.conn, TestHouse.start(context.test), unquote(from))
        hold_name(page)
        room = in_the_list(unquote(id))
        assert attributes(page, room, "aria-label") == [unquote("#{name}, #{leads_to}")]

        click(page, room)
        assert_patched(page, unquote(path))
        assert text(page, "#room-name") == unquote(name)
        refute has_element?(page, "#room-list")
      end
    end

    test "success: a push beside it, a push on the name, B or Escape takes it away, and nothing else changes",
         context do
      house = TestHouse.start(context.test)

      for path <- @pages, page = open(context.conn, house, path), before = title(page) do
        for close <- [
              &click(&1, "#close-list"),
              &click(&1, @name),
              &button(&1, "KeyB"),
              &button(&1, "Escape")
            ] do
          hold_name(page)
          close.(page)
          refute has_element?(page, "#room-list")
          assert {path, title(page)} == {path, before}
        end
      end
    end

    for {path, to} <- [{"/", "/rooms"}, {@den, "/rooms"}, {@television, @den}, {"/chat", "/"}] do
      test "success: on #{path}, the arrow before the name opens #{to}, also while the list is open",
           context do
        house = TestHouse.start(context.test)

        for before <- [& &1, &push_name/1], page = open(context.conn, house, unquote(path)) do
          before.(page)
          click(page, @way_back)
          assert_patched(page, unquote(to))
          refute has_element?(page, "#room-list")
        end
      end
    end

    test "success: a long push brings the list too", context do
      house = TestHouse.start(context.test)

      for path <- @pages, page = open(context.conn, house, path) do
        hold_name(page)
        assert {path, over_the_page(page) != []} == {path, true}
      end
    end

    test "success: both keys say what they do, and the name also says whether the list is there",
         context do
      house = TestHouse.start(context.test)

      for {path, name, way_back} <- [
            {"/", "The Den", "The Den, change the room"},
            {@den, "The Den", "The Den, change the room"},
            {@television, "Television, The Den", "Television, The Den, back to the devices"},
            {"/chat", "The Den", "Back to the remote, The Den"}
          ],
          page = open(context.conn, house, path) do
        assert attributes(page, ".name-key button", "aria-label") ==
                 [way_back, name <> ", list of the rooms"]

        assert attributes(page, @name, "aria-expanded") == ["false"]
        push_name(page)
        assert attributes(page, @name, "aria-expanded") == ["true"]
      end
    end

    test "failure: a screen with one room alone has no list, and its name is the way back",
         context do
      others = for room <- ~w(attic shed cellar loft), do: "home/the-" <> room
      conn = put_connect_params(context.conn, %{"hidden" => HiddenRooms.write(others)})
      page = open(conn, TestHouse.start(context.test), "/")
      refute has_element?(page, "[data-list], #{@name}")
      render_hook(page, "open_list")
      refute has_element?(page, "#room-list")
      click(page, "button.name-key")
      assert_patched(page, "/rooms")
    end

    test "failure: a page that is about no room has none", context do
      house = TestHouse.start(context.test)

      for path <- ["/rooms", "/settings", "/info"], page = open(context.conn, house, path) do
        render_hook(page, "open_list")
        refute has_element?(page, "[data-list], #room-list")
      end
    end
  end

  describe "while the list is open" do
    test "success: the ring begins on the open room, the arrows lead on, and A opens a room",
         context do
      page = open(context.conn, TestHouse.start(context.test), "/")
      hold_name(page)
      assert ring(page) == ["remote-home/the-den"]

      for code <- ["ArrowRight", "ArrowDown"], do: button(page, code)
      assert ring(page) == ["remote-home/the-cellar"]
      assert_push_event(page, "show", %{id: "remote-home/the-cellar"})

      button(page, "KeyA")
      assert_patched(page, "/devices/home/the-cellar")
    end

    # On the remote, a number is a key of the television.
    test "invariant: no button works a key, and a number opens its room", context do
      page = watch_tv(context)
      hold_name(page)
      assert attributes(page, "[data-key]:not([data-codes=''])", "data-key") == []

      for code <- ~w(Digit9 KeyR KeyL Space Minus ArrowDown), do: button(page, code)
      assert has_element?(page, "#room-list")
      button(page, "Digit2")
      assert text(page, "#room-name") == "The Attic"
      refute_received {:action, _action}
    end

    # It can come before the page has heard that the list is gone.
    test "invariant: a second push of that number is no key of the room that opens", context do
      page = watch_tv(context)
      TestHouse.runs(context.test, "home/the-attic", "Watch TV")
      hold_name(page)
      for _time <- 1..2, do: button(page, "Digit2", "rooms")
      assert text(page, "#room-name") == "The Attic"
      refute_received {:action, _action}

      button(page, "Digit2", nil)
      assert_received {:action, %{data: %{device: "Box", command: "2"}}}
    end

    test "failure: when Home Assistant goes away, the list goes, and it does not come back by itself",
         context do
      page = open(context.conn, TestHouse.start(context.test), "/")
      hold_name(page)

      for link <- [:down, :up] do
        TestHouse.report(context.test, link)
        refute has_element?(page, "#room-list")
      end

      assert has_element?(page, ".name-key[data-list=closed]")
    end

    test "success: a room that goes leaves the list, and the ring stays in it", context do
      house = TestHouse.start(context.test)
      page = open(context.conn, house, "/")
      hold_name(page)
      button(page, "ArrowRight")
      TestHouse.change_files(house, &without_the_attic/1)
      assert listed(page) == ["The Den", "The Shed", "The Cellar", "The Loft"]
      assert ring(page) == ["remote-home/the-den"]
    end

    test "invariant: an open question goes, and the A of the list is no yes", context do
      page = beside_the_freezer(context)
      click(page, tile(@freezer))
      button(page, "ArrowRight")
      assert ring(page) == ["ask-yes"]

      hold_name(page)
      refute has_element?(page, "#ask")
      button(page, "KeyA")
      refute has_element?(page, "#room-list")
      refute_received {:action, _action}
    end

    # A person pushed a key on the Lock Screen, and the native app opened the page for the question.
    test "success: a question from outside takes the place of the list", context do
      page = beside_the_freezer(context)
      hold_name(page)
      render_hook(page, "ask", %{"id" => @freezer, "turn" => "off"})
      assert {over_the_page(page), ring(page)} == {["Turn off Freezer?"], ["ask-no"]}
    end

    # A second finger can push a tile before the list covers it.
    test "success: a question about a tile does so too", context do
      page = beside_the_freezer(context)
      hold_name(page)
      click(page, tile(@freezer))
      assert {over_the_page(page), ring(page)} == {["Turn off Freezer?"], ["ask-no"]}
    end
  end

  defp push_name(page) do
    click(page, @name)
    assert has_element?(page, ".name-key[data-list=open]")
  end

  # The browser looks for this mark round the name (assets/js/hands.js).
  defp hold_name(page) do
    assert has_element?(page, ".name-key[data-list=closed]")
    render_hook(page, "open_list")
    assert has_element?(page, ".name-key[data-list=open]")
  end

  defp listed(page), do: texts(page, ".room-list .line-clamp-2")
  defp over_the_page(page), do: texts(page, "#ask-what, #room-list")
  defp in_the_list(room_id), do: ".room-list " <> room_key(room_id)
  defp ring(page), do: attributes(page, "[data-ring]", "id")
  defp title(page), do: {page_title(page), texts(page, ".name-key")}
  defp click(page, selector), do: page |> element(selector) |> render_click()

  # A page that is open since before an update does not say what lies over it.
  defp button(page, code), do: push_button(page, %{"code" => code})

  defp button(page, code, question),
    do: push_button(page, %{"code" => code, "question" => question})

  defp push_button(page, button) do
    render_hook(page, "button_down", button)
    render_hook(page, "button_up", button)
  end

  defp open(conn, house, path) do
    {:ok, page, _html} = conn |> init_test_session(%{"house" => house}) |> live(path)
    page
  end

  defp watch_tv(%{conn: conn, test: test}) do
    house = TestHouse.start(test)
    TestHouse.runs(house, "home/the-den", "Watch TV")
    open(conn, house, "/")
  end

  # It is on, and a push on it asks.
  defp beside_the_freezer(%{conn: conn, test: test}) do
    house = TestHouse.start_with_the_barn(test)
    TestHouse.switched(house, "switch.barn_freezer", "on")
    open(conn, house, "/devices/home/the-barn")
  end

  defp without_the_attic(files) do
    files
    |> Map.reject(fn {path, _text} -> String.starts_with?(path, "home/The Attic/") end)
    |> Map.update!("home/home.orac", &String.replace(&1, "The Attic\n", ""))
  end
end
