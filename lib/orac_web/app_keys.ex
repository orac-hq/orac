defmodule OracWeb.AppKeys do
  @moduledoc """
  The keys that a person pushes without a page, for the native app (native/apple): on the Lock Screen, in the Control Center
  and on the Home Screen.

  Each one does what a push on a tile does. So this has every tile whose push does something in the house: the activities,
  the Off of a room, and what goes on and off. A tile that only opens a page is not here.

  - `id`: the path of its file, eg `"home/kitchen/worktop"`.
  - `name`: its name from the files of the house.
  - `is`: what it is, as in `Orac.House.Device`. An activity is an `"activity"`, and an Off is an `"off"`. The app takes the
    first word that it has a picture for. On the Lock Screen, a key has nothing but this picture.
  - `state`: as in `Orac.House.Device`.
  """

  require Logger

  alias Orac.House
  alias Orac.House.{Device, Room, Tile}
  alias OracWeb.{Question, Tiles}

  @type t :: %{id: String.t(), name: String.t(), is: [String.t()], state: Device.state()}

  @type room :: %{id: String.t(), name: String.t(), keys: [t()]}

  @typedoc """
  What a push does. With `nil`, it does what the tile does. An activity and an Off have only that. With `:on` or `:off`, the
  thing goes on or off, however it is now.

  A phone can show an old state. So the native app says `:off` for a key that shows on, and that push never turns the thing on.
  """
  @type turn :: :on | :off | nil

  @doc "Every room that has such a key, in the order of the rooms."
  @spec of_rooms([Room.t()]) :: [room()]
  def of_rooms(rooms) do
    for room <- rooms,
        keys = for(thing <- room.tiles ++ room.devices, pushes?(thing), do: key(room, thing)),
        keys != [],
        do: %{id: room.id, name: room.name, keys: keys}
  end

  defp pushes?(%Tile{}), do: true
  defp pushes?(%Device{push: push}), do: push in [:acts, :asks]

  @doc """
  A push on the key with this id.

  `{:asks, key}` says that a person has to say yes first. Then nothing has gone out, and the app opens the page with the
  question (`question/3`). Any other key comes when the thing has done it, or after `waits` milliseconds. An activity can need
  longer, and its key is `:changing` then.
  """
  @spec push(String.t(), turn(), GenServer.name(), non_neg_integer()) ::
          {:ok, t()} | {:asks, t()} | {:error, :gone | :no_switch}
  def push(id, turn, house, waits) do
    # The house goes on to tell this process of each change. So it is one that ends with the push.
    fn -> push_and_wait(id, turn, house, waits) end |> Task.async() |> Task.await(:infinity)
  end

  defp push_and_wait(id, turn, house, waits) do
    :ok = House.subscribe(house)

    with {:ok, room, _thing} <- find(House.rooms(house), id, turn) do
      answer = do_push({room.id, id}, turn, house)

      case {settled(id, house, now() + waits), answer} do
        {nil, _answer} -> {:error, :gone}
        {key, {:error, :asks}} -> {:asks, key}
        {key, {:error, reason}} -> {:ok, log_refusal(key, reason)}
        {key, _on_its_way} -> {:ok, key}
      end
    end
  end

  defp do_push({room_id, id}, nil, house), do: House.push(room_id, id, house)
  defp do_push(target, :on, house), do: House.tap(target, :power_on, house)
  defp do_push(target, :off, house), do: House.tap(target, :power_off, house)

  defp log_refusal(key, reason) do
    Logger.warning("The house refused a push on #{key.id}: #{reason}")
    key
  end

  # A word of the house can be older than the push. So it only says that it is time to look again.
  defp settled(id, house, until) do
    key =
      with {:ok, room, thing} <- find(House.rooms(house), id),
           do: key(room, thing),
           else: (_gone -> nil)

    rest = until - now()

    if match?(%{state: :changing}, key) and rest > 0 do
      receive do
        {:rooms, _rooms} -> settled(id, house, until)
      after
        rest -> key
      end
    else
      key
    end
  end

  defp now, do: System.monotonic_time(:millisecond)

  @doc """
  What a page asks before this push, for `OracWeb.Question.new/2`, and the room of the key. It is `:error` when this house has
  no such push.
  """
  @spec question(String.t(), turn(), [Room.t()]) :: {:ok, Room.t(), Question.about()} | :error
  def question(id, turn, rooms) do
    case find(rooms, id, turn) do
      {:ok, room, _thing} -> {:ok, room, about({room.id, id}, turn)}
      {:error, _reason} -> :error
    end
  end

  # A yes does what the push wanted, and never the opposite.
  defp about(place, nil), do: {:push, place}
  defp about(place, :on), do: {:key, place, :power_on}
  defp about(place, :off), do: {:key, place, :power_off}

  defp find(rooms, id, turn) do
    case find(rooms, id) do
      {:ok, _room, %Tile{}} when turn != nil -> {:error, :no_switch}
      found_or_gone -> found_or_gone
    end
  end

  defp find(rooms, id) do
    Enum.find_value(rooms, {:error, :gone}, fn room ->
      thing = Enum.find(room.tiles ++ room.devices, &(&1.id == id))
      if thing && pushes?(thing), do: {:ok, room, thing}
    end)
  end

  defp key(room, thing),
    do: %{id: thing.id, name: thing.name, is: is(thing), state: state(thing, room)}

  # A lamp says for itself whether it answers. An activity does not, so there the room says it.
  defp state(%Tile{}, %Room{answering?: false}), do: :no_answer
  defp state(thing, room), do: Tiles.state(thing, room)

  defp is(%Tile{turns_off?: true}), do: ["off"]
  defp is(%Tile{}), do: ["activity"]
  defp is(%Device{is: is}), do: is
end
