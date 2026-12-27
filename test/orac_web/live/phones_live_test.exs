defmodule OracWeb.PhonesLiveTest do
  use OracWeb.ConnCase, async: true

  import Orac.TestFolder, only: [read_only: 1]
  import OracWeb.TestPageClock
  import Phoenix.LiveViewTest

  alias Orac.{Clock, Phones, TestClock}
  alias OracWeb.{Doors, QrCode, TestHouse, TestPhones, TrustLink}

  @moduletag :tmp_dir
  @moduletag :capture_log

  @name "Anna's iPhone"
  @camera "type: camera\nentity: camera.door"

  # In the made-up house, everybody may do what an administrator does. `from` is what the clock of the house shows first.
  setup %{conn: conn, test: test, tmp_dir: tmp} = context do
    clock = for {:from, time} <- context, do: {:now, TestClock.now(:phones, Clock.moment(time))}
    phones = TestPhones.start(test, tmp, clock)
    session = %{"house" => TestHouse.start(test), "phones" => phones}
    %{conn: init_test_session(conn, session), phones: phones}
  end

  defp open(conn) do
    {:ok, page, _html} = live(conn, ~p"/phones")
    page
  end

  defp write_name(page, name), do: page |> form("#new-phone", name: name) |> render_submit()

  # The link on the card, and the code in it.
  defp link(page) do
    [link] = page |> render() |> select("#this-one") |> LazyHTML.attribute("href")
    link
  end

  defp code(page) do
    %URI{query: query} = page |> link() |> URI.parse()
    query |> URI.decode_query() |> Map.fetch!("code")
  end

  # What each phone on the list says.
  defp list(page) do
    for phone <- page |> render() |> select(".its-phone"),
        do: phone |> LazyHTML.text() |> String.split() |> Enum.join(" ")
  end

  defp select(html, selector), do: html |> LazyHTML.from_fragment() |> LazyHTML.query(selector)

  describe "a new phone" do
    test "success: it reads the code, and then it is on the list and the card is gone", context do
      page = open(context.conn)
      write_name(page, " #{@name} ")
      assert has_element?(page, "[role=dialog] #whose-code", @name)
      refute has_element?(page, "#new-phone")

      {:ok, id} = page |> code() |> TestPhones.read(context.phones)
      assert has_element?(page, "[id='phone-#{id}']", @name)
      refute has_element?(page, "[role=dialog]")
      assert has_element?(page, "#new-phone")
    end

    test "success: the QR code and the key have the same link to this house", %{conn: conn} do
      page = open(conn)
      write_name(page, @name)
      link = link(page)
      assert link == TrustLink.new(code(page), Doors.address("localhost"))
      assert has_element?(page, ~s([role=dialog] svg[role=img] path[d="#{QrCode.path(link)}"]))
    end

    # A phone cannot read its own screen, and a computer has no app that a camera can trust.
    test "success: the key says what it is on, and no computer has it", %{conn: conn} do
      page = open(conn)
      write_name(page, @name)
      assert has_element?(page, "#this-one[target=_blank] > .on-a-phone", "This phone")
      assert has_element?(page, "#this-one > .on-a-tablet", "This tablet")
      refute has_element?(page, "#this-one > .on-a-computer")
    end

    test "failure: a phone needs a name", %{conn: conn} do
      page = open(conn)
      write_name(page, "  ")
      assert has_element?(page, "main [role=alert]", "Give the phone a name.")
      refute has_element?(page, "[role=dialog]")
      write_name(page, @name)
      refute has_element?(page, "main [role=alert]")
    end

    # The card has a tap beside it in the page, and the key Escape of a computer.
    for {what, event, words} <- [
          {"a tap beside the card", "close", %{}},
          {"Escape", "button_down", %{"code" => "Escape"}}
        ] do
      test "success: #{what} takes the card away, and then the code does nothing", context do
        page = open(context.conn)
        write_name(page, @name)
        code = code(page)
        assert has_element?(page, "[role=dialog][phx-click-away=close]")

        render_hook(page, unquote(event), unquote(Macro.escape(words)))
        refute has_element?(page, "[role=dialog]")
        assert TestPhones.read(code, context.phones) == {:error, :code}
      end
    end

    # On that phone, the link opens the app, and the browser can let go of the page.
    test "success: when the page itself goes, its code still works", context do
      page = open(context.conn)
      write_name(page, @name)
      code = code(page)
      GenServer.stop(page.pid)
      assert {:ok, _id} = TestPhones.read(code, context.phones)
    end

    test "success: the card stays for the ten minutes of its code, and then it goes", %{
      conn: conn
    } do
      page = conn |> with_a_clock() |> open()
      write_name(page, @name)
      pass(page, :timer.minutes(9))
      assert has_element?(page, "[role=dialog]")
      pass(page, :timer.minutes(1))
      refute has_element?(page, "[role=dialog]")
      assert has_element?(page, "#new-phone")
    end

    test "success: the time of an older card takes no new one away", %{conn: conn} do
      page = conn |> with_a_clock() |> open()
      write_name(page, @name)
      pass(page, :timer.minutes(5))
      render_hook(page, "close", %{})
      write_name(page, "Ben's iPhone")
      pass(page, :timer.minutes(5))
      assert has_element?(page, "[role=dialog] #whose-code", "Ben's iPhone")
    end
  end

  describe "the phones on the list" do
    test "success: one goes after a yes, and the others stay", context do
      [anna, ben] =
        for name <- [@name, "Ben's iPhone"], do: TestPhones.trusted(context.phones, name)

      page = open(context.conn)
      page |> element("[id='remove-#{anna}']", "Remove") |> render_click()
      assert has_element?(page, "#ask-what", "Remove #{@name}?")
      assert has_element?(page, "[id='phone-#{anna}']")

      page |> element("#ask-yes", "Yes, remove it") |> render_click()
      refute has_element?(page, "[role=dialog]")
      refute has_element?(page, "[id='phone-#{anna}']")
      assert has_element?(page, "[id='phone-#{ben}']")
      assert [%{id: ^ben}] = Phones.all(context.phones)
    end

    test "success: after a no, it stays", context do
      id = TestPhones.trusted(context.phones, @name)
      page = open(context.conn)
      page |> element("[id='remove-#{id}']") |> render_click()
      page |> element("#ask-no", "No, keep it") |> render_click()
      refute has_element?(page, "[role=dialog]")
      assert [%{id: ^id}] = Phones.all(context.phones)
    end

    test "success: when somebody else removes it, the question about it goes too", context do
      id = TestPhones.trusted(context.phones, @name)
      [page, another] = for _browser <- 1..2, do: open(context.conn)
      for page <- [page, another], do: page |> element("[id='remove-#{id}']") |> render_click()
      another |> element("#ask-yes") |> render_click()
      refute has_element?(page, "[role=dialog]")
      refute has_element?(page, "[id='phone-#{id}']")
    end

    test "failure: when Orac cannot write it down, the phone stays and the page says so",
         context do
      id = TestPhones.trusted(context.phones, @name)
      page = open(context.conn)
      read_only(context.tmp_dir)
      page |> element("[id='remove-#{id}']") |> render_click()
      page |> element("#ask-yes") |> render_click()
      assert has_element?(page, "main [role=alert]", "Orac cannot write that down now.")
      assert has_element?(page, "[id='phone-#{id}']")
    end

    # An iPhone that has the app anew comes as another phone. This one did so after a few minutes, and once more on the next day.
    defp four_phones(phones) do
      for {name, later} <- [
            {@name, 0},
            {@name, :timer.minutes(9)},
            {@name, :timer.hours(24)},
            {"Ben's iPhone", 0}
          ] do
        TestClock.sleep(:phones, later)
        TestPhones.trusted(phones, name)
      end
    end

    @tag from: ~N[2026-02-03 14:05:00]
    test "success: phones with the same name say the day, and the time where the day is the same",
         context do
      four_phones(context.phones)

      assert context.conn |> open() |> list() == [
               "#{@name} 3 February 2026, 14:05",
               "#{@name} 3 February 2026, 14:14",
               "#{@name} 4 February 2026",
               "Ben's iPhone"
             ]
    end

    # What a phone says can get shorter when another one goes.
    @tag from: ~N[2026-02-03 14:05:00]
    test "success: with phones of one name, the key and its question say which one goes",
         context do
      [first, second, third, ben] = four_phones(context.phones)
      page = open(context.conn)

      for {id, which} <- [
            {second, "#{@name}, 3 February 2026, 14:14"},
            {first, "#{@name}, 3 February 2026"},
            {ben, "Ben's iPhone"},
            {third, @name}
          ] do
        page |> element(~s([id="remove-#{id}"][aria-label="Remove #{which}"])) |> render_click()
        assert has_element?(page, "#ask-what", "Remove #{which}?")
        page |> element("#ask-yes") |> render_click()
        refute has_element?(page, "[id='phone-#{id}']")
      end
    end

    # The person who answers has to know which one goes, also when the other one has just come.
    @tag from: ~N[2026-02-03 14:05:00]
    test "success: a question gets the day when another phone comes with the same name",
         context do
      id = TestPhones.trusted(context.phones, @name)
      page = open(context.conn)
      page |> element("[id='remove-#{id}']") |> render_click()
      assert has_element?(page, "#ask-what", "Remove #{@name}?")

      TestClock.sleep(:phones, :timer.hours(24))
      TestPhones.trusted(context.phones, @name)
      assert has_element?(page, "#ask-what", "Remove #{@name}, 3 February 2026?")
    end
  end

  test "success: each way off the page leads to another page of the house", %{conn: conn} do
    for {part, to} <- [
          {".name-key", "/settings"},
          {"#page-home", "/"},
          {"#page-rooms", "/rooms"},
          {"#page-devices", "/devices"}
        ] do
      page = open(conn)
      page |> element(part) |> render_click()
      assert_redirect(page, to)
    end
  end

  # As on the page of the rooms.
  test "success: a house with only a camera has no way to a remote", %{conn: conn, test: house} do
    TestHouse.change_files(house, fn _files -> %{"home/The Attic/door.device" => @camera} end)
    TestHouse.report(house, {:state, "camera.door", %{state: "idle", attributes: %{}}})
    page = open(conn)
    assert has_element?(page, "#page-rooms")
    refute has_element?(page, "#page-home")
  end

  test "success: on a computer, Escape leads back to the settings", %{conn: conn} do
    page = open(conn)
    render_hook(page, "button_down", %{"code" => "Escape"})
    assert_redirect(page, ~p"/settings")
  end
end
