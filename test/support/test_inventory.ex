defmodule Orac.TestInventory do
  @moduledoc "What Home Assistant has, for a test that needs its areas and its things and no link."

  alias Orac.HomeAssistant.Inventory

  @doc "These areas, each with its id, and these things."
  def inventory(areas, things) do
    areas = for {id, name} <- areas, do: %{id: id, name: name}
    %Inventory{areas: areas, things: things}
  end

  @doc "An entity with this name, in the area with this id. `more` has what else counts for the test."
  def thing(entity, name, area, more \\ []) do
    Map.merge(
      %{
        id: "id of " <> entity,
        entity: entity,
        name: name,
        class: nil,
        area: area,
        device: nil,
        integration: nil,
        used?: true
      },
      Map.new(more)
    )
  end
end
