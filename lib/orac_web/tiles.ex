defmodule OracWeb.Tiles do
  @moduledoc """
  The tiles of a room, in the rows of its panel, and what stands behind each one.

  The pages draw their tiles from here, and the ring takes its places from here (`OracWeb.Ring`). So the ring goes to each
  tile that a person sees, and to no other one.

  - `place`: where the tile is: the id of the room whose panel has it, and the id of what it stands for.
  - `of`: what it stands for: the id of the room of that, and its id. A panel can name something of another room.
  - `name`: the word on the tile.
  - `state`: as in `Orac.House.Device`.
  - `path`: the page that a push opens, or `nil` when the push does the whole job.
  - `more`: the page that the arrow beside it opens, or `nil` when it has no arrow.
  - `thing`: what it stands for.
  """

  use OracWeb, :verified_routes

  alias Orac.House.{Device, Panel, Room, Tile}

  @enforce_keys [:place, :of, :name, :state, :path, :more, :thing]
  defstruct [:place, :of, :name, :state, :path, :more, :thing]

  @type place :: {room_id :: String.t(), id :: String.t()}

  @type t :: %__MODULE__{
          place: place(),
          of: place(),
          name: String.t(),
          state: Device.state(),
          path: String.t() | nil,
          more: String.t() | nil,
          thing: Tile.t() | Device.t()
        }

  @typedoc "A tile, or a word in the file of the panel that nobody knows."
  @type item :: t() | {:unknown, word :: String.t()}

  @doc """
  The tiles of a room on a page, in the rows of its panel.

  - `:rooms`: its row among all rooms, which can be empty. While the kit of the room is silent, only what speaks for itself
    is there, eg the lights.
  - `:home`: the activities of the room, from all its rows, in one row. The remote has no place for more. A room keeps its
    remote when a person writes only devices into the first row.
  - `:devices`: everything else of the room: each device in that row that does not come again below, and then the other
    rows. The lights of the room together are not among them, because they have a place of their own above these tiles
    (`lights/2`).
  """
  @spec rows(:home | :rooms | :devices, [Room.t()], Room.t()) :: [[item()]]
  def rows(:rooms, rooms, %Room{answering?: answering?} = room) do
    for row <- first(rooms, room), do: Enum.filter(row, &(answering? or speaks?(&1)))
  end

  def rows(:home, rooms, %Room{panel: %Panel{rows: rows}} = room) do
    tiles =
      for row <- all(rooms, room, rows),
          Enum.any?(row, &activity?/1),
          item <- row,
          not device?(item),
          do: item

    [once(tiles)]
  end

  def rows(:devices, rooms, %Room{panel: %Panel{rows: rows}} = room) do
    {first, others} = rooms |> all(room, rows) |> Enum.split(1)
    below = for %__MODULE__{of: of} <- Enum.concat(others), do: of
    first = for row <- first, do: Enum.filter(row, &(device?(&1) and &1.of not in below))
    for [_ | _] = row <- without(first ++ others, {room.id, room.lights}), do: row
  end

  defp first(rooms, %Room{panel: %Panel{rows: rows}} = room),
    do: all(rooms, room, Enum.take(rows, 1))

  defp all(rooms, room, rows), do: Enum.map(rows, &items(rooms, room, &1))

  defp without(rows, of), do: for(row <- rows, do: Enum.reject(row, &match?(%{of: ^of}, &1)))

  # The first row and another one can name the same activity.
  defp once(items) do
    Enum.uniq_by(items, fn
      %__MODULE__{place: place} -> place
      {:unknown, word} -> word
    end)
  end

  defp activity?(item), do: match?(%__MODULE__{thing: %Tile{}}, item)
  defp device?(item), do: match?(%__MODULE__{thing: %Device{}}, item)

  defp speaks?(%__MODULE__{thing: %Device{state: state}}), do: state != nil
  defp speaks?(_activity_or_unknown), do: false

  @doc "Whether a room has something to watch, so that it has a remote. The whole house has none."
  @spec remote?([Room.t()], Room.t()) :: boolean()
  def remote?(_rooms, %Room{house?: true}), do: false

  def remote?(rooms, room), do: rows(:home, rooms, room) != [[]]

  @doc """
  Whether the house has a page for a remote: it has something to watch, or nobody has set up anything yet. That page then
  says so. In a house with only lamps, the page of the rooms is the first one.
  """
  @spec remotes?([Room.t()]) :: boolean()
  def remotes?(rooms),
    do: Enum.any?(rooms, &remote?(rooms, &1)) or Enum.all?(rooms, &(&1.panel.rows == []))

  @doc "The page with the devices of a room."
  @spec path(Room.t()) :: String.t()
  def path(%Room{id: id}), do: address(id)

  @doc """
  All lights of a room together, or `nil` in a room with no light. It is `nil` too when the only light there just goes on and
  off, because its own tile does the same.
  """
  @spec lights([Room.t()], Room.t()) :: t() | nil
  def lights(_rooms, %Room{lights: nil}), do: nil

  def lights(rooms, %Room{lights: id} = room) do
    lights = at(rooms, {room.id, id})
    below = for %__MODULE__{thing: %{id: id}} <- Enum.concat(rows(:devices, rooms, room)), do: id

    case lights.thing.panel.rows do
      [[{:tile, only, _word}]] -> if only not in below, do: lights
      _more_lights_or_a_level -> lights
    end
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

  defp find(rooms, {_room_id, id} = place, word) do
    Enum.find_value(rooms, fn room ->
      with %{name: name} = thing <- Enum.find(room.tiles ++ room.devices, &(&1.id == id)) do
        page = page(thing)
        acts? = match?(%Device{push: :acts}, thing)
        # On the page of their room, each of these lights has a tile of its own.
        more? = acts? and id != room.lights

        %__MODULE__{
          place: place,
          of: {room.id, id},
          name: word || name,
          state: state(room, thing),
          path: if(not acts?, do: page),
          more: if(more?, do: page),
          thing: thing
        }
      end
    end)
  end

  defp page(%Device{id: id, panel: %Panel{rows: [_ | _]}}), do: address(id)
  defp page(_no_panel), do: nil

  # An id is a path already.
  defp address(id), do: ~p"/devices/#{String.split(id, "/")}"

  # A television does not speak for itself, so it is silent with its room.
  defp state(%Room{answering?: false}, %Device{state: nil}), do: :no_answer
  defp state(_room, %{state: state}), do: state
end
