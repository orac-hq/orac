defmodule OracWeb.FilesAtThePortTest do
  # Which Home Assistant the house has is a setting of the whole app.
  use OracWeb.ConnCase, async: false

  import Orac.HomeAssistantServer, only: [anna: 1]
  import Orac.TestFolder
  import Phoenix.LiveViewTest

  alias Orac.HomeAssistant.{Link, SignIn}
  alias Orac.{HomeAssistantServer, LoginServer, TestFiles}
  alias OracWeb.{Endpoint, TestHouse}

  @moduletag :tmp_dir
  @moduletag :capture_log

  @lamp "home/loft/lamp.device"
  @files %{@lamp => "type: light\nentity: light.loft\n"}
  @nobody "http://localhost:1"

  setup %{conn: conn, test: test, tmp_dir: tmp} do
    before = Application.fetch_env!(:orac, :home_assistant)
    Application.put_env(:orac, :home_assistant, {Link, []})
    on_exit(fn -> Application.put_env(:orac, :home_assistant, before) end)

    folder = Path.join(tmp, "config")
    write(folder, @files)
    session = %{"house" => TestHouse.start(test), "files" => TestFiles.start(folder)}
    %{conn: init_test_session(conn, session), folder: folder}
  end

  test "failure: where nobody can sign in, nobody gets the files of a real house", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/settings"}}} = live(conn, ~p"/files")
    {:ok, page, _html} = live(conn, ~p"/settings")
    refute has_element?(page, "#page-files")

    assert {:error, {:redirect, %{to: "/settings"}}} = live(conn, ~p"/sign-in/files")
    assert conn |> post(~p"/sign-in/files") |> redirected_to() == ~p"/sign-in/files"
  end

  describe "with a Home Assistant to sign in at, eg in Docker" do
    setup %{tmp_dir: tmp}, do: LoginServer.use_for_test(Path.join(tmp, "data"))

    # Orac has its own login. `people` are those of the house, when that login is the one of an administrator.
    defp orac_signs_in(lists) do
      begun = SignIn.begin("http://orac.local:4650")
      {:ok, "anna"} = SignIn.finish(begun, begun |> SignIn.page("a state") |> code())
      url = HomeAssistantServer.start([], :port, lists)
      start_supervised!({Link, owner: self(), url: url, plans: fn -> [] end})
      assert_receive {:home_assistant, :up}
    end

    defp code(page) do
      %URI{query: query} = page |> LoginServer.sign_in() |> URI.parse()
      query |> URI.decode_query() |> Map.fetch!("code")
    end

    # What the browser does with the form.
    defp begin(conn) do
      %{conn | host: "orac.local"}
      |> put_req_header("origin", "http://orac.local:4650")
      |> post(~p"/sign-in/files")
    end

    # Anna signs in at Home Assistant and comes back.
    defp sign_in(conn) do
      begun = begin(conn)
      back = begun |> redirected_to() |> LoginServer.sign_in() |> URI.parse()
      begun |> recycle() |> get("#{back.path}?#{back.query}")
    end

    test "success: an administrator signs in, and that browser changes the files", context do
      orac_signs_in(%{"people" => [anna("system-admin")]})
      assert {:error, {:redirect, %{to: "/sign-in/files"}}} = live(context.conn, ~p"/files")
      {:ok, key, _html} = live(context.conn, ~p"/sign-in/files")
      form = "form[action='/sign-in/files'][method=post]"
      assert has_element?(key, form, "Sign in with Home Assistant")

      back = sign_in(context.conn)
      assert redirected_to(back) == ~p"/files"
      {:ok, page, _html} = back |> recycle() |> live(~p"/files/home/loft/lamp.device")
      page |> element(".file-text") |> render_hook("type", %{path: @lamp, text: "type: light\n"})
      page |> element("#save") |> render_click()
      assert TestFiles.on_the_disk(context.folder) == %{@lamp => "type: light\n"}
    end

    test "invariant: Orac keeps its own login, and not the one of that person", %{conn: conn} do
      orac_signs_in(%{"people" => [anna("system-admin")]})
      [_own_one] = before = LoginServer.logins()
      token = SignIn.token()
      sign_in(conn)
      assert LoginServer.logins() == before
      assert SignIn.token() == token
    end

    test "success: another browser of the house has no way to the files", %{conn: conn} do
      orac_signs_in(%{"people" => [anna("system-admin")]})
      sign_in(conn)
      {:ok, settings, _html} = live(conn, ~p"/settings")
      refute has_element?(settings, "#page-files")
      refute has_element?(settings, "#sign-out")
    end

    test "success: a person signs out, and every open page of that browser hears of it", %{
      conn: conn
    } do
      orac_signs_in(%{"people" => [anna("system-admin")]})
      signed_in = sign_in(conn)
      :ok = signed_in |> get_session("live_socket_id") |> Endpoint.subscribe()
      {:ok, settings, _html} = signed_in |> recycle() |> live(~p"/settings")
      assert has_element?(settings, "#page-files")
      assert has_element?(settings, "form#sign-out[action='/sign-out'][method=post]", "Sign out")

      signed_out = signed_in |> recycle() |> post(~p"/sign-out")
      assert redirected_to(signed_out) == ~p"/settings"
      assert_received %Phoenix.Socket.Broadcast{event: "disconnect"}
      {:ok, settings, _html} = signed_out |> recycle() |> live(~p"/settings")
      refute has_element?(settings, "#page-files")
      refute has_element?(settings, "#sign-out")
      files = signed_out |> recycle() |> live(~p"/files")
      assert {:error, {:redirect, %{to: "/sign-in/files"}}} = files
    end

    # What the page of the sign-in says after a try, and whether that browser has the files then.
    defp says_after_the_sign_in(conn) do
      back = sign_in(conn)
      assert redirected_to(back) == ~p"/sign-in/files"
      {:ok, page, _html} = back |> recycle() |> live(~p"/sign-in/files")
      files = back |> recycle() |> live(~p"/files")
      assert {:error, {:redirect, %{to: "/sign-in/files"}}} = files

      page
      |> element("main [role=alert]")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.text()
    end

    test "failure: somebody who is not an administrator hears so", %{conn: conn} do
      orac_signs_in(%{"people" => [anna("system-users")]})
      assert says_after_the_sign_in(conn) == "You are not an administrator of Home Assistant."
    end

    test "failure: when the login of Orac is too weak, the page says so before anybody types", %{
      conn: conn
    } do
      orac_signs_in(%{})
      words = "Orac itself is not signed in as an administrator of Home Assistant."
      assert says_after_the_sign_in(conn) == words
    end

    test "failure: when Orac cannot reach Home Assistant, the page says so", %{conn: conn} do
      orac_signs_in(%{"people" => [anna("system-admin")]})
      Application.put_env(:orac, :sign_in, @nobody)
      tried = begin(conn)
      assert redirected_to(tried) == ~p"/sign-in/files"
      {:ok, page, _html} = tried |> recycle() |> live(~p"/sign-in/files")
      words = "Orac cannot reach Home Assistant at #{@nobody}."
      assert has_element?(page, "main [role=alert]", words)
    end

    test "failure: a person who comes back without a code can try again there", %{conn: conn} do
      orac_signs_in(%{})
      assert conn |> get(~p"/signed-in") |> redirected_to() == ~p"/sign-in/files"
    end

    test "success: that page leads back to the settings", %{conn: conn} do
      orac_signs_in(%{})
      {:ok, page, _html} = live(conn, ~p"/sign-in/files")
      page |> element("#to-settings", "Files") |> render_click()
      assert_redirect(page, ~p"/settings")
    end

    test "failure: while Orac has no login, that sign-in comes first", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/sign-in"}}} = live(conn, ~p"/files")
      assert {:error, {:redirect, %{to: "/sign-in"}}} = live(conn, ~p"/sign-in/files")
      assert conn |> begin() |> redirected_to() == ~p"/sign-in/files"
    end

    test "failure: when somebody takes the login of Orac away, the open page leads to that sign-in",
         %{conn: conn} do
      orac_signs_in(%{})
      {:ok, page, _html} = live(conn, ~p"/sign-in/files")
      LoginServer.take_away()
      assert SignIn.token() == {:error, :no_token}
      assert_redirect(page, ~p"/sign-in")
    end
  end
end
