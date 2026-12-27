defmodule Orac.TestEngines do
  @moduledoc """
  What Home Assistant 2026.12 says of a speech-to-text and of a voice assistant. It calls a speech-to-text an engine.

  `answer_of/2` gives its answers to what Orac asks about them. The home for that is a map:

  - `entries`: the entities, as `entry/3` gives them;
  - `loaded`: the entity ID of each speech-to-text that works now;
  - `cards`: the integrations, each with its id and its state;
  - `assistants`: the voice assistants, as `assistant/3` gives them.

  With `down?: true`, it does not answer. With `trouble`, that is its answer to the question which speech-to-text works now.
  """

  @doc "An entity in the list of all of them, eg a speech-to-text. `platform` is its integration."
  def entry(entity, platform, more \\ %{}),
    do: Map.merge(%{"entity_id" => entity, "platform" => platform}, more)

  @doc "A speech-to-text in the list of those that work now."
  def engine(entity, languages \\ ["en"]),
    do: %{"engine_id" => entity, "supported_languages" => languages}

  @doc "A voice assistant in which a person has chosen this speech-to-text, or none with `nil`."
  def assistant(id, entity, language \\ "en") do
    %{
      "id" => id,
      "name" => id,
      "language" => "en",
      "stt_engine" => entity,
      "stt_language" => entity && language
    }
  end

  @doc "Its answer to this question."
  def answer_of(%{down?: true}, _question), do: {:error, :down}
  def answer_of(%{trouble: trouble}, "stt/engine/list"), do: trouble
  def answer_of(home, "config_entries/get"), do: {:ok, home.cards}
  def answer_of(home, "config/entity_registry/list"), do: {:ok, home.entries}

  def answer_of(home, "stt/engine/list"),
    do: {:ok, %{"providers" => for(entity <- home.loaded, do: engine(entity))}}

  def answer_of(home, "assist_pipeline/pipeline/list"),
    do: {:ok, %{"pipelines" => home.assistants, "preferred_pipeline" => "den"}}
end
