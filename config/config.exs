# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :orac,
  generators: [timestamp_type: :utc_datetime]

# The rooms, in the order of the screens. They are the rooms of a made-up house, and a stand-in for Home Assistant plays
# all its devices. So anybody can try the app with no device and no key.
#
# An id in Home Assistant can be longer than the name here, as long as it ends with it. So `remote.downstairs_living_room`
# also counts as `remote.living_room`.
#
# A room with a Harmony Hub has the name of that hub, and the names of its remote and its speaker in
# Home Assistant. The volume goes straight to the speaker, and never through the hub. It can also have:
# - `names`, for a device whose name in Harmony is not plain, or repeats the name of the room;
# - `direct`, for an Apple TV that has a remote of its own in Home Assistant. Its keys go there
#   while it is connected, and through the hub at all other times. A push on an activity with its keys
#   connects it;
# - `before_off`, for an activity after which the hub's "off" can leave the television on: the key of that
#   activity that goes out some seconds before the "off". An Apple TV with a remote of its own can need it, because the
#   hub sends it no other key;
# - `speaker_follows_television: true`, for a speaker that turns to the television as soon as that comes on. By
#   that, the app sees a television that missed the keys of its hub and stayed off, and turns it on;
# - `wakes_by_toggle: true` beside that one, for a television that can sleep through its key for on after a long
#   time off. The app then sends its one key for on and off, once and as the last one. That key turns off a
#   television that is on. So it is only for a speaker that shows each start of the television, and
#   `Orac.House.State` says when the key can go out;
# - `tiles`, for what no hub knows, eg a light:
#   `[name: "Lamp", entity: "light.lamp", push: "light.toggle", on: "on"]`.
#
# A room with no hub has `devices`, each with a remote of its own in Home Assistant. `kind` is one of
# those in `Orac.House.Key`, and `id` is the part after the dot, for its `remote` and for its
# `media_player`. A player can also have an `input`: the key that switches the television to it, eg
# `:input_hdmi`, if the television does not follow the player by itself. `volume: false` is for an Apple
# TV whose volume keys do nothing: the room then has only those of its television. A room is on the
# screens before its devices are in Home Assistant, and each device joins it as soon as it is there. So
# a room can also have only a name.
config :orac, :rooms, [
  [
    name: "Living Room",
    hub: "Living Room Hub",
    remote: "remote.living_room",
    speaker: "media_player.living_room_speaker",
    names: %{"Living Room TV" => "TV", "Living Room Apple TV" => "Apple TV"},
    direct: %{"Living Room Apple TV" => "remote.living_room_apple_tv"},
    before_off: %{"Watch Apple TV" => :back},
    speaker_follows_television: true,
    wakes_by_toggle: true
  ],
  [
    name: "Kitchen",
    devices: [
      [name: "Samsung TV", kind: :samsung_tv, id: "kitchen_tv"],
      [name: "Apple TV", kind: :apple_tv, id: "kitchen_apple_tv", input: :input_hdmi]
    ]
  ],
  [name: "Bedroom", devices: [[name: "Roku", kind: :roku, id: "bedroom_roku"]]],
  # An old Samsung TV reports no level, and it goes on and off with its player. This Apple TV has no volume, so the
  # keys for the sound go to the television.
  [
    name: "Guest Room",
    devices: [
      [name: "Samsung TV", kind: :old_samsung_tv, id: "guest_room_tv"],
      [name: "Apple TV", kind: :apple_tv, id: "guest_room_apple_tv", volume: false]
    ]
  ],
  # The television of this room is not in Home Assistant. Its Apple TV turns it on and off, over HDMI.
  [name: "Loft", devices: [[name: "Apple TV", kind: :apple_tv, id: "loft_apple_tv"]]],
  # Nobody has set anything up here yet.
  [name: "Garage"]
]

# With nothing set, the app runs the made-up house. config/runtime.exs says how it reaches a real Home Assistant.
config :orac, :home_assistant, {Orac.HomeAssistant.StandIn, []}

# In the made-up house, a stand-in answers for Claude too. It knows a few sentences.
config :orac, :claude, {Orac.Claude.StandIn, []}

# Both doors to the pages have these settings (OracWeb.Doors).
for door <- [OracWeb.Endpoint, OracWeb.Sidebar] do
  config :orac, door,
    url: [host: "localhost"],
    # The guard of each door asks each request and each live link where it comes from, so Phoenix does not ask again.
    check_origin: false,
    adapter: Bandit.PhoenixAdapter,
    # When Orac stops, an open connection gets half a second. A browser keeps a spare one open, with nothing on it, and the
    # server would wait 15 seconds for its first word. Home Assistant OS and Docker end a program by force after ten.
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
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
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
