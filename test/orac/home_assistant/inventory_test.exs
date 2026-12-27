defmodule Orac.HomeAssistant.InventoryTest do
  use ExUnit.Case, async: true

  alias Orac.HomeAssistant.Inventory

  @areas [
    %{"area_id" => "loft", "name" => "Loft"},
    %{"area_id" => "stairs", "name" => "The Stairs"}
  ]

  # Home Assistant gives each part of a device its own entry, with the device that it belongs to.
  @devices [
    %{
      "id" => "lamp",
      "area_id" => "loft",
      "manufacturer" => "Sony",
      "model" => "BRAVIA 4K VH2"
    },
    %{"id" => "tv", "manufacturer" => "Samsung", "model" => nil, "model_id" => "UN49MU8000"},
    %{"id" => "strip", "area_id" => "loft"},
    %{"id" => "socket-1", "area_id" => nil, "parent_device_id" => "strip"},
    %{"id" => "socket-2", "area_id" => "stairs", "parent_device_id" => "strip"},
    %{"id" => "somewhere", "area_id" => nil}
  ]

  describe "the areas" do
    test "success: they are in the order of Home Assistant, each with its id and its name" do
      assert inventory([]).areas == [
               %{id: "loft", name: "Loft"},
               %{id: "stairs", name: "The Stairs"}
             ]
    end

    test "success: a thing is in its own area, or else in that of its device, or of the one around that" do
      assert areas(
               own: %{"area_id" => "stairs", "device_id" => "lamp"},
               of_its_device: %{"device_id" => "lamp"},
               of_the_strip: %{"device_id" => "socket-1"},
               of_its_socket: %{"device_id" => "socket-2"}
             ) == [
               own: "stairs",
               of_its_device: "loft",
               of_the_strip: "loft",
               of_its_socket: "stairs"
             ]
    end

    test "failure: a thing can have none, and one that Home Assistant does not list is none" do
      assert areas(
               no_device: %{},
               a_device_with_none: %{"device_id" => "somewhere"},
               a_device_that_is_gone: %{"device_id" => "gone"},
               an_area_that_is_gone: %{"area_id" => "attic"}
             ) == [
               no_device: nil,
               a_device_with_none: nil,
               a_device_that_is_gone: nil,
               an_area_that_is_gone: nil
             ]
    end

    test "success: a thing says whether the area is its own" do
      assert thing(%{"area_id" => "stairs", "device_id" => "lamp"}).own_area?
      refute thing(%{"device_id" => "lamp"}).own_area?
    end

    defp areas(entries), do: for({name, entry} <- entries, do: {name, thing(entry).area})
  end

  # Each device can write there what it wants, also a line break.
  test "invariant: the name of an area and the name of a device are one line" do
    lists = %{
      areas: [%{"area_id" => "loft", "name" => "Loft\nOld"}],
      devices: [%{"id" => "plug", "name" => " Smart\u2028Plug\n"}],
      entities: [entry("switch.plug", %{"device_id" => "plug", "name" => nil})]
    }

    said = %{"switch.plug" => %{name: "Socket", class: "outlet"}}
    inventory = lists |> Inventory.new() |> Inventory.with_names(said)
    assert %{areas: [%{name: "Loft Old"}], things: [%{name: "Smart Plug"}]} = inventory

    # With a name that says nothing, the plug keeps its own one.
    lists = %{lists | devices: [%{"id" => "plug", "name" => " \n"}]}
    inventory = lists |> Inventory.new() |> Inventory.with_names(said)
    assert %{things: [%{name: "Socket"}]} = inventory
  end

  describe "a thing" do
    test "success: it keeps its id, and says what brought it and which device it is a part of" do
      entry = %{"id" => "1a2b", "platform" => "roku", "device_id" => "lamp"}

      assert %{id: "1a2b", entity: "light.one", integration: "roku", device: "lamp", used?: true} =
               thing(entry)
    end

    # Home Assistant refuses an area of its own for such a thing.
    test "success: one with no name of its own is the main part of its device" do
      for {names, main?} <- [
            {%{"name" => nil, "original_name" => nil}, true},
            {%{"name" => "", "original_name" => "Socket 1"}, true},
            {%{"name" => nil, "original_name" => "Socket 2"}, false},
            {%{"name" => "Fountain", "original_name" => nil}, false}
          ] do
        assert thing(Map.put(names, "device_id", "strip")).main? == main?
        refute thing(names).main?
      end
    end

    # The key is the same in each language of Home Assistant, and the name is not.
    test "success: a picture of a camera is a lesser one when its word says that it is small, still or old" do
      for {word, lesser?} <- [
            {%{"translation_key" => "sub", "original_name" => "Klein"}, true},
            {%{"translation_key" => "main", "original_name" => "Gross"}, false},
            {%{"translation_key" => "snapshots_main"}, true},
            {%{"translation_key" => "last_recording"}, true},
            {%{"translation_key" => "live_view"}, false},
            {%{"translation_key" => nil, "original_name" => "Low resolution"}, true},
            {%{"original_name" => "High resolution"}, false},
            {%{}, false}
          ] do
        assert {word, thing(Map.put(word, "entity_id", "camera.one")).lesser?} == {word, lesser?}
        refute thing(word).lesser?
      end
    end

    test "success: it has the maker and the model of its device, or none" do
      assert %{maker: "Sony", model: "BRAVIA 4K VH2"} = thing(%{"device_id" => "lamp"})
      assert %{maker: "Samsung", model: "UN49MU8000"} = thing(%{"device_id" => "tv"})
      assert %{maker: nil, model: nil} = thing(%{"device_id" => "strip"})
      assert %{maker: nil, model: nil} = thing(%{})
    end

    test "success: what is hidden, turned off, a setting or a help against faults is not for a person" do
      for {word, value} <- [
            {"hidden_by", "integration"},
            {"disabled_by", "user"},
            {"entity_category", "config"},
            {"entity_category", "diagnostic"}
          ],
          do: refute(thing(%{word => value}).used?)
    end

    test "success: a switch in a speaker or of a service is a part of it, and one beside a lamp is none" do
      devices = [
        %{"id" => "speaker", "entry_type" => nil},
        %{"id" => "blocker", "entry_type" => "service"},
        %{"id" => "wall", "entry_type" => nil},
        %{"id" => "plug", "entry_type" => nil}
      ]

      entities = [
        entry("media_player.speaker", %{"device_id" => "speaker"}),
        entry("switch.do_not_disturb", %{"device_id" => "speaker"}),
        entry("switch.safe_search", %{"device_id" => "blocker"}),
        entry("light.ceiling", %{"device_id" => "wall"}),
        entry("switch.fountain", %{"device_id" => "wall"}),
        entry("lock.child_lock", %{"device_id" => "plug", "entity_category" => "config"}),
        entry("switch.plug", %{"device_id" => "plug"}),
        entry("media_player.with_no_device", %{"device_id" => nil}),
        entry("switch.with_no_device", %{"device_id" => nil})
      ]

      assert parts(devices, entities) == ["switch.do_not_disturb", "switch.safe_search"]
    end

    test "success: the player with which a voice assistant speaks is a part of it" do
      devices = for id <- ["puck", "speaker"], do: %{"id" => id}

      entities = [
        entry("media_player.puck", %{"device_id" => "puck"}),
        entry("switch.puck_timer_ringing", %{"device_id" => "puck"}),
        entry("assist_satellite.puck", %{"device_id" => "puck"}),
        entry("media_player.speaker", %{"device_id" => "speaker"}),
        entry("assist_satellite.phone", %{"device_id" => nil}),
        entry("media_player.with_no_device", %{"device_id" => nil})
      ]

      assert parts(devices, entities) == ["media_player.puck", "switch.puck_timer_ringing"]
    end

    defp parts(devices, entities) do
      inventory = Inventory.new(%{areas: @areas, devices: devices, entities: entities})
      for %{part?: true, entity: entity} <- inventory.things, do: entity
    end

    # Zigbee2MQTT is a program, and Home Assistant calls it a thing.
    test "success: a service and the bridge of Zigbee2MQTT are no things in the house" do
      for {device, service?} <- [
            {%{"entry_type" => "service"}, true},
            {%{"entry_type" => nil}, false},
            {%{"manufacturer" => "Zigbee2MQTT", "model" => "Bridge"}, true},
            {%{"manufacturer" => "Another One", "model" => "Bridge"}, false},
            {%{"manufacturer" => "Zigbee2MQTT", "model" => "Group"}, false}
          ] do
        devices = [Map.put(device, "id", "one")]
        entities = [entry("switch.permit_join", %{"device_id" => "one"})]

        assert [%{service?: ^service?, part?: ^service?}] =
                 Inventory.new(%{areas: @areas, devices: devices, entities: entities}).things
      end

      refute thing(%{}).service?
    end

    test "success: it has the name and the class that it says itself, and none before that" do
      entries = for id <- ["media_player.tv", "light.lamp", "light.late"], do: entry(id, %{})

      said = %{
        "media_player.tv" => %{name: "TV", class: "tv"},
        "light.lamp" => %{name: "Lamp", class: nil}
      }

      assert for(
               one <- Inventory.with_names(inventory(entries), said).things,
               do: {one.name, one.class}
             ) ==
               [{"TV", "tv"}, {"Lamp", nil}, {nil, nil}]
    end

    # Some speakers have a list of all their stations there, and Orac has no use for it.
    test "success: an LG TV has the names of its inputs, and another player has none" do
      entries =
        for {id, integration} <- [tv: "webostv", speaker: "sonos"],
            do: entry("media_player.#{id}", %{"platform" => integration})

      said = %{name: "One", class: nil, inputs: ["HDMI 1", "Live TV"]}
      said = %{"media_player.tv" => said, "media_player.speaker" => said}

      assert [%{inputs: ["HDMI 1", "Live TV"]}, %{inputs: nil}] =
               Inventory.with_names(inventory(entries), said).things
    end

    test "success: a name that it had before goes when it says nothing any more" do
      with_name =
        Inventory.with_names(inventory([entry("light.one", %{})]), %{
          "light.one" => %{name: "One", class: nil}
        })

      assert [%{name: "One"}] = with_name.things
      assert [%{name: nil}] = Inventory.with_names(with_name, %{}).things
    end

    test "failure: an entry that Orac cannot read costs only itself" do
      lists = %{
        areas: [%{"area_id" => "loft"}, %{"area_id" => "attic", "name" => nil} | @areas],
        devices: [%{"area_id" => "loft"} | @devices],
        entities: [%{"entity_id" => "light.no_id"}, entry("light.one", %{"device_id" => "lamp"})]
      }

      assert %{
               areas: [%{id: "loft"}, %{id: "stairs"}],
               things: [%{entity: "light.one", area: "loft"}]
             } =
               Inventory.new(lists)
    end
  end

  defp thing(entry), do: hd(inventory([entry("light.one", entry)]).things)

  defp inventory(entities),
    do: Inventory.new(%{areas: @areas, devices: @devices, entities: entities})

  defp entry(entity, more),
    do: Map.merge(%{"id" => "id of " <> entity, "entity_id" => entity}, more)

  test "success: an area that came back with its old id is not a removed one" do
    lists = %{areas: [%{"area_id" => "loft", "name" => "Loft"}], devices: [], entities: []}
    assert Inventory.new(lists, ["stairs", "loft"]).removed == ["stairs"]
    lamp = %{"id" => "1", "entity_id" => "light.lamp"}

    assert Inventory.new(%{lists | entities: [lamp]}, ["light.lamp", "light.fan"]).removed == [
             "light.fan"
           ]
  end

  test "success: a thing that was removed twice and is there again is not a removed one" do
    lists = %{areas: [], devices: [], entities: [%{"id" => "1", "entity_id" => "light.lamp"}]}
    assert Inventory.new(lists, ["light.lamp", "light.lamp"]).removed == []
  end

  test "success: what somebody has removed before counts too, until it is there again" do
    now = %Inventory{areas: [%{id: "loft", name: "Loft"}], removed: ["stairs"]}

    assert Inventory.with_removed(now, ["light.fan", "loft", "stairs"]).removed ==
             ["light.fan", "stairs"]
  end

  test "success: the same lists once more are nothing new, also when Orac asked for them later" do
    before = %Inventory{areas: [%{id: "loft", name: "Loft"}], asked: 6}
    assert Inventory.same?(%{before | asked: 7}, before)
    refute Inventory.same?(%{before | areas: []}, before)
    refute Inventory.same?(before, nil)
  end

  test "success: what changed after Orac asked for the lists can be missing, and what changed before is there" do
    assert Inventory.older?(%Inventory{asked: 6}, 7)
    refute Inventory.older?(%Inventory{asked: 7}, 7)
    refute Inventory.older?(%Inventory{asked: 8}, 7)
  end

  test "failure: when nobody knows the time of the question, each change can be missing" do
    assert Inventory.older?(%Inventory{asked: nil}, 7)
  end

  test "success: the kind of a thing is the first part of its entity ID" do
    assert Inventory.kind(Orac.TestInventory.thing("light.loft_lamp", "Lamp", "loft")) == "light"
  end

  describe "a voice device" do
    @voice [
      {"assist_satellite.puck", "Assist satellite"},
      {"media_player.puck", nil},
      {"timer_list.puck", "Timers"},
      {"switch.puck_timer_ringing", "Timer ringing"},
      {"switch.puck_mute", "Mute"},
      {"light.puck", "LED Ring"},
      {"number.puck_gain", "Gain"},
      {"select.puck_wake_word", "Wake word"}
    ]

    test "success: it has the parts that count for an alarm, and its room" do
      parts = for {entity, name} <- @voice, do: part(entity, name, "esphome")

      assert Inventory.voice_devices(inventory(parts), &("room of " <> &1)) == [
               %{
                 device: "puck",
                 room: "room of assist_satellite.puck",
                 satellite: "assist_satellite.puck",
                 speakers: ["media_player.puck"],
                 timers: "timer_list.puck",
                 ringing: "switch.puck_timer_ringing",
                 steady: ["switch.puck_mute", "light.puck", "number.puck_gain"]
               }
             ]
    end

    test "success: one of another make can have no such parts, and an entity of another integration is none" do
      satellite = part("assist_satellite.box", nil, "wyoming")
      from_another = part("media_player.box", nil, "music_assistant")

      assert [%{speakers: [], timers: nil, ringing: nil, steady: []}] =
               Inventory.voice_devices(inventory([satellite, from_another]), fn _entity -> nil end)
    end

    test "success: a phone hears a person too, and it is no voice device" do
      phone = part("sensor.phone_battery", "Battery", "mobile_app")
      assert Inventory.voice_devices(inventory([phone]), fn _entity -> nil end) == []
    end

    defp part(entity, name, integration) do
      %{
        "id" => entity,
        "entity_id" => entity,
        "original_name" => name,
        "platform" => integration,
        "device_id" => "puck"
      }
    end
  end

  describe "the name of a plug and of a camera" do
    @socket %{name: "Desk Lamp Socket", class: "outlet"}

    defp names(devices, entities, said \\ @socket) do
      entities =
        for {id, entry} <- entities, do: Map.merge(%{"id" => id, "entity_id" => id}, entry)

      said = for %{"id" => id} <- entities, into: %{}, do: {id, said}

      inventory = Inventory.new(%{areas: [], devices: devices, entities: entities})
      for thing <- Inventory.with_names(inventory, said).things, do: thing.name
    end

    @plug %{"id" => "plug", "name" => "Smart Plug", "name_by_user" => "Desk Lamp"}
    @outlet %{"device_id" => "plug", "name" => nil}

    test "success: it is that of its device, and the one that a person gave it first" do
      assert names([@plug], [{"switch.a", @outlet}]) == ["Desk Lamp"]
      assert names([%{@plug | "name_by_user" => nil}], [{"switch.a", @outlet}]) == ["Smart Plug"]
    end

    test "success: each outlet of a power strip keeps its own" do
      both = [{"switch.a", @outlet}, {"switch.b", @outlet}]
      assert names([@plug], both) == ["Desk Lamp Socket", "Desk Lamp Socket"]
    end

    test "success: a name that a person gave the entity stays, and so does that of something else" do
      own = %{@outlet | "name" => "Desk Lamp Socket"}
      assert names([@plug], [{"switch.a", own}]) == ["Desk Lamp Socket"]
      siren = %{name: "Desk Lamp Siren", class: nil}
      assert names([@plug], [{"switch.a", @outlet}], siren) == ["Desk Lamp Siren"]
      assert names([], [{"switch.a", @outlet}]) == ["Desk Lamp Socket"]
      assert names([@plug], [{"switch.a", @outlet}], nil) == [nil]
    end

    # The words for its streams are for a person only where they see both.
    test "success: a camera has that of its device, until a second picture of it is there" do
      said = %{name: "Desk Lamp Small", class: nil}
      off = Map.put(@outlet, "disabled_by", "user")

      assert names([@plug], [{"camera.a", @outlet}, {"camera.b", off}], said) ==
               ["Desk Lamp", "Desk Lamp Small"]

      both = [{"camera.a", @outlet}, {"camera.b", @outlet}]
      assert names([@plug], both, said) == ["Desk Lamp Small", "Desk Lamp Small"]
      assert names([@plug], [{"camera.a", @outlet}], nil) == [nil]
    end
  end
end
