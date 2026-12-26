defmodule Orac.House.Preview do
  @moduledoc """
  The rooms as the pages would show them with other files, eg with a text that nobody has saved yet.

  Everything there has its state of now. The house itself does not change, and nothing of this runs in its process. So a text
  that is half done can do no harm there.

  This is for the page Files, and that is for an administrator. So the rooms have their cameras too. A camera is only a tile there,
  with no picture.
  """

  alias Orac.Files.{Entities, Place}
  alias Orac.HomeAssistant
  alias Orac.House.{Plan, Remote, Room, Server, State}

  @enforce_keys [:rooms, :remotes]
  defstruct [:rooms, :remotes]

  @typedoc "`remotes` has the remote of each activity in the rooms, by its id, as if that activity ran."
  @type t :: %__MODULE__{rooms: [Room.t()], remotes: %{(activity_id :: String.t()) => Remote.t()}}

  @typedoc "What the pages show: a device or an activity of a room, or the room itself."
  @type shown ::
          {:device, room_id :: String.t(), device_id :: String.t()}
          | {:activity, room_id :: String.t(), Remote.t()}
          | {:room, room_id :: String.t()}

  @typedoc "What asks Home Assistant for states, as `Orac.HomeAssistant.states/1` does."
  @type ask :: ([Plan.t()] -> {:ok, HomeAssistant.reports()} | {:error, HomeAssistant.trouble()})

  @doc """
  The rooms of these houses, as far as Orac runs them: only the first house counts. `names` has what Home Assistant has, as in
  `Orac.Files.read/5`.

  The house has heard only of what is in its own rooms, so this asks Home Assistant for the rest. Without an answer, the thing
  is not in the rooms, as in the house itself.
  """
  @spec new([Place.t()], Entities.names(), GenServer.server(), ask()) :: t()
  def new([], _names, _house, _ask), do: %__MODULE__{rooms: [], remotes: %{}}

  def new([first | _others], names, house, ask) do
    plans = Plan.all(first)
    known = house |> Server.known() |> hear_new(plans, names, ask)
    remotes = for plan <- plans, one <- State.remotes(known, plan), into: %{}, do: {one.id, one}
    %__MODULE__{rooms: State.rooms_with_cameras(known, plans), remotes: remotes}
  end

  defp hear_new(known, plans, names, ask) do
    new? = &(not is_map_key(known.heard, &1) and (names == nil or is_map_key(names, &1)))

    with [_ | _] = plans <- Enum.filter(plans, &Enum.any?(&1.entities, new?)),
         {:ok, reports} <- ask.(plans) do
      for {entity, report} <- reports, new?.(entity), reduce: known do
        known -> known |> State.hear(entity, report) |> elem(1)
      end
    else
      _nothing_new_or_no_answer -> known
    end
  end

  @doc """
  What the pages show of these devices: the one with the most on its panel, and the first of several. So for the panel of all
  lamps, it is one with a level and colours, and no lamp in a plug.
  """
  @spec fullest(t(), [id :: String.t()]) :: shown() | nil
  def fullest(%{rooms: rooms} = preview, ids) do
    panels = for room <- rooms, one <- room.devices, into: %{}, do: {one.id, one.panel.rows}
    size = fn id -> panels |> Map.get(id, []) |> List.flatten() |> length() end
    ids |> Enum.sort_by(size, :desc) |> Enum.find_value(&find(preview, &1))
  end

  @doc "What the pages show of the device, the activity or the room with this id. It is `nil` when no page has it."
  @spec find(t(), id :: String.t()) :: shown() | nil
  def find(%{rooms: rooms, remotes: remotes}, id) do
    here? = &Enum.any?(&1, fn thing -> thing.id == id end)

    Enum.find_value(rooms, fn room ->
      cond do
        room.id == id -> {:room, id}
        here?.(room.devices) -> {:device, room.id, id}
        here?.(room.tiles) -> {:activity, room.id, remotes[id]}
        true -> nil
      end
    end)
  end
end
