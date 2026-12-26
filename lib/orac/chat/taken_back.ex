defmodule Orac.Chat.TakenBack do
  @moduledoc """
  What a person still has to hear of a sentence that they have taken back, eg because they said the wake word again before the answer.

  Nobody hears that answer, and Claude does not get the sentence again. A lamp shows by itself what became of it. An alarm, a timer and
  the shopping list do not. So the next answer says what has changed there, and also what Orac has not done, eg `"Orac did not set an
  alarm for seven in the morning."` Else somebody could count on an alarm that is not there. It also names each thing that gets hot and
  is still on, whatever became of its Off, because a person can go to bed or leave the house, and believe that it is off.

  Orac does none of it later. To say the wake word again can also be a no.
  """

  import Orac.Chat.Sentence

  alias Orac.Chat.{AlarmCall, Aloud, Call, Order, Words}
  alias Orac.House.Room
  alias Orac.Timers

  # Nobody wants to hear more of it than that.
  @most 3

  @doc """
  What is left to say of the sentence `said`: of the calls that are over, and of `calls`, which are not. Nobody waits for those any more,
  so they get the end `:not_done`.
  """
  @spec left(said :: String.t(), Aloud.did(), [Call.t()], [Room.t()]) :: Aloud.did()
  def left(said, did, calls, rooms) do
    not_over = for call <- calls, counts?(call, said, rooms), do: {call, :not_done}
    Enum.flat_map(did, &over(&1, rooms)) ++ not_over
  end

  defp counts?(call, said, rooms) do
    changes?(call) or still_hot?(call, rooms) or
      (first_half?(call) and not Order.only_asks?(said))
  end

  defp over({_call, :not_done} = one, _rooms), do: [one]

  # They have heard a question about this one, and they said no, or nothing.
  defp over({_call, outcome}, _rooms) when is_atom(outcome), do: []

  # It says of each name what became of it.
  defp over({_call, {:listed, _change}} = one, _rooms), do: [one]

  defp over({%{act: :press} = call, _outcome}, rooms),
    do: if(still_hot?(call, rooms), do: [{call, :not_done}], else: [])

  defp over({call, outcome} = one, _rooms) do
    cond do
      not changes?(call) -> []
      # The person has not heard the question of the app, and Claude does not look any more for what was not there.
      Aloud.asks?(outcome) or not Aloud.knows?(outcome) -> [{call, :not_done}]
      true -> [one]
    end
  end

  # Whether it is for something that no page of the rooms shows.
  defp changes?(%{act: :alarm, alarm: %{do: what}}), do: what != :list
  defp changes?(%{act: :timer, timer: %{do: what}}), do: what != :time_left
  defp changes?(%{act: :list, add: add, take_off: take_off}), do: add != [] or take_off != []
  defp changes?(_call), do: false

  # For "Wake me half an hour later", Claude first looks when that alarm rings.
  defp first_half?(call), do: match?(%{act: :alarm, alarm: %{do: :list}, more?: true}, call)

  # Whether it turns something off that gets hot, and that is not off yet.
  defp still_hot?(%{act: :press, device: %{} = device} = call, rooms),
    do: Call.way(call) == :off and not Call.off?(call, rooms) and gets_hot?(device, rooms)

  defp still_hot?(_call, _rooms), do: false

  # In a group, one such thing is enough.
  defp gets_hot?(%{is: is, members: members}, rooms) do
    in_it = for room <- rooms, device <- room.devices, device.id in members, do: device.is
    Enum.any?([is | in_it], &("heater" in &1))
  end

  @doc """
  The sentence about what Orac did not do, or none. When the person has said something again since, the later call says what became of it.
  `here` is the room of the person, or `nil`. That one needs no name.
  """
  @spec sentences(Aloud.did(), [Room.t()], here :: String.t() | nil) :: [String.t()]
  def sentences(did, rooms, here) do
    wishes =
      for {{call, :not_done}, number} <- Enum.with_index(did, 1),
          later = for({later, _outcome} <- Enum.drop(did, number), do: later),
          wish <- wishes(call, later, rooms, here),
          uniq: true,
          do: after_not(wish)

    if wishes == [], do: [], else: ["Orac did not #{wishes |> at_most() |> in_a_row("or")}."]
  end

  # Of the shopping list, it can be only some of the names.
  defp wishes(%{act: :list} = call, later, rooms, here) do
    again = for %{act: :list} = one <- later, name <- one.add ++ one.take_off, do: plain(name)
    [add, take_off] = for names <- [call.add, call.take_off], do: names |> not_in(again) |> few()

    for part <- [%{call | add: add, take_off: []}, %{call | add: [], take_off: take_off}],
        changes?(part),
        do: Words.wish(part, rooms, here)
  end

  defp wishes(call, later, rooms, here) do
    cond do
      Enum.any?(later, &again?(call, &1)) -> []
      # Its Off was only slow, or somebody has pushed its button.
      call.act == :press and Call.off?(call, rooms) -> []
      first_half?(call) -> ["Change any alarm"]
      true -> [call |> in_short() |> Words.wish(rooms, here)]
    end
  end

  # Behind "Orac did not", the words "but not tomorrow" would say the opposite.
  defp in_short(%{act: :alarm, alarm: wish} = call),
    do: %{call | alarm: %{wish | from: nil, but: []}}

  defp in_short(call), do: call

  defp not_in(names, again), do: Enum.reject(names, &(plain(&1) in again))

  defp few([]), do: []
  defp few(names), do: [Words.names(names)]

  # Whether the later call is for the same.
  defp again?(%{act: :alarm, alarm: %{do: :list}}, later),
    do: later.act == :alarm and changes?(later)

  defp again?(%{act: :alarm, alarm: wish}, %{act: :alarm, alarm: later}),
    do: AlarmCall.same?(wish, later)

  defp again?(%{act: :timer, timer: wish}, %{act: :timer, timer: later}),
    do: Timers.same?(wish, later)

  defp again?(%{act: :press, device: %{id: id}}, %{act: :press, device: %{} = later}),
    do: id in [later.id | later.members]

  defp again?(_call, _another_one), do: false

  # "Orac did not cancel all alarms" could mean that some of them are gone.
  defp after_not("Cancel all alarms" <> which), do: "cancel the alarms" <> which
  defp after_not(wish), do: small(wish)

  defp at_most(wishes) do
    case Enum.split(wishes, @most) do
      {_first, more} when length(more) < 2 -> wishes
      {first, more} -> first ++ ["do #{Timers.number(length(more))} more things"]
    end
  end
end
