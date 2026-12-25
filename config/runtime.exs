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

# With nothing set, the app runs the made-up house, and nothing real moves. `NOT_SET_UP=home/bedroom,home/loft` leaves
# those rooms empty, as before somebody has set up their devices. `REAL_CLAUDE=1` lets the chat ask the real Claude about
# the made-up house, which costs money.
#
# `HOME_ASSISTANT=<address>` connects the app to a real Home Assistant, eg `http://homeassistant.local:8123`, or
# `http://localhost:8123` where it runs on the same computer. A person then signs in on Orac's page
# (Orac.HomeAssistant.SignIn). A voice assistant of this Home Assistant can talk to Orac at port 10460 (Orac.Voice.Door).
#
# `SUPERVISOR_TOKEN` is there when Home Assistant OS runs Orac as one of its apps. Orac then needs no other setting to find
# Home Assistant (Orac.HomeAssistant.App). `SUPERVISOR_SOCKET` names the file through which they talk. An older Supervisor
# gives none, and then they talk over the network of the apps.
#
# `ORAC_DATA=<folder>` says where the app keeps what is its own, eg the key that signs its cookies. With nothing set, that
# is the folder that this computer has for the data of a program.
#
# `ORAC_CONFIG=<folder>` says where the files of the house are (Orac.Files). With a real Home Assistant and nothing set,
# that is the folder `config` in the one for the data. Both folders can be empty, or not there yet. With no Home Assistant,
# a stand-in plays the devices in these files.
#
# `ORAC_CLAUDE_KEY=<key>` lets the chat ask Claude, and `ORAC_CLAUDE_LIMIT=<US dollars>` says how much that may cost in one
# day (Orac.Claude.Settings). `ORAC_DETAILED_LOG=true` also writes each push and each command into the log
# (Orac.DetailedLog). `ORAC_VOICE_MODEL=haiku` or `sonnet` says which Claude answers the voice (Orac.Claude.Model), and
# `ORAC_VOICE_DAYS=<days>` how long Home Assistant keeps the sound of an answer (Orac.Voice.OldSounds). With
# `ORAC_MEASURE_VOICE=true`, Orac only measures when a spoken command is over (Orac.Voice.Trial). Inside Home Assistant OS, all
# six are on the page of the app.
#
# The app answers under each address and each name that only a home network has, eg `orac.local` (lib/orac_web/at_home.ex).
# `PHX_HOST=orac.example.org` adds a name of your own.
#
# A test reads none of these, so it never reaches a real house.
if config_env() != :test do
  data = System.get_env("ORAC_DATA") || :filename.basedir(:user_data, "orac")
  config :orac, :data, data

  # The made-up house has its own files.
  if Enum.any?(~w(ORAC_CONFIG HOME_ASSISTANT SUPERVISOR_TOKEN), &System.get_env/1) do
    folder = System.get_env("ORAC_CONFIG") || Path.join(data, "config")
    config :orac, :files, Path.expand(folder)
  end

  if host = System.get_env("PHX_HOST"), do: config(:orac, OracWeb.Endpoint, url: [host: host])

  if missing = System.get_env("NOT_SET_UP") do
    missing = String.split(missing, ",", trim: true)
    config :orac, :home_assistant, {Orac.HomeAssistant.StandIn, missing: missing}
  end

  if System.get_env("REAL_CLAUDE") == "1", do: config(:orac, :claude, {Orac.Claude.Api, []})

  if address = System.get_env("HOME_ASSISTANT") do
    address = String.trim_trailing(address, "/")

    if not (address =~ ~r"^https?://[^/]+$"),
      do: raise("HOME_ASSISTANT has to be an address like http://homeassistant.local:8123")

    link = [
      url: String.replace_prefix(address, "http", "ws") <> "/api/websocket",
      api: address <> "/api"
    ]

    config :orac, :sign_in, address
    config :orac, :voice, from: URI.parse(address).host
    config :orac, :home_assistant, {Orac.HomeAssistant.Link, link}
    config :orac, :claude, {Orac.Claude.Api, []}
  end

  if System.get_env("SUPERVISOR_TOKEN") do
    supervisor = fn scheme ->
      case System.get_env("SUPERVISOR_SOCKET") do
        nil -> scheme <> "://supervisor"
        file -> Orac.SocketFile.address(scheme, file)
      end
    end

    link = [
      url: supervisor.("ws") <> "/core/websocket",
      api: supervisor.("http") <> "/core/api",
      token: &Orac.HomeAssistant.App.token/0
    ]

    config :orac, :supervisor,
      url: supervisor.("http"),
      machine: "homeassistant",
      numbers: 4650..4659

    # Home Assistant shares the network of its computer. So for an app it comes from the way out of the network of the apps,
    # and each other app has an address of its own there.
    config :orac, :voice, from: "172.30.32.1"
    config :orac, :home_assistant, {Orac.HomeAssistant.Link, link}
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
  config :orac, OracWeb.Endpoint, http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}]

  # Inside Home Assistant OS, `Orac.Application` asks whether this port is open.
  if System.get_env("SUPERVISOR_TOKEN") == nil, do: config(:orac, OracWeb.Endpoint, server: true)
end
