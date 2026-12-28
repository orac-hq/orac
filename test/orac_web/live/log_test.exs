defmodule OracWeb.LogTest do
  @moduledoc "What the log says of a page when it has each line of each module, as with the setting `detailed_log` at home."

  # It changes the level of the log for the whole app. So it runs alone.
  use OracWeb.ConnCase, async: false

  import Orac.ChatCase, only: [answers: 2, asked: 0, start_chat: 2, until: 1]
  import Orac.HouseCase, only: [log_from: 1]
  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest

  alias OracWeb.{TestHouse, TestPhones}

  @moduletag :capture_log

  setup %{conn: conn, test: test} do
    log_from(:debug)
    house = TestHouse.start(test)

    id = start_chat(a_new_name(), house: house)
    conn = init_test_session(conn, %{"house" => house})
    {:ok, page, _html} = conn |> put_connect_params(%{"chat" => id}) |> live("/chat")
    %{page: page, house: house, conn: conn}
  end

  test "invariant: it has each event, but nothing that a person says or that Claude answers", %{
    page: page
  } do
    log =
      capture_log([level: :debug], fn ->
        render_hook(page, "say", %{"words" => "Is the Den on?"})
        answers(asked(), "No, it is off.")
        until(:ready)
        render_hook(page, "button_down", %{"code" => "KeyZ", "a_new_field" => "Is the Den on?"})
      end)

    assert log =~ ~s(HANDLE EVENT "say")
    for words <- ["Is the Den", "it is off"], do: refute(log =~ words)
  end

  test "invariant: it has the push that sends a text to the television, and none of the text",
       context do
    page = open_the_loft(context)

    log =
      capture_log([level: :debug], fn ->
        render_hook(page, "type", %{"text" => "the news"})
        assert_receive {:action, %{data: %{text: %{text: "the news"}}}}
        TestHouse.text_field_in_the_loft(context.house, :closed)
        render_hook(page, "type", %{"text" => "the news"})
      end)

    assert log =~ ~s(HANDLE EVENT "type")
    assert log =~ "The house refused a text"
    refute log =~ "the news"
  end

  test "invariant: a key that the house refuses has its name on one line, and a number has none",
       %{page: page} do
    log =
      capture_log([level: :warning], fn ->
        render_hook(page, "press", %{"key" => "digit_7"})
        render_hook(page, "press", %{"key" => "up\nThe house is on fire"})

        render_hook(page, "push", %{
          "room" => "home/the-den",
          "tile" => "up\nThe house is on fire"
        })
      end)

    assert log =~ "The house refused a number for"
    assert log =~ ~S(The house refused "up\nThe house is on fire" for)
    refute log =~ "digit_7"
    refute log =~ "\nThe house is on fire"
  end

  test "failure: a push in the app that needs a yes, on what is gone, is there on one line", %{
    page: page
  } do
    gone = %{"id" => "gate\nThe house is on fire", "turn" => "off"}
    log = capture_log([level: :warning], fn -> render_hook(page, "ask", gone) end)

    assert log =~ ~S(The house refused "gate\nThe house is on fire" for)
    refute log =~ "\nThe house is on fire"
  end

  test "success: it names the keys, the times and the rooms, for whoever looks for a fault", %{
    page: page
  } do
    log =
      capture_log([level: :debug], fn ->
        render_hook(page, "button_down", %{"code" => "ArrowUp", "late" => 3})
        render_hook(page, "button_up", %{"code" => "ArrowUp", "held" => 80})
      end)

    for value <- [~s("code" => "ArrowUp"), ~s("late" => 3), ~s("held" => 80)],
        do: assert(log =~ value)
  end

  test "invariant: a page that breaks leaves none of the words in the log", %{page: page} do
    Process.flag(:trap_exit, true)
    render_hook(page, "say", %{"words" => "Is the Den on?"})
    asked()

    log =
      capture_log(fn -> catch_exit(render_hook(page, "say", %{"no_words" => "Is the Den"})) end)

    assert log =~ "OracWeb.HouseLive crashed: FunctionClauseError"
    assert log =~ "HouseLive.handle_event/3"
    refute log =~ "Is the Den"
  end

  test "invariant: so does one that breaks because the house is gone when it sends a text",
       context do
    Process.flag(:trap_exit, true)
    page = open_the_loft(context)
    stop_supervised!(Orac.House.Server)

    log =
      capture_log(fn -> catch_exit(render_hook(page, "type", %{"text" => "the news"})) end)

    assert log =~ "OracWeb.HouseLive crashed"
    refute log =~ "the news"
  end

  describe "of a new phone" do
    @describetag :tmp_dir

    setup %{conn: conn, test: test, tmp_dir: tmp} do
      phones = TestPhones.start(test, tmp)
      {:ok, page, _html} = conn |> init_test_session(%{"phones" => phones}) |> live("/phones")
      %{phones: phones, page: page}
    end

    test "invariant: it has the push for a code, but no name and no code", %{page: page} do
      log =
        capture_log([level: :debug], fn ->
          page |> form("#new-phone", name: "Anna's iPhone") |> render_submit()
        end)

      assert log =~ ~s(HANDLE EVENT "trust")
      [_page, code] = Regex.run(~r/code=([\w-]+)/, render(page))
      for words <- ["Anna", code], do: refute(log =~ words)
    end

    test "invariant: it says that a phone came, and nothing of what it brought", context do
      anna = %{id: "anna", administrator?: true}
      {:ok, %{code: code}} = Orac.Phones.code(anna, "Anna's iPhone", context.phones)
      %{"key" => key, "proof" => proof, "signature" => signature} = TestPhones.request(code)
      brought = %{"key" => key, "proof" => proof, "signature" => signature}

      log =
        capture_log([level: :debug], fn ->
          context.conn
          |> put_req_header("x-orac-app", "1.0")
          |> assign(:phones, context.phones)
          |> post("/app/trust", Map.put(brought, "house", OracWeb.ThisHouse.about().id))
          |> json_response(200)
        end)

      assert log =~ "POST /app/trust"
      for {_field, value} <- brought, do: refute(log =~ value)
    end
  end

  test "invariant: of what a person asks through Siri, it has only that something came",
       context do
    talk = a_new_name()
    start_chat({:voice, "app-" <> talk}, house: context.house)
    about = %{house: OracWeb.ThisHouse.about().id, talk: talk}

    ask = fn asked ->
      context.conn
      |> put_req_header("x-orac-app", "1.0")
      |> assign(:house, context.house)
      |> post("/app/ask", Map.merge(about, asked))
      |> response(200)
    end

    log =
      capture_log([level: :debug], fn ->
        answer = Task.async(fn -> ask.(%{words: "Is the Den on?"}) end)
        answers(asked(), "No, it is off.")
        assert Task.await(answer) =~ "it is off"
        for reply <- [:yes, :no], do: ask.(%{reply => "Turn the Den on?"})
      end)

    assert log =~ "POST /app/ask"
    for words <- ["the Den", "it is off", "is over", talk], do: refute(log =~ words)
  end

  defp a_new_name, do: 16 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower)

  # The remote of a room with an Apple TV that waits for a text.
  defp open_the_loft(%{conn: conn, house: house}) do
    TestHouse.set_up_the_loft(house, "idle")
    TestHouse.text_field_in_the_loft(house, :open)

    {:ok, page, _html} =
      conn |> put_connect_params(%{"last_room" => "home/the-loft"}) |> live("/")

    page
  end
end
