defmodule Orac.House.PlanTest do
  use Orac.HouseCase, async: true

  alias Orac.Files
  alias Orac.House.{Key, Keyboard, OnOff, Plan}

  @sound [:volume_up, :volume_down, :mute]

  describe "a room" do
    test "success: the tiles are the activities, and then the one for off" do
      assert [films, tv, off | _put_there_by_hand] = den().tiles

      assert for(tile <- [films, tv, off], do: tile.id) == [
               "home/the-den/watch-films",
               "home/the-den/watch-tv",
               "home/the-den/off"
             ]
    end

    test "success: what shows the picture comes first, then what plays, then the speaker" do
      assert Enum.map(den().devices, &{&1.id, &1.name}) == [
               {"home/the-den/television", "Television"},
               {"home/the-den/box", "Box"},
               {"home/the-den/player", "Player"},
               {"home/the-den/speaker", "Speaker"}
             ]
    end

    test "success: a panel can say another order, and one part of it counts too" do
      files = %{
        "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.tv",
        "home/loft/roku.device" => "type: roku\nentity: media_player.roku",
        "home/loft/loft.orac" => "Off, Watch Roku\nRoku, ..."
      }

      [loft] = plans(files)
      assert Enum.map(loft.tiles, & &1.name) == ["Off", "Watch Roku", "Watch TV"]
      assert Enum.map(loft.devices, & &1.name) == ["Roku", "TV"]
    end

    test "success: a thing that nobody sees works all the same" do
      [loft] =
        plans(%{
          "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.tv\nshow: no",
          "home/loft/roku.device" => "type: roku\nentity: media_player.roku"
        })

      assert Enum.map(loft.devices, & &1.name) == ["Roku"]
      assert Enum.map(loft.tiles, & &1.name) == ["Watch Roku", "Off"]
      assert "media_player.tv" in loft.entities
    end

    test "success: it needs what Home Assistant has of its own things, and nothing of another room" do
      [attic, loft] =
        plans(%{
          "home/attic/apple-tv.device" => "type: apple-tv\nentity: media_player.attic",
          "home/loft/box.device" => "type: tv-box\nhub: remote.loft\nhub name: Box"
        })

      assert Enum.sort(attic.entities) == [
               "binary_sensor.attic_keyboard_focus",
               "media_player.attic",
               "remote.attic"
             ]

      assert loft.entities == ["remote.loft"]
    end

    # Nobody has said yet what is in the plug of the boiler.
    test "success: the house says what it does not use yet, and nothing else" do
      {[house], []} =
        Files.read(%{
          "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.tv",
          "home/loft/lamp.device" => "type: light\nentity: light.loft",
          "home/loft/activities/film.activity" =>
            "start:\n  - tv: On\n  - lamp: Off\n  - blind: Off",
          "home/hall/activities/bye.activity" => "start:\n  - loft: Off",
          "home/anywhere/blind.device" => "type: switch\nentity: cover.blind",
          "home/anywhere/boiler.device" => "entity: switch.boiler",
          "home/activities/night.activity" =>
            "start:\n  - loft: Off\n  - loft/lamp: Off\n  - blind: Off"
        })

      assert Enum.sort(Plan.not_yet(house)) == [
               "home/blind",
               "the step for home/blind in home/loft/film",
               "the step for home/blind in home/night"
             ]
    end

    # Somebody wrote the panel of the loft before the other lamps came. The two in the group stand on its page.
    test "success: the house says which devices a person finds on no page" do
      files = %{
        "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.tv",
        "home/loft/lamp.device" => "type: light\nentity: light.lamp",
        "home/loft/desk.device" => "type: light\nentity: light.desk",
        "home/loft/shelf.device" => "type: light\nentity: light.shelf",
        "home/loft/work.device" => "type: group\ndevices: desk, shelf",
        "home/hall/lamp.device" => "type: light\nentity: light.hall"
      }

      nowhere = &(files |> Map.merge(&1) |> plans() |> Plan.on_no_page() |> Enum.sort())
      assert nowhere.(%{}) == []

      for {panel, away} <- [
            {"TV", ["home/loft/desk", "home/loft/lamp", "home/loft/shelf", "home/loft/work"]},
            {"TV, Work", ["home/loft/lamp"]},
            {"TV, Lights", ["home/loft/work"]},
            {"TV\n...", []}
          ] do
        assert {panel, nowhere.(%{"home/loft/loft.orac" => panel})} == {panel, away}
      end
    end

    test "success: a thing with show: no is on no page, because a person wants it so" do
      lamp = "type: light\nentity: light.lamp\nshow: no"
      assert Plan.on_no_page(plans(%{"home/loft/lamp.device" => lamp})) == []
    end

    test "success: a key that a thing is without is not on its page, also when the panel of its type names it" do
      files = %{
        "meta/types/my-tv.device" => "type: samsung-tv\nkeys:\n  Netflix: KEY_NETFLIX\n",
        "meta/types/my-tv.orac" => "Netflix, On\n",
        "home/den/tv.device" => "type: my-tv\nentity: media_player.den\n",
        "home/loft/tv.device" => "type: my-tv\nentity: media_player.loft\nwithout: Netflix\n"
      }

      first_rows = for %{devices: [tv]} <- plans(files), into: %{}, do: {tv.id, hd(tv.panel.rows)}

      assert first_rows == %{
               "home/den/tv" => [{:key, "Netflix", "Netflix"}, {:key, :power_on, "On"}],
               "home/loft/tv" => [{:key, :power_on, "On"}]
             }
    end

    # A hub also answers while everything behind it is off. A speaker can be for another room.
    test "success: a hub answers for it, or else its TV and its players, and a speaker only where it is alone" do
      answers = fn files -> files |> plans() |> Enum.map(& &1.answers) end
      speaker = "type: speaker\nentity: media_player.speaker"
      tv = "type: samsung-tv\nentity: media_player.tv"

      assert den().answers == ["remote.den"]
      assert answers.(%{"home/loft/speaker.device" => speaker}) == [["media_player.speaker"]]

      assert answers.(%{"home/loft/speaker.device" => speaker, "home/loft/tv.device" => tv}) ==
               [["media_player.tv"]]

      assert answers.(%{"home/loft/loft.room" => "name: The Loft"}) == [[]]
    end
  end

  # A person can write the file of a device before somebody sets it up in Home Assistant.
  describe "what Home Assistant does not have" do
    test "success: with everything there, the plan stays as it is" do
      den = den()
      assert Plan.only(den, fn _entity -> true end) == den
    end

    test "success: a device that is not there is not in the room, and the others do without it" do
      snug = Plan.only(snug([:samsung_tv, :apple_tv]), &(not String.ends_with?(&1, "_tv")))
      assert {snug.devices, snug.tiles, snug.entities} == {[], [], []}

      without_tv = Plan.only(snug([:samsung_tv, :roku]), &(not String.ends_with?(&1, "_tv")))
      assert Enum.map(without_tv.devices, & &1.name) == ["Roku"]

      # The files stay as they are. So the Roku still has the television that its room has there.
      [%{device: roku} = one] = without_tv.things
      assert roku.tv == "home/the-snug/television"
      things = [%{one | device: %{roku | tv: nil}}]
      assert %{without_tv | things: things} == %{snug([:roku]) | place: without_tv.place}
    end

    test "invariant: a device behind a hub is always there, because a hub says nothing about it" do
      den = Plan.only(den(), &(&1 == "remote.den"))
      assert Enum.map(den.devices, & &1.name) == ["Television", "Box", "Player"]
      assert Enum.map(den.tiles, & &1.name) == ["Watch Films", "Watch TV", "Off"]
    end

    test "success: an own way that is not there leaves the one through the hub" do
      den = den(player: "entity: remote.player")
      without = Plan.only(den, &(&1 in ["remote.den", "media_player.den"]))
      {:ok, player} = Plan.device(without, "home/the-den/player")
      assert {:ok, %{entity: "remote.den"}} = Plan.key(player, :ok)
    end
  end

  describe "a device that takes an action" do
    setup do
      {:ok, player} = Plan.device(den(player: "entity: remote.player"), "home/the-den/player")
      {:ok, {:direct, {:if, _condition, own}, by_hub}} = Plan.key(player, :ok)
      %{den: den(player: "entity: remote.player"), own: own, by_hub: by_hub}
    end

    test "success: it has a name for a person, also when the hub has another one", context do
      den = den(player: "name: Film Player\nentity: remote.player")
      assert context.by_hub.data.device == "Player"
      assert Plan.name_of(den, context.by_hub) == {"Film Player", true}
      assert Plan.name_of(den, context.own) == {"Film Player", true}
      assert Plan.name_of(den, %{context.own | entity: "remote.another"}) == nil
    end

    test "success: its name says so when a file hides it", %{own: own} do
      den = den(player: "entity: remote.player\nshow: no")
      assert Plan.name_of(den, own) == {"Player", false}
    end

    test "success: its remote says what reports on it", %{den: den} do
      assert Plan.player(den, "remote.player") == "media_player.player"
      assert Plan.player(den, "remote.den") == nil
    end

    test "success: it gets one key at a time by its own way, and a hub gets them at once",
         context do
      assert Plan.one_at_a_time?(context.den, context.own)
      refute Plan.one_at_a_time?(context.den, context.by_hub)
      refute Plan.one_at_a_time?(context.den, %{context.own | service: "remote.turn_on"})
    end

    test "success: a type can say that it takes them at once" do
      snug = snug([:samsung_tv, :roku])

      for {id, one_at_a_time?} <- [{"television", false}, {"roku", true}] do
        {:ok, device} = Plan.device(snug, "home/the-snug/#{id}")
        {:ok, {:if, _condition, action}} = Plan.key(device, :up)
        assert {id, Plan.one_at_a_time?(snug, action)} == {id, one_at_a_time?}
      end
    end

    test "success: the wake of a push is known, and no other key is one" do
      snug = snug([:apple_tv])
      wake = %{service: "remote.send_command", entity: "remote.snug_apple_tv"}
      assert Plan.wakes?(snug, Map.put(wake, :data, %{command: "wakeup", delay_secs: 0}))
      refute Plan.wakes?(snug, Map.put(wake, :data, %{command: "suspend", delay_secs: 0}))
    end
  end

  describe "a key through the hub" do
    test "success: it goes to its own device, by the command that the hub has for it" do
      assert key(den(), "Watch Films", :ok) == %{
               service: "remote.send_command",
               entity: "remote.den",
               data: %{device: "Player", command: "OK", delay_secs: 0, hold_secs: 0.2}
             }

      assert %{data: %{device: "Television", command: "Return"}} = key(den(), "Watch TV", :back)
    end

    test "invariant: the hub holds each one for a time, because it can miss one that goes up at once" do
      {:ok, television} = Plan.device(den(), "home/the-den/television")
      {:ok, input} = Plan.key(television, :input_hdmi_1)
      [_ | _] = power = for %{power: actions} <- den().tiles, action <- actions, do: action

      for %{data: data} <- [key(den(), "Watch Films", :ok), input | power],
          do: assert(data.hold_secs == 0.2)
    end

    test "invariant: a remote of its own gets no hold, because a long press is another key there" do
      den = den(player: "entity: remote.player")

      assert {:direct, {:if, {"remote.player", ["on"]}, own}, by_hub} =
               key(den, "Watch Films", :ok)

      assert own.data == %{command: "select", delay_secs: 0}
      assert by_hub == key(den(), "Watch Films", :ok)
    end

    test "invariant: the keys of the other devices stay with the hub then" do
      den = den(player: "entity: remote.player")
      assert key(den, "Watch TV", :up) == key(den(), "Watch TV", :up)
      assert key(den, "Watch Films", :volume_up) == {:speaker, "media_player.den"}
    end

    test "failure: a key that the device does not have is no key" do
      [_watch_films, watch_tv] = den().activities
      assert Plan.key(watch_tv, :play_pause) == {:error, :no_such_key}
      assert Plan.device(den(), "home/the-den/radio") == {:error, :unknown_device}
      assert Plan.tile(den(), "home/the-den/radio") == {:error, :unknown_tile}
    end
  end

  describe "the made-up house" do
    test "success: each room has its own devices, by plain names" do
      assert Map.new(made_up(), &{&1.name, Enum.map(&1.devices, fn device -> device.name end)}) ==
               %{
                 "Home" => ["Outside Lights", "Blankets", "Garden Lights"],
                 "Living Room" =>
                   ["Lights", "Reading Lamp", "Ceiling", "Christmas Tree", "Heated Throw"] ++
                     ["TV", "TV Box", "Apple TV", "Game Console", "Speaker"],
                 "Kitchen" =>
                   ["Lights", "Worktop", "Coffee Machine", "Freezer"] ++
                     ["Samsung TV", "Apple TV"],
                 "Bedroom" => ["Lights", "Bedside Lamp", "Electric Blanket", "Roku"],
                 "Guest Room" => ["Samsung TV", "Apple TV"],
                 "Loft" => ["Apple TV"],
                 "Garage" => [],
                 "Porch" => ["Lights", "Porch Light", "Front Door"],
                 "Stairs" => ["Lights", "Stairs Light"]
               }
    end

    test "success: a group of the house has things of several rooms, and a plug can be a light" do
      [home | rooms] = made_up()
      assert home.house?

      assert for(%{group?: true} = group <- home.devices, do: {group.name, OnOff.entities(group)}) ==
               [
                 {"Outside Lights", ["light.porch", "light.garden"]},
                 {"Blankets",
                  ["switch.bedroom_electric_blanket", "switch.living_room_heated_throw"]}
               ]

      living_room = Enum.find(rooms, &(&1.name == "Living Room"))
      lights = Plan.on_off(living_room, living_room.lights)
      assert "switch.living_room_christmas_tree" in OnOff.entities(lights)
      refute "switch.living_room_heated_throw" in OnOff.entities(lights)
    end

    test "success: each room has a tile for what a person can do there, and off if something goes off" do
      assert Map.new(made_up(), &{&1.name, Enum.map(&1.tiles, fn tile -> tile.name end)}) == %{
               "Living Room" => ["Watch TV", "Watch Apple TV", "Play Games", "Off"],
               "Kitchen" => ["Breakfast", "Watch Apple TV", "Watch Samsung TV", "Off"],
               "Bedroom" => ["Watch Roku"],
               "Guest Room" => ["Watch Apple TV", "Off"],
               "Loft" => ["Watch Apple TV", "Off"],
               "Home" => ["Good Night"],
               "Garage" => [],
               "Porch" => [],
               "Stairs" => []
             }
    end

    test "success: each activity of the hub can turn the TV on, with its input, and off can turn it off" do
      tiles = room("Living Room").tiles

      assert for(
               %{power: [%{data: data}]} = tile <- tiles,
               do: {tile.name, data.device, data.command}
             ) ==
               [
                 {"Watch TV", "Living Room TV", "PowerOn"},
                 {"Watch Apple TV", "Living Room TV", "PowerOn"},
                 {"Play Games", "Living Room TV", "PowerOn"},
                 {"Off", "Living Room TV", "PowerOff"}
               ]

      late =
        for %{name: name, television: %{on: on, toggle: toggle, input: [input]}} <- tiles,
            do: {name, for(action <- [on, toggle, input], do: action.data.command)}

      assert late == [
               {"Watch TV", ["PowerOn", "PowerToggle", "InputHdmi1"]},
               {"Watch Apple TV", ["PowerOn", "PowerToggle", "InputHdmi2"]},
               {"Play Games", ["PowerOn", "PowerToggle", "InputHdmi3"]}
             ]
    end

    test "success: only off after Watch Apple TV has a key before it, and the hub sends that one" do
      before =
        for %{before: before} = tile <- room("Living Room").tiles,
            {activity, %{entity: "remote.living_room", data: data}} <- before,
            do: {tile.name, activity, data.device, data.command}

      assert before == [{"Off", "Watch Apple TV", "Living Room Apple TV", "Home"}]
    end

    test "success: a push on Watch Apple TV connects that Apple TV, and no other push does" do
      assert for(
               %{beside: [step]} = tile <- room("Living Room").tiles,
               do: {tile.name, step.action.entity}
             ) ==
               [{"Watch Apple TV", "remote.living_room_apple_tv"}]
    end

    test "success: an Apple TV behind the hub gets its keys over its own remote, or through the hub" do
      assert {:direct, {:if, _condition, own}, by_hub} =
               key(room("Living Room"), "Watch Apple TV", :ok)

      assert {own.entity, own.data.command} == {"remote.living_room_apple_tv", "select"}
      assert {by_hub.entity, by_hub.data.device} == {"remote.living_room", "Living Room Apple TV"}
    end

    test "success: Watch TV has the channels and the other keys of a classic remote, on the box" do
      keys =
        [:channel_up, :channel_down, :menu, :guide, :info, :exit, :list, :red, :green, :yellow] ++
          [:blue, :rewind, :fast_forward, :stop, :record, :digit_0, :digit_9]

      devices = for key <- keys, do: key(room("Living Room"), "Watch TV", key).data.device
      assert Enum.uniq(devices) == ["TV Box"]
    end

    test "success: OK in Play Games is the command that the console knows" do
      assert %{entity: "remote.living_room", data: %{device: "Game Console", command: "A"}} =
               key(room("Living Room"), "Play Games", :ok)
    end

    test "invariant: the page of an old TV cannot turn it on or off" do
      {:ok, tv} = Plan.device(room("Guest Room"), "home/guest-room/samsung-tv")
      assert [:ok, :menu, :input] -- tv.has == []
      assert Enum.filter(tv.has, &(&1 == :power_on or Key.turns_off?(&1))) == []
    end

    test "success: the sound of its player is the one of that TV, one key at a time" do
      guest_room = room("Guest Room")

      for {key, command} <- Enum.zip(@sound, ["KEY_VOLUP", "KEY_VOLDOWN", "KEY_MUTE"]) do
        assert {:if, {"media_player.guest_room_tv", ["on" | _awake]}, action} =
                 key(guest_room, "Watch Apple TV", key)

        assert %{entity: "remote.guest_room_tv", data: %{command: ^command}} = action
        assert Plan.one_at_a_time?(guest_room, action)
        assert Plan.name_of(guest_room, action) == {"Samsung TV", true}
      end
    end

    test "invariant: every activity has the arrows, OK, back, home, and play and pause" do
      assert missing([:up, :down, :left, :right, :ok, :back, :home, :play_pause]) == []
    end

    test "invariant: only the room with a Roku alone has no volume, and one more has no mute" do
      assert missing([:volume_up, :volume_down]) == [
               {"Bedroom", "Watch Roku", :volume_up},
               {"Bedroom", "Watch Roku", :volume_down}
             ]

      assert missing([:mute]) == [
               {"Bedroom", "Watch Roku", :mute},
               {"Loft", "Watch Apple TV", :mute}
             ]
    end

    test "success: a text can go to each Apple TV with a remote of its own, and to the Roku" do
      assert for(
               plan <- made_up(),
               %{keyboard: %{} = way} <- plan.activities,
               uniq: true,
               do: {plan.name, way.remote, way.sensor}
             ) ==
               [
                 {"Living Room", "remote.living_room_apple_tv",
                  "binary_sensor.living_room_apple_tv_keyboard_focus"},
                 {"Kitchen", "remote.kitchen_apple_tv",
                  "binary_sensor.kitchen_apple_tv_keyboard_focus"},
                 {"Bedroom", "remote.bedroom_roku", nil},
                 {"Guest Room", "remote.guest_room_apple_tv",
                  "binary_sensor.guest_room_apple_tv_keyboard_focus"},
                 {"Loft", "remote.loft_apple_tv", "binary_sensor.loft_apple_tv_keyboard_focus"}
               ]
    end

    test "invariant: the link follows what says that a text field is open, and a text waits for its turn" do
      for plan <- made_up(), %{keyboard: %{} = way} <- plan.activities do
        assert List.wrap(way.sensor) -- plan.entities == []
        text = Keyboard.type(way, typed("the news"))
        assert Plan.one_at_a_time?(plan, text)
        assert Plan.name_of(plan, text) == {way.device, true}
      end
    end

    # The keys that a person needs and that an activity does not have.
    defp missing(needed) do
      for plan <- made_up(),
          activity <- plan.activities,
          key <- needed -- activity.has,
          do: {plan.name, activity.name, key}
    end

    defp room(name), do: Enum.find(made_up(), &(&1.name == name))
  end

  # What this key does in an activity.
  defp key(plan, activity, key) do
    {:ok, use} = plan.activities |> Enum.find(&(&1.name == activity)) |> Plan.key(key)
    use
  end
end
