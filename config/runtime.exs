import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/orac start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :orac, OracWeb.Endpoint, server: true
end

config :orac, OracWeb.Endpoint, http: [port: String.to_integer(System.get_env("PORT", "4640"))]

# With nothing set, the app runs the made-up house, and nothing real moves. `NOT_SET_UP=bedroom,loft` leaves those rooms
# empty, as before somebody has set up their devices. `REAL_CLAUDE=1` lets the chat ask the real Claude about the made-up
# house, which costs money.
#
# `HOME_ASSISTANT=<url>` connects the app to a real Home Assistant, eg `ws://homeassistant.local/api/websocket`, or
# `ws://<address>:8123/api/websocket` where Home Assistant runs in Docker. The rooms in config/config.exs then have to be
# the real ones too.
#
# A test reads none of these, so it never reaches a real house.
if config_env() != :test do
  if missing = System.get_env("NOT_SET_UP") do
    missing = String.split(missing, ",", trim: true)
    config :orac, :home_assistant, {Orac.HomeAssistant.StandIn, missing: missing}
  end

  if System.get_env("REAL_CLAUDE") == "1", do: config(:orac, :claude, {Orac.Claude.Api, []})

  if url = System.get_env("HOME_ASSISTANT") do
    config :orac, :home_assistant, {Orac.HomeAssistant.Link, url: url}
    config :orac, :claude, {Orac.Claude.Api, []}
  end
end

if config_env() == :dev do
  # With this, each phone and tablet on the home network can open the app.
  if System.get_env("LISTEN_ALL") == "1",
    do: config(:orac, OracWeb.Endpoint, http: [ip: {0, 0, 0, 0}])

  # Reload browser tabs when matching files change.
  config :orac, OracWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/orac_web/router\.ex$"E,
        ~r"lib/orac_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :orac, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :orac, OracWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :orac, OracWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :orac, OracWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end
