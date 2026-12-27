defmodule Orac.CamerasTest do
  use Orac.HouseCase, async: true

  import ExUnit.CaptureLog

  alias Orac.Cameras
  alias Orac.Cameras.Picture
  alias Orac.HomeAssistant.{Link, StandIn}
  alias Orac.HomeAssistantServer, as: Server

  @door "home/the-hut/door"
  @files %{
    "home/The Hut/lamp.device" => "type: light\nentity: light.hut",
    "home/The Hut/door.device" => "type: camera\nentity: camera.hut_door",
    "home/The Hut/garden.device" => "type: camera\nentity: camera.hut_garden",
    "home/The Hut/asleep.device" => "type: camera\nentity: camera.hut_asleep",
    "home/The Hut/kennel.device" => "type: camera\nentity: camera.hut_kennel\nshow: no",
    "home/The Attic/The Attic.room" => "show: no",
    "home/The Attic/roof.device" => "type: camera\nentity: camera.attic"
  }

  # Nobody but the phone and the camera needs these words, and no log has them.
  @offer "v=0 the offer from 198.51.100.21"
  @answer "v=0 the answer from 198.51.100.22"
  @way %{"candidate" => "candidate:1 1 udp 1 198.51.100.23 50000 typ host", "sdpMLineIndex" => 0}
  @silence 7_000
  @address "rtsp://admin:hunter2@198.51.100.24/live"

  describe "a picture" do
    test "success: the offer goes out for the camera of the file, and each word comes back in its order",
         context do
      house = home(context)
      {:ok, look} = Cameras.look(@door, @offer, house)
      assert_receive {:offer, session, %{"entity_id" => "camera.hut_door", "id" => id} = asked}
      assert asked["offer"] == @offer
      Server.say(session, id, %{type: "candidate", candidate: @way})
      Server.say(session, id, %{type: "answer", answer: @answer})
      Server.say(session, id, %{type: "candidate", candidate: @way})
      assert_receive {:camera, ^look, first}
      assert_receive {:camera, ^look, second}
      assert_receive {:camera, ^look, third}

      assert [first, second, third] == [
               {:candidate, @way},
               {:answer, @answer},
               {:candidate, @way}
             ]
    end

    test "success: each phone gets only the words of its own picture", context do
      house = home(context)
      {:ok, door} = Cameras.look(@door, @offer, house)
      assert_receive {:offer, of_the_door, %{"id" => id}}
      {:ok, garden} = Cameras.look("home/the-hut/garden", @offer, house)
      assert_receive {:offer, of_the_garden, %{"entity_id" => "camera.hut_garden"}}
      Server.say(of_the_garden, id, %{type: "answer", answer: "the garden"})
      assert_receive {:camera, ^garden, {:answer, "the garden"}}
      Server.say(of_the_door, id, %{type: "answer", answer: "the door"})
      assert_receive {:camera, ^door, {:answer, "the door"}}
    end

    for {how, reason} <- [{"in an ordinary way", :normal}, {"by a crash", :kill}],
        {moment, answered?} <- [{"before the answer", false}, {"after it", true}] do
      test "success: it ends at Home Assistant when who looks ends #{how}, #{moment}", context do
        house = home(context)
        {looker, session} = looker(house, unquote(answered?))
        assert_receive {:timer, picture, :too_late, @silence}
        [there, here] = for process <- [session, picture], do: Process.monitor(process)
        ends_with(looker, unquote(reason))
        assert_receive {:DOWN, ^there, :process, ^session, _reason}
        # For any other reason, the log would have an error.
        assert_receive {:DOWN, ^here, :process, ^picture, :normal}
      end
    end

    # An error can be of the camera itself, or of the question.
    for {what, error} <- [
          {"an event",
           %{type: "event", event: %{type: "error", code: "go2rtc_webrtc_offer_failed"}}},
          {"a refusal", %{type: "result", success: false, error: %{code: "webrtc_offer_failed"}}}
        ] do
      test "failure: after #{what}, there is no picture, and the log has only the code",
           context do
        house = home(context)
        words = "dial #{@address}: i/o timeout"
        error = unquote(Macro.escape(error)) |> with_words(words)

        log =
          capture_log(fn ->
            {:ok, look} = Cameras.look(@door, @offer, house)
            assert_receive {:offer, session, %{"id" => id}}
            ends = Process.monitor(session)
            Server.push(session, Map.put(error, :id, id))
            assert_receive {:camera, ^look, :no_picture}
            assert_receive {:DOWN, ^ends, :process, ^session, _reason}
            _rooms = House.rooms(house)
          end)

        assert log =~ ~r/Home Assistant gives no picture of camera.hut_door: \w+_offer_failed\n/
        refute log =~ "198.51.100"
      end
    end

    test "failure: a code that is no word of a program is not in the log either", context do
      house = home(context)

      log =
        capture_log(fn ->
          {:ok, look} = Cameras.look(@door, @offer, house)
          assert_receive {:offer, session, %{"id" => id}}
          Server.say(session, id, %{type: "error", code: @address})
          assert_receive {:camera, ^look, :no_picture}
          _rooms = House.rooms(house)
        end)

      assert log =~ "no picture of camera.hut_door: an error with no code"
      refute log =~ "hunter2"
    end

    # While somebody looks at a camera with no picture, the app tries again each few seconds.
    test "failure: the log has each reason once, until the camera gives a picture again",
         context do
      house = home(context)

      log =
        capture_log(fn ->
          for why <- ["asleep", "asleep", "broken", "asleep"], do: looks(house, {:error, why})
          looks(house, :answer)

          looks(house, {:error, "broken"})
          _rooms = House.rooms(house)
        end)

      lines = Regex.scan(~r/no picture of camera.hut_door: (\w+)/, log, capture: :all_but_first)
      assert lines == [["asleep"], ["broken"], ["broken"]]
    end

    test "failure: when nobody has answered the offer in time, there is no picture", context do
      house = home(context)
      {:ok, look} = Cameras.look(@door, @offer, house)
      assert_receive {:timer, picture, :too_late, @silence}
      send(picture, :too_late)
      capture_log(fn -> assert_receive {:camera, ^look, :no_picture} end)
    end

    test "success: with an answer in time, silence ends nothing", context do
      house = home(context)
      {:ok, look} = Cameras.look(@door, @offer, house)
      assert_receive {:timer, picture, :too_late, @silence}
      assert_receive {:offer, session, %{"id" => id}}
      Server.say(session, id, %{type: "answer", answer: @answer})
      assert_receive {:camera, ^look, {:answer, @answer}}
      send(picture, :too_late)
      Server.say(session, id, %{type: "candidate", candidate: @way})
      assert_receive {:camera, ^look, {:candidate, @way}}
    end

    test "failure: it is over when the connection breaks, and the log says so", context do
      house = home(context)

      log =
        capture_log(fn ->
          {:ok, look} = Cameras.look(@door, @offer, house)
          assert_receive {:offer, session, _message}
          Server.close(session)
          assert_receive {:camera, ^look, :over}
          _rooms = House.rooms(house)
        end)

      assert log =~ "no picture of camera.hut_door: the connection for it ended\n"
    end

    for {what, token, why} <- [
          {"Orac gets no token for one more connection", {:error, :no_token},
           "no connection for it"},
          {"Home Assistant refuses the sign-in", {:ok, "an old one"}, "it refused the sign-in"}
        ] do
      test "failure: it is over at once when #{what}, and the log says so", context do
        house = home(context, for_a_picture: unquote(token))

        log =
          capture_log(fn ->
            {:ok, look} = Cameras.look(@door, @offer, house)
            assert_receive {:camera, ^look, :over}
            _rooms = House.rooms(house)
          end)

        assert log =~ "no picture of camera.hut_door: #{unquote(why)}\n"
      end
    end

    test "invariant: words that Orac does not know end nothing", context do
      house = home(context)
      {:ok, look} = Cameras.look(@door, @offer, house)
      assert_receive {:offer, session, %{"id" => id}}

      for odd <- [
            %{type: "answer"},
            %{type: "answer", answer: 7},
            %{type: "candidate", candidate: "text"},
            %{type: "new"},
            nil,
            7
          ],
          do: Server.say(session, id, odd)

      Server.say(session, id, %{type: "answer", answer: @answer})
      assert_receive {:camera, ^look, {:answer, @answer}}
      refute_received {:camera, ^look, _message}
    end

    test "invariant: not even the detailed log has a word between the phone and the camera",
         context do
      house = home(context)
      log_from(Picture, :debug)

      log =
        capture_log([level: :debug], fn ->
          {:ok, look} = Cameras.look(@door, @offer, house)
          assert_receive {:offer, session, %{"id" => id}}
          Server.say(session, id, %{type: "answer", answer: @answer})
          Server.say(session, id, %{type: "candidate", candidate: @way})
          assert_receive {:camera, ^look, {:candidate, @way}}
        end)

      assert log =~ "the offer of a phone for camera.hut_door"
      refute log =~ "198.51.100"
    end
  end

  describe "which camera" do
    test "failure: the id of anything else is gone, and nothing goes out", context do
      house = home(context)

      for id <- ["home/the-hut/lamp", "home/the-hut/none", "camera.hut_door", "home/the-hut", ""] do
        assert Cameras.look(id, @offer, house) == {:error, :gone}
        assert Cameras.channel(id, house) == {:error, :gone}
      end

      refute_received {:offer, _session, _message}
    end

    test "failure: one that nobody sees is gone too, by its own file or by that of its room",
         context do
      house = home(context)

      for id <- ["home/the-hut/kennel", "home/the-attic/roof"] do
        assert Cameras.look(id, @offer, house) == {:error, :gone}
        assert Cameras.channel(id, house) == {:error, :gone}
      end
    end

    test "failure: one that is away does not answer", context do
      house = home(context)
      assert Cameras.look("home/the-hut/asleep", @offer, house) == {:error, :no_answer}
      refute_received {:offer, _session, _message}
    end

    test "failure: with no link to Home Assistant, none answers", context do
      house = home(context)
      say(house, :down)
      assert Cameras.look(@door, @offer, house) == {:error, :no_answer}
    end

    test "failure: the link can break a moment before the house hears of it", %{test: test} do
      link = :"link of #{test}"
      start_supervised!({House.Server, name: test, plans: plans(@files), link: {Link, link}})
      nowhere = [name: link, owner: self(), plans: fn -> [] end, url: "ws://127.0.0.1:1"]
      no_time = [token: fn -> {:error, :no_token} end, clock: fn _message, _time -> :ok end]
      capture_log(fn -> start_supervised!({Link, nowhere ++ no_time}) end)
      say(test, :up)
      say(test, {:state, "camera.hut_door", %{state: "idle", attributes: %{}}})
      assert Cameras.look(@door, @offer, test) == {:error, :no_answer}
    end
  end

  describe "the data channel" do
    test "success: a camera that needs one has its name", context do
      house = home(context, lists: %{"channel" => "a-channel"})
      assert Cameras.channel(@door, house) == {:ok, "a-channel"}
    end

    test "success: most cameras need none", context do
      assert Cameras.channel(@door, home(context)) == {:ok, nil}
    end

    test "failure: when Home Assistant refuses the question, there is none", context do
      house = home(context, lists: %{"channel" => :refused})
      assert Cameras.channel(@door, house) == {:ok, nil}
    end
  end

  test "success: in the made-up house, a picture is made up", %{test: test} do
    house = :"house of #{test}"
    link = :"link of #{test}"
    start_supervised!({House.Server, name: house, plans: plans(@files), link: {StandIn, link}})
    plans = fn -> House.Server.plans(house) end
    start_supervised!({StandIn, name: link, owner: Process.whereis(house), plans: plans})
    heard(house)
    assert Cameras.channel(@door, house) == {:ok, nil}
    {:ok, look} = Cameras.look(@door, @offer, house)
    assert_receive {:camera, ^look, :made_up}
  end

  # A house with a real link to a server that speaks as Home Assistant does.
  defp home(%{test: test}, opts \\ []) do
    {link, tester} = {:"link of #{test}", self()}
    start_supervised!({House.Server, name: test, plans: plans(@files), link: {Link, link}})

    states =
      for {entity, state} <- [
            {"light.hut", "off"},
            {"camera.hut_door", "idle"},
            {"camera.hut_garden", "idle"},
            {"camera.hut_asleep", "unavailable"},
            {"camera.hut_kennel", "idle"},
            {"camera.attic", "idle"}
          ],
          do: %{entity_id: entity, state: state, attributes: %{}}

    start_supervised!({
      Link,
      # Time passes only when the test says so. Beside many other tests, the server can take some seconds.
      name: link,
      owner: Process.whereis(test),
      plans: fn -> House.Server.plans(test) end,
      url: Server.start(states, :port, Keyword.get(opts, :lists, %{})),
      token: fn ->
        if self() == Process.whereis(link),
          do: {:ok, Server.token()},
          else: Keyword.get(opts, :for_a_picture, {:ok, Server.token()})
      end,
      clock: fn message, time -> send(tester, {:timer, self(), message, time}) end,
      timing: [connect: 30_000, picture: @silence]
    })

    heard(test)
  end

  # The house knows its cameras as soon as Home Assistant has said all its states.
  defp heard(house) do
    :ok = House.subscribe_with_cameras(house)
    rooms = House.rooms_with_cameras(house)
    if answers?(rooms), do: house, else: hears(house)
  end

  defp hears(house) do
    assert_receive {:rooms, rooms}, 30_000
    if answers?(rooms), do: house, else: hears(house)
  end

  defp answers?(rooms) do
    devices = Enum.flat_map(rooms, & &1.devices)
    Enum.any?(devices, &(&1.id == @door and &1.state == nil))
  end

  # One look at the door until this answer of Home Assistant is here.
  defp looks(house, says) do
    {:ok, look} = Cameras.look(@door, @offer, house)
    assert_receive {:offer, session, %{"id" => id}}

    case says do
      {:error, code} -> Server.say(session, id, %{type: "error", code: code})
      :answer -> Server.say(session, id, %{type: "answer", answer: @answer})
    end

    assert_receive {:camera, ^look, _message}
  end

  # A process that looks at the door, and the connection of its picture.
  defp looker(house, answered?) do
    test = self()

    {:ok, looker} =
      Task.start(fn ->
        {:ok, look} = Cameras.look(@door, @offer, house)
        send(test, {:looks, look})
        wait(test)
      end)

    assert_receive {:offer, session, %{"id" => id}}
    if answered?, do: Server.say(session, id, %{type: "answer", answer: @answer})
    if answered?, do: assert_receive({:hears, {:camera, _look, {:answer, @answer}}})
    {looker, session}
  end

  defp wait(test) do
    receive do
      :leave ->
        :ok

      message ->
        send(test, {:hears, message})
        wait(test)
    end
  end

  defp ends_with(looker, :normal), do: send(looker, :leave)
  defp ends_with(looker, reason), do: Process.exit(looker, reason)

  defp with_words(%{event: event} = error, words),
    do: %{error | event: Map.put(event, :message, words)}

  defp with_words(%{error: refusal} = error, words),
    do: %{error | error: Map.put(refusal, :message, words)}
end
