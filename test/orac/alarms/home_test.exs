defmodule Orac.Alarms.HomeTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.{Alarm, Home}
  alias Orac.TestPuck

  # A Tuesday.
  @evening ~U[2026-02-03 20:00:00Z]

  # For seven in the next morning.
  @once %Alarm{
    id: "once",
    rings: {:once, ~N[2026-02-04 07:00:00]},
    device: "puck",
    room: "loft",
    since: @evening
  }

  @each %{@once | id: "each", rings: {:each, [1, 2, 3, 4, 5], ~T[07:00:00]}}

  describe "a new alarm beside another one" do
    test "success: at another time, on other days, or in another room, both stay" do
      for there <- [
            %{@once | rings: {:once, ~N[2026-02-04 07:30:00]}},
            %{@each | rings: {:each, [6, 7], ~T[07:00:00]}},
            %{@each | except: [~D[2026-02-04]]},
            %{@each | device: "attic puck", room: "attic"}
          ] do
        new = %{@once | id: nil}

        assert {there, beside([new], [there])} ==
                 {there, %{goes: [], comes: [new], rings: new, two: []}}
      end
    end

    test "invariant: of two at the same time, the one that repeats stays, whichever is new" do
      assert beside([@once], [@each]) == %{goes: [], comes: [], rings: @each, two: [@once]}

      assert beside([@each], [@once]) ==
               %{goes: [@once], comes: [@each], rings: @each, two: [@each]}
    end

    test "success: the one that stays can be on another voice device of the room" do
      there = %{@each | device: "another puck"}
      assert beside([@once], [there]) == %{goes: [], comes: [], rings: there, two: [@once]}
    end

    test "success: of two new ones at the same time, only one comes" do
      for new <- [[@once, @each], [@each, @once]],
          do: assert(beside(new, []) == %{goes: [], comes: [@each], rings: @each, two: []})
    end

    test "success: with no new one, all others stay" do
      assert beside([], [@once, @each]) == %{goes: [], comes: [], rings: nil, two: []}
    end
  end

  defp beside(new, others),
    do: Home.beside(new, others, struct(Home, [now: @evening] ++ TestPuck.clock()))
end
