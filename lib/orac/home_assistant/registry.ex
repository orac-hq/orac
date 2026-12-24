defmodule Orac.HomeAssistant.Registry do
  @moduledoc """
  Changes which area of Home Assistant a thing is in. Home Assistant lets only an administrator do that.

  `ask` sends one question and gives the answer, as `Orac.HomeAssistant.ask/2` does.
  """

  alias Orac.HomeAssistant
  alias Orac.HomeAssistant.Inventory

  @type ask :: (type :: String.t(), fields :: map() -> HomeAssistant.answer())

  @doc "Makes an area with this name, and gives its id."
  @spec new_area(String.t(), ask()) :: {:ok, id :: String.t()} | {:error, HomeAssistant.trouble()}
  def new_area(name, ask) do
    with {:ok, %{"area_id" => id}} <- ask.("config/area_registry/create", %{name: name}),
         do: {:ok, id}
  end

  @doc """
  Puts these things into the area with this id. It stops at the first one that Home Assistant does not take.

  The whole device of a thing goes there, as when a person moves it in Home Assistant. But a thing with an area of its own
  goes alone, and so does one whose device has a part among the `others`, eg the second outlet of a plug.
  """
  @spec move([Inventory.thing()], area :: String.t(), others :: [Inventory.thing()], ask()) ::
          :ok | {:error, HomeAssistant.trouble()}
  def move(things, area, others, ask) do
    shared = for %{device: "" <> device} <- others, do: device

    things
    |> Enum.map(&question(&1, &1.own_area? or &1.device in [nil | shared]))
    |> Enum.uniq()
    |> Enum.reduce_while(:ok, fn {type, fields}, :ok ->
      case ask.(type, Map.put(fields, :area_id, area)) do
        {:ok, _entry} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp question(thing, true = _alone?),
    do: {"config/entity_registry/update", %{entity_id: thing.entity}}

  defp question(thing, false), do: {"config/device_registry/update", %{device_id: thing.device}}
end
