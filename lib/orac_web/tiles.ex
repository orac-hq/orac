defmodule OracWeb.Tiles do
  @moduledoc """
  The tiles of a room, in the rows of its panel, and what stands behind each one.

  The pages draw their tiles from here, and the ring takes its places from here (`OracWeb.Ring`). So the ring goes to each
  tile that a person sees, and to no other one.

  - `place`: where the tile is: the id of the room whose panel has it, and the id of what it stands for.
  - `of`: what it stands for: the id of the room of that, and its id. A panel can name something of another room.
  - `name`: the word on the tile.
  - `path`: the page that a push opens, or `nil` when the push does the whole job.
  - `thing`: what it stands for.
  """

  use OracWeb, :verified_routes

  alias Orac.House.{Device, Panel, Room, Tile}

  @enforce_keys [:place, :of, :name, :path, :thing]
  defstruct [:place, :of, :name, :path, :thing]

  @type place :: {room_id :: String.t(), id :: String.t()}

  @type t :: %__MODULE__{
          place: place(),
          of: place(),
          name: String.t(),
          path: String.t() | nil,
          thing: Tile.t() | Device.t()
        }

  @typedoc "A tile, or a word in the file of the panel that nobody knows."
  @type item :: t() | {:unknown, word :: String.t()}

  @doc "The row of a room among all rooms, which can be empty, and the rows of its own page."
  @spec rows([Room.t()], Room.t()) :: {[item()], [[item()]]}
  def rows(rooms, room) do
    {first, others} = room.panel.rows |> Enum.map(&items(rooms, room, &1)) |> Enum.split(1)
    {Enum.concat(first), others}
  end

  @doc "What stands behind the parts of one row."
  @spec items([Room.t()], Room.t(), [Panel.part()]) :: [item()]
  def items(rooms, room, parts) do
    Enum.flat_map(parts, fn
      {:tile, id, word} -> rooms |> find({room.id, id}, word) |> List.wrap()
      {:unknown, word} -> [{:unknown, word}]
    end)
  end

  @doc "The tile at this place, or `nil` when what stands behind it is gone."
  @spec at([Room.t()], place()) :: t() | nil
  def at(rooms, place), do: find(rooms, place, nil)

  @doc "The places of these tiles, in their order."
  @spec places([item()]) :: [place()]
  def places(items), do: for(%__MODULE__{place: place} <- items, do: place)

  @doc "The id of the tile on a page."
  @spec dom_id(place()) :: String.t()
  def dom_id({room_id, id}), do: "tile-#{room_id}-#{id}"

  # An id counts first in the room whose panel has it.
  defp find(rooms, {at, id} = place, word) do
    {here, elsewhere} = Enum.split_with(rooms, &(&1.id == at))

    Enum.find_value(here ++ elsewhere, fn room ->
      with %{name: name} = thing <- Enum.find(room.tiles ++ room.devices, &(&1.id == id)) do
        %__MODULE__{
          place: place,
          of: {room.id, id},
          name: word || name,
          path: page(room, thing),
          thing: thing
        }
      end
    end)
  end

  defp page(room, %Device{id: id, panel: %Panel{rows: [_ | _]}}),
    do: ~p"/devices/#{room.id}/#{id}"

  defp page(_room, _no_panel), do: nil
end
