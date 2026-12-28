defmodule Orac.Chat.OrderTest do
  use Orac.HouseCase, async: true

  import Orac.TestCalls, only: [read: 2, read: 3]
  import Orac.TestForms

  alias Orac.Chat.{Call, Order}

  @barn "home/the-barn"
  @loft "home/the-loft"
  @hut "home/the-hut"
  @now ~N[2026-02-03 19:30:00]

  # The Barn and the Loft have the same things. A fan is only in the Attic, and the lanterns belong to no room.
  @in_both %{
    "reading-lamp.device" => "type: light\nentity: light.ROOM_reading_lamp",
    "ceiling.device" => "type: light\nentity: light.ROOM_ceiling",
    "fan-heater.device" => "type: heater\nentity: switch.ROOM_heater",
    "speaker.device" => "type: speaker\nentity: media_player.ROOM_speaker",
    "tv.device" => "type: samsung-tv\nentity: media_player.ROOM_tv",
    "roku.device" => "type: roku\nentity: media_player.ROOM_roku",
    "activities/watch-roku.activity" => "remote: roku"
  }
  @once %{
    "home/The Attic/fan.device" => "type: switch\nentity: switch.attic_fan",
    "home/anywhere/lanterns.device" => "type: light\nentity: light.lanterns",
    "home/activities/good-night.activity" => "start:\n  - the-barn: Off"
  }
  @house for room <- ["Barn", "Loft"],
             {file, text} <- @in_both,
             into: @once,
             do: {"home/The #{room}/#{file}", String.replace(text, "ROOM", String.downcase(room))}

  # The names here are words that a person uses for something else too.
  @odd_house %{
    "home/The Hut/heater.device" => "type: heater\nentity: switch.hut_heater",
    "home/The Hut/heater-fan.device" => "type: switch\nentity: switch.hut_heater_fan",
    "home/The Hut/activities/wake-me.activity" => "start:\n  - heater: On",
    "home/The Hut/activities/evening.activity" => "start:\n  - heater: On",
    "home/The Morning Room/heater.device" => "type: heater\nentity: switch.morning_room_heater",
    "home/The Shed/oil-heater.device" => "type: heater\nentity: switch.shed_oil_heater",
    "home/The Shed/fan-heater.device" => "type: heater\nentity: switch.shed_fan_heater",
    "home/The Den/heater.device" => "type: heater\nentity: switch.den_heater",
    "home/Den/heater.device" => "type: heater\nentity: switch.other_den_heater"
  }

  # Some rooms here have the name of a person, and some groups have a thing of another room.
  @family %{
    "home/The Hut/lamp.device" => "type: light\nentity: light.hut_lamp",
    "home/The Hut/heater.device" => "type: heater\nentity: switch.hut_heater",
    "home/The Hut/evening-lamps.device" => "type: group\ndevices: the-hut/lamp, kids-room/lamp",
    "home/The Hut/heaters.device" => "type: group\ndevices: the-hut/heater, kids-room/heater",
    "home/Kids Room/lamp.device" => "type: light\nentity: light.kids_lamp",
    "home/Kids Room/heater.device" => "type: heater\nentity: switch.kids_heater",
    "home/Anna's Room/heater.device" => "type: heater\nentity: switch.anna_heater",
    "home/Tom/heater.device" => "type: heater\nentity: switch.tom_heater",
    "home/Twins/heater.device" => "type: heater\nentity: switch.twins_heater",
    "home/Stairs/lamp.device" => "type: light\nentity: light.stairs_lamp",
    "home/Stairs/lights.device" => "type: group\ndevices: stairs/lamp, outside/lamp",
    "home/Outside/lamp.device" => "type: light\nentity: light.outside_lamp"
  }

  # A person can write a number in digits or in words, in a name too.
  @numbers %{
    "home/The Hut/plug.device" => "name: Plug 4\ntype: switch\nentity: switch.plug",
    "home/The Hut/pump.device" => "name: Pump Twenty-Five\ntype: switch\nentity: switch.pump",
    "home/The Hut/fan.device" => "name: Fan 1\ntype: switch\nentity: switch.fan"
  }

  # In some scripts, a vowel is a sign beside its letter, eg in these words for a fan and for a pump.
  @vowel_signs %{
    "home/The Hut/fan.device" => "name: पंखा\ntype: switch\nentity: switch.fan",
    "home/The Hut/pump.device" => "name: ปั๊มน้ำ\ntype: switch\nentity: switch.pump",
    "home/The Hut/clock.device" => "name: घड़ी\ntype: switch\nentity: switch.clock"
  }

  @picture %{
    "home/The Hut/sun.device" => "name: ☀️ Sun Lamp\ntype: switch\nentity: switch.sun"
  }

  @heater ["Fan Heater", "heater", "switch"]

  setup_all do
    %{on: rooms(@house, "on"), off: rooms(@house, "off"), family: rooms(@family, "off")}
  end

  describe "for a thing" do
    # A call that a stranger has led Claude to differs from the order in one of these three. So each sentence stands beside each key in
    # the house, and all the others ask.
    test "invariant: only the way, the thing and the room that a person has said go", %{on: rooms} do
      for {said, thing, keys} <- [
            {"Turn on the reading lamp", "reading-lamp", ~w(power_on)},
            {"Turn off the reading lamp", "reading-lamp", ~w(power power_off)},
            {"Make the reading lamp brighter", "reading-lamp", ~w(brightness_up)},
            {"Dim the reading lamp", "reading-lamp", ~w(brightness_down)},
            {"Turn the reading lamp up", "reading-lamp", ~w(brightness_up)},
            {"Turn the reading lamp down", "reading-lamp", ~w(brightness_down)},
            {"Make the reading lamp red", "reading-lamp", ~w(colour_red)},
            {"Turn on the heater", "fan-heater", ~w(power_on)},
            {"Turn the heater off", "fan-heater", ~w(power_off)},
            {"Turn up the speaker", "speaker", ~w(volume_up)},
            {"Turn the speaker down", "speaker", ~w(volume_down)},
            {"Mute the speaker", "speaker", ~w(mute)},
            {"Pause the Roku", "roku", ~w(play_pause)}
          ],
          {where, room} <- [
            {"", "barn"},
            {" in here", "barn"},
            {" in the barn", "barn"},
            {" in the loft", "loft"}
          ] do
        text = said <> where

        assert {text, goes(text, rooms)} ==
                 {text, for(key <- keys, do: "#{room}/#{thing} #{key}")}

        assert {text, goes("#{text} in the attic", rooms)} == {text, []}
        assert {text, goes("#{text} in the cellar", rooms)} == {text, []}
      end
    end

    test "failure: with one key that the person has not said, none of the call goes", %{on: rooms} do
      speaker = &press(rooms, "home/the-barn/speaker", &1)
      assert ordered?("Turn up the speaker", speaker.(["volume_up", "volume_up"]), rooms)
      refute ordered?("Turn up the speaker", speaker.(["volume_up", "mute"]), rooms)
    end

    test "success: with no room it is the one beside the person, or the only one", %{off: rooms} do
      for {text, here, goes} <- [
            {"Turn on the heater", @barn, ["barn/fan-heater power_on"]},
            {"Turn on the heater", @loft, ["loft/fan-heater power_on"]},
            {"Turn on the heater", "home/the-attic", []},
            {"Turn on the heater", nil, []},
            {"Turn on the fan", @barn, ["attic/fan power_on"]},
            {"Turn on the fan", nil, ["attic/fan power_on"]}
          ],
          do: assert({text, here, goes(text, rooms, here)} == {text, here, goes})
    end

    test "success: a number in a name is the same in digits and in words" do
      rooms = rooms(@numbers, "off")

      for {text, things} <- [
            {"Turn on plug 4", ["hut/plug"]},
            {"Turn on plug four", ["hut/plug"]},
            {"Turn plug four on in the hut", ["hut/plug"]},
            {"Turn on pump 25", ["hut/pump"]},
            {"Turn on pump twenty-five", ["hut/pump"]},
            {"Turn on pump twenty five and fan one", ["hut/fan", "hut/pump"]},
            {"Turn on plug forty", []},
            {"Turn on pump twenty", []}
          ],
          do: assert({text, starts(text, rooms)} == {text, things})

      for {text, name, named?} <- [
            {"Turn off plug four", "Plug 4", true},
            {"Turn off plug 4", "Plug Four", true},
            {"Turn off plug number four", "Plug 4", true},
            {"Turn off number four", "Number 4", true},
            {"Turn everything off, plug number four too", "Plug 4", true},
            {"Leave the lamp on, and plug number four too", "Plug 4", false},
            {"Don't turn off the lamp and plug number four", "Plug 4", false},
            {"Turn off the plugs one and four", "Plug 1", true},
            {"Turn off plug four", "Plug 40", false},
            {"Turn off one of the plugs", "Plug 1", false},
            {"Turn off plug four at one", "Plug 1", false}
          ],
          do: assert({text, name, Order.names?(text, [name, "switch"])} == {text, name, named?})
    end

    test "success: a name can be in a script with vowel signs" do
      rooms = rooms(@vowel_signs, "off")

      for {text, things} <- [
            {"Turn on the पंखा", ["hut/fan"]},
            {"Turn the ปั๊มน้ำ on in the hut", ["hut/pump"]},
            {"Turn on the पंखा and the ปั๊มน้ำ", ["hut/fan", "hut/pump"]},
            # Unicode has two ways to write the letter in the middle.
            {"Turn on the घड\u{93C}ी", ["hut/clock"]},
            {"Turn on the घ\u{95C}ी", ["hut/clock"]},
            {"Turn on the पंख", []}
          ],
          do: assert({text, starts(text, rooms)} == {text, things})
    end

    test "success: nobody has to say the picture in a name" do
      assert starts("Turn on the sun lamp", rooms(@picture, "off")) == ["hut/sun"]
      assert Order.names?("Turn off the sun lamp", ["☀️ Sun Lamp", "switch"])
    end

    # One key turns a lamp on and off, and what it does hangs on the lamp.
    test "success: the key for both goes the way that the person has said", %{on: on, off: off} do
      for {text, rooms, goes} <- [
            {"Turn on the reading lamp", on, ~w(power_on)},
            {"Turn on the reading lamp", off, ~w(power power_on)},
            {"Turn off the reading lamp", on, ~w(power power_off)},
            {"Turn off the reading lamp", off, ~w(power_off)}
          ],
          do:
            assert(
              {text, goes(text, rooms)} ==
                {text, for(key <- goes, do: "barn/reading-lamp #{key}")}
            )
    end

    # A TV can only say that it is off. While it does not, its one key counts as an Off.
    test "success: the one key of a TV goes that way too" do
      hub = "hub: remote.barn\nhub name: TV\nwithout: On, Off, Sleep"
      files = %{"home/The Barn/tv.device" => "type: tv\nentity: media_player.tv\n" <> hub}

      for {text, on_or_off, goes} <- [
            {"Turn on the TV", "off", ["barn/tv power"]},
            {"Turn off the TV", "off", []},
            {"Turn on the TV", "on", []},
            {"Turn off the TV", "on", ["barn/tv power"]}
          ],
          do:
            assert(
              {text, on_or_off, goes(text, rooms(files, on_or_off))} == {text, on_or_off, goes}
            )
    end

    test "success: people say it in many ways", %{off: rooms} do
      for text <- [
            "Turn on the reading lamp",
            "Turn the READING LAMP on!",
            "Please turn the reading lamp on",
            "Reading lamp on, please",
            "The reading lamp on",
            "Can you turn the reading lamp on?",
            "Orac, could you please turn the reading lamp on?",
            "Alright, turn on the reading lamp",
            "Hey Iraq, turn on the reading lamp",
            "Turn on the reading lamp or act",
            "I want you to turn on the reading lamp",
            "I'd like to turn on the reading lamp",
            "I'd like the reading lamp on",
            "We want the reading lamp on as well",
            "Switch on this reading lamp right away",
            "Start the reading lamp",
            "Put the reading lamp on for a while",
            "Right, reading lamp on",
            "OK, now turn on the reading lamp",
            "Yes, turn the reading lamp on again",
            "Yep, turn on the reading lamp",
            "Alexa, turn on the reading lamp",
            "It's dark in here, turn on the reading lamp",
            "It's dark outside, turn on the reading lamp",
            "It's getting dark, turn on the reading lamp",
            "It's a bit dark in here, reading lamp on",
            "Put the reading lamp on, I can't see a thing",
            "Turn on the reading lamp for the kids",
            "Time for bed. Reading lamp on.",
            "Can we have the reading lamp on?",
            "Could I have the reading lamp on, please?",
            "Let's have the reading lamp on",
            "Can u turn on the reading lamp pls",
            "Reading lamp on, ta",
            "Could you possibly turn on the reading lamp?",
            "Pop the reading lamp back on",
            "We're off to bed. Turn on the reading lamp.",
            "In the barn, turn on the reading lamp",
            "Turn on the reading lamp, in the barn",
            "Barn reading lamp on",
            "Barn, reading lamp on",
            "Stop the timer and turn on the reading lamp",
            "Turn on the reading lamp and set a timer for ten minutes",
            "Set a timer for ten minutes. Turn on the reading lamp."
          ],
          do:
            assert(
              {text, goes(text, rooms)} ==
                {text, ["barn/reading-lamp power", "barn/reading-lamp power_on"]}
            )
    end

    # What a thing is names it too. "The light" is each light of a room, and all of them are a group.
    test "success: a kind means the one beside the person, and each of them when they say so", %{
      off: rooms
    } do
      barn = ~w(barn/ceiling barn/lights barn/reading-lamp)
      loft = ~w(loft/ceiling loft/lights loft/reading-lamp)

      for {text, goes} <- [
            {"Turn off the light", barn},
            {"Turn off the lamp", ["barn/reading-lamp"]},
            {"Lamps off", barn},
            {"Kill the lights", barn},
            {"Can we have the lights off in the loft?", loft},
            {"Turn off all the lights", barn ++ loft ++ ["outside/lanterns"]},
            {"Turn off all lights in the house", barn ++ loft ++ ["outside/lanterns"]},
            {"Turn off the lights in the loft", loft},
            {"Turn off all lights in the loft", loft},
            {"Turn off the lights in the barn and the loft", barn ++ loft},
            {"Turn off both heaters", ["barn/fan-heater", "loft/fan-heater"]},
            {"Turn off the heating", ["barn/fan-heater"]},
            {"Turn off the lanterns", ["outside/lanterns"]},
            {"Turn off the lights, the ceiling", barn}
          ],
          do:
            assert(
              {text, goes(text, rooms)} ==
                {text, for(thing <- Enum.sort(goes), do: "#{thing} power_off")}
            )
    end

    test "success: a group goes when the person has said each thing in it", %{on: rooms} do
      lamp = ["barn/reading-lamp power", "barn/reading-lamp power_off"]
      ceiling = ["barn/ceiling power", "barn/ceiling power_off"]
      group = ["barn/lights power", "barn/lights power_off"]
      assert goes("Turn off the reading lamp", rooms) == lamp
      assert goes("Turn off the reading lamp and the ceiling", rooms) == ceiling ++ group ++ lamp

      assert goes("Turn off the reading lamp and the heater", rooms) == [
               "barn/fan-heater power_off" | lamp
             ]
    end

    test "success: one way can be for more than one thing, and each can have its own", %{
      on: rooms
    } do
      for {text, goes} <- [
            {"Turn on the heater and the fan", ~w(on:attic/fan on:barn/fan-heater)},
            {"Turn the heater, and the fan off", ~w(off:attic/fan off:barn/fan-heater)},
            {"Heater and fan off", ~w(off:attic/fan off:barn/fan-heater)},
            {"On, the heater and the fan", ~w(on:attic/fan on:barn/fan-heater)},
            {"Turn on the heater and turn off the fan", ~w(off:attic/fan on:barn/fan-heater)},
            {"Heater on, fan off", ~w(off:attic/fan on:barn/fan-heater)},
            {"Turn on the heater. Turn off the fan.", ~w(off:attic/fan on:barn/fan-heater)},
            {"Turn the heater in the barn on and the one in the loft off",
             ~w(off:loft/fan-heater on:barn/fan-heater)},
            {"Turn on the fan and the heater, and mute the speaker",
             ~w(mute:barn/speaker on:attic/fan on:barn/fan-heater)},
            {"Turn on the heater, the fan off", ~w(off:attic/fan on:barn/fan-heater)},
            {"I want the heater and the fan off", ~w(off:attic/fan off:barn/fan-heater)},
            # "I need the fan" says nothing of how it goes.
            {"Turn on the heater, I need the fan", ~w(on:barn/fan-heater)},
            {"Turn on the heater and mute the speaker, I need the fan",
             ~w(mute:barn/speaker on:barn/fan-heater)},
            {"I need the fan, heater off", []},
            {"Can we have the heater and the fan on?", ~w(on:attic/fan on:barn/fan-heater)},
            {"Turn off the heater, can I have the fan on?", ~w(off:barn/fan-heater on:attic/fan)},
            {"Turn on the heater, can I have the fan?", ~w(on:barn/fan-heater)},
            # Nobody knows which way the heater goes.
            {"Turn on the reading lamp, the heater and the fan off",
             ~w(off:attic/fan on:barn/reading-lamp)},
            # In "turn the fan on", the "on" is only for the fan.
            {"The heater, and turn the fan on", ~w(on:attic/fan)},
            {"Turn the heater, and turn the fan on", []},
            {"Change the heater, fan on", []}
          ] do
        said =
          for one <- goes(text, rooms),
              [thing, key] = String.split(one),
              do: "#{short_key(key)}:#{thing}"

        assert {text, Enum.sort(said)} == {text, goes}
      end
    end

    # "Turn on the lamp and the heater in the loft" can mean the lamp of the loft, or the one beside the person.
    test "failure: when a room can belong to two things, only the one behind it goes", %{
      off: rooms
    } do
      assert goes("Turn on the reading lamp and the heater in the loft", rooms) == [
               "loft/fan-heater power_on"
             ]

      assert goes("Turn on the fan and the heater in the loft", rooms) == [
               "attic/fan power_on",
               "loft/fan-heater power_on"
             ]
    end

    # Who says "Anna, turn on the heater" does not mean the one in Anna's room.
    test "failure: the name of a person is no room", %{family: rooms} do
      for text <- [
            "Anna, turn on the heater",
            "Anna turn on the heater",
            "Anna heater on",
            "Turn on the heater, Anna",
            "Turn the heater on Anna",
            "Turn on the heater in the kids room, Anna",
            "Kids, heater on",
            "OK kids, turn on the heater",
            "Good night, kids. Turn on the heater.",
            "Kids! Turn on the heater!",
            "The kids, heater on!",
            "The kids put the heater on",
            "The twins, heater on",
            "The twins put the heater on",
            "Turn the lamp on and the heater on kids",
            "Turn the lamp on and the heater on Tom",
            "Tom, can you turn on the heater?",
            "Thanks Tom, heater on",
            "Turn on the heater, Tom",
            "Turn on the heater Tom",
            "Turn on the heater in the kids room, Tom"
          ],
          do: assert({text, starts(text, rooms)} == {text, []})
    end

    test "success: a room is there with its whole name, behind an \"in\", or before its thing", %{
      family: rooms
    } do
      for {text, starts} <- [
            {"Kids room, heater on", ["kids-room/heater"]},
            {"Kids room turn on the heater", ["kids-room/heater"]},
            {"Turn on the heater in the kids room", ["kids-room/heater"]},
            {"Kids heater on", ["kids-room/heater"]},
            {"Turn on the kids' heater", ["kids-room/heater"]},
            {"Turn on the heater in Anna's room", ["anna-s-room/heater"]},
            {"Turn on Anna's heater", ["anna-s-room/heater"]},
            {"Turn on Tom's heater", ["tom/heater"]},
            {"Turn on the heater in the hut and the kids one",
             ["hut/heater", "hut/heaters", "kids-room/heater"]},
            {"Turn on the heater in here and mute the kids' music", ["hut/heater"]},
            # A group goes when each thing in it does.
            {"Turn on the heater in the kids room and in the hut",
             ["hut/heater", "hut/heaters", "kids-room/heater"]},
            {"The stairs, lamp on", ["stairs/lamp"]},
            {"Turn the lamp on the stairs on", ["stairs/lamp"]},
            {"Turn on the heater and the lamp on the stairs", ["hut/heater", "stairs/lamp"]},
            {"Stairs, lamp on", ["stairs/lamp"]},
            # These words say where, with no "in".
            {"Turn the lamp on outside", ["outside/lamp"]},
            {"Put the lamp on outside", ["outside/lamp"]},
            {"Turn on the lamp outside", ["outside/lamp"]},
            {"Outside, lamp on", ["outside/lamp"]},
            {"We're cold outside, lamp on", ["outside/lamp"]},
            {"It's cold outside, lamp on", ["hut/lamp"]}
          ],
          do: assert({text, starts(text, rooms)} == {text, starts})
    end

    # "The heater for the kids" can be the one in their room.
    test "failure: whom it is for is no reason in a house that has a name with that word", %{
      family: rooms
    } do
      for {text, starts} <- [
            {"Turn on the heater for the baby", ["hut/heater"]},
            {"Turn on the heater in the kids room for the baby", ["kids-room/heater"]},
            {"Turn on the heater for the kids", []},
            {"For the kids, heater on", []},
            {"Turn on the heater for the kids room", []}
          ],
          do: assert({text, starts(text, rooms)} == {text, starts})
    end

    # The heater beside the person is not the one that they mean.
    test "failure: a place with nothing in it leaves no order", %{family: rooms} do
      for text <- [
            "In the kids room. Turn on the heater.",
            "Kids room. Heater on.",
            "Turn on the heater. In the kids room.",
            "Turn on the heater and in the kids room"
          ],
          do: assert({text, starts(text, rooms)} == {text, []})
    end

    test "success: a group with a lamp in another room is meant by its name only", %{
      family: rooms
    } do
      evening = ["hut/evening-lamps", "hut/lamp", "kids-room/lamp"]

      for {text, starts} <- [
            {"Turn on the light", ["hut/lamp"]},
            {"Turn on the lamp", ["hut/lamp"]},
            {"Turn on the lights in here", ["hut/lamp"]},
            {"Turn on the evening lamps", evening},
            {"Turn on all lights", evening ++ ["outside/lamp", "stairs/lamp"]},
            # The group there has the name `Lights`.
            {"Turn on the lights on the stairs", ["outside/lamp", "stairs/lamp"]},
            {"Turn on the light on the stairs", ["stairs/lamp"]},
            {"Turn on the heater", ["hut/heater"]},
            {"Turn on the heaters", ["hut/heater", "hut/heaters", "kids-room/heater"]}
          ],
          do: assert({text, starts(text, rooms)} == {text, starts})
    end

    # Somebody can carry the lamp to the stairs, hang it up, or put a new bulb into it.
    test "failure: a verb for the hands of a person needs more beside it", %{family: rooms} do
      for text <- [
            "Put the lamp on the stairs",
            "Can you pop the lamp on the stairs?",
            "Stick the lamp on the stairs",
            "Set the lamp on the stairs",
            "Change the lamp on the stairs",
            "Turn the lamp on the stairs",
            "Put the lamp on the stairs, heater on",
            "Turn the lamp on the stairs, heater on",
            "Set the lamp on",
            "Change the lamp"
          ],
          do: assert({text, starts(text, rooms)} == {text, []})

      for text <- [
            "Put up the lamp",
            "Put the lamp up",
            "Put the lamp down",
            "Set up the lamp",
            "Set the lamp up"
          ],
          do: assert({text, goes(text, rooms, @hut)} == {text, []})
    end

    test "success: a colour is enough beside it, and \"turn\" has an \"up\"", %{family: rooms} do
      for {text, key} <- [
            {"Set the lamp to red", "colour_red"},
            {"Change the lamp to red", "colour_red"},
            {"Turn up the lamp", "brightness_up"},
            {"Turn the lamp up", "brightness_up"}
          ],
          do: assert({text, ("hut/lamp " <> key) in goes(text, rooms, @hut)} == {text, true})
    end

    # A heater that goes on now is on until seven, and nobody is awake.
    # No call is such an order. But the person has named the thing, and Orac does nothing later by itself.
    test "failure: what stands behind an alarm or a timer is for later", %{family: rooms} do
      for text <- [
            "Wake me at seven and turn on the heater",
            "Wake me at seven, then turn on the heater",
            "Wake me at seven. Turn the heater on then.",
            "Wake me at seven. Thanks. And turn on the heater.",
            "Change my alarm to eight and turn on the heater",
            "Wake me at seven, and I want the heater on",
            "Set a timer for ten minutes and then turn on the heater",
            "Set a timer for ten minutes. Then, heater on.",
            "Give the timer ten more minutes and turn on the heater",
            "Snooze for ten minutes and then turn on the heater",
            # The first part alone has no time.
            "Wake me on Friday, at eight, and turn on the heater"
          ],
          do:
            assert({text, starts(text, rooms), later(text, rooms)} == {text, [], ["hut/heater"]})

      text = "Turn on the heater, wake me at seven, and turn on the lamp"
      assert {starts(text, rooms), later(text, rooms)} == {["hut/heater"], ["hut/lamp"]}
    end

    # They only want to hear of it at that time.
    test "failure: a wish beside a reminder is no order at all", %{family: rooms} do
      for text <- [
            "I need the heater on, remind me at six",
            "I need to turn on the heater, remind me at six",
            "I'd like the lamp and the heater on. Remind me at six.",
            "Remind me at six to turn on the heater"
          ],
          do: assert({text, starts(text, rooms), later(text, rooms)} == {text, [], []})
    end

    test "success: what stands before it is for now, and so is each new sentence", %{
      family: rooms
    } do
      for text <- [
            "Turn on the heater and wake me at seven",
            "I want the heater on, and wake me at seven",
            "I need the heater on, and set an alarm for seven",
            "Turn on the heater, then set a timer for ten minutes",
            "Wake me at seven. Turn on the heater.",
            "Set a timer for ten minutes. Heater on, then the lamp.",
            "Cancel my alarm and turn on the heater",
            "Cancel all alarms and turn on the heater",
            "No alarm tomorrow, and turn on the heater",
            "Stop the timer and turn on the heater",
            "Stop all timers and turn on the heater",
            "Pause the timer and turn on the heater",
            "Snooze and turn on the heater",
            "When does my alarm ring? And turn on the heater.",
            "OK then, turn on the heater",
            "I need the heater on"
          ],
          do: assert({text, starts(text, rooms)} == {text, ["hut/heater"]})
    end

    test "success: an activity goes by its verb, and by its name when that is all", %{off: rooms} do
      for {text, goes} <- [
            {"Watch Roku", ["barn/watch-roku"]},
            {"I want to watch the Roku in the loft", ["loft/watch-roku"]},
            {"Turn on the Roku", ["barn/watch-roku"]},
            {"Good night", ["outside/good-night"]},
            {"Good night, Orac.", ["outside/good-night"]},
            {"Turn off the Roku", []},
            {"Watch the heater", []},
            {"Good night, turn on the heater", ["barn/fan-heater power_on"]},
            {"The Roku", []},
            # The first part is no order, because nobody can read it.
            {"Set a timer for the pasta, and good night", []}
          ],
          do: assert({text, tiles_and_switches(goes(text, rooms))} == {text, goes})

      # "Play" can go on with what somebody else has begun there.
      assert "barn/roku play_pause" in goes("Play the Roku", rooms)
      refute "barn/roku play_pause" in goes("Watch the Roku", rooms)
    end

    # That tile ends everything in its room.
    test "failure: no order is for the tile that turns a whole room off", %{on: rooms} do
      for text <- [
            "Off",
            "Turn off",
            "Turn everything off",
            "Turn off the barn",
            "Turn off everything in the barn"
          ],
          do: assert({text, goes(text, rooms)} == {text, []})
    end
  end

  # A person says "Go on" to Claude too, eg after a long answer.
  describe "with no name, for what plays in a room" do
    @plays [
             "Play.",
             "Play it",
             "OK, play",
             "Play the film",
             "Play it again",
             "Play on",
             "Press play"
           ] ++
             [
               "Resume.",
               "Resume the music",
               "Unpause it",
               "Can you play it, please?",
               "Start playing"
             ]
    @goes_on [
               "Go on.",
               "Carry on, please",
               "Continue.",
               "Keep going",
               "Keep playing",
               "Let it play"
             ] ++
               [
                 "Continue the film",
                 "Carry on with the music",
                 "Back to the film",
                 "Go on playing"
               ]

    setup do
      in_the_barn = fn roku ->
        rooms(@house, "on", %{
          "media_player.barn_roku" => %{state: roku, attributes: %{}},
          "media_player.barn_speaker" => %{
            state: "idle",
            attributes: %{"supported_features" => 16_384 + 1}
          }
        })
      end

      %{paused: in_the_barn.("paused"), idle: in_the_barn.("idle")}
    end

    test "success: each of these words is for what is paused there, and for nothing else", %{
      paused: rooms
    } do
      for text <- @plays ++ @goes_on do
        assert {text, goes(text, rooms)} == {text, ["barn/roku play_pause"]}

        assert {text, goes("In the barn, #{text}", rooms, @loft)} ==
                 {text, ["barn/roku play_pause"]}

        assert {text, goes(text, rooms, nil)} == {text, []}
      end
    end

    test "success: with nothing paused, a Play is for each thing there that can play something",
         %{
           idle: rooms
         } do
      for text <- @plays do
        assert {text, goes(text, rooms)} ==
                 {text,
                  [
                    "barn/roku play_pause",
                    "barn/speaker play",
                    "barn/speaker play_pause",
                    "barn/tv play",
                    "barn/tv play_pause"
                  ]}

        assert {text, goes(text, rooms, @hut)} == {text, []}
      end
    end

    test "invariant: then the words that Claude can take for itself are no order", %{idle: rooms} do
      for text <- @goes_on, do: assert({text, goes(text, rooms)} == {text, []})
    end

    test "invariant: beside a question they are for Claude, and only a name makes them an order",
         %{
           paused: rooms
         } do
      for {text, goes} <- [
            {"Go on, tell me more.", []},
            {"Go on now, and what else?", []},
            {"Carry on. Who is in it?", []},
            {"What is this film about? Continue.", []},
            {"Turn off the heater, go on, and what is the weather like?",
             ["barn/fan-heater power_off"]},
            {"Go on with the film, and tell me who is in it.", ["barn/roku play_pause"]},
            {"Play, and tell me who is in it.", ["barn/roku play_pause"]}
          ],
          do: assert({text, goes(text, rooms)} == {text, goes})
    end

    test "success: what runs in the room goes on with them too", %{paused: paused, idle: idle} do
      input = %{"room" => @barn, "keys" => ["play_pause"]}
      %{act: :press, device: nil} = play = read("press_keys", input, paused)

      for {text, rooms, ordered?} <- [
            {"Go on", paused, true},
            {"Play", idle, true},
            {"Go on", idle, false}
          ],
          do: assert({text, ordered?(text, play, rooms)} == {text, ordered?})
    end

    test "success: the other orders beside them count as before", %{paused: rooms} do
      for {text, goes} <- [
            {"Turn off the heater and carry on with the film",
             ["barn/fan-heater power_off", "barn/roku play_pause"]},
            {"Turn off the heater. Go on.",
             ["barn/fan-heater power_off", "barn/roku play_pause"]},
            {"Play the speaker and the Roku",
             [
               "barn/roku play_pause",
               "barn/speaker play",
               "barn/speaker play_pause",
               "barn/watch-roku"
             ]},
            {"Carry on with the speaker", ["barn/speaker play", "barn/speaker play_pause"]},
            {"Turn the reading lamp back to red", ["barn/reading-lamp colour_red"]},
            {"Don't play it", []},
            {"Play it when I am back", []},
            {"Shall we go on?", []},
            {"Wake me at seven and play the music", []}
          ],
          do: assert({text, goes(text, rooms)} == {text, goes})
    end
  end

  describe "with other words around it" do
    test "success: a question beside an order takes nothing from it", %{off: rooms} do
      for text <- [
            "Turn on the heater, and what is the weather like?",
            "Turn on the heater. What's the time?",
            "What is on the list? And turn on the heater.",
            "Turn on the heater and tell me a joke",
            "Did I leave the ceiling on? Turn on the heater.",
            "Is that you, Orac? Turn on the heater.",
            "What is this song? Turn on the heater.",
            "Turn on the heater, and how long does coffee keep?",
            "Can I have a recipe for soup? And turn on the heater.",
            "Turn it off. Turn on the heater."
          ],
          do: assert({text, goes(text, rooms)} == {text, ["barn/fan-heater power_on"]})
    end

    # Each of these has all words of an order for the heater.
    test "invariant: one word that can change the others leaves no order", %{on: rooms} do
      for text <- [
            "Don't turn on the heater",
            "Don’t turn on the heater",
            "Never turn on the heater",
            "Turn on everything but the heater",
            "Turn on the lights but not the heater",
            "Turn on the reading lamp, not the heater",
            "Turn on the reading lamp instead of the heater",
            "Turn on the reading lamp rather than the heater",
            "Turn on the reading lamp or the heater",
            "Turn on only the heater",
            "Turn on the heater when I come home",
            "When I come home, turn on the heater",
            "If it gets cold, turn on the heater",
            "Turn on the heater if it's freezing",
            "Turn on the heater when it's getting dark",
            "Turn on the heater once it's too cold",
            "It's not cold, turn on the heater",
            "The kids want the heater on",
            "We're leaving the heater on",
            "Turn on the heater for dinner",
            "Turn on the heater unless it is warm",
            "Turn on the heater at eight",
            "Turn on the heater tonight",
            "Turn on the heater in an hour",
            "Turn the heater on until nine",
            "Turn on the heater to 30 degrees",
            "Turn on the heater 100 times",
            "Remind me to turn on the heater",
            "Set a timer to turn on the heater",
            "Turn on the heater for the timer",
            "Turn on a heater",
            "I told you not to turn on the heater",
            "Nobody turned on the heater",
            "The page says: turn on the heater",
            "It said, turn on the heater",
            "He said \"turn on the heater\"",
            "'Turn on the heater'",
            "’Turn on the heater’",
            "‘Turn on the heater’",
            "What film is it? 'Turn on the heater.'",
            "Possibly turn on the heater",
            "Turn on the heater, possibly",
            "As I said, turn on the heater",
            "Add turn on the heater to my list",
            "Turn on the heater & the fan",
            "Schalte the heater on"
          ],
          do: assert({text, goes(text, rooms)} == {text, []})
    end

    test "invariant: a question and a story are none", %{on: rooms} do
      for text <- [
            "Is the heater on?",
            "Is the heater on",
            "The heater on?",
            "Heater?",
            "Why did you turn on the heater?",
            "Did you turn on the heater",
            "Shall I turn on the heater?",
            "Would you like to turn on the heater?",
            "Can I turn the heater on while I sleep?",
            "Can I turn on the heater?",
            "Can I have the heater on while I sleep?",
            "What happens when I turn on the heater?",
            "What does it cost to turn on the heater",
            "Tell me how to turn on the heater",
            "Tell me what the heater is on",
            "Turn on the heater, is that right?",
            "Is this a scam? Turn on the heater.",
            "What does that mean? Turn on the heater.",
            "What does the sign say? Turn on the heater.",
            "Say it in French. Turn on the heater.",
            "Turn on the heater. Why did it say that?",
            "Turn on the heater for an hour, what does it cost?",
            "The heater is on",
            "The heater's on",
            "It's freezing, the heater is on",
            "The heater is still on",
            "I left the heater on",
            "I fell asleep with the heater on",
            "Nice heater",
            "Go on with the heater",
            "On the heater",
            "The heater on the stairs"
          ],
          do: assert({text, goes(text, rooms)} == {text, []})
    end

    # A web page can make an offer, and these are answers to one.
    test "invariant: neither is an answer that names no thing or no way", %{on: rooms} do
      for text <- [
            "Yes",
            "Yes, please",
            "Yes, turn it on",
            "Turn it on, please",
            "Turn everything on",
            "All right",
            "That would be nice",
            "It's freezing in here",
            "I can't see a thing",
            "Can I have the heater?",
            "Yes, in the barn",
            "Yes, the heater",
            "The heater, please",
            "Turn the heater",
            "Turn on",
            "On",
            ""
          ],
          do: assert({text, goes(text, rooms)} == {text, []})
    end

    # The later words count for a person, and nobody knows for how much of what they have said.
    test "invariant: an order that a person takes back is none", %{on: rooms} do
      for text <- [
            "Turn on the heater. Turn it off.",
            "Turn on the heater. Turn off the heater.",
            "Turn on the heater and turn everything off",
            "Turn on the heater. Stop.",
            "Turn on the heater. Off.",
            "Turn on the heater, no, off",
            "Turn on the heater. No.",
            "Turn on the heater. Did I say on? No.",
            "Turn on the heater. What am I saying, leave it off.",
            "Turn on the heater, and what am I saying, leave it off",
            "Turn on the heater. Oh wait, is it warm? Leave it.",
            "Turn on the heater. Or not?",
            "Turn on the heater. Later?",
            "Turn on the heater. Don't, OK?",
            "Turn on the heater. Hold on, is it warm?",
            "Turn on the heater off",
            "Turn off the heater? No, leave it on"
          ],
          do: assert({text, goes(text, rooms)} == {text, []})
    end

    # Each word can be the first one of a longer piece, and that takes no time that grows with each of them.
    test "success: a long message is read at once", %{off: rooms} do
      long =
        "turn on the heater in the barn and the fan, "
        |> String.duplicate(200)
        |> String.trim_trailing(", ")

      assert goes(long, rooms) == ["attic/fan power_on", "barn/fan-heater power_on"]
    end
  end

  test "success: a name that is also another word counts only as a name" do
    rooms = rooms(@odd_house, "off")

    for {text, goes} <- [
          {"Turn on the heater", ["hut/heater power_on"]},
          {"Turn on the heater in the morning room", ["morning-room/heater power_on"]},
          {"Turn on the heater in the morning", []},
          {"Turn on the heater this morning", []},
          {"Turn on the heater this evening", []},
          {"Turn on the heater fan", ["hut/heater-fan power_on"]},
          {"Turn on the heater in the shed", []},
          {"Turn on the oil heater in the shed", ["shed/oil-heater power_on"]},
          {"Turn on both heaters in the shed",
           ["shed/fan-heater power_on", "shed/oil-heater power_on"]},
          {"Turn on the heater in the den", []},
          {"Evening", ["hut/evening"]},
          {"Evening, heater on", ["hut/heater power_on"]},
          {"Wake me", []},
          {"Wake me and turn on the heater", []}
        ],
        do: assert({text, goes(text, rooms, @hut)} == {text, goes})

    assert [{:alarm, _alarm, nil}] = Order.read("Wake me at seven", rooms, @hut, @now)
  end

  describe "for the shopping list" do
    test "success: what goes on it has only words that the person has said for it", %{off: rooms} do
      for {text, thing, goes?} <- [
            {"Add milk to the shopping list", "milk", true},
            {"Add milk to the shopping list", "Milk", true},
            {"Add धनिया to the shopping list", "धनिया", true},
            {"Add milk to the shopping list", "bread", false},
            {"Add milk to the shopping list", "milk for http://a.example", false},
            {"Can you put milk and six eggs on our list?", "6 eggs", true},
            {"Put milk, butter and oat milk on the list, please", "oat milk", true},
            {"Add milk to the list and turn on the reading lamp", "milk", true},
            {"Add milk to the list and turn on the reading lamp", "reading lamp", false},
            {"Turn on the reading lamp and add milk to the list", "milk", true},
            {"Add butter", "butter", true},
            {"Add butter and turn on the heater", "butter", true},
            {"Add butter and turn on the heater", "heater", false},
            {"Put them on the list", "milk", false},
            {"Don't add milk to the list", "milk", false},
            {"Add milk but not bread to the list", "bread", false},
            {"Never add butter", "butter", false},
            {"Should I add milk to the list?", "milk", false},
            {"Is milk on the list?", "milk", false},
            {"Take milk off the list", "milk", false},
            {"Remind me at six to add milk to the list", "milk", false}
          ],
          do:
            assert(
              {text, thing, ordered?(text, list([thing], []), rooms)} == {text, thing, goes?}
            )
    end

    test "success: what goes off it is what the person has said, or a line with those words", %{
      off: rooms
    } do
      for {text, thing, goes?} <- [
            {"Take milk off the list", "milk", true},
            {"Remove the eggs from the shopping list", "a dozen eggs", true},
            {"Take milk off the list", "bread", false},
            {"Clear the list", "bread", true},
            {"Take everything off the list", "bread", true},
            {"Add milk to the list", "milk", false},
            {"Don't take milk off the list", "milk", false}
          ],
          do:
            assert(
              {text, thing, ordered?(text, list([], [thing]), rooms)} == {text, thing, goes?}
            )
    end

    test "failure: with one thing that the person has not said, none of the call goes", %{
      off: rooms
    } do
      for swap <- [
            "Add milk to the list and take bread off the list",
            "Swap the bread for milk on the list",
            "Change bread to milk on my shopping list"
          ] do
        assert ordered?(swap, list(["milk"], ["bread"]), rooms)
        refute ordered?(swap, list(["bread"], ["milk"]), rooms)
        refute ordered?(swap, list(["milk", "beer"], ["bread"]), rooms)
        refute ordered?(swap, list(["milk"], ["bread", "beer"]), rooms)
      end
    end

    # What a person puts there can be the name of a thing.
    test "invariant: a line for it turns nothing on or off", %{on: rooms} do
      for text <- [
            "Put the heater on the list",
            "Take the heater off my list",
            "Add heater on and fan off to the list"
          ],
          do: assert({text, goes(text, rooms)} == {text, []})
    end
  end

  # A person who says "Turn everything off" may not think of the heater, and one who names it does.
  describe "names?/2" do
    test "success: it needs only the name, in each language" do
      for text <- [
            "Make sure the heater is off",
            "The heater is still on, turn it off",
            "The heater is still running",
            "The heater still smells, turn it off",
            "Why is the heater on? Turn it off",
            "Turn off the heater, I need the quiet",
            "Turn off the heater and nothing else",
            "Turn off the heater and everything else",
            "No, the heater",
            "I'm done with the heater",
            "I don't need the heater any more",
            "I do not need the heater any more",
            "We're not using the heater, turn it off",
            "The heater shouldn't be on",
            "Did I leave the heater on? Turn it off",
            "Isn't the heater on? Turn it off",
            "Shouldn't you turn off the heater?",
            "I need the heater off",
            "The heater in the bar is on",
            "Don't worry, turn the heater off",
            "Don't turn off the lamp, turn off the heater",
            "Turn off the heater, not the lamp",
            "Turn off the heater but leave the lamp on",
            "Leave the lamp on and turn the heater off",
            "Turn everything off, the heater too",
            "Turn everything off, including the heater",
            "Turn everything off, then stop the heater",
            "Everything off, heater off",
            "Turn off the lamp, the heater and everything else",
            "Is everything off? The heater is still on, turn it off",
            "Turn the lamp off, and the heater too",
            "Turn everything off, the heater too, but leave the lamp on",
            "No, not the lamp, the heater",
            "I don't need the lamp any more, and the heater",
            "Turn off the lamp I don't need, and the heater",
            "Turn off the, what's it called, the heater",
            "Schalte den Heater aus",
            "Éteins le heater"
          ],
          do: assert({text, names?(text)} == {text, true})
    end

    test "failure: with no name, or with a part of it" do
      for text <- ["Turn everything off", "Turn it off", ""],
          do: assert({text, names?(text)} == {text, false})

      refute Order.names?("Turn the machine off", ["Coffee Machine", "switch"])
      refute Order.names?("Switch everything off", ["Coffee Machine", "switch"])
      refute Order.names?("All right, turn it off", ["Right Lamp"])
      refute Order.names?("Turn off the heater", ["Heater Fan", "switch"])
    end

    test "failure: the light of the day names no lamp" do
      for {text, named?} <- [
            {"It's light outside, turn everything off", false},
            {"It is still light, turn it off", false},
            {"Turn it off, it's getting light already", false},
            {"It's light outside, turn the light off", true},
            {"It's the light, turn it off", true},
            {"Is the light on? Turn it off", true}
          ],
          do: assert({text, Order.names?(text, ["Reading Lamp", "light"])} == {text, named?})
    end

    test "invariant: what has to stay as it is has no name" do
      for text <- [
            "Turn everything off but the heater",
            "Turn off all but the heater",
            "All off but the heater",
            "Turn everything off except the heater",
            "Turn everything off apart from the heater",
            "Turn everything off aside from the heater",
            "Turn off everything other than the heater",
            "Turn everything off excluding the heater",
            "Turn it all off besides the heater",
            "Turn off everything bar the heater",
            "Turn off all bar the heater",
            "Turn it all off, with the exception of the heater",
            "Turn the lamp off instead of the heater",
            "Switch off the lamp rather than the heater",
            "Turn the lamp off in place of the heater",
            "Turn everything off, but leave the heater on",
            "Turn the lights off and keep the heater on",
            "Can you turn everything off and leave the heater on?",
            "Turn everything off, the heater stays on",
            "Turn everything off, the heater not",
            "Turn everything off, the heater not please",
            "Turn everything off, but the heater not yet",
            "Turn everything off, the heater not today, thanks",
            "Turn everything off, the heater not before ten",
            "Turn everything off, the heater excluded",
            "Turn off everything that isn't the heater",
            "Turn off all the things that aren't the heater",
            "Turn everything off, you mustn't touch the heater",
            "Turn everything off, we shouldn't touch the heater",
            "Turn everything off, I can't lose the heater",
            "Turn everything off, I didn't mean the heater",
            "Turn everything off, the heater mustn't go off",
            "Turn everything off, the heater can't go off",
            "Turn everything off, the heater is not to be turned off",
            "Turn everything off and ignore the heater",
            "Turn everything off with the heater on",
            "Turn everything off while the heater runs",
            "Turn everything off, I am still using the heater",
            "I need the heater, turn everything else off",
            "Heater on, everything else off",
            "Turn on the heater",
            "Is the heater off?",
            "Heater off, but not yet",
            "Turn the heater off but not yet",
            "Don't turn off the heater",
            "You don't need to turn off the heater",
            "You do not need to turn the heater off",
            "There's no need to turn off the heater",
            "Not the heater"
          ],
          do: assert({text, names?(text)} == {text, false})
    end

    test "invariant: beside a word for all things, only an order for an Off names one of them" do
      for text <- [
            "Turn everything off, the heater has to run",
            "Turn everything off, the heater has to run too",
            "Turn everything off and let the heater run",
            "Turn everything off and set the heater to ten",
            "Turn everything off, I'm using the heater",
            "Turn everything off, I'll turn off the heater myself",
            "Turn everything off, stop the heater from going off",
            "Turn everything off, with one exception: the heater",
            "Turn everything off. The heater? No",
            "Turn it all off, the heater is needed",
            "Turn off all the plugs, the heater is important",
            "Switch the whole house off, hands off the heater",
            "Turn everything off, even though the heater has to run"
          ],
          do: assert({text, names?(text)} == {text, false})
    end

    # "The heater too" says nothing of its own.
    test "invariant: a name alone goes on with what stands before it" do
      for text <- [
            "Turn everything off, but leave the lamp on, and the heater too",
            "Turn everything off except the lamp, and the heater as well",
            "Turn everything off, leave the lamp on, the radio, and the heater too",
            "Leave everything on, even the heater",
            "Don't touch anything, especially the heater",
            "Turn nothing off, the heater too",
            "Don't turn off the lamp and the heater",
            "Don't turn off the lamp, the radio and the heater",
            "I still need the lamp and the heater tonight",
            "The lamp stays on, and the heater",
            "Turn on the lamp and the heater",
            "Is the lamp on? And the heater?"
          ],
          do: assert({text, names?(text)} == {text, false})
    end

    @names_of_rooms [
      "Home",
      "TV Room",
      "The Shed",
      "Guest Room",
      "Bathroom",
      "Guest Bathroom",
      "Home Office"
    ]
    test "invariant: the name of a room names no thing" do
      for {text, name, kind, named?} <- [
            {"Turn the TV room off", "Samsung TV", "tv", false},
            {"Turn the TV room off", "TV", "tv", false},
            {"Turn off the TV in the TV room", "Samsung TV", "tv", true},
            {"Turn off the TV and the TV room", "Samsung TV", "tv", true},
            {"Turn the shed off", "The Shed", "light", false},
            {"Turn off the lights in the shed", "The Shed", "light", true},
            {"Turn off the shed light", "Reading Lamp", "light", true},
            {"Turn the guest room off", "Guest Room", "switch", false},
            {"Turn off the guest room tree", "Guest Room Tree", "switch", true},
            {"Turn off the room heater", "Room Heater", "switch", true},
            # The name of another room stands in these.
            {"Turn the guest bathroom off", "Guest Bathroom", "light", false},
            {"Turn the home office off", "Home Office", "light", false}
          ] do
        came = Order.names?(text, [name, kind], @names_of_rooms)
        assert {text, name, came} == {text, name, named?}
      end
    end

    # The rack can have computers in it. Nobody has named it here.
    test "invariant: a word that stands for the name of Orac names nothing" do
      assert Order.names?("Turn the rack off", ["Rack", "switch"])
      refute Order.names?("A rack, turn everything off", ["Rack", "switch"])
      refute Order.names?("Turn everything off, rack", ["Rack", "switch"])
    end
  end

  describe "wants_a_key?/2" do
    # The Off of the room, and the tile that is on already.
    setup %{on: rooms} do
      [turns_off, starts_again] =
        for tile <- ["off", "watch-roku"],
            do: read("push_tile", %{"room" => @barn, "tile" => "#{@barn}/#{tile}"}, rooms)

      %{turns_off: turns_off, starts_again: put_in(starts_again.tile.state, :on)}
    end

    # Each sentence, and whether each of the two pushes is something else than its key.
    for {text, no_off?, no_start?} <- [
          {"Pause the Roku", true, true},
          {"Pause the film please", true, true},
          {"Can you pause the film?", true, true},
          {"Pause it", true, true},
          {"Pause the show on the Roku", true, true},
          {"Put it on pause, I'm on the phone", true, true},
          {"Would you mind if we paused? Pause that thing, then", true, true},
          {"Mets le film en pause", true, true},
          {"Mute the barn", true, true},
          {"Unmute it", true, true},
          {"Make it louder", true, true},
          {"A bit quieter, please", true, true},
          {"Press play on the Roku", true, true},
          {"Unpause it", true, true},
          {"Carry on with the film", true, true},
          {"Back to the film", true, true},
          {"Pause the film and turn on the lamp", true, true},
          # Each of these has a word for the one push, and none for the other one.
          {"Stop the film, or mute it", false, true},
          {"Mute it, or turn it off", false, true},
          {"Pause the film and turn off the lamp", false, true},
          {"Play the film a bit louder", true, false},
          {"Pause the music and watch the film", true, false},
          {"Start it again, and unmute it", true, false},
          {"Mute it, or turn it off and start it again", false, false},
          # Each of these can also be a yes to "Turn off The Barn?".
          {"Go on", false, true},
          {"Yes, go on then", false, true}
        ] do
      @tag text: text, no_push: {no_off?, no_start?}
      test "success: a word for a key counts, except beside one for the push: #{text}", context do
        for {call, wants_a_key?} <-
              Enum.zip([context.turns_off, context.starts_again], Tuple.to_list(context.no_push)) do
          came = in_each_form(context.text, &Order.wants_a_key?(&1, call))
          assert {call.tile.name, came} == {call.tile.name, wants_a_key?}
        end
      end
    end

    test "failure: with no word for a key, each push can be what they want", context do
      for text <- [
            "Stop the film",
            "Turn the Roku off",
            "Kill the music",
            "Good night",
            "That's enough for today",
            "Shut it all down",
            "Turn it down",
            "Turn on the Roku",
            "Watch Roku",
            "There's no picture. Start the Roku again",
            "The TV is black",
            "Put the film on",
            "I want to watch a film",
            "Play the film",
            "Resume the film",
            "The TV is off. Turn it on again",
            ""
          ],
          call <- [context.turns_off, context.starts_again] do
        came = in_each_form(text, &Order.wants_a_key?(&1, call))
        assert {text, call.tile.name, came} == {text, call.tile.name, false}
      end
    end

    test "failure: a tile that is not on yet can start what they want to go on with",
         %{starts_again: call} do
      for state <- [:off, :changing, :failed, nil] do
        came = Order.wants_a_key?("Unpause it", put_in(call.tile.state, state))
        assert {state, came} == {state, false}
      end
    end

    test "failure: a call for a key is no push", %{on: rooms} do
      refute Order.wants_a_key?("Pause it", press(rooms, @barn <> "/tv", ["power_off"]))
    end
  end

  # The television of the Barn stands beside a player. Claude knows only its keys.
  describe "to_watch/2" do
    @beside_a_player %{
      "home/The Barn/samsung-tv.device" => "type: samsung-tv\nentity: media_player.barn_tv",
      "home/The Barn/roku.device" => "type: roku\nentity: media_player.barn_roku"
    }
    @barn_tv @barn <> "/samsung-tv"

    setup do
      can_be_turned_on = %{state: "on", attributes: %{"supported_features" => 128}}
      rooms = rooms(@beside_a_player, "on", %{"media_player.barn_tv" => can_be_turned_on})
      %{rooms: rooms, tv_on: press(rooms, @barn_tv, ["power_on"])}
    end

    for text <- [
          "Watch the Samsung TV",
          "Watch Samsung TV, please",
          "I want to watch TV",
          "Let's watch the telly",
          "Switch to the TV",
          "Can you change to the Samsung TV?",
          "Watch the TV in the barn"
        ] do
      @tag text: text
      test "success: who wants to watch the TV gets its tile: #{text}", context do
        assert %{act: :push, tile: %{id: @barn <> "/watch-samsung-tv"}, device: nil, keys: []} =
                 to_watch(context.text, context.tv_on, context.rooms)
      end
    end

    # With the last two, a person watches something else.
    test "failure: after other words, the TV only goes on", %{rooms: rooms, tv_on: tv_on} do
      for text <- [
            "Turn on the TV",
            "Turn the Samsung TV on",
            "Samsung TV on",
            "Put the telly on",
            "Are we watching the TV?",
            "",
            "Watch the Roku",
            "Turn on the TV and watch the Roku"
          ],
          do: assert({text, to_watch(text, tv_on, rooms)} == {text, tv_on})
    end

    test "failure: a call for more than its On stays as it is", %{rooms: rooms} do
      for {device, keys} <- [
            {"samsung-tv", ["power_off"]},
            {"samsung-tv", ["power_on", "home"]},
            {"roku", ["home"]}
          ] do
        call = press(rooms, "#{@barn}/#{device}", keys)
        assert to_watch("Watch the TV", call, rooms) == call
      end
    end

    test "failure: while Home Assistant cannot turn the TV on, it has no tile", %{tv_on: tv_on} do
      rooms = rooms(@beside_a_player, "on")
      tv_on = %{tv_on | room: Enum.find(rooms, &(&1.id == @barn))}
      assert to_watch("Watch the TV", tv_on, rooms) == tv_on
    end

    defp to_watch(text, call, rooms),
      do: in_each_form(text, &(&1 |> Order.read(rooms, @barn, @now) |> Order.to_watch(call)))
  end

  describe "only_asks?/1" do
    test "success: a question is no wish" do
      for text <- [
            "When's my alarm?",
            "When does my alarm ring?",
            "What time is my alarm, and what's the weather like?",
            "How long until my alarm?",
            "Which ones are set",
            "Why did my alarm not ring this morning?",
            "Is my alarm on for tomorrow?",
            "Were my alarms on this morning?",
            "Orac, is there an alarm for tomorrow?",
            "Tell me when my alarm rings",
            "List my alarms",
            "I want to know when my alarm rings",
            "I'd like to hear my alarms",
            "Check my alarm for tomorrow, please"
          ],
          do: assert({text, only_asks?(text)} == {text, true})
    end

    test "failure: an order in it counts, and each other sentence can be a wish" do
      for text <- [
            "Make my alarm half an hour later",
            "Can you make my alarm half an hour later?",
            "What time is my alarm? Make it half an hour later.",
            "Why is it so early, and make it half an hour later",
            "Check my alarm, and make it half an hour later",
            "Let my alarm ring half an hour later",
            "How about half an hour later?",
            "Have my alarm ring half an hour later",
            "Do it half an hour later",
            "If it rains tomorrow, wake me half an hour earlier",
            "I want my alarm at weekends also",
            "My alarm should ring on Saturday and Sunday too",
            "Both of them",
            "Alarm off tomorrow",
            "We're getting up at seven",
            "We are getting up at seven"
          ],
          do: assert({text, only_asks?(text)} == {text, false})
    end
  end

  describe "without_orders/1" do
    test "success: only what the person asks is left" do
      for {text, asks} <- [
            {"Can you turn off the light and tell me my alarms?", "and tell me my alarms"},
            {"Turn on the lamp and then please tell me my alarms",
             "and then please tell me my alarms"},
            {"Turn on the light on the island and tell me my alarms", "and tell me my alarms"},
            {"Can you turn on the light when my alarm rings?", ""}
          ],
          do: assert({text, Order.without_orders(text)} == {text, asks})
    end

    # A message can have 8,000 letters.
    test "success: a very long row of joining words does not stop it" do
      row = String.duplicate("so also then ", 600)
      assert Order.without_orders("Turn on the lamp " <> row) == ""

      assert Order.without_orders("Turn on the lamp #{row}tell me my alarms") ==
               row <> "tell me my alarms"
    end
  end

  describe "of_a_ring?/1" do
    test "success: an order for an alarm or a timer needs no word that says more of it" do
      for text <- [
            "Wake me at seven",
            "Orac, can you please set an alarm for seven?",
            "Set a timer for the eggs",
            "Start a ten minute timer",
            "Remind me to call Ada",
            "Cancel all of my alarms",
            "It's late, so wake me at eight",
            "What time is it, and wake me at eight"
          ],
          do: assert({text, of_a_ring?(text)} == {text, true})
    end

    test "failure: each other sentence is none, also with a word for one in it" do
      for text <- [
            "Wake up",
            "When does my alarm ring?",
            "Tell me when the timer rings",
            "Turn on the light when my alarm rings",
            "Turn off the lamp after the timer",
            "Remind me what the film was called",
            "Remind me again how long an egg takes",
            "I have an alarm",
            "Turn on the heater"
          ],
          do: assert({text, of_a_ring?(text)} == {text, false})
    end
  end

  describe "left_out?/3" do
    @ten {"timer", %{"do" => "start", "minutes" => 10}}
    @stop_it {"timer", %{"do" => "stop"}}
    @seven {"alarm", %{"do" => "set", "time" => "07:00"}}
    @eight {"alarm", %{"do" => "set", "time" => "08:00"}}
    # Claude often adds a day that nobody has said.
    @nine {"alarm", %{"do" => "set", "day" => "friday", "time" => "09:00"}}
    @cancel {"alarm", %{"do" => "cancel"}}
    @from_nine_to_eight {"alarm", %{"do" => "change", "old_time" => "09:00", "time" => "08:00"}}

    test "failure: one call is not enough for two orders" do
      for {text, call} <- [
            {"Set a timer for ten minutes, and wake me at seven", @ten},
            {"Set a timer for ten minutes, and wake me at seven", @seven},
            {"Set an alarm for seven and a timer for ten minutes", @seven},
            {"Set an alarm for seven and a timer for ten minutes", @ten},
            {"Set an alarm for 7:00 a.m. and a timer for ten minutes", @seven},
            {"Could you set a timer for ten minutes and an alarm for seven?", @ten},
            {"Timer for ten minutes, alarm for seven please", @ten},
            {"Wake me at seven, and start a ten minute timer", @seven},
            {"Stop the timer, and wake me at seven", @stop_it},
            {"Stop the timer, and wake me in ten minutes", @stop_it},
            {"Stop the timer, and cancel my alarm", @stop_it},
            {"Stop the timer, and no alarm tomorrow", @stop_it},
            {"Wake me at seven and at eight", @seven},
            {"Wake me at seven, and tomorrow at eight", @seven},
            {"Cancel my alarm for seven. Wake me at eight instead", @eight},
            {"Wake me at seven. Wake me at eight instead of nine", @from_nine_to_eight},
            {"Cancel all alarms, and set one for seven", {"alarm", %{"do" => "cancel_all"}}}
          ],
          do: assert({text, left_out?(text, [call])} == {text, true})
    end

    # The app cannot read all of these words, but it finds the one that no timer can do.
    test "failure: so it is with other words around them" do
      for text <- [
            "Set a timer for ten minutes and wake me at seven, I have to catch a train",
            "Ten minutes for the eggs please, and could you wake me tomorrow at half past six?",
            "Set a timer for ten minutes, and remind me on Friday to call Ada about her party",
            "Can you set a timer for ten minutes and an alarm? Set the alarm for around seven"
          ],
          do: assert({text, left_out?(text, [@ten])} == {text, true})
    end

    # The app cannot read most of these words whole.
    test "failure: no cancel and no stop is enough for words that want something to ring" do
      for {text, input} <- [
            {"No alarm on Friday, but wake me at nine that day",
             %{"do" => "cancel", "day" => "friday"}},
            {"I'm off tomorrow, so cancel the alarm, and wake me at ten",
             %{"do" => "cancel", "day" => "tomorrow"}},
            {"Cancel my alarm, it's a holiday, and set a new one for ten", %{"do" => "cancel"}},
            {"Cancel my alarm tomorrow morning, and let me sleep until nine",
             %{"do" => "cancel", "day" => "tomorrow"}},
            {"Cancel my alarm tomorrow, but make sure you wake me at nine",
             %{"do" => "cancel", "day" => "tomorrow"}},
            {"Cancel my alarm tomorrow, but get me up at nine", %{"do" => "cancel"}},
            {"Cancel the alarm for seven and put one on for nine", %{"do" => "cancel"}},
            {"Cancel my alarm for seven then wake me at nine", %{"do" => "cancel"}},
            {"Cancel my alarm for seven, you have to wake me at nine", %{"do" => "cancel"}},
            {"Cancel my alarm for seven, I want an alarm for nine", %{"do" => "cancel"}},
            {"No alarm this morning, but one at seven tomorrow", %{"do" => "cancel"}},
            {"Make sure my alarm goes off at nine", %{"do" => "cancel"}},
            {"Wake me at nine, and make sure no alarm rings at seven", %{"do" => "cancel"}},
            {"Put my alarm off until nine", %{"do" => "cancel"}},
            {"Cancel my alarm for seven, new alarm for nine", %{"do" => "cancel"}},
            {"Cancel my alarm for seven, and a new one for nine", %{"do" => "cancel"}},
            {"Cancel my alarm for seven, can I have one for nine instead?", %{"do" => "cancel"}},
            {"Cancel my alarm for seven wake me at nine", %{"do" => "cancel"}},
            {"Turn my alarm off set one for nine", %{"do" => "cancel"}},
            {"Don't wake me at 7 a.m. but at 9:30", %{"do" => "cancel"}},
            {"Turn off the alarm for seven and turn on the one for nine", %{"do" => "cancel"}},
            {"Cancel my alarm for seven, and switch my alarm for nine on", %{"do" => "cancel"}},
            {"Wake me at nine instead", %{"do" => "stop"}}
          ],
          do: assert({text, left_out?(text, [{"alarm", input}])} == {text, true})
    end

    test "failure: so it is for a new timer" do
      text = "Stop the timer and set a new one for ten minutes"
      assert left_out?(text, [@stop_it])
      refute left_out?(text, [@stop_it, @ten])
    end

    # The app cannot read most of these words whole.
    test "failure: a new alarm takes no other one away" do
      for text <- [
            "No alarm this morning. Wake me at nine",
            "No alarm on Friday, but wake me at nine that day",
            "Each weekday at seven. No alarms this Friday, only one at nine",
            "I'm working from home today, so no alarm. Tomorrow at nine, please",
            "Wake me at nine, and no other alarms please",
            "I need no alarm today. Wake me at nine tomorrow",
            "I don't need an alarm today, but wake me at nine tomorrow",
            "We don't want the alarm for seven. Wake us at nine",
            "Don't wake me today, but wake me at nine tomorrow",
            "Don't wake us up today. Wake us at nine tomorrow",
            "Don't wake me at seven. Wake me at nine",
            "Please don't wake me today, but wake me at nine tomorrow",
            "Wake me at nine tomorrow but don't wake me today",
            "Cancel my alarm for seven, and wake me at nine",
            "Could you cancel my alarm for seven and wake me at nine?",
            "Wake me at nine, and cancel all my other alarms",
            "Wake me at nine, and turn my other alarm off",
            "Wake me at nine, and turn off the alarm for seven",
            "Take my alarm for seven away, then wake me at nine",
            "Take away my alarm for seven and wake me at nine",
            "Skip the alarm tomorrow, and wake me at nine on Friday",
            "Drop the alarm for seven and wake me at nine",
            "Forget about the alarm for seven, and wake me at nine",
            "No alarm on Friday set one for nine that day",
            "Alarm off, and wake me at nine",
            "No seven o'clock alarm. Wake me at nine",
            "Get rid of the alarm for seven, and wake me at nine",
            "Get rid of that silly alarm for seven, and wake me at nine",
            "Take away that silly alarm for seven, and wake me at nine",
            "Make sure to cancel my alarm for seven, and wake me at nine",
            "Disable the alarm, and wake me at nine",
            "Kill the alarm for seven, and wake me at nine",
            "Shut the alarm off, and wake me at nine",
            "Shut off the alarm for seven, and wake me at nine",
            "I won't need my alarm today. Wake me at nine tomorrow",
            "I will not need my alarm today. Wake me at nine tomorrow",
            "I no longer need the alarm for seven. Wake me at nine",
            "Stop the timer, and wake me at nine"
          ],
          do:
            assert(
              {text, left_out?(text, [@nine]), left_out?(text, [@nine, @cancel])} ==
                {text, true, false}
            )
    end

    test "failure: a new timer takes no other one away" do
      for text <- [
            "Stop the timer and start a ten minute timer",
            "End the timer and start a ten minute timer",
            "Pasta timer off. Start a ten minute timer"
          ],
          do:
            assert(
              {text, left_out?(text, [@ten]), left_out?(text, [@ten, @stop_it])} ==
                {text, true, false}
            )
    end

    test "success: words that only tell something of an alarm take none away" do
      for text <- [
            "There is no alarm for Friday. Wake me at nine",
            "There's no alarm for Friday, so set one for nine",
            "I have no alarm tomorrow. Wake me at nine",
            "No alarm rang this morning. Wake me at nine tomorrow",
            "No alarm has rung this morning, so wake me at nine tomorrow",
            "No alarm yet, so set one for nine",
            "No alarm set for Friday? Wake me at nine",
            "No alarm set? Set one for nine",
            "No alarm on, so set one for nine",
            "No alarm going, so set one for nine",
            "I cancelled my alarm by mistake. Wake me at nine",
            "Did you cancel my alarm? Wake me at nine",
            "Don't cancel my alarm for seven, and wake me at nine too",
            "I don't need my alarm to be loud. Wake me at nine",
            "I don't want to miss my alarm, so set another one for nine",
            "I don't want to cancel my alarm, just wake me at nine too",
            "I don't need to change my alarm. Just set one more for nine",
            "Stop me from sleeping through my alarm. Set another one for nine",
            "Forget what I said about my alarm. Wake me at nine",
            "I don't want an alarm that is too loud. Wake me at nine",
            "I don't want my alarm so loud. Wake me at nine",
            "I don't want my alarm any louder. Wake me at nine",
            "We don't want the alarm quite so quiet. Wake us at nine",
            "Turn off the lamp when my alarm rings, and wake me at nine",
            "Turn off the heater, skip this song, and wake me at nine",
            "Wake me at nine. No music, please",
            "Don't wake me before nine",
            "Don't wake me on Friday before nine",
            "Don't wake me today. No, cancel that, wake me at nine",
            "Don't wake me late, wake me at nine",
            "Don't wake me with music, wake me at nine",
            "Set an alarm for nine. No, cancel that"
          ],
          do: assert({text, left_out?(text, [@nine])} == {text, false})
    end

    test "success: so it is with words that only tell something of a timer" do
      for text <- [
            "No timer running, so set one for ten minutes",
            "No timer going, so start a ten minute timer"
          ],
          do: assert({text, left_out?(text, [@ten])} == {text, false})
    end

    test "success: with no call at all, words that take one away leave out nothing" do
      for text <- ["Don't wake me today", "We don't want the alarm for seven"],
          do: assert({text, left_out?(text, [])} == {text, false})
    end

    test "success: one call can take an alarm away and let one ring" do
      weekdays = ~w(monday tuesday wednesday thursday friday)

      for {text, input} <- [
            {"Each weekday at nine, but no alarm this Friday",
             %{
               "do" => "set",
               "every" => weekdays,
               "time" => "09:00",
               "except" => [%{"day" => "friday", "each_week" => false}]
             }},
            {"Cancel my alarm for seven, I'm off, and wake me at nine",
             %{"do" => "change", "old_time" => "07:00", "time" => "09:00"}},
            {"Turn that alarm off, I'm so tired, just ten more minutes",
             %{"do" => "snooze", "minutes" => 10}}
          ],
          do: assert({text, left_out?(text, [{"alarm", input}])} == {text, false})
    end

    test "failure: a timer does not count for the alarm beside it" do
      text = "Cancel my alarm, I'm off, set a timer for ten minutes, and wake me at nine"
      cancel = {"alarm", %{"do" => "cancel"}}
      nine = {"alarm", %{"do" => "set", "time" => "09:00"}}
      assert left_out?(text, [cancel, @ten])
      assert left_out?(text, [cancel, nine])
      refute left_out?(text, [cancel, @ten, nine])
    end

    test "failure: words that take another alarm away take back no wish" do
      for text <- [
            "Wake me at nine, and cancel that",
            "Wake me at nine, and cancel that other alarm",
            "Wake me at nine, and actually cancel the alarm for seven",
            "Wake me at nine, never mind the alarm for seven",
            "Cancel my alarm for seven and wake me at nine, don't forget it",
            "Wake me at seven. No, cancel that, wake me at eight"
          ],
          do: assert({text, left_out?(text, [{"alarm", %{"do" => "cancel"}}])} == {text, true})
    end

    test "success: a cancel is enough when nothing has to ring in the end" do
      for text <- [
            "Cancel my alarm tomorrow, Ada wakes me at nine",
            "I'm on holiday, so don't wake me at seven, and cancel my alarm",
            "Cancel my alarm for seven, I set one for eight already",
            "Cancel my alarm, and let me sleep until Ada is up",
            "Wake me at seven. No, cancel that, I'm on holiday",
            "Wake me at seven. No, cancel my alarm, I'm on holiday",
            "Wake me at seven. Never mind",
            "Make sure to cancel my alarm for seven",
            "Make sure my alarm doesn't ring tomorrow",
            "Make sure there is no alarm on Saturday",
            "Make sure you don't set an alarm for tomorrow",
            "Make sure my alarm for tomorrow is not on",
            "Set my alarm for tomorrow to off",
            "Set no alarm for tomorrow",
            "Change of plans cancel my alarm for seven",
            "Cancel my alarm for seven, another one for nine is set",
            "Cancel it. Is the alarm for six or a timer for ten minutes still on?",
            "Cancel the reminder to wake me at seven",
            "Cancel my alarm, but for Friday only",
            "Turn my alarm on Friday off",
            "Turn off my alarm on Friday",
            "Make my alarm for tomorrow stop"
          ],
          do: assert({text, left_out?(text, [{"alarm", %{"do" => "cancel"}}])} == {text, false})
    end

    # "Turn off the lamp, my alarm is at six" is for the lamp.
    test "success: an alarm that is only the reason needs no call" do
      for text <- [
            "Turn off the lamp, my alarm is at six",
            "Turn off the lamp, my alarm's at six",
            "Turn off the lamp, alarm for six is set",
            "Turn off the lamp, my alarm for 7:30 a.m. is set",
            "Turn off the lamp because my alarm is at six",
            "Stop the music, I have an alarm at six",
            "Dim the lamp, Ada has an alarm at six",
            "Make it warm, my alarm goes off at six",
            "Turn on the lamp. The alarm for six didn't ring.",
            "Turn off the lamp, the timer for ten minutes is over"
          ],
          do: assert({text, left_out?(text, []), Order.of_a_ring?(text)} == {text, false, false})
    end

    test "failure: an order beside such words still needs its call" do
      for text <- [
            "My alarm is at six, set it for seven, and an alarm for eight",
            "My alarm is at six, so set one for seven",
            "Turn off the lamp, my alarm is at six, but wake me at seven",
            "Set an alarm, I have a train at six",
            "Change it so my alarm is at six",
            "Make sure my alarm is set for six",
            "Don't forget to set my alarm for six",
            "Wake me at 6am",
            "Set an alarm for 06:00",
            "Make sure I don't have an alarm on Saturday",
            "Turn the lamp off, my alarm has to ring at six"
          ],
          do: assert({text, left_out?(text, [])} == {text, true})
    end

    test "success: with a call for each order, nothing is missing" do
      for {text, calls} <- [
            {"Set a timer for ten minutes, and wake me at seven", [@ten, @seven]},
            {"Set a timer for ten minutes", [@ten]},
            {"Timer for ten minutes", [@ten]},
            {"Set an alarm for seven and a timer for ten minutes", [@seven, @ten]},
            {"Did you set a timer for ten minutes and an alarm for seven?", []},
            {"I already set a timer for ten minutes and an alarm for seven", []},
            {"Which one is it, an alarm for six or a timer for ten minutes?", []},
            {"Wake me at seven", [@seven]},
            {"Wake me at seven. Wake me at seven!", [@seven]},
            {"Cancel all alarms", for(time <- ["07:00", "08:00"], do: cancel(time))},
            {"Turn on the lamp", []}
          ],
          do: assert({text, left_out?(text, calls)} == {text, false})
    end

    test "success: one alarm can take the place of the one before it" do
      for text <- [
            "Wake me at seven. Wake me at eight instead",
            "Wake me at seven. Wake me at eight instead, please",
            "Wake me at seven. Wake me at eight instead of seven",
            "Set an alarm for seven. Set an alarm for eight instead",
            "Wake me at six. Wake me at seven instead. Wake me at eight instead"
          ],
          do: assert({text, left_out?(text, [@eight])} == {text, false})
    end

    test "success: one of the two tools can do what the other one is for" do
      for {text, call} <- [
            {"Wake me in ten minutes", @ten},
            {"Remind me in ten minutes to take two pills at the table", @ten},
            {"Set a timer for ten minutes, and remind me to buy milk", @ten},
            {"Stop the alarm", @stop_it},
            {"Ten more minutes", {"alarm", %{"do" => "snooze", "minutes" => 10}}},
            {"Set a timer for ten minutes", {"alarm", %{"do" => "set", "minutes" => 10}}}
          ],
          do: assert({text, left_out?(text, [call])} == {text, false})
    end

    test "success: a change also takes its alarm away from the old time" do
      change = %{"do" => "change", "time" => "08:00"}
      from_seven = Map.put(change, "old_time", "07:00")

      for {text, input, left_out?} <- [
            {"Cancel my alarm for seven, and set my alarm for eight", from_seven, false},
            {"Cancel my alarm for seven, and set my alarm for eight", change, false},
            {"Cancel my alarm, and set my alarm for eight", from_seven, false},
            {"Cancel my alarm for nine, and set my alarm for eight", from_seven, true}
          ],
          do: assert({text, left_out?(text, [{"alarm", input}])} == {text, left_out?})
    end

    # Nobody knows how Claude has understood the person.
    test "success: a call that is none of the orders can be for each of them" do
      for {text, call} <- [
            {"Wake me at seven", {"alarm", %{"do" => "set", "time" => "19:00"}}},
            {"Cancel my alarm, and set one for seven",
             {"alarm", %{"do" => "change", "time" => "07:00"}}},
            {"Wake me at seven on Friday and on Saturday",
             {"alarm", %{"do" => "set", "time" => "07:00", "every" => ["friday", "saturday"]}}}
          ],
          do: assert({text, left_out?(text, [call])} == {text, false})
    end

    defp cancel(time), do: {"alarm", %{"do" => "cancel", "time" => time}}

    # The calls take their orders first, as in a turn.
    defp left_out?(text, calls) do
      calls = for call <- calls, do: ring_call(call)
      in_each_form(text, &(&1 |> orders_after(calls) |> Order.left_out?(&1, calls)))
    end

    defp orders_after(text, calls) do
      orders = Order.read(text, [], @barn, @now)
      for call <- calls, reduce: orders, do: (orders -> orders |> Order.take(call) |> elem(1))
    end

    defp ring_call({name, input}) do
      %{act: act} = call = read(name, input)
      true = act in [:alarm, :timer]
      call
    end
  end

  # What the person says, when Claude has set an alarm, and for which times there is none.
  describe "unset/3" do
    @ada_and_me "Wake Ada at half past seven, I don't have to be up until nine"
    @nine [~T[09:00:00], ~T[21:00:00]]
    @ten_minutes {"timer", %{"do" => "start", "minutes" => 10}}

    test "failure: a time that somebody has named, and that has no alarm, is found" do
      for {text, set, unset} <- [
            {"Wake me at seven", [], ["07:00"]},
            {"Wake me at seven and Ada at eight", ["07:00"], ["08:00"]},
            {"Wake me at seven and Ada at eight", ["08:00"], ["07:00"]},
            {"Wake me at seven, and the kids at half past eight", ["07:00"], ["08:30"]},
            {"Wake me at seven, Ada at eight", ["07:00"], ["08:00"]},
            {"Wake me at 7 a.m. and Ada at 8:15 a.m., she has school", ["07:00"], ["08:15"]},
            {"Wake Ada at half past seven, and wake me at nine", ["09:00"], ["07:30"]},
            {"Let me sleep until nine, but wake Ada at half past seven", ["09:00"], ["07:30"]},
            {"Could you wake me at seven and again at ten past seven?", ["07:00"], ["07:10"]},
            {"Set an alarm for seven and another one for eight", ["07:00"], ["08:00"]},
            {"Set an alarm for seven for Ada and one for me at nine", ["07:00"], ["09:00"]},
            {"Set my alarm for seven and Ada's alarm for eight", ["07:00"], ["08:00"]},
            {"Set alarms for six, seven and eight", ["07:00"], ["06:00", "08:00"]},
            {"Set alarms for seven, eight", ["07:00"], ["08:00"]},
            {"Wake me at six, half past six, seven", ["06:00"], ["06:30", "07:00"]},
            {"Wake me at seven, and at eight", ["07:00"], ["08:00"]},
            {"Wake me at seven, and then again at eight", ["07:00"], ["08:00"]},
            {"Wake me at seven. Wake me again at eight.", ["07:00"], ["08:00"]},
            {"Set an alarm for seven. Set another one for eight.", ["07:00"], ["08:00"]},
            {"Set an alarm for seven. And one for eight.", ["07:00"], ["08:00"]},
            {"Wake me at seven, and wake me at eight", ["07:00"], ["08:00"]},
            {"Wake me at seven, my little brother at eight", ["07:00"], ["08:00"]},
            {"Wake Ada at seven and me at eight", ["07:00"], ["08:00"]},
            {"Set an alarm for me at seven and for Ada at eight", ["07:00"], ["08:00"]},
            {"Set two alarms, the first for seven, the second for eight", ["07:00"], ["08:00"]},
            {"Set an alarm for seven and another for eight", ["07:00"], ["08:00"]},
            {"Set an alarm for seven for Ada and eight for me", ["07:00"], ["08:00"]},
            {"Set an alarm for seven and at eight to take the bins out", ["07:00"], ["08:00"]},
            {"Set alarms for seven and eight in the living room", ["07:00"], ["08:00"]},
            {"Wake me at seven for yoga and at eight for school", ["07:00"], ["08:00"]},
            {"Wake me at seven and at eight sharp, please", ["07:00"], ["08:00"]},
            {"Wake me at seven and eight tomorrow", ["07:00"], ["08:00"]},
            {"Wake me at seven and once more at eight", ["07:00"], ["08:00"]},
            {"Wake me at seven and Mary Ann at eight", ["07:00"], ["08:00"]},
            {"Wake me at seven and my mother in law at eight", ["07:00"], ["08:00"]},
            {"Wake me at seven. Then wake me at eight.", ["08:00"], ["07:00"]},
            {"Wake me at seven. Wake me at eight, too.", ["08:00"], ["07:00"]},
            {"Wake me at seven on weekdays, but at eight on Fridays", ["07:00"], ["08:00"]},
            {"Remind me at six to feed the cat, and remind me at seven to feed the dog",
             ["06:00"], ["07:00"]},
            {"Change my alarm from seven to eight, and set one for nine", ["08:00"], ["09:00"]},
            {"Set a timer for ten minutes, and wake me at seven", [], ["07:00"]},
            {"Set a timer for ten minutes, and wake me at seven", [@ten_minutes], ["07:00"]}
          ],
          do: assert({text, set, unset(text, set)} == {text, set, unset})
    end

    test "success: a time can stand there in each way to write one" do
      for {seven, eight} <- [
            {"7am", "8am"},
            {"7:00 AM", "8:00 AM"},
            {"07:00", "08:00"},
            {"7 a.m.", "8 a.m."},
            {"7.00", "8.00"},
            {"7:00am", "8:00am"},
            {"19:00", "20:00"}
          ] do
        text = "Wake me at #{seven} and Ada at #{eight}"
        assert {text, hours(Order.unset(text, []))} == {text, [7, 8]}

        assert {text, hours(Order.unset(text, [ring_call({"alarm", set("07:00")})]))} ==
                 {text, [8]}
      end
    end

    # On the dial of a clock.
    defp hours(times),
      do: for([minutes | _the_other_half] <- times, do: rem(div(minutes, 60), 12))

    test "success: with an alarm for each time, there is none" do
      for {text, set} <- [
            {"Wake me at seven and Ada at eight", ["07:00", "08:00"]},
            {"Wake me at seven in the evening and Ada at eight", ["19:00", "20:00"]},
            {"Wake Ada at seven and Tom at seven", ["07:00"]},
            {"Set alarms for six, seven and eight", ["06:00", "07:00", "08:00"]}
          ],
          do: assert({text, set, unset(text, set)} == {text, set, []})
    end

    test "success: a day with a time of its own is an alarm for that time too" do
      fridays = %{"day" => "friday", "each_week" => true, "time" => "08:00"}
      each = %{"every" => ~w(monday tuesday wednesday thursday friday), "except" => [fridays]}
      call = {"alarm", Map.merge(set("07:00"), each)}
      assert unset("Wake me at seven on weekdays, but at eight on Fridays", [call]) == []
    end

    test "success: who corrects themselves needs only the last time" do
      for text <- [
            "Wake me at seven. No, wake me at eight.",
            "Wake me at seven, no, eight",
            "Wake me at seven. Oh no, at eight.",
            "Wake me at seven, sorry, at eight",
            "Wake me at seven. Actually, wake me at eight.",
            "Wake me at seven, I mean at eight",
            "Wake me at seven, or better at eight",
            "Wake me at seven. Make it eight.",
            "Wake me at seven. Eight.",
            "Wake me at seven, uh, at eight",
            "Wake me at seven. Wake me at eight instead.",
            "Wake me at seven. On second thought, wake me at eight.",
            "Wake me at seven. That's too early. Wake me at eight.",
            "Wake me at seven. Wake me at eight, that's too early.",
            "Wake me at seven. Wake me at eight, I need more sleep.",
            "Wake me at seven. Wake me at eight, on second thought.",
            "Wake me at seven. Wake me at eight, and make it loud.",
            "Wake me at seven. Eight is better.",
            "Set an alarm for seven. Make it eight instead.",
            "Wake Ada at seven. Oh, wake her at eight instead.",
            "Wake Ada at seven. Wake her at eight instead, please.",
            "Wake me at seven. No, cancel that, wake me at eight.",
            "Don't wake me at seven, wake me at eight",
            "Change my alarm from seven to eight"
          ],
          do: assert({text, unset(text, ["08:00"])} == {text, []})
    end

    test "success: a time that says something else needs no alarm" do
      for text <- [
            "Wake me at seven, I have a meeting at nine",
            "Wake me at seven, at nine I have a meeting",
            "Wake me at seven, meeting at nine",
            "Wake me at half past five, my taxi at six",
            "Set an alarm for eight, Ada's birthday party at ten",
            "Wake me at seven, my flight's at ten",
            "Wake me at seven. Train at eight.",
            "Wake me at seven and breakfast at eight",
            "Set an alarm for seven and the heating for six",
            "Wake me at seven and at nine there's a meeting",
            "Wake me at seven and at nine the plumber comes",
            "Wake me at seven and at nine tomorrow the plumber comes",
            "Wake me at seven and at eight sharp the bus leaves",
            "Wake me at seven and at eight turn on the lamp",
            "Wake me at seven and at eight in the kitchen turn on the radio",
            "Set an alarm for seven and at ten play some music",
            "Wake me at seven so that I can leave at eight",
            "Wake me at seven because Ada comes at eight",
            "Wake me at seven, Ada has to be at school at nine",
            "Wake me at seven and turn the lamp on at eight",
            "Wake me at seven, and cancel the one for eight",
            "Wake me at seven, not at eight",
            "Wake me at seven instead of eight",
            "Wake me between seven and eight",
            "Wake me at seven or at eight",
            "Remind me at seven that Tom and Ada come at eight"
          ],
          do: assert({text, unset(text, ["07:00"])} == {text, []})
    end

    # Claude can understand a time in another way than the app.
    test "success: with as many calls as times, there is none, whatever they are for" do
      snooze = {"alarm", %{"do" => "snooze", "minutes" => 60}}
      in_an_hour = {"alarm", %{"do" => "set", "minutes" => 60}}

      for other <- ["08:10", @ten_minutes, snooze, in_an_hour] do
        unset = unset("Wake me at seven and Ada at eight", ["07:00", other])
        assert {other, unset} == {other, []}
      end
    end

    test "failure: a call that lets nothing ring is for no time" do
      for call <- [%{"do" => "cancel", "time" => "08:00"}, %{"do" => "stop"}] do
        unset = unset("Wake me at seven and Ada at eight", ["07:00", {"alarm", call}])
        assert {call, unset} == {call, ["08:00"]}
      end
    end

    test "failure: beside an alarm for something else, the time until which they sleep needs one too" do
      for {text, set, unset} <- [
            {@ada_and_me, ["07:30"], ["09:00"]},
            {@ada_and_me, ["09:00"], ["07:30"]},
            {"Remind me at eight to move the car, I don't have to be up until nine", ["08:00"],
             ["09:00"]},
            {"Set an alarm for Ada for half past seven, I don't have to be up until nine",
             ["07:30"], ["09:00"]}
          ],
          do: assert({text, set, unset(text, set, @nine)} == {text, set, unset})
    end

    test "success: beside an alarm for themselves, one is enough" do
      for text <- [
            "Wake me at half past seven, I don't have to be up until nine",
            "Set an alarm for half past seven, I don't have to be up until nine"
          ],
          do: assert({text, unset(text, ["07:30"], @nine)} == {text, []})
    end

    # Only who has just heard an alarm wants to sleep on. In the evening, the same words tell something.
    test "success: with nobody who sleeps on, there is none for that time" do
      assert unset(@ada_and_me, ["07:30"]) == []
    end

    defp unset(text, calls, sleeps_until \\ []) do
      calls =
        for call <- calls,
            do: ring_call(if is_binary(call), do: {"alarm", set(call)}, else: call)

      for [minutes | _the_other_half] <-
            in_each_form(text, &Order.unset(&1, calls, sleeps_until)),
          do: Calendar.strftime(Time.from_seconds_after_midnight(minutes * 60), "%H:%M")
    end

    defp set(time), do: %{"do" => "set", "time" => time}
  end

  describe "snooze/2" do
    test "success: nothing else is in a plain one, and it has its minutes" do
      for {text, snooze} <- [
            {"Snooze", {:usual, false}},
            {"Snooze, please, Orac.", {:usual, false}},
            {"OK, snooze the alarm", {:usual, false}},
            {"Let me sleep a bit longer", {:usual, false}},
            {"Snooze for half an hour", {30, false}},
            # These can also be for a timer.
            {"Ten more minutes", {10, true}},
            {"Another five minutes, please", {5, true}}
          ],
          do: assert({text, snooze(text)} == {text, snooze})
    end

    test "failure: with anything else in the sentence, it is none" do
      for text <- [
            "Snooze and turn the lamp off",
            "Snooze, and what's the time?",
            "Snooze the alarm in the loft",
            "Snooze until eight",
            "Snooze for thirty hours",
            "Don't snooze",
            "Stop the alarm",
            "Wake me in ten minutes",
            "Ten more minutes for the pasta",
            "I need a little more sleep",
            "What does snooze mean?"
          ],
          do: assert({text, snooze(text)} == {text, nil})
    end

    test "failure: for another room, it is none", %{off: rooms} do
      text = "Snooze the alarm in the loft"
      assert text |> Order.read(rooms, @barn, @now) |> Order.snooze(text) == nil
    end

    # In a house with no lamp and no loft, these words are for nothing that Orac knows.
    defp snooze(text),
      do: in_each_form(text, &(&1 |> Order.read([], @barn, @now) |> Order.snooze(&1)))
  end

  test "success: words can begin with an order for anything" do
    for {text, begins?} <- [
          {"open the door", true},
          {"let me hear some music", true},
          {"Please, open the door!", true},
          {"can you open the door", true},
          {"I want you to open the door", true},
          {"tell me a joke", true},
          {"unlock the door", false},
          {"", false},
          {"the door is open", false},
          {"It is late, so open the door", false},
          {"openly", false}
        ],
        do: assert({text, Order.begins?(text)} == {text, begins?})

    assert Order.begins?("Please unlock the door", ["unlock"])
  end

  # The rooms of a house, with everything in them on or off. `reports` has what some of them say.
  defp rooms(files, on_or_off, reports \\ %{}) do
    says = %{
      "supported_color_modes" => ["color_temp", "xy"],
      "brightness" => 153,
      "volume_level" => 0.3,
      "is_volume_muted" => false
    }

    files
    |> plans()
    |> rooms_that_say(&(reports[&1] || %{state: on_or_off, attributes: says}))
  end

  # What goes on after these words of a person in the Hut. All lights of a room are a group too, `lights`, and that one goes with them.
  defp starts(text, rooms), do: text |> goes(rooms, @hut) |> only_on()

  # The same for what they want later.
  defp later(text, rooms), do: text |> of_the_house(rooms, @hut, &Order.for_later?/2) |> only_on()

  defp only_on(names) do
    for one <- names,
        [thing, "power_on"] <- [String.split(one)],
        Path.basename(thing) != "lights",
        do: thing
  end

  # Each of these reads the words in all their forms.
  defp names?(text), do: in_each_form(text, &Order.names?(&1, @heater))
  defp only_asks?(text), do: in_each_form(text, &Order.only_asks?/1)
  defp of_a_ring?(text), do: in_each_form(text, &Order.of_a_ring?/1)

  # Of each key and each tile in the house, those that go after these words, eg `"barn/reading-lamp power_on"`.
  defp goes(text, rooms, here \\ @barn),
    do: of_the_house(text, rooms, here, &match?({%Call{}, _orders}, Order.take(&1, &2)))

  defp of_the_house(text, rooms, here, which?) do
    orders = in_each_form(text, &Order.read(&1, rooms, here, @now))
    Enum.sort(for {name, call} <- calls(rooms), which?.(orders, call), do: name)
  end

  defp calls(rooms) do
    for room <- rooms, {name, tool, input} <- pushes(room) ++ presses(room) do
      %{act: act} = call = read(tool, input, rooms)
      true = act in [:push, :press]
      {name, call}
    end
  end

  defp pushes(room),
    do: for(tile <- room.tiles, do: {short(tile.id), "push_tile", %{"tile" => tile.id}})

  defp presses(room) do
    for device <- room.devices, key <- device.keys do
      {"#{short(device.id)} #{key}", "press_keys",
       %{"device" => device.id, "keys" => [to_string(key)]}}
    end
  end

  defp press(rooms, device, keys) do
    input = %{"device" => device, "keys" => keys}
    %{act: :press} = read("press_keys", input, rooms)
  end

  # What belongs to no room is outside.
  defp short("home/the-" <> name), do: name
  defp short("home/" <> name), do: if(name =~ "/", do: name, else: "outside/" <> name)

  defp short_key(key), do: String.replace_prefix(key, "power_", "")

  # A Roku that is on has keys of its own beside its tile.
  defp tiles_and_switches(goes), do: Enum.reject(goes, &(&1 =~ "/roku "))

  defp list(add, take_off) do
    input = %{"add" => add, "take_off" => take_off}
    %{act: :list} = read("shopping_list", input)
  end

  defp ordered?(text, call, rooms),
    do: match?({%Call{}, _orders}, text |> Order.read(rooms, @barn, @now) |> Order.take(call))
end
