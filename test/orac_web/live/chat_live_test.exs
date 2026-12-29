defmodule OracWeb.ChatLiveTest do
  use OracWeb.ConnCase, async: true

  import Orac.ChatCase,
    only: [answers: 2, asked: 0, calls: 2, let_pass: 2, says: 2, start_chat: 2, until: 1]

  import OracWeb.TestPage, only: [attributes: 3]
  import Phoenix.LiveViewTest

  alias Orac.House
  alias OracWeb.TestHouse

  setup %{conn: conn, test: test} do
    house = TestHouse.start(test)
    id = start_chat(new_id(), house: house)
    %{house: house, id: id, page: open(conn, house, id, "/chat")}
  end

  test "success: the words go to Claude, and the answer comes on the page", %{page: page} do
    say(page, "Is the Den on?")
    assert_reply page, %{taken: true}
    assert has_element?(page, ".line-person", "Is the Den on?")

    claude = asked()
    assert has_element?(page, "#lines > .lamps")

    answers(claude, "No, it is off.")
    until(:ready)
    assert has_element?(page, ".line-claude", "No, it is off.")
    refute has_element?(page, "#lines > .lamps")
  end

  # A person says "Louder", and means the room of this page.
  test "success: Claude hears which room the page has open", %{page: page} do
    say(page, "Louder")
    assert [%{content: [%{text: house}, _words]}] = asked().request.messages
    assert house =~ "The page of The Den is open."
  end

  test "invariant: a person talks to Orac, and the page never says Claude", %{page: page} do
    assert has_element?(page, "h1", "Talk to Orac")
    refute render(page) =~ "Claude"
  end

  test "invariant: no browser looks up the site of a link before a person pushes it", %{
    conn: conn
  } do
    assert conn |> get(~p"/chat") |> get_resp_header("x-dns-prefetch-control") == ["off"]
  end

  test "failure: words that come while Claude thinks are not taken, so the field keeps them", %{
    page: page
  } do
    say(page, "Is the Den on?")
    assert_reply page, %{taken: true}
    asked()
    say(page, "And the Attic?")
    assert_reply page, %{taken: false}
  end

  test "success: Stop ends the answer, and the words so far stay", %{page: page, id: id} do
    say(page, "Tell me a story")
    says(asked(), "Once upon a time")
    let_pass(id, 1000)
    page |> element("#stop") |> render_click()
    until(:ready)
    assert has_element?(page, ".line-claude", "Once upon a time")
    refute has_element?(page, "#stop")
  end

  test "failure: too many words stay in the field, and the line that says so goes with the next ones",
       %{
         page: page
       } do
    say(page, String.duplicate("a", 8_001))
    assert_reply page, %{taken: false}
    assert has_element?(page, "#too-long", "That is too long.")

    say(page, "Is the Den on?")
    assert_reply page, %{taken: true}
    refute has_element?(page, "#too-long")
  end

  test "success: a tile that Claude pushes starts at once, and has a line", %{page: page, id: id} do
    say(page, "Watch TV")
    calls(asked(), [push_tile("home/the-den", "home/the-den/watch-tv")])
    assert_receive {:action, %{service: "remote.turn_on", data: %{activity: "Watch TV"}}}
    asked()
    # Claude can hear of the push before the page does. After this, the chat has told the page.
    let_pass(id, 0)
    assert has_element?(page, ".line-did", "The Den")
  end

  describe "before Claude turns a room off" do
    setup %{house: house, page: page} do
      TestHouse.runs(house, "home/the-den", "Watch TV")
      say(page, "Off")
      calls(asked(), [push_tile("home/the-den", "home/the-den/off")])
      until(:asking)
      :ok
    end

    test "success: the page asks, and nothing goes off", %{page: page} do
      assert has_element?(page, "#ask", "Turn off The Den?")
      refute_received {:action, _action}
    end

    test "success: a touch on the yes turns it off", %{page: page} do
      page |> element("#ask-yes") |> render_click()
      assert_receive {:action, %{service: "remote.turn_off", entity: "remote.the_den"}}
      refute has_element?(page, "#ask")
    end

    test "success: a touch on the no leaves it on", %{page: page} do
      page |> element("#ask-no") |> render_click()
      asked()
      assert has_element?(page, ".line-did", "Left on")
      refute_received {:action, _action}
    end

    test "invariant: A alone leaves it on", %{page: page} do
      button(page, "KeyA")
      asked()
      assert has_element?(page, ".line-did", "Left on")
      refute_received {:action, _action}
    end

    # The list lies over the question, and the ring is in the list then.
    test "invariant: in the list of the rooms, A and B are no answer", %{page: page} do
      button(page, "ArrowRight")
      render_hook(page, "open_list")
      assert attributes(page, "[data-ring]", "id") == ["remote-home/the-den"]
      button(page, "KeyB")
      assert has_element?(page, "#ask-yes[data-ring]")

      render_hook(page, "open_list")
      button(page, "KeyA")
      assert_patched(page, "/")
      refute_received {:action, _action}
    end

    test "success: Right and then A turn it off", %{page: page} do
      button(page, "ArrowRight")
      button(page, "KeyA")
      assert_receive {:action, %{service: "remote.turn_off", entity: "remote.the_den"}}
    end

    test "invariant: after a minute the card goes, and a late yes turns nothing off", %{
      id: id,
      page: page
    } do
      [line] = attributes(page, "#ask-yes", "phx-value-to")

      let_pass(id, 60_000)
      refute has_element?(page, "#ask")
      assert has_element?(page, ".line-did", "Nothing was sent")

      render_hook(page, "answer", %{"to" => line, "answer" => "yes"})
      refute_received {:action, _action}
    end

    test "success: new words close the question, and nothing goes off", %{page: page} do
      say(page, "Wait")
      assert_reply page, %{taken: true}
      asked()
      assert has_element?(page, ".line-did", "Nothing was sent")
      refute_received {:action, _action}
    end
  end

  # Else the A of the first yes, pushed once more, would answer the second one too.
  test "invariant: of two questions, the ring of the second one starts on the no again", %{
    house: house,
    page: page
  } do
    rooms = ["home/the-den", "home/the-attic"]
    for room <- rooms, do: TestHouse.runs(house, room, "Watch TV")
    say(page, "Everything off")
    calls(asked(), for(room <- rooms, do: push_tile(room, room <> "/off")))
    until(:asking)
    button(page, "ArrowRight")
    assert has_element?(page, "#ask-yes[data-ring]")
    button(page, "KeyA")

    assert_receive {:chat, %{state: :asking, lines: [_words, _first, _did, %{kind: :ask}]}}
    assert has_element?(page, "#ask", "Turn off The Attic?")
    assert has_element?(page, "#ask-no[data-ring]")
  end

  test "success: a room that is off already is not left on by a no", %{page: page} do
    say(page, "Off")
    calls(asked(), [push_tile("home/the-den", "home/the-den/off")])
    until(:asking)
    refute has_element?(page, "#ask-no", "leave it on")

    page |> element("#ask-no") |> render_click()
    asked()
    assert has_element?(page, ".line-did", "Not turned off")
    refute_received {:action, _action}
  end

  test "invariant: in the chat, no button presses a key of the room", %{house: house, page: page} do
    TestHouse.runs(house, "home/the-den", "Watch TV")

    for code <- String.split(OracWeb.Buttons.codes()),
        OracWeb.Buttons.action(:chat, code) == nil,
        do: button(page, code)

    refute_received {:action, _action}
    assert has_element?(page, "#words")
  end

  test "success: V opens the chat from the remote, and Start goes back", %{
    conn: conn,
    house: house,
    id: id
  } do
    page = open(conn, house, id, "/")
    button(page, "KeyV")
    assert_patch(page, "/chat")
    button(page, "Pause")
    assert_patch(page, "/")
  end

  test "invariant: only a house with a Claude has a way to the chat", %{conn: conn, house: house} do
    for path <- [
          "/",
          "/rooms",
          "/settings",
          "/info",
          "/devices/home/the-den",
          "/devices/home/the-den/television"
        ] do
      assert has_element?(open(conn, house, new_id(), path), "#page-chat")

      {:ok, page, _html} =
        conn |> init_test_session(%{"house" => house, "talk?" => false}) |> live(path)

      refute has_element?(page, "#page-chat")
      button(page, "KeyV")
      refute has_element?(page, "#words")
    end
  end

  test "invariant: another tab has a chat of its own", %{conn: conn, house: house, page: page} do
    other = open(conn, house, new_id(), "/chat")
    say(page, "Is the Den on?")
    asked()
    assert has_element?(page, ".line-person")
    refute has_element?(other, ".line-person")
  end

  test "success: the page can begin again", %{page: page} do
    say(page, "Is the Den on?")
    asked()
    page |> element("#again") |> render_click()
    until(:ready)
    refute has_element?(page, ".line-person")
  end

  test "success: the page gives the native app the name of each room, activity and device", %{
    page: page,
    house: house
  } do
    names = names(page)

    for room <- House.rooms(house), thing <- [room | room.tiles ++ room.devices] do
      assert thing.name in names
    end

    assert names == Enum.uniq(names)
  end

  test "success: the page gives the native app Orac's own name, because a person says it too", %{
    page: page
  } do
    assert "Orac" in names(page)
  end

  defp names(page) do
    [names] = attributes(page, "#say", "data-names")
    Jason.decode!(names)
  end

  # Plug.Conn has a push/2 too.
  defp push_tile(room, tile), do: Orac.ChatCase.push(room, tile)

  # As the page makes it (assets/js/chat.js).
  defp new_id, do: 16 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower)

  defp open(conn, house, id, path) do
    conn = conn |> init_test_session(%{"house" => house}) |> put_connect_params(%{"chat" => id})
    {:ok, page, _html} = live(conn, path)
    page
  end

  defp say(page, words), do: render_hook(page, "say", %{"words" => words})

  defp button(page, code) do
    render_hook(page, "button_down", %{"code" => code, "late" => 3})
    render_hook(page, "button_up", %{"code" => code, "held" => 80})
  end
end
