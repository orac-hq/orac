defmodule OracWeb.DesignTest do
  use ExUnit.Case, async: true

  # The app is the one home of its look, and design/ only shows it.
  test "invariant: the design system has each colour of the app, with its value, and no other one" do
    assert colours("design/system/README.md", ~r/^\| `(\w+)` +\| `(#\w+)` +\|/m) ==
             colours("assets/css/app.css", ~r/^ +--color-(\w+): (#\w+);$/m)
  end

  # The app can send only what is in priv/static, so it has a logo of its own.
  test "invariant: the logo in the app is the one of the brand" do
    assert File.read!("priv/static/images/logo-on-dark.svg") ==
             File.read!("design/brand/svg/logo/logo-on-dark.svg")
  end

  defp colours(file, line) do
    for [name, value] <- Regex.scan(line, File.read!(file), capture: :all_but_first),
        into: %{},
        do: {name, value}
  end
end
