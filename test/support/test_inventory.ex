defmodule Orac.TestInventory do
  @moduledoc "What Home Assistant has, and what it answers, for a test that needs its areas and its things and no link."

  alias Orac.HomeAssistant.Inventory

  @doc "These areas, each with its id, and these things. `removed` has the ids of the areas and the entity IDs that somebody has
  removed."
  def inventory(areas, things, removed \\ []) do
    areas = for {id, name} <- areas, do: %{id: id, name: name}
    %Inventory{areas: areas, things: things, removed: removed}
  end

  @doc "Home Assistant, as far as Orac asks it here. It gives this answer to each question, and tells this test what the question was."
  def home_assistant(answer) do
    test = self()

    fn type, fields ->
      send(test, {type, fields})
      answer
    end
  end

  @doc "An entity with this name, in the area with this id. `more` has what else counts for the test."
  def thing(entity, name, area, more \\ []) do
    Map.merge(
      %{
        id: "id of " <> entity,
        entity: entity,
        name: name,
        device_name: nil,
        own_name: nil,
        class: nil,
        inputs: nil,
        area: area,
        own_area?: false,
        device: nil,
        main?: false,
        maker: nil,
        model: nil,
        integration: nil,
        used?: true,
        service?: false,
        part?: false,
        lesser?: false
      },
      Map.new(more)
    )
  end
end
