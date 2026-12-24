defmodule Orac.Files.FollowTest do
  use ExUnit.Case, async: true

  import Orac.TestInventory

  alias Orac.Files
  alias Orac.Files.{Folder, Follow}

  @loft [{"loft", "Loft"}]
  @lamp thing("light.loft_lamp", "Loft Lamp", "loft")

  # The files after Orac has written what is missing.
  defp follow(files, inventory) do
    for {:create, path, text} <- Follow.steps(files, inventory), into: files, do: {path, text}
  end

  defp new(files, inventory), do: files |> follow(inventory) |> Map.drop(Map.keys(files))

  # What a person sees with these files, and what is wrong in them.
  defp read(files, inventory) do
    names =
      for %{name: name} = thing <- inventory.things, name, into: %{}, do: {thing.entity, name}

    Files.read(files, names, inventory.areas)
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

  # Each room with the entities of its things. A person can have another order of them.
  defp entities(house) do
    Enum.sort(
      for room <- house.rooms do
        things = for %{entities: [_ | _]} = one <- room.devices, do: {one.id, one.entities}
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

    test "success: a note about a thing is no file for it" do
      files = %{
        "home/loft/plug.device" => "# Not light.loft_lamp\nentity: switch.loft # light.loft_lamp"
      }

      assert Map.keys(new(files, inventory(@loft, [@lamp]))) == ["home/loft/lamp.device"]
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
        thing("#{kind}.thing_#{a}_#{b}", "Loft Thing", "loft",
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
