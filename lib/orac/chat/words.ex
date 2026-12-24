defmodule Orac.Chat.Words do
  @moduledoc """
  What a person gets to know about a chat with Claude, beside the words of Claude itself.

  The page shows these words, and the voice says them. So a person reads and hears the same Orac.
  """

  alias Orac.{Chat, Claude}

  @doc "Why no answer of Claude came, or not all of it."
  @spec trouble(Claude.trouble()) :: String.t()
  def trouble(:no_key), do: "Claude is not set up yet."
  def trouble(:no_money), do: "Claude has no credit left."
  def trouble(:limit), do: "Claude has done enough for today. All buttons still work."
  def trouble(:no_internet), do: "Claude cannot be reached."
  def trouble(:too_much), do: "Ask for one thing at a time."
  def trouble(:other), do: "Claude could not answer that."

  @doc "The question in a line of the kind `:ask`, eg `\"Turn off Samsung TV in Kitchen?\"`."
  @spec question(Chat.line()) :: String.t()
  def question(%{turns_off?: false} = ask), do: "#{place(ask)}: #{ask.text}?"
  def question(%{device: nil, room: room}), do: "Turn off #{room}?"
  def question(%{device: device, room: room}), do: "Turn off #{device} in #{room}?"

  @doc "What a line is about: a whole room, or one device in it."
  @spec place(Chat.line()) :: String.t()
  def place(%{room: room, device: nil}), do: room
  def place(%{room: room, device: device}), do: "#{room}, #{device}"
end
