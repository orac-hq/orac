defmodule Orac.House.HeardTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Heard, State}

  @lamp "light.den"
  @on %{state: "on", attributes: %{}}

  defp known(report, linked? \\ true) do
    {_actions, state} = State.hear(%State{linked?: true}, @lamp, report)
    %{state | linked?: linked?}
  end

  test "success: it is the report of an entity that answers" do
    assert %{state: "on"} = Heard.now(known(@on), @lamp)
  end

  test "failure: it is nothing with no link, for one that is away, and before the first report" do
    away = %{@on | state: "unavailable"}

    for {known, entity} <- [
          {known(@on, false), @lamp},
          {known(away), @lamp},
          {known(@on), "light.loft"}
        ],
        do: assert(Heard.now(known, entity) == nil)
  end
end
