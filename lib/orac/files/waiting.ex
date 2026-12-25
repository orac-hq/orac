defmodule Orac.Files.Waiting do
  @moduledoc """
  What waits for a person: each thing that is in no room, and each plug and each switch that nobody has named.

  Home Assistant can have a lamp or a TV in no area. Then only a person knows where it is. And nobody but a person knows what
  is in a plug, or what a switch turns on.

  Each thing is there once. One with no room can wait for both answers.
  """

  alias Orac.Files.{Follow, Place, Word}
  alias Orac.HomeAssistant.Inventory

  @enforce_keys [:id, :entity, :name, :full_name, :kind, :room, :what?]
  defstruct [:id, :entity, :name, :full_name, :kind, :room, :what?]

  @typedoc """
  - `id`: the id of its device, or `nil` while it has no file.
  - `entity`: its entity ID. A file can name several, and then it is the first one that is there.
  - `name`: its name in its room, eg `"Light"` for the `"Hall Light"` in the hall.
  - `full_name`: its name for a page that does not show it in its room.
  - `kind`: a `:plug` is what Home Assistant calls an outlet. A `:switch` can be anything, eg a gate.
  - `room`: the id of its room, or that of the house when it belongs to the whole house. It is `nil` while it is in none.
  - `what?`: whether a person has to say what it is.
  """
  @type t :: %__MODULE__{
          id: String.t() | nil,
          entity: String.t(),
          name: String.t(),
          full_name: String.t(),
          kind: :tv | :player | :speaker | :light | :plug | :switch,
          room: String.t() | nil,
          what?: boolean()
        }

  # What a thing is when its type builds on one of these.
  @kinds [tv: "tv", player: "player", speaker: "speaker", light: "light"]

  @doc """
  What waits in the first house, because Orac runs that one. The things in no room come first, by their names, and then the
  others in the order of the rooms. What nobody sees is not there.

  `new` has the things with no file, as `Orac.Files.Follow.new_things/3` gives them. `inventory` is `nil` while nobody knows
  what Home Assistant has.
  """
  @spec all([Place.t()], [Follow.new_thing()], Inventory.t() | nil) :: [t()]
  def all(houses, new, inventory) do
    places = for house <- Enum.take(houses, 1), place <- house.rooms ++ [house], do: place

    order =
      for {%{id: id}, number} <- Enum.with_index(places), into: %{nil => -1}, do: {id, number}

    hidden = for %{show?: false, id: id} <- places, do: id

    (with_no_file(new) ++ with_a_file(places, inventory))
    |> Enum.reject(&(&1.room in hidden))
    |> Enum.sort_by(&{Map.get(order, &1.room, map_size(order)), Word.plain(&1.name), &1.entity})
  end

  # A thing in a room gets its file soon. When its type is known, nobody has to say anything about it.
  defp with_no_file(new) do
    for %{thing: thing, type: type, room: room} = one <- new, room == nil or type == nil do
      %__MODULE__{
        id: nil,
        entity: thing.entity,
        name: one.name,
        full_name: one.full_name,
        kind: kind(one.is, thing.class == "outlet"),
        room: room,
        what?: type == nil
      }
    end
  end

  # One that Home Assistant does not have any more is no question for a person.
  defp with_a_file(places, inventory) do
    there = inventory && MapSet.new(inventory.things, & &1.entity)

    for place <- places,
        %{named?: false, show?: true} = device <- place.devices,
        entity = Enum.find(device.entities, &(there == nil or &1 in there)) do
      %__MODULE__{
        id: device.id,
        entity: entity,
        name: device.name,
        full_name: device.full_name,
        kind: kind([], device.outlet?),
        room: place.id,
        what?: true
      }
    end
  end

  defp kind(is, outlet?) do
    other = if outlet?, do: :plug, else: :switch
    Enum.find_value(@kinds, other, fn {kind, type} -> if type in is, do: kind end)
  end
end
