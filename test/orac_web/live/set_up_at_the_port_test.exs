defmodule OracWeb.SetUpAtThePortTest do
  @moduledoc "The first day of a person who runs Orac on its own port, eg in Docker. Orac does not know yet who they are."

  # Which Home Assistant the house has is a setting of the whole app.
  use OracWeb.ConnCase, async: false

  import Orac.HomeAssistantServer, only: [anna: 1]
  import Orac.TestInventory
  import OracWeb.TestSignIn, only: [orac_signs_in: 1, sign_in: 2]
  import Phoenix.LiveViewTest

  alias Orac.HomeAssistant.Link
  alias Orac.{LoginServer, TestFiles}
  alias OracWeb.{Endpoint, Person, TestHouse}

  @moduletag :tmp_dir
  @moduletag :capture_log

  @areas [{"den", "Den"}]
  @lamp thing("light.lamp", "Lamp", nil)
  @gate thing("switch.gate", "Gate", "den")

  setup %{conn: conn, test: test, tmp_dir: tmp} = context do
    before = Application.fetch_env!(:orac, :home_assistant)
    Application.put_env(:orac, :home_assistant, {Link, []})
    on_exit(fn -> Application.put_env(:orac, :home_assistant, before) end)

    files = TestHouse.start_new(test, tmp, @areas, context[:things] || [@lamp])
    session = %{"house" => test, "files" => files}
    %{conn: init_test_session(conn, session), folder: Path.join(tmp, "config")}
  end

  test "failure: where nobody can sign in, the first page has no key", %{conn: conn} do
    {:ok, page, _html} = live(conn, ~p"/rooms")
    assert has_element?(page, "#first-day h1", "Lamp is not set up yet.")
    refute has_element?(page, "#set-them-up")
  end

  @tag things: [@lamp, @gate]
  test "failure: a push on a switch that nobody has named says who can name it", %{conn: conn} do
    {:ok, page, _html} = live(conn, ~p"/devices/home/den")
    page |> element(tile("home/den/gate")) |> render_click()
    assert_push_event(page, "card", %{id: "not-yours"})
    assert has_element?(page, "#not-yours", "An administrator first says what it is.")
    refute has_element?(page, "[role=dialog]")
  end

  @tag things: [@lamp, @gate]
  test "failure: somebody whom Orac does not know gets no question, and no row about one", %{
    conn: conn
  } do
    assert {:error, {:live_redirect, %{to: "/rooms"}}} = live(conn, ~p"/set-up")
    {:ok, page, _html} = live(conn, ~p"/rooms")
    assert has_element?(page, room_key("home/den"))
    refute has_element?(page, ".not-yet")
  end

  # The browser has kept who signed in there. Meanwhile somebody took the right away.
  for {what, question, answer} <- [
        {"a room", "Where is Lamp?", "Den"},
        {"what it is", "What is Gate?", "A lamp"}
      ] do
    @tag things: [if(question == "Where is Lamp?", do: @lamp, else: @gate)]
    test "failure: without the right of now, nobody answers #{what}", %{
      conn: conn,
      folder: folder
    } do
      ask = fn "config/auth/list", %{} -> {:ok, [anna("system-users")]} end
      person = Person.keep(%{id: "anna", administrator?: true})
      conn = init_test_session(conn, %{"person" => person, "ask" => ask})
      before = TestFiles.on_the_disk(folder)

      {:ok, page, _html} = live(conn, ~p"/set-up")
      assert has_element?(page, "[role=dialog]", unquote(question))
      page |> element("[role=dialog] button", unquote(answer)) |> render_click()
      render_async(page)
      words = "You are no longer an administrator of Home Assistant."
      assert has_element?(page, "[role=dialog] [role=alert]", words)
      assert TestFiles.on_the_disk(folder) == before
    end
  end

  describe "with a Home Assistant to sign in at" do
    setup %{tmp_dir: tmp} = context,
      do: LoginServer.use_for_test(Path.join(tmp, "data"), context[:people])

    test "success: the key leads to the sign-in, and from there to the first question", %{
      conn: conn
    } do
      orac_signs_in(%{"people" => [anna("system-admin")]})
      {:ok, page, _html} = live(conn, ~p"/rooms")
      form = "form#sign-in-first[action='/sign-in/set-up'][method=post]"
      assert has_element?(page, form <> " #set-them-up", "Set it up")

      back = sign_in(conn, ~p"/sign-in/set-up")
      assert redirected_to(back) == ~p"/set-up"
      {:ok, page, _html} = back |> recycle() |> live(~p"/set-up")
      assert has_element?(page, "[role=dialog]", "Where is Lamp?")
    end

    test "success: the button A pushes that key", %{conn: conn} do
      orac_signs_in(%{})
      {:ok, page, _html} = live(conn, ~p"/rooms")
      refute has_element?(page, "form[phx-trigger-action]")
      render_hook(page, "button_down", %{"code" => "KeyA"})
      assert has_element?(page, "form#sign-in-first[phx-trigger-action]")
    end

    test "failure: somebody who is not an administrator reads so on the first page", %{conn: conn} do
      orac_signs_in(%{"people" => [anna("system-users")]})
      back = sign_in(conn, ~p"/sign-in/set-up")
      assert redirected_to(back) == ~p"/rooms"
      {:ok, page, _html} = back |> recycle() |> live(~p"/rooms")
      words = "You are not an administrator of Home Assistant."
      assert has_element?(page, "#first-day [role=alert]", words)
      assert has_element?(page, "#set-them-up")
    end

    test "failure: a person who needs too long can try again on the first page", %{conn: conn} do
      orac_signs_in(%{})
      an_hour_ago = System.os_time(:second) - 60 * 60
      begun = {:set_up, "what Orac needs for the end of it"}
      state = Phoenix.Token.encrypt(Endpoint, "sign in", begun, signed_at: an_hour_ago)

      back = get(conn, ~p"/signed-in", %{"code" => "a-code", "state" => state})
      assert redirected_to(back) == ~p"/rooms"
      {:ok, page, _html} = back |> recycle() |> live(~p"/rooms")
      assert has_element?(page, "#first-day [role=alert]", "That did not work. Try again.")
      assert has_element?(page, "form#sign-in-first #set-them-up")
    end

    @tag people: [anna("system-admin")]
    test "success: an administrator who gives Orac its login can set up the devices at once", %{
      conn: conn
    } do
      back = sign_in(conn, ~p"/sign-in")
      assert redirected_to(back) == ~p"/"
      {:ok, page, _html} = back |> recycle() |> live(~p"/rooms")
      page |> element("button#set-them-up[type=button]") |> render_click()
      assert has_element?(page, "[role=dialog]", "Where is Lamp?")
    end

    @tag people: [anna("system-users")]
    test "failure: anybody else who does it still has to sign in for that", %{conn: conn} do
      back = sign_in(conn, ~p"/sign-in")
      {:ok, page, _html} = back |> recycle() |> live(~p"/rooms")
      assert has_element?(page, "form#sign-in-first")
      refute back |> recycle() |> live(~p"/settings") |> elem(1) |> has_element?("#sign-out")
    end

    test "failure: while Orac has no login, that one comes first", %{conn: conn} do
      assert conn |> post(~p"/sign-in/set-up") |> redirected_to() == ~p"/rooms"
      assert {:error, {:redirect, %{to: "/sign-in"}}} = live(conn, ~p"/rooms")
    end
  end
end
