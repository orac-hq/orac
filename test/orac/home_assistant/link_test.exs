defmodule Orac.HomeAssistant.LinkTest do
  use Orac.HouseCase, async: true

  import ExUnit.CaptureLog
  import Orac.TestEngines, only: [assistant: 2]

  alias Orac.HomeAssistant
  alias Orac.HomeAssistant.{Inventory, Link}
  alias Orac.HomeAssistantServer, as: Server
  alias Orac.House.{Keyboard, Plan}
  alias Orac.{TestPuck, Weather}

  @quick [retry: 5, retry_after_refusal: 5]

  describe "the states" do
    test "success: the house hears the state of its own kit, then that Home Assistant is up" do
      connect()
      reports = reports_before_up()
      assert reports["remote.den"] == heard(hub_report("PowerOff"))
      assert reports["media_player.den"] == heard(speaker_report(30))
      assert Enum.sort(Map.keys(reports)) == Enum.sort(den().entities)
    end

    test "success: the house hears a change, and only of its own kit" do
      session = connect_and_wait()
      Server.change(session, "sun.sun", %{state: "below_horizon", attributes: %{}})
      Server.change(session, "remote.den", hub_report("Watch TV", "Watch TV"))
      heard = heard(hub_report("Watch TV", "Watch TV"))
      assert_receive {:home_assistant, {:state, "remote.den", ^heard}}
      refute_received {:home_assistant, {:state, "sun.sun", _report}}
    end

    # Home Assistant writes each moment with its own time zone, and it can leave one out.
    test "success: the house hears since when a thing is in its state" do
      report = Map.put(hub_report("PowerOff"), :last_changed, "2026-02-03T20:30:00.123456+01:00")
      connect(states: [state(remote(), report)])
      assert %{"remote.den" => %{since: ~U[2026-02-03 19:30:00.123456Z]}} = reports_before_up()
      assert_received {:session, session}

      for {changed, since} <- [
            {"2026-02-03T21:00:00+00:00", ~U[2026-02-03 21:00:00Z]},
            {"a moment ago", nil},
            {nil, nil}
          ] do
        report = Map.put(hub_report("PowerOff"), :last_changed, changed)
        Server.change(session, "remote.den", report)
        assert_receive {:home_assistant, {:state, "remote.den", %{since: ^since}}}
      end
    end

    # A speaker that turns to its television shows that the television came on. The rest can hold a token.
    test "success: the log has each change, with the television of a speaker, and no more of it" do
      log_from(Link, :debug)
      report = television_report(30)
      picture = "/api/media_player_proxy/media_player.den?token=a.token"

      log =
        capture_log([level: :debug], fn ->
          session = connect_and_wait()

          for source <- ["TV", "Radio"] do
            more = %{"source" => source, "entity_picture" => picture}
            attributes = Map.merge(report.attributes, more)
            Server.change(session, speaker(), %{report | attributes: attributes})
            assert_receive {:home_assistant, {:state, _speaker, %{attributes: ^attributes}}}
          end
        end)

      assert log =~ "From Home Assistant: media_player.den playing (TV)\n"
      assert log =~ "From Home Assistant: media_player.den playing\n"
      refute log =~ "a.token"
      refute log =~ "Radio"
    end

    # That would say when somebody spoke, and for how long.
    test "success: the house hears what the voice device of a room does, and no log has it" do
      log_from(Link, :debug)
      device = TestPuck.device(%{room: "home/the-den", satellite: "assist_satellite.den"})
      idle = state("assist_satellite.den", %{state: "idle", attributes: %{}})

      log =
        capture_log([level: :debug], fn ->
          session = connect_and_wait(plans: Plan.with_voice([den()], [device]), states: [idle])
          Server.change(session, "assist_satellite.den", %{state: "listening", attributes: %{}})

          assert_receive {:home_assistant,
                          {:state, "assist_satellite.den", %{state: "listening"}}}
        end)

      refute log =~ "assist_satellite.den"
      refute log =~ "listening"
    end

    test "failure: the house hears what Home Assistant does not have yet, and the log names it" do
      log_from(Link, :info)

      log =
        capture_log([level: :info], fn ->
          connect(states: [state(remote(), hub_report("PowerOff"))])
          reports = reports_before_up()
          assert %{"media_player.den" => :missing, "remote.den" => %{state: "off"}} = reports
        end)

      assert log =~ "Home Assistant does not have media_player.den, or not yet"
      refute log =~ "does not have remote.den"
    end
  end

  describe "an entity" do
    @describetag :capture_log

    test "success: one that somebody adds later is there from its first report on, and it takes an action" do
      session = connect_and_wait(states: [])
      Server.change(session, "remote.den", hub_report("PowerOff"))
      assert_receive {:home_assistant, {:state, "remote.den", %{state: "off"}}}
      Link.send_action(link(), %{service: "remote.turn_off", entity: "remote.den", data: %{}})
      assert_receive {:asked, %{"target" => %{"entity_id" => "remote.den"}}}
      refute_received {:home_assistant, :up}
    end

    test "failure: the house hears of one that Home Assistant has no more" do
      session = connect_and_wait()
      Server.change(session, "remote.den", nil)
      assert_receive {:home_assistant, {:missing, "remote.den"}}
      action = %{service: "remote.turn_off", entity: "remote.den", data: %{}}
      Link.send_action(link(), action)
      assert_receive {:home_assistant, {:refused, ^action, :no_answer}}
    end

    # The test gives each new link the states of its start.
    test "failure: one that has gone while there was no link takes no action" do
      session = connect_and_wait(states: [])
      Server.change(session, "remote.den", hub_report("PowerOff"))
      assert_receive {:home_assistant, {:state, "remote.den", %{state: "off"}}}
      Server.close(session)
      assert_receive {:home_assistant, :up}
      action = %{service: "remote.turn_off", entity: "remote.den", data: %{}}
      Link.send_action(link(), action)
      assert_receive {:home_assistant, {:refused, ^action, :no_answer}}
    end

    test "invariant: one with a longer id is another one" do
      connect(states: [state("remote.downstairs_den", hub_report("Watch TV"))])
      assert %{"remote.den" => :missing} = reports_before_up()
    end
  end

  # The files of a house can name each of them, so the house needs all.
  describe "the names" do
    test "success: with the states, the house hears the name of each entity, also of one that no room has" do
      sun = state("sun.sun", %{state: "above_horizon", attributes: %{"friendly_name" => "Sun"}})
      connect_and_wait(states: [sun, state(remote(), hub_report("PowerOff"))])
      assert names() == %{"sun.sun" => "Sun", "remote.den" => "den"}
    end

    test "invariant: each one is one line, and it says something" do
      names = %{"light.one" => "One\nTwo", "light.desk_lamp" => " \n", "light.long" => 7}
      connect_and_wait(states: for({entity, name} <- names, do: state(entity, lamp(name))))

      assert names() == %{
               "light.one" => "One Two",
               "light.desk_lamp" => "desk lamp",
               "light.long" => "long"
             }
    end

    test "success: some that come one after the other reach the house a moment later, all together" do
      session = connect_and_wait(states: [], clock: clock())
      assert names() == %{}
      for name <- ["One", "Two"], do: Server.change(session, "light.#{name}", lamp(name))
      heard_all(session)
      refute_received {:home_assistant, {:names, _names}}
      let_time_pass(:names)
      assert names() == %{"light.One" => "One", "light.Two" => "Two", "media_player.den" => "den"}
      refute_received {:timer, :names}
    end

    test "success: it hears of another name, and of one that is gone" do
      states = for name <- ["One", "Two"], do: state("light.#{name}", lamp(name))
      session = connect_and_wait(states: states, clock: clock())
      assert names() == %{"light.One" => "One", "light.Two" => "Two"}
      Server.change(session, "light.One", lamp("The First"))
      Server.change(session, "light.Two", nil)
      heard_all(session)
      let_time_pass(:names)
      assert names() == %{"light.One" => "The First", "media_player.den" => "den"}
    end

    test "invariant: a change of the state alone brings none" do
      states = [state("light.One", lamp("One")), state(speaker(), speaker_report(20))]
      session = connect_and_wait(states: states, clock: clock())
      Server.change(session, "light.One", %{lamp("One") | state: "off"})
      heard_all(session)
      refute_received {:timer, :names}
    end

    # After a start of Home Assistant, some devices are there a minute later than others.
    test "invariant: an entity keeps its name when Home Assistant comes back without it" do
      session = connect_and_wait(states: [], timing: [names: 0] ++ @quick)
      assert names() == %{}
      Server.change(session, "light.One", lamp("One"))
      assert names() == %{"light.One" => "One"}
      Server.close(session)
      assert_receive {:home_assistant, :up}
      assert names() == %{"light.One" => "One"}
    end

    defp names do
      assert_receive {:home_assistant, {:names, names}}
      names
    end
  end

  describe "the areas and the things in them" do
    @describetag :capture_log

    @loft %{"area_id" => "loft", "name" => "Loft"}
    @stairs %{"area_id" => "stairs", "name" => "Stairs"}
    @lamp %{"id" => "1", "entity_id" => "light.lamp", "platform" => "hue", "area_id" => "loft"}

    test "success: soon after it is up, the house hears of each, with the name of each thing" do
      connect_and_wait(
        states: [state("light.lamp", lamp("Lamp"))],
        lists: lists([@loft], [@lamp])
      )

      assert %Inventory{areas: [%{id: "loft", name: "Loft"}], things: [lamp]} = inventory()
      assert %{entity: "light.lamp", name: "Lamp", area: "loft", integration: "hue"} = lamp
    end

    test "success: it hears once of several changes that come one after the other" do
      session = connect_and_wait(lists: lists([@loft], [@lamp]), clock: clock())
      assert %{areas: [_loft], things: [_lamp]} = inventory()
      moved = %{@lamp | "area_id" => "stairs"}

      Server.change_list(session, "area", [@loft, @stairs], %{action: "create", area_id: "stairs"})

      Server.change_list(session, "entity", [moved], %{action: "update", entity_id: "light.lamp"})
      heard_all(session)
      refute_received {:home_assistant, {:inventory, _inventory}}
      let_time_pass(:lists)
      assert %{areas: [_loft, %{id: "stairs"}], things: [%{area: "stairs"}]} = inventory()
      refute_received {:timer, :lists}
    end

    test "invariant: another name of a thing that is in none of these lists changes nothing here" do
      session = connect_and_wait(lists: lists([@loft], [@lamp]), timing: [names: 0] ++ @quick)
      assert %{things: [%{entity: "light.lamp"}]} = inventory()
      Server.change(session, "light.den", lamp("Lantern"))
      assert_receive {:home_assistant, {:names, %{"light.den" => "Lantern"}}}
      heard_all(session)
      refute_received {:home_assistant, {:inventory, _inventory}}
    end

    # A thing with no area of its own is where its device is, and then only the list of the devices changes.
    test "success: it hears that somebody gives a device another room" do
      device = %{"id" => "lamp", "area_id" => "loft"}
      lamp = Map.merge(@lamp, %{"area_id" => nil, "device_id" => "lamp"})
      lists = Map.put(lists([@loft, @stairs], [lamp]), "device", [device])
      session = connect_and_wait(lists: lists, clock: clock())
      assert %{things: [%{area: "loft"}]} = inventory()

      told = %{action: "update", device_id: "lamp"}
      Server.change_list(session, "device", [%{device | "area_id" => "stairs"}], told)
      let_time_pass(:lists)
      assert %{things: [%{area: "stairs"}]} = inventory()
    end

    test "success: it hears of another name" do
      states = [state("light.lamp", lamp("Lamp"))]
      session = connect_and_wait(states: states, lists: lists([], [@lamp]), clock: clock())
      assert %{asked: asked, things: [%{name: "Lamp"}]} = inventory()
      Server.change(session, "light.lamp", lamp("Big Lamp"))
      heard_all(session)
      let_time_pass(:names)
      assert %{asked: ^asked, things: [%{name: "Big Lamp"}]} = inventory()
    end

    # A Roku TV and a Roku stick have the same integration, and only one of them is a TV.
    test "success: a thing has its class, and neither class nor name before its device is there" do
      tv = %{state: "on", attributes: %{"friendly_name" => "TV", "device_class" => "tv"}}
      waits = %{state: "unavailable", attributes: Map.put(tv.attributes, "restored", true)}
      things = [%{@lamp | "entity_id" => "media_player.tv"}]
      options = [states: [state("media_player.tv", waits)], lists: lists([], things)]
      session = connect_and_wait(options ++ [clock: clock()])
      assert %{things: [%{name: nil, class: nil}]} = inventory()
      Server.change(session, "media_player.tv", tv)
      heard_all(session)
      let_time_pass(:names)
      assert %{things: [%{name: "TV", class: "tv"}]} = inventory()

      # Home Assistant starts again, and the TV was there already.
      Server.change(session, "media_player.tv", waits)
      heard_all(session)
      refute_received {:timer, :names}
    end

    test "success: it hears the inputs of an LG TV, and they stay while the TV says none" do
      lg = [%{@lamp | "entity_id" => "media_player.tv", "platform" => "webostv"}]
      tv = fn state, inputs -> %{state: state, attributes: %{"source_list" => inputs}} end
      options = [states: [state("media_player.tv", tv.("off", []))], lists: lists([], lg)]
      session = connect_and_wait(options ++ [clock: clock()])
      assert %{things: [%{inputs: nil}]} = inventory()

      Server.change(session, "media_player.tv", tv.("on", ["HDMI 1", "Live TV"]))
      heard_all(session)
      let_time_pass(:names)
      assert %{things: [%{inputs: ["HDMI 1", "Live TV"]}]} = inventory()

      for says <- [tv.("off", []), %{state: "unavailable", attributes: %{}}],
          do: Server.change(session, "media_player.tv", says)

      heard_all(session)
      refute_received {:timer, :names}
    end

    # Orac can have changed something in Home Assistant after it asked. So the house has to know which news are older.
    test "invariant: they come with the time of the question, also when nothing else is new, and from a new link" do
      session = connect_and_wait(lists: lists([@loft], [@lamp]), timing: [lists: 0] ++ @quick)
      %{asked: first} = lists = inventory()
      changed = System.monotonic_time()
      assert first <= changed

      told = %{action: "update", area_id: "loft"}
      Server.change_list(session, "area", [Map.put(@loft, "icon", "mdi:sofa")], told)
      %{asked: second} = again = inventory()
      assert again == %{lists | asked: second}
      assert second >= changed

      closed = System.monotonic_time()
      Server.close(session)
      %{asked: third} = again = inventory()
      assert again == %{lists | asked: third}
      assert third >= closed
    end

    test "success: an area that a person removes there is named once, and one that is only missing is not" do
      session = connect_and_wait(lists: lists([@loft, @stairs], []), clock: clock())
      assert %{areas: [_loft, _stairs], removed: []} = inventory()

      Server.hold_lists(session)
      Server.change_list(session, "area", [@loft, @stairs], %{action: "reorder", area_id: nil})
      let_time_pass(:lists)
      Server.change_list(session, "area", [@loft], %{action: "remove", area_id: "stairs"})
      Server.answer_lists(session)
      let_time_pass(:lists)
      assert %{areas: [%{id: "loft"}], removed: ["stairs"]} = inventory()

      Server.change_list(session, "area", [], %{action: "update", area_id: "loft"})
      let_time_pass(:lists)
      assert %{areas: [], removed: []} = inventory()
    end

    test "success: a thing that somebody removes there is named once, and one that is only missing is not" do
      fan = %{@lamp | "id" => "fan", "entity_id" => "switch.fan"}
      session = connect_and_wait(lists: lists([@loft], [@lamp, fan]), clock: clock())
      assert %{things: [_lamp, _fan], removed: []} = inventory()

      gone = %{action: "remove", entity_id: "switch.fan"}
      Server.change_list(session, "entity", [@lamp], gone)
      let_time_pass(:lists)
      assert %{things: [%{entity: "light.lamp"}], removed: ["switch.fan"]} = inventory()

      Server.change_list(session, "entity", [], %{action: "update", entity_id: "light.lamp"})
      let_time_pass(:lists)
      assert %{things: [], removed: []} = inventory()
    end

    # Else one inventory could have the areas of today and the things of yesterday.
    test "invariant: an answer that comes too late does not count" do
      session = connect_and_wait(lists: lists([@loft, @stairs], [@lamp]), clock: clock())
      assert %{things: [%{area: "loft"}]} = inventory()
      Server.hold_lists(session)

      for area <- ["stairs", nil] do
        moved = [%{@lamp | "area_id" => area}]
        Server.change_list(session, "entity", moved, %{action: "update", entity_id: "light.lamp"})
        heard_all(session)
        let_time_pass(:lists)
        # The first of these is for the question at the start.
        assert_receive {:asked_for, "entity"}
      end

      assert_receive {:asked_for, "entity"}

      Server.answer_lists(session)
      assert %{things: [%{area: nil}]} = inventory()
      refute_received {:home_assistant, {:inventory, _inventory}}
    end

    test "failure: when Home Assistant does not give them, what the house heard before still counts" do
      log =
        capture_log(fn ->
          session = connect_and_wait(lists: lists([@loft], [@lamp]), timing: [lists: 0] ++ @quick)
          assert %{areas: [_loft]} = inventory()
          Server.refuse_lists(session)
          Server.tell(session, "area_registry_updated", %{})
          for _twice <- 1..2, do: assert_receive({:asked_for, "entity"})
          # The link hears these answers before the one for this action.
          action = %{service: "light.turn_on", entity: "light.den", data: %{}}
          Link.send_action(link(), action)
          assert_receive {:home_assistant, {:done, ^action}}
        end)

      assert log =~ "Home Assistant refused to list its areas: \"Unknown command.\""
      refute_received {:home_assistant, {:inventory, _inventory}}
      refute_received {:home_assistant, :down}
    end

    defp lists(areas, entities), do: %{"area" => areas, "entity" => entities}
  end

  describe "the country, the time zone and the language" do
    @describetag :capture_log

    test "success: soon after it is up, the house hears them, and nothing else of the settings" do
      connect_and_wait()
      assert_receive {:home_assistant, {:region, region}}
      assert region == %{country: "GB", time_zone: "Europe/London", language: "en"}
    end

    test "success: it hears when somebody changes them, also that there is no country" do
      session = connect_and_wait()
      assert_receive {:home_assistant, {:region, %{country: "GB"}}}

      Server.change_settings(session, %{
        "country" => nil,
        "time_zone" => "Asia/Tokyo",
        "language" => "ja"
      })

      assert_receive {:home_assistant, {:region, region}}
      assert region == %{country: nil, time_zone: "Asia/Tokyo", language: "ja"}
    end

    test "failure: when Home Assistant does not say them, the log says so" do
      log =
        capture_log(fn ->
          connect_and_wait(lists: %{"settings" => :refused})
          has_answers()
        end)

      assert log =~ "Home Assistant does not say in which country it is:"
      assert log =~ "Unknown error"
      refute_received {:home_assistant, {:region, _region}}
    end

    test "invariant: the log has nothing of these settings" do
      log_from(Link, :debug)

      log =
        capture_log([level: :debug], fn ->
          connect_and_wait()
          has_answers()
        end)

      assert_received {:home_assistant, {:region, _region}}
      for word <- ["Lamp Street", "Europe/London", "latitude"], do: refute(log =~ word)
    end

    # The answers come in the order of the questions, so the link has those to its own ones by then.
    defp has_answers,
      do: {:ok, _area} = Link.ask(link(), "config/area_registry/create", %{name: "Attic"})
  end

  describe "the voice assistants" do
    @describetag :capture_log
    @assistant assistant("den", "stt.whisper")

    test "success: who follows them hears of all that are there, and of each change" do
      follow_assistants()
      session = connect_and_wait(lists: %{"assistants" => [@assistant]})
      assert_receive {:assistants, [{"added", @assistant}]}
      other = %{@assistant | "stt_engine" => "stt.orac"}
      Server.change_assistant(session, "updated", other)
      assert_receive {:assistants, [{"updated", ^other}]}
    end

    # Home Assistant loads one thing after the other when it starts, and it fills in for the others.
    test "success: they hear when Home Assistant has loaded or lost something that these use, and not each time that somebody speaks" do
      follow_assistants()
      not_there = %{state: "unavailable", attributes: %{"restored" => true}}
      session = connect_and_wait(states: [state("stt.whisper", not_there)])
      assert heard_of(session) == [[]]

      for {report, heard} <- [
            {%{state: "unknown", attributes: %{}}, [[]]},
            {%{state: "2031-02-28T10:00:00+00:00", attributes: %{}}, []},
            {not_there, [[]]},
            {nil, []}
          ] do
        Server.change(session, "stt.whisper", report)
        assert {report, heard_of(session)} == {report, heard}
      end

      for {entity, heard} <- [{"conversation.orac", [[]]}, {"light.lamp", []}] do
        Server.change(session, entity, %{state: "unknown", attributes: %{}})
        assert {entity, heard_of(session)} == {entity, heard}
      end
    end

    # It answers some questions before it has loaded them. In some homes it never has any.
    test "success: while Home Assistant refuses them, the link asks again, and the log says nothing" do
      follow_assistants()

      log =
        capture_log(fn ->
          session = connect_and_wait(lists: %{"assistants" => :refused}, clock: clock())
          assert_receive {:timer, {:assistants, _socket} = again}
          Server.load_assistants(session, [@assistant])
          link() |> GenServer.whereis() |> send(again)
          assert_receive {:assistants, [{"added", @assistant}]}
        end)

      # Another test can write its own lines at the same time, so only the words of this refusal count.
      refute log =~ "Unknown command"
    end

    defp follow_assistants,
      do: Phoenix.PubSub.subscribe(Orac.PubSub, HomeAssistant.assistants_topic(link()))

    # All that came until now.
    defp heard_of(session) do
      Server.change_assistant(session, "updated", @assistant)
      heard_until([{"updated", @assistant}])
    end

    defp heard_until(last) do
      assert_receive {:assistants, changes}
      if changes == last, do: [], else: [changes | heard_until(last)]
    end
  end

  test "success: Orac reads the weather through the link" do
    now = %{state: "rainy", attributes: %{"temperature" => 7, "supported_features" => 2}}
    connect_and_wait(states: [state("weather.lamp_street_7", now)])

    assert Weather.read(&Link.ask(link(), &1, &2)) ==
             {:ok,
              %Weather{
                now: %{sky: "rain", temperature: 7},
                hours: [%{time: ~N[2026-02-03 21:00:00], sky: "fog"}]
              }}
  end

  # Home Assistant makes that id from the name of the home, and a person can put the log into a public question.
  test "invariant: the normal log does not name the forecast, and the detailed one has each question" do
    log_from(Link, :debug)
    now = %{state: "rainy", attributes: %{"supported_features" => 2}}
    connect_and_wait(states: [state("weather.rose_cottage", now)])
    read = fn -> {:ok, _weather} = Weather.read(&Link.ask(link(), &1, &2)) end
    refute capture_log([level: :info], read) =~ "rose_cottage"
    assert capture_log([level: :debug], read) =~ ~s(target: %{entity_id: "weather.rose_cottage"})
  end

  describe "other rooms" do
    @describetag :capture_log

    test "success: the house hears the state of each thing in them, and of nothing from before" do
      states = for {id, report} <- snug_reports(:roku, "idle"), do: state(id, report)
      session = connect_and_wait(states: [state(remote(), hub_report("PowerOff")) | states])
      :ok = Link.follow(link(), [snug([:roku])])
      assert_receive {:home_assistant, {:state, "remote.snug_roku", %{state: "on"}}}
      assert_receive {:home_assistant, {:state, "media_player.snug_roku", %{state: "idle"}}}
      Server.change(session, "remote.den", hub_report("Watch TV"))
      Server.change(session, "media_player.snug_roku", %{state: "playing", attributes: %{}})
      assert_receive {:home_assistant, {:state, "media_player.snug_roku", %{state: "playing"}}}
      refute_received {:home_assistant, {:state, "remote.den", %{state: "on"}}}
      refute_received {:home_assistant, :up}
    end

    # One answer has the states for both.
    test "invariant: with two changes before the answer, the link asks for the states once" do
      session = connect_and_wait()
      Server.hang(session)
      :ok = Link.follow(link(), [den(), snug([:roku])])
      :ok = Link.follow(link(), [den(), snug([:samsung_tv])])
      # The connection keeps the order. So a second question would come before this one.
      Link.send_action(link(), %{service: "remote.turn_on", entity: "remote.den", data: %{}})
      assert_receive {:unanswered, %{"type" => "get_states"}}
      assert_receive {:unanswered, %{"type" => "call_service"}}
      refute_received {:unanswered, %{"type" => "get_states"}}
    end

    test "failure: when Home Assistant does not give the states, the link begins again" do
      session = connect_and_wait()
      Server.refuse_states(session)

      log =
        capture_log(fn ->
          :ok = Link.follow(link(), [snug([:roku])])
          assert_receive {:home_assistant, :down}
          assert_receive {:session, _another_one}
          assert_receive {:home_assistant, :up}
        end)

      assert log =~ "No link to Home Assistant: it refused to give the states"
    end

    test "success: with no link, the house hears them as soon as there is one" do
      token = start_supervised!({Agent, fn -> {:error, :no_token} end})
      connect(token: fn -> Agent.get(token, & &1) end)
      :ok = Link.follow(link(), [snug([:roku])])
      Agent.update(token, fn _none -> {:ok, Server.token()} end)

      assert reports_before_up() == %{
               "remote.snug_roku" => :missing,
               "media_player.snug_roku" => :missing
             }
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

      # The connection keeps the order. So the first one would come first, if the link had kept it.
      Link.send_action(link(), %{service: "remote.turn_on", entity: "remote.den", data: %{}})
      assert_receive {:asked, %{"service" => service}}
      assert service == "turn_on"
    end

    test "failure: so it is when the link goes down, also for a thing that was there until then" do
      token = start_supervised!({Agent, fn -> {:ok, Server.token()} end})

      capture_log(fn ->
        session = connect_and_wait(token: fn -> Agent.get(token, & &1) end)
        Agent.update(token, fn _the_right_one -> {:error, :no_token} end)
        Server.close(session)
        assert_receive {:home_assistant, :down}
        action = %{service: "remote.turn_off", entity: "remote.den", data: %{}}
        Link.send_action(link(), action)
        assert_receive {:home_assistant, {:refused, ^action, :no_answer}}
      end)
    end
  end

  describe "a question" do
    @describetag :capture_log
    @new_area "config/area_registry/create"

    test "success: it gets the answer of Home Assistant" do
      connect_and_wait()
      assert Link.ask(link(), @new_area, %{name: "Attic"}) == {:ok, %{"area_id" => "attic"}}
      assert_received {:asked, %{"type" => @new_area, "name" => "Attic"}}
    end

    test "failure: it gets the reason when Home Assistant refuses it" do
      connect_and_wait()

      assert Link.ask(link(), @new_area, %{name: "Taken"}) ==
               {:error, "The name Taken (taken) is already in use"}
    end

    test "failure: it hears that there is no link" do
      connect(token: fn -> {:error, :no_token} end)
      assert Link.ask(link(), @new_area, %{name: "Attic"}) == {:error, :down}
    end

    test "failure: it also hears when the link goes down before the answer" do
      session = connect_and_wait()
      Server.hang(session)
      link = link()
      question = Task.async(fn -> Link.ask(link, @new_area, %{name: "Attic"}) end)
      assert_receive {:unanswered, %{"type" => @new_area}}
      Server.close(session)
      assert Task.await(question) == {:error, :down}
    end
  end

  describe "the states of rooms that are not in the house" do
    @describetag :capture_log

    test "success: they are those of now, and what Home Assistant does not have is not there" do
      states = for {id, report} <- snug_reports(:roku, "idle"), do: state(id, report)
      session = connect_and_wait(states: [state(remote(), hub_report("PowerOff")) | states])
      Server.change(session, "media_player.snug_roku", %{state: "playing", attributes: %{}})

      assert Link.states(link(), [snug([:roku, :apple_tv])]) ==
               {:ok,
                %{
                  "remote.snug_roku" => heard(%{state: "on", attributes: %{}}),
                  "media_player.snug_roku" => heard(%{state: "playing", attributes: %{}})
                }}
    end

    test "invariant: the house goes on to hear only of its own kit" do
      session = connect_and_wait()
      {:ok, _reports} = Link.states(link(), [snug([:roku])])
      Server.change(session, "media_player.snug_roku", %{state: "playing", attributes: %{}})
      heard_all(session)
      refute_received {:home_assistant, {:state, "media_player.snug_roku", _report}}
      refute_received {:home_assistant, {:missing, "media_player.snug_roku"}}
    end

    test "failure: Home Assistant can refuse them, and then the link stays up" do
      session = connect_and_wait()
      Server.refuse_states(session)
      assert Link.states(link(), [snug([:roku])]) == {:error, {:unexpected, "Unknown error"}}
      assert {:ok, _area} = Link.ask(link(), @new_area, %{name: "Attic"})
      refute_received {:home_assistant, :down}
    end

    test "failure: there are none with no link, and none when it goes down before the answer" do
      connect(token: fn -> {:error, :no_token} end)
      assert Link.states(link(), [snug([:roku])]) == {:error, :down}
      stop_supervised!(Link)

      session = connect_and_wait()
      Server.hang(session)
      link = link()
      question = Task.async(fn -> Link.states(link, [snug([:roku])]) end)
      assert_receive {:unanswered, %{"type" => "get_states"}}
      Server.close(session)
      assert Task.await(question) == {:error, :down}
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
      log_from(Link, :debug)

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
      remote = state("remote.snug_apple_tv", %{state: "on", attributes: %{}})
      remote = Map.merge(remote, Map.new(registry))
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
  end

  describe "the link" do
    test "success: it also goes through a file, as inside Home Assistant OS" do
      session = connect_and_wait(on: :file)
      Link.send_action(link(), %{service: "remote.turn_off", entity: "remote.den", data: %{}})
      assert_receive {:asked, %{"service" => "turn_off"}}
      Server.change(session, "remote.den", hub_report("Watch TV", "Watch TV"))
      assert_receive {:home_assistant, {:state, "remote.den", %{state: "on"}}}
    end

    test "success: it comes back by itself after Home Assistant went away" do
      capture_log(fn ->
        session = connect_and_wait()
        Server.close(session)
        assert_receive {:home_assistant, :down}
        assert_receive {:session, _another_session}
        assert_receive {:home_assistant, :up}
      end)
    end

    # Only the link knows that it is not up any more, and after a crash it cannot say so.
    test "failure: a new one after a crash says first that there is no link" do
      capture_log(fn ->
        connect_and_wait()
        link() |> GenServer.whereis() |> Process.exit(:kill)
        assert_receive {:home_assistant, :down}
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

        # The question with no answer belongs to the old connection. The new one stays.
        assert_receive {:session, again}
        let_time_pass(:ping)
        assert_receive :pinged
        heard_all(again)
        refute_received {:home_assistant, :down}
      end)
    end

    # Its computer can lose its power at any moment, and no other sign of that comes.
    for word <- [:sign_in, :states] do
      test "failure: it begins again when nothing comes in place of the #{word}" do
        log =
          capture_log(fn ->
            connect(lists: %{"hangs" => unquote(word)}, clock: clock())

            for _try <- 1..2 do
              let_time_pass(:begin)
              let_time_pass(:connect)
            end
          end)

        assert log =~ "No link to Home Assistant: it stopped answering"
        refute_received {:home_assistant, :up}
      end
    end

    test "invariant: that time ends no connection that is up" do
      session = connect_and_wait(clock: clock())
      let_time_pass(:begin)
      heard_all(session)
      refute_received {:home_assistant, :down}
    end

    # Home Assistant and the Supervisor end a connection that gives no answer to that.
    test "success: it answers when Home Assistant asks whether it is still there" do
      session = connect_and_wait()
      Server.ping(session, "still there?")
      assert_receive {:pong, "still there?"}
    end

    test "invariant: it stays up while Home Assistant answers the pings" do
      session = connect_and_wait(clock: clock())

      for level <- 31..33 do
        let_time_pass(:ping)
        assert_receive :pinged
        # The server says this after its answer, so the link has the answer by then.
        Server.change(session, speaker(), speaker_report(level))
        heard = heard(speaker_report(level))
        assert_receive {:home_assistant, {:state, _speaker, ^heard}}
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
      forget(:asked_for_a_token)

      for _day <- 1..3 do
        let_time_pass(:new_token)
        assert_receive :asked_for_a_token
      end

      refute_received {:home_assistant, :down}
    end

    # Drops each of these that came until now, eg those of the sign-in.
    defp forget(message) do
      receive do
        ^message -> forget(message)
      after
        0 -> :ok
      end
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
      test = self()
      clock = fn message, time -> send(test, {:timer, message, time}) end

      capture_log(fn ->
        timing = [retry: 1, retry_after_refusal: 10_000]
        connect(token: fn -> {:ok, "a.wrong.token"} end, timing: timing, clock: clock)
        assert_receive :refused_a_token
        assert_receive {:timer, :connect, 10_000}
      end)
    end

    # The log is one for all tests, and others write into it that nobody has signed in. So these two have a trouble of their own.
    @no_login {:error, "no login in the test of the link"}

    # The link asks for one before it knocks, and again when Home Assistant wants it.
    test "failure: when somebody takes the login away between the two, the log says so once" do
      test = self()
      tokens = :counters.new(1, [])

      token = fn ->
        send(test, :read_the_token)
        :counters.add(tokens, 1, 1)
        if :counters.get(tokens, 1) == 1, do: {:ok, Server.token()}, else: @no_login
      end

      log =
        capture_log(fn ->
          connect(token: token)
          for _try <- 1..4, do: assert_receive(:read_the_token)
        end)

      assert [_before, _after] = String.split(log, "no login in the test of the link")
      refute log =~ "it stopped answering"
    end

    test "invariant: it says once why there is no link, however often it tries" do
      log =
        capture_log(fn ->
          test = self()

          connect(
            token: fn ->
              send(test, :read_the_token)
              @no_login
            end
          )

          for _try <- 1..3, do: assert_receive(:read_the_token)
        end)

      assert [_before, _after] = String.split(log, "no login in the test of the link")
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

    assert House.push("home/the-den", "home/the-den/watch-films", house) == :ok

    assert_receive {:asked,
                    %{"service" => "turn_on", "service_data" => %{"activity" => "Watch Films"}}}

    Server.change(session, remote(), hub_report("Watch Films"))
    assert_receive {:rooms, [%{remote: %{name: "Watch Films", state: :on}}]}

    assert House.press("home/the-den", :volume_up, house) == :ok

    assert_receive {:asked,
                    %{"service" => "volume_set", "service_data" => %{"volume_level" => 0.32}}}

    Server.change(session, speaker(), speaker_report(32))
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

    on = Keyword.get(opts, :on, :port)
    url = Server.start(Keyword.get(opts, :states, states), on, Keyword.get(opts, :lists, %{}))
    token = Keyword.get(opts, :token, fn -> {:ok, Server.token()} end)

    # Beside many other tests, the server can take some seconds. With a clock that stands still, the link never tries again.
    timing = [connect: 30_000] ++ Keyword.get(opts, :timing, @quick)
    owner = Keyword.get(opts, :owner, self())
    plans = Keyword.get(opts, :plans, [den()])
    link = [name: link(), owner: owner, plans: fn -> plans end]
    link = link ++ [url: url, token: token, timing: timing]
    start_supervised!({Link, link ++ Keyword.take(opts, [:clock])})
    if owner == self(), do: assert_receive({:home_assistant, :down})
  end

  # With this clock, time passes only when the test says so.
  defp clock do
    test = self()
    fn message, _time -> send(test, {:timer, message}) end
  end

  # The link has all that the session said before this.
  defp heard_all(session) do
    level = System.unique_integer([:positive])
    Server.change(session, speaker(), speaker_report(level))
    heard = heard(speaker_report(level))
    assert_receive {:home_assistant, {:state, "media_player.den", ^heard}}
  end

  defp lamp(name), do: %{state: "on", attributes: %{"friendly_name" => name}}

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
      {:names, _names} -> reports_before_up(reports)
      :up -> reports
    end
  end

  # Each test has its own process, so the name of the link follows from it.
  defp link, do: {:global, {__MODULE__, self()}}

  defp state(entity, report), do: Map.put(report, :entity_id, entity)

  # As the house gets this report. The server of these tests does not say since when, unless a test does.
  defp heard(report), do: Map.put(report, :since, nil)
end
