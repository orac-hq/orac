defmodule OracWeb.Ring do
  @moduledoc """
  The ring marks one tile of a page: the tile that the button A pushes.

  The arrows move the ring from tile to tile, and from row to row. At an edge the ring stays where
  it is.
  """

  alias Orac.House.{Room, Tile}
  alias OracWeb.Tiles

  # As in assets/css/app.css, on a screen that shows the ring.
  @columns 4

  @type rows :: [[Tiles.place()]]

  @doc """
  The places on a page, in rows. On the home page, the first row of its room is one row, however long it is. On a page with
  every room, each row of a room begins a new row, and a room that does not answer has none.
  """
  @spec rows(:home | :rooms | :devices, [Room.t()], Room.t()) :: rows()
  def rows(:home, rooms, room) do
    {first, _others} = Tiles.rows(rooms, room)
    [Tiles.places(first)]
  end

  def rows(page, rooms, _room) do
    for %Room{answering?: true} = room <- rooms,
        row <- of_room(page, Tiles.rows(rooms, room)),
        part <- row |> Tiles.places() |> Enum.chunk_every(@columns),
        do: part
  end

  defp of_room(:rooms, {first, _others}), do: [first]
  defp of_room(:devices, {_first, others}), do: others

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
  The tiles of a room that the ring goes to until a person chooses one: the one whose push failed, so
  that A tries it again, then the activity that runs, then the first.
  """
  @spec wanted([Room.t()], Room.t()) :: [Tiles.place() | nil]
  def wanted(rooms, room) do
    {first, _others} = Tiles.rows(rooms, room)
    failed = for %Tiles{thing: %Tile{state: :failed}} = tile <- first, do: tile
    running = with %Tile{id: id} <- running(room), do: {room.id, id}
    Tiles.places(failed) ++ [running | Tiles.places(first)]
  end

  @doc "The tile of the activity that starts or runs, or `nil` when none does."
  @spec running(Room.t()) :: Tile.t() | nil
  def running(%Room{remote: nil}), do: nil

  def running(%Room{remote: remote, tiles: tiles}),
    do: Enum.find(tiles, &(&1.name == remote.name))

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
