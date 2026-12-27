defmodule OracWeb.SentText do
  @moduledoc """
  What became of the last text that a page sent to a television. It is `nil` before the first one.

  - `room_id`: the room that got it. The page of any other room says nothing of it.
  - `word`: `:doing` until the house says `:ok` or `:failed`, as `Orac.House` describes it.
  - `settling?`: an Apple TV can say that its field is closed, for a moment, while a text goes in. So the page keeps
    the field open until a second after the word.

  It never has the text itself, because that can be a password.
  """

  alias Orac.House.Room

  @enforce_keys [:room_id, :word]
  defstruct [:room_id, :word, settling?: true]

  @type t :: %__MODULE__{
          room_id: String.t(),
          word: :doing | :ok | :failed,
          settling?: boolean()
        }

  @doc "What the page of this room says of its last text."
  @spec word(t() | nil, Room.t()) :: :doing | :ok | :failed | nil
  def word(%__MODULE__{room_id: id, word: word}, %Room{id: id}), do: word
  def word(_none_or_of_another_room, _room), do: nil

  @doc "What the page says when the device did not take the text. `text` is where it went (`field/2`)."
  @spec not_taken(text :: Orac.House.Remote.text()) :: String.t()
  def not_taken(%{device: device}), do: "#{device} did not take that text."

  @doc "Where a text goes in this room, as `Orac.House.Remote` says it, or `nil`."
  @spec field(t() | nil, Room.t()) :: Orac.House.Remote.text() | nil
  def field(_sent, %Room{remote: nil}), do: nil

  def field(%__MODULE__{room_id: id, settling?: true}, %Room{
        id: id,
        remote: %{text: %{field: :closed} = text}
      }),
      do: %{text | field: :open}

  def field(_sent, %Room{remote: %{text: text}}), do: text

  @doc "The same, when the room changes: a field that a person just opened begins with no word."
  @spec change(t() | nil, before :: Room.t(), now :: Room.t()) :: t() | nil
  def change(%__MODULE__{settling?: true} = sent, _before, _now), do: sent

  def change(sent, before, now) do
    if opens?(field(sent, before), field(sent, now)), do: nil, else: sent
  end

  defp opens?(%{field: :closed}, %{field: :open}), do: true
  defp opens?(_before, _now), do: false
end
