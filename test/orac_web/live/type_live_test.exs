defmodule OracWeb.TypeLiveTest do
  @moduledoc "The field for a text on the television. The Loft has an Apple TV, and the Cellar has a Roku."

  use OracWeb.ConnCase, async: true

  import OracWeb.TestPageClock
  import Phoenix.LiveViewTest

  alias OracWeb.TestHouse

  @moduletag :capture_log

  setup %{conn: conn, test: test} do
    house = TestHouse.start(test, by_hand: true)
    TestHouse.set_up_the_loft(house, "idle")
    TestHouse.text_field_in_the_loft(house, :open)
    TestHouse.set_up_the_cellar(house)
    %{house: house, page: open(conn, house, "home/the-loft")}
  end

  test "success: the field stands in the place of the numbers", %{page: page} do
    assert has_element?(page, ".type textarea")
    refute has_element?(page, ".pad")
  end

  test "success: what takes no text has its numbers", %{conn: conn, house: house} do
    TestHouse.runs(house, "home/the-den", "Watch TV")
    page = open(conn, house, "home/the-den")
    assert has_element?(page, ".pad")
    refute has_element?(page, ".type")
  end

  describe "while Home Assistant keeps the texts" do
    @describetag :tmp_dir

    setup %{conn: conn, tmp_dir: folder},
      do: %{conn: init_test_session(conn, %{"texts" => folder})}

    test "success: a sentence above the field says so", %{conn: conn, house: house} do
      page = open(conn, house, "home/the-loft")
      assert has_element?(page, ".text-kept", "Home Assistant keeps this text, also a password.")
    end

    test "failure: while the TV waits for no text, nobody has to know", context do
      %{conn: conn, house: house} = context
      TestHouse.text_field_in_the_loft(house, :closed)
      page = open(conn, house, "home/the-loft")
      assert has_element?(page, ".type")
      refute has_element?(page, ".text-kept")
    end

    test "invariant: it stays while a Roku is away, so that no key moves", context do
      %{conn: conn, house: house} = context
      page = open(conn, house, "home/the-cellar")
      goes_away(house, ["remote.cellar_roku", "media_player.cellar_roku"])
      assert has_element?(page, ~s(.type[data-field="away"] .text-kept))
    end

    test "invariant: it does not come when an Apple TV goes away that waits for no text",
         context do
      %{conn: conn, house: house} = context
      TestHouse.text_field_in_the_loft(house, :closed)
      page = open(conn, house, "home/the-loft")
      goes_away(house, ["remote.loft_apple_tv", "media_player.loft_apple_tv"])
      assert has_element?(page, ~s(.type[data-field="away"]))
      refute has_element?(page, ".text-kept")
    end

    test "success: once an administrator has said that the lines are in, it is gone", context do
      %{conn: conn, house: house, tmp_dir: folder} = context
      :ok = Orac.KeptTexts.stopped(%{administrator?: true}, folder)
      page = open(conn, house, "home/the-loft")
      assert has_element?(page, ".type")
      refute has_element?(page, ".text-kept")
    end
  end

  test "success: in the made-up house, nobody keeps a text", %{page: page} do
    refute has_element?(page, ".text-kept")
  end

  test "success: a text goes to the device, and the field empties when it is there", %{
    house: house,
    page: page
  } do
    type(page, "the news ")
    assert_receive {:action, %{service: "apple_tv.set_keyboard_text", data: data} = action}
    assert data.text.text == "the news "
    assert says(page) =~ "On its way"

    TestHouse.report(house, {:done, action})
    assert says(page) =~ "Sent"
    refute has_element?(page, "#text-not-taken")
    assert_push_event page, "typed", %{}
  end

  test "failure: a text that the device refuses says so, and the field keeps it", %{
    house: house,
    page: page
  } do
    type(page, "the news")
    assert_receive {:action, action}
    TestHouse.refuse(house, action)
    assert has_element?(page, "#text-not-taken[hidden]", "Apple TV did not take that text.")
    assert_push_event page, "card", %{id: "text-not-taken"}
    refute_push_event page, "typed", %{}, 0
  end

  test "invariant: a second text waits for the word on the first", %{page: page} do
    type(page, "the news")
    assert_receive {:action, %{service: "apple_tv.set_keyboard_text"}}
    assert has_element?(page, ".type button[disabled]")
    # The house refuses an empty text at once. So the word would change if the page asked it.
    type(page, "")
    assert says(page) =~ "On its way"
  end

  test "success: with no text field on the TV, the field rests, and a screen reader hears why", %{
    house: house,
    page: page
  } do
    TestHouse.text_field_in_the_loft(house, :closed)
    assert says(page) =~ "Open a search on the TV first."
    assert has_element?(page, ~s(.type[data-field="closed"] button[disabled]))
  end

  test "failure: while the Roku is away, its field rests, and stays where it is", %{
    conn: conn,
    house: house
  } do
    page = open(conn, house, "home/the-cellar")
    goes_away(house, ["remote.cellar_roku", "media_player.cellar_roku"])
    assert has_element?(page, ~s(.type[data-field="away"] button[disabled]))
    assert has_element?(page, "#away", "Roku is not answering.")
  end

  test "failure: a text for a field that has closed goes nowhere, and the page says so", %{
    house: house,
    page: page
  } do
    TestHouse.text_field_in_the_loft(house, :closed)
    type(page, "the news")
    assert has_element?(page, "#text-not-taken[hidden]", "Apple TV did not take that text.")
    assert_push_event page, "card", %{id: "text-not-taken"}
    refute_received {:action, %{service: "apple_tv.set_keyboard_text"}}
  end

  test "invariant: the field stays while a text goes in, also when the Apple TV says that it closed",
       %{
         house: house,
         page: page
       } do
    type(page, "the news")
    TestHouse.text_field_in_the_loft(house, :closed)
    assert has_element?(page, ~s(.type[data-field="open"]))
  end

  test "success: a second after a text is in, the field is again as the Apple TV says", %{
    conn: conn,
    house: house
  } do
    page = conn |> with_a_clock() |> open(house, "home/the-loft")
    type(page, "the news")
    assert_receive {:action, action}
    TestHouse.report(house, {:done, action})
    TestHouse.text_field_in_the_loft(house, :closed)
    assert has_element?(page, ~s(.type[data-field="open"]))
    pass(page, :timer.seconds(1))
    assert has_element?(page, ~s(.type[data-field="closed"]))
  end

  test "success: the Roku takes a text too", %{conn: conn, house: house} do
    page = open(conn, house, "home/the-cellar")
    type(page, "news")
    assert_receive {:action, %{service: "remote.send_command", data: %{command: _}} = action}
    TestHouse.report(house, {:done, action})
    assert says(page) =~ "Sent"
  end

  test "invariant: each room has a field of its own, and says nothing of a text for another", %{
    page: page
  } do
    type(page, "the news")
    render_hook(page, "room", %{"room" => "home/the-cellar"})
    assert has_element?(page, text_field("home/the-cellar"))
    refute has_element?(page, text_field("home/the-loft"))
    refute says(page) =~ "On its way"
  end

  test "success: the button W goes into the field", %{page: page} do
    render_hook(page, "button_down", %{"code" => "KeyW"})
    assert_push_event page, "type", %{}
  end

  defp open(conn, house, room) do
    conn =
      conn |> init_test_session(%{"house" => house}) |> put_connect_params(%{"last_room" => room})

    {:ok, page, _html} = live(conn, "/")
    page
  end

  defp goes_away(house, entities) do
    for entity <- entities,
        do: TestHouse.report(house, {:state, entity, %{state: "unavailable", attributes: %{}}})
  end

  defp type(page, text), do: render_hook(page, "type", %{"text" => text})
  defp says(page), do: page |> element(".type-says") |> render()
end
