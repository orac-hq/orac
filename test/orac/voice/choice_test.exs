defmodule Orac.Voice.ChoiceTest do
  use ExUnit.Case, async: true

  alias Orac.Voice.Choice

  # As Home Assistant 2026.12 gives them.
  @orac %{"entity_id" => "stt.orac", "platform" => "wyoming", "original_name" => "Orac"}
  @whisper %{"entity_id" => "stt.faster_whisper", "platform" => "wyoming"}
  @old_whisper %{"entity_id" => "stt.an_old_whisper", "platform" => "wyoming"}
  @cloud %{"entity_id" => "stt.a_cloud", "platform" => "cloud"}
  @company %{"entity_id" => "stt.a_company", "platform" => "a_company"}
  @lamp %{"entity_id" => "light.den", "platform" => "hue"}

  @languages %{
    "stt.orac" => ["en"],
    "stt.faster_whisper" => ["de", "en"],
    "stt.an_old_whisper" => ["en"],
    "stt.a_cloud" => ["de-DE", "en-GB", "en-US"],
    "stt.a_company" => ["en"]
  }

  # Who gets the sound of a command in English.
  @whispers {:ok, {"stt.faster_whisper", "en"}}
  @clouds {:ok, {"stt.a_cloud", "en-GB"}}

  describe "who gets the sound of a command" do
    test "success: the one that the voice assistant had before Orac" do
      home = home([@orac, @whisper, @cloud, @company])
      assert home |> then_orac("den", "stt.a_cloud") |> Choice.for_command("en") == @clouds

      assert home |> then_orac("den", "stt.faster_whisper") |> Choice.for_command("en") ==
               @whispers
    end

    # Some companies have a speech-to-text in Home Assistant as soon as a person adds something else of them.
    test "invariant: never a company that nobody has chosen in this voice assistant" do
      choice = home([@orac, @company, @cloud])
      assert {:error, _why} = Choice.for_command(choice, "en")
      assert {:error, _why} = choice |> now("den", "stt.orac") |> Choice.for_command("en")

      # Another voice assistant has one.
      choice = choice |> now("hall", "stt.a_cloud") |> now("den", "stt.orac")
      assert {:error, _why} = Choice.for_command(choice, "en")
    end

    test "success: with none before, one in the house" do
      choice = [@orac, @company, @whisper] |> home() |> now("den", "stt.orac")
      assert Choice.for_command(choice, "en") == @whispers
    end

    test "success: a person chooses another one in the voice assistant, and Orac again after that" do
      choice = [@orac, @whisper, @cloud] |> home() |> then_orac("den", "stt.a_cloud")
      choice = then_orac(choice, "den", "stt.faster_whisper")
      assert Choice.for_command(choice, "en") == @whispers
      choice = then_orac(choice, "den", "stt.a_cloud")
      assert Choice.for_command(choice, "en") == @clouds

      # They take it away first.
      choice = then_orac(choice, "den", nil)
      assert Choice.for_command(choice, "en") == @whispers
    end

    test "success: another change of the voice assistant keeps it" do
      choice = [@orac, @cloud] |> home() |> then_orac("den", "stt.a_cloud")
      choice = Choice.change(choice, {"updated", assistant("den", "stt.orac", "en-GB")})
      assert Choice.for_command(choice, "en-GB") == @clouds
      assert Choice.assistants(choice, [assistant("den", "stt.orac", "en-GB")]) == choice
    end

    # In between, it can have had another one.
    test "invariant: when it changed while Orac was away, a company of before does not count" do
      orac = assistant("den", "stt.orac")

      cloud = [@orac, @cloud] |> home() |> now("den", "stt.a_cloud")
      assert {:error, _why} = cloud |> Choice.assistants([orac]) |> Choice.for_command("en")
      assert {:error, _why} = cloud |> Choice.change({"added", orac}) |> Choice.for_command("en")

      whisper = [@orac, @old_whisper, @whisper] |> home() |> now("den", "stt.faster_whisper")
      assert whisper |> Choice.assistants([orac]) |> Choice.for_command("en") == @whispers
      assert whisper |> Choice.change({"added", orac}) |> Choice.for_command("en") == @whispers
    end

    test "success: when the one of before is gone, one in the house takes its place" do
      choice = [@orac, @cloud, @whisper] |> home() |> then_orac("den", "stt.a_cloud")
      disabled = Map.put(@cloud, "disabled_by", "user")

      for others <- [[], [disabled]] do
        choice = services(choice, [@orac, @whisper] ++ others)
        assert Choice.for_command(choice, "en") == @whispers
        choice = services(choice, [@orac] ++ others)
        assert {:error, _why} = Choice.for_command(choice, "en")
      end
    end

    # It can come back by itself, with something else of the same company. Then it has the entity ID of before again.
    test "invariant: one that a person has taken out of the home counts no more, also when it comes back" do
      all = [@orac, @cloud, @whisper]
      choice = all |> home() |> then_orac("den", "stt.a_cloud")
      without = services(choice, [@orac, @whisper])

      for choice <- [without, after_a_new_start(without)] do
        assert choice |> services(all) |> Choice.for_command("en") == @whispers
        assert {:error, _why} = choice |> services([@orac, @cloud]) |> Choice.for_command("en")
      end

      another = %{@cloud | "platform" => "a_company"}

      assert choice |> services([@orac, another, @whisper]) |> Choice.for_command("en") ==
               @whispers
    end

    test "success: one that is off for some time, or not loaded, is still the one of before" do
      choice = [@orac, @cloud] |> home() |> then_orac("den", "stt.a_cloud")
      off = services(choice, [@orac, Map.put(@cloud, "disabled_by", "user")])
      not_loaded = Choice.services(choice, [@orac, @cloud], [])

      for choice <- [off, not_loaded, after_a_new_start(off)],
          do: assert(choice |> services([@orac, @cloud]) |> Choice.for_command("en") == @clouds)
    end

    # The card of a Whisper that has moved to another computer is still there.
    test "success: in the house, one that finds words now comes first" do
      choice = [@orac, @old_whisper, @whisper] |> home() |> now("den", "stt.orac")
      assert Choice.for_command(choice, "en") == {:ok, {"stt.an_old_whisper", "en"}}

      choice = Choice.services(choice, [@orac, @old_whisper, @whisper], loaded([@whisper]))
      assert Choice.for_command(choice, "en") == @whispers
    end

    test "invariant: it is never Orac itself, whatever a person calls it" do
      renamed = %{@orac | "entity_id" => "stt.a_name"}
      loaded = [%{"engine_id" => "stt.a_name", "supported_languages" => ["en"]}]
      choice = %Choice{} |> Choice.services([@lamp, renamed], loaded) |> now("den", "stt.a_name")
      assert {:error, _why} = Choice.for_command(choice, "en")
      assert Choice.languages(choice) == []
    end
  end

  # Home Assistant says only the language of the command.
  describe "with several voice assistants that have Orac" do
    test "success: the language of the command tells them apart" do
      choice =
        [@orac, @whisper, @cloud]
        |> home()
        |> then_orac("den", "stt.faster_whisper")
        |> then_orac("hall", "stt.a_cloud", "de")

      assert Choice.for_command(choice, "en") == @whispers
      assert Choice.for_command(choice, "de") == {:ok, {"stt.a_cloud", "de-DE"}}
    end

    test "invariant: in the same language with different ones before, only one in the house counts" do
      choice =
        [@orac, @whisper, @cloud]
        |> home()
        |> then_orac("den", "stt.a_cloud")
        |> then_orac("hall", "stt.faster_whisper")

      assert Choice.for_command(choice, "en") == @whispers

      choice = services(choice, [@orac, @cloud])
      assert {:error, why} = Choice.for_command(choice, "en")
      assert why =~ "Choose the same one in all of them first, and then Orac again"

      choice = Choice.change(choice, {"removed", assistant("hall", "stt.orac")})
      assert Choice.for_command(choice, "en") == @clouds
    end
  end

  describe "the language of a command" do
    test "success: it is the one with this name, or else one of the same family" do
      languages = ["de-DE", "en-US", "en-GB"]
      loaded = [%{"engine_id" => "stt.faster_whisper", "supported_languages" => languages}]
      choice = Choice.services(%Choice{}, [@whisper], loaded)

      for {wanted, language} <- [{"en-GB", "en-GB"}, {"en", "en-US"}, {"de_AT", "de-DE"}],
          do:
            assert(Choice.for_command(choice, wanted) == {:ok, {"stt.faster_whisper", language}})

      assert {:error, _why} = Choice.for_command(choice, "fr")
    end

    test "success: when the one of before does not have it, one in the house can" do
      choice = [@orac, @whisper, @company] |> home() |> then_orac("den", "stt.a_company", "de")
      assert Choice.for_command(choice, "de") == {:ok, {"stt.faster_whisper", "de"}}
    end
  end

  describe "the languages of Orac" do
    test "success: those of each one that can get the sound" do
      assert Choice.languages(home([@orac, @whisper, @cloud])) == ["de", "en"]

      choice = [@orac, @cloud, @company] |> home() |> now("den", "stt.a_cloud")
      assert Choice.languages(choice) == ["de-DE", "en-GB", "en-US"]
      choice = now(choice, "den", "stt.orac", "en-GB")
      assert Choice.languages(choice) == ["de-DE", "en-GB", "en-US"]
    end

    # Whisper says "en", and a company can say "en-GB". Home Assistant asks for the name that the voice assistant has, and
    # refuses the command when it is not one of Orac's.
    test "success: the one of a voice assistant with Orac stays when another service takes over" do
      choice = [@orac, @whisper, @cloud] |> home() |> then_orac("den", "stt.a_cloud", "en-GB")
      choice = services(choice, [@orac, @whisper])
      assert Choice.for_command(choice, "en-GB") == @whispers
      assert Choice.languages(choice) == ["de", "en", "en-GB"]

      # Nobody can take over.
      choice = services(choice, [@orac])
      assert {:error, _why} = Choice.for_command(choice, "en-GB")
      assert Choice.languages(choice) == []
    end

    test "invariant: with only a company that nobody has chosen, there are none" do
      assert Choice.languages(home([@orac, @company])) == []
    end

    # Orac and Home Assistant start at the same moment, eg after a power cut.
    test "success: they are still known while nobody finds words yet" do
      choice = Choice.services(home([@orac, @whisper]), [@orac, @whisper], [])
      assert Choice.languages(choice) == ["de", "en"]
      assert Choice.for_command(choice, "en") == @whispers
    end
  end

  describe "the log" do
    test "success: it says who gets the sound" do
      choice = [@orac, @whisper, @cloud] |> home() |> then_orac("den", "stt.faster_whisper")
      assert {:info, words} = Choice.in_words(choice)
      assert words =~ "The sound of a command goes to stt.faster_whisper, which"

      choice = then_orac(choice, "hall", "stt.a_cloud", "de")
      assert {:info, words} = Choice.in_words(choice)
      assert words =~ "goes to stt.faster_whisper or stt.a_cloud, which"
    end

    test "failure: it says what a person has to do when nobody gets it" do
      choice = [@orac, @cloud] |> home() |> now("den", "stt.orac")
      assert {:warning, words} = Choice.in_words(choice)
      assert words =~ "the voice assistant had no speech-to-text for its language before Orac."
      assert words =~ "Choose one there first, eg Whisper, and then Orac again"

      choice = then_orac(choice, "hall", "stt.a_cloud")
      assert {:warning, words} = Choice.in_words(choice)
      assert words =~ "Choose the same one in all of them first, and then Orac again"
    end

    test "success: it says why Orac is no speech-to-text in a home that has one" do
      assert {:info, words} = Choice.in_words(home([@orac, @company]))
      assert words =~ "Orac gives no sound to stt.a_company, because no voice assistant has it"
    end

    test "success: with nothing to choose, and before anybody has chosen Orac, it says nothing" do
      assert Choice.in_words(home([@orac, @lamp])) == nil
      # Whisper is not loaded yet.
      assert %Choice{} |> Choice.services([@orac, @whisper], []) |> Choice.in_words() == nil
      choice = [@orac, @whisper] |> home() |> now("den", "stt.faster_whisper")
      assert Choice.in_words(choice) == nil
    end
  end

  describe "the cards of Orac that Home Assistant has to load again" do
    # Home Assistant gives the languages in any order.
    test "success: each one that does not know what Orac can hear now" do
      choice = home([@orac, @whisper])

      for {known, old} <- [{["en", "de"], []}, {["en"], ["app"]}, {nil, ["app"]}] do
        assert {known, old} == {known, old_cards(choice, %{"app" => known})}
      end
    end

    # A home can have Orac twice, eg as an app and on Docker.
    test "success: with two of them, only the old one" do
      choice = home([@orac, @whisper])
      assert old_cards(choice, %{"app" => ["de", "en"], "docker" => nil}) == ["docker"]
    end

    # Home Assistant asks when it loads it, and with no languages Orac is no speech-to-text.
    test "invariant: none that is not loaded, and none while Orac hears nobody" do
      choice = home([@orac, @whisper])
      assert old_cards(choice, %{"app" => nil}, "setup_retry") == []
      assert old_cards(home([@orac, @company]), %{"app" => nil}) == []
    end

    # For each card, the languages that Home Assistant knows of it, or `nil` where Orac is no speech-to-text there.
    defp old_cards(choice, known, state \\ "loaded") do
      cards =
        for name <- ["another" | Map.keys(known)], do: %{"entry_id" => name, "state" => state}

      entries =
        for {name, _languages} <- known, kind <- ["conversation", "stt"] do
          Map.merge(@orac, %{"entity_id" => "#{kind}.#{name}", "config_entry_id" => name})
        end

      loaded =
        for {name, languages} when languages != nil <- known,
            do: %{"engine_id" => "stt.#{name}", "supported_languages" => languages}

      Choice.old_cards(choice, entries, loaded, cards)
    end
  end

  test "invariant: what Orac writes down is all that it needs after a new start" do
    choice = [@orac, @whisper, @cloud] |> home() |> then_orac("den", "stt.a_cloud")
    again = after_a_new_start(choice)
    assert Choice.for_command(again, "en") == @clouds
    assert services(again, [@orac, @whisper, @cloud]) == choice

    for broken <- [nil, [], %{"services" => []}],
        do: assert({broken, Choice.from_map(broken)} == {broken, :error})
  end

  test "failure: an entry that Orac cannot read takes away only itself, and Orac counts it" do
    choice = [@orac, @whisper, @cloud] |> home() |> then_orac("den", "stt.a_cloud")
    known = Choice.to_map(choice)

    for entries <- ["services", "assistants"] do
      assert {^entries, {:ok, again, 1}} =
               {entries, known |> put_in([entries, "attic"], %{}) |> Choice.from_map()}

      assert Choice.to_map(again) == known
    end
  end

  # What Orac knows from its file.
  defp after_a_new_start(choice) do
    text = choice |> Choice.to_map() |> Jason.encode!()
    assert {:ok, again, 0} = text |> Jason.decode!() |> Choice.from_map()
    again
  end

  # A home where all of these are loaded.
  defp home(entries), do: services(%Choice{}, entries)
  defp services(choice, entries), do: Choice.services(choice, entries, loaded(entries))

  defp loaded(entries) do
    for %{"entity_id" => "stt." <> _name = entity} <- entries,
        do: %{"engine_id" => entity, "supported_languages" => @languages[entity]}
  end

  # A person chooses this for a voice assistant, and Orac sees it.
  defp now(choice, id, entity, language \\ "en"),
    do: Choice.change(choice, {"updated", assistant(id, entity, language)})

  defp then_orac(choice, id, entity, language \\ "en"),
    do: choice |> now(id, entity, language) |> now(id, "stt.orac", language)

  defp assistant(id, entity, language \\ "en") do
    language = if entity, do: language

    %{
      "id" => id,
      "name" => id,
      "language" => "en",
      "stt_engine" => entity,
      "stt_language" => language
    }
  end
end
