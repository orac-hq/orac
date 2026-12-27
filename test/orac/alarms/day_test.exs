defmodule Orac.Alarms.DayTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.Day

  test "invariant: a name and its number stand for the same day, also in a calendar" do
    monday = ~D[2026-02-02]
    assert Enum.map(1..7, &Day.name/1) == Day.names()

    for name <- Day.names() do
      date = Date.add(monday, Day.number(name) - 1)
      assert {name, Date.day_of_week(date)} == {name, Day.number(name)}
      assert Calendar.strftime(date, "%A") == String.capitalize(name)
    end
  end

  test "invariant: midnight ends its day, and each other time of the clock is on it" do
    friday = ~D[2026-02-06]

    for {time, shows} <- [
          {~T[00:01:00], ~N[2026-02-06 00:01:00]},
          {~T[07:00:00], ~N[2026-02-06 07:00:00]},
          {~T[23:59:00], ~N[2026-02-06 23:59:00]},
          {~T[00:00:00], ~N[2026-02-07 00:00:00]},
          # One that rings so long from now has seconds.
          {~T[00:00:12], ~N[2026-02-07 00:00:12]}
        ],
        do: assert({time, Day.at(friday, time), Day.of(shows)} == {time, shows, friday})
  end
end
