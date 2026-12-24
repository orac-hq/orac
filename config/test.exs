import Config

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :orac, OracWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  # This is not a secret. The app has no login, so nothing that it signs is worth forging.
  secret_key_base: String.duplicate("not a secret ", 5),
  server: false

# The stand-in finishes an activity at once, so that no test waits for it.
config :orac, :home_assistant, {Orac.HomeAssistant.StandIn, start_time: 0, wake_time: 0}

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
