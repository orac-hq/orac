defmodule Orac.House.KeyTest do
  @moduledoc "What the log says of a key."

  use ExUnit.Case, async: true

  alias Orac.House.Key

  test "invariant: a number is only a number there, also by the name that a page sends" do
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
