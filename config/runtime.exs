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
# `ORAC_DATA=<folder>` says where the app keeps what is its own, eg the key that signs its cookies. With nothing set, that
# is the folder that this computer has for the data of a program.
#
# A test reads none of these, so it never reaches a real house.
if config_env() != :test do
  config :orac, :data, System.get_env("ORAC_DATA") || :filename.basedir(:user_data, "orac")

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

  # The app answers under each address and each name that only a home network has, eg `orac.local`
  # (lib/orac_web/at_home.ex). `PHX_HOST=orac.example.org` adds a name of your own.
  if host = System.get_env("PHX_HOST"), do: config(:orac, OracWeb.Endpoint, url: [host: host])

  # Reload browser tabs when matching files change. Never add `web_console_logger: true`: it sends the log to every open
  # page, and past the filters of the log.
  config :orac, OracWeb.Endpoint,
    live_reload: [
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
    ]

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
