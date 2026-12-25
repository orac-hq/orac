defmodule Orac.Files.AreasTest do
  use ExUnit.Case, async: true

  alias Orac.Files.Areas

  # The area that a person means with this name.
  defp named(name, areas),
    do: Areas.named(name, for({id, name} <- areas, do: %{id: id, name: name}))[:id]

  test "success: only the letters and the digits of a name count" do
    for name <- ["Living Room", "living room", "LivingRoom", "Living-Room", " Living  Room"],
        do: assert(named(name, a: "Loft", b: "Living Room") == :b)

    assert named("Living Room 2", b: "Living Room") == nil
    assert named("Living", b: "Living Room") == nil
  end

  test "success: the one with exactly this name comes before one that only looks the same" do
    assert named("Living Room", a: "Livingroom", b: "Living Room") == :b
  end

  test "success: a name can have no letter" do
    assert named("🛋", a: "🛁", b: "🛋") == :b
    assert named("🛋", a: "🛁") == nil
  end

  test "success: the area for a room has the name by which Orac finds the room" do
    assert Areas.new(%{area: nil, name: "Loft"}) == %{id: nil, name: "Loft"}
    assert Areas.new(%{area: "Attic", name: "Up There"}) == %{id: nil, name: "Attic"}
  end
end
