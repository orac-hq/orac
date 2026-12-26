defmodule OracWeb.Question do
  @moduledoc """
  The question that comes before a push or a key, because the file of a thing says `ask`, eg for a freezer.

  `Orac.House` sends nothing then, and gives `{:error, :asks}`. The page shows the question on a card
  (`OracWeb.Screens.question_card/1`). Only after a yes it asks the house once more. Anything else that a person does takes the
  question back. The page Files has questions of its own (`OracWeb.FileQuestion`), on the same card.

  A question is about what is so now. When somebody else turns the freezer off meanwhile, there is nothing to answer any
  more (`keep/2`). So a yes never does something else than its words say.
  """

  alias Orac.Chat.Words
  alias Orac.House
  alias Orac.House.{Device, Key, Remote, Room, Tile}
  alias OracWeb.{FileQuestion, Tiles}

  @enforce_keys [:about, :text, :answers]
  defstruct [:about, :text, :answers, :says, :now, yes?: false, alike?: false]

  @typedoc "What a person tried: a push on a tile, or a key, or something with a file."
  @type about ::
          {:push, Tiles.place()}
          | {:key, House.target(), House.key()}
          | {:phone, id :: String.t()}
          | FileQuestion.about()

  @typedoc "The words for no, and those for yes."
  @type answers :: {no :: String.t(), yes :: String.t()}

  @typedoc """
  - `text`: the question, eg `"Turn off Freezer?"`.
  - `says`: what a person has to know before the answer, or `nil`.
  - `now`: what must stay as it is until the answer, beside the words.
  - `yes?`: whether the ring is on the yes. It starts on the no.
  - `alike?`: whether both answers have the same look, because neither of them is the careful one.
  """
  @type t :: %__MODULE__{
          about: about(),
          text: String.t(),
          answers: answers(),
          says: String.t() | nil,
          now: term(),
          yes?: boolean(),
          alike?: boolean()
        }

  @doc "The question about this, or `nil` when it needs no yes now."
  @spec new(about(), [Room.t()]) :: t() | nil
  def new({:push, place} = about, rooms) do
    case Tiles.at(rooms, place) do
      %Tiles{thing: %Device{push: :asks} = device} ->
        turn(about, way(:power, device), device.name, device.off?)

      %Tiles{thing: %Tile{asks?: true} = tile, state: state, of: {room_id, _id}} ->
        of_tile(about, tile, Enum.find(rooms, &(&1.id == room_id)), state == :on)

      _it_asks_nobody_or_is_gone ->
        nil
    end
  end

  def new({:key, target, key} = about, rooms) do
    with {name, %{asks: asks} = thing} <- find(rooms, target),
         true <- key in asks do
      case way(key, thing) do
        nil -> other(about, "#{name}: #{thing.words[key] || Key.label(key)}", thing.id)
        way -> turn(about, way, name, match?(%Device{off?: true}, thing))
      end
    else
      _it_asks_nobody_or_is_gone -> nil
    end
  end

  @doc "The question while it is still the same, and else `nil`."
  @spec keep(t() | nil, [Room.t()]) :: t() | nil
  def keep(nil, _rooms), do: nil

  def keep(%__MODULE__{about: about} = question, rooms),
    do: if(new(about, rooms) == %{question | yes?: false}, do: question)

  @doc """
  The words for the two answers. `way` is how a yes turns the thing, or `nil` when it does something else. `off?` is whether
  the app knows that the thing is off. `several?` is for an activity that turns more than one thing off.
  """
  @spec answers(way :: :on | :off | nil, off? :: boolean(), several? :: boolean()) :: answers()
  def answers(way, off?, several? \\ false)
  def answers(:off, false, false), do: {"No, leave it on", "Yes, turn it off"}
  def answers(:off, true, false), do: {"No", "Yes, turn it off"}
  def answers(:off, false, true), do: {"No, leave them on", "Yes, turn them off"}
  def answers(:off, true, true), do: {"No", "Yes, turn them off"}
  def answers(:on, true, _several?), do: {"No, leave it off", "Yes, turn it on"}
  def answers(:on, false, _several?), do: {"No", "Yes, turn it on"}
  def answers(nil, _off?, _several?), do: {"No", "Yes"}

  # An activity can turn more off than its own room. Then the question has all these names.
  defp of_tile(about, %{turns_off?: true, goes_off: []}, room, on?),
    do: turn(about, :off, room.name, on?)

  defp of_tile(about, %{turns_off?: true, goes_off: names}, _room, on?),
    do: turn(about, :off, Words.join(names), on?, match?([_, _ | _], names))

  defp of_tile(about, %{name: name, goes_off: []}, _room, on?), do: other(about, name, on?)

  defp of_tile(about, %{name: name, goes_off: names}, _room, on?),
    do: other(about, Words.and_off(name, names), on?)

  defp turn(about, way, name, off?, several? \\ false) do
    answers = answers(way, off?, several?)
    %__MODULE__{about: about, text: "Turn #{way} #{name}?", answers: answers}
  end

  defp other(about, words, now),
    do: %__MODULE__{about: about, text: "#{words}?", answers: answers(nil, false), now: now}

  # What a key belongs to, with the name that a person knows for it.
  defp find(rooms, {room_id, id}) do
    with %Room{devices: devices} <- Enum.find(rooms, &(&1.id == room_id)),
         %Device{name: name} = device <- Enum.find(devices, &(&1.id == id)),
         do: {name, device}
  end

  defp find(rooms, room_id) do
    with %Room{name: name, remote: %Remote{} = remote} <- Enum.find(rooms, &(&1.id == room_id)),
         do: {name, remote}
  end

  # One key for on and off. Nobody knows what it does to a TV behind a hub. When the last push of a lamp failed, its state
  # does not say whether it is on, but its Off asks only while it is.
  defp way(:power, %Device{off?: true}), do: :on

  defp way(:power, %Device{push: push, asks: asks}) when push != :opens,
    do: if(:power_off in asks, do: :off, else: :on)

  defp way(:power_on, _thing), do: :on
  defp way(key, _thing) when key in [:power_off, :sleep], do: :off
  defp way(_another_key, _thing), do: nil
end
