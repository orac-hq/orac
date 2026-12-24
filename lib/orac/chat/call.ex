defmodule Orac.Chat.Call do
  @moduledoc """
  One thing that Claude wants to do with the buttons of the page.

  `read/2` checks a call of a tool against the rooms, so what comes out of it names a room, a tile, a device and keys
  that exist. A call that does not fit becomes `:wrong`, with words for Claude.

  `turns_off?/1` says which calls need a yes of the person. Nothing else in the app decides that.
  """

  alias Orac.House.{Device, Key, Room, Tile}

  @enforce_keys [:id, :act]
  defstruct [:id, :act, :room, :tile, :device, :why, keys: []]

  @typedoc """
  - `id`: the name that Claude gave the call. Its result has the same one.
  - `act`: what to do. `:look` reads the rooms, `:push` pushes `tile`, and `:press` presses `keys`, one after the
    other.
  - `device`: the one that gets the keys, or `nil` for what runs in the room.
  - `why`: what does not fit, for a call that is `:wrong`.
  """
  @type t :: %__MODULE__{
          id: String.t(),
          act: :look | :push | :press | :wrong,
          room: Room.t() | nil,
          tile: Tile.t() | nil,
          device: Device.t() | nil,
          why: String.t() | nil,
          keys: [Key.t()]
        }

  # One call has so many keys at most. A person who holds a key for louder gets as far with it.
  @most_keys 10

  @spec most_keys() :: pos_integer()
  def most_keys, do: @most_keys

  @doc "Reads a call of a tool, as the Claude API gives it."
  @spec read(map(), [Room.t()]) :: t()
  def read(%{"id" => id, "name" => name, "input" => input}, rooms) do
    case check(name, input, rooms) do
      {:ok, fields} -> struct!(%__MODULE__{id: id, act: nil}, fields)
      {:error, why} -> %__MODULE__{id: id, act: :wrong, why: why}
    end
  end

  @doc "Whether this can turn a room or a device off. Then the person has to say yes to it first."
  @spec turns_off?(t()) :: boolean()
  def turns_off?(%{act: :push, tile: %{id: "off"}}), do: true
  def turns_off?(%{act: :press, keys: keys}), do: Enum.any?(keys, &Key.turns_off?/1)
  def turns_off?(_call), do: false

  @doc """
  The calls in the order in which to do them.

  One that needs a yes can wait for a minute. So the others go before it, but not those of the same room: there, the
  order can matter, eg off and then an activity.
  """
  @spec in_order([t()]) :: [t()]
  def in_order(calls) do
    {at_once, later, _rooms} =
      Enum.reduce(calls, {[], [], []}, fn call, {at_once, later, rooms} ->
        if turns_off?(call) or room_id(call) in rooms,
          do: {at_once, [call | later], [room_id(call) | rooms]},
          else: {[call | at_once], later, rooms}
      end)

    Enum.reverse(at_once) ++ Enum.reverse(later)
  end

  @doc "What a press belongs to, as `Orac.House.tap/3` takes it."
  @spec target(t()) :: Orac.House.target()
  def target(%{room: room, device: nil}), do: room.id
  def target(%{room: room, device: device}), do: {room.id, device.id}

  @doc "What it does, in the words of the page, eg `\"Watch Apple TV\"` or `\"Volume up × 3\"`."
  @spec text(t()) :: String.t()
  def text(%{act: :push, tile: tile}), do: tile.name

  def text(%{act: :press, keys: keys}) do
    keys
    |> Enum.chunk_by(& &1)
    |> Enum.map_join(", ", fn
      [key] -> Key.label(key)
      [key | _more] = same -> "#{Key.label(key)} × #{length(same)}"
    end)
  end

  defp room_id(%{room: nil}), do: nil
  defp room_id(%{room: room}), do: room.id

  defp check("look", _input, _rooms), do: {:ok, act: :look}

  defp check("push_tile", input, rooms) do
    with {:ok, room} <- find(rooms, input["room"], "room"),
         {:ok, tile} <- find(room.tiles, input["tile"], "tile") do
      {:ok, act: :push, room: room, tile: tile}
    end
  end

  defp check("press_keys", input, rooms) do
    with {:ok, room} <- find(rooms, input["room"], "room"),
         {:ok, device} <- device(room, input["device"]),
         {:ok, keys} <- keys(input["keys"], device) do
      {:ok, act: :press, room: room, device: device, keys: keys}
    end
  end

  defp check(name, _input, _rooms), do: {:error, "There is no tool #{inspect(name)}."}

  defp find(things, id, kind) do
    case Enum.find(things, &(&1.id == id)) do
      nil -> {:error, "There is no #{kind} #{inspect(id)} there. There is: #{ids(things)}."}
      thing -> {:ok, thing}
    end
  end

  defp ids([]), do: "none"
  defp ids(things), do: Enum.map_join(things, ", ", & &1.id)

  defp device(_room, nil), do: {:ok, nil}
  defp device(room, id), do: find(room.devices, id, "device")

  # The keys of an activity are those of a classic remote. Its hub, or its player, may not have all of them.
  defp keys([_ | _] = names, device) when length(names) <= @most_keys do
    {there, whose} =
      if device, do: {device.has, device.name}, else: {Key.remote(), "what runs in a room"}

    by_name = Map.new(there, &{Atom.to_string(&1), &1})

    case Enum.reject(names, &is_map_key(by_name, &1)) do
      [] -> {:ok, Enum.map(names, &by_name[&1])}
      unknown -> {:error, "#{inspect(unknown)}: no such key for #{whose}."}
    end
  end

  defp keys(_none_or_too_many, _device), do: {:error, "Give 1 to #{@most_keys} keys in a list."}
end
