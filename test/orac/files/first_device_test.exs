defmodule Orac.Files.FirstDeviceTest do
  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.Folder

  @page File.read!("docs/first-device.md")

  # A person copies these, and many do it in the made-up house first.
  test "invariant: each example on the page works in the made-up house" do
    {:ok, house} = Folder.read("priv/made-up-house")
    examples = Regex.scan(~r/`config\/([^`]+)`:\n\n```\w+\n(.+?)^```$/ms, @page)

    for [_all, path, text] <- examples do
      {_houses, mistakes} = house |> Map.put(path, text) |> Files.read()
      assert {path, mistakes} == {path, []}
    end

    # An example with no path in front of it would be in no test.
    assert length(examples) == length(Regex.scan(~r/^```\w+$/m, @page))
  end

  test "invariant: it begins with the file that is there" do
    path = "home/living-room/reading-lamp.device"
    assert @page =~ "`config/#{path}`:\n\n```yaml\n#{File.read!("priv/made-up-house/#{path}")}```"
  end
end
