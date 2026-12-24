defmodule OracWeb.TypeLiveTest do
  @moduledoc "The field for a text on the television. The Loft has an Apple TV, and the Cellar has a Roku."

  use OracWeb.ConnCase, async: true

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

  defp type(page, text), do: render_hook(page, "type", %{"text" => text})
  defp says(page), do: page |> element(".type-says") |> render()
end
