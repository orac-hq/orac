defmodule OracWeb.TestHouse do
  @moduledoc """
  A house for a test of the page, from files as a person writes them. The Den and the Attic have a hub, and all their kit.
  The Shed has no hub: it has a television that Orac cannot turn on, so there is nothing to watch on it. In the Cellar,
  nobody has set up the Roku yet, and in the Loft, nobody has set up the Apple TV. The house does not know the television
  of the Loft.

  In the Den and the Attic, the keys of `Watch TV` go to the Box, which has every key of a remote. Those of `Watch Films` go
  to the Player, which has no channels and no numbers. The hub has the commands of Orac's own type for a hub, eg
  `"DirectionUp"`.

  Each of these two has two more devices beside its speaker. The Television has every key, and the Radio has two and no
  arrows.

  The test is the link to Home Assistant. It gets each action as `{:action, action}`, and it says
  what Home Assistant would say with `report/2`.
  """

  import ExUnit.Callbacks, only: [start_supervised!: 1]

  alias Orac.{Files, House, HouseCase, TestFiles}
  alias Orac.House.Server

  @house %{
    "home/home.orac" => "The Den\nThe Attic\nThe Shed\nThe Cellar\nThe Loft",
    "home/The Shed/telly.device" =>
      "type: samsung-tv\nentity: media_player.shed_telly\nwithout: On",
    "home/The Cellar/roku.device" => "type: roku\nentity: media_player.cellar_roku",
    "home/The Loft/apple-tv.device" => "type: apple-tv\nentity: media_player.loft_apple_tv"
  }

  # The files of a room with a hub. The name of the hub comes to each one.
  @with_a_hub %{
    "television.device" => "type: tv\nhub name: Television\nsound: speaker",
    "box.device" => "type: tv-box\nhub name: Box",
    "player.device" => "type: player\nhub name: Player\nwithout: Power, On, Off, Sleep",
    "radio.device" => """
    type: speaker
    hub name: Radio
    sound: speaker
    keys:
      Power: PowerToggle
      Play: Play
    """,
    "activities/watch-tv.activity" => "hub name: Watch TV\nremote: box",
    "activities/watch-films.activity" => "hub name: Watch Films\nremote: player"
  }

  @doc """
  Starts the house. Every room is off, and every speaker is at 30.

  - `:by_hand`: `true` for a test that itself answers each action. Else Home Assistant takes each one at once.
  - `:timing`: other times for the house, in milliseconds. Without it, time stands still in the house, so a
    busy machine changes no result.
  - `:rooms`: the plans of more rooms, eg `Orac.HouseCase.barn/1`.
  """
  def start(name, opts \\ []) do
    plans = HouseCase.plans(files()) ++ Keyword.get(opts, :rooms, [])
    start_house(name, [plans: plans], opts)

    for room <- ["the_den", "the_attic"] do
      report(name, {:state, "media_player.#{room}", HouseCase.speaker_report(30)})
      report(name, {:state, "remote.#{room}", HouseCase.hub_report("PowerOff")})
    end

    telly(name, "off")
    name
  end

  @doc """
  Starts the house with the Barn of `Orac.HouseCase` as its last room. The Barn has lights, plugs and a group, and nothing
  to watch. Everything there is off. `:barn` has other files for it, by their path.
  """
  def start_with_the_barn(name, opts \\ []) do
    {files, opts} = Keyword.pop(opts, :barn, %{})
    start(name, [rooms: HouseCase.barn(files)] ++ opts)
    for {entity, report} <- HouseCase.barn_reports(), do: report(name, {:state, entity, report})
    name
  end

  @doc """
  Starts the house of a person who has written no file. Home Assistant has these areas and these things
  (`Orac.TestInventory`), and each thing is off. Each file that Orac makes is in the folder `config` below `folder`. It gives
  the name of the server for the files.
  """
  def start_new(name, folder, areas, things) do
    files = start_files(folder)
    TestFiles.hear(files, areas, things)
    start_house(name, [files: files], [])
    for %{entity: entity} <- things, do: switched(name, entity, "off")
    files
  end

  @doc "Starts the same house, before Home Assistant has said what it has. Then `Orac.TestFiles.hear/3` says it."
  def start_unread(name, folder) do
    files = start_files(folder)
    start_house(name, [files: files], [])
    files
  end

  defp start_files(folder) do
    memory = Path.join(folder, "files.json")
    folder |> Path.join("config") |> TestFiles.start(memory: memory)
  end

  @doc """
  Starts the made-up house, with which the app starts. Each device is on, and no activity of a hub runs.
  """
  def start_made_up(name) do
    plans = HouseCase.made_up()
    start_house(name, [plans: plans], [])
    on = HouseCase.speaker_report(30).attributes
    for plan <- plans, entity <- plan.entities, do: says(name, entity, "on", on)
    name
  end

  @doc """
  Changes the files of the house, as a person does while it runs. `change` gets the text of each file by its path. A
  mistake in them is no reason to stop.
  """
  def change_files(house, change) do
    {houses, _mistakes} = files() |> change.() |> Files.read()
    send(house, {:files, houses})
    _rooms = House.rooms(house)
    :ok
  end

  @doc "Puts a camera into the Attic while the house runs, as a person does with a file. It answers."
  def with_a_camera(house) do
    file = "type: camera\nentity: camera.front_door"
    change_files(house, &Map.put(&1, "home/The Attic/front-door.device", file))
    says(house, "camera.front_door", "idle")
    house
  end

  @doc "Says what the television of the Shed says of itself, eg `\"on\"` and its level. Its remote goes on and off with it."
  def telly(house, state, attributes \\ %{}) do
    says(house, "remote.shed_telly", state)
    says(house, "media_player.shed_telly", state, attributes)
  end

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

  @doc "Says that this light or plug of the Barn is on or off now, eg because of a wall switch. `more` is as for `Orac.HouseCase.switched/3`."
  def switched(house, entity, on_or_off, more \\ %{}),
    do: report(house, {:state, entity, HouseCase.switched(entity, on_or_off, more)})

  @doc "Says that this activity runs in the room now, eg because a person used the Harmony remote."
  def runs(house, room_id, activity),
    do: report(house, {:state, hub(room_id), HouseCase.hub_report(activity)})

  @doc "Says that the device did not take this action. It is for a house that is `:by_hand`."
  def refuse(house, action), do: report(house, {:refused, action, "Timeout communicating"})

  @doc "Tells the house what Home Assistant says. After this call every open page has heard it too."
  def report(house, event) do
    HouseCase.say(house, event)
    _rooms = House.rooms(house)
    :ok
  end

  # `rooms` says where the rooms come from: the `:plans`, or a server for the `:files`.
  defp start_house(name, rooms, opts) do
    timing = opts[:timing]
    time = if timing, do: [timing: timing], else: [clock: fn _message, _time -> :ok end]
    test = if opts[:by_hand], do: {:by_hand, self()}, else: self()
    start_supervised!({Server, [name: name, link: {HouseCase, test}] ++ rooms ++ time})

    report(name, :up)
  end

  defp says(house, entity, state, attributes \\ %{}),
    do: report(house, {:state, entity, %{state: state, attributes: attributes}})

  defp files do
    rooms = for room <- ["The Den", "The Attic"], file <- with_a_hub(room), do: file
    Map.merge(@house, Map.new(rooms))
  end

  defp with_a_hub(room) do
    hub = "hub: #{hub(room)}\n"
    files = for {file, text} <- @with_a_hub, do: {file, hub <> text}
    speaker = {"speaker.device", "type: speaker\nentity: media_player.#{in_an_id(room)}"}
    panel = {"#{room}.orac", "Watch TV, Watch Films, Off\n..."}
    for {file, text} <- [speaker, panel | files], do: {"home/#{room}/#{file}", text}
  end

  # The hub of a room, by the name of the room or by its id.
  defp hub(room), do: "remote." <> in_an_id(room)

  defp in_an_id(room),
    do: room |> Path.basename() |> String.downcase() |> String.replace([" ", "-"], "_")
end
