defmodule Orac.Files.FollowTest do
  use ExUnit.Case, async: true

  import Orac.TestInventory

  alias Orac.Files
  alias Orac.Files.{Folder, Follow, Memory, Step}

  @loft [{"loft", "Loft"}]
  @both [{"loft", "Loft"}, {"attic", "Attic"}]
  @lamp thing("light.loft_lamp", "Loft Lamp", "loft")
  @lamp_file "type: light\nentity: light.loft_lamp\n"

  # The files after Orac has written what is missing.
  defp follow(files, inventory) do
    for {:create, path, text} <- Follow.steps(files, inventory), into: files, do: {path, text}
  end

  defp new(files, inventory), do: files |> follow(inventory) |> Map.drop(Map.keys(files))

  # What a person sees with these files, and what is wrong in them.
  defp read(files, inventory) do
    names =
      for %{name: name} = thing <- inventory.things, name, into: %{}, do: {thing.entity, name}

    Files.read(files, names, Follow.rooms(files, inventory, %Memory{}))
  end

  # What Home Assistant would have for the made-up house: each thing in a room that has an entity.
  defp made_up_house do
    {:ok, files} = Folder.read(Application.app_dir(:orac, "priv/made-up-house"))
    {[house], []} = Files.read(files)
    rooms = for room <- house.rooms, do: {Path.basename(room.id), room}

    things =
      for {area, room} <- rooms,
          device <- room.devices,
          entity <- device.entities,
          do: thing(entity, room.name <> " " <> device.name, area)

    {house, inventory(for({area, room} <- rooms, do: {area, room.name}), things)}
  end

  # Each room with the entities of its things. A person can have another order of them, and writes the file of a camera.
  defp entities(house) do
    Enum.sort(
      for room <- house.rooms do
        things =
          for %{entities: [first | _]} = one <- room.devices,
              not String.starts_with?(first, "camera."),
              do: {one.id, one.entities}

        {room.name, Enum.sort(things)}
      end
    )
  end

  describe "an empty folder" do
    test "success: each thing of the made-up house that has a room gets its file" do
      {made_up, inventory} = made_up_house()
      assert {[house], []} = %{} |> follow(inventory) |> read(inventory)
      assert entities(house) == entities(made_up)
    end

    test "success: a room with nothing in it has a file of its own" do
      areas = @loft ++ [{"attic", "Attic"}, {"den", "Dad's Den"}]

      assert new(%{}, inventory(areas, [@lamp])) == %{
               "home/loft/lamp.device" => "type: light\nentity: light.loft_lamp\n",
               "home/attic/attic.room" => "area: Attic\n",
               "home/dad-s-den/dad-s-den.room" => "area: Dad's Den\n"
             }
    end

    test "invariant: a second look changes nothing" do
      {_made_up, inventory} = made_up_house()
      files = follow(%{}, inventory)
      assert Follow.steps(files, inventory) == []
    end
  end

  describe "a thing" do
    test "success: one with a file gets no other one, and a deleted one comes back" do
      files = follow(%{}, inventory(@loft, [@lamp]))
      kettle = thing("switch.loft_kettle", "Loft Kettle", "loft")
      inventory = inventory(@loft, [kettle, @lamp])

      assert new(files, inventory) == %{
               "home/loft/kettle.device" => "entity: switch.loft_kettle\n"
             }

      assert new(%{}, inventory) |> Map.take(Map.keys(files)) == files
    end

    test "success: a file can name more than one, and it can be in any room, or in a wrong place" do
      bulbs = for id <- 1..3, do: thing("light.loft_bulb_#{id}", "Loft Bulb #{id}", "loft")
      inventory = inventory(@loft, [@lamp | bulbs])

      assert new(
               %{
                 "home/loft/chandelier.device" =>
                   "type: light\nentity: light.loft_bulb_1, light.loft_bulb_2, light.loft_bulb_3\n",
                 "home/attic/lamp.device" => "type: light\nentity: light.loft_lamp\n"
               },
               inventory
             ) == %{}

      assert new(
               %{
                 "home/bulbs.device" => "entity:\n  - light.loft_bulb_1\n  - light.loft_bulb_2",
                 "lamps/loft/wrong.device" =>
                   "tipe: light\nEntity:light.loft_bulb_3, Light.Loft_Lamp"
               },
               inventory
             ) == %{}
    end

    test "success: a camera gets no file by itself, and Orac leaves the one of a person as it is" do
      inventory = inventory(@loft, [thing("camera.loft_door", "Loft Door", "loft")])
      assert Map.keys(new(%{}, inventory)) == ["home/loft/loft.room"]
      own = %{"home/loft/door.device" => "type: camera\nentity: camera.loft_door\n"}
      assert Follow.steps(own, inventory) == []
    end

    test "success: a note about a thing is no file for it" do
      for text <- [
            "# Not light.loft_lamp\nentity: switch.loft # light.loft_lamp",
            "entity: switch.loft\n\t# Not light.loft_lamp\n"
          ] do
        files = %{"home/loft/plug.device" => text}
        assert Map.keys(new(files, inventory(@loft, [@lamp]))) == ["home/loft/lamp.device"]
      end
    end

    test "success: a device and an activity of a person keep their names" do
      files = %{
        "home/loft/lamp.device" => "type: light\nentity: light.old\n",
        "home/loft/activities/lamp-2.activity" => "remote: lamp\n"
      }

      assert Map.keys(new(files, inventory(@loft, [@lamp]))) == ["home/loft/lamp-3.device"]
    end

    test "success: a TV that Home Assistant has twice gets one file, from its maker" do
      tv = &thing(&1, "TV", "loft", device: "tv", integration: &2, class: &3)

      players = [
        tv.("media_player.a_tv", "dlna_dmr", nil),
        tv.("media_player.tv", "samsungtv", "tv")
      ]

      inventory = inventory(@loft, players)

      assert new(%{}, inventory) == %{
               "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.tv\n"
             }

      own = %{"home/loft/tv.device" => "type: samsung-tv\nentity: remote.tv\n"}
      with_remote = inventory(@loft, [tv.("remote.tv", "samsungtv", nil) | players])
      assert new(own, with_remote) == %{}
    end

    test "success: a receiver has a part in another room, and two TVs are two" do
      areas = @loft ++ [{"attic", "Attic"}]
      zone = &thing(&1, &2, &3, device: &4, integration: "denonavr", class: "receiver")

      things = [
        zone.("media_player.loft", "Receiver", "loft", "receiver"),
        zone.("media_player.attic", "Receiver Zone 2", "attic", "receiver"),
        zone.("media_player.other", "Receiver", "loft", nil),
        zone.("media_player.third", "Receiver", "loft", nil)
      ]

      assert Map.keys(new(%{}, inventory(areas, things))) == [
               "home/attic/receiver-zone-2.device",
               "home/loft/receiver-2.device",
               "home/loft/receiver-3.device",
               "home/loft/receiver.device"
             ]
    end
  end

  describe "an Apple TV" do
    # Home Assistant gives the sensor the name of the Apple TV, but a person can change that.
    test "success: its file names the sensor for a text field, also with a type of one's own" do
      own = %{"meta/types/my-box.device" => "type: apple-tv\nfits: apple_tv\n"}
      box = &thing(&1, "Loft Box", "loft", device: "box", integration: "apple_tv")
      parts = Enum.map(["media_player.box", "remote.box", "binary_sensor.typing"], box)

      for {files, type} <- [{%{}, "apple-tv"}, {own, "my-box"}] do
        assert new(files, inventory(@loft, parts)) == %{
                 "home/loft/box.device" =>
                   "type: #{type}\nentity: media_player.box, binary_sensor.typing\n"
               }
      end
    end
  end

  # Google Cast says of a speaker that it is one, and nothing of a TV or a stick.
  describe "a TV that is there twice" do
    @tcl thing("media_player.tcl_2", "TCL TV", "loft",
           class: "tv",
           integration: "androidtv_remote",
           maker: "TCL",
           model: "Smart TV Pro"
         )
    @cast thing("media_player.tcl", "TCL TV", "loft", integration: "cast", maker: "TCL")
    @dlna thing("media_player.tcl_3", "TCL TV", "loft", integration: "dlna_dmr")
    @tcl_file "type: android-tv\nentity: media_player.tcl_2\n"
    @cast_file "type: player\nentity: media_player.tcl\n"

    test "success: it gets one file, for the one with all the keys" do
      for things <- [[@cast, @tcl], [@tcl, @dlna, @cast]],
          do:
            assert(
              new(%{}, inventory(@loft, things)) == %{"home/loft/tcl-tv.device" => @tcl_file}
            )

      assert new(%{}, inventory(@loft, [@dlna, @cast])) == %{
               "home/loft/tcl-tv.device" => @cast_file
             }
    end

    test "success: the name of the room proves nothing, and the same model does" do
      stick = %{@cast | maker: "Google Inc.", model: "Chromecast Ultra"}
      apple_tv = %{@tcl | integration: "apple_tv", class: nil, model: "Apple TV 4K"}
      with_model = %{@cast | model: "Smart TV Pro"}
      named = &%{&1 | name: &2}
      both = [@cast.entity, @tcl.entity]

      assert with_a_file([named.(@cast, "Loft"), named.(apple_tv, "Loft")]) == both

      assert with_a_file([named.(@dlna, "Loft"), named.(apple_tv, "Loft")]) == [
               @tcl.entity,
               @dlna.entity
             ]

      assert with_a_file([named.(with_model, "Loft"), named.(@tcl, "Loft")]) == [@tcl.entity]
      assert with_a_file([named.(with_model, "Telly"), @tcl]) == [@tcl.entity]
      assert with_a_file([%{@cast | area: "attic"}, @tcl]) == both

      # Google often gives a stick the name of the TV that it is plugged into.
      assert with_a_file([stick, @tcl]) == both

      assert with_a_file([%{stick | model: "Chromecast"}, %{@tcl | model: "Chromecast"}]) ==
               [@tcl.entity]
    end

    # The names and the models of one TV, as each integration says them.
    test "success: HomeKit and SmartThings bring a TV once more too" do
      tv = &thing(&1, &2, "loft", class: "tv", integration: &3, maker: &4, model: &5)
      lg = tv.("media_player.lg", "LG webOS TV", "webostv", "LG", "OLED55B9PUA")
      homekit = tv.("media_player.lg_2", "LG AF80", "homekit_controller", nil, "OLED55B9PUA")
      assert with_a_file([homekit, lg]) == [lg.entity]

      samsung = tv.("media_player.tv", "Samsung 8 Series", "samsungtv", "Samsung", "UN49MU8000")
      again = tv.("media_player.tv_2", "[TV] Samsung", "smartthings", nil, "UN49MU8000")
      bar = %{again | entity: "media_player.bar", class: "speaker", model: "HW-Q990C"}
      assert with_a_file([again, bar, samsung]) == [bar.entity, samsung.entity]
    end

    # A TV of Sony has one model in the shop, and another one in Android.
    test "success: with one TV of a maker in the room, two integrations mean that one" do
      sony = %{@tcl | integration: "braviatv", name: "TV", maker: "Sony", model: "XR-55A80J"}
      cast = %{@cast | name: "Telly", maker: "Sony Corporation", model: "BRAVIA 4K VH2"}
      both = [cast.entity, sony.entity]
      assert with_a_file([cast, sony]) == [sony.entity]
      assert with_a_file([%{cast | class: "speaker"}, sony]) == both
      assert with_a_file([%{cast | area: "attic"}, sony]) == both
      for maker <- ["TCL", nil], do: assert(with_a_file([%{cast | maker: maker}, sony]) == both)

      # Nobody knows which one of these two it is.
      second =
        thing("media_player.telly_2", "Telly 2", "loft", integration: "cast", maker: "Sony")

      assert with_a_file([cast, second, sony]) == both ++ [second.entity]

      # A person can have a box and a stick of Google at one TV.
      box = %{sony | maker: "Google", model: "Google TV Streamer"}
      assert with_a_file([%{cast | maker: "Google Inc.", model: "Chromecast"}, box]) == both
    end

    # Their makers and Android TV Remote each bring a whole remote.
    @bravia thing("media_player.bravia", "Bravia", "loft",
              class: "tv",
              integration: "braviatv",
              maker: "Sony",
              model: "XR-55A80J"
            )
    @bravia_android %{
      @bravia
      | id: "bravia with Android",
        entity: "media_player.bravia_2",
        name: "Telly",
        integration: "androidtv_remote",
        model: "BRAVIA 4K VH2"
    }
    @philips %{
      @bravia
      | id: "philips",
        entity: "media_player.philips",
        name: "TV",
        integration: "philips_js",
        maker: "Philips",
        model: "65OLED855/12"
    }
    @philips_android %{
      @bravia_android
      | id: "philips with Android",
        entity: "media_player.philips_2",
        maker: "TPV",
        model: "2021/22 Philips UHD Android TV"
    }

    test "success: a TV of Sony or Philips with Android inside gets one file too" do
      cast = %{@cast | maker: "Sony", model: "BRAVIA 4K VH2"}
      assert with_a_file([@bravia_android, @bravia]) == [@bravia.entity]
      assert with_a_file([cast, @bravia_android, @bravia]) == [@bravia.entity]
      assert with_a_file([@philips_android, @philips]) == [@philips.entity]
      cast = %{cast | maker: "TPV"}
      assert with_a_file([cast, @philips_android, @philips]) == [@philips.entity]
    end

    test "invariant: a box with the name of such a TV is another thing" do
      box = %{@bravia_android | name: "Bravia", maker: "Xiaomi", model: "MIBOX4"}
      assert with_a_file([box, @bravia]) == [@bravia.entity, box.entity]
      assert with_a_file([%{box | name: "TV"}, @philips]) == [box.entity, @philips.entity]
    end

    test "invariant: with two of them in one room, nobody knows which one it is" do
      second = %{@bravia_android | id: "second", entity: "media_player.bravia_3", name: "Second"}
      three = [@bravia, @bravia_android, second]
      assert with_a_file(three) == Enum.map(three, & &1.entity)
    end

    @bravia_file "type: sony-tv\nentity: media_player.bravia\n"
    @bravia_android_file "type: android-tv\nentity: media_player.bravia_2\n"

    # First Home Assistant does not know the maker of the second one, and so Orac writes a file for each.
    @apart_then_one [
      inventory(@loft, [@bravia, %{@bravia_android | maker: nil}]),
      inventory(@loft, [@bravia, @bravia_android])
    ]

    test "success: of two files, the lesser one goes, but not while a line needs it" do
      two = %{
        "home/loft/bravia.device" => @bravia_file,
        "home/loft/telly.device" => @bravia_android_file
      }

      film = %{"home/loft/activities/film.activity" => "remote: telly\n"}
      assert files_after(Enum.take(@apart_then_one, 1)) == two
      assert files_after(@apart_then_one) == Map.delete(two, "home/loft/telly.device")
      assert files_after(film, @apart_then_one) == Map.merge(two, film)
    end

    test "success: so it does when a person has given the better one to the whole house" do
      house = %{"home/anywhere/bravia.device" => @bravia_file}
      telly = %{"home/loft/telly.device" => @bravia_android_file}
      assert files_after(house, Enum.take(@apart_then_one, 1)) == Map.merge(house, telly)
      after_that = files_after(house, @apart_then_one)
      assert Map.take(after_that, Map.keys(telly)) == %{}
      assert Map.take(after_that, Map.keys(house)) == house
    end

    test "invariant: when a person has hidden the better one, the file of the other one stays" do
      in_a_hidden_room = %{
        "home/loft/loft.room" => "area: Loft\n",
        "home/attic/attic.room" => "show: no\n",
        "home/attic/bravia.device" => @bravia_file
      }

      for files <- [
            %{"home/loft/bravia.device" => @bravia_file <> "show: no\n"},
            in_a_hidden_room
          ],
          do:
            assert(
              files_after(files, @apart_then_one) ==
                Map.put(files, "home/loft/telly.device", @bravia_android_file)
            )
    end

    test "success: a file gets the better one, but not when a panel has a key that gets lost" do
      android = "type: android-tv\nentity: media_player.philips_2\n"
      philips = "type: philips-tv\nentity: media_player.philips\n"
      both = inventory(@loft, [@philips, @philips_android])
      changes = [inventory(@loft, [@philips_android]), both]
      info = %{"home/loft/telly.orac" => "Info\n"}
      last = %{"home/loft/telly.orac" => "Last channel\n"}

      in_an_activity = %{
        "home/loft/activities/news.activity" => "remote: telly\n",
        "home/loft/activities/news.orac" => "Last channel\n"
      }

      assert files_after(info, changes) == Map.put(info, "home/loft/telly.device", philips)

      for files <- [last, in_an_activity],
          do:
            assert(
              files_after(files, changes) ==
                Map.merge(files, %{
                  "home/loft/telly.device" => android,
                  "home/loft/tv.device" => philips
                })
            )
    end

    test "invariant: a lamp with the name of a TV is another thing" do
      lamp = thing("light.tcl", "TCL TV", "loft", integration: "smartthings", maker: "TCL")
      assert with_a_file([lamp, @tcl]) == [lamp.entity, @tcl.entity]
    end

    test "success: a speaker is no TV, and one of Music Assistant is the one that it plays on" do
      speaker = &thing(&1, &2, "loft", class: "speaker", integration: &3)
      sonos = speaker.("media_player.sonos", "Loft", "sonos")
      nest = speaker.("media_player.nest", "Loft", "cast")
      again = for id <- ["a", "b"], do: speaker.("media_player.#{id}", "Loft", "music_assistant")

      assert with_a_file([nest, sonos | again]) == [nest.entity, sonos.entity]

      assert with_a_file([%{@cast | name: "Beam"}, %{sonos | name: "Beam"}]) ==
               [sonos.entity, @cast.entity]
    end

    # The entity IDs of these things that get a file.
    defp with_a_file(things) do
      named =
        for {_path, text} <- new(%{}, inventory(@both, things)),
            [_type, "entity: " <> entity] <- [String.split(text, "\n", trim: true)],
            do: entity

      Enum.sort(named)
    end

    test "success: the file of Orac gets the better one, with its old name and its panel" do
      person = %{
        "home/loft/tcl-tv.orac" => "Volume\n",
        "home/loft/activities/films.activity" => "remote: tcl-tv\n"
      }

      assert files_after(person, [inventory(@loft, [@cast]), inventory(@loft, [@cast, @tcl])]) ==
               Map.put(person, "home/loft/tcl-tv.device", @tcl_file)

      # Home Assistant can make one device of the two.
      one = fn things -> inventory(@loft, for(thing <- things, do: %{thing | device: "tcl"})) end

      assert files_after([one.([@dlna]), one.([@dlna, %{@tcl | name: "Telly"}])]) == %{
               "home/loft/tcl-tv.device" => @tcl_file
             }
    end

    test "success: with two files, that of Google Cast goes, and the file of a person stays" do
      both = inventory(@loft, [@cast, @tcl])
      hidden = %{"home/loft/tcl-tv.device" => @cast_file <> "show: no\n"}

      assert files_after(%{"home/loft/telly.device" => @tcl_file <> "name: Telly\n"}, [
               inventory(@loft, [@cast]),
               both
             ]) == %{"home/loft/telly.device" => @tcl_file <> "name: Telly\n"}

      assert files_after(hidden, [both, both]) ==
               Map.put(hidden, "home/loft/tcl-tv-2.device", @tcl_file)
    end

    test "success: that of Google Cast comes back when somebody has removed the better one" do
      both = inventory(@loft, [@cast, @tcl])
      gone = inventory(@loft, [@cast], ["media_player.tcl_2"])

      assert files_after([both, gone]) == %{"home/loft/tcl-tv.device" => @cast_file}
    end

    test "invariant: while one of them is still on its way, no file changes" do
      late = &%{&1 | name: nil, class: nil, device_name: "TCL TV"}
      both = inventory(@loft, [@cast, @tcl])
      without_keys = inventory(@loft, [@cast, late.(@tcl)])

      assert files_after([both, without_keys]) == %{"home/loft/tcl-tv.device" => @tcl_file}
      assert files_after([without_keys]) == %{"home/loft/tcl-tv.device" => @cast_file}

      # Nobody knows yet that this one is a speaker.
      nest = thing("media_player.nest", "TCL TV", "loft", class: "speaker", integration: "cast")
      files = files_after([inventory(@loft, [nest, @tcl])])

      assert files_after([inventory(@loft, [nest, @tcl]), inventory(@loft, [late.(nest), @tcl])]) ==
               files

      assert files["home/loft/tcl-tv.device"] == "type: speaker\nentity: media_player.nest\n"
    end
  end

  describe "a room" do
    test "success: the folder of a person stays as it is, with its own name" do
      files = %{"Our House/Dad's Den/plug.device" => "entity: switch.plug\n"}
      lamp = thing("light.den", "Lamp", "den")

      assert new(files, inventory([{"den", "Dad's Den"}, {"loft", "Loft"}], [lamp])) == %{
               "Our House/Dad's Den/lamp.device" => "type: light\nentity: light.den\n",
               "Our House/loft/loft.room" => "area: Loft\n"
             }
    end

    test "success: the line area says which one it is, by the name or by the id" do
      files = %{
        "home/den/den.room" => "area: Snug\n",
        "home/cellar/cellar.room" => "name: Down There\narea: old_cellar\n"
      }

      things = [thing("light.a", "A", "the_snug"), thing("light.b", "B", "old_cellar")]
      areas = [{"the_snug", "Snug"}, {"old_cellar", "Music Room"}]

      assert Map.keys(new(files, inventory(areas, things))) == [
               "home/cellar/b.device",
               "home/den/a.device"
             ]
    end

    test "success: with no such line, the things in a folder say it" do
      files = %{"home/hideout/lamp.device" => "type: light\nentity: light.loft_lamp\n"}
      radio = thing("media_player.radio", "Radio", "loft", class: "speaker")

      assert new(files, inventory(@loft, [@lamp, radio])) == %{
               "home/hideout/hideout.room" => "area: Loft\n",
               "home/hideout/radio.device" => "type: speaker\nentity: media_player.radio\n"
             }
    end

    # A person can forget the line `area`.
    test "invariant: the pages take a folder for the same area as this does" do
      files = %{
        "home/hideout/hideout.room" => "name: Hideout\n",
        "home/hideout/lamp.device" => "type: light\nentity: light.loft_lamp\n",
        "home/hut/hut.room" => "show: yes\n",
        "home/hut/bulb.device" => "type: light\nentity: light.attic_bulb\n"
      }

      inventory = inventory(@both, [@lamp, thing("light.attic_bulb", "Attic Bulb", "attic")])
      assert new(files, inventory) == %{}
      assert {[%{rooms: rooms}], []} = read(files, inventory)

      assert for(%{name: name, devices: [_lights, thing]} <- rooms, do: {name, thing.name}) ==
               [{"Attic", "Bulb"}, {"Hideout", "Lamp"}]
    end

    test "success: a folder with things of two rooms is neither of them" do
      files = %{
        "home/upstairs/lamp.device" => "type: light\nentity: light.loft_lamp\n",
        "home/upstairs/bulb.device" => "type: light\nentity: light.attic\n"
      }

      areas = @loft ++ [{"attic", "Attic"}]
      things = [@lamp, thing("light.attic", "Attic", "attic")]

      assert Map.keys(new(files, inventory(areas, things))) == [
               "home/attic/attic.room",
               "home/loft/loft.room"
             ]
    end

    test "success: an area with a new name keeps its folder, and the file of the room has the name" do
      files = follow(%{}, inventory(@loft, [@lamp]))
      renamed = inventory([{"loft", "Studio"}], [@lamp])
      assert new(files, renamed) == %{"home/loft/loft.room" => "area: Studio\n"}

      assert {[%{rooms: [%{id: "home/loft", name: "Studio"}]}], []} =
               files |> follow(renamed) |> read(renamed)
    end

    test "success: an area with a name that Orac keeps gets another folder" do
      areas = [{"anywhere", "Anywhere"}, {"activities", "Activities"}, {"sofa", "🛋"}]
      files = %{"home/anywhere/sofa.device" => "type: light\nentity: light.sofa\n"}

      assert new(files, inventory(areas, [])) == %{
               "home/anywhere-room/anywhere-room.room" => "area: Anywhere\n",
               "home/activities-room/activities-room.room" => "area: Activities\n",
               "home/sofa-2/sofa-2.room" => "area: 🛋\n"
             }
    end

    test "success: a name with signs that mean something in a file is still the same name" do
      areas = [{"a", "Kids: #1 \"Fun\""}, {"b", "\\o/"}]
      inventory = inventory(areas, [])
      assert {[house], []} = %{} |> follow(inventory) |> read(inventory)
      assert Enum.sort(for room <- house.rooms, do: room.name) == ["Kids: #1 \"Fun\"", "\\o/"]
    end

    test "success: a folder with only a file in a wrong place is the room, and it gets a file" do
      files = %{"home/loft/watch.activity" => "remote: lamp\n"}
      assert new(files, inventory(@loft, [])) == %{"home/loft/loft.room" => "area: Loft\n"}
    end
  end

  # What Orac has after it has followed each of these inventories, one after the other. A person can change the files between
  # two of them, with a function.
  defp after_all(files, changes) do
    for change <- changes, reduce: {files, %Memory{}} do
      {files, memory} when is_function(change) ->
        {change.(files), memory}

      {files, memory} ->
        done = for step <- Follow.steps(files, change, memory), do: {step, :ok}
        files = Enum.reduce(done, files, fn {step, :ok}, files -> Step.files(step, files) end)
        {files, Follow.remember(files, change, memory, done)}
    end
  end

  defp files_after(files \\ %{}, changes), do: files |> after_all(changes) |> elem(0)

  defp in_area(thing, area), do: %{thing | area: area}

  describe "a thing with another room in Home Assistant" do
    test "success: its file goes there, with its panel, and the empty room stays" do
      panel = %{"home/loft/lamp.orac" => "On, Off\n"}

      moved =
        files_after(panel, [
          inventory(@both, [@lamp]),
          inventory(@both, [in_area(@lamp, "attic")])
        ])

      assert moved == %{
               "home/attic/lamp.device" => @lamp_file,
               "home/attic/lamp.orac" => "On, Off\n",
               "home/attic/attic.room" => "area: Attic\n",
               "home/loft/loft.room" => "area: Loft\n"
             }
    end

    # Else its lamp would not answer any more after it has got another entity ID.
    test "invariant: there, it is still a file of Orac, and goes along with its thing" do
      in_the_attic = in_area(@lamp, "attic")
      moved = [inventory(@both, [@lamp]), inventory(@both, [in_the_attic])]
      renamed = inventory(@both, [%{in_the_attic | entity: "light.lantern"}])

      assert files_after(moved ++ [renamed])["home/attic/lamp.device"] ==
               "type: light\nentity: light.lantern\n"

      refute is_map_key(
               files_after(moved ++ [inventory(@both, [], [@lamp.entity])]),
               "home/attic/lamp.device"
             )
    end

    test "success: the file of a person goes too, and it keeps its name" do
      own = %{"home/Loft/Big Lamp.device" => "name: Big\n" <> @lamp_file}

      moved =
        files_after(own, [inventory(@both, [@lamp]), inventory(@both, [in_area(@lamp, "attic")])])

      assert moved["home/attic/Big Lamp.device"] == own["home/Loft/Big Lamp.device"]
      refute is_map_key(moved, "home/Loft/Big Lamp.device")
    end

    test "success: a file that a person has put into some room stays there" do
      fan = thing("switch.loft_fan", "Loft Fan", "loft")
      before = inventory(@both, [@lamp, fan])
      after_it = inventory(@both, [in_area(@lamp, "attic"), fan])

      own = %{
        "home/hideout/lamp.device" => @lamp_file,
        "home/loft/fan.device" => "type: switch\nentity: switch.loft_fan\n"
      }

      assert files_after(own, [before, after_it])["home/hideout/lamp.device"] == @lamp_file

      moved_back = fn files ->
        {text, others} = Map.pop!(files, "home/attic/lamp.device")
        Map.put(others, "home/loft/lamp.device", text)
      end

      files = files_after([before, after_it, moved_back, after_it])
      assert files["home/loft/lamp.device"] == @lamp_file
      refute is_map_key(files, "home/attic/lamp.device")
    end

    test "success: a thing with no room for a while is still in the one before" do
      nowhere = inventory(@both, [in_area(@lamp, nil)])
      files = files_after([inventory(@both, [@lamp]), nowhere])
      assert files["home/loft/lamp.device"] == @lamp_file

      files =
        files_after(files, [
          inventory(@both, [@lamp]),
          nowhere,
          inventory(@both, [in_area(@lamp, "attic")])
        ])

      assert files["home/attic/lamp.device"] == @lamp_file
    end

    test "success: a chandelier goes when the last one of its lamps has gone" do
      bulbs = for id <- 1..2, do: thing("light.bulb_#{id}", "Bulb #{id}", "loft")

      chandelier = "type: light\nentity: light.bulb_1, light.bulb_2\n"
      own = %{"home/loft/chandelier.device" => chandelier}
      [first, second] = bulbs
      half = [in_area(first, "attic"), second]

      files = files_after(own, [inventory(@both, bulbs), inventory(@both, half)])
      assert files["home/loft/chandelier.device"] == chandelier

      all = Enum.map(bulbs, &in_area(&1, "attic"))

      files =
        files_after(own, [inventory(@both, bulbs), inventory(@both, half), inventory(@both, all)])

      assert files["home/attic/chandelier.device"] == chandelier
    end

    test "success: a name that is taken there gets a number" do
      other = thing("light.attic_lamp", "Attic Lamp", "attic")

      files =
        files_after([
          inventory(@both, [@lamp, other]),
          inventory(@both, [in_area(@lamp, "attic"), other])
        ])

      assert files["home/attic/lamp-2.device"] == @lamp_file
    end

    test "success: only the player counts, and not its remote" do
      player = thing("media_player.loft", "Loft", "loft", device: "box", class: "tv")
      remote = thing("remote.box", "Box", "loft", device: "box")
      there = inventory(@both, [in_area(player, "attic"), remote])
      files = files_after([inventory(@both, [player, remote]), there])
      assert files["home/attic/tv.device"] == "type: tv\nentity: media_player.loft, remote.box\n"
    end

    test "failure: a move that did not work comes again, but not in a folder where nobody lets Orac write" do
      moved = inventory(@both, [in_area(@lamp, "attic")])
      own = %{"home/loft/lamp.device" => @lamp_file <> "name: Lantern\n"}
      {files, memory} = after_all(own, [inventory(@both, [@lamp])])
      assert [{:move, _from, _to} = move | _more] = Follow.steps(files, moved, memory)

      assert [^move | _more] =
               Follow.steps(
                 files,
                 moved,
                 Follow.remember(files, moved, memory, [{move, {:error, :enospc}}])
               )

      never = Follow.remember(files, moved, memory, [{move, {:error, :read_only}}])
      assert Follow.steps(files, moved, never) == []
    end
  end

  describe "a thing that a person has put into another room than Home Assistant has" do
    @desk "type: light\nentity: light.loft_lamp\n"

    test "success: it is a difference, with both rooms" do
      files = %{"home/loft/fan.device" => "type: fan\n", "home/Attic/desk.device" => @desk}

      assert Follow.differences(files, inventory(@both, [@lamp]), %Memory{}) == [
               %{
                 path: "home/Attic/desk.device",
                 id: "home/attic/desk",
                 room: "home/attic",
                 there: "home/loft",
                 area: %{id: "loft", name: "Loft"}
               }
             ]
    end

    test "success: there is none in the same room, for the whole house, with no area, or with two of them" do
      bulbs = [thing("light.one", "One", "loft"), thing("light.two", "Two", "attic")]
      things = [@lamp, thing("light.nowhere", "Nowhere", nil) | bulbs]

      files = %{
        "home/loft/lamp.device" => @desk,
        "home/anywhere/lamp.device" => @desk,
        "home/loft/nowhere.device" => "type: light\nentity: light.nowhere\n",
        "home/loft/bulbs.device" => "type: light\nentity: light.one, light.two\n",
        "home/attic/group.device" => "type: group\ndevices: lamp\n",
        "home/attic/gone.device" => "type: light\nentity: light.gone\n"
      }

      assert Follow.differences(files, inventory(@both, things), %Memory{}) == []
    end

    test "success: the file can go to the other room, with its panel" do
      files = %{"home/Attic/desk.device" => @desk, "home/Attic/desk.orac" => "On, Off\n"}

      assert Follow.to_its_area(
               files,
               inventory(@both, [@lamp]),
               %Memory{},
               "home/Attic/desk.device"
             ) == [
               {:move, "home/Attic/desk.device", "home/loft/desk.device"},
               {:move, "home/Attic/desk.orac", "home/loft/desk.orac"}
             ]
    end

    # A person can delete the file of a thing and forget its panel.
    test "success: it gets a number when the name is taken there, also by a panel alone" do
      inventory = inventory(@both, [@lamp])
      files = %{"home/Attic/desk.device" => @desk, "home/loft/desk.orac" => "Off\n"}
      path = "home/Attic/desk.device"

      to = fn files ->
        files |> Follow.to_its_area(inventory, %Memory{}, path) |> Enum.map(&elem(&1, 2))
      end

      assert to.(files) == ["home/loft/desk.device"]

      assert to.(Map.put(files, "home/Attic/desk.orac", "On\n")) ==
               ["home/loft/desk-2.device", "home/loft/desk-2.orac"]

      assert to.(Map.put(files, "home/loft/desk.device", "type: fan\n")) ==
               ["home/loft/desk-2.device"]
    end

    test "success: Home Assistant can move the thing, and what other files name stays there" do
      other = thing("light.other", "Other", "loft")

      files = %{
        "home/Attic/desk.device" => @desk,
        "home/loft/other.device" => "entity: light.other\n"
      }

      assert Follow.to_its_file(
               files,
               inventory(@both, [@lamp, other]),
               %Memory{},
               "home/Attic/desk.device"
             ) ==
               %{things: [@lamp], others: [other], area: %{id: "attic", name: "Attic"}}

      assert %{area: nil} =
               Follow.to_its_file(
                 files,
                 inventory(@loft, [@lamp]),
                 %Memory{},
                 "home/Attic/desk.device"
               )
    end
  end

  describe "a thing that no file names" do
    @fan thing("switch.fan", "Fan", nil)
    @telly thing("media_player.telly", "Telly", nil, class: "tv", integration: "samsungtv")

    defp new_things(files, things) do
      for one <- Follow.new_things(files, inventory(@loft, things), %Memory{}),
          do: {one.thing.entity, one.name, one.type, one.room}
    end

    test "success: it has a name, the room of its area, and a type if Orac knows one" do
      assert new_things(%{}, [@telly, @lamp, @fan]) == [
               {"light.loft_lamp", "Lamp", "light", "home/loft"},
               {"media_player.telly", "Telly", "samsung-tv", nil},
               {"switch.fan", "Fan", nil, nil}
             ]

      assert [%{is: is}] = Follow.new_things(%{}, inventory(@loft, [@telly]), %Memory{})
      assert "tv" in is
    end

    test "success: the types and the rooms of a person count" do
      files = %{
        "meta/types/frame.device" => "type: tv\nfits: samsungtv\n",
        "home/up/up.room" => "area: Loft\n"
      }

      assert new_things(files, [@telly, @lamp]) == [
               {"light.loft_lamp", "Lamp", "light", "home/up"},
               {"media_player.telly", "Telly", "frame", nil}
             ]
    end

    test "success: with a file in any folder it is no new one, and neither is another part of it" do
      again = %{@telly | entity: "media_player.telly_2", integration: "dlna_dmr"}
      parts = for one <- [@telly, again], do: %{one | device: "telly"}
      file = "type: samsung-tv\nentity: media_player.telly\n"

      assert [{"media_player.telly", _name, _type, nil}] = new_things(%{}, parts)

      for path <- ["home/loft/tv.device", "home/anywhere/tv.device", "home/tv.device"],
          do: assert(new_things(%{path => file}, parts) == [])
    end

    @cast %{@telly | entity: "media_player.cast", integration: "cast", class: nil}

    defp wait(things), do: for({entity, _name, _type, nil} <- new_things(%{}, things), do: entity)

    # One TV as its maker and Google Cast say it, each with something else.
    defp wait(telly, cast), do: wait([Map.merge(@cast, cast), Map.merge(@telly, telly)])

    # Else a person would get the same question twice.
    test "success: one that Home Assistant has twice is there once, also before it has a room" do
      homekit = %{@telly | entity: "media_player.homekit", integration: "homekit_controller"}
      assert wait([@cast, @telly]) == [@telly.entity]
      assert wait([@cast, homekit, @telly]) == [@telly.entity]
      assert wait([@cast, homekit]) == [homekit.entity]

      in_the_loft = %{@telly | area: "loft"}
      assert [{"media_player.telly", _, _, "home/loft"}] = new_things(%{}, [@cast, in_the_loft])
    end

    test "success: when a person does not want to see it, the other one is no question either" do
      file = "type: samsung-tv\nentity: media_player.telly\nshow: no\n"
      assert new_things(%{"home/anywhere/telly.device" => file}, [@cast, @telly]) == []
    end

    test "failure: of two equal TVs all stay, because nobody knows which two are one" do
      [telly_2, cast_2] = for one <- [@telly, @cast], do: %{one | entity: one.entity <> "_2"}
      four = [@cast, cast_2, @telly, telly_2]

      for things <- [four, [@cast, cast_2, @telly], [@cast, @telly, telly_2]],
          do: assert(wait(things) == for(one <- things, do: one.entity))

      # The one in the loft can be this TV.
      assert wait([%{@cast | area: "loft"}, cast_2, @telly]) == [cast_2.entity, @telly.entity]
    end

    test "failure: with the name of a room alone, or with two names, both stay" do
      both = [@cast.entity, @telly.entity]
      assert wait(%{name: "Loft"}, %{name: "Loft"}) == both
      assert wait(%{model: "QE55"}, %{name: "Hall TV", model: "QE55"}) == both
      # Google often gives a stick the name of the TV that it is plugged into.
      assert wait(%{model: "QE55"}, %{maker: "Google Inc.", model: "Chromecast"}) == both
    end

    # No area has the name Cinema, so nothing else says that this name proves nothing.
    test "failure: of two makers both stay" do
      for {name, maker} <- [{"Cinema", "Apple"}, {"TV", "Samsung"}] do
        [telly, cast] = for maker <- [maker, "Sony"], do: %{name: name, maker: maker}
        assert wait(telly, cast) == [@cast.entity, @telly.entity]
      end
    end

    test "success: a maker can have its name in two ways, or none, and Music Assistant names itself" do
      music = %{maker: "Music Assistant", integration: "music_assistant"}

      for cast <- [%{maker: "Samsung Electronics"}, %{maker: nil}, music],
          do: assert(wait(%{maker: "Samsung"}, cast) == [@telly.entity])

      assert wait(%{maker: nil}, %{maker: "Samsung"}) == [@telly.entity]
    end

    test "success: with the same model too, each name is enough" do
      for more <- [%{name: "Loft", model: "QE55"}, %{maker: "Google Inc.", model: "Chromecast"}],
          do: assert(wait(more, more) == [@telly.entity])
    end

    test "failure: while nobody can read a file, there is none, because it can name the thing" do
      assert new_things(%{"home/loft/a.device" => {:error, :eacces}}, [@fan]) == []
    end

    test "success: Home Assistant can put it into a room, and what else is new or in a file stays" do
      [one, two] = for n <- 1..2, do: %{@fan | entity: "switch.fan_#{n}", device: "plug"}
      files = %{"home/loft/lamp.device" => @lamp_file, "home/attic/attic.orac" => "Off\n"}
      inventory = inventory(@loft, [@lamp, one, two])

      assert Follow.to_room(files, inventory, %Memory{}, [one.entity], "home/loft") ==
               %{things: [one], others: [@lamp, two], area: %{id: "loft", name: "Loft"}}

      assert %{area: nil, things: [^one, ^two], others: [@lamp]} =
               Follow.to_room(files, inventory, %Memory{}, [two.entity, one.entity], "home/attic")

      assert %{area: nil} = Follow.to_room(files, inventory, %Memory{}, [one.entity], nil)
    end

    test "success: the light of a TV goes along with it, but of two lights each one goes alone" do
      telly = %{@telly | device: "telly"}
      [one, two] = for n <- 1..2, do: thing("light.telly_#{n}", "Glow #{n}", nil, device: "telly")
      inventory = inventory(@loft, [telly, one, two])
      to_room = &Follow.to_room(%{}, inventory, %Memory{}, [&1.entity], "home/loft")
      assert %{things: [^telly], others: []} = to_room.(telly)
      assert %{things: [^one], others: [^two]} = to_room.(one)
    end

    test "success: with one part of a TV, all of them go" do
      parts =
        for {id, kind} <- [a: "dlna_dmr", b: "samsungtv"],
            do: %{@telly | entity: "media_player.#{id}", integration: kind, device: "telly"}

      inventory = inventory(@loft, parts)

      assert %{things: ^parts, others: []} =
               Follow.to_room(%{}, inventory, %Memory{}, ["media_player.b"], "home/loft")
    end

    test "success: one that belongs to the whole house gets its file there" do
      for_the_house =
        &Follow.for_the_house(&1, inventory(@loft, [@lamp, @fan, @telly]), %Memory{}, &2)

      assert for_the_house.(%{}, ["switch.fan"]) ==
               [{:create, "home/anywhere/fan.device", "entity: switch.fan\n"}]

      # A thing of the house has the id that a room can have too.
      files = %{
        "My House/Fan/lamp.device" => "type: light\nentity: light.other\n",
        "My House/anywhere/telly.device" => "type: light\nentity: light.telly\n"
      }

      assert for_the_house.(files, ["switch.fan", "media_player.telly"]) == [
               {:create, "My House/anywhere/fan-2.device", "entity: switch.fan\n"},
               {:create, "My House/anywhere/telly-2.device",
                "type: samsung-tv\nentity: media_player.telly\n"}
             ]
    end

    test "success: the house is there before it has a file" do
      assert Follow.house(%{}) == %{id: "home", path: "home"}

      assert Follow.house(%{"My House/anywhere/lamp.device" => @lamp_file}) ==
               %{id: "my-house", path: "My House"}
    end
  end

  describe "a thing that somebody has removed in Home Assistant" do
    @tv [
      thing("media_player.loft_tv", "Loft TV", "loft", class: "tv", device: "tv"),
      thing("remote.old_tv", "Loft TV", "loft", device: "tv")
    ]
    @tv_file "type: tv\nentity: media_player.loft_tv, remote.old_tv\n"

    test "success: its file goes when Orac wrote it, and that of a person stays" do
      before = inventory(@loft, [@lamp | @tv])

      after_it =
        inventory(@loft, [], ["light.loft_lamp", "media_player.loft_tv", "remote.old_tv"])

      assert files_after([before])["home/loft/tv.device"] == @tv_file
      assert files_after([before, after_it]) == %{"home/loft/loft.room" => "area: Loft\n"}

      own = &Map.update!(&1, "home/loft/tv.device", fn text -> text <> "name: Big One\n" end)

      assert files_after([before, own, after_it]) == %{
               "home/loft/tv.device" => @tv_file <> "name: Big One\n"
             }
    end

    test "success: while Home Assistant still has a part of it, its file stays" do
      after_it = inventory(@loft, tl(@tv), ["media_player.loft_tv"])
      assert files_after([inventory(@loft, @tv), after_it])["home/loft/tv.device"] == @tv_file
    end

    test "success: when somebody adds it again, its file is the same" do
      before = inventory(@loft, [@lamp | @tv])
      files = files_after([before])
      assert files_after([before, inventory(@loft, @tv, ["light.loft_lamp"]), before]) == files
    end

    test "invariant: one that is only missing costs no file, until somebody removes its area" do
      before = inventory(@loft, [@lamp | @tv])
      files = files_after([before])
      assert files_after([before, inventory(@loft, [])]) == files
      assert files_after([before, inventory(@loft, []), inventory([], [], ["loft"])]) == %{}
    end
  end

  describe "an area" do
    # Orac makes such an area for a room that a person has made in the files.
    test "success: one with the name that a person gave a room is that room" do
      files = %{"home/Attic/attic.room" => "name: Up There\n", "home/Attic/desk.device" => @desk}
      inventory = inventory([{"up_there", "Up There"}], [%{@lamp | area: "up_there"}])
      assert Follow.differences(files, inventory, %Memory{}) == []
      assert Follow.steps(files, inventory) == []
    end

    test "success: with another name it keeps its folder, also when another one takes the old name" do
      swapped = inventory([{"loft", "Attic"}, {"attic", "Loft"}], [@lamp])
      files = files_after([inventory(@both, [@lamp]), swapped])

      assert files == %{
               "home/loft/lamp.device" => @lamp_file,
               "home/loft/loft.room" => "area: Attic\n",
               "home/attic/attic.room" => "area: Loft\n"
             }

      assert {[%{rooms: rooms}], []} = read(files, swapped)

      assert for(room <- rooms, do: {room.id, room.name}) == [
               {"home/loft", "Attic"},
               {"home/attic", "Loft"}
             ]
    end

    test "success: a person can give it another folder, and the files of Orac go there" do
      mine = %{
        "home/den/den.room" => "area: Loft\n",
        "home/loft/fan.device" => "type: switch\nentity: switch.fan\n"
      }

      there = inventory(@loft, [@lamp, thing("switch.fan", "Fan", "loft")])

      assert files_after([there, &Map.merge(&1, mine), there]) == %{
               "home/den/den.room" => "area: Loft\n",
               "home/den/lamp.device" => @lamp_file,
               "home/loft/fan.device" => "type: switch\nentity: switch.fan\n"
             }

      empty = inventory(@loft, [])

      assert files_after([empty, &Map.merge(&1, %{"home/den/den.room" => "area: Loft\n"}), empty]) ==
               %{"home/den/den.room" => "area: Loft\n"}
    end

    test "success: Orac writes no new name into the file of a person" do
      own = %{"home/loft/loft.room" => "area: Loft\nshow: no\n"}
      renamed = inventory([{"loft", "Studio"}], [@lamp])

      assert files_after(own, [inventory(@loft, [@lamp]), renamed])["home/loft/loft.room"] ==
               own["home/loft/loft.room"]
    end

    test "success: after a person has removed it, the files of Orac go, and those of a person stay" do
      plug = thing("switch.loft_fan", "Loft Fan", "loft")
      before = inventory(@both, [@lamp, plug])

      after_it =
        inventory([{"attic", "Attic"}], [in_area(@lamp, nil), in_area(plug, nil)], ["loft"])

      assert files_after([before, after_it]) == %{"home/attic/attic.room" => "area: Attic\n"}

      changed = &Map.put(&1, "home/loft/fan.device", "type: switch\nentity: switch.loft_fan\n")

      assert files_after([before, changed, after_it]) == %{
               "home/attic/attic.room" => "area: Attic\n",
               "home/loft/fan.device" => "type: switch\nentity: switch.loft_fan\n"
             }
    end

    test "success: the things of a removed area that are in another one now take their files along" do
      after_it = inventory([{"attic", "Attic"}], [in_area(@lamp, "attic")], ["loft"])

      assert files_after([inventory(@both, [@lamp]), after_it]) == %{
               "home/attic/lamp.device" => @lamp_file,
               "home/attic/attic.room" => "area: Attic\n"
             }
    end

    test "invariant: one that is only missing costs no file, and neither do all of them" do
      files = files_after([inventory(@both, [@lamp])])

      for less <- [
            inventory([], []),
            inventory([{"attic", "Attic"}], [in_area(@lamp, nil)]),
            inventory([], [], ["cellar"])
          ],
          do: assert(files_after([inventory(@both, [@lamp]), less]) == files)
    end

    test "success: an area that comes back finds its folder" do
      studio = inventory([{"loft", "Studio"}], [@lamp])
      files = files_after([inventory(@loft, [@lamp]), inventory([], []), studio])
      assert files["home/loft/loft.room"] == "area: Studio\n"
    end
  end

  describe "the room of a thing that no file names, eg of a puck" do
    @puck thing("assist_satellite.puck", "Puck", "attic")

    test "success: it is that of its area, also when a person gave the folder another name" do
      files = %{"Home/Top/top.room" => "area: Attic\n"}
      assert room_of(@puck, files) == "home/top"
      assert room_of(@puck, %{}) == "home/attic"
    end

    test "failure: with no area there is none, and neither is there for one that nobody knows" do
      assert room_of(%{@puck | area: nil}, %{}) == nil
      assert room_of(%{@puck | entity: "assist_satellite.another_one"}, %{}) == nil
    end

    defp room_of(thing, files),
      do: Follow.room_of(files, inventory(@both, [thing]), %Memory{}, @puck.entity)
  end

  describe "a file of Orac" do
    test "success: it gets the new entity ID of its thing, and the file of a person does not" do
      renamed = inventory(@loft, [%{@lamp | entity: "light.lantern"}])
      new = "type: light\nentity: light.lantern\n"

      assert files_after([inventory(@loft, [@lamp]), renamed]) == %{
               "home/loft/lamp.device" => new
             }

      own = %{"home/loft/lamp.device" => @lamp_file <> "name: Lantern\n"}
      assert files_after(own, [inventory(@loft, [@lamp]), renamed, renamed]) == own
    end

    # A person can give a new lamp the entity ID of the broken one, so that nothing else has to change.
    test "success: an entity ID that another thing has now means that thing" do
      new = %{@lamp | id: "new", name: "New Lamp"}
      old = %{@lamp | entity: "light.old_lamp", name: "Old Lamp"}

      assert files_after([inventory(@loft, [@lamp]), inventory(@loft, [new, old])]) == %{
               "home/loft/lamp.device" => @lamp_file,
               "home/loft/old-lamp.device" => "type: light\nentity: light.old_lamp\n"
             }
    end

    test "success: it goes when its thing is hidden in Home Assistant, and the file of a person stays" do
      hidden = inventory(@loft, [%{@lamp | used?: false}])

      assert files_after([inventory(@loft, [@lamp]), hidden]) == %{
               "home/loft/loft.room" => "area: Loft\n"
             }

      own = %{"home/loft/lamp.device" => @lamp_file <> "name: Lantern\n"}
      assert files_after(own, [inventory(@loft, [@lamp]), hidden]) == own
    end

    test "success: it goes when a person names its thing in another file of the room, but not in some other room" do
      bulbs = for id <- 1..2, do: thing("light.bulb_#{id}", "Bulb #{id}", "loft")
      inventory = inventory(@loft, [@lamp | bulbs])
      chandelier = "type: light\nentity: light.bulb_1, light.bulb_2\n"
      in_loft = &Map.put(&1, "home/loft/chandelier.device", chandelier)

      assert Map.keys(files_after([inventory, in_loft, inventory])) ==
               ["home/loft/chandelier.device", "home/loft/lamp.device"]

      # Orac cannot use the first one, so the lamps need their own files. The second one is in another room.
      wrong = &Map.put(&1, "home/loft/chandelier.device", "tipe: light\n" <> chandelier)
      copy = &Map.put(&1, "home/copy/chandelier.device", chandelier)

      for change <- [wrong, copy] do
        files = files_after([inventory, change, inventory])
        assert files["home/loft/bulb-1.device"] == "type: light\nentity: light.bulb_1\n"
      end
    end

    test "success: one that a person has deleted comes back, and it is of Orac again" do
      gone = &Map.delete(&1, "home/loft/lamp.device")

      {files, memory} =
        after_all(%{}, [inventory(@loft, [@lamp]), gone, inventory(@loft, [@lamp])])

      assert files == %{"home/loft/lamp.device" => @lamp_file}
      assert Memory.own?(memory, "home/loft/lamp.device", @lamp_file)
      refute Memory.own?(memory, "home/loft/lamp.device", @lamp_file <> "name: Lantern\n")
    end
  end

  test "success: the other files still say where a thing is while nobody can read one of them" do
    files = %{"home/loft/a.device" => {:error, :eacces}, "home/attic/lamp.device" => @lamp_file}
    inventory = inventory(@both, [@lamp])
    assert [%{path: "home/attic/lamp.device"}] = Follow.differences(files, inventory, %Memory{})
    assert Follow.room_of(files, inventory, %Memory{}, "light.loft_lamp") == "home/loft"
  end

  test "failure: while nobody can read a file, Orac writes none, because it can name the thing" do
    for text <- [{:error, :eacces}, "type: light\nname: K\xFCche"],
        do: assert(Follow.steps(%{"home/loft/a.device" => text}, inventory(@loft, [@lamp])) == [])
  end

  test "invariant: Orac reads each file that it writes, and has nothing to say about it" do
    kinds =
      [{"light", nil}, {"switch", "outlet"}] ++
        for(class <- [nil | ~w(tv speaker receiver projector)], do: {"media_player", class})

    integrations = [nil | ~w(roku apple_tv samsungtv harmony sonos cast)]

    things =
      for {{kind, class}, a} <- Enum.with_index(kinds),
          {integration, b} <- Enum.with_index(integrations) do
        thing("#{kind}.thing_#{a}_#{b}", "Loft Thing #{a} #{b}", "loft",
          class: class,
          integration: integration
        )
      end

    inventory = inventory(@loft, things)
    assert {[%{rooms: [%{devices: devices}]}], []} = %{} |> follow(inventory) |> read(inventory)
    there = for %{entities: entities} <- devices, entity <- entities, do: entity
    assert Enum.sort(there) == Enum.sort(for thing <- things, do: thing.entity)
  end
end
