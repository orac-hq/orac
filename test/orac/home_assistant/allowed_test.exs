defmodule Orac.HomeAssistant.AllowedTest do
  use Orac.HouseCase, async: true

  import ExUnit.CaptureLog

  alias Orac.Files
  alias Orac.HomeAssistant.Allowed
  alias Orac.House.TypedText

  # The first words of what can open a house, guard it or watch it, and of what can do that for somebody else.
  @never ~w(lock cover valve alarm_control_panel camera siren
            scene script automation group button input_button input_boolean input_select)

  # What Home Assistant can do with them, beside on and off.
  @opens ~w(lock.unlock lock.open cover.open_cover cover.close_cover cover.toggle valve.open_valve
            alarm_control_panel.alarm_disarm alarm_control_panel.alarm_arm_away camera.disable_motion_detection
            scene.turn_on script.turn_on automation.trigger button.press input_button.press input_boolean.toggle
            homeassistant.turn_on homeassistant.turn_off homeassistant.toggle homeassistant.restart)

  test "success: the list has what the house sends to a light, a plug, a TV and a player" do
    for {service, entity} <- [
          {"light.turn_on", "light.den"},
          {"light.turn_off", "light.den"},
          {"switch.turn_on", "switch.den_fan_2"},
          {"switch.turn_off", "switch.den_fan_2"},
          {"media_player.turn_on", "media_player.den"},
          {"media_player.turn_off", "media_player.den"},
          {"media_player.volume_set", "media_player.den"},
          {"media_player.volume_mute", "media_player.den"},
          {"media_player.select_source", "media_player.den"},
          {"media_player.media_play", "media_player.den"},
          {"media_player.media_pause", "media_player.den"},
          {"media_player.media_play_pause", "media_player.den"},
          {"media_player.media_stop", "media_player.den"},
          {"media_player.media_previous_track", "media_player.den"},
          {"media_player.media_next_track", "media_player.den"},
          {"webostv.button", "media_player.den"},
          {"remote.turn_on", "remote.den"},
          {"remote.turn_off", "remote.den"},
          {"remote.send_command", "remote.den"},
          {"apple_tv.set_keyboard_text", "remote.den"}
        ],
        do: assert(allowed?(service, entity))
  end

  test "failure: nothing opens, guards or watches the house, by its own service or by another one" do
    for kind <- @never,
        service <-
          ["#{kind}.turn_on", "#{kind}.turn_off", "switch.turn_on", "light.turn_on"] ++ @opens,
        do: refute(allowed?(service, "#{kind}.front"))

    for service <- @opens,
        entity <- ["light.den", "switch.den", "media_player.den", "remote.den"],
        do: refute(allowed?(service, entity))
  end

  # With `webostv.command`, a TV takes everything that it knows, also a change of its settings.
  test "failure: a player takes its keys and an input, and nothing that begins to play or sets it up" do
    for service <- ~w(webostv.command webostv.select_sound_output media_player.play_media
                      media_player.media_seek media_player.shuffle_set media_player.repeat_set
                      media_player.clear_playlist media_player.join media_player.unjoin
                      media_player.select_sound_mode media_player.toggle),
        do: refute(allowed?(service, "media_player.den"))

    for service <- ~w(webostv.button media_player.select_source media_player.media_play
                      media_player.media_pause media_player.media_play_pause media_player.media_stop
                      media_player.media_previous_track media_player.media_next_track),
        entity <- ~w(remote.den switch.den light.den),
        do: refute(allowed?(service, entity))
  end

  # Home Assistant takes several IDs in one text. A lock could hide behind a light there.
  test "failure: an action for more than one thing is not on it" do
    for entity <- [
          "light.den,lock.front",
          "light.den, lock.front",
          "light.den\nlock.front",
          "light.den\n",
          "all",
          "light.",
          "light",
          ""
        ],
        do: refute(allowed?("light.turn_on", entity))
  end

  test "invariant: what is typed changes nothing about that" do
    {:ok, text} = TypedText.new("unlock")
    action = %{service: "apple_tv.set_keyboard_text", entity: "remote.den", data: %{text: text}}
    assert Allowed.allowed?(action)
    refute Allowed.allowed?(%{action | entity: "lock.front"})
  end

  @timers ~w(HassStartTimer HassTimerStatus HassIncreaseTimer HassDecreaseTimer HassPauseTimer HassUnpauseTimer
             HassCancelTimer HassCancelAllTimers)

  test "success: the intents for timers are there, with the fields that a timer needs" do
    for name <- @timers do
      assert Allowed.intent?(name, %{})
      assert Allowed.intent?(name, %{name: "Pasta", seconds: 60, start_seconds: 480})
    end
  end

  # Home Assistant opens a lock with `HassTurnOff`. At the end of a timer, it does what `conversation_command` says.
  test "failure: no other intent is there, and neither is an order for the end of a timer" do
    for name <-
          ~w(HassTurnOff HassTurnOn HassToggle HassSetPosition HassStopMoving HassOpenCover HassCloseCover
                   HassLightSet HassClimateSetTemperature HassSetVolume HassMediaUnpause HassMediaSearchAndPlay
                   HassVacuumStart HassLawnMowerStartMowing HassBroadcast HassListAddItem HassShoppingListAddItem
                   HassGetState HassRespond HassNevermind hassstarttimer),
        do: refute(Allowed.intent?(name, %{}))

    for name <- @timers,
        field <- [:conversation_command, "conversation_command", :area, "name"],
        do: refute(Allowed.intent?(name, %{field => "Open the front door", name: "Pasta"}))
  end

  describe "a house whose files name such a thing" do
    # A room for each of these types, with each of these things behind it.
    setup %{test: test, types: types, more: more} do
      files =
        for type <- types, kind <- @never, into: more do
          {"home/#{type}/#{kind}.device", "type: #{type}\nentity: #{kind}.front"}
        end

      {[place], _mistakes} = Files.read(files)
      rooms = Orac.House.Plan.all(place)
      %{house: start_house(test, rooms: rooms), rooms: rooms}
    end

    # Each type that a file can have. It gets a house of its own, because each change works out all rooms of a house.
    types =
      for path <- Path.wildcard(Application.app_dir(:orac, "priv/types/*.device")),
          type = Path.basename(path, ".device"),
          do: {type, [type], %{}}

    steps = "start:\n  - player/lock: Off\n  - tv/cover: Off"
    activity = {"a step", ["player", "tv"], %{"home/player/activities/in.activity" => steps}}

    for {as, types, more} <- [activity | types] do
      @tag types: types, more: more
      test "invariant: nothing goes out to it as #{as}, whatever anybody pushes or presses",
           %{house: house, rooms: rooms} do
        for room <- rooms, entity <- room.entities, do: say(house, {:state, entity, on()})
        [_the_den | rooms] = House.rooms_with_cameras(house)

        log =
          capture_log(fn ->
            for room <- rooms, %{id: id} <- room.tiles ++ room.devices do
              House.push(room.id, id, house)
            end

            for room <- rooms, device <- room.devices, key <- device.has do
              House.tap({room.id, device.id}, key, house)
            end

            # The word on each action comes in a message of its own.
            House.rooms(house)
          end)

        assert sent() == []

        # So the keys of each thing were there to press.
        for room <- rooms, %{id: id, has: [_ | _]} <- room.devices do
          kind = id |> Path.basename() |> String.replace("-", "_")
          assert log =~ "Orac never sends #{kind}.turn_off to #{kind}.front"
        end
      end
    end

    @tag types: ["tv"], more: %{}
    test "failure: the push has failed then, and the key says that nobody took it", context do
      %{house: house} = context
      say(house, {:state, "lock.front", on()})

      assert capture_log(fn ->
               {:ok, ref} = House.tap({"home/tv", "home/tv/lock"}, :power_off, house)
               assert_receive {:tapped, ^ref, {:not_taken, "Lock"}}
             end) =~ "Orac never sends lock.turn_off to lock.front"
    end
  end

  # An administrator picks the scenes and the scripts that everybody may start. None is there by itself.
  test "failure: a scene and a script have no tile, so nobody can start them", %{test: test} do
    house = start_house(test)

    for id <- ["scene.movie", "script.open_the_gate", "home/the-den/movie", "automation.in"] do
      assert House.push("home/the-den", id, house) == {:error, :unknown_tile}

      assert House.press({"home/the-den", id}, :power_on, house) ==
               {:error, :unknown_device}
    end

    assert sent() == []
  end

  defp on, do: %{state: "on", attributes: %{}}

  defp allowed?(service, entity),
    do: Allowed.allowed?(%{service: service, entity: entity, data: %{}})
end
