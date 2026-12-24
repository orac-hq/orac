defmodule Orac.HomeAssistant.EntityId do
  @moduledoc """
  Finds an entity of Home Assistant by the name that the app has for it, eg `remote.living_room`.

  Home Assistant makes the id of an entity from the name of its device. It can put other words in
  front, eg the room, and those depend on what a person picks when they add the device. So the app
  has a name that says how the id ends, and `remote.downstairs_living_room` counts too. The part
  before the dot is always the same.
  """

  @doc """
  The id for this name, from all the ids.

  An id that is the name itself wins. If only longer ones end with it, there has to be one: with
  two, nobody can say which one is meant, and a key must not go to the wrong device.
  """
  @spec find(String.t(), [String.t()]) ::
          {:ok, String.t()} | {:error, :none | {:several, [String.t()]}}
  def find(name, ids) do
    case {name in ids, Enum.filter(ids, &named?(&1, name))} do
      {true, _longer_ones} -> {:ok, name}
      {false, [id]} -> {:ok, id}
      {false, []} -> {:error, :none}
      {false, several} -> {:error, {:several, Enum.sort(several)}}
    end
  end

  @doc "Whether an entity with this id can be the one with this name."
  @spec named?(String.t(), String.t()) :: boolean()
  def named?(name, name), do: true

  def named?(id, name) do
    [domain, ending] = String.split(name, ".", parts: 2)
    String.starts_with?(id, domain <> ".") and String.ends_with?(id, "_" <> ending)
  end
end
