# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

# With nothing set, the app runs the made-up house in priv/made-up-house, and a stand-in for Home Assistant plays all its
# devices. So anybody can try the app with no device and no key. config/runtime.exs says how it reaches a real one.
config :orac, :home_assistant, {Orac.HomeAssistant.StandIn, []}

# In the made-up house, a stand-in answers for Claude too. It knows a few sentences.
config :orac, :claude, {Orac.Claude.StandIn, []}

# The build of a release says which commit it is made from. With no build, eg for `mix phx.server`, nobody says it.
config :orac, :commit, System.get_env("ORAC_COMMIT")

# Both doors to the pages have these settings (OracWeb.Doors).
for door <- [OracWeb.Endpoint, OracWeb.Sidebar] do
  config :orac, door,
    url: [host: "localhost"],
    # The guard of each door asks each request and each live link where it comes from, so Phoenix does not ask again.
    check_origin: false,
    adapter: Bandit.PhoenixAdapter,
    # When Orac stops, an open connection gets half a second. A browser keeps a spare one open, with nothing on it, and the
    # server would wait 15 seconds for its first word. With nothing else set, Home Assistant OS and Docker end a program by
    # force after ten.
    http: [thousand_island_options: [shutdown_timeout: 500]],
    render_errors: [
      formats: [html: OracWeb.ErrorHTML, json: OracWeb.ErrorJSON],
      layout: false
    ],
    pubsub_server: Orac.PubSub,
    live_view: [signing_salt: "oBWJ-vx5"]
end

# The Supervisor of Home Assistant OS knows Orac by an address of the older kind. `Orac.Application` adds the port.
config :orac, OracWeb.Sidebar, server: true, http: [ip: {0, 0, 0, 0}]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  orac: [
    args:
      ~w(js/app.js js/failed.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  orac: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# The log has a line for each event of a page, with its parameters. What a person writes there is theirs, eg to Claude.
# So the log has the values of these parameters alone. It hides every other one, also a new one, until somebody adds
# its name here.
config :phoenix,
       :filter_parameters,
       {:keep, ~w(answer code device gap held key last_room late line room tile)}

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
