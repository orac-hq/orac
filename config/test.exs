import Config

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :orac, OracWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  server: false

config :orac, OracWeb.Sidebar, server: false

# `mix release` writes these names, and `OracWeb.OldPage` compares them with those of an open page.
for door <- [OracWeb.Endpoint, OracWeb.Sidebar] do
  config :orac, door,
    cache_static_manifest_latest: %{
      "assets/css/app.css" => "assets/css/app-now.css",
      "assets/js/app.js" => "assets/js/app-now.js"
    }
end

# `mix test --partitions` can run its parts side by side. So each part has a folder of its own.
config :orac, :data, Path.expand("../tmp/data#{System.get_env("MIX_TEST_PARTITION")}", __DIR__)

# The stand-in finishes an activity at once, and a light takes no time, so that no test waits for it.
config :orac,
       :home_assistant,
       {Orac.HomeAssistant.StandIn, start_time: 0, wake_time: 0, light_time: 0}

# The stand-in for Claude says its words at once too. No test asks the real one.
config :orac, :claude, {Orac.Claude.StandIn, word_time: 0}

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true
