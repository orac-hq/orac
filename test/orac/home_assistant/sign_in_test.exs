defmodule Orac.HomeAssistant.SignInTest do
  # The login server is a setting of the whole app.
  use Orac.HouseCase, async: false

  import ExUnit.CaptureLog
  import Orac.HomeAssistantServer, only: [anna: 1]

  alias Orac.HomeAssistant.{Link, SignIn}
  alias Orac.{HomeAssistantServer, LoginServer, TestFolder}

  @moduletag :tmp_dir

  @orac "http://orac.local:4650"

  setup %{tmp_dir: folder} = context, do: LoginServer.use_for_test(folder, context[:people])

  defp code(begun) do
    back = begun |> SignIn.page("a state") |> LoginServer.sign_in()
    assert @orac <> "/signed-in?" <> query = back
    assert %{"code" => code, "state" => "a state"} = URI.decode_query(query)
    code
  end

  # Who that was, as far as Home Assistant says it.
  defp sign_in do
    begun = SignIn.begin(@orac)
    {{:ok, person}, _log} = with_log(fn -> SignIn.finish(begun, code(begun)) end)
    person
  end

  test "success: after a sign-in, Orac has a token" do
    :ok = SignIn.subscribe()
    assert SignIn.needed?()
    assert SignIn.token() == {:error, :no_token}

    sign_in()

    assert_received {:sign_in, false}
    refute SignIn.needed?()
    assert SignIn.token() == {:ok, HomeAssistantServer.token()}
  end

  @tag people: [anna("system-admin")]
  test "success: Orac hears that an administrator has signed in for it" do
    assert sign_in() == %{id: "anna", administrator?: true}
  end

  @tag people: [anna("system-users")]
  test "failure: any other person is not an administrator" do
    assert sign_in() == %{id: "anna", administrator?: false}
  end

  test "failure: without a word on their right, a person has none" do
    assert sign_in() == %{id: "anna", administrator?: false}
  end

  test "failure: when Home Assistant does not say who that was, Orac has its login all the same" do
    LoginServer.refuse_web_sockets()
    begun = SignIn.begin(@orac)
    log = capture_log(fn -> assert SignIn.finish(begun, code(begun)) == {:ok, nil} end)
    assert log =~ "Nobody knows who has signed in for Orac"
    refute SignIn.needed?()
    assert [_login] = LoginServer.logins()
  end

  test "failure: on a disk that only reads, Home Assistant gets the login back", context do
    TestFolder.read_only(context.tmp_dir)
    begun = SignIn.begin(@orac)

    log =
      capture_log(fn -> assert SignIn.finish(begun, code(begun)) == {:error, :not_kept} end)

    assert log =~ "Orac cannot keep its login for Home Assistant. could not write to file"
    assert LoginServer.logins() == []
    assert SignIn.needed?()
  end

  test "success: the link finds Home Assistant as soon as somebody has signed in" do
    options = [name: :a_link, owner: self(), plans: fn -> [den()] end]
    options = [url: HomeAssistantServer.start([])] ++ options

    capture_log(fn ->
      start_supervised!({Link, [timing: [retry: 5]] ++ options})
      refute_receive {:home_assistant, :up}, 50
      sign_in()
      assert_receive {:home_assistant, :up}
    end)

    # Home Assistant logs each caller that does not sign in.
    refute_received :refused_a_token
  end

  describe "a person who only says who they are" do
    test "success: Orac hears their id, and gives the login back" do
      begun = SignIn.begin(@orac)
      assert SignIn.who(begun, code(begun)) == {:ok, "anna"}
      assert LoginServer.logins() == []
      assert SignIn.needed?()
    end

    test "failure: when Home Assistant does not say it, the login goes back all the same" do
      LoginServer.refuse_web_sockets()
      begun = SignIn.begin(@orac)
      assert {:error, _no_web_socket} = SignIn.who(begun, code(begun))
      assert LoginServer.logins() == []
    end

    test "failure: a code of another sign-in says nothing" do
      code = code(SignIn.begin(@orac))
      assert SignIn.who(SignIn.begin(@orac), code) == {:error, {:refused, "invalid_request"}}
    end
  end

  test "failure: when somebody takes the login away, Orac asks once, and then for a new sign-in" do
    sign_in()
    LoginServer.take_away()
    :ok = SignIn.subscribe()

    log = capture_log(fn -> assert SignIn.token() == {:error, :no_token} end)

    assert log =~ "invalid_grant"
    assert_received {:sign_in, true}
    assert SignIn.needed?()
    assert SignIn.token() == {:error, :no_token}
    assert_received :refused_a_login
    refute_received :refused_a_login
  end

  # A disk can lose a part of a file, and a person can change it.
  test "failure: a login that Orac cannot read counts as none, so somebody signs in again", %{
    tmp_dir: folder
  } do
    :ok = SignIn.subscribe()
    sign_in()
    assert_received {:sign_in, false}
    [name] = File.ls!(folder)
    file = Path.join(folder, name)
    whole = File.read!(file)

    for text <- ["", String.slice(whole, 0, 20), "[]", "{}"] do
      File.write!(file, text)
      log = capture_log(fn -> assert {text, SignIn.token()} == {text, {:error, :no_token}} end)
      assert log =~ "Orac cannot read its login for Home Assistant. The file is now #{file}.old."
      assert log =~ "Somebody has to sign in again"
      assert_received {:sign_in, true}
      assert SignIn.needed?()
      assert File.read!(file <> ".old") == text

      # The log says it once.
      again = capture_log(fn -> assert SignIn.token() == {:error, :no_token} end)
      refute again =~ "sign in again"
    end

    refute_received :refused_a_login
  end

  # Orac looks for its login every two seconds, and no page asks for a sign-in while it has one.
  describe "a login that is of no use, on a disk that only reads," do
    setup %{tmp_dir: folder} do
      sign_in()
      [name] = File.ls!(folder)
      %{login: Path.join(folder, name)}
    end

    test "failure: goes to Home Assistant only once, and then somebody has to sign in", context do
      LoginServer.take_away()
      assert counts_as_none(context) =~ "Orac cannot delete that login"
      assert_received :refused_a_login
      refute_received :refused_a_login
    end

    test "failure: comes into the log only once when Orac cannot read it", context do
      File.write!(context.login, "half of a log")
      assert counts_as_none(context) =~ "It stays where it is"
      refute_received :refused_a_login
    end

    # What the log says of it.
    defp counts_as_none(%{tmp_dir: folder, login: login}) do
      TestFolder.read_only(folder)
      :ok = SignIn.subscribe()
      log = capture_log(fn -> assert SignIn.token() == {:error, :no_token} end)
      assert_received {:sign_in, true}
      assert SignIn.needed?()
      assert File.exists?(login)

      again = capture_log(fn -> assert SignIn.token() == {:error, :no_token} end)
      refute again =~ "sign in again"

      # The next login counts.
      File.chmod!(folder, 0o700)
      sign_in()
      assert {SignIn.needed?(), SignIn.token()} == {false, {:ok, HomeAssistantServer.token()}}
      log
    end
  end

  test "failure: when Home Assistant is away, Orac keeps its login" do
    sign_in()
    there = Application.fetch_env!(:orac, :sign_in)
    Application.put_env(:orac, :sign_in, "http://localhost:1")
    assert {:error, _nobody_there} = SignIn.token()

    # Home Assistant answers so while it starts.
    Application.put_env(:orac, :sign_in, there <> "/not-there-yet")
    assert {:error, _no_such_page} = SignIn.token()

    Application.put_env(:orac, :sign_in, there)
    assert SignIn.token() == {:ok, HomeAssistantServer.token()}
  end

  test "success: a sign-in can work, also while Home Assistant starts" do
    assert SignIn.can_work() == :ok
  end

  test "failure: when nobody answers there, Orac says at which address" do
    Application.put_env(:orac, :sign_in, "http://localhost:1")
    assert {:error, {:no_answer, "http://localhost:1", _reason}} = SignIn.can_work()
  end

  test "failure: a code of another sign-in gives no login" do
    code = code(SignIn.begin(@orac))

    assert SignIn.finish(SignIn.begin(@orac), code) == {:error, {:refused, "invalid_request"}}
    assert SignIn.needed?()
  end

  # It counts each code that it refuses as an attack.
  test "failure: Orac brings Home Assistant one code for each sign-in, and none after two that it refused" do
    begun = SignIn.begin(@orac)
    assert SignIn.who(begun, "no-code") == {:error, {:refused, "invalid_request"}}
    assert SignIn.who(begun, "no-code") == {:error, :brought_already}

    assert SignIn.finish(SignIn.begin(@orac), "no-code") ==
             {:error, {:refused, "invalid_request"}}

    begun = SignIn.begin(@orac)
    assert SignIn.finish(begun, code(begun)) == {:error, :too_many_codes}
    assert SignIn.can_work() == {:error, :too_many_codes}

    assert_received :refused_a_login
    assert_received :refused_a_login
    refute_received :refused_a_login
  end

  # Then it begins to count anew for the address of Orac.
  test "success: after a code that Home Assistant refused, Orac signs in there with its own login" do
    sign_in()
    assert_received {:session, _whose_login_it_is}
    refute_received {:session, _another_one}

    assert {:error, {:refused, _why}} = SignIn.who(SignIn.begin(@orac), "no-code")
    assert_received {:session, _with_the_login_of_orac}
  end

  test "invariant: only the user of Orac can read its login", %{tmp_dir: folder} do
    sign_in()
    assert [file] = File.ls!(folder)
    assert %{mode: mode} = folder |> Path.join(file) |> File.stat!()
    assert Bitwise.band(mode, 0o777) == 0o600
  end

  test "success: where Orac has a token already, nobody has to sign in" do
    Application.delete_env(:orac, :sign_in)
    refute SignIn.needed?()
  end

  describe "the address of the login page" do
    # What the settings say, where the browser opened Orac, and where the browser finds Home Assistant.
    for {home_assistant, orac, page} <- [
          {"http://homeassistant.local:8123", "http://orac.local:4650",
           "http://homeassistant.local:8123"},
          {"https://house.example.org", "http://10.0.0.5:4650", "https://house.example.org"},
          {"http://house.example.org/under", "http://10.0.0.5:4650",
           "http://house.example.org/under"},
          {"http://localhost:8123", "http://10.0.0.5:4650", "http://10.0.0.5:8123"},
          {"http://127.0.0.1:8123", "https://orac.example.org", "http://orac.example.org:8123"},
          {"http://[::1]:8123", "http://[fd00::5]:4650", "http://[fd00::5]:8123"},
          {"http://localhost:8123", "http://localhost:4650", "http://localhost:8123"}
        ] do
      test "success: from #{orac}, #{home_assistant} is #{page}" do
        Application.put_env(:orac, :sign_in, unquote(home_assistant))
        found = unquote(orac) |> SignIn.begin() |> SignIn.page("a state")
        assert String.starts_with?(found, unquote(page) <> "/auth/authorize?")
      end
    end
  end
end
