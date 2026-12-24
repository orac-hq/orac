defmodule Orac.Chat.Call do
  @moduledoc """
  One thing that Claude wants to do with the buttons of the page.

  `read/2` checks a call of a tool against the rooms, so what comes out of it names a room, a tile, a device and keys
  that exist. A call that does not fit becomes `:wrong`, with words for Claude.

  `asks?/1` says which calls need a yes of the person. It goes by what the house says of a tile and of a device, and nothing
  else in the chat decides that.
  """

  alias Orac.House.{Device, Key, Room, Tile}

  @enforce_keys [:id, :act]
  defstruct [:id, :act, :room, :tile, :device, :why, keys: []]

  @typedoc """
  - `id`: the name that Claude gave the call. Its result has the same one.
  - `act`: what to do. `:look` reads the rooms, or one `room` with what plays there. `:push` pushes `tile`, and `:press`
    presses `keys`, one after the other.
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
          keys: [Key.t() | String.t()]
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

  @doc """
  Whether the person has to say yes to this first, because it can turn a room or a device off, or because a file of the house
  says so.
  """
  @spec asks?(t()) :: boolean()
  def asks?(%{act: :push, tile: %{claude_asks?: asks?}}), do: asks?

  def asks?(%{act: :press, keys: keys, device: device, room: room}) do
    asks = asks(device || room.remote)
    Enum.any?(keys, &(&1 in asks))
  end

  def asks?(_call), do: false

  # While nothing runs, a call can have only the keys of a classic remote.
  defp asks(nil), do: Enum.filter(Key.remote(), &Key.turns_off?/1)
  defp asks(%{claude_asks: keys}), do: keys

  @doc "Whether it turns something off. A file can also say that another key asks first, eg the one that records."
  @spec turns_off?(t()) :: boolean()
  def turns_off?(%{act: :push, tile: %{turns_off?: turns_off?}}), do: turns_off?

  def turns_off?(%{act: :press, keys: keys, device: device, room: room}),
    do: Enum.any?(keys, &turns_off?(&1, device || room.remote))

  defp turns_off?(:power, %{state: :off}), do: false
  defp turns_off?(key, _what) when is_atom(key), do: Key.turns_off?(key)

  # Only its command says it of a key that the files alone have. What a file asks for by name can be anything.
  defp turns_off?(key, %{asks: asks, claude_asks: claude_asks}),
    do: key in claude_asks and key not in asks

  @doc """
  The calls in the order in which to do them.

  One that needs a yes can wait for a minute. So the others go before it, but not those of the same room: there, the
  order can matter, eg off and then an activity.
  """
  @spec in_order([t()]) :: [t()]
  def in_order(calls) do
    {at_once, later, _rooms} =
      Enum.reduce(calls, {[], [], []}, fn call, {at_once, later, rooms} ->
        if asks?(call) or room_id(call) in rooms,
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

  def text(%{act: :press, keys: keys, device: device, room: room}) do
    words = words(device || room.remote)

    keys
    |> Enum.chunk_by(& &1)
    |> Enum.map_join(", ", fn
      [key] -> word(key, words)
      [key | _more] = same -> "#{word(key, words)} × #{length(same)}"
    end)
  end

  # What a device or an activity calls its keys. While nothing runs, there are only the words of a remote.
  defp words(nil), do: %{}
  defp words(%{words: words}), do: words

  defp word(key, words), do: words[key] || Key.label(key)

  defp room_id(%{room: nil}), do: nil
  defp room_id(%{room: room}), do: room.id

  defp check("look", %{"room" => id}, rooms) do
    with {:ok, room} <- find(rooms, id, "room"), do: {:ok, act: :look, room: room}
  end

  defp check("look", _all_rooms, _rooms), do: {:ok, act: :look}

  defp check("push_tile", input, rooms) do
    with {:ok, room} <- find(rooms, input["room"], "room"),
         {:ok, tile} <- find(room.tiles, input["tile"], "tile") do
      {:ok, act: :push, room: room, tile: tile}
    end
  end

  defp check("press_keys", input, rooms) do
    with {:ok, room} <- find(rooms, input["room"], "room"),
         {:ok, device} <- device(room, input["device"]),
         {:ok, keys} <- keys(input["keys"], device, room.remote) do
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

  # An activity can start only by the call before this one. So each key of a classic remote is fine, also one that the
  # activity does not have.
  defp keys([_ | _] = names, device, remote) when length(names) <= @most_keys do
    {there, whose} =
      cond do
        device -> {device.has, device.name}
        remote -> {Key.remote() ++ remote.has, "what runs in a room"}
        true -> {Key.remote(), "what runs in a room"}
      end

    by_name = Map.new(there, &{to_string(&1), &1})

    case Enum.reject(names, &is_map_key(by_name, &1)) do
      [] -> {:ok, Enum.map(names, &by_name[&1])}
      unknown -> {:error, "#{inspect(unknown)}: no such key for #{whose}."}
    end
  end

  defp keys(_none_or_too_many, _device, _remote),
    do: {:error, "Give 1 to #{@most_keys} keys in a list."}
end
