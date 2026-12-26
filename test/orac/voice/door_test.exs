defmodule Orac.Voice.DoorTest do
  # The Supervisor of Home Assistant OS is a setting of the whole app.
  use Orac.ChatCase, async: false

  import ExUnit.CaptureLog
  import Orac.TestInventory

  alias Orac.{Alarms, Files, SupervisorServer, TestPuck, Wyoming}
  alias Orac.Voice.{Connection, Door}
  alias ThousandIsland.Socket

  @den "home/the-den"

  describe "a connection of Home Assistant" do
    @describetag :tmp_dir

    # The test speaks as Home Assistant does, over a real connection.
    setup %{test: test, tmp_dir: folder} do
      house = start_house(test)
      files = start_supervised!({Files.Server, folder: folder, name: nil})
      areas = [{"the_den", "The Den"}]
      puck = thing("assist_satellite.den_puck", "Puck", "the_den")
      :ok = Files.Server.hear(files, {:inventory, inventory(areas, [puck])})
      alarms = TestPuck.start_alarms(folder, [TestPuck.device(%{device: "a-device", room: @den})])
      chat = start_chat({:voice, to_string(test)}, house: house, alarms: alarms)
      port = open_door(from: "localhost", house: house, files: files, alarms: alarms)
      %{chat: chat, port: port, alarms: alarms[:server]}
    end

    test "success: it hears what Orac is, in the words that Home Assistant needs", %{port: port} do
      say_to(port, {"describe", %{}})
      assert [{"info", %{"handle" => [orac]}}] = hears(1)

      assert %{"name" => "Orac", "installed" => true, "supports_home_control" => true} = orac
      assert orac["version"] == to_string(Application.spec(:orac, :vsn))

      # With no languages, Home Assistant takes each one.
      assert [%{"name" => "Orac", "installed" => true, "languages" => []}] = orac["models"]

      for part <- [orac | orac["models"]],
          do: assert(%{"attribution" => %{"name" => _, "url" => "https://" <> _}} = part)
    end

    test "success: it gets the answer of Claude, and Claude hears which room it is", %{
      chat: chat,
      port: port
    } do
      say_to(port, transcript(chat, "Louder", "assist_satellite.den_puck"))
      claude = asked()

      assert [%{content: [%{text: house}, %{text: "Louder"}]}] = claude.request.messages
      assert house =~ "\nThe person is in The Den.\n"

      answers(claude, "How much?")
      assert hears(1) == [{"handled", %{"text" => "How much?"}}]
    end

    test "success: a timer runs on the device that it names", %{chat: chat, port: port} do
      say_to(port, transcript(chat, "Set a timer for ten minutes", nil))
      calls(asked(), [timer_call("start", %{"minutes" => 10})])
      assert {"HassStartTimer", _fields, "a-device"} = takes_intent()
      words = "Timer set for ten minutes. You get a message when it ends."
      assert hears(1) == [{"handled", %{"text" => words}}]
    end

    @tag :capture_log
    test "success: before the next answer on its device, it gets the alarm that never rang", %{
      chat: chat,
      port: port,
      alarms: alarms
    } do
      say_to(port, transcript(chat, "Wake me at seven", nil))
      calls(asked(), [alarm_call("set", %{"time" => "07:00"})])
      assert [{"handled", _alarm_set}] = hears(1)
      TestPuck.sleep_until_nine(alarms)

      say_to(port, transcript(chat, "Louder", nil))
      answers(asked(), "How much?")

      never_rang =
        "The alarm for seven this morning did not ring, because Orac was not running then."

      assert hears(1) == [{"handled", %{"text" => never_rang <> " How much?"}}]
      assert Alarms.Server.book(alarms).rings == %{}
    end

    test "failure: it gets the words of the trouble, as something that did not work", %{
      chat: chat,
      port: port
    } do
      say_to(port, transcript(chat, "Louder", nil))
      ends(asked(), {:error, :no_internet})
      assert hears(1) == [{"not-handled", %{"text" => "Claude cannot be reached."}}]
    end

    test "success: with no words, the answer has none either, and it needs no Claude", %{
      chat: chat,
      port: port
    } do
      say_to(port, transcript(chat, "", nil))
      assert hears(1) == [{"handled", %{"text" => ""}}]
    end

    test "success: an event can come in pieces, and one that Orac does not know changes nothing",
         %{port: port} do
      bytes = IO.iodata_to_binary([Wyoming.write({"synthesize", %{}}), ping("one"), ping("two")])
      {first, second} = String.split_at(bytes, 60)
      socket = say_to(port, first)
      :ok = :gen_tcp.send(socket, second)
      assert hears(2) == [{"pong", %{"text" => "one"}}, {"pong", %{"text" => "two"}}]
    end

    test "failure: something else than an event ends the connection, and the log has no word of it",
         %{port: port} do
      log =
        capture_log(fn ->
          socket = say_to(port, "GET /casablanca HTTP/1.1\r\n\r\n")
          assert_receive {:tcp_closed, ^socket}
        end)

      assert log =~ "Something else than a voice assistant is at the port of Orac's voice"
      refute log =~ "casablanca"
    end

    # A person says the wake word again, or pushes the button of the puck.
    @tag :capture_log
    test "success: when it hangs up before the answer, nothing goes out any more", %{
      chat: chat,
      port: port
    } do
      socket = say_to(port, transcript(chat, "Watch TV", nil))
      %{pid: claude} = asked()
      gone = Process.monitor(claude)
      :ok = :gen_tcp.close(socket)
      assert_receive {:DOWN, ^gone, :process, ^claude, :killed}
      assert until(:ready).lines != []
      assert sent() == []
    end

    # Home Assistant opens the microphone again after that, with no wake word.
    test "success: only behind a question of the app, Home Assistant listens again", %{
      chat: chat,
      port: port
    } do
      socket = say_to(port, transcript(chat, "Louder", nil))
      answers(asked(), "How much?")
      assert hears(1) == [{"handled", %{"text" => "How much?"}}]

      # One connection can bring the next sentence too.
      :ok = :gen_tcp.send(socket, Wyoming.write(transcript(chat, "Turn it off", nil)))
      calls(asked(), [push(@den, @den <> "/off")])

      assert hears(1) == [
               {"handled", %{"text" => "Turn off The Den?", "continue_conversation" => true}}
             ]

      say_to(port, transcript(chat, "Yes", nil))
      assert hears(1) == [{"handled", %{"text" => "The Den off."}}]
    end
  end

  describe "who gets in" do
    test "success: only this computer reaches the port when Home Assistant is here too" do
      for name <- ["localhost", "127.0.0.1"] do
        door = start_supervised!({Door, from: name, port: 0}, id: name)
        assert {:ok, {{127, 0, 0, 1}, _port}} = ThousandIsland.listener_info(door)
      end
    end

    test "success: the computer of Home Assistant gets in, and so does what runs beside Orac" do
      assert Door.lets_in?({192, 168, 77, 5}, "192.168.77.5")
      assert Door.lets_in?({127, 0, 0, 1}, "192.168.77.5")
      assert Door.lets_in?({127, 0, 0, 1}, "localhost")
    end

    test "failure: nobody else does, also when nobody knows the name of that computer" do
      refute Door.lets_in?({10, 0, 0, 6}, "192.168.77.5")
      refute Door.lets_in?({172, 30, 33, 4}, "172.30.32.1")
      refute Door.lets_in?({10, 0, 0, 6}, "no-such-computer.invalid")
    end

    test "failure: a connection of somebody else ends, and the log says where it came from" do
      socket = struct(Socket, peername: {{10, 0, 0, 6}, 50_123})
      state = Connection.new(from: "192.168.77.5")

      log =
        capture_log(fn -> assert {:close, _} = Connection.handle_connection(socket, state) end)

      assert log =~ "it is at 192.168.77.5. So 10.0.0.6 got no answer"
    end
  end

  test "failure: when another program has the port, Orac runs without a voice, and says so" do
    {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    on_exit(fn -> :gen_tcp.close(socket) end)
    {:ok, taken} = :inet.port(socket)

    log =
      capture_log(fn ->
        assert start_supervised({Door, from: "localhost", port: taken}) == {:ok, :undefined}
      end)

    assert log =~ "Orac has no voice, because port #{taken} did not open: address already in use"
  end

  describe "inside Home Assistant OS" do
    test "success: Home Assistant hears where Orac's voice is, by the name of this computer" do
      SupervisorServer.use_for_test()
      port = open_door(from: "localhost")
      {:ok, name} = :inet.gethostname()
      uri = "tcp://#{name}:#{port}"

      assert_receive {:asked, "POST", "/discovery",
                      %{"service" => "wyoming", "config" => %{"uri" => ^uri}}}
    end

    test "failure: when it does not listen, the voice works all the same, and the log says so" do
      SupervisorServer.use_for_test(%{discovery: :refused})
      {port, log} = with_log(fn -> open_door(from: "localhost") end)
      assert log =~ "Home Assistant did not hear of Orac's voice: {403, \"Apps must list"

      say_to(port, {"ping", %{}})
      assert hears(1) == [{"pong", %{}}]
    end
  end

  test "success: anywhere else, Orac tells nobody" do
    refute capture_log(fn -> open_door(from: "localhost") end) =~ "did not hear of Orac's voice"
  end

  defp open_door(options) do
    door = start_supervised!({Door, [port: 0] ++ options})
    {:ok, {_address, port}} = ThousandIsland.listener_info(door)
    port
  end

  # Opens a connection, and says this. The test gets what comes back.
  defp say_to(port, {_type, _data} = event), do: say_to(port, Wyoming.write(event))

  defp say_to(port, bytes) do
    {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary])
    :ok = :gen_tcp.send(socket, bytes)
    socket
  end

  # Waits for so many events.
  defp hears(count, bytes \\ "") do
    assert_receive {:tcp, _socket, more}

    case Wyoming.read(bytes <> more) do
      {:ok, events, ""} when length(events) == count -> events
      _more_to_come -> hears(count, bytes <> more)
    end
  end

  defp ping(text), do: Wyoming.write({"ping", %{text: text}})

  # With a puck, or from a phone. Both are devices of Home Assistant.
  defp transcript({:voice, name}, text, satellite) do
    context = %{conversation_id: name, device_id: "a-device"}
    context = if satellite, do: Map.put(context, :satellite_id, satellite), else: context
    {"transcript", %{text: text, language: "en", context: context}}
  end
end
