defmodule Orac.TestCalls do
  @moduledoc """
  The calls of Claude, as Orac has read them. `Orac.ChatCase` has the same calls as a made-up Claude sends them, eg
  `Orac.ChatCase.press/3`.
  """

  alias Orac.Chat.Call

  @doc "A call of the tool with this name, in a house with these rooms."
  def read(name, input, rooms \\ []),
    do: Call.read(%{"id" => "call_1", "name" => name, "input" => input}, rooms)

  @doc "A call for an alarm, eg `alarm(do: \"set\", time: \"07:00\")`."
  def alarm(input),
    do: read("alarm", Map.new(input, fn {name, value} -> {to_string(name), value} end))
end
