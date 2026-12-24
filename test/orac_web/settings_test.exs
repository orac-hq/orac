defmodule OracWeb.SettingsTest do
  use ExUnit.Case, async: true

  # A person at home can run the app with the settings for development, so they have to be as safe as the others. No other
  # test sees them.
  for env <- [:dev, :test, :prod] do
    test "invariant: the settings for #{env} open no way in from outside" do
      settings = OracWeb.Endpoint |> settings(unquote(env))

      # The repo is public, so a key in it is no key.
      refute settings[:secret_key_base]
      # Its page runs commands on the computer of the app.
      refute settings[:debug_errors]
      # This sends the log to every open page.
      refute settings[:live_reload][:web_console_logger]
      assert settings[:check_origin] == {OracWeb.AtHome, :origin?, []}
    end
  end

  defp settings(module, env) do
    ["config/config.exs", "config/runtime.exs"]
    |> Enum.map(&Config.Reader.read!(&1, env: env))
    |> Enum.reduce(&Config.Reader.merge(&2, &1))
    |> get_in([:orac, module])
  end
end
