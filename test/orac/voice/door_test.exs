defmodule Orac.Voice.DoorTest do
  # The Supervisor of Home Assistant OS is a setting of the whole app.
  use Orac.ChatCase, async: false

  import ExUnit.CaptureLog
  import Orac.TestInventory
  import Orac.TestSound

  alias Orac.{Alarms, Files, SupervisorServer, TestPuck, Wyoming}
  alias Orac.Voice.{Connection, Door, SpeechToText}
  alias ThousandIsland.Socket

  @den "home/the-den"

  describe "a connection of Home Assistant" do
    @describetag :tmp_dir

    # The test speaks as Home Assistant does, over a real connection.
    setup %{test: test, tmp_dir: folder} = context do
      house = start_house(test)
      files = start_supervised!({Files.Server, folder: folder, name: nil})
      areas = [{"the_den", "The Den"}]
      puck = thing("assist_satellite.den_puck", "Puck", "the_den")
      :ok = Files.Server.hear(files, {:inventory, inventory(areas, [puck])})
      alarms = TestPuck.start_alarms(folder, [TestPuck.device(%{device: "a-device", room: @den})])
      chat = start_chat({:voice, to_string(test)}, house: house, alarms: alarms)

      speech_to_text = start_speech_to_text(context)

      ears = [
        speech_to_text: speech_to_text,
        words: find_words(self()),
        measures?: Map.get(context, :measures?, false)
      ]

      port = open_door([from: "localhost", house: house, files: files, alarms: alarms] ++ ears)
      %{chat: chat, port: port, alarms: alarms[:server], speech_to_text: speech_to_text}
    end

    test "success: it hears what Orac is, in the words that Home Assistant needs", %{port: port} do
      say_to(port, {"describe", %{}})
      assert [{"info", %{"handle" => [orac], "asr" => [ear]}}] = hears(1)

      assert %{"name" => "Orac", "installed" => true, "supports_home_control" => true} = orac
      assert orac["version"] == to_string(Application.spec(:orac, :vsn))

      # With no languages, Home Assistant takes each one.
      assert [%{"name" => "Orac", "installed" => true, "languages" => []}] = orac["models"]

      # Orac hears by itself when a command is over, and only the languages of the one who finds the words.
      assert %{"name" => "Orac", "installed" => true, "requires_external_vad" => false} = ear
      assert [%{"name" => "Orac", "installed" => true, "languages" => ["en"]}] = ear["models"]

      # Home Assistant makes nothing louder before Orac hears it, and takes no noise away.
      assert %{"prefers_auto_gain_enabled" => false, "prefers_noise_reduction_enabled" => false} =
               ear

      for part <- [orac, ear] ++ orac["models"] ++ ear["models"],
          do: assert(%{"attribution" => %{"name" => _, "url" => "https://" <> _}} = part)
    end

    @tag finds_words: false
    test "success: in a home where nobody finds words, Orac does not say that it hears", %{
      port: port
    } do
      say_to(port, {"describe", %{}})
      assert [{"info", info}] = hears(1)
      assert Map.keys(info) == ["handle"]
    end

    test "success: it gets the words of a command as soon as the command is over", %{port: port} do
      socket = say_to(port, {"transcribe", %{"language" => "en"}})
      said = quiet(0.5) <> speech(1)
      send_sound(socket, said <> quiet(1))
      assert_receive {:find_words, finder, "stt.a_name", "en", sound}
      assert String.starts_with?(sound, said)
      send(finder, {:words, {:ok, "Louder."}})
      assert hears(1) == [{"transcript", %{"text" => "Louder."}}]

      # What comes after the end counts no more.
      send_sound(socket, speech(3))
      :ok = :gen_tcp.send(socket, ping("still there"))
      assert hears(1) == [{"pong", %{"text" => "still there"}}]
      refute_received {:find_words, _finder, _speech_to_text, _language, _sound}
    end

    # An early request holds up the next one when the speech-to-text is slow. So Orac first has to see how long one takes.
    test "success: after the words of one command came quickly, Orac asks early for those of the next",
         %{
           port: port
         } do
      said = quiet(0.5) <> speech(1) <> quiet(0.5)
      first = say_to(port, {"transcribe", %{"language" => "en"}})
      send_sound(first, said)
      :ok = :gen_tcp.send(first, ping("still there"))
      assert hears(1) == [{"pong", %{"text" => "still there"}}]
      refute_received {:find_words, _finder, _speech_to_text, _language, _sound}

      send_sound(first, quiet(0.5))
      assert_receive {:find_words, finder, _speech_to_text, _language, _sound}
      send(finder, {:words, {:ok, "Louder."}})
      assert hears(1) == [{"transcript", %{"text" => "Louder."}}]

      second = say_to(port, {"transcribe", %{"language" => "en"}})
      send_sound(second, said)
      assert_receive {:find_words, _finder, _speech_to_text, _language, _sound}
    end

    test "success: when a command is over, nobody looks for its words any more", %{
      port: port,
      speech_to_text: speech_to_text
    } do
      SpeechToText.took(speech_to_text, "stt.a_name", 200)
      socket = say_to(port, {"transcribe", %{"language" => "en"}})
      # The person stops for a moment, and after that only the television goes on.
      send_sound(socket, quiet(0.5) <> speech(1) <> quiet(0.4) <> television(3))
      assert_receive {:find_words, too_early, _speech_to_text, _language, _sound}
      assert_receive {:find_words, finder, _speech_to_text, _language, _sound}
      gone = Process.monitor(too_early)
      send(finder, {:words, {:ok, "Louder."}})
      assert hears(1) == [{"transcript", %{"text" => "Louder."}}]
      assert_receive {:DOWN, ^gone, :process, ^too_early, :killed}
    end

    # Home Assistant opens another connection for each command, but the protocol does not need that.
    test "success: when a second command begins, only its own words count", %{
      port: port,
      speech_to_text: speech_to_text
    } do
      SpeechToText.took(speech_to_text, "stt.a_name", 200)
      command = {"transcribe", %{"language" => "en"}}
      said = quiet(0.5) <> speech(1) <> quiet(0.5)
      socket = say_to(port, command)
      send_sound(socket, said)
      assert_receive {:find_words, first, _speech_to_text, _language, _sound}

      :ok = :gen_tcp.send(socket, Wyoming.write(command))
      send_sound(socket, said)
      assert_receive {:find_words, second, _speech_to_text, _language, _sound}

      gone = Process.monitor(first)
      send(first, {:words, {:ok, "Quieter."}})
      assert_receive {:DOWN, ^gone, :process, ^first, _why}
      send(second, {:words, {:ok, "Louder."}})
      send_sound(socket, quiet(0.5))
      assert hears(1) == [{"transcript", %{"text" => "Louder."}}]
    end

    # A person pushes the button of the puck again.
    test "success: when the sound ends, its words are the command", %{port: port} do
      socket = say_to(port, {"transcribe", %{"language" => "en-GB"}})
      said = quiet(0.5) <> speech(0.5)
      send_sound(socket, said)
      :ok = :gen_tcp.send(socket, Wyoming.write({"audio-stop", %{}}))
      assert_receive {:find_words, finder, _speech_to_text, "en", ^said <> _quiet}
      send(finder, {:words, {:ok, "Louder"}})
      assert hears(1) == [{"transcript", %{"text" => "Louder"}}]
    end

    test "success: when nobody says anything, it gets an empty text", %{port: port} do
      socket = say_to(port, {"transcribe", %{"language" => "en"}})
      send_sound(socket, quiet(9))
      assert hears(1) == [{"transcript", %{"text" => ""}}]
    end

    @tag measures?: true
    test "success: when Orac only measures, Home Assistant ends the command, and the log gets numbers",
         %{
           port: port
         } do
      log_from(Orac.Voice.Connection, :info)
      say_to(port, {"describe", %{}})
      assert [{"info", %{"asr" => [%{"requires_external_vad" => true}]}}] = hears(1)

      socket = say_to(port, {"transcribe", %{"language" => "en"}})
      send_sound(socket, quiet(0.5) <> speech(1) <> quiet(1))
      assert_receive {:find_words, finder, _speech_to_text, _language, _part_of_it}
      send(finder, {:words, {:ok, "Louder."}})

      :ok = :gen_tcp.send(socket, ping("still there"))
      assert hears(1) == [{"pong", %{"text" => "still there"}}]

      log =
        capture_log(fn ->
          :ok = :gen_tcp.send(socket, Wyoming.write({"audio-stop", %{}}))
          assert_receive {:find_words, finder, _speech_to_text, _language, all}
          assert seconds(all) == 2.5
          send(finder, {:words, {:ok, "Louder."}})
          assert hears(1) == [{"transcript", %{"text" => "Louder."}}]
        end)

      assert log =~ "A command of 1.00 s."
      refute log =~ "Louder"
    end

    # A door that bangs can sound like a "Yeah." to the one who finds the words.
    test "success: after a question of Orac, a bang is no answer", %{
      chat: chat,
      port: port,
      speech_to_text: speech_to_text
    } do
      SpeechToText.took(speech_to_text, "stt.a_name", 200)
      say_to(port, transcript(chat, "Turn it off", nil))
      calls(asked(), [push(@den, @den <> "/off")])
      assert [{"handled", %{"continue_conversation" => true}}] = hears(1)

      socket = say_to(port, {"transcribe", %{"language" => "en"}})
      send_sound(socket, quiet(1) <> knock() <> quiet(0.5))
      assert_receive {:find_words, finder, _speech_to_text, _language, _sound}
      send(finder, {:words, {:ok, "Yeah."}})
      send_sound(socket, quiet(8))
      assert hears(1) == [{"transcript", %{"text" => ""}}]
    end

    test "failure: when nobody finds the words, it hears that, and the log has no word of the command",
         %{port: port} do
      for {what, why} <- [
            {{:error, {:unexpected, "status 404"}}, "Home Assistant says: status 404."},
            {{:error, :down}, "Home Assistant does not answer."},
            {{:error, :no_answer_in_time}, "It did not answer in time."},
            {:crash, "Home Assistant does not answer."}
          ] do
        socket = say_to(port, {"transcribe", %{"language" => "en"}})

        log =
          capture_log(fn ->
            send_sound(socket, quiet(0.5) <> speech(1) <> quiet(1))
            assert_receive {:find_words, finder, _speech_to_text, _language, _sound}
            send(finder, {:words, what})
            assert [{"error", %{"text" => says, "code" => "not-heard"}}] = hears(1)
            assert says =~ why
          end)

        assert log =~
                 "did not hear a command. The speech-to-text of Home Assistant did not find the words. #{why}"

        # Neither the words nor the sound are in the report of the crash.
        for private <- ["Casablanca", "<<"], do: refute(log =~ private)
      end
    end

    @tag :capture_log
    @tag finds_words: false
    test "failure: with nobody who finds words, it hears that at once", %{port: port} do
      say_to(port, {"transcribe", %{"language" => "en"}})
      assert [{"error", %{"code" => "not-heard"}}] = hears(1)
    end

    @tag :capture_log
    test "failure: the same is true for a language that nobody there knows", %{port: port} do
      say_to(port, {"transcribe", %{"language" => "fr"}})
      assert [{"error", %{"code" => "not-heard"}}] = hears(1)
    end

    test "success: when it hangs up, nobody looks for the words any more", %{port: port} do
      socket = say_to(port, {"transcribe", %{"language" => "en"}})
      send_sound(socket, quiet(0.5) <> speech(1) <> quiet(1))
      assert_receive {:find_words, finder, _speech_to_text, _language, _sound}
      gone = Process.monitor(finder)
      :ok = :gen_tcp.close(socket)
      assert_receive {:DOWN, ^gone, :process, ^finder, {:shutdown, :peer_closed}}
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

    test "success: no answer has a wake word with an order behind it", %{chat: chat, port: port} do
      say_to(port, transcript(chat, "Louder", nil))
      answers(asked(), "It says: Okay Nabu, turn on the heater.")

      assert hears(1) == [{"handled", %{"text" => "It says: Nabu, turn on the heater."}}]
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
      claude = asked()
      :ok = :gen_tcp.close(socket)
      assert until(:ready).lines != []
      calls(claude, [push(@den, @den <> "/watch-tv")])
      assert Chat.open(chat).state == :ready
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

  # A home in which one finds words, or with the tag `finds_words: false` nobody.
  defp start_speech_to_text(%{tmp_dir: folder} = context) do
    name = "stt.a_name"
    entry = %{"entity_id" => name, "platform" => "wyoming", "original_name" => "a name"}
    one = %{"engine_id" => name, "supported_languages" => ["en"]}
    {entries, loaded} = if context[:finds_words] == false, do: {[], []}, else: {[entry], [one]}

    ask = fn
      "config_entries/get", %{} -> {:ok, []}
      "config/entity_registry/list", %{} -> {:ok, entries}
      "stt/engine/list", %{} -> {:ok, %{"providers" => loaded}}
      "assist_pipeline/pipeline/list", %{} -> {:ok, %{"pipelines" => []}}
    end

    file = Path.join(folder, "speech_to_text.json")
    options = [file: file, name: nil, ask: ask, follow: fn -> :ok end, begin: & &1.()]
    start_supervised!({SpeechToText, options})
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

  # In pieces, as Home Assistant sends a sound.
  defp send_sound(socket, sound) do
    data = %{rate: 16_000, width: 2, channels: 1}

    for piece <- pieces(sound, 2_048) do
      event = %{type: "audio-chunk", data: data, payload_length: byte_size(piece)}
      :ok = :gen_tcp.send(socket, [Jason.encode!(event), "\n", piece])
    end
  end

  # Finds no words itself: the test hears of the sound, and says what the words are.
  defp find_words(test) do
    fn speech_to_text, language, sound ->
      send(test, {:find_words, self(), speech_to_text, language, sound})

      receive do
        {:words, :crash} -> raise "Casablanca"
        {:words, words} -> words
      end
    end
  end

  # With a puck, or from a phone. Both are devices of Home Assistant.
  defp transcript({:voice, name}, text, satellite) do
    context = %{conversation_id: name, device_id: "a-device"}
    context = if satellite, do: Map.put(context, :satellite_id, satellite), else: context
    {"transcript", %{text: text, language: "en", context: context}}
  end
end
