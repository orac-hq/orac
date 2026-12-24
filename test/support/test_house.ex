defmodule OracWeb.TestHouse do
  @moduledoc """
  A house for a test of the page. The Den and the Attic have a hub, and all their kit. The Shed has no hub:
  it has a television, and nothing to watch on it. In the Cellar, nobody has set up the Roku yet, and in the
  Loft, nobody has set up the Apple TV. The house does not know the television of the Loft.

  In the Den and the Attic `Watch TV` has every key of a remote, and `Watch Films` has no channels and no
  numbers. Their keys go to the Box. The command behind a key has the name that a hub gives that key,
  eg `"DirectionUp"`.

  Each of these two has four more devices beside its speaker. The Television and the Box have every key, the
  Player has a few with the arrows, and the Radio has two without them.

  The test is the link to Home Assistant. It gets each action as `{:action, action}`, and it says
  what Home Assistant would say with `report/2`.
  """

  import ExUnit.Callbacks, only: [start_supervised!: 1]

  alias Orac.{House, HouseCase}
  alias Orac.House.{Key, Plan, Server}

  @every_key for key <- Key.all(), name <- Enum.take(Key.hub_names(key), 1), do: name
  @few_keys Enum.reject(@every_key, &(&1 =~ ~r/^(Channel|Number)/))

  # Each device, with the type that a hub gives it.
  @devices [
    {"Television", "Television", @every_key},
    {"Box", "PVR", @every_key},
    {"Player", "AppleTV",
     ~w(DirectionUp DirectionDown DirectionLeft DirectionRight Select Back Home Play Pause SkipForward)},
    {"Radio", "Radio", ~w(PowerToggle Play)}
  ]

  @shed [name: "The Shed", devices: [[name: "Telly", kind: :samsung_tv, id: "shed_telly"]]]
  @cellar [name: "The Cellar", devices: [[name: "Roku", kind: :roku, id: "cellar_roku"]]]
  @loft [name: "The Loft", devices: [[name: "Apple TV", kind: :apple_tv, id: "loft_apple_tv"]]]

  @doc """
  Starts the house. Every room is off, and every speaker is at 30.

  - `:tiles`: more tiles for the Den, as config/config.exs adds them.
  - `:by_hand`: `true` for a test that itself answers each action. Else Home Assistant takes each one at once.
  - `:timing`: other times for the house, in milliseconds. Without it, time stands still in the house, so a
    busy machine changes no result.
  """
  def start(name, opts \\ []) do
    with_hub = [plan("The Den", opts[:tiles] || []), plan("The Attic", [])]
    plans = with_hub ++ for(room <- [@shed, @cellar, @loft], do: Plan.build(room, nil))
    start_house(name, plans, opts)

    for plan <- with_hub do
      report(name, {:state, plan.speaker, HouseCase.speaker_report(30)})
      report(name, {:state, plan.remote, HouseCase.hub_report("PowerOff")})
    end

    telly(name, "off")
    name
  end

  @doc """
  Starts the made-up house, with which the app starts. Each device is on, and no activity of a hub runs.
  """
  def start_made_up(name) do
    plans =
      :orac
      |> Application.app_dir("priv/harmony.json")
      |> Plan.load!(Application.fetch_env!(:orac, :rooms))

    start_house(name, plans, [])
    on = HouseCase.speaker_report(30).attributes
    for plan <- plans, entity <- plan.entities, do: says(name, entity, "on", on)
    name
  end

  @doc "Says what the television of the Shed says of itself, eg `\"on\"` and its level."
  def telly(house, state, attributes \\ %{}),
    do: says(house, "media_player.shed_telly", state, attributes)

  @doc "Says that somebody has set up the Roku of the Cellar. A Roku is awake at all times."
  def set_up_the_cellar(house) do
    says(house, "remote.cellar_roku", "on")
    says(house, "media_player.cellar_roku", "idle")
  end

  @doc "Says that somebody has set up the Apple TV of the Loft. `state` is `\"idle\"`, or `\"off\"` while it sleeps."
  def set_up_the_loft(house, state) do
    says(house, "remote.loft_apple_tv", "on")
    says(house, "media_player.loft_apple_tv", state)
  end

  @doc "Says whether an app on the Apple TV of the Loft has a text field open."
  def text_field_in_the_loft(house, state) when state in [:open, :closed] do
    focus = %{open: "on", closed: "off"}
    says(house, "binary_sensor.loft_apple_tv_keyboard_focus", focus[state])
  end

  @doc "Says that this activity runs in the room now, eg because a person used the Harmony remote."
  def runs(house, room_id, activity),
    do: report(house, {:state, "remote.#{room_id}", HouseCase.hub_report(activity)})

  @doc "Says that the device did not take this action. It is for a house that is `:by_hand`."
  def refuse(house, action), do: report(house, {:refused, action, "Timeout communicating"})

  @doc "Tells the house what Home Assistant says. After this call every open page has heard it too."
  def report(house, event) do
    HouseCase.say(house, event)
    _rooms = House.rooms(house)
    :ok
  end

  defp start_house(name, plans, opts) do
    timing = opts[:timing]
    time = if timing, do: [timing: timing], else: [clock: fn _message, _time -> :ok end]
    test = if opts[:by_hand], do: {:by_hand, self()}, else: self()
    start_supervised!({Server, [name: name, plans: plans, link: {HouseCase, test}] ++ time})

    report(name, :up)
  end

  defp says(house, entity, state, attributes \\ %{}),
    do: report(house, {:state, entity, %{state: state, attributes: attributes}})

  defp plan(name, tiles) do
    id = name |> String.downcase() |> String.replace(" ", "_")

    Plan.build(
      [
        name: name,
        remote: "remote.#{id}",
        speaker: "media_player.#{id}",
        tiles: tiles
      ],
      %{
        "activities" => [
          %{"name" => "Watch TV", "keys" => keys("Box", @every_key)},
          %{"name" => "Watch Films", "keys" => keys("Box", @few_keys)}
        ],
        "devices" =>
          for {name, type, keys} <- @devices do
            %{"name" => name, "type" => type, "keys" => keys(name, keys)}
          end
      }
    )
  end

  defp keys(device, names), do: Map.new(names, &{&1, %{"device" => device, "command" => &1}})
end
