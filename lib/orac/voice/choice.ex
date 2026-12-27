defmodule Orac.Voice.Choice do
  @moduledoc """
  Who gets the sound of a command, so that somebody finds the words in it.

  The sound is what a person said in their home, and Home Assistant can have several services for it. Some run in the house, and
  others are companies on the internet. Such a company can also come by itself, when a person adds another service of it to Home
  Assistant. So Orac never takes one only because it is there:

  1. It takes the one that the same voice assistant had before Orac. So the sound goes nowhere where it did not go before.
  2. With none before, or when that one is gone, it takes one with the protocol of `Orac.Wyoming`, eg Whisper. A person sets up
     such a one only for this, and it runs in the house as a rule.
  3. With none of these, nobody gets the sound.

  So a person who wants another one chooses it in the voice assistant, and after that Orac again. Orac has no setting for it.

  A person can also take the one of before out of Home Assistant. Then it counts no more, also when it comes back one day. It can
  come back by itself with something else of the same company, and Home Assistant gives it the entity ID of before again.

  Orac knows only what it has seen. When a voice assistant has changed while Orac was away, it can have had another service in
  between. Then the one of before counts only if it runs in the house.

  For Home Assistant, Orac is such a service as well. So it is on these lists itself, and it never takes itself.
  """

  alias Orac.Wyoming

  @none "Nobody finds the words for Orac, because the voice assistant had no speech-to-text for its language before Orac. " <>
          "Choose one there first, eg Whisper, and then Orac again"

  @several "Nobody finds the words for Orac. Several voice assistants with the same language have it, and before that they had " <>
             "different speech-to-texts. Choose the same one in all of them first, and then Orac again"

  # What comes from this integration runs in the house, as a rule.
  @in_house Wyoming.integration()

  defstruct services: %{}, orac: [], assistants: %{}

  # - `services`: what this home has besides Orac, by its entity ID. `platform` is the integration that it comes from, `there?` is
  #   whether it finds words now, and `languages` are those of the last time when it did.
  # - `orac`: the entity IDs of Orac itself
  # - `assistants`: what each voice assistant has `now`, what it had `before` Orac, and its `language`
  @opaque t :: %__MODULE__{}

  @typedoc "The entity ID of a service, and what it calls the language of the person, eg `\"en\"` for `\"en-GB\"`."
  @type service :: {entity :: String.t(), language :: String.t()}

  @typedoc "A change of a voice assistant, as `Orac.HomeAssistant.follow_assistants/0` tells it."
  @type change :: {how :: String.t(), assistant :: map()}

  @doc "What Orac is called as such a service. By this name, it knows itself on the lists of Home Assistant."
  @spec name() :: String.t()
  def name, do: "Orac"

  @doc "Takes what Home Assistant has now: all its entities, and each speech-to-text that finds words at this moment."
  @spec services(t(), entries :: [map()], loaded :: [map()]) :: t()
  def services(%__MODULE__{} = choice, entries, loaded) do
    all = Enum.filter(entries, &match?(%{"entity_id" => "stt." <> _name}, &1))
    {orac, others} = Enum.split_with(all, &orac?/1)

    now =
      for %{"engine_id" => entity, "supported_languages" => [_one | _more] = languages} <- loaded,
          into: %{},
          do: {entity, languages}

    services =
      for %{"entity_id" => entity, "platform" => platform} = entry <- others,
          entry["disabled_by"] == nil,
          into: %{} do
        languages = now[entity] || languages_of(choice, entity)
        there? = is_map_key(now, entity)
        {entity, %{platform: platform, there?: there?, languages: languages}}
      end

    platforms = Map.new(all, &{&1["entity_id"], &1["platform"]})

    assistants =
      Map.new(choice.assistants, fn {id, one} ->
        before = if still_there?(choice, one.before, platforms), do: one.before
        {id, %{one | before: before}}
      end)

    orac = Enum.map(orac, & &1["entity_id"])
    %{choice | services: services, orac: orac, assistants: assistants}
  end

  # The list has each one that a person has not taken away, also one that is not loaded now.
  defp still_there?(%{services: services}, entity, platforms) do
    case services do
      %{^entity => %{platform: platform}} -> platforms[entity] == platform
      _no_longer_known -> is_map_key(platforms, entity)
    end
  end

  # A person can give an entity another name, but this one stays.
  defp orac?(entry), do: entry["platform"] == @in_house and entry["original_name"] == name()

  defp languages_of(%{services: services}, entity) do
    case services do
      %{^entity => %{languages: languages}} -> languages
      _a_new_one -> []
    end
  end

  @doc "Takes all voice assistants of Home Assistant as they are now."
  @spec assistants(t(), [map()]) :: t()
  def assistants(%__MODULE__{} = choice, all) do
    choice = Enum.reduce(all, choice, &put(&2, &1, false))
    %{choice | assistants: Map.take(choice.assistants, Enum.map(all, & &1["id"]))}
  end

  @doc "Takes one change of them. After a new link to Home Assistant, each one is `\"added\"`, also one that Orac knows."
  @spec change(t(), change()) :: t()
  def change(%__MODULE__{} = choice, {"removed", %{"id" => id}}),
    do: %{choice | assistants: Map.delete(choice.assistants, id)}

  def change(%__MODULE__{} = choice, {how, assistant}),
    do: put(choice, assistant, how == "updated")

  defp put(choice, %{"id" => id, "stt_engine" => now} = assistant, seen?) do
    before = before(choice, choice.assistants[id], now, seen?)
    language = assistant["stt_language"] || assistant["language"]
    one = %{now: now, before: before, language: language}
    %{choice | assistants: Map.put(choice.assistants, id, one)}
  end

  defp before(_choice, nil, _now, _seen?), do: nil
  defp before(_choice, %{now: now, before: before}, now, _seen?), do: before

  defp before(choice, %{now: last, before: before}, _now, seen?) do
    cond do
      last in choice.orac -> before
      seen? or match?(%{^last => %{platform: @in_house}}, choice.services) -> last
      true -> nil
    end
  end

  @doc """
  In which languages Orac can hear somebody in this home. With none, it hears nobody.

  Each service has its own names for them. When another one takes over, a voice assistant still has the name of before, eg
  `"en-GB"` where Whisper says `"en"`. Home Assistant refuses its commands when Orac does not have that name too.
  """
  @spec languages(t()) :: [String.t()]
  def languages(%__MODULE__{} = choice) do
    theirs = choice |> allowed() |> Enum.flat_map(&languages_of(choice, &1))

    in_use =
      for {_id, %{now: now, language: language}} <- choice.assistants,
          now in choice.orac,
          {:ok, _service} <- [for_command(choice, language)],
          do: language

    (theirs ++ in_use) |> Enum.uniq() |> Enum.sort()
  end

  @doc """
  The cards of Orac that Home Assistant has to load again, by the ID of each.

  Home Assistant asks what Orac can hear only when it loads such a card. So a person who adds Whisper after Orac would not find
  Orac among the speech-to-texts. A card that is not loaded now needs nothing.
  """
  @spec old_cards(t(), entries :: [map()], loaded :: [map()], cards :: [map()]) :: [String.t()]
  def old_cards(%__MODULE__{} = choice, entries, loaded, cards) do
    hears = languages(choice)
    known = Map.new(loaded, &{&1["engine_id"], Enum.sort(&1["supported_languages"])})

    of_orac =
      entries
      |> Enum.filter(&orac?/1)
      |> Enum.group_by(& &1["config_entry_id"], & &1["entity_id"])

    for %{"entry_id" => card, "state" => "loaded"} <- cards,
        %{^card => entities} <- [of_orac],
        hears != [] and not Enum.any?(entities, &(known[&1] == hears)),
        do: card
  end

  # Each one that can get a sound at all.
  defp allowed(choice) do
    chosen = for {_id, one} <- choice.assistants, entity = chosen(choice, one), do: entity
    in_house = for {entity, %{platform: @in_house}} <- choice.services, do: entity
    Enum.uniq(chosen ++ in_house)
  end

  @doc """
  Who gets the sound of a command in this language, or why nobody does, and what a person can do then.

  Home Assistant does not say which voice assistant the person speaks to. When several of them have Orac in this language, and
  they had different services before, Orac cannot know which one is right. So then only one in the house is.
  """
  @spec for_command(t(), language :: String.t()) :: {:ok, service()} | {:error, why :: String.t()}
  def for_command(%__MODULE__{} = choice, language) do
    before =
      for {_id, %{language: ^language} = one} <- choice.assistants,
          one.now in choice.orac,
          uniq: true,
          do: chosen(choice, one)

    case one_of(choice, before, language) || in_house(choice, language) do
      nil -> {:error, if(length(before) > 1, do: @several, else: @none)}
      service -> {:ok, service}
    end
  end

  defp one_of(choice, [entity], language), do: in_its_words(choice, entity, language)
  defp one_of(_choice, _none_or_several, _language), do: nil

  # What a person has chosen in this voice assistant besides Orac. One that is gone does not count.
  defp chosen(choice, %{now: now, before: before}) do
    entity = if now in choice.orac, do: before, else: now
    if is_map_key(choice.services, entity), do: entity
  end

  # One that finds words now comes first. The card of an old one can still be there, eg after Whisper has moved to another
  # computer.
  defp in_house(choice, language) do
    theirs =
      for {entity, %{platform: @in_house, there?: there?}} <- choice.services,
          service = in_its_words(choice, entity, language),
          do: {not there?, service}

    case Enum.sort(theirs) do
      [] -> nil
      [{_not_there?, service} | _others] -> service
    end
  end

  defp in_its_words(choice, entity, wanted) do
    languages = languages_of(choice, entity)

    case Enum.find(languages, &(&1 == wanted)) ||
           Enum.find(languages, &(family(&1) == family(wanted))) do
      nil -> nil
      language -> {entity, language}
    end
  end

  defp family(language), do: language |> String.downcase() |> String.split(~r/[-_]/) |> hd()

  @doc "What the log says of it, or `nil` when there is nothing to say."
  @spec in_words(t()) :: {Logger.level(), String.t()} | nil
  def in_words(%__MODULE__{} = choice) do
    who =
      for {_id, one} <- choice.assistants,
          one.now in choice.orac,
          uniq: true,
          do: for_command(choice, one.language)

    case List.keyfind(who, :error, 0) do
      {:error, why} -> {:warning, why}
      nil when who != [] -> {:info, goes_to(who)}
      nil -> if allowed(choice) == [], do: gives_none(Map.keys(choice.services))
    end
  end

  defp goes_to(who) do
    entities = for {:ok, {entity, _language}} <- who, uniq: true, do: entity
    "The sound of a command goes to #{Enum.join(entities, " or ")}, which finds the words"
  end

  defp gives_none([]), do: nil

  defp gives_none(entities) do
    {:info,
     "Orac gives no sound to #{Enum.join(entities, " or ")}, because no voice assistant has it as its speech-to-text. " <>
       "So Orac is no speech-to-text here either"}
  end

  @doc "What Orac writes down of it."
  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = choice) do
    services =
      Map.new(choice.services, fn {entity, %{platform: platform, languages: languages}} ->
        {entity, %{"platform" => platform, "languages" => languages}}
      end)

    assistants =
      Map.new(choice.assistants, fn {id, one} ->
        {id, %{"now" => one.now, "before" => one.before, "language" => one.language}}
      end)

    %{"services" => services, "orac" => choice.orac, "assistants" => assistants}
  end

  @doc """
  Reads that again, and says how many of its entries it cannot read. Such a one takes away only itself. Until Orac has looked, no service
  is there.
  """
  @spec from_map(term()) :: {:ok, t(), unread :: non_neg_integer()} | :error
  def from_map(%{"services" => %{} = services, "orac" => orac, "assistants" => %{} = assistants})
      when is_list(orac) do
    entries = map_size(services) + map_size(assistants)

    services =
      for {entity, %{"platform" => platform, "languages" => languages}} <- services,
          into: %{},
          do: {entity, %{platform: platform, there?: false, languages: languages}}

    assistants =
      for {id, %{"now" => now, "before" => before, "language" => language}} <- assistants,
          into: %{},
          do: {id, %{now: now, before: before, language: language}}

    {:ok, %__MODULE__{services: services, orac: orac, assistants: assistants},
     entries - map_size(services) - map_size(assistants)}
  end

  def from_map(_something_else), do: :error
end
