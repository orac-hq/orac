defmodule OracWeb.Ring do
  @moduledoc """
  The ring marks one tile of a page: the tile that the button A pushes. It is for a person who has buttons and no finger on
  the screen. A handheld shows it all the time, and any other screen does so from the first arrow on (assets/css/app.css).

  The arrows move the ring from tile to tile, and from row to row. At an edge the ring stays where it is.

  So each page needs its places here as rows, as they stand on the screen. A page that gets another number of columns, or
  another order of its tiles, needs the same change here. `OracWeb.HouseLive` keeps where the ring is. When that tile is gone,
  `place/2` finds another one.
  """

  alias Orac.House.{Panel, Room, Tile}
  alias OracWeb.{HiddenRooms, NewDevices, Tiles}

  # The settings have a key that is no room. The id of a room has two parts, eg `home/kitchen`, so no room has this one.
  @info {"settings", "info"}

  # As in assets/css/app.css, on a screen that shows the ring.
  @columns 3
  @columns_of_settings 2
  @columns_of_a_card 4

  @typedoc "A tile. In the list of the rooms, it is a room, by its id."
  @type place :: Tiles.place() | (room_id :: String.t())

  @type rows :: [[place()]]

  @doc "The places on the home page: the activities of its room are one row, however many there are."
  @spec of_remote([Room.t()], Room.t()) :: rows()
  def of_remote(rooms, room), do: [rooms |> Tiles.of_remote(room) |> Tiles.places()]

  @doc "The places on a panel. Its tiles are below its keys."
  @spec of_panel(Panel.t(), [Room.t()], Room.t()) :: rows()
  def of_panel(%Panel{rows: rows}, rooms, room),
    do:
      Enum.flat_map(
        rows,
        &(rooms |> Tiles.items(room, Enum.filter(&1, fn part -> tile?(part) end)) |> lines())
      )

  defp tile?(part), do: match?({:tile, _id, _word}, part)

  @doc """
  The places on the page with every room. `shown` are the rooms that it has.

  Each room begins a new row. What goes on and off there stands below each other, at the end of the rows of its activities.
  What is for the whole house is one row, with its activities first. What comes after the last room is one row too.
  """
  @spec among_rooms([Room.t()], [Room.t()], Tiles.silent()) :: rows()
  def among_rooms(rooms, shown, silent) do
    rows = Enum.flat_map(shown, &of_a_room(rooms, &1, silent))
    for [_ | _] = row <- rows ++ [Tiles.places(Tiles.last(rooms, silent))], do: row
  end

  defp of_a_room(rooms, room, silent) do
    tiles = Tiles.among_rooms(rooms, room, silent)
    switches = rooms |> Tiles.switches(room, silent) |> Tiles.places()
    if room.house?, do: [Tiles.places(tiles) ++ switches], else: beside(in_lines(tiles), switches)
  end

  defp beside(lines, switches) do
    count = max(length(lines), length(switches))

    for at <- Enum.take(0..count, count),
        do: Enum.at(lines, at, []) ++ Enum.slice(switches, at, 1)
  end

  @doc "The places on the page of the devices of a room: each group, and below it what is in it."
  @spec devices([Room.t()], Room.t(), Tiles.silent()) :: rows()
  def devices(rooms, room, silent) do
    for {group, items} <- Tiles.parts(rooms, room, silent),
        row <- lines(List.wrap(group)) ++ lines(items),
        do: row
  end

  defp lines(items), do: for([_ | _] = line <- in_lines(items), do: line)

  # The ring goes past what nobody can push, eg the name of a camera. But that takes its room in the line too.
  defp in_lines(items), do: items |> Enum.chunk_every(@columns) |> Enum.map(&Tiles.places/1)

  @doc "The places of the keys on a card about a new device."
  @spec on_a_card(NewDevices.t()) :: rows()
  def on_a_card(run), do: run |> NewDevices.places() |> Enum.chunk_every(@columns_of_a_card)

  @doc "The places in the settings: these rooms, and below them the way to the page Info."
  @spec settings([Room.t()]) :: rows()
  def settings(rooms) do
    places = for room <- rooms, do: HiddenRooms.place(room.id)
    Enum.chunk_every(places, @columns_of_settings) ++ [[@info]]
  end

  @doc "The place of the key in the settings that leads to the page Info."
  @spec info() :: Tiles.place()
  def info, do: @info

  @doc "The places in the list of these rooms. It has as many columns as the settings."
  @spec list([Room.t()]) :: rows()
  def list(rooms), do: rooms |> Enum.map(& &1.id) |> Enum.chunk_every(@columns_of_settings)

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
  The activities of a room that the ring goes to until a person chooses a tile: the one whose push failed, so that A tries
  it again, then the one that runs, then the first.
  """
  @spec wanted([Room.t()], Room.t()) :: [Tiles.place() | nil]
  def wanted(rooms, room) do
    tiles = Tiles.of_remote(rooms, room)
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
end
