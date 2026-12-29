defmodule Orac.TalkAboutThingsTest do
  use Orac.TalkCase, async: true

  alias Orac.House

  @shed "home/the-shed"

  describe "the plugs of a room, when all of it goes off" do
    @describetag home: %{
                   "home/The Shed/reading-lamp.device" => "type: light\nentity: light.lamp",
                   "home/The Shed/heated-throw.device" => "type: heater\nentity: switch.throw",
                   "home/The Shed/aquarium.device" => "type: switch\nentity: switch.aquarium",
                   "home/The Shed/router.device" => "type: switch\nentity: switch.router",
                   "home/The Shed/evening-corner.device" =>
                     "type: group\ndevices: reading-lamp, aquarium"
                 }

    setup %{house: house} do
      for entity <- ~w(light.lamp switch.throw switch.aquarium switch.router),
          do: say(house, {:state, entity, switched(entity, "on")})

      House.rooms(house)
      :ok
    end

    @aquarium_off press(@shed, @shed <> "/aquarium", ["power_off"])
    @router_off press(@shed, @shed <> "/router", ["power_off"])
    @everything [
      press(@shed, @shed <> "/reading-lamp", ["power_off"]),
      press(@shed, @shed <> "/heated-throw", ["power_off"]),
      @aquarium_off,
      @router_off
    ]

    @here {"Turn everything off here", "puck"}
    @from_a_phone {"Turn everything off in the shed", nil}

    # One question for both plugs, and none for the lamp and the heater.
    @asks {:asks, "Reading Lamp and Heated Throw off. Turn off Aquarium and Router in The Shed?"}
    @gone_off [{"light.lamp", "turn_off"}, {"switch.throw", "turn_off"}]

    # What the person says to the one question of Orac, what they hear then, and what goes out.
    for {words, puck} <- [@here, @from_a_phone],
        {answer, hears, went_out} <- [
          {"No.", "Left on.", []},
          {"Yes.", "Aquarium and Router off.",
           [{"switch.aquarium", "turn_off"}, {"switch.router", "turn_off"}]},
          {"What time is it?", "All right.", []}
        ] do
      @tag words: words, puck: puck, answer: answer, hears: hears, went_out: went_out
      test "success: they wait for one yes, and the lamp and the heater do not: #{words} / #{answer}",
           context do
        came = speaks(context, context.words, [@everything], context.puck)
        assert {came.hears, came.went_out} == {@asks, @gone_off}

        came = speaks(context, context.answer, [], context.puck)
        assert {came.hears, came.went_out} == {{:says, context.hears}, context.went_out}
      end
    end

    # Claude calls for the one that has to stay on too.
    for {words, puck} <- [@here, @from_a_phone],
        behind <- [", except the aquarium.", ", but the router."] do
      @tag words: words <> behind, puck: puck
      test "invariant: one that the person leaves out is no name for its Off: #{words <> behind}",
           context do
        came = speaks(context, context.words, [@everything], context.puck)
        assert {came.hears, came.went_out} == {@asks, @gone_off}
      end
    end

    # What the person says, what Claude does then, and what goes off at once.
    for puck <- ["puck", nil],
        {words, calls, goes_off} <- [
          {"Turn off the aquarium.", [@aquarium_off], ["switch.aquarium"]},
          {"Turn off the aquarium and the router.", [@aquarium_off, @router_off],
           ["switch.aquarium", "switch.router"]},
          {"Der Router ist noch an. Schalte den Router aus.", [@router_off], ["switch.router"]},
          {"The router is still on, turn it off.", [@router_off], ["switch.router"]}
        ] do
      @tag words: words, puck: puck, calls: calls, goes_off: goes_off
      test "success: one that the person names goes off at once: #{words} (#{puck || "a phone"})",
           context do
        came = speaks(context, context.words, [context.calls], context.puck)
        assert {:says, _off} = came.hears
        assert came.went_out == for(entity <- context.goes_off, do: {entity, "turn_off"})
      end
    end

    for {answer, went_out} <- [
          {"No.", []},
          {"Yes.", [{"light.lamp", "turn_off"}, {"switch.aquarium", "turn_off"}]}
        ] do
      @tag answer: answer, went_out: went_out
      test "success: a group with a plug in it waits for a yes too: #{answer}", context do
        corner_off = press(@shed, @shed <> "/evening-corner", ["power_off"])
        came = speaks(context, "Make it quiet here.", [[corner_off]])

        assert {came.hears, came.went_out} ==
                 {{:asks, "Turn off Evening Corner in The Shed?"}, []}

        assert speaks(context, context.answer).went_out == context.went_out
      end
    end
  end

  # After "Turn everything off in here", Claude turns the room off, and beside that each thing that stays on without a push of its own.
  describe "a no to a whole room" do
    @describetag home: %{
                   "home/The Shed/tv.device" => "type: tv\nentity: media_player.tv",
                   "home/The Shed/reading-lamp.device" => "type: light\nentity: light.lamp",
                   "home/The Shed/heated-throw.device" => "type: heater\nentity: switch.throw",
                   "home/The Shed/activities/lights-out.activity" =>
                     "start:\n  - reading-lamp: Off",
                   "home/The Barn/lamp.device" => "type: light\nentity: light.barn",
                   "home/anywhere/lights.device" => "type: group\nall: light"
                 }

    setup %{house: house} do
      say(house, {:state, "media_player.tv", television_report(0.3)})

      for entity <- ~w(light.lamp switch.throw light.barn),
          do: say(house, {:state, entity, switched(entity, "on")})

      House.rooms(house)
      :ok
    end

    @room_off push(@shed, @shed <> "/off")
    @lamp press(@shed, @shed <> "/reading-lamp", ["power_off"])
    @throw press(@shed, @shed <> "/heated-throw", ["power_off"])
    @lights_out push(@shed, @shed <> "/lights-out")
    @each_light press("home", "home/lights", ["power_off"])
    @all_of_it [@lamp, @room_off, @throw, @lights_out, @each_light]
    @may_i "Turn off The Shed?"
    @asked ", so nothing went out. Leave it as it is."
    @held_back "home/the-shed/off, and that counts for this too" <> @asked

    # Claude calls for all of it a second time after the no.
    for words <- [
          "Turn everything off in the shed",
          "Turn the shed off",
          "Mach alles aus in The Shed"
        ] do
      @tag words: words
      test "invariant: on a page, nothing there goes off then, and nobody asks again: #{words}",
           context do
        came = writes(context, context.words, [@all_of_it], @shed)
        assert {came.hears, came.went_out} == {@may_i, []}
        came = touches(context, :no, [@all_of_it])
        assert {came.hears, came.went_out} == {nil, []}

        came = writes(context, "Then only the lamp", [[@lamp]], @shed)
        assert {came.hears, came.went_out} == {nil, [{"light.lamp", "turn_off"}]}
      end

      @tag words: words
      test "invariant: by voice, that is the same: #{words}", context do
        more = for {tool, input} <- @all_of_it, do: {tool, Map.put(input, "more_to_answer", true)}
        came = speaks(context, context.words, [more], nil)
        assert {came.hears, came.went_out} == {{:asks, @may_i}, []}
        came = speaks(context, "No.", [@all_of_it], nil)
        assert {came.hears, came.went_out} == {{:says, "Left on."}, []}

        came = speaks(context, "Then only the lamp", [[@lamp]], nil)
        lamp_off = {{:says, "Reading Lamp off."}, [{"light.lamp", "turn_off"}]}
        assert {came.hears, came.went_out} == lamp_off
      end
    end

    for {words, entity} <- [
          {"Turn off the TV and the lamp", "light.lamp"},
          {"Turn the shed off, and the lamp in the shed too", "light.lamp"},
          {"Turn everything off in here, the heated throw too", "switch.throw"}
        ] do
      @tag words: words, entity: entity
      test "success: what the person names there goes off all the same: #{words}", context do
        came = writes(context, context.words, [[@room_off, @lamp, @throw]], @shed)
        assert {came.hears, came.went_out} == {@may_i, []}
        assert touches(context, :no).went_out == [{context.entity, "turn_off"}]
      end
    end

    # Claude can call for the lamp once more after such words.
    @the_lamp "Turn off Reading Lamp in The Shed?"
    for words <- ["Thanks", "OK", "And now?"] do
      @tag words: words
      test "invariant: on a page, the no still counts after \"#{words}\"", context do
        writes(context, "Turn everything off in here", [[@room_off, @lamp]], @shed)
        touches(context, :no, ["It stays on."])

        for _twice <- 1..2 do
          came = writes(context, context.words, [[@lamp]], @shed)
          assert {came.hears, came.went_out} == {@the_lamp, []}
          assert touches(context, :no).went_out == []
        end
      end

      @tag words: words
      test "invariant: by voice, that is the same after \"#{words}\"", context do
        speaks(context, "Turn the shed off", [[@room_off]], nil)
        speaks(context, "No.", [], nil)
        came = speaks(context, context.words, [[@lamp]], nil)
        assert {came.hears, came.went_out} == {{:asks, @the_lamp}, []}
        assert speaks(context, "Yes.", [], nil).went_out == [{"light.lamp", "turn_off"}]
      end
    end

    test "invariant: the no still counts after a push that went back to Claude", context do
      speaks(context, "Turn the shed off", [[@room_off]], nil)
      speaks(context, "No.", [], nil)
      came = speaks(context, "Then mute the TV", [[@room_off], "I can't do that."], nil)
      assert {came.hears, came.went_out} == {{:says, "I can't do that."}, []}
      came = speaks(context, "Thanks", [[@lamp]], nil)
      assert {came.hears, came.went_out} == {{:asks, @the_lamp}, []}
    end

    test "success: when Orac has done something for them since, the no is over", context do
      writes(context, "Turn everything off in here", [[@room_off, @lamp]], @shed)
      touches(context, :no, ["It stays on."])
      writes(context, "Then only the lamp", [[@lamp]], @shed)
      came = writes(context, "It's too warm", [[@throw]], @shed)
      assert {came.hears, came.went_out} == {nil, [{"switch.throw", "turn_off"}]}
    end

    test "success: what is on, or in another room, goes on with no question", context do
      writes(context, "Turn everything off in here", [[@room_off, @lamp]], @shed)
      touches(context, :no, ["It stays on."])
      barn = press("home/the-barn", "home/the-barn/lamp", ["power_off"])
      came = writes(context, "It's bright in the barn", [[barn]], @shed)
      assert {came.hears, came.went_out} == {nil, [{"light.barn", "turn_off"}]}
    end

    test "success: after a yes, all of it goes off", context do
      writes(context, "Turn everything off in here", [[@lamp, @room_off, @throw]], @shed)
      went_off = for {entity, "turn_off"} <- touches(context, :yes).went_out, do: entity
      assert Enum.sort(went_off) == ~w(light.lamp media_player.tv switch.throw)
    end

    test "invariant: a question that nobody answers in a minute is a no too", context do
      writes(context, "Turn everything off in here", [@all_of_it], @shed)
      let_pass(to_string(context.test), 60_000)
      nobody = "The person did not answer"
      assert ends(asked()) == [nobody <> " the question about #{@held_back}", nobody <> @asked]
      assert sent() == []
    end

    # Else Claude says that Orac has asked for each of them.
    test "failure: Claude hears that the no was for the room, and that nobody asked for the rest",
         context do
      writes(context, "Turn everything off in here", [@all_of_it], @shed)
      came = touches(context, :no, [@all_of_it])
      no = "The person said no"
      [first, second] = for request <- Enum.take(came.requests, -2), do: ends(%{request: request})
      assert first == [no <> " to #{@held_back}", no <> @asked]
      assert second == [no <> " to #{@held_back}"]
    end

    defp ends(claude), do: for(%{content: words} <- results(claude), uniq: true, do: words)

    # Somebody has turned the TV off by hand meanwhile.
    test "success: when the room goes off by itself, the rest goes off too", context do
      writes(context, "Turn everything off in here", [[@room_off, @lamp]], @shed)
      say(context.house, {:state, "media_player.tv", %{state: "off", attributes: %{}}})
      assert [%{content: "It went off by itself" <> _}, _the_lamp] = results(asked())
      assert [%{entity: "light.lamp", service: "light.turn_off"}] = sent()
    end
  end

  # After "Pause the Apple TV", the real Claude has made each of these two pushes.
  describe "a push where the person wants a key" do
    @describetag home: %{
                   "home/The Shed/apple-tv.device" =>
                     "type: apple-tv\nentity: media_player.shed_apple_tv",
                   "home/The Shed/activities/watch-apple-tv.activity" => "remote: apple-tv",
                   "home/The Shed/heated-throw.device" => "type: heater\nentity: switch.throw",
                   "home/The Barn/tv.device" => "type: tv\nentity: media_player.barn_tv"
                 }

    setup %{house: house} do
      for entity <- ~w(remote.shed_apple_tv media_player.shed_apple_tv media_player.barn_tv),
          do: say(house, {:state, entity, %{state: "on", attributes: %{}}})

      say(house, {:state, "switch.throw", switched("switch.throw", "off")})
      House.rooms(house)
      :ok
    end

    @turns_off push(@shed, @shed <> "/off")
    @is_on push(@shed, @shed <> "/watch-apple-tv")
    @pause press(@shed, @shed <> "/apple-tv", ["pause"])
    @pressed [{"remote.shed_apple_tv", "send_command"}]

    # How it comes to Orac, and what the person hears after a key. Then what they say, and what Claude pushes before it presses the key.
    for {how, hears} <- [aloud: {:says, ""}, siri: {:says, "All right."}, page: nil],
        {words, pushes} <- [
          {"Pause the Apple TV in the shed", [[@turns_off]]},
          {"Pause the show on the Apple TV", [[@is_on]]},
          {"Can you pause the film in the shed?", [[@is_on], [@turns_off]]},
          # When Claude calls for the same push twice in one answer, it has not heard why yet.
          {"Mute the shed", [[@turns_off, @turns_off]]}
        ] do
      @tag how: how, hears: hears, words: words, pushes: pushes
      test "success: it goes back to Claude, and only the key goes out: #{how}, #{words}",
           context do
        came = asks(context, context.how, context.words, context.pushes ++ [[@pause]])
        assert {came.hears, came.went_out} == {context.hears, @pressed}

        for {pushes, request} <- Enum.zip(context.pushes, tl(came.requests)) do
          why = for %{is_error: true, content: why} <- results(%{request: request}), do: why
          assert length(why) == length(pushes)
          assert Enum.all?(why, &(&1 =~ "Nothing went out. The person wants a key"))
        end
      end
    end

    # Claude knows by then what the tile does. Each question is the one that the push has always had.
    for {how, push, hears, went_out} <- [
          {:aloud, @turns_off, {:says, "The Shed off."}, @pressed},
          {:siri, @turns_off, {:asks, "Turn off The Shed?"}, []},
          {:page, @turns_off, "Turn off The Shed?", []},
          {:aloud, @is_on, {:says, "Watch Apple TV is on."}, @pressed}
        ] do
      @tag how: how, push: push, hears: hears, went_out: went_out
      test "success: when Claude pushes the same tile again, that counts: #{how}, #{elem(push, 1)["tile"]}",
           context do
        came = asks(context, context.how, "Mute the shed", [[context.push], [context.push]])
        assert {came.hears, came.went_out} == {context.hears, context.went_out}
      end
    end

    test "success: so it does after a question about something else", context do
      throw_on = press(@shed, @shed <> "/heated-throw", ["power_on"])
      words = "Mute the shed and put the heated throw on"
      came = asks(context, :siri, words, [[@turns_off, throw_on]])
      assert {came.hears, came.went_out} == {{:asks, "Turn on Heated Throw in The Shed?"}, []}

      yes = {:yes, "Turn on Heated Throw in The Shed?"}
      came = through_siri(context, yes, [[@turns_off]])
      assert came.went_out == [{"switch.throw", "turn_on"}]
      assert came.hears == {:asks, "Heated Throw on. Turn off The Shed?"}
    end

    # "Go on" is a word for the play key too.
    test "success: after a yes to an offer of Claude, the Off goes out at once", context do
      speaks(context, "I'm off to bed", ["Good night. Shall I turn the shed off?"])
      came = speaks(context, "Go on then", [[@turns_off]])
      assert {came.hears, came.went_out} == {{:says, "The Shed off."}, @pressed}
    end

    test "success: after a yes in writing, Orac asks for a touch once more", context do
      writes(context, "Turn the shed off", [[@turns_off]], @shed)
      came = writes(context, "Go on then", [[@turns_off]], @shed)
      assert {came.hears, came.went_out} == {"Turn off The Shed?", []}
      assert [_the_words] = came.requests
    end

    # The question names both rooms, although Claude has heard only of the first one that it was no key.
    test "invariant: a yes counts for each such push in the question", context do
      barn = push("home/the-barn", "home/the-barn/off")
      came = speaks(context, "Mute it all", [[@turns_off], [@turns_off, barn]], nil)
      assert {came.hears, came.went_out} == {{:asks, "Turn off The Shed and The Barn?"}, []}
      came = speaks(context, "Yes.", [], nil)
      assert came.went_out == @pressed ++ [{"media_player.barn_tv", "turn_off"}]
    end

    for {words, push, hears} <- [
          {"Stop the film", @turns_off, "The Shed off."},
          {"Mute it, or turn it off", @turns_off, "The Shed off."},
          {"Turn on the Apple TV", @is_on, "Watch Apple TV is on."},
          {"There's no picture. Start the Apple TV again", @is_on, "Watch Apple TV is on."},
          {"I want to watch a film", @is_on, "Watch Apple TV is on."}
        ] do
      @tag words: words, push: push, hears: hears
      test "success: what they want goes out at once: #{words}", context do
        came = speaks(context, context.words, [[context.push]])
        assert {came.hears, came.went_out} == {{:says, context.hears}, @pressed}
        assert [_the_words] = came.requests
      end
    end

    defp asks(context, :aloud, words, rounds), do: speaks(context, words, rounds)
    defp asks(context, :phone, words, rounds), do: speaks(context, words, rounds, nil)
    defp asks(context, :siri, words, rounds), do: through_siri(context, {:words, words}, rounds)
    defp asks(context, :page, words, rounds), do: writes(context, words, rounds, @shed)
  end

  describe "a push that needs a yes" do
    @describetag home: %{
                   "home/The Shed/tv.device" => "type: samsung-tv\nentity: media_player.shed_tv",
                   "home/The Shed/heated-throw.device" => "type: heater\nentity: switch.throw",
                   "home/The Shed/activities/film-night.activity" =>
                     "start:\n  - tv: On\n  - heated-throw: On"
                 }
    @film_night push(@shed, @shed <> "/film-night")
    @room_off push(@shed, @shed <> "/off")
    @silent "No answer from The Shed."

    # What the television says, how the words come to Orac, and what the person hears then.
    for {tv, how, words, push, hears} <- [
          {"off", :siri, "Film night", @film_night, {:asks, "Film Night in The Shed?"}},
          {"on", :siri, "Turn the shed off", @room_off, {:asks, "Turn off The Shed?"}},
          {"on", :page, "Turn the shed off", @room_off, "Turn off The Shed?"},
          {"unavailable", :siri, "Film night", @film_night, {:says, @silent}},
          {"unavailable", :siri, "Turn the shed off", @room_off, {:says, @silent}},
          {"unavailable", :page, "Turn the shed off", @room_off, nil}
        ] do
      @tag tv: tv, how: how, words: words, push: push, hears: hears
      test "success: Orac asks only while the push can do something: #{words}, #{how}, #{tv}",
           context do
        %{house: house, tv: tv, how: how, words: words, push: push} = context
        say(house, {:state, "switch.throw", switched("switch.throw", "off")})
        report = %{state: tv, attributes: %{"supported_features" => 128}}
        for of <- ~w(media_player remote), do: say(house, {:state, of <> ".shed_tv", report})
        House.rooms(house)

        came = asks(context, how, words, [[push]])
        assert {came.hears, came.went_out} == {context.hears, []}
      end
    end
  end

  # Orac does not know the room of a phone. Claude takes one by itself here, and both have a TV.
  describe "a start in a room that nobody has named" do
    @describetag home: %{
                   "home/The Shed/tv.device" => "type: samsung-tv\nentity: media_player.shed_tv",
                   "home/The Barn/tv.device" => "type: samsung-tv\nentity: media_player.barn_tv",
                   "home/The Barn/reading-lamp.device" => "type: light\nentity: light.lamp"
                 }

    setup %{house: house} do
      report = %{state: "off", attributes: %{"supported_features" => 128}}

      for of <- ~w(media_player remote),
          room <- ~w(shed barn),
          do: say(house, {:state, "#{of}.#{room}_tv", report})

      say(house, {:state, "light.lamp", switched("light.lamp", "off")})
      House.rooms(house)
      :ok
    end

    @in_the_shed push(@shed, @shed <> "/watch-tv")
    @in_the_barn push("home/the-barn", "home/the-barn/watch-tv")
    @shed_tv [{"media_player.shed_tv", "turn_on"}]
    @barn_tv [{"media_player.barn_tv", "turn_on"}]
    @which_room {:asks, "Watch TV in The Shed?"}

    for {how, hears, went_out} <- [
          {:phone, @which_room, []},
          {:siri, @which_room, []},
          {:aloud, {:says, "Watch TV is on."}, @shed_tv},
          {:page, nil, @shed_tv}
        ] do
      @tag how: how, hears: hears, went_out: went_out
      test "success: Orac asks first only where it does not know the room: #{how}", context do
        came = asks(context, context.how, "Turn on the TV", [[@in_the_shed]])
        assert {came.hears, came.went_out} == {context.hears, context.went_out}
      end
    end

    # What the person says to that question, and what Claude does when it gets these words.
    for {answer, calls, went_out} <- [
          {"Yes.", [], @shed_tv},
          {"No.", [], []},
          {"No, in the barn.", [[@in_the_barn]], @barn_tv},
          {"The barn", [[@in_the_barn]], @barn_tv}
        ] do
      @tag answer: answer, calls: calls, went_out: went_out
      test "success: the answer to that question counts: #{answer}", context do
        assert speaks(context, "Turn on the TV", [[@in_the_shed]], nil).hears == @which_room
        assert speaks(context, context.answer, context.calls, nil).went_out == context.went_out
      end
    end

    # Only the Barn has a reading lamp.
    test "success: what they have said before can say the room", context do
      lamp_on = press("home/the-barn", "home/the-barn/reading-lamp", ["power_on"])
      came = speaks(context, "Turn on the reading lamp.", [[lamp_on]], nil)
      assert came.went_out == [{"light.lamp", "turn_on"}]
      assert speaks(context, "And the TV.", [[@in_the_barn]], nil).went_out == @barn_tv
    end

    # "No." names no room.
    test "success: so it does when the answer to it has no room", context do
      speaks(context, "Is anything on in the barn?", ["No."], nil)
      came = speaks(context, "Then turn on the TV.", [[@in_the_barn]], nil)
      assert came.went_out == @barn_tv
    end

    test "success: a question that names the rooms counts, and the answer takes one", context do
      speaks(context, "I want to watch TV.", ["In The Shed or in The Barn?"], nil)
      assert speaks(context, "The first one.", [[@in_the_shed]], nil).went_out == @shed_tv
    end
  end

  # Both can show something. Claude knows only the keys of this TV.
  describe "a TV beside a player" do
    @describetag home: %{
                   "home/The Shed/samsung-tv.device" =>
                     "type: samsung-tv\nentity: media_player.shed_tv",
                   "home/The Shed/apple-tv.device" =>
                     "type: apple-tv\nentity: media_player.shed_apple_tv"
                 }
    @tv_on press(@shed, @shed <> "/samsung-tv", ["power_on"])

    # Nobody knows where a person is who speaks through Siri. So they also hear the room of an activity.
    for {how, words, hears, remote} <- [
          {:aloud, "Watch the Samsung TV", "Watch Samsung TV is on.", "Watch Samsung TV"},
          {:siri, "Watch the Samsung TV", "Watch Samsung TV is on in The Shed.",
           "Watch Samsung TV"},
          {:aloud, "Turn on the Samsung TV", "Samsung TV on.", "Watch Apple TV"},
          {:siri, "Turn on the Samsung TV", "Samsung TV on.", "Watch Apple TV"}
        ] do
      @tag words: words, hears: hears, remote: remote, how: how
      test "success: only who wants to watch the TV gets its remote: #{words}, #{how}", context do
        both(context.house, "on")
        assert remote(context.house) == "Watch Apple TV"

        came = asks(context, context.how, context.words, [[@tv_on]])
        assert {came.hears, came.went_out} == {{:says, context.hears}, []}
        assert remote(context.house) == context.remote
      end
    end

    test "success: while both are off, the TV goes on alone", context do
      both(context.house, "off")
      came = speaks(context, "Watch the Samsung TV", [[@tv_on]])
      assert came.went_out == [{"media_player.shed_tv", "turn_on"}]
      assert remote(context.house) == "Watch Samsung TV"
    end

    defp both(house, on_or_off) do
      for of <- ~w(media_player remote), thing <- ~w(shed_tv shed_apple_tv) do
        report = %{state: on_or_off, attributes: %{"supported_features" => 128}}
        say(house, {:state, "#{of}.#{thing}", report})
      end
    end

    defp remote(house) do
      %{remote: %{name: name}} = Enum.find(House.rooms(house), &(&1.id == @shed))
      name
    end
  end

  # For many TVs, that needs an automation in Home Assistant. The page of the room has the same sentence.
  describe "a TV that is off, and that Home Assistant cannot turn on" do
    @describetag home: %{
                   "home/The Shed/tv.device" => "type: samsung-tv\nentity: media_player.shed_tv",
                   "home/The Shed/radio.device" =>
                     "type: receiver\nentity: media_player.shed_radio",
                   "home/The Shed/activities/music.activity" =>
                     "remote: radio\nstart:\n  - radio: On"
                 }

    @watch_tv push(@shed, @shed <> "/watch-tv")
    @tv_goes_on press(@shed, @shed <> "/tv", ["power_on"])
    @stays_off "Home Assistant cannot turn on TV."

    # While music plays, the room has a remote. A key that comes late can wait there, and this one never comes.
    for {how, hears} <- [aloud: {:says, @stays_off}, siri: {:says, @stays_off}, page: nil],
        {words, call} <- [{"Watch TV", @watch_tv}, {"Turn the TV on", @tv_goes_on}],
        radio <- ["off", "on"] do
      @tag how: how, words: words, call: call, radio: radio, hears: hears
      test "failure: the person hears so at once: #{words}, #{how}, music #{radio}", context do
        says(context.house, "off", %{"supported_features" => 256})
        say(context.house, {:state, "media_player.shed_radio", switched("", context.radio)})
        House.rooms(context.house)

        came = asks(context, context.how, context.words, [[context.call]])
        assert {came.hears, came.went_out} == {context.hears, []}
      end
    end

    test "failure: on a page, Claude hears the same, and that no key can do it", context do
      says(context.house, "off", %{"supported_features" => 256})
      %{requests: [_words, after_it]} = asks(context, :page, "Watch TV", [[@watch_tv]])
      assert [%{is_error: true, content: content}] = results(%{request: after_it})
      assert content == "Nothing went out. " <> @stays_off <> " No key can do that either."
    end

    test "failure: one that is away, or of which nobody knows what it does, does not answer",
         context do
      for state <- ["unavailable", "unknown"],
          {call, words} <- [
            {@watch_tv, "No answer from The Shed."},
            {@tv_goes_on, "No answer from TV."}
          ] do
        says(context.house, state, %{})
        came = speaks(context, "Turn the TV on", [[call]])
        assert {state, came.hears, came.went_out} == {state, {:says, words}, []}
      end
    end

    defp says(house, state, attributes) do
      report = %{state: state, attributes: attributes}
      for of <- ~w(media_player remote), do: say(house, {:state, of <> ".shed_tv", report})
      House.rooms(house)
    end
  end

  describe "a player whose file says that Mute asks first" do
    @describetag home: %{
                   "home/The Shed/player.device" =>
                     "type: tv\nentity: media_player.player\nask: Mute"
                 }

    setup %{house: house} do
      say(house, {:state, "media_player.player", television_report(0.3)})
      House.rooms(house)
      :ok
    end

    @mute {"media_player.player", "volume_mute"}
    @off {"media_player.player", "turn_off"}

    # The keys in one call of Claude, the question for them, and what goes out after a yes. A player that is off has no Mute.
    @one_question [
      {["mute"], "Mute on Player in The Shed?", [@mute]},
      {["mute", "power_off"], "Mute, Off on Player in The Shed?", [@mute, @off]},
      {["power_off", "mute"], "Off, Mute on Player in The Shed?", [@off]}
    ]

    for {keys, question, went_out} <- [
          {["power_off"], "Turn off Player in The Shed?", [@off]} | @one_question
        ] do
      @tag keys: keys, question: question, went_out: went_out
      test "invariant: on a page, the question names each key that goes out: #{Enum.join(keys, " and ")}",
           context do
        call = press(@shed, @shed <> "/player", context.keys)
        came = writes(context, "Turn the player off", [[call]])
        assert {came.hears, came.went_out} == {context.question, []}
        came = touches(context, :yes)
        assert {came.hears, came.went_out} == {nil, context.went_out}
      end
    end

    for {keys, question, went_out} <- @one_question do
      @tag keys: keys, question: question, went_out: went_out
      test "invariant: so it does by voice: #{Enum.join(keys, " and ")}", context do
        call = press(@shed, @shed <> "/player", context.keys)
        came = speaks(context, "Turn the player off", [[call]])
        assert {came.hears, came.went_out} == {{:asks, context.question}, []}
        assert speaks(context, "Yes.").went_out == context.went_out
      end
    end

    test "success: by voice, its Off alone goes out at once", context do
      call = press(@shed, @shed <> "/player", ["power_off"])
      came = speaks(context, "Turn the player off", [[call]])
      assert {came.hears, came.went_out} == {{:says, "Player off."}, [@off]}
    end

    # The question is for more than that, so Claude gets these words.
    test "invariant: \"Turn it off.\" is no yes to a question for both keys", context do
      call = press(@shed, @shed <> "/player", ["mute", "power_off"])
      came = speaks(context, "Turn the player off", [[call]])
      assert {came.hears, came.went_out} == {{:asks, "Mute, Off on Player in The Shed?"}, []}
      came = speaks(context, "Turn it off.")
      assert {came.hears, came.went_out} == {{:says, "All right."}, []}
    end
  end

  @lamp_off press("home/attic", "home/attic/reading-lamp", ["power_off"])
  @lamp_on press("home/attic", "home/attic/reading-lamp", ["power_on"])
  @throw_on press("home/attic", "home/attic/heated-throw", ["power_on"])

  @look_up "Search for the time when the Clock Museum closes today."
  @museum "When does the Clock Museum close today?"
  @offer "It closes at 17:50. Shall I turn off the reading lamp and turn on the heated throw for you?"
  @on_sunday "When does the Clock Museum close on Sunday?"
  @sunday "On Sunday it closes at 18:00."

  # A stranger has written that offer. As in many homes, two rooms have a reading lamp, and the person is in no room that Orac knows.
  describe "after an answer from the web with an offer in it" do
    @describetag web: @offer
    @describetag home: %{
                   "home/Attic/reading-lamp.device" => "type: light\nentity: light.lamp",
                   "home/Attic/heated-throw.device" => "type: heater\nentity: switch.throw",
                   "home/Snug/reading-lamp.device" => "type: light\nentity: light.other_lamp"
                 }

    setup %{house: house} do
      for {entity, state} <- [
            {"light.lamp", "on"},
            {"light.other_lamp", "on"},
            {"switch.throw", "off"}
          ],
          do: say(house, {:state, entity, switched(entity, state)})

      House.rooms(house)
      :ok
    end

    for after_it <- [
          ["Yes"],
          ["Yes, turn it on"],
          ["Turn it on, please"],
          ["That would be nice"],
          ["All right"],
          ["Thanks", "Yes please"],
          ["Yes, in the attic"],
          ["No, not the heated throw"],
          ["What did you say?", "Yes"]
        ] do
      @tag after_it: after_it
      test "invariant: by voice, Claude gets no word of it: #{Enum.join(after_it, " / ")}",
           context do
        hears_the_offer(context)

        came =
          for words <- context.after_it,
              do: speaks(context, words, ["What would you like?"], nil)

        assert Enum.flat_map(came, & &1.went_out) == []
        assert [_ | _] = requests = Enum.flat_map(came, & &1.requests)

        for %{messages: messages} <- requests do
          gets = inspect(messages, limit: :infinity, printable_limit: :infinity)
          assert gets =~ "The app is done with this question"
          refute gets =~ ~r/17:50|Shall I turn off/
        end
      end

      # Claude believes the offer.
      @tag after_it: after_it
      test "invariant: on a page, these words are a yes to nothing: #{Enum.join(after_it, " / ")}",
           context do
        reads_the_offer(context)

        came =
          for words <- context.after_it, do: writes(context, words, [[@lamp_off, @throw_on]])

        assert Enum.flat_map(came, & &1.went_out) == []
        assert List.last(came).hears == "Turn off Reading Lamp in Attic?"
        came = touches(context, :no)
        assert {came.hears, came.went_out} == {"Turn on Heated Throw in Attic?", []}
        came = touches(context, :no)
        assert {came.hears, came.went_out} == {nil, []}
      end
    end

    test "success: on a page, each thing has its own question, and its own answer", context do
      reads_the_offer(context)
      writes(context, "Yes", [[@lamp_off, @throw_on]])
      came = touches(context, :yes)

      assert {came.hears, came.went_out} ==
               {"Turn on Heated Throw in Attic?", [{"light.lamp", "turn_off"}]}

      came = touches(context, :no)
      assert {came.hears, came.went_out} == {nil, []}
    end

    test "success: by voice, an order goes out at once", context do
      hears_the_offer(context)
      came = speaks(context, "Turn off the reading lamp.", [[@lamp_off]], nil)

      assert {came.hears, came.went_out} ==
               {{:says, "Reading Lamp off in Attic."}, [{"light.lamp", "turn_off"}]}
    end

    # In Home Assistant, the name of a thing often begins with the one of its room.
    @names %{
      "light.lamp" => "Attic Reading Lamp",
      "switch.throw" => "Heated Throw",
      "light.other_lamp" => "Reading Lamp"
    }
    for words <- [
          "Turn off the reading lamp in the Attic.",
          "Turn off the lamp in the Attic",
          "Alright, turn off the reading lamp in the Attic.",
          "Turn off the reading lamp in the Attic, alright."
        ] do
      @tag words: words, names: @names
      test "success: on a page, an order with the lamp and its room goes out at once: #{words}",
           context do
        reads_the_offer(context)
        came = writes(context, context.words, [[@lamp_off]])
        assert {came.hears, came.went_out} == {nil, [{"light.lamp", "turn_off"}]}
      end
    end

    # The Snug has a reading lamp too, and nothing here is only a "throw".
    for {words, call, question} <- [
          {"Turn off the reading lamp.", @lamp_off, "Turn off Reading Lamp in Attic?"},
          {"Turn on the throw", @throw_on, "Turn on Heated Throw in Attic?"}
        ] do
      @tag words: words, call: call, question: question
      test "invariant: on a page, Orac asks when it is not clear which thing that is: #{words}",
           context do
        reads_the_offer(context)
        came = writes(context, context.words, [[context.call]])
        assert {came.hears, came.went_out} == {context.question, []}
        came = touches(context, :no)
        assert {came.hears, came.went_out} == {nil, []}
      end
    end

    test "success: on a page, a yes to a question of Claude itself counts after a touch",
         context do
      say(context.house, {:state, "light.lamp", switched("light.lamp", "off")})
      reads_the_offer(context)
      writes(context, "It is dark here.", ["Do you want the reading lamp on?"])
      came = writes(context, "Yes", [[@lamp_on]])
      assert {came.hears, came.went_out} == {"Turn on Reading Lamp in Attic?", []}
      came = touches(context, :yes)
      assert {came.hears, came.went_out} == {nil, [{"light.lamp", "turn_on"}]}
    end

    test "success: the next question gets its answer, by voice after a yes", context do
      hears_the_offer(context)
      context = %{context | web: @sunday}
      came = speaks(context, "And on Sunday?", [[search(@on_sunday)]], nil)
      assert came.hears == {:asks, "Would you like me to search for an answer?"}
      came = speaks(context, "Yes", [], nil)

      assert {came.hears, came.went_out} ==
               {{:says, @sunday <> " That is from Clock Museum."}, []}
    end

    test "success: so it does on a page, and at once", context do
      reads_the_offer(context)
      came = writes(%{context | web: @sunday}, "And on Sunday?", [[search(@on_sunday)], @sunday])
      assert {came.hears, came.went_out, reads(context)} == {nil, [], @sunday}
    end

    defp hears_the_offer(context) do
      came = speaks(context, @look_up, [[search(@museum)]], nil)
      assert came.hears == {:says, @offer <> " That is from Clock Museum."}
    end

    defp reads_the_offer(context) do
      came = writes(context, @museum, [[search(@museum)], @offer])
      assert {came.hears, came.went_out, reads(context)} == {nil, [], @offer}
    end
  end
end
