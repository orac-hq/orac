defmodule OracWeb.AppControllerTest do
  use OracWeb.ConnCase, async: true

  import Orac.ChatCase, only: [answers: 2, asked: 0, calls: 2, start_chat: 2]

  alias Orac.{ChatCase, Files, HouseCase, Phones, TestFolder, TestPhone, TestPuck}
  alias Orac.House.Plan
  alias OracWeb.{Endpoint, TestHouse, TestPhones, ThisHouse}

  @lamp "home/the-barn/reading-lamp"
  @freezer "home/the-barn/freezer"

  describe "which house this is" do
    test "success: the app hears its id and its name", %{conn: conn} do
      assert %{"id" => id, "name" => name} =
               conn |> from_the_app() |> get(~p"/app/house") |> json_response(200)

      assert %{id: ^id, name: ^name} = ThisHouse.about()
    end

    # With another id, no widget and no trusted phone finds this house any more.
    test "invariant: the id comes from the key of the cookies alone, and never changes" do
      key = String.duplicate("a made-up key ", 5)
      assert ThisHouse.id(key) == "LoPv1R70u01NnsmOXwc0FQ"
      assert ThisHouse.about().id == ThisHouse.id(Endpoint.config(:secret_key_base))
    end

    test "invariant: the id does not give that key away" do
      refute Endpoint.config(:secret_key_base) =~ ThisHouse.about().id
    end
  end

  describe "the keys of the house" do
    test "success: a room has its activities and its Off, with what each one is and shows",
         context do
      house = TestHouse.start(context.test)
      TestHouse.runs(house, "home/the-den", "Watch TV")

      assert keys(context.conn, house)["The Den"] == [
               %{
                 "id" => "home/the-den/watch-tv",
                 "name" => "Watch TV",
                 "is" => ["activity"],
                 "state" => "on"
               },
               %{
                 "id" => "home/the-den/watch-films",
                 "name" => "Watch Films",
                 "is" => ["activity"],
                 "state" => "off"
               },
               %{
                 "id" => "home/the-den/off",
                 "name" => "Off",
                 "is" => ["off"],
                 "state" => "off"
               }
             ]
    end

    test "success: a room also has what goes on and off, and its groups", context do
      house = TestHouse.start_with_the_barn(context.test)
      TestHouse.switched(house, "light.barn_stairs", "on")
      barn = keys(context.conn, house)["The Barn"]

      assert Map.new(barn, &{&1["name"], {&1["is"], &1["state"]}}) == %{
               "Reading Lamp" => {["light"], "off"},
               "Ceiling" => {["light"], "off"},
               "Stairs" => {["light"], "on"},
               "Christmas Tree" => {["light"], "off"},
               "Coffee Machine" => {["switch"], "off"},
               "Freezer" => {["switch"], "off"},
               "Evening" => {["group"], "off"},
               "Lights" => {["group", "light"], "on"}
             }
    end

    # It shows as an Off does, and a person asks for it by its name.
    test "success: an activity that only turns things off is an activity and an Off", context do
      files = %{
        "home/The Hut/telly.device" => "type: samsung-tv\nentity: media_player.hut_telly",
        "home/The Hut/activities/good-night.activity" => "start:\n  - telly: Off"
      }

      house = TestHouse.start(context.test, rooms: HouseCase.plans(files))
      on = %{state: "on", attributes: %{}}
      TestHouse.report(house, {:state, "media_player.hut_telly", on})
      hut = keys(context.conn, house)["The Hut"]

      assert Map.new(hut, &{&1["name"], &1["is"]}) == %{
               "Good Night" => ["off", "activity"],
               "Watch Telly" => ["activity"],
               "Off" => ["off"]
             }
    end

    # The Shed has a television, and nothing to watch on it.
    test "invariant: a tile that only opens a page is no key, and a room with no key is not there",
         context do
      rooms = keys(context.conn, TestHouse.start_with_the_barn(context.test))
      assert rooms |> Map.keys() |> Enum.sort() == ["The Attic", "The Barn", "The Den"]
      refute "Television" in Enum.map(rooms["The Den"], & &1["name"])
    end

    test "failure: what does not answer says so", context do
      house = TestHouse.start_with_the_barn(context.test)
      away(house, "remote.the_den")
      away(house, "light.barn_ceiling")
      rooms = keys(context.conn, house)

      assert Enum.map(rooms["The Den"], & &1["state"]) == ["no_answer", "no_answer", "no_answer"]

      assert for(%{"state" => "no_answer"} = key <- rooms["The Barn"], do: key["name"]) == [
               "Ceiling"
             ]
    end
  end

  describe "a push" do
    setup %{conn: conn, test: test} do
      house = TestHouse.start_with_the_barn(test, by_hand: true)
      %{conn: conn, house: house}
    end

    test "success: it starts an activity, and the answer does not wait for the end of that",
         context do
      push = %{id: "home/the-den/watch-tv", by: "hand"}

      assert %{"name" => "Watch TV", "state" => "changing"} =
               context |> send_push(push, 0) |> json_response(200)

      assert_received {:action, %{service: "remote.turn_on", data: %{activity: "Watch TV"}}}
    end

    test "success: it turns a room off", context do
      TestHouse.runs(context.house, "home/the-den", "Watch TV")
      context |> send_push(%{id: "home/the-den/off", by: "hand"}, 0) |> json_response(200)
      assert_received {:action, %{service: "remote.turn_off", entity: "remote.the_den"}}
    end

    test "success: the answer comes when the lamp says that it is on", context do
      answer = push_later(context, %{id: @lamp, turn: "on", by: "hand"})
      assert_receive {:action, %{service: "light.turn_on", entity: "light.barn_reading_lamp"}}
      TestHouse.switched(context.house, "light.barn_reading_lamp", "on")

      assert answer |> Task.await() |> json_response(200) ==
               %{"id" => @lamp, "name" => "Reading Lamp", "is" => ["light"], "state" => "on"}
    end

    @tag :capture_log
    test "failure: a lamp that does not take it says so", context do
      answer = push_later(context, %{id: @lamp, turn: "on", by: "hand"})
      assert_receive {:action, action}
      TestHouse.refuse(context.house, action)
      assert %{"state" => "failed"} = answer |> Task.await() |> json_response(200)
    end

    @tag :capture_log
    test "failure: a lamp that does not answer says so, and nothing goes out", context do
      away(context.house, "light.barn_reading_lamp")
      push = %{id: @lamp, turn: "on", by: "hand"}
      assert %{"state" => "no_answer"} = context |> send_push(push) |> json_response(200)
      refute_received {:action, _action}
    end

    # The phone can show an old state.
    test "invariant: with a turn, it never does the opposite of what the person saw", context do
      TestHouse.switched(context.house, "light.barn_reading_lamp", "on")
      push = %{id: @lamp, turn: "on", by: "hand"}
      assert %{"state" => "on"} = context |> send_push(push) |> json_response(200)
      refute_received {:action, _action}
    end

    test "success: with no turn, it does what a push on the tile does", context do
      TestHouse.switched(context.house, "light.barn_reading_lamp", "on")
      context |> send_push(%{id: @lamp, by: "hand"}, 0) |> json_response(200)
      assert_received {:action, %{service: "light.turn_off", entity: "light.barn_reading_lamp"}}
    end

    # The file of the freezer says `ask: Off`.
    for push <- [%{turn: "off"}, %{}] do
      test "invariant: a thing that asks first says so, and nothing goes out: #{inspect(push)}",
           context do
        TestHouse.switched(context.house, "switch.barn_freezer", "on")
        push = Map.merge(%{id: @freezer, by: "hand"}, unquote(Macro.escape(push)))

        assert %{"asks" => true, "name" => "Freezer", "state" => "on"} =
                 context |> send_push(push) |> json_response(200)

        refute_received {:action, _action}
      end
    end

    # The gate has no type in its file, so it is on no screen. The television only opens its page.
    for id <- ~w(home/the-barn/gate home/the-den/television home/nowhere) do
      test "failure: #{id} is no key", context do
        assert context |> send_push(%{id: unquote(id), by: "hand"}) |> response(404)
        refute_received {:action, _action}
      end
    end

    test "failure: an activity has no on and off", context do
      push = %{id: "home/the-den/watch-tv", turn: "off", by: "hand"}
      assert context |> send_push(push) |> response(400)
      refute_received {:action, _action}
    end

    # Its house can be at this address too, on the network of that house.
    test "failure: a push for another house does nothing in this one", context do
      push = %{house: "another-house", id: @lamp, turn: "on", by: "hand"}
      assert context |> send_push(push) |> response(404)
      refute_received {:action, _action}
    end

    for push <- [%{}, %{by: "claude"}, %{by: "hand", turn: "toggle"}] do
      test "failure: a push that says something else does nothing: #{inspect(push)}", context do
        push = Map.put(unquote(Macro.escape(push)), :id, @lamp)
        assert_error_sent 400, fn -> send_push(context, push) end
        refute_received {:action, _action}
      end
    end

    test "failure: a push that names no house does nothing", context do
      push = %{house: nil, id: @lamp, by: "hand"}
      assert context |> send_push(push) |> response(404)
      refute_received {:action, _action}
    end
  end

  # It asks where Claude asks a person who speaks, and it says what Orac's own voice says (`Orac.Chat.Aloud`).
  describe "a push that a person asks of Siri" do
    setup %{conn: conn, test: test},
      do: %{conn: conn, house: TestHouse.start_with_the_barn(test, by_hand: true)}

    # The Attic has a `Watch TV` too.
    test "success: an activity starts, and Siri says so", context do
      push = %{id: "home/the-den/watch-tv", by: "siri"}

      assert %{"state" => "changing", "says" => "Watch TV is starting in The Den."} =
               context |> send_push(push, 0) |> json_response(200)

      assert_received {:action, %{service: "remote.turn_on", data: %{activity: "Watch TV"}}}
    end

    test "success: a lamp goes on, and then Siri says so", context do
      answer = push_later(context, %{id: @lamp, turn: "on", by: "siri"})
      assert_receive {:action, %{service: "light.turn_on", entity: "light.barn_reading_lamp"}}
      TestHouse.switched(context.house, "light.barn_reading_lamp", "on")

      assert %{"state" => "on", "says" => "Reading Lamp on."} =
               answer |> Task.await() |> json_response(200)
    end

    test "success: a lamp goes off with no question", context do
      TestHouse.switched(context.house, "light.barn_reading_lamp", "on")
      answer = push_later(context, %{id: @lamp, turn: "off", by: "siri"})
      assert_receive {:action, %{service: "light.turn_off", entity: "light.barn_reading_lamp"}}
      TestHouse.switched(context.house, "light.barn_reading_lamp", "off")
      assert %{"says" => "Reading Lamp off."} = answer |> Task.await() |> json_response(200)
    end

    test "invariant: before a room goes off, Siri asks, and nothing goes out", context do
      TestHouse.runs(context.house, "home/the-den", "Watch TV")

      assert %{"asks" => true, "says" => "Turn off The Den?"} =
               context
               |> send_push(%{id: "home/the-den/off", by: "siri"})
               |> json_response(200)

      refute_received {:action, _action}
    end

    test "success: after a yes, the room goes off", context do
      TestHouse.runs(context.house, "home/the-den", "Watch TV")
      push = %{id: "home/the-den/off", by: "siri", yes: "Turn off The Den?"}
      answer = context |> send_push(push, 0) |> json_response(200)
      assert %{"says" => "The Den off."} = answer
      refute is_map_key(answer, "asks")
      assert_received {:action, %{service: "remote.turn_off", entity: "remote.the_den"}}
    end

    # The file of the freezer says `ask: Off`.
    test "invariant: Siri asks before the Off of a thing that asks a hand too", context do
      TestHouse.switched(context.house, "switch.barn_freezer", "on")

      assert %{"asks" => true, "says" => "Turn off Freezer in The Barn?", "state" => "on"} =
               context
               |> send_push(%{id: @freezer, turn: "off", by: "siri"})
               |> json_response(200)

      refute_received {:action, _action}
    end

    test "success: after a yes, such a thing goes off", context do
      TestHouse.switched(context.house, "switch.barn_freezer", "on")
      yes = "Turn off Freezer in The Barn?"
      answer = push_later(context, %{id: @freezer, turn: "off", by: "siri", yes: yes})
      assert_receive {:action, %{service: "switch.turn_off", entity: "switch.barn_freezer"}}
      TestHouse.switched(context.house, "switch.barn_freezer", "off")
      assert %{"says" => "Freezer off."} = answer |> Task.await() |> json_response(200)
    end

    # Somebody can change the files of the house while Siri waits for the answer.
    test "invariant: a yes to other words does nothing, and Siri asks again", context do
      TestHouse.switched(context.house, "switch.barn_freezer", "on")
      push = %{id: @freezer, turn: "off", by: "siri", yes: "Turn off Fan in The Barn?"}

      assert %{"asks" => true, "says" => "Turn off Freezer in The Barn?"} =
               context |> send_push(push) |> json_response(200)

      refute_received {:action, _action}
    end

    test "success: a yes to what is off by now needs no question any more", context do
      push = %{id: @freezer, turn: "off", by: "siri", yes: "Turn off Freezer in The Barn?"}
      answer = context |> send_push(push) |> json_response(200)
      assert %{"says" => "Freezer off.", "state" => "off"} = answer
      refute is_map_key(answer, "asks")
      refute_received {:action, _action}
    end

    @tag :capture_log
    test "failure: Siri says what does not answer", context do
      away(context.house, "light.barn_reading_lamp")
      away(context.house, "remote.the_den")
      lamp = send_push(context, %{id: @lamp, turn: "on", by: "siri"})
      assert %{"says" => "No answer from Reading Lamp."} = json_response(lamp, 200)
      room = send_push(context, %{id: "home/the-den/watch-tv", by: "siri"})
      assert %{"says" => "No answer from The Den."} = json_response(room, 200)
      refute_received {:action, _action}
    end

    test "success: before an activity turns rooms off, Siri names them", context do
      good_night(context.house)

      assert %{"asks" => true, "says" => "Turn off The Den and The Attic?"} =
               context
               |> send_push(%{id: "home/good-night", by: "siri"})
               |> json_response(200)

      refute_received {:action, _action}
    end

    test "failure: when one of these rooms does not answer, the other one goes off, and Siri says which",
         context do
      good_night(context.house)
      away(context.house, "remote.the_attic")
      yes = "Turn off The Den and The Attic?"
      answer = push_later(context, %{id: "home/good-night", by: "siri", yes: yes})
      assert_receive {:action, %{service: "remote.turn_off", entity: "remote.the_den"}}
      TestHouse.runs(context.house, "home/the-den", "PowerOff")

      assert %{"state" => "off", "says" => "No answer from The Attic."} =
               answer |> Task.await() |> json_response(200)
    end

    @tag :capture_log
    test "failure: an activity that the hub does not start is not starting", context do
      answer = push_later(context, %{id: "home/the-den/watch-tv", by: "siri"})
      assert_receive {:action, action}
      TestHouse.refuse(context.house, action)

      assert %{"state" => "failed", "says" => "No answer from The Den."} =
               answer |> Task.await() |> json_response(200)
    end
  end

  # Its file does not say yet what is in it, and that can be a freezer.
  test "invariant: Siri asks before the Off of a plug that nobody has named", context do
    files = %{"home/The Hut/plug.device" => "entity: switch.hut_plug"}
    {[home], []} = Files.read(files, nil, nil, ["switch.hut_plug"])
    house = TestHouse.start(context.test, rooms: Plan.all(home), by_hand: true)
    TestHouse.switched(house, "switch.hut_plug", "on")
    push = %{id: "home/the-hut/plug", turn: "off", by: "siri"}

    assert %{"asks" => true, "says" => "Turn off Plug in The Hut?"} =
             %{conn: context.conn, house: house} |> send_push(push) |> json_response(200)

    refute_received {:action, _action}
  end

  test "failure: Siri names a TV that Home Assistant cannot turn on", context do
    files = %{"home/The Hut/tv.device" => "type: samsung-tv\nentity: media_player.hut_tv"}
    {[home], []} = Files.read(files, nil)
    house = TestHouse.start(context.test, rooms: Plan.all(home))
    off = %{state: "off", attributes: %{"supported_features" => 256}}

    for of <- ~w(media_player remote),
        do: TestHouse.report(house, {:state, of <> ".hut_tv", off})

    push = %{id: "home/the-hut/watch-tv", by: "siri"}

    assert %{"state" => "no_answer", "says" => "Home Assistant cannot turn on TV."} =
             %{conn: context.conn, house: house} |> send_push(push) |> json_response(200)

    refute_received {:action, _action}
  end

  # What Orac makes of the words has its tests in `Orac.Voice.SiriTest`.
  describe "what a person asks of Orac through Siri" do
    @describetag :tmp_dir

    setup %{conn: conn, test: test, tmp_dir: tmp} do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      alarms = TestPuck.start_alarms(tmp)
      talk = "#{System.unique_integer([:positive])}"
      start_chat({:voice, "app-" <> talk}, house: house, alarms: alarms)
      home = [house: house, alarms: alarms, within: :infinity]
      %{conn: conn |> from_the_app() |> merge_assigns(home), talk: talk}
    end

    test "success: the app gets the words of the answer", context do
      answer = ask_later(context, %{words: "Is it dry outside?"})
      answers(asked(), "Yes, it is dry.")
      assert answer |> Task.await() |> json_response(200) == %{"says" => "Yes, it is dry."}
    end

    test "success: a question needs a yes, and the app brings the person's own one", context do
      yes = %{yes: asks_before_the_off(context)}
      assert context |> ask(yes) |> json_response(200) == %{"says" => "The Den off."}
      assert_received {:action, %{service: "remote.turn_off", entity: "remote.the_den"}}
    end

    test "success: it brings their no in the same way", context do
      no = %{no: asks_before_the_off(context)}
      assert context |> ask(no) |> json_response(200) == %{"says" => "Left on."}
      refute_received {:action, _action}
    end

    test "failure: with no answer in time, it says so", context do
      context = update_in(context.conn, &assign(&1, :within, 0))
      says = "That took too long. Some of it may be done already."

      assert context |> ask(%{words: "Is it dry outside?"}) |> json_response(200) ==
               %{"says" => says, "failed" => true}
    end

    # Its house can be at this address too, on the network of that house.
    test "failure: words for another house do nothing in this one", context do
      assert context |> ask(%{house: "another-house", words: "Lamp on"}) |> response(404)
      refute_received {:asked, _claude, _request}
    end

    for {body, status} <- [
          {%{}, 400},
          {%{words: "Lamp on", yes: "Turn off The Den?"}, 400},
          {%{yes: "Turn off The Den?", no: "Turn off The Den?"}, 400},
          {%{words: ["Lamp on"]}, 400},
          {%{words: nil}, 400},
          {%{yes: true}, 400},
          {%{words: "Lamp on", talk: nil}, 400},
          {%{words: "Lamp on", talk: ""}, 400},
          {%{words: "Lamp on", talk: String.duplicate("a", 65)}, 400},
          {%{words: "Lamp on", house: nil}, 404}
        ] do
      @tag body: body, status: status
      test "failure: a body that says something else does nothing: #{inspect(body)}", context do
        assert context |> ask(context.body) |> response(context.status)
        refute_received {:asked, _claude, _request}
      end
    end

    # The words of the question.
    defp asks_before_the_off(context) do
      answer = ask_later(context, %{words: "Turn the den off"})
      calls(asked(), [ChatCase.push("home/the-den", "home/the-den/off")])
      question = "Turn off The Den?"
      answer = answer |> Task.await() |> json_response(200)
      assert answer == %{"says" => question, "asks" => true}
      refute_received {:action, _action}
      question
    end

    defp ask_later(context, asked), do: Task.async(fn -> ask(context, asked) end)

    defp ask(%{conn: conn, talk: talk}, asked) do
      asked = Map.merge(%{house: ThisHouse.about().id, talk: talk}, asked)

      conn
      |> put_req_header("content-type", "application/json")
      |> post(~p"/app/ask", Jason.encode!(asked))
    end
  end

  # A browser cannot send the header for a site from outside, because it first asks Orac if it may.
  describe "a stranger" do
    setup %{conn: conn, test: test},
      do: %{conn: assign(conn, :house, TestHouse.start_with_the_barn(test))}

    test "failure: without the header of the app, nobody gets an answer", %{conn: conn} do
      assert conn |> get(~p"/app/house") |> response(403)
      assert conn |> post(~p"/app/push", %{id: @lamp, by: "hand"}) |> response(403)
      assert conn |> post(~p"/app/ask", %{talk: "1", words: "Lamp on"}) |> response(403)
      refute_received {:action, _action}
    end

    for {method, door} <- [{"GET", "/app/house"}, {"POST", "/app/push"}, {"POST", "/app/ask"}] do
      test "failure: no web site may send that header to #{door}", %{conn: conn} do
        asks = put_req_header(conn, "access-control-request-method", unquote(method))
        answer = options(asks, unquote(door))
        assert response(answer, 404)
        assert get_resp_header(answer, "access-control-allow-origin") == []
      end
    end

    test "failure: a web site from outside pushes nothing, also with the header", %{conn: conn} do
      conn = conn |> from_the_app() |> put_req_header("origin", "https://web-site.example")
      assert conn |> post(~p"/app/push", %{id: @lamp, by: "hand"}) |> response(403)
      refute_received {:action, _action}
    end

    # A web site can point its own name at the address of Orac.
    test "failure: under a name from outside, nobody gets an answer", %{conn: conn} do
      conn = from_the_app(%{conn | host: "web-site.example"})
      assert conn |> get(~p"/app/house") |> response(403)
      assert conn |> post(~p"/app/push", %{id: @lamp, by: "hand"}) |> response(403)
      refute_received {:action, _action}
    end
  end

  describe "a phone that wants the trust of this house" do
    @describetag :tmp_dir
    @describetag :capture_log

    setup %{conn: conn, test: test, tmp_dir: tmp} do
      phones = TestPhones.start(test, tmp)
      anna = %{id: "anna", administrator?: true}
      {:ok, new} = Phones.code(anna, "Anna's iPhone", phones)
      %{conn: conn, phones: phones, id: new.phone, code: new.code}
    end

    test "success: with the code of an administrator, it gets its id on the list", context do
      request = TestPhones.request(context.code)
      assert context |> send_trust(request) |> json_response(200) == %{"phone" => context.id}
      assert [%{name: "Anna's iPhone"}] = Phones.all(context.phones)

      # The first answer can get lost on the Wi-Fi.
      assert context |> send_trust(request) |> json_response(200) == %{"phone" => context.id}
    end

    test "failure: with another code, it is not on the list", context do
      request = TestPhones.request("AAAAAAAAAAAAAAAAAAAAAA")
      assert context |> send_trust(request) |> json_response(403) == %{"error" => "code"}
      assert Phones.all(context.phones) == []
    end

    test "failure: with a code that another phone has used, it hears that", context do
      {:ok, _id} = TestPhones.read(context.code, context.phones)
      request = TestPhones.request(context.code)
      assert context |> send_trust(request) |> json_response(403) == %{"error" => "used"}
    end

    test "failure: with a code of another house, nothing happens here", context do
      request = TestPhone.trust(TestPhone.new(), "another-house", context.code)
      assert context |> send_trust(request) |> response(404)
      assert Phones.all(context.phones) == []
    end

    test "failure: when the disk takes nothing, it can come again", context do
      TestFolder.read_only(context.tmp_dir)
      request = TestPhones.request(context.code)
      assert context |> send_trust(request) |> json_response(503) == %{"error" => "kept"}

      File.chmod!(context.tmp_dir, 0o700)
      assert context |> send_trust(request) |> json_response(200) == %{"phone" => context.id}
    end

    # It has the right code, and only the header is missing.
    test "failure: a web site gets no trust", context do
      request = TestPhones.request(context.code)
      answer = context |> with_phones() |> post(~p"/app/trust", Jason.encode!(request))
      assert response(answer, 403) == "Only the app of Orac asks here.\n"
      assert Phones.all(context.phones) == []
    end
  end

  defp from_the_app(conn), do: put_req_header(conn, "x-orac-app", "1.0")

  defp send_trust(context, request),
    do: context |> with_phones() |> from_the_app() |> post(~p"/app/trust", Jason.encode!(request))

  defp with_phones(%{conn: conn, phones: phones}),
    do: conn |> put_req_header("content-type", "application/json") |> assign(:phones, phones)

  # The keys of each room, by its name.
  defp keys(conn, house) do
    answer = conn |> from_the_app() |> assign(:house, house) |> get(~p"/app/house")
    Map.new(json_response(answer, 200)["rooms"], &{&1["name"], &1["keys"]})
  end

  # A push for this house, unless it names another one. `waits` is longer than any test, so that a slow machine changes no
  # result.
  defp send_push(%{conn: conn, house: house}, push, waits \\ :timer.minutes(1)) do
    push = Map.put_new(push, :house, ThisHouse.about().id)

    conn
    |> from_the_app()
    |> put_req_header("content-type", "application/json")
    |> assign(:house, house)
    |> assign(:waits, waits)
    |> post(~p"/app/push", Jason.encode!(push))
  end

  defp push_later(context, push), do: Task.async(fn -> send_push(context, push) end)

  # Both rooms with a hub are on, and one activity turns them off.
  defp good_night(house) do
    text = "start:\n  - The Den: Off\n  - The Attic: Off"
    TestHouse.change_files(house, &Map.put(&1, "home/activities/good-night.activity", text))
    for room <- ["the-den", "the-attic"], do: TestHouse.runs(house, "home/" <> room, "Watch TV")
  end

  defp away(house, entity),
    do: TestHouse.report(house, {:state, entity, %{state: "unavailable", attributes: %{}}})
end
