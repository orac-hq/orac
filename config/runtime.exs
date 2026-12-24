import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# A release has a port of its own, so it can run beside the app of a person who works on Orac.
port = System.get_env("PORT") || if(config_env() == :prod, do: "4650", else: "4640")
config :orac, OracWeb.Endpoint, http: [port: String.to_integer(port)]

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
# The app answers under each address and each name that only a home network has, eg `orac.local` (lib/orac_web/at_home.ex).
# `PHX_HOST=orac.example.org` adds a name of your own.
#
# A test reads none of these, so it never reaches a real house.
if config_env() != :test do
  config :orac, :data, System.get_env("ORAC_DATA") || :filename.basedir(:user_data, "orac")

  if host = System.get_env("PHX_HOST"), do: config(:orac, OracWeb.Endpoint, url: [host: host])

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
  # The phones and the tablets at home open the page, so a release answers on each address of this computer.
  config :orac, OracWeb.Endpoint, server: true, http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}]
end
