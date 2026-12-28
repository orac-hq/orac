defmodule Orac.Chat.Order.Where do
  @moduledoc """
  Says whether a person has told in which room something has to start, when nobody knows where they are, eg because they speak to a phone.

  "Turn on the TV" can be for each room with one. Claude reads that it has to ask then (`Orac.Chat.Prompt`), and it mostly does. When it
  takes a room by itself, a TV can start beside somebody who sleeps. So the app looks at the words too, and in doubt it asks
  (`Orac.Chat.Call.asks?/2`).

  A room and a thing go by their names in the house. The words for more than one room, eg "everywhere", are English here, as all words of
  a person that the app reads.
  """

  alias Orac.Chat.{Call, Reply, Sentence}
  alias Orac.Chat.Order.{Names, Reader}
  alias Orac.House.{Device, Remote, Room, Tile}

  # With one of these, a person means each room, or at least several. "All" is none of them, because they also say "First of all" and
  # "That's all".
  @in_each_room ~r/\b(?:everywhere|rooms|(?:every|each) room|whole (?:house|home|flat|place))\b/

  # Many things are one of these, eg a kettle and a pump. So it does not make them alike.
  @says_little ~w(group switch)

  @typedoc """
  What was said until now. `said` is the message of the person, and `before` has the earlier ones, the last one at the end. `heard` is what
  they have heard last, or `nil`.
  """
  @type talk :: %{said: String.t(), heard: String.t() | nil, before: [String.t()]}

  @doc """
  The calls of one answer, where each one knows whether Claude has only guessed its room. It has not when one of these is so:

  - No other room has such a thing, or it belongs to the whole house.
  - It is for something that is on there already, eg "Pause the film". So nothing starts.
  - The words are the name of an activity that only this room has, eg "Watch TV" where another one has `Watch Samsung TV`.
  - They are for each room, eg with "everywhere".
  - Claude calls for such a thing in another room too, and the words can be for several things. "The TV" is one thing. So when Claude
    calls for a TV in each of two rooms, it has guessed both.
  - The newest words that speak of a room speak of this one. They have its name, or a thing that only this room has, eg "the reading lamp".
    So "And the ceiling light" after "Turn on the reading lamp" is for the same room.
  """
  @spec guessed([Call.t()], talk(), [Room.t()]) :: [Call.t()]
  def guessed(calls, talk, rooms) do
    names = Names.new(rooms, nil)
    about = about(talk, names)
    in_each_room? = Sentence.plain(talk.said) =~ @in_each_room
    one_thing? = one_thing?(talk.said, names)

    for call <- calls do
      told? =
        call.act not in [:push, :press] or call.room.house? or runs?(call) or
          call.room.id in about or only_there?(call, rooms) or its_name?(call, talk.said, rooms) or
          in_each_room? or (not one_thing? and for_another_room_too?(call, calls))

      %{call | guessed_room?: not told?}
    end
  end

  # A player says seldom that it is on. Its room has a remote while something runs there.
  defp runs?(%{act: :push, tile: %{state: state}}), do: state == :on
  defp runs?(%{device: nil, room: room}), do: room.remote != nil

  defp runs?(%{device: device, room: room} = call) do
    on? =
      if device.by_itself?, do: device.state == :on, else: room.remote != nil and not device.off?

    on? and Call.way(call) != :on
  end

  defp only_there?(call, rooms) do
    others = for room <- rooms, room.id != call.room.id, not room.house?, do: room
    not Enum.any?(others, fn room -> Enum.any?(things(room), &alike?(thing(call), &1)) end)
  end

  # "The TV" is one thing, and "the TVs" and "every TV" are more.
  defp one_thing?(said, names) do
    several = for {:kind, _kind, plural?} <- pieces(said, names), do: plural?
    several != [] and true not in several and not (Sentence.plain(said) =~ ~r/\b(?:every|each)\b/)
  end

  defp for_another_room_too?(call, calls) do
    Enum.any?(
      calls,
      &(&1.act == call.act and &1.room.id != call.room.id and alike?(thing(call), thing(&1)))
    )
  end

  defp its_name?(%{act: :push, tile: %{name: name}}, said, rooms) do
    same = for room <- rooms, tile <- room.tiles, in_words(tile.name) == in_words(name), do: tile
    match?([_only_one], same) and Reply.only?(said, [in_words(name)])
  end

  defp its_name?(_keys, _said, _rooms), do: false

  defp in_words(name), do: name |> Sentence.words() |> Enum.join(" ")

  defp things(room), do: room.tiles ++ room.devices ++ List.wrap(room.remote)

  # With no device, the keys are for what runs in the room.
  defp thing(%{act: :push, tile: tile}), do: tile
  defp thing(%{act: :press, device: nil, room: %{remote: remote}}), do: remote
  defp thing(%{act: :press, device: device}), do: device

  # Whether the same words can be for both, eg "I want to watch something" for `Watch TV` and `Watch Apple TV`, and "the lamp" for each light.
  defp alike?(%Tile{name: name}, %Tile{name: another, room_off?: false}),
    do: Enum.take(Sentence.words(name), 1) == Enum.take(Sentence.words(another), 1)

  defp alike?(%Device{} = one, %Device{} = another),
    do: one.name == another.name or Enum.any?(one.is -- @says_little, &(&1 in another.is))

  defp alike?(%Remote{}, %Remote{}), do: true
  defp alike?(_one, _another), do: false

  # The rooms of which the newest words speak that speak of any.
  defp about(%{said: said, heard: heard, before: before}, names) do
    earlier = before |> Enum.reverse() |> Enum.map(&rooms(&1, names))
    Enum.find([rooms(said, names), heard_of(heard, names) | earlier], [], &(&1 != []))
  end

  # After "What is on?", Orac can speak of several rooms. Only in a question, it can be each of them, eg before "The first one".
  defp heard_of(nil, _names), do: []

  defp heard_of(heard, names) do
    rooms = rooms(heard, names)
    question? = heard |> String.trim() |> String.ends_with?("?")
    if question? or match?([_only_one], rooms), do: rooms, else: []
  end

  # Each room that they name, and each one that alone has a thing that they name.
  defp rooms(text, names),
    do: for(piece <- pieces(text, names), room <- rooms_of(piece, names), uniq: true, do: room)

  defp pieces(text, names),
    do: text |> Sentence.without_name() |> Sentence.words() |> Reader.pieces(names)

  defp rooms_of({:room, id, _sure?}, _names), do: [id]
  defp rooms_of({:at, id}, _names), do: [id]
  defp rooms_of({:kind, kind, _plural?}, names), do: only_one({nil, kind}, names)
  defp rooms_of({how, name}, names) when how in [:name, :alone], do: only_one({name, nil}, names)
  defp rooms_of(_another_piece, _names), do: []

  defp only_one(what, names) do
    case Names.rooms_with(names, what) do
      [room] -> [room]
      _none_or_several -> []
    end
  end
end
