defmodule Orac.TestCalls do
  @moduledoc """
  The calls of Claude, as Orac has read them, and what comes of a change of the shopping list. `Orac.ChatCase` has the same calls as a
  made-up Claude sends them, eg `Orac.ChatCase.press/3`.
  """

  alias Orac.Chat.Call
  alias Orac.ShoppingList

  @doc "A call of the tool with this name, in a house with these rooms."
  def read(name, input, rooms \\ []),
    do: Call.read(%{"id" => "call_1", "name" => name, "input" => input}, rooms)

  @doc "A call for an alarm, eg `alarm(do: \"set\", time: \"07:00\")`."
  def alarm(input),
    do: read("alarm", Map.new(input, fn {name, value} -> {to_string(name), value} end))

  @doc """
  What comes of a change of the shopping list with these things in it, eg `list_change(added: ["Milk"])`. All other fields have none.
  Which fields there are, `Orac.ShoppingList.change/3` says itself, and with a wrong name, this raises.
  """
  def list_change(changes) do
    {:ok, nothing} = ShoppingList.change([], [], &empty_list/2)
    for {field, things} <- changes, reduce: nothing, do: (all -> %{all | field => things})
  end

  # What Home Assistant says of a shopping list with nothing on it.
  defp empty_list("config/entity_registry/list", %{}) do
    list = %{"entity_id" => "todo.list", "platform" => "shopping_list", "disabled_by" => nil}
    {:ok, [list]}
  end

  defp empty_list("todo/item/list", %{entity_id: "todo.list"}), do: {:ok, %{"items" => []}}
end
