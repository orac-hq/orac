defmodule OracWeb.PhonesAtThePortTest do
  @moduledoc "The trusted phones of a real house at Orac's own port, eg in Docker. A sign-in counts for 30 days there."

  # Which Home Assistant the house has is a setting of the whole app, and so is whether the port is open.
  use OracWeb.ConnCase, async: false

  import Orac.HomeAssistantServer, only: [anna: 1]
  import OracWeb.TestPageClock
  import OracWeb.TestSidebar, only: [says_to_be_anna: 1]
  import OracWeb.TestSignIn, only: [orac_signs_in: 1, sign_in: 2]
  import Phoenix.LiveViewTest

  alias Orac.HomeAssistant.Link
  alias Orac.LoginServer
  alias OracWeb.{Endpoint, Person, TestHouse, TestPhones}

  @moduletag :tmp_dir
  @moduletag :capture_log

  @name "Anna's iPhone"
  @ten_minutes 10 * 60

  setup %{conn: conn, test: test, tmp_dir: tmp} do
    before = Application.fetch_env!(:orac, :home_assistant)
    Application.put_env(:orac, :home_assistant, {Link, []})
    on_exit(fn -> Application.put_env(:orac, :home_assistant, before) end)

    {house, phones} = {TestHouse.start(test), TestPhones.start(test, tmp)}
    conn = init_test_session(conn, %{"house" => house, "phones" => phones})
    %{conn: conn, house: house, phones: phones}
  end

  test "failure: where nobody can sign in, nobody gets the phones of a real house", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/settings"}}} = live(conn, ~p"/phones")
    assert conn |> post(~p"/sign-in/phones") |> redirected_to() == ~p"/phones"
  end

  describe "with a Home Assistant to sign in at" do
    # Orac has its own login there, and Anna is an administrator.
    setup %{tmp_dir: tmp} do
      LoginServer.use_for_test(Path.join(tmp, "data"))
      orac_signs_in(%{"people" => [anna("system-admin")]})
      :ok
    end

    # Anna, whose sign-in this browser has kept for so many seconds.
    defp signed_in(conn, seconds) do
      kept = Person.keep(%{id: "anna", administrator?: true}, System.os_time(:second) - seconds)
      init_test_session(conn, %{"person" => kept})
    end

    defp open(conn) do
      {:ok, page, _html} = live(conn, ~p"/phones")
      page
    end

    @sign_in "form#sign-in-first[action='/sign-in/phones'][method=post] button"

    test "failure: somebody who has not signed in is led to the sign-in", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/sign-in/phones"}}} = live(conn, ~p"/phones")
      {:ok, page, _html} = live(conn, ~p"/sign-in/phones")
      assert has_element?(page, ".name-key", "Trusted phones")
      assert has_element?(page, "form#sign-in[action='/sign-in/phones'][method=post] button")
    end

    test "failure: somebody who only says to be an administrator is led there too", %{conn: conn} do
      phones = conn |> says_to_be_anna() |> live(~p"/phones")
      assert {:error, {:redirect, %{to: "/sign-in/phones"}}} = phones
    end

    test "failure: when somebody who has not signed in brings nothing back, the page says so",
         %{conn: conn} do
      state = Phoenix.Token.encrypt(Endpoint, "sign in", {:phones, "what Orac needs for it"})
      back = get(conn, ~p"/signed-in", %{"state" => state})
      led_away = back |> recycle() |> get(redirected_to(back))
      assert redirected_to(led_away) == ~p"/sign-in/phones"
      {:ok, page, _html} = led_away |> recycle() |> live(~p"/sign-in/phones")
      assert has_element?(page, "main [role=alert]", "That did not work. Try again.")
    end

    test "success: after a new sign-in, an administrator can trust a phone", context do
      page = context.conn |> signed_in(0) |> open()
      refute has_element?(page, @sign_in)
      page |> form("#new-phone", name: @name) |> render_submit()
      assert has_element?(page, "[role=dialog]", @name)
    end

    # Somebody else at home can hold the tablet by now.
    test "failure: with an older one, the page asks for a new sign-in and gives no code",
         context do
      id = TestPhones.trusted(context.phones, "Ben's iPhone")
      page = context.conn |> signed_in(@ten_minutes) |> open()
      assert has_element?(page, @sign_in, "Trust a phone")
      refute has_element?(page, "#new-phone")

      render_hook(page, "trust", %{"name" => @name})
      refute has_element?(page, "[role=dialog]")
      # This takes a right away, and gives none.
      assert has_element?(page, "[id='remove-#{id}']", "Remove")
    end

    test "failure: a page that stays open asks for it too, when the sign-in gets old", context do
      page = context.conn |> signed_in(60) |> with_a_clock() |> open()
      pass(page, :timer.minutes(8))
      assert has_element?(page, "#new-phone")
      pass(page, :timer.minutes(1))
      assert has_element?(page, @sign_in)
      refute has_element?(page, "#new-phone")
    end

    test "success: after that sign-in, the person is back and can trust a phone", %{conn: conn} do
      back = sign_in(conn, ~p"/sign-in/phones")
      assert redirected_to(back) == ~p"/phones"
      page = back |> recycle() |> open()
      page |> form("#new-phone", name: @name) |> render_submit()
      assert has_element?(page, "[role=dialog]", @name)
    end

    test "failure: when that sign-in needs too long, the page says so", %{conn: conn} do
      an_hour_ago = System.os_time(:second) - 60 * 60
      begun = {:phones, "what Orac needs for the end of it"}
      state = Phoenix.Token.encrypt(Endpoint, "sign in", begun, signed_at: an_hour_ago)
      kept = Person.keep(%{id: "anna", administrator?: true}, an_hour_ago)

      back =
        conn
        |> init_test_session(%{"person" => kept})
        |> get(~p"/signed-in", %{"code" => "a-code", "state" => state})

      assert redirected_to(back) == ~p"/phones"
      page = back |> recycle() |> open()
      assert has_element?(page, "main [role=alert]", "That did not work. Try again.")
      assert has_element?(page, @sign_in)
    end

    # The row of the settings that leads there.
    defp row?(conn) do
      {:ok, page, _html} = live(conn, ~p"/settings")
      has_element?(page, "#page-phones", "Trusted phones")
    end

    defp open_the_port do
      Phoenix.Config.put(Endpoint, :server, true)
      on_exit(fn -> Phoenix.Config.put(Endpoint, :server, false) end)
    end

    test "success: the settings lead an administrator there when a phone is on the list",
         context do
      open_the_port()
      refute context.conn |> signed_in(0) |> row?()
      TestPhones.trusted(context.phones, @name)
      assert context.conn |> signed_in(0) |> row?()

      {:ok, settings, _html} = context.conn |> signed_in(0) |> live(~p"/settings")
      settings |> element("#page-phones") |> render_click()
      assert_redirect(settings, ~p"/phones")
    end

    test "success: settings that are open show the way there as soon as a phone comes", context do
      open_the_port()
      {:ok, settings, _html} = context.conn |> signed_in(0) |> live(~p"/settings")
      refute has_element?(settings, "#page-phones")
      TestPhones.trusted(context.phones, @name)
      assert has_element?(settings, "#page-phones", "Trusted phones")
    end

    # Its picture needs a trusted phone, and here is the way to the first one.
    test "success: they do so too when the house has a camera", context do
      open_the_port()
      TestHouse.with_a_camera(context.house)
      assert context.conn |> signed_in(0) |> row?()
    end

    # In the native app, a page stays open for days.
    test "success: a page that was open before the camera came shows the way in its settings",
         context do
      open_the_port()
      {:ok, page, _html} = context.conn |> signed_in(0) |> live(~p"/rooms")
      TestHouse.with_a_camera(context.house)
      render_patch(page, ~p"/settings")
      assert has_element?(page, "#page-phones", "Trusted phones")
    end

    test "failure: the settings say nothing of the phones to anybody else", context do
      open_the_port()
      TestHouse.with_a_camera(context.house)
      TestPhones.trusted(context.phones, @name)
      refute row?(context.conn)
    end

    test "success: the row is not there while no phone can reach Orac", context do
      TestHouse.with_a_camera(context.house)
      TestPhones.trusted(context.phones, @name)
      refute context.conn |> signed_in(0) |> row?()
    end
  end
end
