defmodule Orac.FilesTest do
  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.{Activity, Device, Fields, Folder, Follow, Memory, Mistake, Place, Standard}
  alias Orac.Files.Word
  alias Orac.HomeAssistant.Inventory
  alias Orac.House.Panel

  # A house that has each line that a file can have.
  @house %{
    "meta/types/my-player.device" => """
    # A player that nobody else has.
    type: player
    fits: my_integration
    keys:
      OK: select
      Prime Video: launch_prime
    inputs:
      Cable: aux
    rename:
      OK: Select
    without: Volume
    ask: Off
    wakes by: OK
    connect first: yes
    more wakes: 2
    keys at once: yes
    """,
    "meta/types/my-player.orac" => "Select, Inputs\n",
    "meta/types/robot.device" => "can: power, modes\noff after: 4 hours\n",
    # A hub that needs more time than the one of Orac's own type.
    "meta/types/harmony.device" => "type: harmony\nhold: 0.3 seconds\n",
    "home/home.location" => "name: Our House\n",
    "home/home.orac" => "Blankets, Outside Lights, Good Night\n",
    "home/anywhere/blankets.device" => """
    type: group
    all: blanket
    """,
    "home/anywhere/outside-lights.device" => """
    type: group
    devices: front-door/lamp, garden/fairy-lights
    """,
    "home/activities/good-night.activity" => """
    start:
      - tv-room: Off
      - blankets: Off
      - front-door/lamp: Off
    """,
    "home/front-door/lamp.device" => """
    type: light
    entity: light.front_door
    """,
    "home/garden/fairy-lights.device" => """
    type: light
    entity: switch.fairy_lights
    """,
    # This folder has another name than its area.
    "home/tv-room/tv-room.room" => """
    area: Living Room
    """,
    "home/tv-room/tv-room.orac" => """
    Watch TV, Watch Apple TV, Off, Lights
    Christmas Tree
    ...
    """,
    "home/tv-room/lamp.device" => """
    type: light
    entity: light.living_room_lamp
    name: Reading Lamp
    """,
    "home/tv-room/christmas-tree.device" => """
    type: switch
    entity: switch.christmas_tree
    """,
    "home/tv-room/samsung-tv.device" => """
    type: tv
    hub: remote.living_room
    hub name: Living Room TV
    sound: sonos
    seen by: sonos
    wakes by: Power
    rename:
      HDMI 1: TV Box
      HDMI 2: Apple TV
      HDMI 3: Steam
    without: HDMI 4, Record
    keys:
      Prime Video: Amazon
    inputs:
      Record Player: Aux
    """,
    "home/tv-room/samsung-tv.orac" => """
    # Samsung TV
    On, Off, HDMI 1, [PlayStation](HDMI 2)
    Remote
    """,
    "home/tv-room/sonos.device" => """
    type: speaker
    entity: media_player.living_room_speaker
    """,
    "home/tv-room/apple-tv.device" => """
    type: apple-tv
    entity: media_player.living_room_apple_tv
    hub: remote.living_room
    hub name: Living Room Apple TV
    sound: sonos
    """,
    "home/tv-room/activities/watch-tv.activity" => """
    hub: remote.living_room
    hub name: Watch TV
    remote: samsung-tv
    input: TV Box
    """,
    "home/tv-room/activities/watch-apple-tv.activity" => """
    name: Movies
    hub: remote.living_room
    hub name: Watch Apple TV
    remote: apple-tv
    before off: Home
    """,
    "home/kitchen/kitchen.room" => "name: The Kitchen\n",
    "home/kitchen/samsung-tv.device" => """
    type: samsung-tv
    entity: media_player.kitchen_tv
    """,
    "home/kitchen/apple-tv.device" => """
    type: apple-tv
    entity: media_player.kitchen_apple_tv
    sound: samsung-tv
    input: HDMI
    """,
    "home/kitchen/activities/watch-apple-tv.activity" => """
    remote: apple-tv
    start:
      - apple-tv: On
      - samsung-tv: On
      - samsung-tv: HDMI
    stop:
      - samsung-tv: Off
      - apple-tv: Off
    """,
    "home/kitchen/freezer.device" => """
    type: switch
    entity: switch.freezer
    ask: Off
    """,
    "home/kitchen/plug.device" => "entity: switch.plug\n",
    "home/bedroom/roku.device" => """
    type: roku
    entity: media_player.bedroom_roku
    """,
    "home/bedroom/blanket.device" => """
    type: blanket
    entity: switch.blanket
    off after: 90 minutes
    """,
    "home/bedroom/heater.device" => """
    type: heater
    entity: switch.heater
    show: no
    """,
    "home/guest-room/chandelier.device" => """
    type: light
    entity: light.bulb_1, light.bulb_2
    """,
    "home/garage/garage.room" => "",
    "home/cellar/cellar.room" => "show: no\n",
    "home/cellar/old-blanket.device" => """
    type: blanket
    entity: switch.old_blanket
    """
  }

  # What a read of these files gives, as a test can look at it: each thing by its id, and each message. In Home Assistant, there is
  # nothing in these areas.
  defp read(files, names \\ nil, areas \\ nil, outlets \\ [], inputs \\ %{}) do
    areas = areas && Follow.rooms(files, %Inventory{areas: areas}, %Memory{})
    {houses, mistakes} = Files.read(files, names, areas, outlets, inputs)
    places = Enum.flat_map(houses, &[&1 | &1.rooms])
    things = Enum.flat_map(places, &[&1 | &1.devices ++ &1.activities])
    %{things: Map.new(things, &{&1.id, &1}), messages: Enum.map(mistakes, &Mistake.message/1)}
  end

  # The house with other files in it.
  defp change(files), do: Map.merge(@house, files)

  # The ids of the things that are not the same in both.
  defp changed(before, now) do
    ids = Enum.uniq(Map.keys(before) ++ Map.keys(now))
    ids |> Enum.reject(&(before[&1] == now[&1])) |> Enum.sort()
  end

  # The words on the keys of a device.
  defp words(%Device{type: type}), do: for(%{words: [word | _old]} <- type.keys, do: word)

  # Each way to a key: the command of the device itself, and the one of its hub.
  defp ways(device, key) do
    [found] = for %{key: ^key} = one <- device.type.keys, do: {one.command, one.by_hub}
    found
  end

  setup_all do
    read(@house)
  end

  describe "a whole house" do
    test "success: it has no mistake", %{messages: messages} do
      assert messages == []
    end

    test "invariant: it has each line that a file can have" do
      kinds = [
        device: "home/",
        activity: "home/",
        room: "home/",
        location: "home/",
        type: "meta/types/"
      ]

      for {kind, folder} <- kinds, {_name, word, _how, _says} <- Fields.lines(kind) do
        ending = if kind == :type, do: ".device", else: ".#{kind}"

        texts =
          for {path, text} <- @house,
              String.starts_with?(path, folder),
              Path.extname(path) == ending,
              do: text

        assert Enum.any?(texts, &(&1 =~ ~r/^#{word}:/m)),
               "no example has the line #{word}: for a #{kind}"
      end
    end

    test "success: the house has the name and the rooms", %{things: things} do
      assert %Place{name: "Our House"} = things["home"]

      assert Enum.map(things["home"].rooms, & &1.name) ==
               [
                 "Bedroom",
                 "Cellar",
                 "Front Door",
                 "Garage",
                 "Garden",
                 "Guest Room",
                 "Living Room",
                 "The Kitchen"
               ]
    end

    # The guide has asked for it once.
    test "success: the old line for the address of Home Assistant is no mistake", %{
      things: things
    } do
      for old <- ["home assistant: http://homeassistant.local", "Home Assistant:"] do
        files = change(%{"home/home.location" => old <> "\nname: Our House\n"})
        assert read(files) == %{things: things, messages: []}
      end
    end

    test "failure: in the file of a device, that line is one" do
      files = %{"home/kitchen/a.device" => "type: light\nentity: light.a\nhome assistant: here\n"}

      assert ["kitchen/a.device, line 3: a device has no line home assistant" <> _] =
               read(change(files)).messages
    end

    # The guide had this word once.
    test "success: with Modes on a panel, after can or after without, there is no message" do
      files = %{
        "home/tv-room/lamp.orac" => "On, Modes\nModes\nBrightness\n",
        "home/tv-room/tv-room.orac" => "Lamp\n...\n",
        "meta/types/robot.device" => "can: power, modes\n",
        "meta/types/robot.orac" => "On, Modes\n",
        "meta/types/old-robot.device" => "type: robot\nwithout: Modes\n"
      }

      assert %{messages: []} = read(change(files))
    end

    test "success: a room is a folder, and it can have the name of another area", %{
      things: things
    } do
      assert %Place{name: "Living Room", area: "Living Room"} = things["home/tv-room"]

      assert %Place{name: "Garage", area: nil, devices: [], activities: []} =
               things["home/garage"]
    end

    test "success: two lines are a whole device", %{things: things} do
      assert %Device{name: "Christmas Tree", entities: ["switch.christmas_tree"], hub: nil} =
               tree = things["home/tv-room/christmas-tree"]

      assert tree.type.is == ["switch"]
      assert words(tree) == ["On", "Off"]
    end

    test "success: a thing behind a hub has the keys of the hub, without what its file leaves out",
         %{things: things} do
      tv = things["home/tv-room/samsung-tv"]

      assert tv.hub == %{entity: "remote.living_room", name: "Living Room TV"}
      assert {tv.sound, tv.seen_by} == {"home/tv-room/sonos", "home/tv-room/sonos"}
      assert tv.type.wakes_by == :power
      assert ways(tv, :input_hdmi_1) == {nil, "InputHdmi1"}
      assert ways(tv, "Prime Video") == {nil, "Amazon"}
      assert "TV Box" in words(tv)
      assert "Record Player" in words(tv)
      refute "HDMI 4" in words(tv)
      refute "Record" in words(tv)
    end

    test "success: with an entity too, a thing keeps both ways to its keys", %{things: things} do
      apple_tv = things["home/tv-room/apple-tv"]

      assert apple_tv.entities == ["media_player.living_room_apple_tv"]
      assert ways(apple_tv, :ok) == {"select", "Select"}
    end

    test "success: a player can say the input of its TV", %{things: things} do
      assert %Device{input: :input_hdmi, sound: "home/kitchen/samsung-tv"} =
               things["home/kitchen/apple-tv"]
    end

    test "success: a chandelier has all its bulbs", %{things: things} do
      assert %Device{name: "Chandelier", entities: ["light.bulb_1", "light.bulb_2"]} =
               things["home/guest-room/chandelier"]
    end

    test "success: a thing goes off after its own time, or after the one of its type", %{
      things: things
    } do
      assert things["home/bedroom/blanket"].type.off_after == 90 * 60
      assert things["home/bedroom/heater"].type.off_after == 2 * 60 * 60
      assert things["home/tv-room/christmas-tree"].type.off_after == nil
    end

    test "success: that time can also be one hour or one minute" do
      for {time, seconds} <- [{"1 hour", 60 * 60}, {"1 minute", 60}] do
        fan = "type: heater\nentity: switch.fan\noff after: #{time}\n"
        %{messages: [], things: things} = read(%{"home/loft/fan.device" => fan})
        assert {time, things["home/loft/fan"].type.off_after} == {time, seconds}
      end
    end

    test "success: a freezer asks before its Off", %{things: things} do
      assert things["home/kitchen/freezer"].type.ask == [:power_off]
    end

    test "success: a thing with show: no is there, and nobody sees it", %{things: things} do
      assert things["home/bedroom/heater"].show? == false
      assert things["home/bedroom/blanket"].show? == true
    end

    test "success: with show: no in the file of a room, nobody sees its things either", %{
      things: things
    } do
      assert things["home/bedroom"].show? == true
      assert things["home/cellar"].show? == false
      assert things["home/cellar/old-blanket"].show? == false
      assert things["home/blankets"].members == ["home/bedroom/blanket"]
    end

    test "success: a plug with no type says that nobody knows what is in it", %{things: things} do
      assert %Device{named?: false, type: %{id: "switch"}} = things["home/kitchen/plug"]
      assert %Device{named?: true} = things["home/kitchen/freezer"]
    end

    test "success: one that Home Assistant calls an outlet works, and it asks before its Off" do
      %{things: things} = read(@house, nil, nil, ["switch.plug", "switch.freezer"])
      assert %Device{named?: false, outlet?: true, type: type} = things["home/kitchen/plug"]
      assert type.ask == [:power_off]

      assert changed(read(@house).things, things) == ["home", "home/kitchen", "home/kitchen/plug"]
    end

    test "success: the questions of its own file count too" do
      files = %{"home/loft/a.device" => "entity: switch.a\nask: On\n"}

      assert %{outlet?: true, type: type} =
               read(files, nil, nil, ["switch.a"]).things["home/loft/a"]

      assert type.ask == [:power_off, :power_on]
    end

    test "success: with ask: no, nothing asks, also before the Off of an outlet or of what a type says" do
      files = %{
        "home/loft/a.device" => "entity: switch.a\nask: no\n",
        "home/loft/b.device" => "type: cold\nentity: switch.b\nask: No\n",
        "home/loft/c.device" => "type: cold\nentity: switch.c\n",
        "meta/types/cold.device" => "type: switch\nask: Off\n"
      }

      %{messages: [], things: things} = read(files, nil, nil, ["switch.a"])
      assert %{outlet?: true, type: %{ask: [], never_asks?: true}} = things["home/loft/a"]
      assert %{ask: [], never_asks?: true} = things["home/loft/b"].type
      assert %{ask: [:power_off], never_asks?: false} = things["home/loft/c"].type
    end

    test "invariant: a plug with several entities waits until each of them is an outlet" do
      files = %{"home/loft/a.device" => "entity: switch.a, switch.b\n"}

      for {outlets, works?} <- [{["switch.b"], false}, {["switch.b", "switch.a"], true}] do
        assert read(files, nil, nil, outlets).things["home/loft/a"].outlet? == works?
      end
    end
  end

  # A person copies these. The house above and the made-up one have no mistake, and other tests look at what their files do.
  describe "each example on the page for people" do
    setup do
      {:ok, made_up} = Folder.read("priv/made-up-house")
      known? = fn {path, _text} -> is_map_key(@house, path) or is_map_key(made_up, path) end
      {known, new} = Enum.split_with(examples(), known?)
      %{made_up: made_up, known: known, new: new}
    end

    test "invariant: a file of one of these houses is the same there", context do
      assert [_ | _] = context.known

      for {path, text} <- context.known do
        theirs = [@house[path], context.made_up[path]]
        assert text in theirs, "#{path} is another one in both houses"
      end
    end

    test "invariant: another file gives no mistake in the made-up house", context do
      assert [_ | _] = context.new
      receiver = "type: receiver\nentity: media_player.receiver\n"
      house = Map.put(context.made_up, "home/kitchen/receiver.device", receiver)

      for {path, text} <- context.new,
          do: assert({path, read(Map.put(house, path, text)).messages} == {path, []})
    end

    # Each one with the path of its file.
    defp examples do
      page = File.read!("docs/files.md")
      blocks = Regex.scan(~r/^([^\n]+)\n\n```(\w+)\n(.+?)^```$/ms, page)
      # Each fence on the page belongs to one of these.
      assert length(Regex.scan(~r/^ *```/m, page)) == 2 * length(blocks)

      Enum.flat_map(blocks, fn [_all, before, language, text] ->
        example(path(before), language, text)
      end)
    end

    defp path(before),
      do: with([_all, path] <- Regex.run(~r/`config\/([^`]+)`:$/, before), do: path)

    defp example(nil, "yaml", text), do: [with_no_path(text)]
    # The folders, and two messages.
    defp example(nil, _no_file, _text), do: []
    defp example(path, _language, text), do: [{path, text}]

    # The page says in words where these belong. When it has only some lines of a file, the others come from here.
    defp with_no_path("type: light\n" <> _more = lamp),
      do: {"home/living-room/lamp.device", lamp}

    defp with_no_path("remote: samsung-tv\n" <> _more = activity),
      do: {"home/kitchen/activities/watch-tv.activity", activity}

    # No other thing in that room has a name for an input of this TV.
    defp with_no_path("inputs:\n" <> _more = inputs),
      do: {"home/porch/lg-tv.device", "type: lg-tv\nentity: media_player.lg_tv\n" <> inputs}
  end

  describe "a group" do
    test "success: it takes everything of a type, or the devices that it names", %{things: things} do
      assert things["home/blankets"].members == ["home/bedroom/blanket"]

      assert things["home/outside-lights"].members == [
               "home/front-door/lamp",
               "home/garden/fairy-lights"
             ]
    end

    test "success: all the lights of a room are one", %{things: things} do
      assert %Device{name: "Lights", members: ["home/tv-room/lamp"]} =
               things["home/tv-room/lights"]

      refute is_map_key(things, "home/bedroom/lights")
    end

    test "invariant: each name that no person wrote is one of Orac's own" do
      files = %{
        "home/den/fernseher.device" => "type: apple-tv\nentity: media_player.den",
        "home/den/leselampe.device" => "type: light\nentity: light.den"
      }

      %{messages: [], things: things} = read(files)

      {own, others} =
        things |> Map.values() |> Enum.map(& &1.name) |> Enum.split_with(&Word.own?/1)

      assert Enum.sort(own) == ["Home", "Lights", "Watch Fernseher"]
      assert Enum.sort(others) == ["Den", "Fernseher", "Leselampe"]
    end

    test "success: a person's own group with the name Lights takes its place" do
      files = %{
        "home/tv-room/lights.device" => "type: group\ndevices: christmas-tree\nname: All Lights\n"
      }

      %{messages: messages, things: %{"home/tv-room/lights" => lights}} = read(change(files))
      assert messages == []
      assert {lights.name, lights.members} == {"All Lights", ["home/tv-room/christmas-tree"]}
    end

    test "invariant: all leaves out what is hidden, and what is in another room" do
      files = %{
        "home/kitchen/all.device" => "type: group\nall: switch\n",
        "home/anywhere/all.device" => "type: group\nall: heater\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == []
      assert things["home/kitchen/all"].members == ["home/kitchen/freezer", "home/kitchen/plug"]
      assert things["home/all"].members == ["home/bedroom/blanket"]
    end
  end

  describe "an activity" do
    test "success: the hub does its steps, and a key can go out before the Off", %{things: things} do
      assert %Activity{
               name: "Movies",
               hub: %{entity: "remote.living_room", name: "Watch Apple TV"},
               remote: "home/tv-room/apple-tv",
               before_off: :home
             } = things["home/tv-room/watch-apple-tv"]
    end

    test "success: with a hub, it can say the input of the TV, by the name that a person gave it",
         %{
           things: things
         } do
      assert things["home/tv-room/watch-tv"].input == :input_hdmi_1

      files = %{
        "home/tv-room/activities/listen.activity" =>
          "hub: remote.living_room\nhub name: Listen\ninput: Record Player\n"
      }

      %{messages: messages, things: %{"home/tv-room/listen" => listen}} = read(change(files))
      assert messages == []
      assert {listen.remote, listen.input} == {nil, "Record Player"}
    end

    test "success: with no hub, it has its own steps in their order", %{things: things} do
      watch = things["home/kitchen/watch-apple-tv"]

      assert for(%{thing: thing, key: key} <- watch.start, do: {thing, key}) == [
               {"home/kitchen/apple-tv", :power_on},
               {"home/kitchen/samsung-tv", :power_on},
               {"home/kitchen/samsung-tv", :input_hdmi}
             ]

      assert for(%{thing: thing, key: key} <- watch.stop, do: {thing, key}) == [
               {"home/kitchen/samsung-tv", :power_off},
               {"home/kitchen/apple-tv", :power_off}
             ]
    end

    test "success: one for the whole house can name a room, a group and a device", %{
      things: things
    } do
      assert for(%{thing: thing, key: :power_off} <- things["home/good-night"].start, do: thing) ==
               ["home/tv-room", "home/blankets", "home/front-door/lamp"]
    end

    test "success: a step can name a thing by the folders of its file too" do
      files = %{
        "home/activities/party.activity" =>
          "start:\n  - anywhere/blankets: Off\n  - home/anywhere/outside-lights: On\n"
      }

      %{messages: messages, things: %{"home/party" => party}} = read(change(files))
      assert messages == []

      assert for(%{thing: thing, key: key} <- party.start, do: {thing, key}) ==
               [{"home/blankets", :power_off}, {"home/outside-lights", :power_on}]
    end

    test "success: a step can name a thing that has only a picture for its name" do
      files = %{
        "home/loft/sofa.device" => "type: light\nentity: light.sofa\nname: 🛋\n",
        "home/loft/tree.device" => "type: light\nentity: light.tree\nname: 🎄\n",
        "home/loft/activities/evening.activity" => "start:\n  - 🎄: On\n"
      }

      assert %{messages: [], things: %{"home/loft/evening" => evening}} = read(files)
      assert [%{thing: "home/loft/tree", key: :power_on}] = evening.start
    end

    test "success: a player brings its own, and needs no file for it", %{things: things} do
      assert %Activity{name: "Watch Roku", remote: "home/bedroom/roku", start: []} =
               things["home/bedroom/watch-roku"]
    end

    @attic_tv "type: samsung-tv\nentity: media_player.attic\n"
    @attic_roku "type: roku\nentity: media_player.a\n"

    test "success: a TV brings one too, in a room with no player" do
      %{messages: [], things: things} = read(change(%{"home/attic/tv.device" => @attic_tv}))

      assert %Activity{name: "Watch TV", remote: "home/attic/tv", start: []} =
               things["home/attic/watch-tv"]

      assert %Place{off: "home/attic/off", rows: rows} = things["home/attic"]

      assert rows == [
               [{:tile, "home/attic/watch-tv", nil}, {:tile, "home/attic/off", nil}],
               [:rest]
             ]
    end

    test "success: it stays beside one of a file, and a file with the same name takes its place" do
      games = "remote: tv\nstart:\n  - tv: On\n  - tv: HDMI\n"

      files = %{
        "home/attic/tv.device" => @attic_tv,
        "home/attic/activities/play-games.activity" => games
      }

      %{messages: [], things: things} = read(change(files))
      assert %Activity{start: [_on, _hdmi]} = things["home/attic/play-games"]
      assert %Activity{start: [], remote: "home/attic/tv"} = things["home/attic/watch-tv"]

      own = Map.put(files, "home/attic/activities/watch-tv.activity", "name: TV\n" <> games)
      %{messages: [], things: things} = read(change(own))
      assert %Activity{name: "TV", start: [_on, _hdmi]} = things["home/attic/watch-tv"]
    end

    # The types that come with Orac, and that a TV can have.
    for {"meta/types/" <> file, text} <- Standard.files(),
        text =~ ~r/^type: tv$/m and file != "philips-tv.device" do
      @tag type: Path.rootname(file)
      test "success: beside a player, each TV of a maker brings one too: #{file}", %{type: type} do
        files = %{
          "home/attic/tv.device" => "type: #{type}\nentity: media_player.attic\n",
          "home/attic/roku.device" => @attic_roku
        }

        %{messages: [], things: things} = read(change(files))

        assert %Activity{remote: "home/attic/tv", beside_a_player?: true} =
                 things["home/attic/watch-tv"]

        assert [[{:tile, "home/attic/watch-roku", _}, {:tile, "home/attic/watch-tv", _}, off], _] =
                 things["home/attic"].rows

        assert off == {:tile, "home/attic/off", nil}
      end
    end

    test "success: a file for something else in the room takes no TV its own away" do
      films = "remote: roku\nstart:\n  - tv: On\n  - tv: HDMI\n"

      files = %{
        "home/attic/tv.device" => @attic_tv,
        "home/attic/roku.device" => @attic_roku,
        "home/attic/activities/films.activity" => films,
        "home/loft/activities/watch-tv.activity" => "remote: attic/tv\nstart:\n  - attic/tv: On\n"
      }

      %{messages: [], things: things} = read(change(files))
      assert %Activity{remote: "home/attic/tv"} = things["home/attic/watch-tv"]
    end

    for {what, files} <- [
          {"with no remote of its own, beside a player,",
           %{
             "home/attic/tv.device" => "type: tv\nentity: media_player.attic\n",
             "home/attic/roku.device" => @attic_roku
           }},
          {"that Home Assistant can turn on only for a while, beside a player,",
           %{
             "home/attic/tv.device" => "type: philips-tv\nentity: media_player.attic\n",
             "home/attic/roku.device" => @attic_roku
           }},
          {"with no arrows any more, beside a player,",
           %{
             "home/attic/tv.device" => @attic_tv <> "without: Remote\n",
             "home/attic/roku.device" => @attic_roku
           }},
          {"that its player turns on and off",
           %{
             "home/attic/tv.device" => @attic_tv <> "without: On, Off\n",
             "home/attic/roku.device" => @attic_roku
           }},
          {"that nobody sees, beside a player,",
           %{
             "home/attic/tv.device" => @attic_tv <> "show: no\n",
             "home/attic/roku.device" => @attic_roku
           }},
          {"beside a player, and beside a file with its remote,",
           %{
             "home/attic/tv.device" => @attic_tv,
             "home/attic/roku.device" => @attic_roku,
             "home/attic/activities/the-news.activity" => "remote: tv\nstart:\n  - tv: TV\n"
           }},
          {"beside a player, and beside a file with the same name for people,",
           %{
             "home/attic/tv.device" => @attic_tv,
             "home/attic/roku.device" => @attic_roku,
             "home/attic/activities/films.activity" => "name: watch tv\nremote: roku\n"
           }},
          {"beside a player with the same name",
           %{
             "home/attic/tv.device" => @attic_tv,
             "home/attic/roku.device" => @attic_roku <> "name: TV\n"
           }},
          {"beside an activity of a hub",
           %{
             "home/attic/tv.device" => @attic_tv,
             "home/attic/activities/films.activity" => "hub: remote.attic\nhub name: Films\n"
           }},
          {"whose own file nobody can read",
           %{
             "home/attic/tv.device" => @attic_tv,
             "home/attic/activities/watch-tv.activity" => "remote:tv\n"
           }},
          {"with no key for on", %{"home/attic/tv.device" => @attic_tv <> "without: On\n"}},
          {"behind a hub",
           %{"home/attic/tv.device" => @attic_tv <> "hub: remote.attic\nhub name: TV\n"}},
          {"that nobody sees", %{"home/attic/tv.device" => @attic_tv <> "show: no\n"}},
          {"of the whole house", %{"home/anywhere/tv.device" => @attic_tv}}
        ] do
      test "invariant: a TV #{what} brings none" do
        %{things: things} = read(change(unquote(Macro.escape(files))))
        assert for(id <- Map.keys(things), id =~ "watch-tv", do: id) == ["home/tv-room/watch-tv"]
      end
    end
  end

  describe "a panel" do
    test "success: a thing with no panel of its own has the one of its type", %{things: things} do
      assert things["home/tv-room/lamp"].rows == [[{:block, :brightness}, {:block, :colours}]]
      assert things["home/tv-room/christmas-tree"].rows == []

      assert [_on_and_off, [{:block, :volume}, {:key, :skip_back, nil} | _]] =
               things["home/tv-room/sonos"].rows

      assert things["home/kitchen/samsung-tv"].rows == [
               [
                 {:key, :power, nil},
                 {:key, :power_on, nil},
                 {:key, :power_off, nil},
                 {:key, :sleep, nil},
                 {:block, :inputs},
                 :rest
               ],
               [{:block, :remote}]
             ]
    end

    test "success: a panel beside the thing counts before the one of its type", %{things: things} do
      tv = things["home/tv-room/samsung-tv"]

      assert tv.rows == [
               [{:key, :power_on, nil}, {:key, :power_off, nil}, {:key, :input_hdmi_1, nil}] ++
                 [{:key, :input_hdmi_2, "PlayStation"}],
               [{:block, :remote}]
             ]

      assert [[{:key, :power, nil} | _more], [{:block, :remote}]] = tv.standard
    end

    test "success: the row of a room has its activities, its Off and its lights", %{
      things: things
    } do
      assert %Place{off: "home/kitchen/off", rows: rows} = things["home/kitchen"]

      tiles = ["watch-apple-tv", "watch-samsung-tv", "off"]
      assert rows == [for(tile <- tiles, do: {:tile, "home/kitchen/" <> tile, nil}), [:rest]]

      assert %Place{off: nil} = things["home/bedroom"]
    end

    test "success: the things of a room are in the order of a standard panel" do
      files = %{
        "home/attic/speaker.device" => "type: speaker\nentity: media_player.a\n",
        "home/attic/tv.device" => "type: tv\nentity: media_player.b\n",
        "home/attic/robot.device" => "type: robot\nentity: vacuum.c\n",
        "home/attic/plug.device" => "type: switch\nentity: switch.d\n",
        "home/attic/b.device" => "type: light\nentity: light.e\n",
        "home/attic/a.device" => "type: light\nentity: light.f\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == []

      assert Enum.map(things["home/attic"].devices, & &1.name) ==
               ~w(Lights A B Plug Robot TV Speaker)
    end

    test "success: a number in a name goes by its size, among the rooms and in a room" do
      files = %{
        "home/bay-10/bay-10.room" => "",
        "home/bay-9/lamp-10.device" => "type: light\nentity: light.a\n",
        "home/bay-9/lamp-9.device" => "type: light\nentity: light.b\n",
        "home/bay-9/tv.device" => "type: tv\nentity: media_player.c\n",
        "home/bay-9/activities/channel-10.activity" => "remote: tv\nstart:\n  - tv: On\n",
        "home/bay-9/activities/channel-9.activity" => "remote: tv\nstart:\n  - tv: On\n"
      }

      %{messages: messages, things: things} = read(files)
      assert messages == []
      names = fn things -> Enum.map(things, & &1.name) end
      bay = things["home/bay-9"]

      assert [names.(things["home"].rooms), names.(bay.devices), names.(bay.activities)] == [
               ["Bay 9", "Bay 10"],
               ["Lights", "Lamp 9", "Lamp 10", "TV"],
               ["Channel 9", "Channel 10", "Watch TV"]
             ]
    end

    test "success: a room can say its own order", %{things: things} do
      assert things["home/tv-room"].rows == [
               for(
                 name <- ~w(watch-tv watch-apple-tv off lights),
                 do: {:tile, "home/tv-room/#{name}", nil}
               ),
               [{:tile, "home/tv-room/christmas-tree", nil}],
               [:rest]
             ]
    end

    test "success: a house can name its rooms, and then these come first" do
      files = %{"home/home.orac" => "Good Night\nThe Kitchen, tv-room\n"}

      %{messages: messages, things: %{"home" => house}} = read(change(files))
      assert messages == []
      assert house.rows == [[{:tile, "home/good-night", nil}]]

      assert Enum.map(house.rooms, & &1.name) ==
               [
                 "The Kitchen",
                 "Living Room",
                 "Bedroom",
                 "Cellar",
                 "Front Door",
                 "Garage",
                 "Garden",
                 "Guest Room"
               ]
    end

    # Then the person wants only another order of them. The groups of the house would be on no page.
    test "success: a house that names only rooms keeps what is for all of it" do
      %{things: %{"home" => without_a_file}} = read(Map.delete(@house, "home/home.orac"))

      %{messages: messages, things: %{"home" => house}} =
        read(change(%{"home/home.orac" => "Garden\n"}))

      assert messages == []
      assert hd(house.rooms).name == "Garden"
      assert house.rows == without_a_file.rows
      assert {:tile, "home/blankets", nil} in List.flatten(house.rows)
    end

    test "success: a panel can have a thing of another room, by its path" do
      files = %{"home/bedroom/bedroom.orac" => "[Hall](front-door/lamp), ...\n"}

      %{messages: messages, things: %{"home/bedroom" => room}} = read(change(files))
      assert messages == []
      assert room.rows == [[{:tile, "home/front-door/lamp", "Hall"}, :rest]]
    end

    test "success: it can name a thing by the folders of its file too" do
      files = %{
        "home/home.orac" => "anywhere/blankets, activities/good-night\n",
        "home/bedroom/bedroom.orac" => "tv-room/activities/watch-tv, anywhere/blankets\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == []

      assert things["home"].rows ==
               [[{:tile, "home/blankets", nil}, {:tile, "home/good-night", nil}]]

      assert things["home/bedroom"].rows ==
               [[{:tile, "home/tv-room/watch-tv", nil}, {:tile, "home/blankets", nil}]]
    end

    test "invariant: the name of a file counts before the same name of another thing" do
      files = %{
        "home/bedroom/ceiling.device" => "type: light\nentity: light.ceiling\nname: Lights\n",
        "home/bedroom/bedroom.orac" => "Lights, Ceiling\n",
        "home/anywhere/all.device" => "type: group\nall: light\nname: Garden\n",
        "home/home.orac" => "All\nGarden\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == []

      assert things["home/bedroom"].rows ==
               [[{:tile, "home/bedroom/lights", nil}, {:tile, "home/bedroom/ceiling", nil}]]

      assert things["home"].rows == [[{:tile, "home/all", nil}]]
      assert hd(things["home"].rooms).id == "home/garden"
    end

    test "success: that of a group names its things as its file does, also by their paths" do
      files = %{
        "home/anywhere/pair.device" => "type: group\ndevices: front-door/lamp, tv-room/lamp\n",
        "home/anywhere/pair.orac" => "Brightness\ntv-room/lamp, front-door/lamp\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == []

      assert things["home/pair"].rows == [
               [{:block, :brightness}],
               [{:tile, "home/tv-room/lamp", nil}, {:tile, "home/front-door/lamp", nil}]
             ]
    end

    test "success: the one of an activity is beside it, also when a player brings the activity" do
      files = %{
        "home/tv-room/activities/watch-tv.orac" => "Guide\n",
        "home/bedroom/activities/watch-roku.orac" => "Home, OK\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == []
      assert things["home/tv-room/watch-tv"].rows == [[{:key, :guide, nil}]]
      assert things["home/bedroom/watch-roku"].rows == [[{:key, :home, nil}, {:key, :ok, nil}]]
    end

    test "failure: one in the wrong folder of its room says which folder is the right one", %{
      things: before
    } do
      files = %{
        "home/tv-room/watch-tv.orac" => "Guide\n",
        "home/tv-room/activities/sonos.orac" => "Mute\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert changed(before, things) == []

      assert messages == [
               "tv-room/activities/sonos.orac: put this file into the folder tv-room",
               "tv-room/watch-tv.orac: put this file into the folder tv-room/activities"
             ]
    end

    test "invariant: a word that nobody knows keeps its place" do
      files = %{"home/tv-room/lamp.orac" => "On, Brightnes\n"}

      %{messages: messages, things: %{"home/tv-room/lamp" => lamp}} = read(change(files))

      assert messages == [
               "tv-room/lamp.orac, line 1: a light has no Brightnes. Is it Brightness?"
             ]

      assert lamp.rows == [[{:key, :power_on, nil}, {:unknown, "Brightnes"}]]
    end

    test "success: with the parts that the thing has, the rows make the panel for a screen", %{
      things: things
    } do
      %{rows: rows, standard: standard} = things["home/tv-room/samsung-tv"]
      has = %{keys: [power_on: "On", input_hdmi_1: "TV Box", input_hdmi_2: "Apple TV", up: "Up"]}

      assert Panel.new(rows, standard, has).rows == [
               [
                 {:key, :power_on, "On"},
                 {:key, :input_hdmi_1, "TV Box"},
                 {:key, :input_hdmi_2, "PlayStation"}
               ],
               [{:block, :remote}]
             ]
    end
  end

  describe "a type" do
    test "success: a person's own type builds on one of Orac, with a panel beside it" do
      files = %{"home/garage/player.device" => "type: my-player\nentity: media_player.garage\n"}

      %{messages: messages, things: %{"home/garage/player" => player}} = read(change(files))
      assert messages == []
      assert player.type.is == ["my-player", "player"]
      assert words(player) == ["On", "Off", "Select", "Prime Video", "Cable"]
      assert ways(player, :ok) == {"select", nil}
      assert {player.type.ask, player.type.wakes_by} == {[:power_off], :ok}
      assert player.rows == [[{:key, :ok, nil}, {:block, :inputs}]]
    end

    test "success: a person's own type counts before the one of Orac, also for those that build on it" do
      files = %{
        "meta/types/switch.device" => "type: switch\nask: Off\n",
        "meta/types/light.orac" => "Brightness\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == []
      assert things["home/tv-room/christmas-tree"].type.ask == [:power_off]
      assert things["home/bedroom/heater"].type.ask == [:power_off]
      assert things["home/tv-room/lamp"].rows == [[{:block, :brightness}]]
    end

    # Else one push would turn the freezer off with no question.
    test "failure: with a wrong word in the file of a type, no device of that type is there" do
      files = %{
        "meta/types/cold.device" => "type: switch\naks: Off\n",
        "home/kitchen/freezer.device" => "type: cold\nentity: switch.freezer\n"
      }

      %{messages: messages, things: things} = read(change(files))
      refute is_map_key(things, "home/kitchen/freezer")

      assert messages == [
               "meta/types/cold.device, line 2: a type has no line aks. Is it ask?",
               "kitchen/freezer.device, line 1: the type cold has a mistake in its own file"
             ]
    end

    for {what, line} <- [
          entity: "entity: light.living_room_lamp",
          hub: "hub: remote.living_room",
          "service in a key": "keys:\n  OK: lock.unlock",
          "list of entities": "devices:\n  - lamp",
          address: "keys:\n  OK: http://homeassistant.local"
        ] do
      test "failure: a type that names something of a house counts for nothing: #{what}" do
        files = %{
          "meta/types/strange.device" => "type: player\n" <> unquote(line) <> "\n",
          "home/garage/player.device" => "type: strange\nentity: media_player.garage\n"
        }

        assert %{messages: [strange, player], things: things} = read(change(files))

        assert strange =~
                 "meta/types/strange.device, line 2: a type names nothing of a house, so take this line out"

        assert player ==
                 "garage/player.device, line 1: the type strange has a mistake in its own file"

        refute is_map_key(things, "home/garage/player")
      end
    end

    test "failure: two types that build on each other both say so" do
      files = %{"meta/types/a.device" => "type: b\n", "meta/types/b.device" => "type: a\n"}

      assert read(files).messages == [
               "meta/types/a.device, line 1: a builds on b, and b builds on a, so one of them needs another type",
               "meta/types/b.device, line 1: b builds on a, and a builds on b, so one of them needs another type"
             ]
    end
  end

  describe "a mistake" do
    @freezer ["type: switch", "entity: switch.freezer", "ask: Off"]

    # A device is missing when nobody can read a line that it needs, also when the word of that line has the mistake.
    for {line, says} <- [
          {"typ: switch", "line 1: a device has no line typ. Is it type?"},
          {"type: swich", "line 1: there is no type swich. Is it switch?"},
          {"type:switch", "line 1: put a space after the colon, like this: type: switch"},
          {"type:\tswitch", "line 1: use spaces in place of the tab"},
          {"entity: switch.Freezer",
           "line 1: write the entity ID in small letters, like this: switch.freezer"},
          {"entity: freezer",
           "line 1: write an entity ID from Home Assistant, eg light.living_room_lamp"},
          {"entiy: switch.freezer", "line 1: a device has no line entiy. Is it entity?"},
          {"aks: Off", "line 1: a device has no line aks. Is it ask?"},
          {"ask Off",
           "line 1: a colon is missing. A line is a word, a colon, a space and a value"},
          {"ask: Of", "line 1: a switch has no Of. Is it Off?"},
          {"ask: no, Off",
           "line 1: with ask: no, nothing asks first. So write no alone, or take it out"},
          {"ask:", "line 1: write a value after ask:, or take the line out"},
          {"off after: 2",
           "line 1: write a number and minutes or hours, like this: off after: 90 minutes"},
          {"of after: 2 hours", "line 1: a device has no line of after. Is it off after?"},
          {"hub: remote.living_room",
           "line 1: write the line hub name: too, with the name that the hub has for it"},
          {"hub: light.lamp",
           "line 1: a hub is a remote in Home Assistant, eg remote.living_room"},
          {"hub name: Freezer", "line 1: write the line hub: too, eg hub: remote.living_room"}
        ],
        rest = Enum.reject(@freezer, &String.starts_with?(line, String.slice(&1, 0, 2))) do
      test "failure: a device is missing, and nothing else is, with the line #{inspect(line)}", %{
        things: before
      } do
        text = Enum.join([unquote(line) | unquote(rest)], "\n")

        %{messages: messages, things: things} =
          read(change(%{"home/kitchen/freezer.device" => text}))

        assert messages == ["kitchen/freezer.device, " <> unquote(says)]
        refute is_map_key(things, "home/kitchen/freezer")
        assert changed(before, things) == ["home", "home/kitchen", "home/kitchen/freezer"]
      end
    end

    # A TV says something new with each film. So nobody knows since when it is on. A camera has no Off.
    for {what, type, entity} <- [
          {"tv", "samsung-tv", "media_player.garage"},
          {"player", "roku", "media_player.garage"},
          {"speaker", "speaker", "media_player.garage"},
          {"camera", "camera", "camera.garage"}
        ] do
      test "failure: a #{what} cannot go off after a time, and the rest of its file counts", %{
        things: before
      } do
        text = "type: #{unquote(type)}\nentity: #{unquote(entity)}\noff after: 2 hours\n"

        %{messages: messages, things: things} =
          read(change(%{"home/garage/thing.device" => text}))

        assert messages == [
                 "garage/thing.device, line 3: only a light, a plug or a group can go off after a time, so take this line out"
               ]

        assert "home/garage/thing" in changed(before, things)
        assert things["home/garage/thing"].entities == [unquote(entity)]
      end
    end

    test "failure: a person's own type for a player cannot go off after a time either" do
      files = %{"meta/types/old-box.device" => "type: player\noff after: 2 hours\n"}

      assert read(change(files)).messages == [
               "meta/types/old-box.device, line 2: only a light, a plug or a group can go off after a time, so take this line out"
             ]
    end

    test "failure: a line that the device needs, and that is there twice, costs the device too" do
      text = "type: switch\nentity: switch.freezer\nask: Off\nask: On\n"

      %{messages: messages, things: things} =
        read(change(%{"home/kitchen/freezer.device" => text}))

      assert messages == [
               "kitchen/freezer.device, line 4: ask is in line 3 already. Take one of the two out"
             ]

      refute is_map_key(things, "home/kitchen/freezer")
    end

    # Each other wrong line is left out, and the rest of the file counts.
    for {line, says} <- [
          {"nmae: Tree", "line 3: a device has no line nmae. Is it name?"},
          {"colour: red", "line 3: a device has no line colour"},
          {"name:", "line 3: write a value after name:, or take the line out"},
          {"name: \"\"", "line 3: write something between the quotation marks"},
          {"sound: sonoss", "line 3: there is no sonoss here. Is it sonos?"},
          {"sound: roku", "line 3: there is no roku here. Is it bedroom/roku?"},
          {"sound: lamp", "line 3: lamp has no volume"},
          {"input: HDMI", "line 3: a tv has no input HDMI. Is it HDMI 1?"},
          {"show: never", "line 3: write yes or no"},
          {"name:\n  Tree: Big", "line 3: write the value on the same line, after name:"},
          {"without:\n  Off: On",
           "line 4: write only a word here, or all words after without: with commas"},
          {"rename:\n  Netflix: Films", "line 4: a switch has no Netflix"},
          {"all: switch", "line 3: only a group has this line. Write type: group for one"},
          {"without: Of", "line 3: a switch has no Of. Is it Off?"},
          {"without: [On]", "line 3: leave the brackets out, like this: without: On"},
          {"rename:\n  On:Go", "line 4: put a space after the colon, like this: On: Go"},
          {"rename:\n  On: Off", "line 4: Off is there already. Take another word"},
          {"keys:\n  power_on: Go", "line 4: write this button like this: On: Go"},
          {"keys:\n  Remote: Go",
           "line 4: Remote is a part of a panel, so choose another word for this button"},
          {"rename:\n\tOn: Go", "line 4: use spaces in place of the tab"},
          {"keys: Netflix",
           "line 3: write each one on a line of its own below this one, like this: HDMI 1: TV Box"},
          {"wakes by: Power", "line 3: a switch has no Power, so take it out"},
          {"- Off",
           "line 3: a value stays on its line. Write this after entity: switch.christmas_tree"}
        ] do
      test "failure: it costs only its line: #{inspect(line)}", %{things: before} do
        text = "type: switch\nentity: switch.christmas_tree\n" <> unquote(line)

        %{messages: messages, things: things} =
          read(change(%{"home/tv-room/christmas-tree.device" => text}))

        assert messages == ["tv-room/christmas-tree.device, " <> unquote(says)]
        assert changed(before, things) == []
      end
    end

    test "success: a line with words can also be a list, and show: yes is what counts anyway" do
      text = "type: switch\nentity: switch.freezer\nshow: yes\nask:\n  - Off\n  - On\n"

      %{messages: messages, things: things} =
        read(change(%{"home/kitchen/freezer.device" => text}))

      assert messages == []

      assert %Device{show?: true, type: %{ask: [:power_off, :power_on]}} =
               things["home/kitchen/freezer"]
    end

    test "failure: a group with an unknown type says so, and it has its other things" do
      files = %{
        "home/anywhere/warm.device" => "type: group\nall: blankt\ndevices: bedroom/heater\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == ["anywhere/warm.device, line 2: there is no type blankt. Is it blanket?"]
      assert things["home/warm"].members == ["home/bedroom/heater"]
    end

    test "failure: one wrong word of a line leaves the others" do
      files = %{
        "home/anywhere/outside-lights.device" =>
          "type: group\ndevices: front-door/lamp, garden/fary-lights, blankets\n"
      }

      assert %{messages: messages, things: things} = read(change(files))
      assert things["home/outside-lights"].members == ["home/front-door/lamp"]

      assert messages == [
               "anywhere/outside-lights.device, line 2: there is no garden/fary-lights here. Is it garden/fairy-lights?",
               "anywhere/outside-lights.device, line 2: blankets is a group. Name its devices here"
             ]
    end

    test "failure: the input of an activity is one that the TV of its room has" do
      files = %{
        "home/tv-room/activities/listen.activity" =>
          "hub: remote.living_room\nhub name: Listen\ninput: HDMI 4\n"
      }

      %{messages: messages, things: things} = read(change(files))

      assert messages == [
               "tv-room/activities/listen.activity, line 3: a tv has no input HDMI 4. Is it HDMI 1?"
             ]

      assert things["home/tv-room/listen"].input == nil
    end

    test "failure: a person reads about a lost device once, also when other files name it" do
      files = %{
        "home/tv-room/sonos.device" => "type: speakr\nentity: media_player.living_room_speaker\n",
        "home/front-door/lamp.device" => "typ: light\nentity: light.front_door\n",
        "home/tv-room/samsung-tv.device" => "type: tb\nhub: remote.living_room\nhub name: TV\n",
        "home/kitchen/samsung-tv.device" => "type: tv\nentty: media_player.kitchen_tv\n",
        "home/kitchen/activities/watch-apple-tv.activity" => "remote: apple-tv\n"
      }

      %{messages: messages, things: things} = read(change(files))

      assert messages == [
               "front-door/lamp.device, line 1: a device has no line typ. Is it type?",
               "kitchen/samsung-tv.device, line 2: a device has no line entty. Is it entity?",
               "tv-room/samsung-tv.device, line 1: there is no type tb. Is it tv?",
               "tv-room/sonos.device, line 1: there is no type speakr. Is it speaker?"
             ]

      assert things["home/tv-room/apple-tv"].sound == nil
      assert things["home/tv-room/watch-tv"].remote == nil
      assert things["home/outside-lights"].members == ["home/garden/fairy-lights"]

      assert for(%{thing: thing} <- things["home/good-night"].start, do: thing) == [
               "home/tv-room",
               "home/blankets"
             ]
    end

    # Orac makes the lights of a room, and the activity of a player. With the only lamp or the player lost, there is neither. The
    # lines that name them are right all the same.
    test "failure: a person reads about a lost lamp once, also when other files name the lights of its room" do
      files = %{
        "home/tv-room/lamp.device" => "type: lihgt\nentity: light.living_room_lamp\n",
        "home/tv-room/lights.orac" => "On, Off\n",
        "home/activities/good-night.activity" => "start:\n  - tv-room/lights: Off\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == ["tv-room/lamp.device, line 1: there is no type lihgt. Is it light?"]
      refute is_map_key(things, "home/tv-room/lights")
    end

    test "failure: with a mistake in a person's own type for a group, nobody reads about the lights of a room" do
      files = %{
        "meta/types/group.device" => "type: grop\n",
        "home/tv-room/tv-room.orac" => "Lights\n",
        "home/activities/good-night.activity" => "start:\n  - tv-room/lights: Off\n"
      }

      %{messages: messages, things: things} = read(change(files))

      assert Enum.reject(messages, &(&1 =~ "the type group has a mistake in its own file")) ==
               ["meta/types/group.device, line 1: there is no type grop. Is it group?"]

      refute is_map_key(things, "home/tv-room/lights")
    end

    test "failure: a person reads about a lost player once, also when other files name the activity that it brings" do
      files = %{
        "home/bedroom/roku.device" => "type: rokku\nentity: media_player.bedroom_roku\n",
        "home/bedroom/bedroom.orac" => "Watch Roku, Blanket\n",
        "home/bedroom/activities/watch-roku.orac" => "Netflix, Remote\n",
        "home/home.orac" => "bedroom/watch-roku, Blankets\n"
      }

      %{messages: messages, things: things} = read(change(files))
      assert messages == ["bedroom/roku.device, line 1: there is no type rokku. Is it roku?"]
      refute is_map_key(things, "home/bedroom/watch-roku")
    end

    test "invariant: only a device brings an activity, so the lost lights of a room bring none" do
      files = %{
        "home/tv-room/lamp.device" => "type: lihgt\nentity: light.living_room_lamp\n",
        "home/tv-room/tv-room.orac" => "Watch Lights\n"
      }

      assert [_the_lamp, "tv-room/tv-room.orac, line 1: this room has no Watch Lights" <> _more] =
               read(change(files)).messages
    end

    test "failure: a person reads about a lost device once, also when an activity sends its keys there" do
      files = %{
        "home/tv-room/apple-tv.device" => "type: aple-tv\nentity: media_player.a\n",
        "home/tv-room/activities/watch-apple-tv.orac" => "Prime Video, Remote\n",
        "home/tv-room/samsung-tv.device" => "type: tvv\nentity: media_player.b\n",
        "home/garden/activities/film.activity" =>
          "hub: remote.garden\nhub name: Film\nremote: tv-room/samsung-tv\ninput: TV Box\n"
      }

      %{messages: messages, things: things} = read(change(files))

      assert messages == [
               "tv-room/apple-tv.device, line 1: there is no type aple-tv. Is it apple-tv?",
               "tv-room/samsung-tv.device, line 1: there is no type tvv. Is it tv?"
             ]

      for id <- ~w(home/tv-room/watch-apple-tv home/garden/film),
          do: assert(%Activity{remote: nil, remote_lost?: true} = things[id])
    end

    test "failure: a person reads about a wrong line for a remote once, also when more counts on that device" do
      files = %{
        "home/garden/activities/party.activity" =>
          "hub: remote.a\nhub name: Party\nremote: rokku\ninput: HDMI 1\nbefore off: Backk\n",
        "home/garden/activities/party.orac" => "Prime Video\n"
      }

      assert read(change(files)).messages == [
               "garden/activities/party.activity, line 3: there is no rokku here. Is it bedroom/roku?"
             ]
    end

    # The TV of the room is not the lost device, and the hub can still switch it.
    test "failure: with a lost remote, an activity keeps the input of the TV of its room" do
      files = %{
        "home/tv-room/apple-tv.device" => "type: aple-tv\nentity: media_player.a\n",
        "home/tv-room/activities/watch-apple-tv.activity" =>
          "hub: remote.living_room\nhub name: Watch Apple TV\nremote: apple-tv\ninput: HDMI 2\n"
      }

      %{messages: [_the_player], things: things} = read(change(files))
      assert things["home/tv-room/watch-apple-tv"].input == :input_hdmi_2
    end

    test "failure: a person reads about a lost lamp once, also when the panel of a group names it" do
      files = %{
        "home/front-door/lamp.device" => "typ: light\nentity: light.front_door\n",
        "home/anywhere/outside-lights.orac" => "front-door/lamp, Fairy Lights\n"
      }

      assert read(change(files)).messages == [
               "front-door/lamp.device, line 1: a device has no line typ. Is it type?"
             ]
    end

    test "invariant: in a group, a lost lamp takes no word from another one" do
      files = %{
        "home/attic/lamp.device" => "typ: light\nentity: light.attic\n",
        "home/anywhere/outside-lights.orac" => "Lamp\n"
      }

      assert %{messages: [_the_lost_lamp], things: things} = read(change(files))
      assert things["home/outside-lights"].rows == [[{:tile, "home/front-door/lamp", nil}]]
    end

    # The type is wrong in the first one, and in the second nobody can read a line that the lamp needs.
    for {lines, says} <- [
          {"type: lihgt\nentity: light.living_room_lamp",
           "line 1: there is no type lihgt. Is it light?"},
          {"typ: light\nentity: light.living_room_lamp",
           "line 1: a device has no line typ. Is it type?"}
        ] do
      test "failure: a lost lamp keeps the name in its file, or the one in Home Assistant: #{inspect(says)}" do
        names = %{"light.living_room_lamp" => "Living Room Reading Lamp"}
        room = %{"home/living-room/living-room.orac" => "Reading Lamp\n"}
        path = "home/living-room/a.device"

        for {text, names} <- [
              {unquote(lines) <> "\nname: Reading Lamp\n", nil},
              {unquote(lines) <> "\n", names}
            ] do
          assert read(Map.put(room, path, text), names).messages ==
                   ["living-room/a.device, " <> unquote(says)]
        end
      end
    end

    test "failure: a lost activity keeps the name in its file, or the one that the hub has for it" do
      for line <- ["name: Movies", "hub name: Movies"] do
        files = %{
          "home/kitchen/activities/film.activity" => "hub: living room\n#{line}\n",
          "home/kitchen/kitchen.orac" => "Movies\n"
        }

        assert ["kitchen/activities/film.activity, line 1: " <> _a_hub_is_a_remote] =
                 read(change(files)).messages
      end
    end

    test "failure: a person reads about a thing in the wrong folder once, also when other files name it" do
      files = %{
        "home/loft/lamp.device" => "type: light\nentity: light.loft\n",
        "home/loft/watch-tv.activity" => "name: Watch TV\nstart:\n  - bedroom/roku: Home\n",
        "home/loft/loft.orac" => "Watch TV, Off, Lamp\n",
        "home/tree.device" => "type: switch\nentity: switch.tree\n",
        "home/anywhere/all-lamps.device" => "type: group\ndevices: loft/lamp, tree\n"
      }

      %{messages: messages, things: things} = read(change(files))

      assert messages == [
               "loft/watch-tv.activity: put this file into the folder activities of its room or of the house",
               "tree.device: put this file into the folder of its room, or into the folder anywhere if it belongs to the whole house"
             ]

      assert things["home/all-lamps"].members == ["home/loft/lamp"]
      refute is_map_key(things, "home/loft/watch-tv")
    end

    for {text, says} <- [
          {{:error, :eacces}, "Orac cannot read this: permission denied"},
          {<<"type: light\nname: K", 0xFC, "che\n">>, "save this file as UTF-8"}
        ] do
      test "failure: a person reads about a file that nobody can read once, also when others name it: #{says}" do
        files = %{
          "home/loft/lamp.device" => unquote(Macro.escape(text)),
          "home/loft/lamp.orac" => "On, Off\n",
          "home/loft/loft.orac" => "lamp\n",
          "home/anywhere/all-lamps.device" =>
            "type: group\ndevices: loft/lamp, front-door/lamp\n",
          "home/activities/good-night.activity" =>
            "start:\n  - loft/lamp: Off\n  - blankets: Off\n"
        }

        %{messages: messages, things: things} = read(change(files))

        assert messages == ["loft/lamp.device: " <> unquote(says)]
        assert things["home/all-lamps"].members == ["home/front-door/lamp"]
        refute is_map_key(things, "home/loft/lamp")
      end
    end

    for file <- ["loft/lamp.device", "loft/loft.room"] do
      test "failure: a line can name a room whose only file is lost, and there is no such room: #{file}" do
        files = %{
          "home/home.orac" => "Good Night\nLoft\n",
          "home/activities/good-night.activity" => "start:\n  - loft: Off\n  - blankets: Off\n",
          ("home/" <> unquote(file)) => {:error, :eacces}
        }

        %{messages: messages, things: things} = read(change(files))

        assert messages == [unquote(file) <> ": Orac cannot read this: permission denied"]
        refute is_map_key(things, "home/loft")
        assert for(%{thing: id} <- things["home/good-night"].start, do: id) == ["home/blankets"]
      end
    end

    test "invariant: a file that nobody can read brings no house, because Orac runs the first one" do
      things = read(change(%{"attic/loft/lamp.device" => {:error, :eacces}})).things
      assert changed(read(@house).things, things) == []
    end

    test "failure: a device whose type nobody can read says so" do
      files = %{
        "meta/types/my-lamp.device" => {:error, :eacces},
        "home/loft/lamp.device" => "type: my-lamp\nentity: light.loft\n"
      }

      assert read(change(files)).messages == [
               "meta/types/my-lamp.device: Orac cannot read this: permission denied",
               "loft/lamp.device, line 1: the type my-lamp has a mistake in its own file"
             ]
    end

    # Orac has a type, the lights of a room, and the activity of a player by itself too.
    for path <- [
          "meta/types/harmony.device",
          "home/tv-room/lights.device",
          "home/kitchen/activities/watch-apple-tv.activity"
        ] do
      test "invariant: while nobody can read #{path}, the one of Orac with its name counts" do
        path = unquote(path)
        %{messages: messages, things: things} = read(change(%{path => {:error, :eacces}}))

        file = String.replace_prefix(path, "home/", "")
        assert messages == ["#{file}: Orac cannot read this: permission denied"]
        assert changed(read(Map.delete(@house, path)).things, things) == []
      end
    end

    test "invariant: a file in a wrong folder keeps its name, so Orac makes no other thing with it" do
      right = "home/kitchen/activities/watch-apple-tv.activity"
      {text, files} = Map.pop!(@house, right)

      things = read(Map.put(files, "home/kitchen/watch-apple-tv.activity", text)).things
      refute is_map_key(things, "home/kitchen/watch-apple-tv")
    end

    test "failure: a thing in both folders counts in the right one" do
      files = %{
        "home/loft/activities/party.activity" => "start:\n  - bedroom/roku: Home\n",
        "home/loft/party.activity" => "start:\n  - bedroom/roku: Back\n",
        "home/loft/loft.orac" => "Party\n"
      }

      %{messages: messages, things: things} = read(change(files))

      assert messages == [
               "loft/party.activity: put this file into the folder activities of its room or of the house"
             ]

      assert for(%{key: key} <- things["home/loft/party"].start, do: key) == [:home]
    end

    for {line, says} <- [
          {"remote: bedroom", "bedroom is a room. Name a device of it, eg bedroom/tv"},
          {"remote: front-door/lamp", "front-door/lamp has no remote"},
          {"remote: tv-room/sonos",
           "tv-room/sonos has no On, so write start: too, and below it a step, eg   - tv: On"},
          {"remote: rokku", "there is no rokku here. Is it bedroom/roku?"},
          {"remote: bedroom/roku\nstrat:\n  - bedroom/roku: Home",
           "an activity has no line strat. Is it start?"},
          {"hub: remote.a\nhub name: Party\nbefore off: Back",
           "write the line remote: too, because this button goes to that device"},
          {"hub: remote.a\nhub name: Party\nremote: bedroom/roku\nbefore off: Backk",
           "a roku has no Backk. Is it Back?"},
          {"hub: light.a\nhub name: Party",
           "a hub is a remote in Home Assistant, eg remote.living_room"},
          {"hub: remote.a\nhub name: Party\ninput: HDMI 1", "there is no tv in this room"},
          {"remote: bedroom/roku\ninput: HDMI 1",
           "with no hub, this input is a step under start:, like this: - tv: HDMI 1"},
          {"start:\n  - bedroom: On",
           "bedroom is a room, and a room only goes off, like this: - bedroom: Off"},
          {"start:\n  - bedroom/roku: On", "a roku has no On, so take it out"},
          {"start:\n  - tv-room/sonos: Volume up",
           "a step cannot change the volume of tv-room/sonos, so take this line out"},
          {"start:\n  - bedroom/roku:Home",
           "put a space after the colon, like this: bedroom/roku: Home"},
          {"start:\n  bedroom/roku: Home", "write this line like this: - tv: On"},
          {"remote: bedroom/roku\nbefore off: Back",
           "without a hub, this button is a step under stop:, like this: - tv: Back"}
        ] do
      test "failure: an activity says what it cannot do: #{inspect(line)}" do
        path = "home/garden/activities/party.activity"
        [message] = read(change(%{path => "name: Party\n" <> unquote(line) <> "\n"})).messages

        assert message =~ ~r/^garden\/activities\/party\.activity, line \d: /
        assert String.ends_with?(message, ": " <> unquote(says))
      end
    end

    # The rest of the line stays as it is, also a note.
    for {path, text, right} <- [
          {"home/kitchen/a.device", "typ: switch\nentity: switch.a", "type: switch"},
          {"home/kitchen/a.device", "Typ :  switch # big\nentity: switch.a",
           "type :  switch # big"},
          {"home/kitchen/a.device", "type:switch\nentity: switch.a", "type: switch"},
          {"home/kitchen/a.device", "type: Swich\nentity: switch.a", "type: switch"},
          {"home/kitchen/a.device", "type: \"swich\"\nentity: switch.a", "type: \"switch\""},
          {"home/kitchen/a.device", "type: light\nentity: light.a, Light.B",
           "entity: light.a, light.b"},
          {"home/tv-room/a.device", "type: switch\nentity: switch.a\nsound: sonoss",
           "sound: sonos"},
          {"home/tv-room/a.device", "type: player\nentity: media_player.a\nsound: roku",
           "sound: bedroom/roku"},
          {"home/tv-room/a.device", "type: player\nentity: media_player.a\ninput: HDMI",
           "input: HDMI 1"},
          {"home/tv-room/a.device", "type: switch\nentity: switch.a\nwithout: Off, Of",
           "without: Off, Off"},
          {"home/tv-room/a.device", "type: switch\nentity: switch.a\nkeys:\n  power_on: Go",
           "  On: Go"},
          {"home/anywhere/a.device", "type: group\nall: blankt", "all: blanket"},
          {"home/anywhere/a.device", "type: group\ndevices: bedroom/blanket, garden/fary-lights",
           "devices: bedroom/blanket, garden/fairy-lights"},
          {"home/garden/activities/a.activity", "remote: rokku", "remote: bedroom/roku"},
          {"home/activities/a.activity", "start:\n  - bedroom/roku: Hom",
           "  - bedroom/roku: Home"},
          {"meta/types/a.device", "can: power, brightnes", "can: power, brightness"},
          {"home/bedroom/roku.orac", "[Films](Homee), Back\nRemote", "[Films](Home), Back"}
        ] do
      test "success: a message brings the right line where Orac knows it: #{inspect(text)}" do
        assert right_lines(unquote(path), unquote(text)) == [unquote(right)]
      end
    end

    # Only the person knows what such a line should say, or the message is about no line.
    for {path, text} <- [
          {"home/kitchen/a.device", "type: switch\nentity: switch.a\noff after: 90"},
          {"home/kitchen/a.device", "type: switch\nentity: switch.a\nshow: never"},
          {"home/kitchen/a.device", "type: switch\nentity: switch.a\ncolour: red"},
          {"home/kitchen/a.device", "type: light\nentity: worktop"},
          {"home/kitchen/a.device", "type: switch\nentity: switch.a\nrename:\n  Of: Of"},
          {"home/kitchen/a.device", "entity: light.a"},
          {"home/activities/a.activity", "start:\n  - bedroom: On"},
          {"home/home.location", "colour: red"},
          {"home/tv-room/lampp.orac", "On"}
        ] do
      test "success: another message brings none: #{inspect(text)}" do
        assert right_lines(unquote(path), unquote(text)) == [nil]
      end
    end

    defp right_lines(path, text) do
      {_houses, mistakes} = Files.read(change(%{path => text}))
      for mistake <- mistakes, Mistake.path(mistake) == path, do: mistake.fix
    end

    test "failure: a file that says too little says what is missing" do
      files = %{
        "home/garage/a.device" => "entity: light.a\n",
        "home/garage/b.device" => "type: light\n",
        "home/garage/c.device" => "type: group\n",
        "home/garage/d.device" => "type: group\nall: light\nentity: light.d\n",
        "home/garage/f.device" => "entity: camera.f\n",
        "home/garage/activities/e.activity" => "name: E\n"
      }

      assert read(change(files)).messages == [
               "garage/a.device: write what it is, eg type: light",
               "garage/activities/e.activity: write what it does, eg start: and below it a line   - tv: On",
               "garage/b.device: write its entity ID, eg entity: light.living_room_lamp",
               "garage/c.device: write what is in the group, eg devices: lamp, christmas-tree",
               "garage/d.device: a group names its devices, and no entity and no hub",
               "garage/f.device: write what it is, eg type: camera"
             ]
    end

    # Without the right entity, there is no picture. So nothing of such a file counts.
    for {lines, says} <- [
          {"name: Door", ": write its entity ID, eg entity: camera.front_door"},
          {"entity: light.door",
           ", line 2: write the entity ID of a camera, eg camera.front_door"},
          {"entity: camera.door, camera.door_small",
           ", line 2: a camera has one entity, so take the others out"},
          {"hub: remote.den\nhub name: Camera",
           ", line 2: a camera has no hub, so take out hub: and hub name:"}
        ] do
      test "failure: a camera needs its own entity, and not #{inspect(lines)}" do
        text = "type: camera\n" <> unquote(lines)

        %{messages: messages, things: things} =
          read(change(%{"home/garage/door.device" => text}))

        assert messages == ["garage/door.device" <> unquote(says)]
        refute is_map_key(things, "home/garage/door")
      end
    end

    test "failure: a panel with nothing beside it says so" do
      assert read(change(%{"home/tv-room/lampp.orac" => "On\n"})).messages ==
               ["tv-room/lampp.orac: there is no lampp beside this panel. Is it lamp?"]
    end
  end

  describe "what Home Assistant has" do
    @names %{"light.living_room_lamp" => "Lamp by the Window", "light.bulb_1" => "Bulb 1"}

    test "success: a thing has its name from there, unless a file gives it another one" do
      files = %{
        "home/a/window.device" => "type: light\nentity: light.living_room_lamp\n",
        "home/a/reading.device" =>
          "type: light\nentity: light.living_room_lamp\nname: Reading Lamp\n"
      }

      %{messages: messages, things: things} = read(files, @names)
      assert messages == []
      assert things["home/a/window"].name == "Lamp by the Window"
      assert things["home/a/reading"].name == "Reading Lamp"
    end

    test "success: a player that names its remote too has the name of the player" do
      names = %{"media_player.tcl_2" => "TCL TV", "remote.tcl" => "TCL TV Remote"}

      for entities <- ["media_player.tcl_2, remote.tcl", "remote.tcl, media_player.tcl_2"] do
        files = %{"home/a/tcl-tv-2.device" => "type: tv\nentity: #{entities}\n"}

        assert %{messages: [], things: %{"home/a/tcl-tv-2" => %{name: "TCL TV"}}} =
                 read(files, names)
      end
    end

    test "failure: an entity that is not there is named, with the one that it probably is" do
      files = %{"home/a/lamp.device" => "type: light\nentity: light.livin_room_lamp\n"}

      %{messages: messages, things: things} = read(files, @names)

      assert messages == [
               "a/lamp.device, line 2: Home Assistant has no light.livin_room_lamp. Is it light.living_room_lamp?"
             ]

      assert %Device{name: "Lamp", entities: ["light.livin_room_lamp"]} = things["home/a/lamp"]
    end

    # A person would put this right with one push, and then the keys of one TV would work the one in the next room.
    test "invariant: it never asks for one that another file has, or that only begins in the same way" do
      names = Map.new(~w(den attic), &{"media_player.#{&1}_tv", "TV"})
      names = Map.put(names, "remote.den_tv", "Remote")
      tv = &"type: tv\nentity: media_player.#{&1}_tv\n"
      asks = &"a/tv.device, line 2: Home Assistant has no media_player.#{&1}_tv#{&2}"

      for {files, message} <- [
            {%{"home/a/tv.device" => tv.("dan")}, asks.("dan", ". Is it media_player.den_tv?")},
            {%{"home/a/tv.device" => tv.("dan"), "home/den/tv.device" => tv.("den")},
             asks.("dan", "")},
            {%{"home/a/tv.device" => tv.("dan"), "den/tv.device" => tv.("den")},
             asks.("dan", "")},
            {%{"home/a/tv.device" => tv.("loft")}, asks.("loft", "")}
          ] do
        assert message in read(files, names).messages
      end
    end

    test "success: a chandelier waits for the bulb that is not there" do
      files = %{"home/a/chandelier.device" => "type: light\nentity: light.bulb_1, light.bulb_2\n"}

      %{messages: messages, things: things} = read(files, @names)

      assert messages == [
               "a/chandelier.device, line 2: Home Assistant has no light.bulb_2"
             ]

      assert %Device{name: "Chandelier", entities: ["light.bulb_1", "light.bulb_2"]} =
               things["home/a/chandelier"]
    end

    test "failure: a room whose area is not there says so, with the one that it probably is" do
      areas = [%{id: "living_room", name: "Snug"}, %{id: "den", name: "Dad's Room"}]
      files = Map.new(~w(a b c d e), &{"home/#{&1}/#{&1}.room", area(&1)})

      %{messages: messages, things: things} = read(files, nil, areas)

      assert messages == [
               "b/b.room, line 1: Home Assistant has no area Dads Room. Is it Dad's Room?",
               "d/d.room, line 1: Home Assistant has no area Attic"
             ]

      assert things["home/d"].name == "Attic"
    end

    # Orac puts the things of that area into this folder, whatever the line says.
    test "failure: with such a line, a room keeps the name of the area that its folder is" do
      areas = [%{id: "loft", name: "Loft"}]
      files = %{"home/loft/loft.room" => "area: Atic\n"}
      %{messages: messages, things: things} = read(files, nil, areas)
      assert messages == ["loft/loft.room, line 1: Home Assistant has no area Atic"]
      assert things["home/loft"].name == "Loft"
    end

    test "invariant: it never asks for an area that another room is" do
      areas = [%{id: "guest_1", name: "Guest Room 1"}, %{id: "guest_3", name: "Guest Room 3"}]
      gone = %{"home/a/a.room" => "area: Guest Room 2\n"}
      says = "a/a.room, line 1: Home Assistant has no area Guest Room 2"

      for {files, ending} <- [
            {%{}, ". Is it Guest Room 1?"},
            {%{"home/guest-room-1/lamp.device" => "type: light\nentity: light.a\n"},
             ". Is it Guest Room 3?"},
            {%{
               "home/guest-room-1/lamp.device" => "type: light\nentity: light.a\n",
               "home/b/b.room" => "area: Guest Room 3\n"
             }, ""}
          ] do
        assert read(Map.merge(gone, files), nil, areas).messages == [says <> ending]
      end
    end

    # Home Assistant takes both names.
    test "invariant: of two areas whose names differ in a sign alone, a folder is the one with exactly its name" do
      areas = [%{id: "den_1", name: "Den 1"}, %{id: "den_2", name: "Den-1"}]

      files = %{
        "home/Den-1/lamp.device" => "type: light\nentity: light.a\n",
        "home/a/a.room" => "area: Den 3\n"
      }

      assert read(files, nil, areas).messages ==
               ["a/a.room, line 1: Home Assistant has no area Den 3. Is it Den 1?"]
    end

    test "success: only the letters and the digits of an area count, and its id is right too" do
      areas = [%{id: "tv_room", name: "The TV-Room"}, %{id: "sofa", name: "🛋"}]

      for line <- ["the tv room", "The TV-Room", "tv_room", "🛋"],
          do: assert(read(%{"home/a/a.room" => "area: #{line}"}, nil, areas).messages == [])

      assert read(%{"home/a/a.room" => "area: 🛏"}, nil, areas).messages ==
               ["a/a.room, line 1: Home Assistant has no area 🛏. Is it 🛋?"]
    end

    test "success: a room has the name that its area has now, unless its own file has one" do
      files = %{
        "home/living-room/living-room.room" => "area: Living Room\n",
        "home/tv-den/lamp.device" => "type: light\nentity: light.den\n",
        "home/attic/attic.room" => "area: TV Den\nname: Up There\n",
        "home/cellar/lamp.device" => "type: light\nentity: light.cellar\n"
      }

      names = fn areas ->
        things = read(files, nil, areas).things
        for id <- ~w(living-room tv-den attic cellar), do: things["home/" <> id].name
      end

      assert names.(nil) == ["Living Room", "TV Den", "Up There", "Cellar"]

      assert names.([%{id: "living_room", name: "Snug"}, %{id: "den", name: "tv den"}]) ==
               ["Snug", "tv den", "Up There", "Cellar"]
    end

    defp area("a"), do: "area: snug\n"
    defp area("b"), do: "area: Dads Room\n"
    defp area("c"), do: "area: living room\n"
    defp area("d"), do: "area: Attic\n"
    defp area("e"), do: "name: Anything\n"

    # An LG TV takes an input only by the name that it has for it. It says which ones there are when it was on once.
    @lg "type: lg-tv\nentity: media_player.tv\n"
    @inputs ["Apple TV", "HDMI 2", "Live TV", "Sky Box"]

    defp lg(files, inputs \\ %{"media_player.tv" => @inputs}) do
      files = for {path, text} <- files, into: %{}, do: {"home/loft/" <> path, text}
      %{messages: messages, things: things} = read(files, nil, nil, [], inputs)
      # A person can give an input this name at any time. So each line still counts.
      assert things == read(files).things
      messages
    end

    # Of two sockets, only a person knows the right one. So there the message has all names.
    test "failure: an LG TV has no input with this name, and the message has the near one or all of them" do
      wrong = @lg <> "inputs:\n  HDMI 1: Sky Bix\n  HDMI 2: HDMI 3\n  HDMI 3: Sky Box\n"

      assert lg(%{"tv.device" => wrong}) == [
               "loft/tv.device, line 4: this TV has no input Sky Bix. Is it Sky Box?",
               "loft/tv.device, line 5: this TV has no input HDMI 3. Write one of its names: " <>
                 "Apple TV, HDMI 2, Live TV, Sky Box"
             ]
    end

    test "failure: a player and an activity name an input that the TV has by another name" do
      say = fn socket ->
        "the TV has no input #{socket}. In loft/tv.device, write inputs: and below it #{socket}: with one of these names: " <>
          "Apple TV, HDMI 2, Live TV, Sky Box"
      end

      files = %{
        "tv.device" => @lg,
        "roku.device" => "type: roku\nentity: media_player.roku\ninput: HDMI 1\n",
        "activities/play.activity" => "start:\n  - tv: On\n  - tv: HDMI 2\n  - tv: HDMI 3\n"
      }

      assert lg(files) == [
               "loft/activities/play.activity, line 4: " <> say.("HDMI 3"),
               "loft/roku.device, line 3: " <> say.("HDMI 1")
             ]

      right = @lg <> "inputs:\n  HDMI 1: Apple TV\n  HDMI 3: Sky Box\n"
      assert lg(%{files | "tv.device" => right}) == []
    end

    test "failure: a person reads about one wrong name once" do
      files = %{
        "tv.device" => @lg <> "inputs:\n  HDMI 1: Roku\n",
        "roku.device" => "type: roku\nentity: media_player.roku\ninput: HDMI 1\n"
      }

      assert ["loft/tv.device, line 4: this TV has no input Roku. " <> _names] = lg(files)
    end

    test "success: nobody asks for the names of an input that no file names, or before the TV says them" do
      assert lg(%{"tv.device" => @lg}) == []
      wrong = @lg <> "inputs:\n  HDMI 1: Roku\n"
      assert lg(%{"tv.device" => wrong}, %{}) == []
      assert lg(%{"tv.device" => wrong}, %{"media_player.other" => @inputs}) == []
    end

    test "success: with a hub, the hub changes the input, and nobody checks its name" do
      hub = "hub: remote.loft\nhub name: TV\n"
      assert lg(%{"tv.device" => @lg <> hub <> "inputs:\n  HDMI 1: InputHdmi1\n"}) == []
    end

    test "failure: a hub that is not there is named, and its device and its activity wait for it" do
      files = %{
        "home/a/tv.device" => "type: tv\nhub: remote.a\nhub name: TV\n",
        "home/a/activities/watch-tv.activity" => "hub: remote.a\nhub name: Watch TV\nremote: tv\n"
      }

      assert %{messages: messages, things: things} = read(files, @names)

      assert messages ==
               for(
                 file <- ["activities/watch-tv.activity, line 1", "tv.device, line 2"],
                 do: "a/#{file}: Home Assistant has no remote.a"
               )

      assert %Device{hub: %{entity: "remote.a", name: "TV"}} = things["home/a/tv"]
      assert %Activity{hub: %{entity: "remote.a"}} = things["home/a/watch-tv"]
    end

    for {entity, known, name} <- [
          {"light.a", "Living Room Lamp", "Lamp"},
          {"light.a", "LIVING ROOM lamp", "Lamp"},
          {"light.a", "Living Room", "Tall One"},
          {"light.a", "Living Roomba", "Living Roomba"},
          {"light.a", "Lamp of the Living Room", "Lamp of the Living Room"}
        ] do
      test "success: in its room, #{inspect(known)} is #{inspect(name)}" do
        files = %{
          "home/Living Room/tall-one.device" => "type: light\nentity: #{unquote(entity)}\n"
        }

        %{messages: messages, things: things} = read(files, %{unquote(entity) => unquote(known)})
        assert messages == []
        assert things["home/living-room/tall-one"].name == unquote(name)
      end
    end

    test "success: in a room with a name of its own in Orac, a thing loses the name of the area too" do
      files = %{
        "home/bedroom/bedroom.room" => "name: Our Room\n",
        "home/bedroom/left.device" => "type: light\nentity: light.left\n",
        "home/bedroom/right.device" => "type: light\nentity: light.right\n",
        "home/bedroom/roku.device" => "type: roku\nentity: media_player.roku\n",
        "home/tv-den/tv-den.room" => "area: Living Room\nname: Living\n",
        "home/tv-den/lamp.device" => "type: light\nentity: light.lamp\n"
      }

      names = %{
        "light.left" => "Bedroom Left",
        "light.right" => "Our Room Right",
        "media_player.roku" => "Bedroom Roku",
        "light.lamp" => "Living Room Lamp"
      }

      for areas <- [
            nil,
            [%{id: "bedroom", name: "Bedroom"}, %{id: "living_room", name: "Living Room"}]
          ] do
        %{messages: messages, things: things} = read(files, names, areas)
        assert messages == []
        assert things["home/bedroom/left"].name == "Left"
        assert things["home/bedroom/right"].name == "Right"
        assert things["home/bedroom/watch-roku"].name == "Watch Roku"
        assert things["home/tv-den/lamp"].name == "Lamp"
      end
    end

    test "success: the name that a hub has for a thing loses its room too, and the hub still gets all of it" do
      files = %{
        "home/Living Room/tv.device" =>
          "type: tv\nhub: remote.living_room\nhub name: Living Room TV\n"
      }

      assert %{messages: [], things: %{"home/living-room/tv" => tv}} = read(files)
      assert {tv.name, tv.hub.name} == {"TV", "Living Room TV"}
    end

    # Home Assistant can have a group of its own with the lights of a room.
    test "invariant: only the group of Orac has the name Lights, unless a person writes it into a file" do
      files = %{
        "home/kitchen/a.device" => "type: light\nentity: light.a\n",
        "home/kitchen/b.device" => "type: light\nentity: light.b\n",
        "home/kitchen/c.device" => "type: light\nentity: light.c\nname: Lights\n"
      }

      names = %{"light.a" => "Kitchen Lights", "light.b" => "Lights", "light.c" => "Lamp"}
      %{messages: messages, things: things} = read(files, names)
      assert messages == []

      assert for({id, %Device{name: name}} <- Enum.sort(things), do: {id, name}) == [
               {"home/kitchen/a", "Kitchen Lights"},
               {"home/kitchen/b", "Kitchen Lights"},
               {"home/kitchen/c", "Lights"},
               {"home/kitchen/lights", "Lights"}
             ]
    end

    test "invariant: a name in a file stays as a person wrote it, and so does that of a thing for the whole house" do
      files = %{
        "home/Living Room/lamp.device" =>
          "type: light\nentity: light.a\nname: Living Room Lamp\n",
        "home/anywhere/tree.device" => "type: switch\nentity: switch.tree\n"
      }

      names = %{"light.a" => "Lamp", "switch.tree" => "Living Room Tree"}
      %{messages: messages, things: things} = read(files, names)
      assert messages == []
      assert things["home/living-room/lamp"].name == "Living Room Lamp"
      assert things["home/tree"].name == "Living Room Tree"
    end
  end
end
