defmodule OracWeb.SignInLiveTest do
  # The login server is a setting of the whole app.
  use OracWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest

  alias Orac.{HomeAssistant.SignIn, LoginServer}
  alias OracWeb.{TestHouse, TestSignIn}

  @moduletag :tmp_dir

  setup %{conn: conn, test: test, tmp_dir: folder} do
    LoginServer.use_for_test(folder)

    %{conn: init_test_session(conn, %{"house" => TestHouse.start(test)})}
  end

  # A tablet can wait with this page over an update (`OracWeb.OldPage`).
  test "success: an old page with the key loads itself again", %{conn: conn} do
    files = ["http://localhost/assets/js/app-before.js"]
    conn = put_connect_params(conn, %{"_track_static" => files})
    assert {:error, {:redirect, %{to: "http://localhost/sign-in"}}} = live(conn, ~p"/sign-in")
  end

  defp begin(conn), do: TestSignIn.begin(conn, ~p"/sign-in")

  # The page of Home Assistant can open in another browser, and that one has no cookie of Orac.
  defp come_back(begun) do
    back = begun |> redirected_to() |> LoginServer.sign_in() |> URI.parse()
    get(%{build_conn() | host: back.host}, "#{back.path}?#{back.query}")
  end

  test "success: a person signs in, and an open page goes on to the rooms", %{conn: conn} do
    {:ok, page, _html} = live(conn, ~p"/sign-in")

    assert has_element?(
             page,
             "form[action='/sign-in'][method=post]",
             "Sign in with Home Assistant"
           )

    capture_log(fn -> assert conn |> begin() |> come_back() |> redirected_to() == ~p"/" end)

    assert_redirect(page, ~p"/")
    refute SignIn.needed?()
    assert {:ok, _page, _html} = live(conn, ~p"/")
  end

  for path <- ["/", "/rooms", "/devices", "/chat", "/devices/home/the-den/box"] do
    test "success: before that, #{path} leads to the key", %{conn: conn} do
      assert conn |> get(unquote(path)) |> redirected_to() == ~p"/sign-in"
    end
  end

  test "success: the button A pushes the key, and the key says so", %{conn: conn} do
    {:ok, page, _html} = live(conn, ~p"/sign-in")
    assert has_element?(page, "#sign-in .button-name", "A")
    refute has_element?(page, "form[phx-trigger-action]")

    page |> element("#screen[phx-key=A]") |> render_keydown(%{"key" => "a"})
    assert has_element?(page, "form[phx-trigger-action]")
  end

  test "success: when somebody takes the login away, an open page leads to the key", %{conn: conn} do
    capture_log(fn ->
      conn |> begin() |> come_back()
      {:ok, page, _html} = live(conn, ~p"/")
      LoginServer.take_away()
      SignIn.token()
      assert_redirect(page, ~p"/sign-in")
    end)
  end

  test "failure: when Orac cannot reach Home Assistant, it says so before anybody types a password",
       %{conn: conn} do
    Application.put_env(:orac, :sign_in, "http://localhost:1")

    capture_log(fn ->
      tried = begin(conn)
      assert redirected_to(tried) == ~p"/sign-in"
      {:ok, page, _html} = tried |> recycle() |> live(~p"/sign-in")

      assert has_element?(
               page,
               "main [role=alert]",
               "Orac cannot reach Home Assistant at http://localhost:1."
             )
    end)

    {:ok, page, _html} = live(conn, ~p"/sign-in")
    refute has_element?(page, "main [role=alert]")
  end

  test "failure: a page that loses Orac says so", %{conn: conn} do
    {:ok, page, _html} = live(conn, ~p"/sign-in")
    assert has_element?(page, "#lost", "Reconnecting…")
  end

  test "failure: nobody changes the login that Orac has", %{conn: conn} do
    capture_log(fn -> conn |> begin() |> come_back() end)

    assert conn |> begin() |> redirected_to() == ~p"/"
    assert conn |> get(~p"/sign-in") |> redirected_to() == ~p"/"
  end

  test "failure: a person who comes back after somebody else has signed in changes nothing", %{
    conn: conn
  } do
    late = begin(conn)
    capture_log(fn -> conn |> begin() |> come_back() end)
    [_the_first_one] = before = LoginServer.logins()

    assert late |> come_back() |> redirected_to() == ~p"/"
    assert LoginServer.logins() == before
  end

  test "failure: after too many codes that Home Assistant refused, a person has to wait", %{
    conn: conn
  } do
    capture_log(fn ->
      at_home_assistant = begin(conn)
      for _twice <- 1..2, do: SignIn.finish(SignIn.begin("http://orac.local:4650"), "no-code")

      # The second one reads it before they type a password.
      for answer <- [come_back(at_home_assistant), begin(conn)] do
        assert redirected_to(answer) == ~p"/sign-in"
        {:ok, page, _html} = answer |> recycle() |> live(~p"/sign-in")

        assert has_element?(
                 page,
                 "main [role=alert]",
                 "Too many tries. Try again in 10 minutes."
               )
      end
    end)

    assert SignIn.needed?()
  end

  for {what, params} <- [
        {"without a code", %{}},
        {"with a state that Orac did not make", %{"code" => "a-code", "state" => "made-up"}}
      ] do
    test "failure: a person who comes back #{what} can try again", %{conn: conn} do
      log =
        capture_log(fn ->
          back = get(conn, ~p"/signed-in", unquote(Macro.escape(params)))
          assert redirected_to(back) == ~p"/sign-in"
          {:ok, page, _html} = back |> recycle() |> live(~p"/sign-in")
          assert has_element?(page, "main [role=alert]", "That did not work. Try again.")
        end)

      assert log =~ "Nobody has signed in"
      assert SignIn.needed?()
    end
  end
end
