defmodule Orac.HomeAssistant.Registry do
  @moduledoc """
  Changes which area of Home Assistant a thing is in. Home Assistant lets only an administrator do that. The log says what has
  changed.

  Home Assistant says in which room each thing is, and calls a room an area. So when a person says in Orac where a thing is
  (`Orac.SetUp.put/3`), or that the room in its file is the right one (`Orac.Editor.settle/3`), the thing goes into that area
  in Home Assistant. A new room becomes a new area there. Home Assistant tells of this only about a second later. Until then,
  `with_moves/2` puts the change on top of each older list. Without it, the thing would go back to its old room for that
  moment.

  `ask` sends one question and gives the answer, as `Orac.HomeAssistant.ask/2` does.
  """

  alias Orac.HomeAssistant
  alias Orac.HomeAssistant.Inventory

  require Logger

  @type ask :: (type :: String.t(), fields :: map() -> HomeAssistant.answer())

  @typedoc "Where things go. An area with no `id` is not there yet, and Home Assistant makes it first."
  @type to :: %{id: String.t() | nil, name: String.t()}

  @typedoc "What `move/4` has done, with the area that it gave. `at` is the time after that, by `System.monotonic_time/0`."
  @type done :: %{
          things: [Inventory.thing()],
          others: [Inventory.thing()],
          area: Inventory.area(),
          at: integer()
        }

  @doc """
  Puts these things into this area, and gives the area. It stops at the first one that Home Assistant does not take.

  The whole device of a thing goes there, as when a person moves it in Home Assistant. But a thing with an area of its own
  goes alone, and so does one whose device has a part among the `others`, eg the second outlet of a plug.

  Home Assistant moves a thing with no name of its own only with its device, eg the first outlet of some strips. Then the
  `others` of that device stay in the area that they have, and one that is in none goes along.
  """
  @spec move([Inventory.thing()], to(), others :: [Inventory.thing()], ask()) ::
          {:ok, Inventory.area()} | {:error, HomeAssistant.trouble()}
  def move(things, %{id: nil, name: name}, others, ask) do
    with {:ok, %{"area_id" => id}} <- ask.("config/area_registry/create", %{name: name}) do
      Logger.info("Home Assistant has a new area: #{name}")
      move(things, %{id: id, name: name}, others, ask)
    end
  end

  def move(things, area, others, ask) do
    things
    |> changes(area, others)
    |> Enum.reduce_while({:ok, area}, fn {what, area_id}, ok ->
      {type, fields} = question(what)

      case ask.(type, Map.put(fields, :area_id, area_id)) do
        {:ok, _entry} -> {:cont, ok}
        error -> {:halt, error}
      end
    end)
    |> tap(&log(&1, things))
  end

  defp log({:ok, area}, things) do
    entities = Enum.map_join(things, ", ", & &1.entity)
    Logger.info("Now in the area #{area.name} of Home Assistant: #{entities}")
  end

  defp log(_the_person_hears_why, _things), do: :ok

  @doc """
  The inventory with those of these moves that it cannot have yet, and these moves. Home Assistant tells of a move itself,
  but only about a second later. So lists that are older than a move do not undo it.
  """
  @spec with_moves(Inventory.t(), [done()]) :: {Inventory.t(), [done()]}
  def with_moves(inventory, moves) do
    moves = Enum.filter(moves, &Inventory.older?(inventory, &1.at))
    {Enum.reduce(moves, inventory, &with_move/2), moves}
  end

  defp with_move(%{things: things, area: area, others: others}, inventory) do
    changes = changes(things, area, others)
    things = for thing <- inventory.things, do: Enum.reduce(changes, thing, &change/2)
    %{inventory | areas: Enum.uniq_by(inventory.areas ++ [area], & &1.id), things: things}
  end

  defp change({{:entity, entity}, area}, %{entity: entity} = thing),
    do: %{thing | area: area, own_area?: area != nil}

  defp change({{:device, device}, area}, %{device: device, own_area?: false} = thing),
    do: %{thing | area: area}

  defp change(_of_another_thing, thing), do: thing

  # Which area each thing or device gets, one after the other.
  defp changes(things, area, others) do
    shared = for %{device: "" <> device} <- others, do: device

    things
    |> Enum.flat_map(fn thing ->
      if not thing.main? and (thing.own_area? or thing.device in [nil | shared]),
        do: [{{:entity, thing.entity}, area.id}],
        else: stay(others, thing) ++ no_own_area(thing) ++ [{{:device, thing.device}, area.id}]
    end)
    |> Enum.uniq()
  end

  defp stay(others, %{device: device}) do
    for %{device: ^device, main?: false, own_area?: false, area: "" <> area} = one <- others,
        do: {{:entity, one.entity}, area}
  end

  # An older version of Home Assistant can have given it one all the same, and it would stay there.
  defp no_own_area(%{main?: true, own_area?: true, entity: entity}),
    do: [{{:entity, entity}, nil}]

  defp no_own_area(_thing), do: []

  defp question({:entity, id}), do: {"config/entity_registry/update", %{entity_id: id}}
  defp question({:device, id}), do: {"config/device_registry/update", %{device_id: id}}
end
