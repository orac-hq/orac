defmodule OracWeb.RoomOrder do
  @moduledoc """
  The order of the rooms on one screen. A person drags them into it on the page Settings (assets/js/room_order.js), and each
  page with a list of rooms has it.

  Nobody signs in for that, so each browser keeps its own order, in the cookie `room_order`, as it keeps the rooms that it does not
  show (`OracWeb.HiddenRooms`). Before a person has moved a room, the rooms stand as `Orac.House.rooms/1` gives them, with
  the empty ones last.

  The whole house always comes first, and nobody can move it.
  """

  alias Orac.House.Room
  alias OracWeb.HiddenRooms

  @typedoc """
  The ids of the rooms, and `...` before the empty ones at the end. It has none before a person has moved a room.

  As in the files of the house, `...` is the place of what has none of its own: a new room, and an empty one that has got its
  first device. An id can be of a room that is gone.
  """
  @type t :: [String.t()]

  @others "..."

  @doc "The rooms in this order. Those that come in the place of `...` have the empty ones after them."
  @spec sort([Room.t()], t()) :: [Room.t()]
  def sort(rooms, order) do
    others = rank(@others, order)

    Enum.sort_by(rooms, fn room ->
      rank = rank(room.id, order)
      {not room.house?, rank > others and empty?(room), rank}
    end)
  end

  @doc "The place of a room in this order. One that it does not have comes after all others."
  @spec rank(room_id :: String.t(), t()) :: non_neg_integer()
  def rank(id, order), do: Enum.find_index(order, &(&1 == id)) || length(order)

  @doc """
  The rooms, and apart from them the empty ones at the end. Only those are small names on the page of the rooms. An empty room
  that a person has moved above another one has a row there.
  """
  @spec split([Room.t()]) :: {[Room.t()], empty :: [Room.t()]}
  def split(rooms) do
    {empty, others} = rooms |> Enum.reverse() |> Enum.split_while(&empty?/1)
    {Enum.reverse(others), Enum.reverse(empty)}
  end

  @doc """
  The order after the room `id` has gone to the place where the room `there` is now. Those between the two make room. `rooms`
  are the rooms as the house has them. When one of the two is gone by now, the order stays as it is.

  Once the rooms stand as the house has them, the screen has no order of its own any more, and it follows the house again.
  """
  @spec move(t(), [Room.t()], id :: String.t(), there :: String.t()) :: t()
  def move(order, rooms, id, there) do
    of_the_house = HiddenRooms.choice(rooms)
    now = sort(of_the_house, order)

    with %Room{} = room <- Enum.find(now, &(&1.id == id)),
         place when place != nil <- Enum.find_index(now, &(&1.id == there)) do
      moved = now |> List.delete(room) |> List.insert_at(place, room)
      if moved == of_the_house, do: [], else: with_place_for_others(moved)
    else
      nil -> order
    end
  end

  defp with_place_for_others(rooms) do
    {placed, empty} = split(rooms)
    ids(placed) ++ [@others | ids(empty)]
  end

  defp ids(rooms), do: for(room <- rooms, do: room.id)

  defp empty?(room), do: Room.empty?(room) and not room.house?
end
