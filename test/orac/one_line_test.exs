defmodule Orac.OneLineTest do
  use ExUnit.Case, async: true

  alias Orac.OneLine

  @breaks ["\n", "\r\n", "\t", "\0", "\u2028", "\u2029", "\n\n\u2028"]

  test "success: a text with none of them stays as it is, also with spaces at its ends" do
    for text <- ["Den TV", " Café  2 ", "東京", ""],
        do: assert({text, OneLine.one?(text), OneLine.of(text)} == {text, true, text})
  end

  test "success: one space takes the place of each break, and nothing does at the ends" do
    for break <- @breaks do
      assert {break, OneLine.of("Den#{break}TV")} == {break, "Den TV"}
      assert {break, OneLine.of("#{break}Den TV#{break}")} == {break, "Den TV"}
      assert {break, OneLine.of(break)} == {break, ""}
    end
  end

  test "failure: a text with a break is not one line" do
    for break <- @breaks, do: assert({break, OneLine.one?("Den#{break}TV")} == {break, false})
  end
end
