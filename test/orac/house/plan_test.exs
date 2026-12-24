defmodule Orac.House.PlanTest do
  use Orac.HouseCase, async: true

  alias Orac.House.{Key, Keyboard, Plan, TypedText}

  describe "a plan" do
    test "success: the tiles are the activities, then the one for off, then the others" do
      assert Enum.map(den().tiles, & &1.id) == [
               "watch_films",
               "watch_tv",
               "off",
               "lamp",
               "good_night"
             ]
    end

    test "success: a key goes to its own device, by the command that the device knows" do
      assert {:ok,
              %{
                service: "remote.send_command",
                entity: "remote.den",
                data: %{device: "Player", command: "OK", delay_secs: 0}
              }} = key(den(), "Watch Films", :ok)
    end

    test "invariant: a hub holds each key for a time, because it can miss one that goes up at once" do
      den = den()
      [_first, off] = for tile <- den.tiles, tile.id in ["watch_tv", "off"], do: tile
      {:ok, of_an_activity} = key(den, "Watch Films", :ok)
      {:ok, of_a_device} = device_key(den, "television", :input_hdmi_1)

      for %{data: data} <- [of_an_activity, of_a_device | off.power],
          do: assert(data.hold_secs > 0)
    end

    test "invariant: a device with a remote of its own gets no hold, because a long press is another key" do
      {:ok, {:direct, direct, _by_the_hub}} =
        key(den(direct: %{"Player" => "remote.player"}), "Watch Films", :ok)

      refute is_map_key(direct.data, :hold_secs)
    end

    test "success: a key takes the second name that a hub can give it" do
      assert {:ok, %{data: %{command: "Return"}}} = key(den(), "Watch TV", :back)
    end

    test "failure: an activity without channels has no channel key" do
      assert key(den(), "Watch Films", :channel_up) == {:error, :no_such_key}
    end

    test "success: a device with a remote of its own takes its keys there, or else from the hub" do
      den = den(direct: %{"Player" => "remote.player"})
      {:ok, hub} = key(den(), "Watch Films", :ok)

      assert {:ok, {:direct, direct, ^hub}} = key(den, "Watch Films", :ok)
      assert %{entity: "remote.player", data: %{command: "select", delay_secs: 0}} = direct
      assert "remote.player" in den.entities
    end

    test "invariant: the keys of the other devices stay with the hub" do
      den = den(direct: %{"Player" => "remote.player"})
      assert key(den, "Watch TV", :up) == key(den(), "Watch TV", :up)
      assert key(den, "Watch Films", :volume_up) == {:ok, :speaker}
    end

    test "invariant: an activity has the one key for play and pause only when it has both" do
      assert {:ok, _use} = key(den(), "Watch Films", :play_pause)
      assert key(den(), "Watch TV", :play_pause) == {:error, :no_such_key}
    end

    test "success: the power of a tile is the key for on, or for off, of its own television" do
      power = for id <- ["watch_films", "watch_tv", "off"], do: power(den(), id)

      assert [[on], [on], [off]] = power

      assert %{
               service: "remote.send_command",
               entity: "remote.den",
               data: %{device: "Television", command: "PowerOn", delay_secs: 0}
             } = on

      assert %{entity: "remote.den", data: %{device: "Television", command: "PowerOff"}} = off
    end

    test "failure: a television with one key for on and off gets none, because it would turn over" do
      assert [[], []] = for(id <- ["watch_tv", "off"], do: power(attic(~w(PowerToggle)), id))
      assert [[], []] = for(id <- ["watch_tv", "off"], do: power(attic(~w(PowerOn)), id))
    end

    test "invariant: only off has something to send afterwards, and that is its key for off" do
      afterwards = for id <- ["watch_films", "watch_tv", "off"], do: afterwards(den(), id)
      assert afterwards == [[], [], power(den(), "off")]
      assert afterwards(attic(~w(PowerToggle)), "off") == []
    end

    test "success: off has a key before it in the activities that the list of rooms names" do
      den = den(before_off: %{"Watch Films" => :back})
      {:ok, back} = key(den, "Watch Films", :back)
      assert before(den, "off") == %{"Watch Films" => back}
      assert before(den(), "off") == %{}
      assert [%{}, %{}] = for(id <- ["watch_films", "watch_tv"], do: before(den, id))
    end

    test "invariant: that key goes through the hub, also for a device with a remote of its own" do
      den = den(direct: %{"Player" => "remote.player"}, before_off: %{"Watch Films" => :back})
      {:ok, {:direct, _to_the_player, by_the_hub}} = key(den, "Watch Films", :back)
      assert before(den, "off") == %{"Watch Films" => by_the_hub}
    end

    test "success: an activity can connect each device that takes its keys by a remote of its own" do
      den = den(direct: %{"Player" => "remote.player"})
      connect = %{service: "remote.turn_on", entity: "remote.player", data: %{}}

      assert connect(den, "watch_films") == [
               %{condition: {"remote.player", ["off"]}, action: connect, waits?: false}
             ]
    end

    test "invariant: no other activity does that, and neither does off or a room with no such device" do
      den = den(direct: %{"Player" => "remote.player"})
      assert [[], []] = for(id <- ["watch_tv", "off"], do: connect(den, id))
      assert connect(den(), "watch_films") == []
    end

    test "failure: the app does not start with a key before off that the hub does not have" do
      for wrong <- [%{"Watch Nothing" => :back}, %{"Watch Films" => :channel_up}],
          do: assert_raise(KeyError, fn -> den(before_off: wrong) end)
    end

    test "success: when the speaker shows its television, an activity has its key for on and its input" do
      den = den(speaker_follows_television: true)

      for id <- ["watch_films", "watch_tv"] do
        assert %{speaker: "media_player.den", on: on} = television(den, id)
        assert [on] == power(den, id)
      end

      assert [%{entity: "remote.den", data: %{device: "Television", command: "InputHdmi1"}}] =
               television(den, "watch_films").input
    end

    test "failure: an activity with no key for its input has the key for on alone" do
      assert television(den(speaker_follows_television: true), "watch_tv").input == []
    end

    test "invariant: off has none, and neither has a room whose speaker does not show it" do
      assert television(den(speaker_follows_television: true), "off") == nil
      assert [nil, nil] = for(id <- ["watch_films", "watch_tv"], do: television(den(), id))
    end

    test "failure: a television with one key for on and off has none, because it would turn over" do
      follows = [speaker_follows_television: true]
      assert television(attic(~w(PowerToggle), follows), "watch_tv") == nil
      assert %{on: _on} = television(attic(~w(PowerOn PowerOff), follows), "watch_tv")
    end

    test "success: a television that can sleep through its key for on has its one key for on and off too" do
      den = den(speaker_follows_television: true, wakes_by_toggle: true)

      for id <- ["watch_films", "watch_tv"] do
        assert %{entity: "remote.den", data: %{device: "Television", command: "PowerToggle"}} =
                 television(den, id).toggle
      end
    end

    test "invariant: no other room has that key there, because it can turn a television off" do
      assert television(den(speaker_follows_television: true), "watch_films").toggle == nil
      assert television(den(wakes_by_toggle: true), "watch_films") == nil

      assert television(den(speaker_follows_television: true, wakes_by_toggle: true), "off") ==
               nil
    end

    test "failure: the app does not start with that setting when the hub does not have the key" do
      room = [speaker_follows_television: true, wakes_by_toggle: true]
      assert_raise KeyError, fn -> attic(~w(PowerOn PowerOff), room) end
    end

    test "failure: an activity with no television leaves the television of the others as it is" do
      attic = attic(~w(PowerOn PowerOff))

      assert [[], [_on], [_off]] =
               for(id <- ["play_music", "watch_tv", "off"], do: power(attic, id))
    end

    test "invariant: the volume and the mute never go to the hub" do
      uses = for key <- [:volume_up, :volume_down, :mute], do: key(den(), "Watch Films", key)
      assert Enum.uniq(uses) == [{:ok, :speaker}]
    end
  end

  describe "the devices" do
    test "success: what shows the picture comes first, then what plays, then the speaker" do
      assert [
               %{id: "television", name: "Television"},
               %{id: "box", name: "Box"},
               %{id: "player", name: "Player"},
               %{id: "speaker", name: "Speaker"}
             ] = den().devices
    end

    test "success: a device can have a plainer name than its hub gives it" do
      den = den(names: %{"Player" => "Film Player"})
      assert {:ok, %{name: "Film Player", keys: keys}} = Plan.device(den, "film_player")
      assert {:ok, %{data: %{device: "Player", command: "Select"}}} = Plan.key(keys, :ok)
    end

    test "success: a key goes to its own device, through the hub" do
      assert {:ok,
              %{
                service: "remote.send_command",
                entity: "remote.den",
                data: %{device: "Television", command: "InputHdmi1", delay_secs: 0}
              }} = device_key(den(), "television", :input_hdmi_1)
    end

    test "invariant: the volume and the mute of every device go to the speaker of the room" do
      for %{id: id} <- den().devices, key <- [:volume_up, :volume_down, :mute] do
        assert {id, device_key(den(), id, key)} == {id, {:ok, :speaker}}
      end
    end

    test "success: a device has a key for on and one for off, or else one for both" do
      power = fn id ->
        {:ok, device} = Plan.device(den(), id)
        for key <- [:power, :power_on, :power_off], is_map_key(device.keys, key), do: key
      end

      assert [power.("television"), power.("box")] == [[:power_on, :power_off], [:power]]
    end

    test "success: a device with a remote of its own takes its keys there, or else from the hub" do
      den = den(direct: %{"Player" => "remote.player"})
      {:ok, hub} = device_key(den(), "player", :ok)

      assert {:ok, {:direct, %{entity: "remote.player"}, ^hub}} = device_key(den, "player", :ok)
    end

    test "failure: a key that the list of keys does not have is not there" do
      {:ok, television} = Plan.device(den(), "television")
      refute "Factory" in for({_key, %{data: data}} <- television.keys, do: data.command)
    end
  end

  describe "the made-up house" do
    setup do
      path = Application.app_dir(:orac, "priv/harmony.json")
      %{path: path, plans: Plan.load!(path, Application.fetch_env!(:orac, :rooms))}
    end

    test "success: each room has its own devices, by plain names, and no speaker of another room",
         %{plans: plans} do
      assert Map.new(plans, &{&1.name, Enum.map(&1.devices, fn device -> device.name end)}) == %{
               "Living Room" => ["TV", "TV Box", "Apple TV", "Game Console", "Speaker"],
               "Kitchen" => ["Samsung TV", "Apple TV"],
               "Bedroom" => ["Roku"],
               "Guest Room" => ["Samsung TV", "Apple TV"],
               "Loft" => ["Apple TV"],
               "Garage" => []
             }
    end

    test "success: each activity of a hub can turn its television on, and off can turn it off", %{
      plans: plans
    } do
      power =
        for %{remote: remote} = plan when remote != nil <- plans, tile <- plan.tiles do
          [%{entity: ^remote, data: data}] = tile.power
          {plan.name, tile.name, data.device, data.command}
        end

      assert power == [
               {"Living Room", "Watch TV", "Living Room TV", "PowerOn"},
               {"Living Room", "Watch Apple TV", "Living Room TV", "PowerOn"},
               {"Living Room", "Play Games", "Living Room TV", "PowerOn"},
               {"Living Room", "Off", "Living Room TV", "PowerOff"}
             ]
    end

    test "invariant: only off after Watch Apple TV has a key before it, and the hub sends that one",
         %{
           plans: plans
         } do
      keys =
        for %{remote: remote} = plan when remote != nil <- plans,
            tile <- plan.tiles,
            {activity, %{entity: ^remote, data: data}} <- tile.before,
            do: {plan.name, tile.name, activity, data.device, data.command}

      assert keys == [
               {"Living Room", "Off", "Watch Apple TV", "Living Room Apple TV", "Back"}
             ]
    end

    test "success: a television that stayed off comes on, with the input of the activity",
         %{plans: plans} do
      keys =
        for %{speaker: speaker} = plan <- plans,
            %{television: %{speaker: ^speaker, input: [input]} = television} = tile <- plan.tiles,
            do:
              {plan.name, tile.name, television.on.data.command, television.toggle.data.command,
               input.data.command, input.data.device}

      assert keys == [
               {"Living Room", "Watch TV", "PowerOn", "PowerToggle", "InputHdmi1",
                "Living Room TV"},
               {"Living Room", "Watch Apple TV", "PowerOn", "PowerToggle", "InputHdmi2",
                "Living Room TV"},
               {"Living Room", "Play Games", "PowerOn", "PowerToggle", "InputHdmi3",
                "Living Room TV"}
             ]
    end

    test "invariant: the page of an old television cannot turn it on or off", %{plans: plans} do
      guest_room = room(plans, "Guest Room")

      assert {:ok, %{keys: %{ok: _, menu: _, input: _} = keys}} =
               Plan.device(guest_room, "samsung_tv")

      power = [:power_on | Enum.filter(Key.all(), &Key.turns_off?/1)]
      assert Map.take(keys, power) == %{}
    end

    test "invariant: the hubs list keys that change the set-up of a device, and the app has none",
         %{path: path, plans: plans} do
      set_up = ~w(Factory ServiceMenu In-Start In-Stop Pair UnPair Reboot)
      %{"hubs" => hubs} = path |> File.read!() |> Jason.decode!()

      listed =
        for hub <- hubs, device <- hub["devices"], name <- Map.keys(device["keys"]), do: name

      sent =
        for plan <- plans,
            keys <- Map.values(plan.keys) ++ Enum.map(plan.devices, & &1.keys),
            {_key, %{data: %{command: command}}} <- keys,
            do: command

      assert set_up -- listed == []
      assert set_up -- sent == set_up
    end

    test "success: a room with no hub has one activity for its player, and off if that one can sleep",
         %{plans: plans} do
      no_hub = Enum.filter(plans, &(&1.remote == nil))

      assert Map.new(no_hub, &{&1.name, Enum.map(&1.tiles, fn tile -> tile.name end)}) == %{
               "Kitchen" => ["Watch Apple TV", "Off"],
               "Bedroom" => ["Watch Roku"],
               "Guest Room" => ["Watch Apple TV", "Off"],
               "Loft" => ["Watch Apple TV", "Off"],
               "Garage" => []
             }
    end

    test "invariant: the app has no key for the set-up of a device with a remote of its own", %{
      plans: plans
    } do
      commands =
        for %{remote: nil} = plan <- [snug() | plans],
            device <- plan.devices,
            {_key, {:if, _condition, %{data: %{command: command}}}} <- device.keys,
            do: command

      assert "KEY_HOME" in commands
      assert Enum.filter(commands, &(&1 =~ ~r/FACTORY|ARC|reboot/)) == []
    end

    test "invariant: every activity has the arrows, OK, back, home, and play and pause", %{
      plans: plans
    } do
      assert missing(plans, [:up, :down, :left, :right, :ok, :back, :home, :play_pause]) == []
    end

    test "invariant: only the room with a Roku alone has no volume", %{plans: plans} do
      assert missing(plans, [:volume_up, :volume_down]) == [
               {"Bedroom", "Watch Roku", :volume_up},
               {"Bedroom", "Watch Roku", :volume_down}
             ]
    end

    test "invariant: a room has a mute unless its television is not in Home Assistant", %{
      plans: plans
    } do
      assert missing(plans, [:mute]) == [
               {"Bedroom", "Watch Roku", :mute},
               {"Loft", "Watch Apple TV", :mute}
             ]
    end

    test "success: the sound of a player with no volume is the one of its television, one key at a time",
         %{
           plans: plans
         } do
      guest_room = room(plans, "Guest Room")

      for {key, command} <- [
            volume_up: "KEY_VOLUP",
            volume_down: "KEY_VOLDOWN",
            mute: "KEY_MUTE"
          ] do
        assert {:ok, {:if, {"media_player.guest_room_tv", ["on"]}, action}} =
                 key(guest_room, "Watch Apple TV", key)

        assert %{entity: "remote.guest_room_tv", data: %{command: ^command}} = action
        assert Plan.one_at_a_time?(guest_room, action)
        assert Plan.name_of(guest_room, action) == "Samsung TV"
      end
    end

    test "success: a text can go to each Apple TV with a remote of its own, and to the Roku", %{
      plans: plans
    } do
      ways =
        for plan <- plans,
            {activity, way} <- plan.keyboards,
            do: {plan.name, activity, way.device, way.remote, way.sensor}

      assert ways == [
               {"Living Room", "Watch Apple TV", "Apple TV", "remote.living_room_apple_tv",
                "binary_sensor.living_room_apple_tv_keyboard_focus"},
               {"Kitchen", "Watch Apple TV", "Apple TV", "remote.kitchen_apple_tv",
                "binary_sensor.kitchen_apple_tv_keyboard_focus"},
               {"Bedroom", "Watch Roku", "Roku", "remote.bedroom_roku", nil},
               {"Guest Room", "Watch Apple TV", "Apple TV", "remote.guest_room_apple_tv",
                "binary_sensor.guest_room_apple_tv_keyboard_focus"},
               {"Loft", "Watch Apple TV", "Apple TV", "remote.loft_apple_tv",
                "binary_sensor.loft_apple_tv_keyboard_focus"}
             ]
    end

    test "invariant: the link follows what says that a text field is open, and one that takes a text gets it in its turn",
         %{plans: plans} do
      {:ok, text} = TypedText.new("the news")

      for plan <- plans, {_activity, way} <- plan.keyboards do
        assert List.wrap(way.sensor) -- plan.entities == []
        assert Plan.one_at_a_time?(plan, Keyboard.type(way, text))
        assert Plan.name_of(plan, Keyboard.type(way, text)) == way.device
      end
    end

    test "success: an Apple TV behind a hub gets its keys over its own remote, or through the hub",
         %{
           plans: plans
         } do
      ways =
        for %{remote: hub} = plan when hub != nil <- plans,
            {:ok, {:direct, direct, by_the_hub}} <- [key(plan, "Watch Apple TV", :ok)],
            do: {direct.entity, direct.data.command, by_the_hub.entity, by_the_hub.data.device}

      assert ways == [
               {"remote.living_room_apple_tv", "select", "remote.living_room",
                "Living Room Apple TV"}
             ]
    end

    test "success: a push on Watch Apple TV connects that Apple TV, and no other push does", %{
      plans: plans
    } do
      pushes =
        for plan <- plans,
            %{connect: [connect]} = tile <- plan.tiles,
            do: {plan.name, tile.name, connect.action.service, connect.action.entity}

      assert pushes == [
               {"Living Room", "Watch Apple TV", "remote.turn_on", "remote.living_room_apple_tv"}
             ]
    end

    test "success: the channel changes in Watch TV, on the box", %{plans: plans} do
      assert {:ok, %{data: %{device: "TV Box", command: "ChannelUp"}}} =
               key(room(plans, "Living Room"), "Watch TV", :channel_up)
    end

    test "success: Watch TV has the other keys of a classic remote, on the box", %{plans: plans} do
      keys =
        [:menu, :guide, :info, :exit, :list, :red, :green, :yellow, :blue] ++
          [:rewind, :fast_forward, :stop, :record]

      uses = Map.take(room(plans, "Living Room").keys["Watch TV"], keys)
      devices = for key <- keys, do: uses[key].data.device
      assert Enum.uniq(devices) == ["TV Box"]
    end

    test "success: OK in Play Games is the command that the console knows", %{plans: plans} do
      assert {:ok, %{entity: "remote.living_room", data: %{device: "Game Console", command: "A"}}} =
               key(room(plans, "Living Room"), "Play Games", :ok)
    end
  end

  defp room(plans, name), do: Enum.find(plans, &(&1.name == name))

  defp key(plan, activity, key), do: Plan.key(plan.keys[activity], key)

  # The keys that an activity of these rooms needs and does not have.
  defp missing(plans, needed) do
    for plan <- plans,
        {activity, keys} <- plan.keys,
        key <- needed,
        not is_map_key(keys, key),
        do: {plan.name, activity, key}
  end

  defp power(plan, id) do
    {:ok, tile} = Plan.tile(plan, id)
    tile.power
  end

  defp before(plan, id) do
    {:ok, tile} = Plan.tile(plan, id)
    tile.before
  end

  defp afterwards(plan, id) do
    {:ok, tile} = Plan.tile(plan, id)
    tile.afterwards
  end

  defp connect(plan, id) do
    {:ok, tile} = Plan.tile(plan, id)
    tile.connect
  end

  defp television(plan, id) do
    {:ok, tile} = Plan.tile(plan, id)
    tile.television
  end

  # A room whose television has these keys. One of its activities needs no television.
  defp attic(power, more \\ []) do
    device = fn name, type, keys ->
      keys = Map.new(["DirectionUp" | keys], &{&1, %{"device" => name, "command" => &1}})
      %{"name" => name, "type" => type, "keys" => keys}
    end

    activity = fn name, television, arrows ->
      keys = %{"DirectionUp" => %{"device" => arrows, "command" => "DirectionUp"}}
      %{"name" => name, "television" => television, "keys" => keys}
    end

    Plan.build([name: "Attic", hub: "Attic Hub", remote: "remote.attic"] ++ more, %{
      "activities" => [
        activity.("Play Music", nil, "Radio"),
        activity.("Watch TV", "Television", "Television")
      ],
      "devices" => [
        device.("Radio", "MediaPlayer", ~w(PowerOn PowerOff)),
        device.("Television", "Television", power)
      ]
    })
  end

  defp device_key(plan, id, key) do
    with {:ok, device} <- Plan.device(plan, id), do: Plan.key(device.keys, key)
  end
end
