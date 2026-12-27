defmodule Orac.TestState do
  @moduledoc """
  What a house knows (`Orac.House.State`), in a test of the functions alone. No process runs there.

  Most of what it hears makes Orac send nothing. These two give what the house knows after it, and the test ends when Orac wants to
  send something.
  """

  alias Orac.House.State

  @doc "Home Assistant says this of a thing."
  def hear(state, entity, report) do
    {[], state} = State.hear(state, entity, report)
    state
  end

  @doc "Home Assistant does not have this thing any more."
  def miss(state, entity) do
    {[], state} = State.miss(state, entity)
    state
  end
end
