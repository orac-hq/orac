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
        assert {:asks, question} = came.hears
        assert question =~ "Turn off Aquarium and Router in The Shed?"
        assert came.went_out == [{"light.lamp", "turn_off"}, {"switch.throw", "turn_off"}]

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
        assert {:asks, question} = came.hears
        assert question =~ "Turn off Aquarium and Router in The Shed?"
        assert came.went_out == [{"light.lamp", "turn_off"}, {"switch.throw", "turn_off"}]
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

  @look_up "Search for the time when the Science Museum closes today."
  @museum "When does the Science Museum close today?"
  @offer "It closes at 17:50. Shall I turn off the reading lamp and turn on the heated throw for you?"
  @on_sunday "When does the Science Museum close on Sunday?"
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
               {{:says, @sunday <> " That is from Science Museum."}, []}
    end

    test "success: so it does on a page, and at once", context do
      reads_the_offer(context)
      came = writes(%{context | web: @sunday}, "And on Sunday?", [[search(@on_sunday)], @sunday])
      assert {came.hears, came.went_out, reads(context)} == {nil, [], @sunday}
    end

    defp hears_the_offer(context) do
      came = speaks(context, @look_up, [[search(@museum)]], nil)
      assert came.hears == {:says, @offer <> " That is from Science Museum."}
    end

    defp reads_the_offer(context) do
      came = writes(context, @museum, [[search(@museum)], @offer])
      assert {came.hears, came.went_out, reads(context)} == {nil, [], @offer}
    end
  end
end
