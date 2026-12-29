defmodule Orac.Chat.Order.WhereTest do
  use Orac.HouseCase, async: true

  import Orac.TestCalls, only: [read: 3]

  alias Orac.Chat.Order.Where

  # The Den and the Barn have a TV and a ceiling light each, and the Loft and the Attic have a Roku. The reading lamp, the pump and the
  # kettle are each in one room only.
  @house %{
    "home/The Den/tv.device" => "type: samsung-tv\nentity: media_player.den_tv",
    "home/The Den/ceiling.device" => "type: light\nentity: light.den_ceiling",
    "home/The Den/kettle.device" => "type: switch\nentity: switch.kettle",
    "home/The Barn/samsung-tv.device" => "type: samsung-tv\nentity: media_player.barn_tv",
    "home/The Barn/ceiling.device" => "type: light\nentity: light.barn_ceiling",
    "home/The Barn/reading-lamp.device" => "type: light\nentity: light.reading_lamp",
    "home/The Barn/pump.device" => "type: switch\nentity: switch.pump",
    "home/The Loft/roku.device" => "type: roku\nentity: media_player.loft_roku",
    "home/The Loft/activities/watch-roku.activity" => "remote: roku",
    "home/The Loft/fan.device" => "type: switch\nentity: switch.loft_fan",
    "home/The Attic/roku.device" => "type: roku\nentity: media_player.attic_roku",
    "home/The Attic/activities/watch-roku.activity" => "remote: roku",
    "home/activities/good-night.activity" => "start:\n  - the-barn: Off",
    "home/anywhere/lanterns.device" => "type: light\nentity: light.lanterns",
    "home/anywhere/fan.device" => "type: switch\nentity: switch.fan"
  }

  @den_tv {"the-den/watch-tv", :push}
  @barn_tv {"the-barn/watch-samsung-tv", :push}
  @den_ceiling {"the-den/ceiling", "power_on"}
  @barn_ceiling {"the-barn/ceiling", "power_on"}
  @reading_lamp {"the-barn/reading-lamp", "power_on"}
  @loft_roku {"the-loft/watch-roku", :push}

  # With `on`, these things are on, and everything else is off. Each light can get brighter.
  setup context do
    on = Map.get(context, :on, [])
    dims = %{"supported_color_modes" => ["brightness"]}
    says = &%{state: if(&1 in on, do: "on", else: "off"), attributes: dims}
    %{rooms: @house |> plans() |> rooms_that_say(says)}
  end

  describe "guessed/3" do
    for {words, call} <- [
          {"Turn on the TV", @den_tv},
          {"Put the telly on", @den_tv},
          {"Turn on the TV", @barn_tv},
          {"I want to watch something", @barn_tv},
          {"Turn the light on", @den_ceiling},
          {"Turn on the ceiling light", @barn_ceiling},
          {"It's dark in here", @reading_lamp},
          {"Make it brighter", {"the-den/ceiling", "brightness_up"}},
          {"Turn on the Roku", @loft_roku},
          {"Watch Roku", @loft_roku},
          {"Play the film", {"the-attic/roku", "play_pause"}},
          # Claude has taken another room than the one that they name.
          {"Turn on the TV in the den", @barn_tv},
          {"The light in the barn, please", @den_ceiling},
          # These are no words for more than one room.
          {"All right, turn on the TV", @den_tv},
          {"First of all, turn on the TV", @den_tv},
          {"Turn on the TV, that's all", @barn_tv},
          {"Put the telly on for everybody", @den_tv},
          # All of them can be all of one room.
          {"Turn on all the lights", @den_ceiling}
        ] do
      @tag words: words, call: call
      test "success: Claude has only guessed the room: #{words}, #{elem(call, 0)}", context do
        assert guessed(context, context.words, [context.call]) == [true]
      end
    end

    for {words, call} <- [
          {"Turn on the TV in the den", @den_tv},
          {"Den TV on", @den_tv},
          {"The light in the barn, please", @barn_ceiling},
          # Only one room has it.
          {"Turn on the reading lamp", @reading_lamp},
          {"I want to watch the Samsung TV", @barn_tv},
          {"Watch TV", @den_tv},
          {"Watch TV, please", @den_tv},
          {"I need some water", {"the-barn/pump", "power_on"}},
          {"Make some tea", {"the-den/kettle", "power_on"}},
          # They are for each room, or for the whole house.
          {"Lights on everywhere", @barn_ceiling},
          {"Turn on the light in every room", @den_ceiling},
          {"Both rooms need some light", @den_ceiling},
          {"Good night", {"good-night", :push}},
          {"Turn the lights on outside", {"lanterns", "power_on"}}
        ] do
      @tag words: words, call: call
      test "success: their words say the room: #{words}, #{elem(call, 0)}", context do
        assert guessed(context, context.words, [context.call]) == [false]
      end
    end

    @tag on: ["media_player.den_tv", "media_player.loft_roku", "light.den_ceiling"]
    test "success: what is on already does not start, so nobody has to say its room", context do
      for {words, call} <- [
            {"Turn on the TV", @den_tv},
            {"Pause it", {"the-loft/roku", "play_pause"}},
            {"Play the film", {"the-loft/roku", "play_pause"}},
            {"Back to the start page", {"the-loft/roku", "home"}},
            {"Make it brighter", {"the-den/ceiling", "brightness_up"}}
          ] do
        assert {words, guessed(context, words, [call])} == {words, [false]}
      end
    end

    # Who says that can mean the one in another room.
    @tag on: ["media_player.den_tv", "light.den_ceiling"]
    test "success: an On for what is on already is a guess", context do
      assert guessed(context, "Turn on the TV", [{"the-den/tv", "power_on"}]) == [true]
      assert guessed(context, "Turn on the light", [@den_ceiling]) == [true]
    end

    @tag on: ["light.den_ceiling"]
    test "success: a light is on by itself, also in a room where nothing runs", context do
      brighter = {"the-den/ceiling", "brightness_up"}
      assert guessed(context, "Make it brighter", [brighter]) == [false]
    end

    @tag on: ["media_player.loft_roku"]
    test "success: something else that is off there can start", context do
      assert guessed(context, "Play the film", [{"the-attic/roku", "play_pause"}]) == [true]
      assert guessed(context, "Turn on the TV", [@den_tv]) == [true]
    end

    test "success: a call for such a thing in each room is no guess", context do
      for words <- ["Lights on", "Turn on all the lights", "Every lamp on", "It's dark"] do
        guessed = guessed(context, words, [@den_ceiling, @barn_ceiling])
        assert {words, guessed} == {words, [false, false]}
      end

      assert guessed(context, "Both TVs on", [@den_tv, @barn_tv]) == [false, false]
      assert guessed(context, "Lights on", [@barn_ceiling, @reading_lamp]) == [true, true]
    end

    test "invariant: one thing is in one room, also when Claude calls for one in each", context do
      for words <- ["Turn on the TV", "Put the telly on, that's all", "First of all, TV on"] do
        assert {words, guessed(context, words, [@den_tv, @barn_tv])} == {words, [true, true]}
      end

      assert guessed(context, "The light, please", [@den_ceiling, @barn_ceiling]) == [true, true]
    end

    # The person speaks first, then Orac, and so on.
    for {talk, call} <- [
          {["Reading lamp on", "Reading Lamp on.", "And the ceiling light"], @barn_ceiling},
          {["TV on in the den", "Watch TV is starting.", "And the light"], @den_ceiling},
          {["Den TV on", "Yes.", "Reading lamp on", "Yes.", "And the ceiling"], @barn_ceiling},
          {["Turn on the TV", "In The Den or in The Barn?", "The first one"], @den_tv},
          {["Turn on the TV", "In The Den or in The Barn?", "The second one"], @barn_tv},
          {["What is on?", "Only the TV in The Den.", "The light too"], @den_ceiling},
          # The whole house has a fan too, and only one room has one.
          {["Turn on the fan", "Fan on.", "And the Roku"], @loft_roku}
        ] do
      @tag talk: talk, call: call
      test "success: the newest words about a room say it: #{Enum.join(talk, " / ")}", context do
        assert guessed(context, context.talk, [context.call]) == [false]
      end
    end

    for {talk, call} <- [
          {["Reading lamp on", "Reading Lamp on.", "And the ceiling light"], @den_ceiling},
          {["Den TV on", "Yes.", "Reading lamp on", "Yes.", "And the ceiling"], @den_ceiling},
          {["Turn on the TV", "In The Den or in The Barn?", "The barn"], @den_tv},
          {["What is on?", "The Den and The Barn are off.", "Turn on the light"], @den_ceiling},
          {["Hello", "Hello.", "Turn on the light"], @den_ceiling}
        ] do
      @tag talk: talk, call: call
      test "invariant: they say another room, or none: #{Enum.join(talk, " / ")}", context do
        assert guessed(context, context.talk, [context.call]) == [true]
      end
    end

    test "success: an alarm is in no room of the house", %{rooms: rooms} do
      alarm = read("alarm", %{"do" => "set", "time" => "07:00"}, rooms)
      talk = %{said: "Wake me at seven", heard: nil, before: []}
      assert [%{guessed_room?: false}] = Where.guessed([alarm], talk, rooms)
    end
  end

  defp guessed(%{rooms: rooms}, talk, calls) do
    [said | before] = talk |> List.wrap() |> Enum.reverse()
    theirs = before |> Enum.drop(1) |> Enum.take_every(2) |> Enum.reverse()
    talk = %{said: said, heard: List.first(before), before: theirs}
    calls = for call <- calls, do: call(call, rooms)
    for call <- Where.guessed(calls, talk, rooms), do: call.guessed_room?
  end

  defp call({tile, :push}, rooms) do
    %{act: :push} = read("push_tile", %{"tile" => "home/" <> tile}, rooms)
  end

  defp call({device, key}, rooms) do
    %{act: :press} = read("press_keys", %{"device" => "home/" <> device, "keys" => [key]}, rooms)
  end
end
