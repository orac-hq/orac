defmodule Orac.HomeAssistant.Registry do
  @moduledoc """
  Changes which area of Home Assistant a thing is in. Home Assistant lets only an administrator do that.

  `ask` sends one question and gives the answer, as `Orac.HomeAssistant.ask/2` does.
  """

  alias Orac.HomeAssistant
  alias Orac.HomeAssistant.Inventory

  @type ask :: (type :: String.t(), fields :: map() -> HomeAssistant.answer())

  @typedoc "Where things go. An area with no `id` is not there yet, and Home Assistant makes it first."
  @type to :: %{id: String.t() | nil, name: String.t()}

  @doc """
  Puts these things into this area, and gives the area. It stops at the first one that Home Assistant does not take.

  The whole device of a thing goes there, as when a person moves it in Home Assistant. But a thing with an area of its own
  goes alone, and so does one whose device has a part among the `others`, eg the second outlet of a plug.
  """
  @spec move([Inventory.thing()], to(), others :: [Inventory.thing()], ask()) ::
          {:ok, Inventory.area()} | {:error, HomeAssistant.trouble()}
  def move(things, %{id: nil, name: name}, others, ask) do
    with {:ok, %{"area_id" => id}} <- ask.("config/area_registry/create", %{name: name}),
         do: move(things, %{id: id, name: name}, others, ask)
  end

  def move(things, area, others, ask) do
    things
    |> what_goes(others)
    |> Enum.reduce_while({:ok, area}, fn one, ok ->
      {type, fields} = question(one)

      case ask.(type, Map.put(fields, :area_id, area.id)) do
        {:ok, _entry} -> {:cont, ok}
        error -> {:halt, error}
      end
    end)
  end

  @doc "What Home Assistant has after `move/4`. It tells of that itself, but only about a second later."
  @spec moved(Inventory.t(), [Inventory.thing()], Inventory.area(), others :: [Inventory.thing()]) ::
          Inventory.t()
  def moved(inventory, things, area, others) do
    goes = what_goes(things, others)

    things =
      for thing <- inventory.things do
        cond do
          {:entity, thing.entity} in goes -> %{thing | area: area.id, own_area?: true}
          {:device, thing.device} in goes and not thing.own_area? -> %{thing | area: area.id}
          true -> thing
        end
      end

    %{inventory | areas: Enum.uniq_by(inventory.areas ++ [area], & &1.id), things: things}
  end

  defp what_goes(things, others) do
    shared = for %{device: "" <> device} <- others, do: device

    things
    |> Enum.map(fn thing ->
      if thing.own_area? or thing.device in [nil | shared],
        do: {:entity, thing.entity},
        else: {:device, thing.device}
    end)
    |> Enum.uniq()
  end

  defp question({:entity, id}), do: {"config/entity_registry/update", %{entity_id: id}}
  defp question({:device, id}), do: {"config/device_registry/update", %{device_id: id}}
end
