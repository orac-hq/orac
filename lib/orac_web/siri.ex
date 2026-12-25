defmodule OracWeb.Siri do
  @moduledoc """
  A push on a key of the native app (`OracWeb.AppKeys`) that a person asks of Siri.

  Siri is an assistant to which a person speaks. So it does what Claude does then: it asks first in the same cases, eg before
  a room goes off, and it has the words of Orac's own voice. The rule and the words are in `Orac.Chat`. Siri has nothing of
  its own, and it says what `:says` has.

  A person can speak to a phone in any room, so Orac does not know in which one they are.
  """

  alias Orac.Chat.{Aloud, Call, Words}
  alias Orac.House
  alias Orac.House.{Device, Tile}
  alias OracWeb.AppKeys

  @person {:voice, nil}

  @typedoc "The key after the push, or as it is before the answer of the person, and what Siri says."
  @type key :: %{
          id: String.t(),
          name: String.t(),
          is: [String.t()],
          state: Device.state(),
          says: String.t()
        }

  @doc """
  Does what `OracWeb.AppKeys.push/5` does.

  With `{:asks, key}`, Siri asks the person what `says` has, and nothing has gone out. After a yes, the app comes again, and
  `yes` is that question. A question is about what is so now. So when it has other words by then, eg because somebody has
  changed the files of the house, the old yes counts for nothing, and Siri asks once more. And when there is nothing to ask any
  more, this is a push like any other.
  """
  @spec push(String.t(), AppKeys.turn(), yes :: String.t() | nil, GenServer.name(), timeout()) ::
          {:ok, key()} | {:asks, key()} | {:error, :gone | :no_switch}
  def push(id, turn, yes, house, waits) do
    rooms = House.rooms(house)

    with {:ok, room, thing} <- AppKeys.find(rooms, id, turn) do
      call = call(room, thing, turn)
      question = call |> Words.ask(rooms) |> Words.question()
      asks? = Call.asks?(call, @person)

      if asks? and yes != question,
        do: {:asks, room |> AppKeys.key(thing) |> says(question)},
        else: id |> AppKeys.push(turn, house, waits, asks?) |> answer(call, question, house)
    end
  end

  # What Claude would want of the house.
  defp call(room, %Tile{} = tile, nil),
    do: %Call{id: "siri", act: :push, room: room, tile: tile}

  defp call(room, %Device{} = device, turn),
    do: %Call{id: "siri", act: :press, room: room, device: device, keys: [turn || :power]}

  defp answer({:ok, key}, call, _question, house),
    do: {:ok, says(key, sentence(call, key, House.rooms(house)))}

  # Somebody has changed the files of the house in this moment.
  defp answer({:asks, key}, _call, question, _house), do: {:asks, says(key, question)}
  defp answer({:error, reason}, _call, _question, _house), do: {:error, reason}

  defp sentence(call, key, rooms) do
    [{call, outcome(call, key, rooms)}]
    |> Aloud.sentences(rooms, nil, NaiveDateTime.local_now())
    |> Enum.join(" ")
  end

  # An activity that still starts, or a tile with no state to show, is all that Orac knows then.
  defp outcome(%{act: :push} = call, _key, rooms) do
    case Call.tile_now(call, rooms) do
      %{state: state} when state in [nil, :on, :changing] -> {:pushed, state}
      _it_failed_or_is_gone -> {:refused, :no_answer}
    end
  end

  defp outcome(%{act: :press}, %{state: state}, _rooms) when state in [:failed, :no_answer],
    do: {:refused, :no_answer}

  defp outcome(%{act: :press}, _key, _rooms), do: {:pressed, %{end: :all}}

  defp says(key, words), do: Map.put(key, :says, words)
end
