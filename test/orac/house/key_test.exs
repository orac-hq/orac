defmodule Orac.House.KeyTest do
  @moduledoc "What a key can start, and what the log says of it."

  use ExUnit.Case, async: true

  alias Orac.House.{Device, Key}

  test "success: a key says how it turns a thing, and the one key for on and off says what the thing does" do
    for {key, turns, way} <- [
          {:power_on, nil, :on},
          {:power_off, :on, :off},
          {:sleep, nil, :off},
          {:power, :on, :on},
          {:power, :off, :off},
          {:power, nil, :either},
          {:mute, :on, nil},
          {"Shuffle", :on, nil}
        ],
        do: assert({key, turns, Key.way(key, struct(Device, turns: turns))} == {key, turns, way})
  end

  test "success: power, a level and a colour start something that is off or that does not say how it is" do
    for key <- [:power, :brightness_up, :colour_red, :speed_up],
        state <- [:off, nil] do
      assert {key, state, Key.starts?(key, state)} == {key, state, true}
      assert {key, Key.starts?(key, :on)} == {key, false}
    end
  end

  test "success: On, what gets warmer or moves, and a key of a file can start something at each time" do
    for key <- [:power_on, :temperature_up, :position_up, :position_down, "Shuffle"],
        state <- [:on, :off],
        do: assert({key, state, Key.starts?(key, state)} == {key, state, true})
  end

  test "success: each other key starts nothing, eg the ones of a remote" do
    others = [:power_off, :brightness_down, :speed_down, :temperature_down, :position_stop]

    for key <- Key.remote() ++ Key.sound() ++ Key.inputs() ++ Key.playing() ++ others,
        do: assert({key, Key.starts?(key, :off)} == {key, false})
  end

  test "invariant: a number is only a number in the log, also by the name that a page sends" do
    for number <- 0..9, name = "digit_#{number}" do
      assert Key.for_log(name) == "a number"
      assert Key.for_log(String.to_existing_atom(name)) == "a number"
    end
  end

  test "success: each other key has its name there" do
    assert Key.for_log(:volume_up) == ":volume_up"
    assert Key.for_log("Kids") == ~s("Kids")
  end

  test "invariant: a name with more than one line stays on its line" do
    assert Key.for_log("up\nThe house is on fire") == ~S("up\nThe house is on fire")
  end
end
