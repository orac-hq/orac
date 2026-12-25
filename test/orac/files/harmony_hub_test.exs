defmodule Orac.Files.HarmonyHubTest do
  use ExUnit.Case, async: true

  alias Orac.Files

  @page File.read!("docs/harmony-hub.md")

  # A person writes these files in this order, and looks at Orac after each one.
  test "invariant: after each step of the page, Orac can read every file" do
    examples = Regex.scan(~r/`config\/([^`]+)`(?: is then)?:\n\n```\w+\n(.+?)^```$/ms, @page)

    Enum.reduce(examples, %{}, fn [_all, path, text], house ->
      house = Map.put(house, path, text)
      assert {path, mistakes(house)} == {path, []}
      house
    end)

    # An example with no path in front of it would be in no test.
    assert length(examples) == length(Regex.scan(~r/^```\w+$/m, @page))
  end

  defp mistakes(house) do
    {_houses, mistakes} = Files.read(house)
    mistakes
  end
end
