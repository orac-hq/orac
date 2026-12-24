defmodule Orac.HomeAssistant.LinkTest do
  use Orac.HouseCase, async: true

  import ExUnit.CaptureLog

  alias Orac.HomeAssistant.Link
  alias Orac.HomeAssistantServer, as: Server
  alias Orac.House.{Keyboard, TypedText}

  @quick [retry: 5, retry_after_refusal: 5]

  describe "the states" do
    test "success: the house hears the state of its own kit, then that Home Assistant is up" do
      connect()
      reports = reports_before_up()
      assert reports["remote.den"] == hub_report("PowerOff")
      assert reports["media_player.den"] == speaker_report(30)
      assert Enum.sort(Map.keys(reports)) == Enum.sort(den().entities)
    end

    test "success: the house hears a change, and only of its own kit" do
      session = connect_and_wait()
      Server.push(session, Server.changed("sun.sun", %{state: "below_horizon", attributes: %{}}))
      Server.push(session, Server.changed("remote.den", hub_report("Watch TV", "Watch TV")))
      report = hub_report("Watch TV", "Watch TV")
      assert_receive {:home_assistant, {:state, "remote.den", ^report}}
      refute_received {:home_assistant, {:state, "sun.sun", _report}}
    end

    # A speaker that turns to its television shows that the television came on. The rest can hold a token.
    test "success: the log has each change, with the television of a speaker, and no more of it" do
      Logger.put_module_level(Link, :debug)
      on_exit(fn -> Logger.delete_module_level(Link) end)
      report = television_report(30)
      picture = "/api/media_player_proxy/media_player.den?token=a.token"

      log =
        capture_log([level: :debug], fn ->
          session = connect_and_wait()

          for source <- ["TV", "Radio"] do
            more = %{"source" => source, "entity_picture" => picture}
            report = %{report | attributes: Map.merge(report.attributes, more)}
            Server.push(session, Server.changed(speaker(), report))
            assert_receive {:home_assistant, {:state, _speaker, ^report}}
          end
        end)

      assert log =~ "From Home Assistant: media_player.den playing (TV)\n"
      assert log =~ "From Home Assistant: media_player.den playing\n"
      refute log =~ "a.token"
      refute log =~ "Radio"
    end

    test "failure: the house hears what Home Assistant does not have yet, and the log names it" do
      log =
        capture_log(fn ->
          connect(states: [state(remote(), hub_report("PowerOff"))])
          reports = reports_before_up()
          assert %{"media_player.den" => :missing, "remote.den" => %{state: "off"}} = reports
        end)

      assert log =~ "Home Assistant does not have media_player.den, or not yet"
      refute log =~ "does not have remote.den"
    end
  end

  describe "the id of an entity" do
    @describetag :capture_log

    test "success: it can have other words in front, for what comes and for what goes" do
      connect(states: [state("remote.downstairs_den", hub_report("Watch TV"))])
      assert_receive {:session, _session}
      assert %{"remote.den" => %{state: "on"}} = reports_before_up()

      Link.send_action(link(), %{service: "remote.turn_off", entity: "remote.den", data: %{}})
      assert_receive {:asked, %{"target" => %{"entity_id" => "remote.downstairs_den"}}}
    end

    test "success: a device that somebody adds later is found, also when it then gets another id" do
      session = connect_and_wait(states: [])

      Server.change(session, "remote.den", hub_report("PowerOff"))
      assert_receive {:home_assistant, {:state, "remote.den", %{state: "off"}}}

      Server.change(session, "remote.den", nil)
      Server.change(session, "remote.upstairs_den", hub_report("Watch TV"))
      assert_receive {:home_assistant, {:state, "remote.den", %{state: "on"}}}

      Link.send_action(link(), %{service: "remote.turn_off", entity: "remote.den", data: %{}})
      assert_receive {:asked, %{"target" => %{"entity_id" => "remote.upstairs_den"}}}
      refute_received {:home_assistant, :up}
    end

    test "failure: the house hears of an entity that Home Assistant has no more" do
      session = connect_and_wait()
      Server.change(session, "remote.den", nil)
      assert_receive {:home_assistant, {:missing, "remote.den"}}
      action = %{service: "remote.turn_off", entity: "remote.den", data: %{}}
      Link.send_action(link(), action)
      assert_receive {:home_assistant, {:refused, ^action, :no_answer}}
    end

    test "failure: with two that fit, the link uses none, whatever they report" do
      log =
        capture_log(fn ->
          session = connect_and_wait(states: [state("remote.a_den", hub_report("PowerOff"))])
          Server.change(session, "remote.b_den", hub_report("PowerOff"))
          assert_receive {:home_assistant, {:missing, "remote.den"}}
          Server.change(session, "remote.b_den", hub_report("Watch TV"))
          Server.change(session, "remote.den", hub_report("Watch Films"))
          films = hub_report("Watch Films")
          assert_receive {:home_assistant, {:state, "remote.den", %{state: "on"} = report}}
          assert report == films
        end)

      assert log =~ "more than one entity for remote.den: remote.a_den, remote.b_den"
    end
  end

  describe "an action" do
    test "success: it goes out as a call for that entity" do
      connect_and_wait()

      Link.send_action(link(), %{
        service: "remote.send_command",
        entity: "remote.den",
        data: %{device: "Player", command: "OK", delay_secs: 0}
      })

      assert_receive {:asked, call}
      assert %{"domain" => "remote", "service" => "send_command"} = call
      assert call["target"] == %{"entity_id" => "remote.den"}
      assert call["service_data"] == %{"device" => "Player", "command" => "OK", "delay_secs" => 0}
    end

    test "success: the house hears that Home Assistant is done with it" do
      connect_and_wait()
      action = %{service: "remote.turn_off", entity: "remote.den", data: %{}}
      Link.send_action(link(), action)
      assert_receive {:home_assistant, {:done, ^action}}
    end

    test "failure: the house hears why Home Assistant refused it" do
      connect_and_wait()
      action = %{service: "media_player.break", entity: "media_player.den", data: %{}}
      Link.send_action(link(), action)
      assert_receive {:home_assistant, {:refused, ^action, "The speaker does not answer"}}
    end

    test "failure: it hears which words come from an error that Home Assistant did not expect" do
      connect_and_wait()
      action = %{service: "remote.crash", entity: "remote.den", data: %{}}
      Link.send_action(link(), action)
      assert_receive {:home_assistant, {:refused, ^action, {:unexpected, "readexactly() called"}}}
    end

    test "failure: it is refused at once while there is no link, and not sent later" do
      token = start_supervised!({Agent, fn -> {:error, :no_token} end})

      capture_log(fn ->
        connect(token: fn -> Agent.get(token, & &1) end)
        action = %{service: "remote.turn_off", entity: "remote.den", data: %{}}
        Link.send_action(link(), action)
        assert_receive {:home_assistant, {:refused, ^action, :no_answer}}
      end)

      Agent.update(token, fn _none -> {:ok, Server.token()} end)
      assert_receive {:home_assistant, :up}
      refute_received {:asked, _call}
    end
  end

  # Home Assistant knows an Apple TV by its entry for this, and it refuses an action that names an entity too.
  describe "a typed text" do
    @describetag :capture_log

    test "success: for an Apple TV it goes to the entry of that one, and to no entity" do
      snug_with(entry: "the entry of the Apple TV")
      text = type_on_the_apple_tv()
      assert_receive {:asked, call}

      assert Map.delete(call, "id") == %{
               "type" => "call_service",
               "domain" => "apple_tv",
               "service" => "set_keyboard_text",
               "service_data" => %{
                 "config_entry_id" => "the entry of the Apple TV",
                 "text" => "the news"
               }
             }

      assert_receive {:home_assistant, {:done, ^text}}
    end

    test "success: so it does when the entity has other words in front of its name" do
      snug_with(id: "remote.upstairs_snug_apple_tv", entry: "the entry upstairs")
      type_on_the_apple_tv()
      assert_receive {:asked, %{"service_data" => %{"config_entry_id" => "the entry upstairs"}}}
    end

    test "success: a Roku gets the letters as a command for its remote" do
      states = for {id, report} <- snug_reports(:roku, "idle"), do: state(id, report)
      connect_and_wait(states: states, plans: [snug([:roku])])
      Link.send_action(link(), Keyboard.type(way(:roku), typed("the news")))
      assert_receive {:asked, call}
      assert %{"domain" => "remote", "service" => "send_command"} = call
      assert call["target"] == %{"entity_id" => "remote.snug_roku"}
      assert call["service_data"] == %{"command" => "Lit_the news", "delay_secs" => 0}
    end

    test "success: it gets the keys that take the last text away in front of them, all in one action" do
      states = for {id, report} <- snug_reports(:roku, "idle"), do: state(id, report)
      connect_and_wait(states: states, plans: [snug([:roku])])
      text = :roku |> way() |> Keyboard.type(typed("the news")) |> Keyboard.in_place(2)
      Link.send_action(link(), text)
      assert_receive {:asked, call}
      assert call["service_data"]["command"] == ["backspace", "backspace", "Lit_the news"]
      assert_receive {:home_assistant, {:done, ^text}}
    end

    test "failure: an Apple TV that is not in the registry gets nothing, and the house hears why" do
      snug_with([])
      assert refused() == "Entity not found"
    end

    test "failure: neither does one with no entry" do
      snug_with(entry: nil)
      assert refused() == "Its device has no entry in Home Assistant"
    end

    test "invariant: the log has each step of it, and none of the text" do
      Logger.put_module_level(Link, :debug)
      on_exit(fn -> Logger.delete_module_level(Link) end)

      log =
        capture_log([level: :debug], fn ->
          snug_with(entry: "the entry of the Apple TV")
          text = type_on_the_apple_tv()
          assert_receive {:home_assistant, {:done, ^text}}
        end)

      for step <- ["To Home Assistant", "Home Assistant did"],
          do: assert(log =~ "#{step}: apple_tv.set_keyboard_text remote.snug_apple_tv %{text: ")

      refute log =~ "the news"
    end

    # The Snug has an Apple TV, and `registry` is what Home Assistant knows of its remote beside the state.
    defp snug_with(registry) do
      {id, registry} = Keyword.pop(registry, :id, "remote.snug_apple_tv")
      remote = Map.merge(state(id, %{state: "on", attributes: %{}}), Map.new(registry))
      connect_and_wait(states: [remote], plans: [snug([:apple_tv])])
    end

    defp type_on_the_apple_tv do
      text = Keyboard.type(way(:apple_tv), typed("the news"))
      Link.send_action(link(), text)
      text
    end

    # Why the text did not go out.
    defp refused do
      text = type_on_the_apple_tv()
      assert_receive {:home_assistant, {:refused, ^text, why}}
      refute_received {:asked, _call}
      why
    end

    defp way(kind) do
      [{_activity, way}] = Map.to_list(snug([kind]).keyboards)
      way
    end

    defp typed(text) do
      {:ok, typed} = TypedText.new(text)
      typed
    end
  end

  describe "the link" do
    test "success: it comes back by itself after Home Assistant went away" do
      capture_log(fn ->
        session = connect_and_wait()
        Server.close(session)
        assert_receive {:home_assistant, :down}
        assert_receive {:session, _another_session}
        assert_receive {:home_assistant, :up}
      end)
    end

    test "success: it notices a Home Assistant that hangs, and connects again" do
      capture_log(fn ->
        session = connect_and_wait(clock: clock())
        Server.hang(session)
        let_time_pass(:ping)
        refute_received {:home_assistant, :down}
        let_time_pass(:ping)
        assert_receive {:home_assistant, :down}
        let_time_pass(:connect)
        assert_receive {:home_assistant, :up}
      end)
    end

    test "invariant: it stays up while Home Assistant answers the pings" do
      session = connect_and_wait(clock: clock())

      for level <- 31..33 do
        let_time_pass(:ping)
        assert_receive :pinged
        # The server says this after its answer, so the link has the answer by then.
        report = speaker_report(level)
        Server.push(session, Server.changed(speaker(), report))
        assert_receive {:home_assistant, {:state, _speaker, ^report}}
      end

      refute_received {:home_assistant, :down}
    end

    test "invariant: it asks for a token each day, because Home Assistant takes an unused login away" do
      test = self()

      token = fn ->
        send(test, :asked_for_a_token)
        {:ok, Server.token()}
      end

      connect_and_wait(clock: clock(), token: token)
      for _time <- 1..2, do: assert_received(:asked_for_a_token)
      refute_received :asked_for_a_token

      for _day <- 1..3 do
        let_time_pass(:new_token)
        assert_receive :asked_for_a_token
      end

      refute_received {:home_assistant, :down}
    end

    test "failure: a wrong token never counts as up, and never shows in the log" do
      log =
        capture_log(fn ->
          connect(token: fn -> {:ok, "a.wrong.token"} end)
          assert_receive :refused_a_token
          assert_receive :refused_a_token
        end)

      refute_received {:home_assistant, :up}
      assert log =~ "Invalid access token or password"
      refute log =~ "a.wrong.token"
    end

    test "invariant: it waits longer after a refused sign-in, because Home Assistant counts those" do
      capture_log(fn ->
        timing = [retry: 1, retry_after_refusal: 10_000]
        connect(token: fn -> {:ok, "a.wrong.token"} end, timing: timing)
        assert_receive :refused_a_token
        refute_receive :refused_a_token, 100
      end)
    end

    test "invariant: it says once why there is no link, however often it tries" do
      log =
        capture_log(fn ->
          test = self()

          connect(
            token: fn ->
              send(test, :read_the_token)
              {:error, :no_token}
            end
          )

          for _try <- 1..3, do: assert_receive(:read_the_token)
        end)

      assert [_before, _after] = String.split(log, "nobody has signed in there")
    end
  end

  test "success: a push and a key reach Home Assistant, and its answer reaches the screens", %{
    test: house
  } do
    start_supervised!({House.Server, name: house, plans: [den()], link: {Link, link()}})
    :ok = House.subscribe(house)
    connect(owner: house)
    assert_receive {:session, session}
    assert_receive {:rooms, [%{answering?: true, remote: nil, volume: %{level: 30}}]}

    assert House.push("the_den", "watch_films", house) == :ok

    assert_receive {:asked,
                    %{"service" => "turn_on", "service_data" => %{"activity" => "Watch Films"}}}

    Server.push(session, Server.changed(remote(), hub_report("Watch Films")))
    assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :on}}]}

    assert House.press("the_den", :volume_up, house) == :ok

    assert_receive {:asked,
                    %{"service" => "volume_set", "service_data" => %{"volume_level" => 0.32}}}

    Server.push(session, Server.changed(speaker(), speaker_report(32)))
    assert_receive {:rooms, [%{volume: %{level: 32}}]}
  end

  defp connect_and_wait(opts \\ []) do
    connect(opts)
    assert_receive {:session, session}
    assert_receive {:home_assistant, :up}
    session
  end

  defp connect(opts \\ []) do
    states = [
      state(remote(), hub_report("PowerOff")),
      state(speaker(), speaker_report(30)),
      state("light.den", %{state: "off", attributes: %{}}),
      state("scene.night", %{state: "unknown", attributes: %{}}),
      state("sun.sun", %{state: "above_horizon", attributes: %{}})
    ]

    url = Server.start(Keyword.get(opts, :states, states))
    token = Keyword.get(opts, :token, fn -> {:ok, Server.token()} end)
    timing = Keyword.get(opts, :timing, @quick)
    owner = Keyword.get(opts, :owner, self())
    plans = Keyword.get(opts, :plans, [den()])
    link = [name: link(), owner: owner, plans: plans, url: url, token: token, timing: timing]
    start_supervised!({Link, link ++ Keyword.take(opts, [:clock])})
  end

  # With this clock, time passes only when the test says so.
  defp clock do
    test = self()
    fn message, _time -> send(test, {:timer, message}) end
  end

  # Until this timer of the link ends.
  defp let_time_pass(until) do
    assert_receive {:timer, message} when message == until when elem(message, 0) == until
    link() |> GenServer.whereis() |> send(message)
  end

  # Takes the events in the order in which they came.
  defp reports_before_up(reports \\ %{}) do
    assert_receive {:home_assistant, event}

    case event do
      {:state, entity, report} -> reports_before_up(Map.put(reports, entity, report))
      {:missing, entity} -> reports_before_up(Map.put(reports, entity, :missing))
      :up -> reports
    end
  end

  # Each test has its own process, so the name of the link follows from it.
  defp link, do: {:global, {__MODULE__, self()}}

  defp state(entity, report), do: Map.put(report, :entity_id, entity)
end
