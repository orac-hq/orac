defmodule Orac.Files.WaitingTest do
  use ExUnit.Case, async: true

  import Orac.TestInventory

  alias Orac.Files
  alias Orac.Files.{Follow, Memory, Waiting}

  @areas [{"loft", "Loft"}, {"attic", "Attic"}]

  # What waits with these files and these things of Home Assistant. `more` has the names of what is in none of its lists.
  defp waiting(files, things, more \\ %{}) do
    inventory = inventory(@areas, things)
    names = for %{name: name} = thing <- things, into: more, do: {thing.entity, name}
    outlets = for %{class: "outlet", entity: entity} <- things, do: entity
    areas = Follow.rooms(files, inventory, %Memory{})
    {houses, _mistakes} = Files.read(files, names, areas, outlets)
    Waiting.all(houses, Follow.new_things(files, inventory, %Memory{}), names)
  end

  # The room and the name of each one.
  defp places(files, things), do: for(one <- waiting(files, things), do: {one.room, one.name})

  test "success: each thing in no area is there by its name, with what it is" do
    things = [
      thing("light.lamp", "Reading Lamp", nil),
      thing("media_player.tv", "TV", nil, class: "tv", integration: "roku"),
      thing("media_player.box", "Apple TV", nil, integration: "apple_tv"),
      thing("media_player.radio", "Radio", nil, class: "speaker"),
      thing("switch.plug", "Plug 4", nil, class: "outlet"),
      thing("switch.gate", "gate", nil)
    ]

    all = waiting(%{}, things)

    assert for(one <- all, do: {one.entity, one.name, one.kind, one.what?}) == [
             {"media_player.box", "Apple TV", :player, false},
             {"switch.gate", "gate", :switch, true},
             {"switch.plug", "Plug 4", :plug, true},
             {"media_player.radio", "Radio", :speaker, false},
             {"light.lamp", "Reading Lamp", :light, false},
             {"media_player.tv", "TV", :tv, false}
           ]

    assert Enum.uniq(for one <- all, do: {one.id, one.room}) == [{nil, nil}]
  end

  test "success: a number in a name goes by its size" do
    things = for number <- [10, 9], do: thing("light.#{number}", "Lamp #{number}", nil)
    assert places(%{}, things) == [{nil, "Lamp 9"}, {nil, "Lamp 10"}]
  end

  test "success: in a room, a plug or a switch waits until its file says what it is" do
    files = %{
      "home/loft/fan.device" => "entity: switch.fan\n",
      "home/loft/kettle.device" => "type: switch\nentity: switch.kettle\n",
      "home/loft/lamp.device" => "type: light\nentity: light.lamp\n"
    }

    things = [
      thing("switch.fan", "Loft Fan", "loft", class: "outlet"),
      thing("switch.kettle", "Kettle", "loft"),
      thing("light.lamp", "Lamp", "loft")
    ]

    assert waiting(files, things) == [
             %Waiting{
               id: "home/loft/fan",
               entity: "switch.fan",
               name: "Fan",
               full_name: "Loft Fan",
               kind: :plug,
               room: "home/loft",
               what?: true
             }
           ]
  end

  # Claude hears how many things wait. So that number must not say that a home has cameras.
  test "invariant: a camera does not wait, with a room or without one, and with a file or without one" do
    lamp = thing("light.lamp", "Lamp", nil)
    file = %{"home/loft/window.device" => "type: camera\nentity: camera.window\n"}

    cameras = [
      thing("camera.window", "Window", "loft"),
      thing("camera.door", "Loft Door", "loft"),
      thing("camera.gate", "Gate", nil)
    ]

    assert [%{entity: "light.lamp"}] = waiting(file, [lamp | cameras])
  end

  # A page can ask about a thing where nobody sees its room.
  test "success: it also has all of its name, with a file and without one" do
    files = %{
      "home/loft/fan.device" => "entity: switch.fan\n",
      "home/loft/pump.device" => "name: My Pump\nentity: switch.pump\n",
      "home/loft/strip.device" => "entity: switch.one, switch.two\n"
    }

    things = [
      thing("switch.bell", "Bell", nil),
      thing("switch.attic_saw", "Attic saw", "attic"),
      thing("switch.attic", "Attic", "attic"),
      thing("switch.lights", "Lights", "attic"),
      thing("switch.fan", "Loft Fan", "loft"),
      thing("switch.pump", "Loft Pump", "loft"),
      thing("switch.one", "Loft Strip One", "loft"),
      thing("switch.two", "Loft Strip Two", "loft")
    ]

    assert for(one <- waiting(files, things), do: {one.name, one.full_name}) == [
             {"Bell", "Bell"},
             {"Fan", "Loft Fan"},
             {"My Pump", "My Pump"},
             {"Strip", "Strip"},
             {"Attic", "Attic"},
             {"Attic Lights", "Attic Lights"},
             {"Saw", "Attic saw"}
           ]
  end

  # Orac writes no file while a person is busy in the folder, or when nobody can write there.
  test "success: it waits also before it has a file, and a thing that Orac knows does not" do
    things = [thing("switch.loft_fan", "Loft Fan", "loft"), thing("light.loft", "Lamp", "loft")]

    assert [%{id: nil, entity: "switch.loft_fan", name: "Fan", kind: :switch, what?: true}] =
             waiting(%{}, things)

    assert places(%{}, things) == [{"home/loft", "Fan"}]
  end

  test "success: those in no room come first, then each room in its order, and then the house" do
    files = %{
      "home/anywhere/pump.device" => "entity: switch.pump\n",
      "home/loft/fan.device" => "entity: switch.fan\n",
      "home/loft/bell.device" => "entity: switch.bell\n",
      "home/attic/saw.device" => "entity: switch.saw\n",
      "home/home.orac" => "Loft, Attic\n"
    }

    things =
      for {name, area} <- [
            Pump: nil,
            Fan: "loft",
            Bell: "loft",
            Saw: "attic",
            Zebra: nil,
            Yo: nil
          ],
          do: thing("switch." <> String.downcase("#{name}"), "#{name}", area)

    assert places(files, things) == [
             {nil, "Yo"},
             {nil, "Zebra"},
             {"home/loft", "Bell"},
             {"home/loft", "Fan"},
             {"home/attic", "Saw"},
             {"home", "Pump"}
           ]
  end

  test "failure: what nobody sees is no question, and neither is what Home Assistant does not have" do
    files = %{
      "home/loft/fan.device" => "entity: switch.fan\nshow: no\n",
      "home/loft/gone.device" => "entity: switch.gone\n",
      "home/loft/two.device" => "entity: switch.gone_too, switch.two\n",
      "home/attic/attic.room" => "show: no\n",
      "home/attic/saw.device" => "entity: switch.saw\n"
    }

    things =
      for {id, area} <- [fan: "loft", two: "loft", saw: "attic", new: "attic"],
          do: thing("switch.#{id}", "#{id}", area)

    assert [%{id: "home/loft/two", entity: "switch.two"}] = waiting(files, things)
  end

  # Such a switch comes from the YAML files of Home Assistant. A person writes its file, and its tile asks what it is.
  test "success: a switch that is in no list of Home Assistant waits too, because it is there" do
    files = %{"home/loft/pump.device" => "entity: switch.pump\n"}

    assert [%{id: "home/loft/pump", entity: "switch.pump", room: "home/loft", what?: true}] =
             waiting(files, [], %{"switch.pump" => "Pump"})
  end

  test "success: before the news of Home Assistant, the files alone say it" do
    files = %{
      "home/loft/fan.device" => "entity: switch.fan, switch.fan_2\n",
      "mill/loft/fan.device" => "entity: switch.mill\n"
    }

    {houses, []} = Files.read(files)

    # Orac runs the first house.
    assert [%{id: "home/loft/fan", entity: "switch.fan", name: "Fan", kind: :switch}] =
             Waiting.all(houses, [], nil)
  end
end
