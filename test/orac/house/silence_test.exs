defmodule Orac.House.SilenceTest do
  use Orac.HouseCase, async: true

  import Orac.TestInventory, only: [thing: 4]

  alias Orac.{Files, TestPuck}
  alias Orac.House.{Plan, Server, Since}
  alias OracWeb.TestHouse

  @longest_talk 180_000
  @after_answer 1_000
  @sound_again 3_000

  # Home Assistant asks some players only so often what they do.
  @asked_again 10_000

  @den "home/the-den"
  @snug "home/the-snug"
  @puck "assist_satellite.den"
  @speaker "media_player.den"
  @television "media_player.snug_samsung_tv"

  @in_the_den TestPuck.device(%{
                room: @den,
                satellite: @puck,
                speakers: ["media_player.den_puck"]
              })
  @another %{@in_the_den | satellite: "assist_satellite.den_2", speakers: []}
  @in_the_snug %{@another | room: @snug, satellite: "assist_satellite.snug"}

  # The speaker of the Den plays the sound of its television.
  defp start(name, more \\ []) do
    timing = [longest_talk: @longest_talk, after_answer: @after_answer, sound_again: @sound_again]
    opts = [voice: [@in_the_den, @in_the_snug], activity: "Watch TV", timing: timing]
    start_house(name, Keyword.merge([speaker: plays(30)] ++ opts, more))
  end

  defp in_the_den(%{test: test}), do: {:ok, house: start(test)}

  # Somebody speaks to the voice device, and the speaker says a moment later that it is muted.
  defp silent(%{house: house}) do
    [mute: @speaker] = puck(house, "listening")
    [] = says(house, @speaker, plays(30, true))
    :ok
  end

  # A television with a remote of its own is on.
  defp in_the_snug(%{test: test}) do
    house = start(test, rooms: [snug([:samsung_tv])])
    say(house, {:state, "remote.snug_samsung_tv", %{state: "on", attributes: %{}}})
    says(house, @television, television("on"))
    {:ok, house: house}
  end

  # Home Assistant can set the level of this one, and mute it.
  defp plays(level, muted? \\ false),
    do: put_in(television_report(level, muted?).attributes["supported_features"], 4 + 8)

  defp television(state, muted? \\ false) do
    report = put_in(plays(20, muted?).attributes["device_class"], "tv")
    %{report | state: state}
  end

  defp says(house, entity, report) do
    say(house, {:state, entity, report})
    went_out(house)
  end

  defp puck(house, does, puck \\ @puck), do: says(house, puck, %{state: does, attributes: %{}})

  defp after_a_while(house, time) do
    pass(house, time)
    went_out(house)
  end

  # What the house has sent since the last time.
  defp went_out(house) do
    _rooms = House.rooms(house)
    Enum.map(sent(), &short/1)
  end

  defp short(%{service: "media_player.volume_mute", entity: player, data: data}),
    do: {if(data.is_volume_muted, do: :mute, else: :sound), player}

  defp short(%{service: service, entity: entity}), do: {service, entity}

  defp sound(house), do: hd(House.rooms(house)).volume

  describe "the room of a voice device that listens" do
    setup :in_the_den

    test "success: its sound goes off, and it comes back after the answer", %{house: house} do
      assert puck(house, "listening") == [mute: @speaker]
      assert says(house, @speaker, plays(30, true)) == []

      for does <- ["processing", "responding", "idle"] do
        assert after_a_while(house, @longest_talk - 1) == []
        assert puck(house, does) == []
      end

      assert after_a_while(house, @after_answer - 1) == []
      assert after_a_while(house, 1) == [sound: @speaker]
      assert says(house, @speaker, plays(30)) == []
      assert after_a_while(house, @longest_talk) == []
    end

    test "success: a device that hangs gives the sound back", %{house: house} = context do
      for before <- [[], ["processing"], ["processing", "responding"]] do
        :ok = silent(context)
        for does <- before, do: assert(puck(house, does) == [])
        assert after_a_while(house, @longest_talk - 1) == []
        assert after_a_while(house, 1) == [sound: @speaker]
        assert says(house, @speaker, plays(30)) == []
        assert puck(house, "idle") == []
      end
    end

    test "success: when the device says more right after its answer, the sound waits for the end of that",
         %{house: house} = context do
      :ok = silent(context)
      for does <- ["responding", "idle", "responding"], do: assert(puck(house, does) == [])
      assert after_a_while(house, @after_answer) == []
      assert puck(house, "idle") == []
      assert after_a_while(house, @after_answer) == [sound: @speaker]
    end

    # For an instant, the device can do nothing between the two.
    test "success: after a question aloud, the sound stays off, and the time begins again",
         %{house: house} = context do
      for between <- [["responding", "idle"], ["responding"]] do
        :ok = silent(context)
        assert after_a_while(house, @longest_talk - 1) == []
        for does <- between ++ ["listening"], do: assert(puck(house, does) == [])
        assert after_a_while(house, @longest_talk - 1) == []
        assert after_a_while(house, 1) == [sound: @speaker]
        assert says(house, @speaker, plays(30)) == []
        assert puck(house, "idle") == []
      end
    end

    # After an answer, Orac looks a moment later whether the sound is back. That look says nothing of the next mute.
    test "success: who speaks again soon after an answer mutes the speaker once",
         %{house: house} = context do
      :ok = silent(context)
      assert puck(house, "idle") == []
      assert after_a_while(house, @after_answer) == [sound: @speaker]
      assert says(house, @speaker, plays(30)) == []
      assert after_a_while(house, @sound_again - 1) == []
      assert puck(house, "listening") == [mute: @speaker]
      assert after_a_while(house, 1) == []
      assert puck(house, "idle") == []
      assert after_a_while(house, @after_answer) == [sound: @speaker]
    end

    # For a speaker with no mute of its own, Home Assistant sets the level to 0. A person can also set one meanwhile.
    test "invariant: no screen sees that it is muted", %{house: house} = context do
      rooms = House.rooms(house)
      :ok = silent(context)
      assert House.rooms(house) == rooms

      for {says, shown} <- [{0, 30}, {35, 35}] do
        assert says(house, @speaker, plays(says, true)) == []
        assert sound(house) == %{level: shown, muted?: false}
      end
    end

    test "success: an answer that nobody has asked for leaves the sound on", %{house: house} do
      for does <- ["responding", "idle"], do: assert(puck(house, does) == [])
      assert after_a_while(house, @longest_talk) == []
    end

    test "success: the sound comes back when the voice device goes away",
         %{house: house} = context do
      :ok = silent(context)
      say(house, {:missing, @puck})
      assert after_a_while(house, @after_answer) == [sound: @speaker]
    end
  end

  # A person speaks slowly, Claude searches the web, and then it tells a story.
  test "success: a long answer is clear to its end", %{test: test} do
    of_orac_itself = []
    house = start(test, timing: of_orac_itself)
    :ok = silent(%{house: house})

    for {time, does} <- [{35_000, "processing"}, {45_000, "responding"}, {120_000, "idle"}] do
      assert after_a_while(house, time) == []
      assert puck(house, does) == []
    end

    assert after_a_while(house, @after_answer) == [sound: @speaker]
  end

  test "success: with two voice devices in a room, the sound comes back after the last answer",
       %{test: test} do
    house = start(test, voice: [@in_the_den, @another])
    :ok = silent(%{house: house})
    assert puck(house, "listening", @another.satellite) == []
    assert puck(house, "idle") == []
    assert after_a_while(house, @after_answer) == []
    assert puck(house, "idle", @another.satellite) == []
    assert after_a_while(house, @after_answer) == [sound: @speaker]
  end

  test "success: a key for off that only the file has brings the sound back before that", %{
    test: test
  } do
    files = %{
      "home/The Snug/television.device" =>
        "type: samsung-tv\nentity: #{@television}\nkeys:\n  Good night: KEY_POWEROFF"
    }

    house = start(test, rooms: plans(files))
    say(house, {:state, "remote.snug_samsung_tv", %{state: "on", attributes: %{}}})
    says(house, @television, television("on"))
    assert puck(house, "listening", @in_the_snug.satellite) == [mute: @television]
    {:ok, _ref} = House.tap({@snug, @snug <> "/television"}, "Good night", house)

    assert went_out(house) ==
             [{:sound, @television}, {"remote.send_command", "remote.snug_samsung_tv"}]
  end

  describe "a person" do
    setup :in_the_den

    test "success: who has muted the speaker before finds it muted after it", %{house: house} do
      says(house, @speaker, plays(30, true))
      for does <- ["listening", "idle"], do: assert(puck(house, does) == [])
      assert after_a_while(house, @longest_talk) == []
      assert sound(house) == %{level: 30, muted?: true}
    end

    # With one key for both, another word of Orac would mute it again.
    test "success: who turns the sound on with another remote hears it at once",
         %{house: house} = context do
      :ok = silent(context)
      assert says(house, @speaker, plays(30)) == []
      assert puck(house, "idle") == []
      assert after_a_while(house, @longest_talk) == []
    end

    test "success: who does that hears it also when the speaker is faster than Home Assistant",
         %{test: test} do
      :ok = stop_supervised(Server)
      house = start(test, answers: :by_hand)
      say(house, {:state, @puck, %{state: "listening", attributes: %{}}})
      _rooms = House.rooms(house)
      assert [mute] = sent()
      assert says(house, @speaker, plays(30, true)) == []
      say(house, {:done, mute})
      assert says(house, @speaker, plays(30)) == []
      assert puck(house, "idle") == []
      assert after_a_while(house, @longest_talk) == []
    end

    test "success: whose Mute comes in the silence finds it muted after it",
         %{house: house} = context do
      :ok = silent(context)
      assert {:ok, ref} = House.tap(@den, :mute, house)
      assert went_out(house) == []
      assert_received {:tapped, ^ref, :taken}
      assert puck(house, "idle") == []
      assert after_a_while(house, @longest_talk) == []
      assert sound(house) == %{level: 30, muted?: true}
    end

    test "success: whose Mute comes right after the answer finds it muted too",
         %{house: house} = context do
      :ok = silent(context)
      assert puck(house, "idle") == []
      assert after_a_while(house, @after_answer) == [sound: @speaker]
      {:ok, _ref} = House.tap(@den, :mute, house)
      assert went_out(house) == [mute: @speaker]
      assert after_a_while(house, @longest_talk) == []
      assert sound(house) == %{level: 30, muted?: true}
    end

    test "success: who wants it louder or softer hears it first, from the level of before",
         %{house: house} = context do
      # The last two are for a speaker with no mute of its own.
      for says <- [30, 0], {key, level} <- [volume_up: 0.32, volume_down: 0.28] do
        :ok = silent(context)
        assert says(house, @speaker, plays(says, true)) == []
        :ok = House.press(@den, key, house)
        _rooms = House.rooms(house)

        assert [
                 %{service: "media_player.volume_mute", data: %{is_volume_muted: false}},
                 %{service: "media_player.volume_set", data: %{volume_level: ^level}}
               ] = sent()

        :ok = House.release(@den, key, house)
        says(house, @speaker, plays(30))
        assert puck(house, "idle") == []
        assert after_a_while(house, @longest_talk) == []
      end
    end

    # Otherwise the next film starts with no sound.
    test "success: who turns the room off has the sound back before that",
         %{house: house} = context do
      :ok = silent(context)
      :ok = House.push(@den, @den <> "/off", house)
      assert went_out(house) == [{:sound, @speaker}, {"remote.turn_off", remote()}]
      assert puck(house, "idle") == []
      assert after_a_while(house, @after_answer) == []
    end

    test "success: who uses another key gets the answer in silence", %{house: house} = context do
      :ok = silent(context)
      {:ok, _ref} = House.tap(@den, :channel_up, house)
      assert went_out(house) == [{"remote.send_command", remote()}]
    end
  end

  describe "a television with its own sound" do
    setup :in_the_snug

    test "invariant: while somebody speaks in another room, it keeps its sound", %{house: house} do
      assert puck(house, "listening") == [mute: @speaker]
    end

    test "success: it is silent, also while it says that it does nothing", %{house: house} do
      assert says(house, @television, television("idle")) == []
      assert puck(house, "listening", @in_the_snug.satellite) == [mute: @television]
    end

    test "success: the Off of the television and the Off of its room bring its sound back first",
         %{house: house} do
      off = [
        fn -> House.tap({@snug, @snug <> "/television"}, :power_off, house) end,
        fn -> House.push(@snug, @snug <> "/off", house) end
      ]

      for turn_off <- off do
        assert puck(house, "listening", @in_the_snug.satellite) == [mute: @television]
        turn_off.()

        assert went_out(house) ==
                 [{:sound, @television}, {"media_player.turn_off", @television}]

        says(house, @television, television("on"))
        puck(house, "idle", @in_the_snug.satellite)
      end
    end

    test "success: with a key of its remote for more sound, the sound comes back first",
         %{house: house} do
      assert puck(house, "listening", @in_the_snug.satellite) == [mute: @television]
      {:ok, _ref} = House.tap(@snug, :volume_up, house)

      assert went_out(house) ==
               [{:sound, @television}, {"remote.send_command", "remote.snug_samsung_tv"}]
    end

    test "success: one that went off while it was muted gets its sound back when it is on again",
         %{house: house} do
      assert puck(house, "listening", @in_the_snug.satellite) == [mute: @television]
      assert says(house, @television, television("on", true)) == []
      assert says(house, @television, %{state: "off", attributes: %{}}) == []
      assert %{id: @snug, volume: nil} = List.last(House.rooms(house))
      assert puck(house, "idle", @in_the_snug.satellite) == []
      assert after_a_while(house, @longest_talk) == []
      assert says(house, @television, television("on", true)) == []
      assert after_a_while(house, @sound_again) == [sound: @television]
    end
  end

  describe "a house whose files know the voice devices" do
    @describetag :tmp_dir

    setup %{test: test, tmp_dir: folder} do
      things = [
        thing(@speaker, "Speaker", "den", class: "speaker"),
        thing(@puck, "Puck", "den", device: "puck", integration: "esphome")
      ]

      files = TestHouse.start_new(test, folder, [{"den", "The Den"}], things)
      assert says(test, @speaker, plays(30)) == []
      {:ok, house: test, files: files}
    end

    test "success: knows them as soon as it starts", %{house: house} do
      assert puck(house, "listening") == [mute: @speaker]
    end

    test "success: knows them also after a change of a file", %{house: house, files: files} do
      lamp = {:create, "home/the-den/lamp.device", "type: light\nentity: light.den"}
      assert Files.Server.write(files, [lamp]) == :ok
      assert puck(house, "listening") == [mute: @speaker]
    end
  end

  test "success: a speaker that is back with nothing to hear gets no second mute", %{test: test} do
    house = start(test)
    :ok = silent(%{house: house})
    assert says(house, @speaker, %{state: "off", attributes: %{}}) == []
    assert says(house, @speaker, %{plays(30) | state: "idle"}) == []
    assert puck(house, "idle") == []
    assert after_a_while(house, @longest_talk) == []
  end

  test "success: an Off of the room that is a part of a push elsewhere brings the sound back first",
       %{test: test} do
    files = %{
      "home/The Snug/television.device" => "type: samsung-tv\nentity: #{@television}",
      "home/The Hut/activities/bye.activity" => "start:\n  - the-snug: Off"
    }

    house = start(test, rooms: plans(files))
    says(house, @television, television("on"))
    assert puck(house, "listening", @in_the_snug.satellite) == [mute: @television]
    :ok = House.push("home/the-hut", "home/the-hut/bye", house)
    assert went_out(house) == [{:sound, @television}, {"media_player.turn_off", @television}]
  end

  describe "a voice device mutes nothing" do
    setup :in_the_den

    for {what, report} <- [
          {"that is off", %{state: "off", attributes: %{}}},
          {"that nobody can reach", %{state: "unavailable", attributes: %{}}},
          {"that is paused", quote(do: %{plays(30) | state: "paused"})},
          {"that plays nothing", quote(do: %{plays(30) | state: "idle"})}
        ] do
      test "failure: #{what}", %{house: house} do
        says(house, @speaker, unquote(if is_map(report), do: Macro.escape(report), else: report))
        assert puck(house, "listening") == []
        assert puck(house, "idle") == []
        assert after_a_while(house, @longest_talk) == []
      end
    end

    # An old television says of itself that it is not muted, whatever it does. Then no level is there either.
    test "failure: when Orac could not see whether the sound is back", %{house: house} do
      for says <- [
            %{"volume_level" => nil},
            %{"is_volume_muted" => nil},
            %{"supported_features" => 4},
            %{"supported_features" => nil},
            # It can be the voice device itself.
            %{"mass_player_type" => "player"}
          ] do
        says(house, @speaker, update_in(plays(30).attributes, &Map.merge(&1, says)))
        assert puck(house, "listening") == []
        assert puck(house, "idle") == []
      end
    end
  end

  describe "a mute that nobody sees" do
    test "failure: one that the speaker does not take ends with nothing", %{test: test} do
      house = start(test, answers: :by_hand)
      say(house, {:state, @puck, %{state: "listening", attributes: %{}}})
      _rooms = House.rooms(house)
      assert [%{service: "media_player.volume_mute"} = mute] = sent()
      say(house, {:refused, mute, "It hangs"})
      assert after_a_while(house, @longest_talk) == []

      for {does, sent} <- [{"idle", []}, {"listening", [mute: @speaker]}],
          do: assert(puck(house, does) == sent)
    end

    test "success: with no word of the speaker, its sound comes back all the same", %{test: test} do
      house = start(test)
      assert puck(house, "listening") == [mute: @speaker]
      assert puck(house, "idle") == []
      assert after_a_while(house, @after_answer) == [sound: @speaker]
      assert after_a_while(house, @longest_talk) == []
    end

    # A second word would come before the first one has done its work.
    test "success: a speaker that is slow gets its sound back when it has taken the mute",
         %{test: test} do
      house = start(test, answers: :by_hand)
      say(house, {:state, @puck, %{state: "listening", attributes: %{}}})
      _rooms = House.rooms(house)
      assert [mute] = sent()
      assert puck(house, "idle") == []
      assert after_a_while(house, @after_answer) == []
      say(house, {:done, mute})
      assert went_out(house) == [sound: @speaker]
    end
  end

  # With a second key before that, a player with one key for both would be silent again.
  test "success: a player that says late what it does gets one word for its sound", %{test: test} do
    of_orac_itself = []
    house = start(test, timing: of_orac_itself)
    :ok = silent(%{house: house})
    assert puck(house, "idle") == []
    assert after_a_while(house, @after_answer) == [sound: @speaker]
    assert after_a_while(house, @asked_again) == []
    assert says(house, @speaker, plays(30)) == []
    assert after_a_while(house, 2 * @asked_again) == []
  end

  describe "a sound that does not come back" do
    setup [:in_the_den, :silent]

    # With one key for both, an even number would leave it muted.
    test "failure: Orac tries it three times, and then the page says that it is muted",
         %{house: house} do
      assert puck(house, "idle") == []
      assert after_a_while(house, @after_answer) == [sound: @speaker]
      for _again <- 1..2, do: assert(after_a_while(house, @sound_again) == [sound: @speaker])
      assert sound(house) == %{level: 30, muted?: false}
      assert after_a_while(house, @longest_talk) == []
      assert sound(house) == %{level: 30, muted?: true}
    end

    test "success: after a break in the link, it comes back when the speaker still says that it is muted",
         %{house: house} do
      say(house, :down)
      assert puck(house, "idle") == []
      assert after_a_while(house, @longest_talk) == []
      assert says(house, @speaker, plays(30, true)) == []
      say(house, :up)
      assert after_a_while(house, @sound_again - 1) == []

      for time <- [1, @sound_again, @sound_again],
          do: assert(after_a_while(house, time) == [sound: @speaker])

      assert after_a_while(house, 2 * @sound_again) == []
    end
  end

  describe "after a new start" do
    @describetag :tmp_dir

    test "success: Orac gives back what it has muted before it", context do
      house = start_with_file(context)
      :ok = silent(%{house: house})
      house = start_with_file(context, plays(30, true))
      assert sound(house) == %{level: 30, muted?: false}
      assert after_a_while(house, @sound_again) == [sound: @speaker]
      assert says(house, @speaker, plays(30)) == []

      house = start_with_file(context, plays(30, true))
      assert after_a_while(house, @longest_talk) == []
    end

    test "success: a speaker that has its sound by then hears nothing more", context do
      house = start_with_file(context)
      :ok = silent(%{house: house})
      house = start_with_file(context)
      assert after_a_while(house, @longest_talk) == []
    end

    test "invariant: a speaker that a person has muted stays muted", context do
      house = start_with_file(context, plays(30, true))
      assert puck(house, "listening") == []
      house = start_with_file(context, plays(30, true))
      assert after_a_while(house, @longest_talk) == []
    end

    # Orac ends, and it starts again with what it wrote down.
    defp start_with_file(%{test: test, tmp_dir: folder}, speaker \\ plays(30)) do
      for process <- [Server, Since], do: stop_supervised(process)
      name = Module.concat(__MODULE__, Since)
      start_supervised!({Since, name: name, file: Path.join(folder, "on_since.json")})
      start(test, since: name, speaker: speaker)
    end
  end

  describe "the players that are silent for a voice device" do
    defp silent_in(plans, devices),
      do:
        for(
          %{id: id, voice: voice, silent: players} <- Plan.with_voice(plans, devices),
          do: {id, voice, players}
        )

    test "success: they are what gives the sound of its room, each one once" do
      assert silent_in([den(), snug()], [@in_the_den]) ==
               [{@den, [@puck], [@speaker]}, {@snug, [], []}]
    end

    test "success: the sound of a room can come from another one" do
      files = %{
        "home/The Snug/television.device" =>
          "type: samsung-tv\nentity: #{@television}\nsound: the-den/speaker",
        "home/The Den/speaker.device" => "type: speaker\nentity: #{@speaker}"
      }

      assert {@snug, [_satellite], [@speaker]} =
               files |> plans() |> silent_in([@in_the_snug]) |> List.keyfind(@snug, 0)
    end

    test "invariant: the player of a voice device is none of them, also with a file of its own" do
      own = %{@in_the_den | speakers: [@speaker]}
      assert silent_in([den()], [own]) == [{@den, [@puck], []}]
      assert silent_in([den()], [@in_the_den, %{own | room: nil}]) == [{@den, [@puck], []}]
    end

    test "success: a person can take one of them out in its file" do
      for line <- ["without: Mute", "ask: Mute"],
          do: assert(silent_in([den(speaker: line)], [@in_the_den]) == [{@den, [@puck], []}])
    end

    # The same speaker can be there a second time.
    test "success: one that a person hides counts only for an activity" do
      hidden = [television: "show: no", speaker: "show: no"]
      assert silent_in([den(hidden)], [@in_the_den]) == [{@den, [@puck], [@speaker]}]

      files = %{
        "home/The Den/speaker.device" => "type: speaker\nentity: #{@speaker}",
        "home/The Den/twice.device" => "type: speaker\nentity: media_player.twice\nshow: no"
      }

      assert files |> plans() |> silent_in([@in_the_den]) == [{@den, [@puck], [@speaker]}]
    end

    test "success: of another room, only what an activity here needs for its sound is one of them" do
      files = %{
        "home/The Snug/television.device" => "type: samsung-tv\nentity: #{@television}",
        "home/The Snug/radio.device" => "type: speaker\nentity: media_player.radio",
        "home/The Den/activities/film.activity" =>
          "start:\n  - the-snug/television: On\nremote: the-snug/television"
      }

      assert {@den, [@puck], [@television]} =
               files |> plans() |> silent_in([@in_the_den]) |> List.keyfind(@den, 0)
    end
  end
end
