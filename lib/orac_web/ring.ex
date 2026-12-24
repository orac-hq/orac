defmodule OracWeb.Ring do
  @moduledoc """
  The ring marks one tile of a page: the tile that the button A pushes.

  The arrows move the ring from tile to tile, and from row to row. At an edge the ring stays where
  it is.
  """

  alias Orac.House.{Panel, Room, Tile}
  alias OracWeb.Tiles

  # As in assets/css/app.css, on a screen that shows the ring: the tiles of all rooms, and those of one room.
  @among_rooms 4
  @in_a_room 3

  @type rows :: [[Tiles.place()]]

  @doc """
  The places on a page, in rows.

  On the home page, the row of its room is one row, however long it is. On the page with every room, each room begins a new
  row. The page of the devices has the lights of the room together above its tiles. A panel has its tiles below its keys.
  """
  @spec rows(:home | :rooms | :devices | Panel.t(), [Room.t()], Room.t()) :: rows()
  def rows(:home, rooms, room), do: Enum.map(Tiles.rows(:home, rooms, room), &Tiles.places/1)

  def rows(:rooms, rooms, _room),
    do: Enum.flat_map(rooms, &in_rows(Tiles.rows(:rooms, rooms, &1), @among_rooms))

  def rows(:devices, rooms, room) do
    lights = rooms |> Tiles.lights(room) |> List.wrap()
    in_rows([lights | Tiles.rows(:devices, rooms, room)], @in_a_room)
  end

  def rows(%Panel{rows: rows}, rooms, room) do
    tiles = for row <- rows, do: Tiles.items(rooms, room, Enum.filter(row, &tile?/1))
    in_rows(tiles, @in_a_room)
  end

  defp tile?(part), do: match?({:tile, _id, _word}, part)

  defp in_rows(rows, columns),
    do: for(row <- rows, part <- row |> Tiles.places() |> Enum.chunk_every(columns), do: part)

  @doc """
  The tile that has the ring: the first of `wanted` that is on the page, or else the first tile. It
  is `nil` when the page has no tiles.
  """
  @spec place(rows(), [Tiles.place() | nil]) :: Tiles.place() | nil
  def place(rows, wanted) do
    places = Enum.concat(rows)
    Enum.find(wanted, List.first(places), &(&1 in places))
  end

  @doc """
  The tiles of a room on a page that the ring goes to until a person chooses one: the one whose push failed, so
  that A tries it again, then the activity that runs, then the first.
  """
  @spec wanted(:home | :rooms, [Room.t()], Room.t()) :: [Tiles.place() | nil]
  def wanted(page, rooms, room) do
    tiles = Enum.concat(Tiles.rows(page, rooms, room))
    failed = for %Tiles{state: :failed} = tile <- tiles, do: tile
    running = with %Tile{id: id} <- running(room), do: {room.id, id}
    Tiles.places(failed) ++ [running | Tiles.places(tiles)]
  end

  @doc "The tile of the activity that starts or runs, or `nil` when none does."
  @spec running(Room.t()) :: Tile.t() | nil
  def running(%Room{remote: nil}), do: nil

  def running(%Room{remote: remote, tiles: tiles}),
    do: Enum.find(tiles, &(&1.id == remote.id))

  @doc "The tile on that side of the one that has the ring."
  @spec move(rows(), Tiles.place(), :up | :down | :left | :right) :: Tiles.place()
  def move(rows, place, direction) do
    at = Enum.find_index(rows, &(place in &1))
    column = rows |> Enum.at(at) |> Enum.find_index(&(&1 == place))
    {at, column} = step(direction, at, column)
    rows |> nearest(at) |> nearest(column)
  end

  defp step(:up, at, column), do: {at - 1, column}
  defp step(:down, at, column), do: {at + 1, column}
  defp step(:left, at, column), do: {at, column - 1}
  defp step(:right, at, column), do: {at, column + 1}

  # Past an end, it is the item at that end. So the ring also finds its place in a shorter row.
  defp nearest(list, at), do: Enum.at(list, max(at, 0)) || List.last(list)
end
