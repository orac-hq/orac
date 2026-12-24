defmodule OracWeb.Ring do
  @moduledoc """
  The ring marks one tile of a page: the tile that the button A pushes.

  The arrows move the ring from tile to tile, and from row to row. At an edge the ring stays where
  it is.
  """

  alias Orac.House.{Device, Room, Tile}

  # As in assets/css/app.css, on a screen that shows the ring.
  @columns 4

  @typedoc "Where a tile is: the id of its room, and the id of what the tile stands for."
  @type place :: {String.t(), String.t()}
  @type rows :: [[place()]]

  @doc """
  The tiles of a page, in rows. On the home page the tiles of its room are one row. On a page with
  every room, each room begins a new row, and a room that does not answer has no tiles. There `what`
  gives what the page shows of a room: its tiles or its devices.
  """
  @spec rows(Room.t()) :: rows()
  def rows(%Room{id: id, tiles: tiles}), do: [places(id, tiles)]

  @spec rows([Room.t()], (Room.t() -> [Tile.t()] | [Device.t()])) :: rows()
  def rows(rooms, what) do
    for %Room{answering?: true} = room <- rooms,
        row <- Enum.chunk_every(what.(room), @columns),
        do: places(room.id, row)
  end

  @doc """
  The tile that has the ring: the first of `wanted` that is on the page, or else the first tile. It
  is `nil` when the page has no tiles.
  """
  @spec place(rows(), [place() | nil]) :: place() | nil
  def place(rows, wanted) do
    places = Enum.concat(rows)
    Enum.find(wanted, List.first(places), &(&1 in places))
  end

  @doc """
  The tiles of a room that the ring goes to until a person chooses one: the one whose push failed, so
  that A tries it again, then the activity that runs, then the first.
  """
  @spec wanted(Room.t()) :: [place()]
  def wanted(%Room{id: id, tiles: tiles} = room) do
    failed = Enum.find(tiles, &(&1.state == :failed))
    for %Tile{} = tile <- [failed, running(room), List.first(tiles)], do: {id, tile.id}
  end

  @doc "The tile of the activity that starts or runs, or `nil` when none does."
  @spec running(Room.t()) :: Tile.t() | nil
  def running(%Room{remote: nil}), do: nil

  def running(%Room{remote: remote, tiles: tiles}),
    do: Enum.find(tiles, &(&1.name == remote.name))

  @doc "The tile on that side of the one that has the ring."
  @spec move(rows(), place(), :up | :down | :left | :right) :: place()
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

  defp places(room_id, tiles), do: Enum.map(tiles, &{room_id, &1.id})
end
