defmodule OracWeb.SetUpLiveTest do
  use OracWeb.ConnCase, async: true

  import Orac.TestInventory
  import Phoenix.LiveViewTest

  alias Orac.{House, TestFiles}
  alias Orac.Chat.Prompt
  alias OracWeb.{NewDevices, TestHouse, Tiles}

  @moduletag :tmp_dir
  @moduletag :capture_log

  @areas [{"loft", "Loft"}, {"den", "Den"}]

  # Home Assistant has these two in no room. The name of the second one says where it is.
  @lamp thing("light.lamp", "Lamp", nil, device: "lamp")
  @loft_light thing("light.loft", "Loft Light", nil, device: "loft light")

  # And these are in their rooms. Nobody but a person knows what they are.
  @fan thing("switch.fan", "Fan", "loft", class: "outlet")
  @gate thing("switch.gate", "Gate", "den")
  @porch thing("switch.porch", "Porch Light", "den")

  setup %{conn: conn, test: test, tmp_dir: tmp} = context do
    files = TestHouse.start_new(test, tmp, @areas, context[:things] || [@lamp, @loft_light])
    session = %{"house" => test, "files" => files, "ask" => ask(context)}
    %{conn: init_test_session(conn, session), folder: Path.join(tmp, "config"), files: files}
  end

  # Home Assistant, as far as Orac asks it here. The test hears each question, and with `:by_hand` it gives the answer too.
  defp ask(%{by_hand: true}) do
    test = self()

    fn type, fields ->
      send(test, {:asked, {type, fields}, self()})
      receive(do: ({:answer, answer} -> answer))
    end
  end

  defp ask(context) do
    test = self()
    answer = Map.get(context, :answer, {:ok, %{"area_id" => "attic"}})

    fn type, fields ->
      send(test, {:asked, {type, fields}, self()})
      answer
    end
  end

  defp open(conn, path) do
    {:ok, page, _html} = live(conn, path)
    page
  end

  # A person pushes the key with these words on the card, and Orac has done it.
  defp answer(page, words, test) do
    page |> element("[role=dialog] button", words) |> render_click()
    settle(page, test)
  end

  defp settle(page, test) do
    render_async(page)
    _rooms = House.rooms(test)
    page
  end

  # A push of a button. As the browser does, it says which card the person saw.
  defp down(page, code), do: down(page, code, card(page))

  defp down(page, code, card),
    do: render_hook(page, "button_down", %{"code" => code, "question" => card})

  # Which card about a new device the page shows, or `nil`.
  defp card(page),
    do: page |> render() |> attributes("[data-question]", "data-question") |> List.first()

  defp attributes(html, selector, name) do
    html
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute(name)
  end

  # The question on the card, or `nil` when there is none.
  defp asks(page), do: page |> render() |> texts("[role=dialog] > p") |> List.first()

  defp texts(html, selector) do
    for part <- html |> LazyHTML.from_fragment() |> LazyHTML.query(selector),
        do: part |> LazyHTML.text() |> String.split() |> Enum.join(" ")
  end

  defp waiting(page), do: page |> render() |> texts("#{last_row()} .which") |> List.first()
  defp last_row, do: ~s([id="#{Tiles.dom_id(NewDevices.place())}"])

  describe "a house where nobody has set up anything yet" do
    test "success: its first page says how many devices wait, and its key leads to the first question",
         %{conn: conn} do
      page = open(conn, ~p"/rooms")
      how_many = length([@lamp, @loft_light])
      assert has_element?(page, "#first-day h1", "#{how_many} devices are not set up yet.")

      page |> element("#set-them-up", "Set them up") |> render_click()
      assert_patch(page, ~p"/set-up")
      assert asks(page) == "Where is Lamp?"
    end

    @tag things: [@lamp]
    test "success: one device has its name there", %{conn: conn} do
      page = open(conn, ~p"/rooms")
      assert has_element?(page, "#first-day h1", "Lamp is not set up yet.")
      assert has_element?(page, "#logo")
      assert has_element?(page, "#set-them-up", "Set it up")
    end

    test "success: the button A pushes the key", %{conn: conn} do
      conn |> open(~p"/rooms") |> tap(&down(&1, "KeyA")) |> assert_patch(~p"/set-up")
    end

    test "success: there is no other page to go to but the settings", %{conn: conn} do
      page = open(conn, ~p"/rooms")
      assert has_element?(page, "#page-settings")
      refute has_element?(page, "#pages")
      refute has_element?(page, "#page-chat")
    end

    test "success: the address of the remote and that of the devices show the same", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/rooms"}}} = live(conn, ~p"/")
      assert conn |> open(~p"/devices") |> has_element?("#set-them-up")
    end

    test "success: with the first device in a room, that page is over", %{conn: conn, test: test} do
      page = conn |> open(~p"/set-up") |> answer("Den", test)
      page |> element("[role=dialog] button[phx-click=next_device]") |> has_element?() |> refute()
      page |> down("Escape")
      page |> element("#pages #page-devices", "Devices") |> has_element?() |> assert()
    end

    @tag things: []
    test "failure: with nothing to set up, it does not come", %{conn: conn} do
      page = open(conn, ~p"/rooms")
      refute has_element?(page, "#first-day")
      assert has_element?(page, "#pages")
    end
  end

  describe "the card about a device" do
    test "success: a push on a room puts the device there, and the next question comes",
         %{conn: conn, test: test, folder: folder} do
      page = conn |> open(~p"/set-up") |> answer("Den", test)
      assert_received {:asked, {"config/device_registry/update", put}, _page}
      assert put == %{device_id: "lamp", area_id: "den"}

      assert %{"home/den/lamp.device" => "type: light\nentity: light.lamp\n"} =
               TestFiles.on_the_disk(folder)

      assert asks(page) == "Where is Loft Light?"
    end

    test "success: the room that the name says is the yellow one", %{conn: conn, test: test} do
      page = open(conn, ~p"/set-up")
      refute has_element?(page, "[role=dialog] .tile.bg-yellow:not([id^=save])")
      answer(page, "Den", test)
      assert has_element?(page, "[role=dialog] .tile.bg-yellow:not([id^=save])", "Loft")
    end

    test "success: a room has the language of the home, and the other answers do not", %{
      conn: conn,
      test: test
    } do
      TestHouse.report(test, {:region, %{country: "DE", time_zone: nil, language: "de"}})
      page = open(conn, ~p"/set-up")
      assert has_element?(page, "[role=dialog] .tile[lang=de]", "Den")
      assert has_element?(page, "[role=dialog] .tile:not([lang])", "Hide it")
    end

    test "success: a room has the shade of the rooms, and the other answers do not", %{conn: conn} do
      page = open(conn, ~p"/set-up")
      assert has_element?(page, "[role=dialog] .tile.bg-room", "Den")
      assert has_element?(page, "[role=dialog] .tile:not(.bg-room)", "Hide it")
    end

    @tag things: [@lamp]
    test "success: after the last answer, a person is among the rooms with the device in it",
         %{conn: conn, test: test} do
      page = conn |> open(~p"/set-up") |> answer("Den", test)
      assert_patch(page, ~p"/rooms")
      assert has_element?(page, tile("home/den/lights"))
      refute has_element?(page, last_row())
    end

    @tag things: [@lamp]
    test "success: a person gives a new room its name on the card", %{conn: conn, test: test} do
      page = open(conn, ~p"/set-up")
      form = page |> element("form[phx-hook=NewRoom]")
      render_hook(form, "name_room", %{"device" => "light.lamp", "name" => " Attic "})
      settle(page, test)

      assert_received {:asked, {"config/area_registry/create", %{name: "Attic"}}, _page}
      assert_patch(page, ~p"/rooms")
      assert has_element?(page, tile("home/attic/lights"))
    end

    @tag things: [@lamp]
    test "success: a device that a person hides is on no page", %{conn: conn, test: test} do
      page = conn |> open(~p"/set-up") |> answer("Hide it", test)
      assert_patch(page, ~p"/rooms")
      refute has_element?(page, last_row())
      refute render(page) =~ "Lamp"
    end

    test "success: the arrow leaves a device for later, and the last one has no arrow", %{
      conn: conn
    } do
      page = open(conn, ~p"/set-up")
      page |> element("[role=dialog] [aria-label='The next device']") |> render_click()
      assert asks(page) == "Where is Loft Light?"
      refute has_element?(page, "[role=dialog] [aria-label='The next device']")
    end

    @tag answer: {:error, "Device is locked"}
    test "failure: what went wrong stands on the card, and a person can push again", %{
      conn: conn,
      test: test,
      folder: folder
    } do
      before = TestFiles.on_the_disk(folder)
      page = conn |> open(~p"/set-up") |> answer("Den", test)

      assert has_element?(
               page,
               "[role=dialog] [role=alert]",
               "Home Assistant says: Device is locked."
             )

      assert has_element?(page, "[role=dialog] button:not([aria-busy])", "Den")
      assert TestFiles.on_the_disk(folder) == before
    end

    @tag :by_hand
    test "failure: until the answer is there, a second push does nothing", %{
      conn: conn,
      test: test
    } do
      page = open(conn, ~p"/set-up")
      page |> element("[role=dialog] button", "Den") |> render_click()
      assert has_element?(page, "[role=dialog] button[aria-busy=true]", "Den")
      assert_receive {:asked, {_update, %{area_id: "den"}}, home_assistant}

      page |> element("[role=dialog] button", "Loft") |> render_click()
      page |> element("[role=dialog] [aria-label='The next device']") |> render_click()
      down(page, "KeyA")
      assert asks(page) == "Where is Lamp?"
      send(home_assistant, {:answer, {:ok, %{}}})
      settle(page, test)
      refute_received {:asked, _question, _page}
      assert asks(page) == "Where is Loft Light?"
    end

    test "failure: a push for a device that is not on the card any more does nothing", %{
      conn: conn
    } do
      page = open(conn, ~p"/set-up")
      about = %{"device" => "light.loft", "answer" => "home/den"}
      render_hook(page, "answer_about", about)
      render_async(page)
      refute_received {:asked, _question, _page}
      assert asks(page) == "Where is Lamp?"
    end

    test "success: an answer on another screen counts here too", %{conn: conn, test: test} do
      [phone, tablet] = for _screen <- 1..2, do: open(conn, ~p"/set-up")
      answer(phone, "Den", test)
      assert asks(tablet) == "Where is Loft Light?"
    end

    @tag things: [@lamp, thing("light.den", "Den Lamp", "den")]
    test "success: B takes the card away, and the device stays in the last row", %{conn: conn} do
      page = open(conn, ~p"/set-up")
      down(page, "KeyB")
      assert_patch(page, ~p"/rooms")
      assert {asks(page), waiting(page)} == {nil, "Lamp"}
    end

    # Else the next push on A would start something in a room.
    @tag things: [@lamp, thing("light.den", "Den Lamp", "den")]
    test "success: after B, the ring is on the last row, and A asks again", %{conn: conn} do
      page = open(conn, ~p"/set-up")
      down(page, "KeyB")
      assert_patch(page, ~p"/rooms")

      assert page |> render() |> attributes("[data-ring]", "id") ==
               [Tiles.dom_id(NewDevices.place())]

      down(page, "KeyA")
      assert_patch(page, ~p"/set-up")
      assert asks(page) == "Where is Lamp?"
    end

    @tag :by_hand
    test "success: an answer counts also when a person closes its card before it is there", %{
      conn: conn,
      test: test,
      folder: folder
    } do
      page = open(conn, ~p"/set-up")
      page |> element("[role=dialog] button", "Den") |> render_click()
      assert_receive {:asked, {_update, %{area_id: "den"}}, home_assistant}
      down(page, "KeyB")
      page |> element("#set-them-up") |> render_click()
      assert asks(page) == "Where is Lamp?"

      send(home_assistant, {:answer, {:ok, %{}}})
      settle(page, test)
      assert asks(page) == "Where is Loft Light?"
      assert %{"home/den/lamp.device" => _its_text} = TestFiles.on_the_disk(folder)
    end

    test "failure: while Home Assistant is away, there is no card, and it comes back", %{
      conn: conn,
      test: test
    } do
      page = open(conn, ~p"/set-up")
      TestHouse.report(test, :down)
      assert asks(page) == nil
      for code <- ~w(KeyA ArrowRight KeyX), do: down(page, code)
      render_async(page)
      refute_received {:asked, _question, _page}

      TestHouse.report(test, :up)
      assert asks(page) == "Where is Lamp?"
    end

    @tag things: [thing("light.lamp", "Lamp", "den")]
    test "failure: with nothing to ask, its address leads to the rooms", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/rooms"}}} = live(conn, ~p"/set-up")
    end
  end

  describe "the buttons of the handheld on a card" do
    # The keys on the card, as the page shows them.
    defp ring(page) do
      [id] = page |> render() |> attributes("[role=dialog] [data-ring]", "id")
      id
    end

    test "success: the arrows move the ring over the answers, and A pushes the one with the ring",
         %{conn: conn, test: test} do
      page = open(conn, ~p"/set-up")
      assert ring(page) == Tiles.dom_id({"light.lamp", "home/den"})
      down(page, "ArrowRight")
      assert ring(page) == Tiles.dom_id({"light.lamp", "home/loft"})
      down(page, "KeyA")
      settle(page, test)
      assert_received {:asked, {_update, %{device_id: "lamp", area_id: "loft"}}, _page}
    end

    test "success: the ring begins on the room that the name says", %{conn: conn} do
      page = open(conn, ~p"/set-up")
      down(page, "KeyX")
      assert asks(page) == "Where is Loft Light?"
      assert ring(page) == Tiles.dom_id({"light.loft", "home/loft"})
    end

    test "failure: a second push for a card that is over does nothing", %{conn: conn, test: test} do
      page = open(conn, ~p"/set-up")
      first = card(page)
      down(page, "KeyA", first)
      settle(page, test)
      assert_received {:asked, {_update, %{device_id: "lamp"}}, _page}

      down(page, "KeyA", first)
      render_async(page)
      refute_received {:asked, _question, _page}
      assert asks(page) == "Where is Loft Light?"
    end

    test "failure: a push from before the card came is no answer", %{conn: conn} do
      page = open(conn, ~p"/set-up")
      down(page, "KeyA", nil)
      render_async(page)
      refute_received {:asked, _question, _page}
      assert asks(page) == "Where is Lamp?"
    end

    test "success: A on the key for a new room opens its field in the browser", %{conn: conn} do
      page = open(conn, ~p"/set-up")
      for _step <- 1..2, do: down(page, "ArrowRight")
      assert ring(page) == Tiles.dom_id({"light.lamp", "new-room"})
      down(page, "KeyA")
      assert_push_event(page, "name_room", %{})
    end
  end

  describe "the page with the lamps" do
    @describetag things: [@fan, @gate, @porch]

    test "success: what the name calls a lamp has its tick already", %{conn: conn} do
      page = open(conn, ~p"/set-up")
      ticked = page |> render() |> attributes("input[type=checkbox][checked]", "id")
      assert ticked == ["tick-switch.porch"]
      assert page |> render() |> texts(".pick .says") == ["Loft", "Den", "Den"]
    end

    test "success: each one with a tick is a lamp, and each other one gets a card", %{
      conn: conn,
      test: test,
      folder: folder
    } do
      page = open(conn, ~p"/set-up")
      page |> form("#lamps") |> render_change(%{"lamps" => %{"switch.fan" => "true"}})
      page |> form("#lamps") |> render_submit()
      settle(page, test)

      assert %{
               "home/loft/fan.device" => "type: light\nentity: switch.fan\n",
               "home/den/porch-light.device" => "type: light\nentity: switch.porch\n",
               "home/den/gate.device" => "entity: switch.gate\n"
             } = TestFiles.on_the_disk(folder)

      assert asks(page) == "What is Gate?"
    end

    test "success: with no tick, each one gets a card, and no file changes", %{
      conn: conn,
      test: test,
      folder: folder
    } do
      before = TestFiles.on_the_disk(folder)
      page = open(conn, ~p"/set-up")
      page |> form("#lamps", %{"lamps" => %{"switch.porch" => "false"}}) |> render_submit()
      settle(page, test)
      assert asks(page) == "What is Fan?"
      assert TestFiles.on_the_disk(folder) == before
    end

    test "failure: a second push on Save finds a card there, and does nothing", %{
      conn: conn,
      test: test
    } do
      page = open(conn, ~p"/set-up")
      page |> form("#lamps") |> render_submit()
      settle(page, test)
      again = %{"lamps" => %{"switch.fan" => "true", "switch.gate" => "true"}}
      for event <- ~w(tick_lamps save_lamps), do: render_hook(page, event, again)
      render_async(page)
      assert asks(page) == "What is Fan?"
    end

    test "failure: while Home Assistant is away, no button does anything, and the ticks stay", %{
      conn: conn,
      test: test
    } do
      page = open(conn, ~p"/set-up")
      page |> form("#lamps") |> render_change(%{"lamps" => %{"switch.fan" => "true"}})
      TestHouse.report(test, :down)
      refute has_element?(page, "#lamps")
      for code <- ~w(KeyA ArrowRight KeyX), do: down(page, code)

      TestHouse.report(test, :up)
      ticked = page |> render() |> attributes("input[type=checkbox][checked]", "id")
      assert ticked == ["tick-switch.fan", "tick-switch.porch"]
    end

    test "success: what a thing is goes into its file", %{conn: conn, test: test, folder: folder} do
      page = open(conn, ~p"/set-up")
      page |> form("#lamps") |> render_submit()
      page |> settle(test) |> answer("It stays on", test)

      assert %{"home/loft/fan.device" => "type: switch\nentity: switch.fan\nask: Off\n"} =
               TestFiles.on_the_disk(folder)

      assert asks(page) == "What is Gate?"
    end

    test "success: that page has no ways to the others, and Escape goes back", %{conn: conn} do
      page = open(conn, ~p"/set-up")
      refute has_element?(page, "#pages")
      assert has_element?(page, "#hands[data-codes=Escape]", "")
      down(page, "Escape")
      assert_patch(page, ~p"/rooms")
    end
  end

  describe "the last row of the page of the rooms" do
    @describetag things: [@lamp, @loft_light, thing("light.den", "Den Lamp", "den")]

    test "success: it has the name of each device, and a push opens the questions", %{conn: conn} do
      page = open(conn, ~p"/rooms")
      assert waiting(page) == "Lamp, Loft Light"
      page |> element(last_row(), "Not set up yet") |> render_click()
      assert_patch(page, ~p"/set-up")
      assert asks(page) == "Where is Lamp?"
    end

    # Claude tells people where this row is.
    test "invariant: Claude and the page behind it call it by the words that stand on it", %{
      conn: conn
    } do
      page = open(conn, ~p"/rooms")
      [words] = page |> render() |> texts("#{last_row()} .room-key")
      "Made-up house: " <> name = page_title(page)
      assert Prompt.system([], :page) =~ ~s(at the end of the page #{name}. There, "#{words}")
      assert conn |> open(~p"/set-up") |> page_title() =~ words
    end

    test "success: the ring comes to it last, and A pushes it", %{conn: conn} do
      page = open(conn, ~p"/rooms")
      for _row <- 1..5, do: down(page, "ArrowDown")
      assert has_element?(page, last_row() <> "[data-ring]")
      down(page, "KeyA")
      assert_patch(page, ~p"/set-up")
    end

    test "failure: while Home Assistant is away, the row is not there", %{conn: conn, test: test} do
      page = open(conn, ~p"/rooms")
      TestHouse.report(test, :down)
      refute has_element?(page, last_row())
    end
  end

  describe "a switch that nobody has named" do
    @describetag things: [@gate, @porch, @lamp]

    test "success: its dim tile asks what it is, and a push opens that question alone", %{
      conn: conn,
      test: test
    } do
      page = open(conn, ~p"/devices/home/den")
      gate = tile("home/den/gate")
      assert has_element?(page, gate <> " .says", "What is it?")

      page |> element(gate) |> render_click()
      assert asks(page) == "What is Gate?"
      refute has_element?(page, "[role=dialog] [aria-label='The next device']")

      answer(page, "Something else", test)
      assert asks(page) == nil
      assert has_element?(page, gate <> "[role=switch]")
      refute_received {:action, _action}
    end

    test "success: a push beside the card takes it away, and the tile still asks", %{conn: conn} do
      page = open(conn, ~p"/devices/home/den")
      page |> element(tile("home/den/gate")) |> render_click()
      render_hook(page, "close_card", %{})
      assert asks(page) == nil
      assert has_element?(page, tile("home/den/gate") <> " .says", "What is it?")
    end
  end
end
