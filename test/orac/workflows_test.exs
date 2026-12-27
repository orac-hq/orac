defmodule Orac.WorkflowsTest do
  use ExUnit.Case, async: true

  # A Mac at GitHub is slow to come, and a minute of it costs ten times a minute of the other computers there. So what needs
  # a Mac runs on a Mac of ours: test/apple.zsh, and the build of a file for macOS, which goes to a release afterwards.
  test "invariant: nothing of Orac runs on a Mac at GitHub" do
    # GitHub reads both endings.
    workflows = Path.wildcard(".github/workflows/*.{yml,yaml}")
    assert ".github/workflows/checks.yml" in workflows

    for workflow <- workflows, line <- workflow |> File.read!() |> String.split("\n") do
      refute line =~ ~r/macos-|xcode-/i, "#{workflow}: #{line}"
    end
  end
end
