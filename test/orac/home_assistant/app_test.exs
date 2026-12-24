defmodule Orac.HomeAssistant.AppTest do
  # The Supervisor's address and its token are settings of the whole app.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Orac.SupervisorServer, only: [use_for_test: 0, use_for_test: 1, use_for_test: 2]

  alias Orac.HomeAssistant.App

  test "success: Orac hears the path of its pages, and that its port is closed" do
    use_for_test()

    assert App.here?()

    assert App.about() ==
             {:ok, %{path: "/api/hassio_ingress/a-token", sidebar_port: 8099, port: nil}}
  end

  test "success: Orac hears the number of its open port, also when a person chose another one" do
    use_for_test(%{network: %{"4650/tcp" => 80}})
    assert {:ok, %{port: 80}} = App.about()
  end

  test "success: the port opens, and then Orac starts again" do
    number = use_for_test()
    capture_log(fn -> assert App.open_port(true) == :ok end)

    assert_receive {:asked, "POST", "/addons/self/options",
                    %{"network" => %{"4650/tcp" => ^number}}}

    assert_receive {:asked, "POST", "/addons/self/restart", _nothing}
  end

  test "success: the port closes, and then Orac starts again" do
    use_for_test()
    capture_log(fn -> assert App.open_port(false) == :ok end)

    assert_receive {:asked, "POST", "/addons/self/options", %{"network" => %{"4650/tcp" => nil}}}
    assert_receive {:asked, "POST", "/addons/self/restart", _nothing}
  end

  describe "when another program has the first number" do
    setup do
      {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
      on_exit(fn -> :gen_tcp.close(socket) end)
      {:ok, taken} = :inet.port(socket)
      %{taken: taken}
    end

    test "success: the port gets the next number", %{taken: taken} do
      # Nobody can open port 0, so nobody answers there.
      use_for_test(%{numbers: [taken, 0]})
      capture_log(fn -> assert App.open_port(true) == :ok end)

      assert_receive {:asked, "POST", "/addons/self/options", %{"network" => %{"4650/tcp" => 0}}}
    end

    test "failure: with no other number, nothing changes", %{taken: taken} do
      use_for_test(%{numbers: [taken]})

      assert App.open_port(true) == {:error, :no_free_number}
      refute_received {:asked, "POST", _path, _body}
    end
  end

  test "success: through a file, Orac asks and changes the same" do
    use_for_test(%{on: :file, network: %{"4650/tcp" => 4650}})
    assert {:ok, %{port: 4650}} = App.about()
    capture_log(fn -> assert App.open_port(false) == :ok end)
    assert_receive {:asked, "POST", "/addons/self/options", %{"network" => %{"4650/tcp" => nil}}}
  end

  test "failure: when the Supervisor refuses the change, Orac does not start again" do
    use_for_test(%{refuses: "Port 4650 is in use"})

    assert App.open_port(true) == {:error, {400, "Port 4650 is in use"}}
    assert_receive {:asked, "POST", "/addons/self/options", _ports}
    refute_received {:asked, "POST", "/addons/self/restart", _nothing}
  end

  test "failure: with a token that the Supervisor does not know, Orac hears a refusal" do
    use_for_test(%{}, "another-token")
    assert App.about() == {:error, {401, "Unauthorized"}}
  end

  test "failure: outside Home Assistant OS there is no token, and Orac is no app there" do
    refute App.here?()
    assert App.token() == {:error, :no_token}
  end

  test "success: Home Assistant hears where the voice of Orac is" do
    use_for_test()
    {:ok, name} = :inet.gethostname()
    uri = "tcp://#{name}:4711"

    assert App.announce_voice(4711) == :ok

    assert_receive {:asked, "POST", "/discovery",
                    %{"service" => "wyoming", "config" => %{"uri" => ^uri}}}
  end

  test "failure: Orac hears it when Home Assistant wants no word of its voice" do
    use_for_test(%{discovery: :refused})
    assert App.announce_voice(4711) == {:error, {403, "Apps must list services they provide"}}
  end

  describe "the first start" do
    @describetag :tmp_dir

    test "success: Orac puts itself into the sidebar once, so a person can take it out", %{
      tmp_dir: folder
    } do
      use_for_test()
      folder = Path.join(folder, "not there yet")

      assert App.move_in(folder) == :ok

      assert_received {:asked, "POST", "/addons/self/options",
                       %{"ingress_panel" => true, "watchdog" => true}}

      assert App.move_in(folder) == :ok
      refute_received {:asked, _method, _path, _body}
    end

    test "failure: when the Supervisor refuses, Orac starts all the same, and tries at the next start",
         %{
           tmp_dir: folder
         } do
      use_for_test(%{refuses: "Not now"})

      for _start <- 1..2 do
        assert capture_log(fn -> assert App.move_in(folder) == :ok end) =~
                 "not in the sidebar yet"

        assert_received {:asked, "POST", "/addons/self/options", _options}
      end
    end
  end
end
