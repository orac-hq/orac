defmodule Orac.Chat.Words do
  @moduledoc """
  What a person gets to know about a chat with Claude, beside the words of Claude itself.

  The page shows these words, and the voice says them. So a person reads and hears the same Orac. What only the voice says
  is in `Orac.Chat.Aloud`.

  A person talks to Orac. So a sentence names Claude only when the key, the credit or the connection of Claude needs something.
  """

  alias Orac.{Chat, Claude}
  alias Orac.Chat.Call
  alias Orac.House.Room

  @doc "Why no answer of Claude came, or not all of it."
  @spec trouble(Claude.trouble()) :: String.t()
  def trouble(:no_key), do: "Claude is not set up yet."
  def trouble(:no_money), do: "Claude has no credit left."
  def trouble(:limit), do: "Orac has done enough for today. All buttons still work."
  def trouble(:no_internet), do: "Claude cannot be reached."
  def trouble(:too_much), do: "Ask for one thing at a time."
  def trouble(:other), do: "Orac could not answer that."

  @doc "The line that asks a person about this call. `question/1` has its words."
  @spec ask(Call.t(), [Room.t()]) :: Chat.line()
  def ask(%{room: room, device: device} = call, rooms) do
    %{
      kind: :ask,
      room: room.name,
      device: device && device.name,
      text: Call.text(call),
      way: Call.way(call),
      on?: not Call.off?(call, rooms),
      answer: nil
    }
  end

  @doc """
  The question in a line of the kind `:ask`, eg `"Turn off Samsung TV in Kitchen?"` or `"Record on TV Box in Living Room?"`.
  Several lines are the Offs of several rooms, and they share a question.
  """
  @spec question(Chat.line() | [Chat.line(), ...]) :: String.t()
  def question([ask]), do: question(ask)
  def question([_ | _] = asks), do: "Turn off #{join(for ask <- asks, do: ask.room)}?"
  def question(%{way: nil} = ask), do: "#{ask.text}#{on(ask)} in #{ask.room}?"
  def question(%{way: way, device: nil} = ask), do: "Turn #{way} #{ask.room}?"
  def question(%{way: way} = ask), do: "Turn #{way} #{ask.device} in #{ask.room}?"

  defp on(%{device: nil}), do: ""
  defp on(%{device: device}), do: " on #{device}"

  @doc """
  What came of a no. `way` is how a yes would have turned the thing, or `nil` when it does something else. `off?` is whether
  the app knows that the thing is off.
  """
  @spec after_no(way :: :on | :off | nil, off? :: boolean()) :: String.t()
  def after_no(:off, false), do: "Left on"
  def after_no(:off, true), do: "Not turned off"
  def after_no(:on, true), do: "Left off"
  def after_no(:on, false), do: "Not turned on"
  def after_no(nil, _off?), do: "Not done"

  @doc "What a line is about: a whole room, or one device in it."
  @spec place(Chat.line()) :: String.t()
  def place(%{room: room, device: nil}), do: room
  def place(%{room: room, device: device}), do: "#{room}, #{device}"

  @doc """
  When a thing goes off by itself, eg `"until 22:15"`. A moment that is a day away or more has its day too, eg
  `"until Thu 22:15"`.
  """
  @spec until(NaiveDateTime.t(), now :: NaiveDateTime.t()) :: String.t()
  def until(off_at, now) do
    if soon?(off_at, now),
      do: Calendar.strftime(off_at, "until %H:%M"),
      else: Calendar.strftime(off_at, "until %a %H:%M")
  end

  @doc "Whether the hour alone says when that is, because it is less than a day away."
  @spec soon?(NaiveDateTime.t(), now :: NaiveDateTime.t()) :: boolean()
  def soon?(moment, now), do: NaiveDateTime.diff(moment, now, :day) < 1

  @doc "Some names in a row, eg `\"Kitchen, Bedroom, and Loft\"`."
  @spec join([String.t(), ...]) :: String.t()
  def join([name]), do: name
  def join([one, another]), do: "#{one} and #{another}"

  def join(names) do
    {names, [last]} = Enum.split(names, -1)
    "#{Enum.join(names, ", ")}, and #{last}"
  end
end
