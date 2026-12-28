defmodule Orac.House.Server do
  @moduledoc """
  The process behind `Orac.House`.

  It hears Home Assistant over the link, sends what a person asks for, and tells every screen when
  a room changes. `Orac.House.State` works out what each of those means. This process adds the
  time: a key repeats while a screen says that it is down, and a request that nobody answers comes to an
  end.

  The rooms come from the files of the house, as `Orac.Files.Server` reads them. When a person changes a file, the rooms
  change too, and everything else goes on. When that process starts again, it hears once more from here what Home Assistant has,
  because the link says that only once.

  A device with a remote of its own in Home Assistant, eg a Roku or an Apple TV, gets one key at a time, as `Orac.House.Line` says. One
  whose type has `keys at once: yes` gets them at once, and so does every other device. The wake of a push has no place in that line.
  Home Assistant sends it beside a key, so no key of a person waits for it.

  A light and a plug get one action at a time too. Actions that overtake each other could leave a light on that a person
  turned off. What a person asks meanwhile waits, and it becomes one action with what waits already. So a light on a slow
  radio ends at the level where the finger stopped, and it does not go on after it.

  A light or a plug with `off after` in its file goes off when its time is over. For that, this process looks at the clock of
  the computer, and `Orac.House.Since` keeps since when each of them is on.

  While a voice device listens, its room is silent, as `Orac.House.Silence` says. What that needs goes out before anything
  else, eg the sound of a room before its Off.

  To draw all rooms is slow in a house with some hundred things, and one word of a person can bring a hundred messages of Home
  Assistant. So the rooms are drawn again when all messages that wait here already have come in. What a person does at a screen shows at
  once.

  Nothing goes out that is not on the list of `Orac.HomeAssistant.Allowed`.
  """

  use GenServer

  require Logger

  alias Orac.{Clock, Files}
  alias Orac.HomeAssistant.Allowed
  alias Orac.House.{Camera, Key, Keyboard, Light, Line, OnOff, Plan, Since, State}

  # In milliseconds. Most of these times come from measurements on real devices, with some room for slower ones.
  #
  # In a room with no hub, the television is the last to answer. Home Assistant looks at it every 10 seconds, and for 35
  # seconds after an "off" it says that it is off.
  #
  # A hub can need 5 to 6 seconds for its "off". A television that came on by it took no key after 2 seconds, and it took
  # one after 9. With a key 2.6 seconds before that "off", the television went off.
  #
  # An iPhone can end a touch and tell the page nothing about it. The page then goes on to say that the key is down, until
  # the next touch, and the key runs on. So `longest_hold` is only 4 seconds. The sound still gets louder by its 20
  # points in that time. An arrow has `longest_arrow`, because a list can be long, and an arrow makes nothing loud.
  #
  # A speaker that started to play its television went to 0, and it said 0.13 to 0.15 seconds later that it plays the
  # television. Its level rose again 1.9 seconds after that, in steps 0.25 seconds apart. So `television_silence` is the
  # time until the first step, and `television_step` the one for the rest. When nothing comes in that time, the volume
  # keys count from what the speaker says.
  #
  # The same speaker turned to its television 2.9 to 3.5 seconds after a push, and the hub was done after 9.3 to 9.9
  # seconds. So a television with no sign `television_sign` after that has missed the keys of the hub. The sign came 3.3
  # seconds after a key for on, so `television_again` is time enough for it. The key for the input waits for
  # `television_input` after the sign, because the television takes no key right after it comes on. Another hub was done
  # after 2 seconds, and the sign came 4.9 seconds after that. A room like that needs a longer `television_sign`.
  #
  # A television can miss a start after a long time off. Once, a later key for on turned it on. Another time, two of those
  # keys did nothing, and its one key for on and off turned it on. The slowest time from a key to that television on the
  # network was 8.7 seconds. So that key waits for `television_last` after the last key for on. If it came sooner, it
  # could turn off a television that comes on. For 10 minutes after the last sound of a television, the speaker still
  # says that it plays that one, so it can give no sign. So a room is off for a long time after `long_off`.
  #
  # Home Assistant was done with a start after 2 to 10 seconds, and the hub said 0.3 to 0.5 seconds later that the
  # activity runs. After some starts, it said so only 33 seconds later. So an activity counts as started `last_word` after
  # Home Assistant is done. Whether a hub takes a key in that time is not proved yet.
  #
  # An Apple TV said 5.4 to 5.5 seconds after a wake that it is awake. So one that has not said so after `wake_again`
  # slept on, and it gets the next wake. After the last one, a tile waits for `tile_answer`. When a person turns the room
  # off right after a wake, the Apple TV can still wake for `wake_again`. Then the "off" goes out once more after
  # `off_again`, because its television comes on in that time. No real room has shown that last part yet.
  #
  # A Roku took a key in about 0.1 seconds. While it hung, each key ended after 5 seconds. An old Samsung TV took most keys
  # in 0.06 seconds, and 4 of 57 needed 1.1 to 1.5 seconds. So a key with no answer after `key_answer` is late, and one that
  # waits behind it for `key_waits` goes out no more. When an answer never comes, the next key goes out after `key_lost`. A
  # repeat that finds a key still out looks again after `key_out`.
  #
  # A Roku gets a text one letter at a time, and Home Assistant answers after the last one. Each letter took 0.06 to 0.08
  # seconds. So a text is never late, and when its answer never comes, the next key goes out after `text_lost`. The app
  # does not see the Roku's own remote. So the letters of a text count for `text_counts`, and a text after that takes
  # nothing away.
  #
  # The process of the files hears `files_again` after its new start what Home Assistant has. If that made it end, it can end
  # again, and with some of these in a row, all of Orac would stop.
  #
  # Nobody has measured a light yet. Home Assistant is done with one when the radio of that light has answered. For a light
  # that does not answer, that can take many seconds. So `light_answer` is the time after which the next action goes out,
  # and after which a level or a colour that nobody has seen ends. A light takes `brighter` to come to its new level.
  #
  # Nobody has measured a voice device yet either. Its room is silent while it listens, while Claude thinks and while it answers. The
  # longest of these is a story, which can take more than a minute. So only a device that hangs reaches `longest_talk`. After its
  # answer, the sound comes back `after_answer`, because between a question of Orac and the answer of the person the device says for
  # an instant that it does nothing. A player that still says after `sound_again` that it is muted has missed that, and it hears it
  # once more. Home Assistant asks some players only every 10 seconds what they do. If one with a single key for both got that key
  # again before then, it would be silent for good.
  @timing %{
    first_repeat: 400,
    repeat: 150,
    louder: 250,
    brighter: 400,
    light_answer: 3_000,
    between_holds: 50,
    longest_hold: 4_000,
    longest_arrow: 10_000,
    tile_answer: 10_000,
    room_answer: 50_000,
    wake_again: 6_000,
    off_again: 6_000,
    before: 2_500,
    afterwards: 5_000,
    longest_start: 60_000,
    last_word: 2_000,
    television_silence: 2_500,
    television_step: 500,
    television_sign: 1_000,
    television_again: 6_000,
    television_last: 12_000,
    television_input: 6_000,
    long_off: 600_000,
    volume_answer: 1_000,
    key_waits: 1_000,
    key_answer: 2_500,
    key_lost: 10_000,
    key_out: 50,
    text_lost: 60_000,
    text_counts: 120_000,
    next_look: 60_000,
    files_again: 10_000,
    longest_talk: 180_000,
    after_answer: 1_000,
    sound_again: 12_000
  }

  # How many repeats one word of the page allows. A page says every 0.3 seconds that a key is still down, and the
  # fastest keys repeat every 0.15 seconds. So the words come often enough, and after the last one a key makes
  # these repeats at most.
  @repeats_for_a_word 2

  # The keys that change the level of a light.
  @levels Key.level()

  @arrows Key.arrows()

  # `rooms` has no camera, and `with_cameras` the same rooms with their cameras. While they are `old?`, something has changed since, and
  # a message to draw them is on its way.
  #
  # `lights` has each light and each plug with an action that has gone out and has no answer yet: `id` tells it from an
  # older one, and `next` is what goes out after it, with those who asked for it.
  #
  # `look` has the moment when the next thing goes off by itself, and the timer that looks for it.
  #
  # `watch` says when the process of the files ends, and `inventory` is what Home Assistant has. `voice` has the devices there that
  # hear a person.
  #
  # `no_picture` has each camera that gave none at the last look, with each reason since its last picture.
  defstruct [
    :files,
    :watch,
    :inventory,
    :name,
    :plans,
    :link,
    :topic,
    :timing,
    :clock,
    :now,
    :look,
    :since,
    voice: [],
    house: %State{},
    rooms: [],
    with_cameras: [],
    old?: false,
    lines: %{},
    lights: %{},
    no_picture: %{},
    out: [],
    holds: %{},
    deadlines: %{},
    said: []
  ]

  @doc """
  Starts the house.

  - `:files`: the process that reads the files of the house, as `Orac.Files.Server` does. The rooms come from there.
  - `:plans`: the plan of each room, for a house with no such process. A screen shows the rooms in this order.
  - `:link`: the link to Home Assistant, as `{module, server}`.
  - `:name`: the name of the process. `topic/1` follows from it.
  - `:timing`: other values for the times, in milliseconds.
  - `:clock`: a function that sends a message to the house after a time, in milliseconds. A test
    gives one of its own, so that time passes only when the test says so.
  - `:now`: a function that gives the moment of now. A test gives one of its own here too.
  - `:since`: the process that keeps since when each thing is on or muted, as `Orac.House.Since` does. Without it, a new start
    forgets that.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    opts = Keyword.put_new(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: opts[:name])
  end

  @doc "The topic on which the house with this name says that a room changed."
  @spec topic(GenServer.name()) :: String.t()
  def topic(name), do: "house:#{inspect(name)}"

  @doc "The topic on which it says the same of the rooms with their cameras."
  @spec topic_with_cameras(GenServer.name()) :: String.t()
  def topic_with_cameras(name), do: with_cameras(topic(name))

  defp with_cameras(topic), do: topic <> ":cameras"

  @doc "The plan of each room, as it is now. The link asks for them when it starts."
  @spec plans(GenServer.server()) :: [Plan.t()]
  def plans(server \\ __MODULE__), do: Orac.call(server, :plans)

  @doc "What the house knows now. `Orac.House.Preview` works out other rooms with it."
  @spec known(GenServer.server()) :: State.t()
  def known(server \\ __MODULE__), do: Orac.call(server, :known)

  @doc """
  What `Orac.Cameras` needs of the camera with this id: its entity, whether it answers, and the link to Home Assistant. A camera that
  `Orac.House.rooms_with_cameras/1` does not have is gone, and so is each other thing.
  """
  @spec camera(GenServer.server(), id :: String.t()) ::
          {:ok, %{entity: String.t(), answers?: boolean(), link: {module(), GenServer.server()}}}
          | {:error, :gone}
  def camera(server \\ __MODULE__, id), do: Orac.call(server, {:camera, id})

  @doc """
  Says how a look at this camera went. While somebody looks at one with no picture, the app tries again each few seconds. So the log has
  each reason once, until the camera gives a picture again.
  """
  @spec looked(GenServer.server(), entity :: String.t(), :ok | {:error, why :: String.t()}) :: :ok
  def looked(server \\ __MODULE__, entity, how_it_went),
    do: GenServer.cast(server, {:looked, entity, how_it_went})

  @impl true
  def init(opts) do
    since = opts[:since]
    houses = opts[:plans] || houses(Keyword.fetch!(opts, :files))

    state =
      take_house(
        %__MODULE__{
          since: since,
          house: State.new(if(since, do: Since.all(since), else: %{})),
          files: opts[:files],
          voice: voice_devices(opts[:files]),
          link: Keyword.fetch!(opts, :link),
          topic: topic(opts[:name]),
          timing: Map.merge(@timing, Map.new(opts[:timing] || [])),
          clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2)),
          now: Keyword.get(opts, :now, &DateTime.utc_now/0)
        },
        houses
      )

    house = State.keep(state.house, state.plans)
    {:ok, %{state | house: house} |> look_at_rooms() |> watch_files()}
  end

  # First this process hears of each change, and then it asks. So it misses none.
  defp houses(files) do
    :ok = Files.Server.subscribe(files)
    Files.Server.houses(files)
  end

  defp voice_devices(nil), do: []

  defp voice_devices(files) do
    case Files.Server.voice_devices(files) do
      {:ok, devices} -> devices
      # Home Assistant has not said yet what it has. Then a message comes.
      {:error, :not_known} -> []
    end
  end

  defp watch_files(%{files: nil} = state), do: state
  defp watch_files(%{files: files} = state), do: %{state | watch: Process.monitor(files)}

  defp take_house(state, [%Files.Place{} = house | others]) do
    for %{id: id} <- others,
        do: Logger.warning("Orac runs one house for now, #{house.id}. So it leaves #{id} out")

    plans = house |> Plan.all() |> Plan.with_voice(state.voice)
    lines = not_yet(Plan.not_yet(house)) ++ Enum.map(Plan.on_no_page(plans), &on_no_page/1)

    # A person changes the files many times. So the log says a line only when it is new.
    for line <- lines -- state.said, do: Logger.info(line)
    %{state | name: house.name, plans: plans, said: lines}
  end

  # Until somebody has written a file, there is no room.
  defp take_house(state, plans), do: %{state | name: "Home", plans: plans}

  defp not_yet([]), do: []
  defp not_yet(files), do: ["Orac does not use these files yet: #{Enum.join(files, ", ")}"]

  # The panel of a room has the name of its folder.
  defp on_no_page(id) do
    panel = Path.basename(Path.dirname(id)) <> ".orac"
    "#{id} is on no page. Name it in #{panel}, or add a line with ... there"
  end

  @impl true
  def handle_call(:rooms, _from, state) do
    state = publish(state)
    {:reply, state.rooms, state}
  end

  def handle_call(:rooms_with_cameras, _from, state) do
    state = publish(state)
    {:reply, state.with_cameras, state}
  end

  def handle_call(:plans, _from, state), do: {:reply, state.plans, state}
  def handle_call(:known, _from, state), do: {:reply, state.house, state}

  def handle_call({:camera, id}, _from, %{house: house, link: link} = state) do
    answer =
      case State.camera(house, state.plans, id) do
        {:ok, %{entity: entity} = camera} ->
          {:ok, %{entity: entity, answers?: Camera.answers?(camera, house), link: link}}

        :none ->
          {:error, :gone}
      end

    {:reply, answer, state}
  end

  def handle_call(:name, _from, state), do: {:reply, state.name, state}
  def handle_call(:region, _from, state), do: {:reply, state.house.region, state}

  def handle_call(:takes_texts?, _from, state),
    do: {:reply, State.takes_texts?(state.house, state.plans), state}

  def handle_call({:push, room_id, tile_id, said_yes?}, {caller, _tag}, state) do
    with {:ok, plan} <- plan(state, room_id),
         {:ok, actions, house} <- State.push(state.house, plan, tile_id, said_yes?) do
      state = perform(state, actions, house, asker(caller, house, plan, tile_id))
      {:reply, :ok, publish(state)}
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:press, target, key}, {caller, _tag}, state) do
    id = {caller, target, key}

    with nil <- find_hold(state, id),
         {:ok, actions, house} <- find_actions(state, target, key, false) do
      hold_ref = Process.monitor(caller)
      state = state |> press(actions, house, {hold_ref, id}) |> publish()
      {:reply, :ok, take_hold(state, hold_ref, id, List.first(actions))}
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
      _already_down -> {:reply, :ok, state}
    end
  end

  # A tap has no hold. So nothing can repeat it, and nobody has to let it go.
  def handle_call({:tap, target, key, said_yes?}, {caller, _tag}, state) do
    case find_actions(state, target, key, said_yes?) do
      {:ok, actions, house} ->
        ref = make_ref()
        state = press(state, actions, house, {{:tap, ref}, {caller, target, key}})
        {:reply, {:ok, ref}, publish(state)}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:send_text, room_id, text}, {caller, _tag}, state) do
    with {:ok, plan} <- plan(state, room_id),
         {:ok, action, house} <- State.type(state.house, plan, text) do
      asker = {{:text, make_ref()}, {caller, room_id, :text}}
      {:reply, :ok, perform(state, [action], house, asker)}
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:still_down, target, key}, {caller, _tag}, state),
    do: {:reply, :ok, allow_more(state, find_hold(state, {caller, target, key}))}

  def handle_call({:release, target, key}, {caller, _tag}, state),
    do: {:reply, :ok, let_go(state, find_hold(state, {caller, target, key}))}

  @impl true
  def handle_cast({:looked, entity, :ok}, state),
    do: {:noreply, %{state | no_picture: Map.delete(state.no_picture, entity)}}

  def handle_cast({:looked, entity, {:error, why}}, %{no_picture: none} = state) do
    reasons = Map.get(none, entity, [])

    if why in reasons do
      {:noreply, state}
    else
      Logger.warning("Home Assistant gives no picture of #{entity}: #{why}")
      {:noreply, %{state | no_picture: Map.put(none, entity, [why | reasons])}}
    end
  end

  @impl true
  def handle_info({:home_assistant, event}, state), do: {:noreply, hear(state, event)}
  def handle_info(:draw, state), do: {:noreply, publish(state)}

  def handle_info({:files, houses}, state),
    do: {:noreply, state |> take_house(houses) |> new_plans()}

  def handle_info({:voice_devices, devices}, state) do
    plans = Plan.with_voice(state.plans, devices)
    {:noreply, new_plans(%{state | voice: devices, plans: plans})}
  end

  def handle_info({:DOWN, watch, :process, _files, _reason}, %{watch: watch} = state) do
    state.clock.(:files_again, state.timing.files_again)
    {:noreply, state}
  end

  # While that process is not there, this comes again.
  def handle_info(:files_again, %{inventory: inventory} = state) do
    if inventory, do: :ok = Files.Server.hear(state.files, {:inventory, inventory})
    {:noreply, watch_files(state)}
  end

  def handle_info({:repeat, hold_ref}, state) do
    case state.holds do
      %{^hold_ref => %{left: 0}} -> {:noreply, state}
      %{^hold_ref => %{allowed: 0}} -> {:noreply, put_in(state.holds[hold_ref].waits?, true)}
      %{^hold_ref => hold} -> {:noreply, repeat(state, hold_ref, hold)}
      _it_ended -> {:noreply, state}
    end
  end

  def handle_info({:longest_hold, hold_ref}, state), do: {:noreply, stop(state, hold_ref)}

  def handle_info({:DOWN, hold_ref, :process, _caller, _reason}, state),
    do: {:noreply, let_go(state, hold_ref)}

  def handle_info({:deadline, entity, deadline}, state) do
    case state.deadlines do
      %{^entity => ^deadline} -> {:noreply, go_on(state, State.give_up(state.house, entity))}
      _a_later_wait -> {:noreply, state}
    end
  end

  def handle_info({:look_at_clock, id}, %{look: {_moment, id}} = state) do
    {actions, house} = State.time_over(state.house, state.plans, state.now.())
    for action <- actions, do: Logger.info("The time of #{action.entity} is over, so it goes off")
    {:noreply, go_on(%{state | look: nil}, {actions, house})}
  end

  # Something else goes off first now, or nothing does.
  def handle_info({:look_at_clock, _id}, state), do: {:noreply, state}

  def handle_info({:light_answer, entity, id}, state) do
    case state.lights do
      %{^entity => %{id: ^id}} -> {:noreply, next_for_light(state, entity)}
      _it_has_answered -> {:noreply, state}
    end
  end

  def handle_info({time, remote, id}, state)
      when time in [:key_waits, :key_answer, :key_lost, :text_counts],
      do: {:noreply, in_line(state, remote, &Line.time_over(&1, time, id))}

  # Each new link says this first.
  defp hear(%{house: %{linked?: false}} = state, :down), do: state

  # When the link ends, it does not say what became of the keys that were on their way. A tap counts as not taken then.
  defp hear(state, link) when link in [:up, :down] do
    Logger.info("The link to Home Assistant is #{link}")

    state =
      Enum.reduce(Map.keys(state.lines), state, &in_line(&2, &1, fn line -> Line.clear(line) end))

    # Several actions can have the same asker. The first word is the one that counts.
    taps = for {{{:tap, _ref}, _who}, _action} = tap <- askers(state), do: tap

    state =
      for {asker, action} <- Enum.uniq_by(taps, &elem(&1, 0)),
          reduce: state,
          do: (state -> say_not_taken(state, asker, action))

    go_on(%{state | out: [], lights: %{}}, State.link(state.house, link == :up))
  end

  defp hear(state, {:state, entity, report}),
    do: go_on(state, State.hear(state.house, entity, report))

  defp hear(state, {:missing, entity}), do: go_on(state, State.miss(state.house, entity))

  # These are for the files. A thing can have its name from there, and a room is an area.
  defp hear(%{files: files} = state, {about, what} = event) when about in [:names, :inventory] do
    if files, do: :ok = Files.Server.hear(files, event)
    if about == :inventory, do: %{state | inventory: what}, else: state
  end

  defp hear(%{house: %{region: region}} = state, {:region, region}), do: state

  defp hear(state, {:region, region}) do
    :ok = Clock.compare(region.time_zone)
    go_on(state, {[], State.region(state.house, region)})
  end

  defp hear(state, {:done, action}), do: answer(state, action, :done)

  defp hear(state, {:refused, action, :not_allowed}) do
    Logger.error("Orac never sends #{action.service} to #{action.entity}")
    answer(state, action, :refused)
  end

  defp hear(state, {:refused, action, reason}) do
    why = why(reason, secret?(state, action))
    Logger.warning("Home Assistant refused #{action.service} for #{action.entity}: #{why}")
    answer(state, action, :refused)
  end

  # The words of such an error can have the text or the command in them.
  defp why({:unexpected, _words}, true), do: "an error that it did not expect"
  defp why({:unexpected, words}, false), do: inspect(words)
  defp why(reason, _secret?), do: inspect(reason)

  # A text that a person typed can be a password, and the numbers can be a PIN.
  defp secret?(state, action),
    do: Keyboard.types?(action) or Enum.any?(state.plans, &Plan.number?(&1, action))

  # Most devices get their keys at once. So the same action can be out more than once.
  defp answer(state, action, result) do
    if OnOff.of_light?(action.service) do
      answer_of_light(state, action, result)
    else
      case {List.keytake(state.out, action, 0), one_at_a_time?(state, action)} do
        {{{_action, asker}, out}, _any} -> end_action(%{state | out: out}, action, asker, result)
        {nil, true} -> in_line(state, action.entity, &Line.answer(&1, action, result))
        {nil, false} -> end_action(state, action, :nobody, result)
      end
    end
  end

  defp answer_of_light(state, %{entity: entity} = action, result) do
    {his, out} = Enum.split_with(state.out, fn {one, _asker} -> one == action end)
    state = %{state | out: out}

    # When something newer is out or waits, this answer says nothing about what a person wants now.
    last? =
      case state.lights do
        %{^entity => %{action: out, next: nil}} -> out == action
        %{^entity => _something_waits} -> false
        _nothing_came_after_it -> true
      end

    state = if last?, do: end_action(state, action, :nobody, result), else: state

    state =
      for {_action, asker} <- his, reduce: state do
        state when result == :done -> say_all_taken(state, asker)
        state -> say_not_taken(state, asker, action)
      end

    case state.lights do
      %{^entity => %{action: ^action}} -> next_for_light(state, entity)
      _an_older_action -> state
    end
  end

  defp end_action(state, action, asker, :done),
    do: state |> settle(State.done(state.house, action)) |> say_taken(asker)

  defp end_action(state, action, asker, :refused),
    do: state |> go_on(State.refuse(state.house, action)) |> say_not_taken(asker, action)

  defp go_on(state, {actions, house}), do: perform(state, actions, house, :nobody)

  # The link tells the state of what is new. Until then, the rooms do not have it yet.
  defp new_plans(%{link: {module, link}} = state) do
    :ok = module.follow(link, state.plans)
    settle(state, State.keep(state.house, state.plans))
  end

  # A person can hide a room while a page there is open. Then it takes nothing any more, as if it were gone.
  defp plan(state, room_id) do
    case Enum.find(Plan.in_sight(state.plans), &(&1.id == room_id)) do
      nil -> {:error, :unknown_room}
      plan -> {:ok, plan}
    end
  end

  # Who hears when a device does not take what a push sends. It is nobody when the tile says that by itself. A push on what runs already
  # leaves its tile as it is.
  defp asker(caller, house, plan, tile_id) do
    if State.changing?(house, plan, tile_id),
      do: :nobody,
      else: {{:push, make_ref()}, {caller, plan.id, tile_id}}
  end

  # What a key sends now, and what the app knows when that has gone out.
  defp find_actions(state, {room_id, of}, key, said_yes?) do
    with {:ok, plan} <- plan(state, room_id),
         do: State.key(state.house, plan, of, key, said_yes?)
  end

  defp find_actions(state, room_id, key, said_yes?),
    do: find_actions(state, {room_id, :activity}, key, said_yes?)

  # Who pressed a key hears of its first action. When the key does what a tile does, that tile shows the others. A key of a
  # group can change several lights, and then all of them count. With nothing to send, everything is as the key wants it.
  defp press(state, [], house, asker), do: state |> settle(house) |> say_taken(asker)

  defp press(state, [action | others] = actions, house, asker) do
    if OnOff.of_light?(action.service),
      do: perform(state, actions, house, asker),
      else: state |> perform([action], house, asker) |> send_all(others, :nobody)
  end

  # Sends the actions that follow from what the app now knows. `asker` hears of an action that its device did
  # not take. It is the name of the press or the push, and then the process that asked, with what it asked
  # for. It is `:nobody` when a tile shows it.
  defp perform(state, actions, house, asker),
    do: state |> settle(house) |> send_all(actions, asker)

  defp send_all(state, actions, asker), do: Enum.reduce(actions, state, &send_out(&2, &1, asker))

  defp settle(state, house) do
    {actions, house} = State.silence(house, state.now.())
    write_down(state, State.since(state.house), State.since(house))
    deadlines = deadlines(state, house)
    state = %{state | house: house, deadlines: deadlines, lines: lines(state, house)}
    state |> send_all(actions, :nobody) |> look_at_clock() |> draw_later()
  end

  defp write_down(%{since: nil}, _before, _now), do: :ok
  defp write_down(_state, same, same), do: :ok
  defp write_down(%{since: server}, _before, now), do: Since.keep(server, now)

  # A computer can sleep, and somebody can put its clock right. So a look comes every minute until the time is over.
  defp look_at_clock(state) do
    case {State.next_off(state.house, state.plans), state.look} do
      {nil, _look} ->
        %{state | look: nil}

      {moment, {moment, _id}} ->
        state

      {moment, _another_or_none} ->
        id = make_ref()
        rest = moment |> DateTime.diff(state.now.(), :millisecond) |> max(0)
        state.clock.({:look_at_clock, id}, min(rest, state.timing.next_look))
        %{state | look: {moment, id}}
    end
  end

  # Another app came to the front, or the app there does something else now. So the last text can be gone.
  defp lines(state, house) do
    Map.new(state.lines, fn {remote, line} ->
      player = Enum.find_value(state.plans, &Plan.player(&1, remote))
      same? = State.front(house, player) == State.front(state.house, player)
      {remote, if(same?, do: line, else: Line.forget_text(line))}
    end)
  end

  defp send_out(state, action, asker) do
    cond do
      OnOff.of_light?(action.service) ->
        send_to_light(state, action, asker)

      one_at_a_time?(state, action) and not wakes?(state, action, asker) ->
        key = %{id: make_ref(), action: action, asker: asker, late?: false}
        in_line(state, action.entity, &Line.add(&1, key))

      true ->
        send_action(%{state | out: state.out ++ [{action, asker}]}, action)
    end
  end

  defp send_to_light(state, %{entity: entity} = action, asker) do
    case state.lights do
      %{^entity => %{next: {before, askers}}} ->
        put_in(state.lights[entity].next, {Light.join(before, action), askers ++ [asker]})

      %{^entity => %{next: nil}} ->
        put_in(state.lights[entity].next, {action, [asker]})

      _nothing_is_out ->
        goes_to_light(state, action, [asker])
    end
  end

  # What waited goes out now, if anything did. Only now can the light begin to answer it. When somebody has taken its file away
  # meanwhile, nothing more goes there.
  defp next_for_light(state, entity) do
    {line, lights} = Map.pop!(state.lights, entity)
    state = %{state | lights: lights}

    case {line.next, Enum.any?(state.plans, &(entity in &1.entities))} do
      {nil, _there?} ->
        state

      {{action, askers}, true} ->
        state |> wait_anew({:wanted, entity}) |> goes_to_light(action, askers)

      {{action, askers}, false} ->
        Enum.reduce(askers, state, &say_not_taken(&2, &1, action))
    end
  end

  defp goes_to_light(state, %{entity: entity} = action, askers) do
    id = make_ref()
    state.clock.({:light_answer, entity, id}, state.timing.light_answer)

    send_action(
      %{
        state
        | out: state.out ++ Enum.map(askers, &{action, &1}),
          lights: Map.put(state.lights, entity, %{id: id, action: action, next: nil})
      },
      action
    )
  end

  # The last look before an action leaves the house. One that is not on the list ends as if Home Assistant refused it.
  defp send_action(%{link: {module, link}} = state, action) do
    if Allowed.allowed?(action),
      do: :ok = module.send_action(link, action),
      else: send(self(), {:home_assistant, {:refused, action, :not_allowed}})

    state
  end

  defp one_at_a_time?(state, action), do: Enum.any?(state.plans, &Plan.one_at_a_time?(&1, action))

  # Whether an action is the wake of a push that is on its way. A person who presses "On" gets it in the line.
  defp wakes?(state, action, :nobody), do: Enum.any?(state.plans, &Plan.wakes?(&1, action))
  defp wakes?(_state, _action, _a_person), do: false

  # Changes the line of a device, and does what follows for its keys.
  defp in_line(state, remote, change) do
    {steps, line} = change.(line(state, remote))
    Enum.reduce(steps, put_in(state.lines[remote], line), &follow(&2, &1))
  end

  defp line(state, remote), do: Map.get(state.lines, remote, %Line{})

  defp follow(state, {:goes_out, %{action: action} = key}) do
    for {time, lasts} <- answer_times(action, state.timing), do: set_time(state, time, key, lasts)
    send_action(state, action)
  end

  defp follow(state, {:waits, key}) do
    set_time(state, :key_waits, key, state.timing.key_waits)
    state
  end

  # One tap brings one word, and a late one has had its word already.
  defp follow(state, {:done, %{late?: true}}), do: state
  defp follow(state, {:done, %{asker: asker}}), do: say_taken(state, asker)

  # The device can still take a late key. A tile waits for that, and a screen hears of it at once.
  defp follow(state, {:late, %{asker: asker, action: action}}),
    do: say_not_taken(state, asker, action)

  defp follow(state, {:failed, %{asker: :nobody, action: action}}),
    do: go_on(state, State.refuse(state.house, action))

  defp follow(state, {:failed, %{late?: true}}), do: state

  defp follow(state, {:failed, %{asker: asker, action: action}}),
    do: say_not_taken(state, asker, action)

  defp answer_times(action, timing) do
    if Keyboard.types?(action),
      do: %{key_lost: timing.text_lost, text_counts: timing.text_counts},
      else: Map.take(timing, [:key_answer, :key_lost])
  end

  defp set_time(state, time, %{id: id, action: %{entity: remote}}, lasts),
    do: state.clock.({time, remote, id}, lasts)

  # Only who tapped a key or sent a text hears that it was taken. A page shows what changes in the room.
  defp say_taken(state, {{:tap, ref}, {caller, _target, _key}}),
    do: say_to(state, caller, {:tapped, ref, :taken})

  defp say_taken(state, {{:text, _ref}, {caller, room_id, :text}}),
    do: say_to(state, caller, {:text, room_id, :ok})

  defp say_taken(state, _asker), do: state

  # A key of a group is taken when the last of its lights has it.
  defp say_all_taken(state, asker),
    do: if(List.keymember?(askers(state), asker, 0), do: state, else: say_taken(state, asker))

  # Who asked for the actions that are out, and for those that wait behind them.
  defp askers(state) do
    waiting =
      for {_light, %{next: {action, askers}}} <- state.lights, one <- askers, do: {one, action}

    for({action, one} <- state.out, do: {one, action}) ++ waiting
  end

  defp say_not_taken(state, :nobody, _action), do: state

  # One press brings one message at most. So a key that a person holds repeats no more then, and nobody hears
  # of its repeats that are out already.
  defp say_not_taken(state, {press, {caller, target, what}} = asker, action) do
    device = Enum.find_value(state.plans, &Plan.name_of(&1, action))
    key = Key.for_log(what)
    Logger.warning("Not taken: #{key} for #{inspect(target)}, by #{name(device) || "no device"}")
    state = say_to(state, caller, not_taken(press, target, what, device))
    state |> forget(asker) |> stop(press)
  end

  # Who hears what became of a key says next how that thing is now. So the rooms come before that word.
  defp say_to(state, caller, message) do
    state = publish(state)
    send(caller, message)
    state
  end

  # The chat taps keys too, and Claude gets no name that a file hides.
  defp not_taken({:tap, ref}, _target, _key, {name, false}),
    do: {:tapped, ref, {:not_taken, {:hidden, name}}}

  defp not_taken({:tap, ref}, _target, _key, device),
    do: {:tapped, ref, {:not_taken, name(device)}}

  defp not_taken({:text, _ref}, room_id, :text, _device), do: {:text, room_id, :failed}

  defp not_taken({:push, _ref}, room_id, id, device),
    do: {:push_not_taken, room_id, id, name(device)}

  defp not_taken(_a_press, target, key, device), do: {:not_taken, target, key, name(device)}

  defp name(nil), do: nil
  defp name({name, _show?}), do: name

  defp forget(state, asker) do
    lights =
      Map.new(state.lights, fn
        {light, %{next: {action, askers}} = line} ->
          {light, %{line | next: {action, Enum.reject(askers, &(&1 == asker))}}}

        nothing_waits ->
          nothing_waits
      end)

    out = for {action, one} <- state.out, do: {action, if(one == asker, do: :nobody, else: one)}
    %{state | out: out, lights: lights}
  end

  # Each new wait gets a time to end in. The deadline of an older one no longer counts.
  defp deadlines(state, house) do
    before = State.waits(state.house)

    for {about, wait} <- State.waits(house),
        wait != before[about],
        into: state.deadlines,
        do: {about, new_deadline(state, about, wait)}
  end

  # The time of a wait that goes on begins again.
  defp wait_anew(state, about) do
    case State.waits(state.house) do
      %{^about => wait} -> put_in(state.deadlines[about], new_deadline(state, about, wait))
      _it_ended -> state
    end
  end

  defp new_deadline(state, about, wait) do
    deadline = make_ref()
    state.clock.({:deadline, about, deadline}, Map.fetch!(state.timing, State.time(wait)))
    deadline
  end

  # The monitor of the caller also names the press and its hold. A timer of a hold that ended finds none.
  #
  # `left` is how many repeats the hold still has, and `allowed` is how many of them the last word allows.
  # `pause` is the time between two repeats. A hold that `waits?` for a word has no timer.
  defp take_hold(state, hold_ref, {_caller, _target, key} = id, action) do
    state.clock.({:longest_hold, hold_ref}, longest_hold(key, state.timing))
    state.clock.({:repeat, hold_ref}, state.timing.first_repeat)

    put_in(state.holds[hold_ref], %{
      id: id,
      left: State.repeats(key),
      allowed: 0,
      pause: pause(key, action, state.timing),
      waits?: false
    })
  end

  defp longest_hold(key, timing) when key in @arrows, do: timing.longest_arrow
  defp longest_hold(_key, timing), do: timing.longest_hold

  defp find_hold(state, id),
    do: Enum.find_value(state.holds, fn {hold_ref, hold} -> if hold.id == id, do: hold_ref end)

  defp allow_more(state, nil), do: state

  # A word makes no step by itself. The words that got stuck come all at once, and the release can be right
  # behind them.
  defp allow_more(state, hold_ref) do
    hold = state.holds[hold_ref]
    if hold.waits?, do: state.clock.({:repeat, hold_ref}, hold.pause)
    put_in(state.holds[hold_ref], %{hold | allowed: @repeats_for_a_word, waits?: false})
  end

  defp repeat(state, hold_ref, %{id: {_caller, target, key} = id} = hold) do
    with {:ok, actions, house} <- find_actions(state, target, key, false),
         false <- Enum.any?(actions, &busy?(state, &1)) do
      pause = pause(key, List.first(actions), state.timing)
      state.clock.({:repeat, hold_ref}, pause)
      hold = %{hold | pause: pause, left: one_less(hold.left), allowed: hold.allowed - 1}
      perform(put_in(state.holds[hold_ref], hold), actions, house, {hold_ref, id})
    else
      {:error, _reason} -> stop(state, hold_ref)
      _still_out -> look_again(state, hold_ref)
    end
  end

  # No repeat waits in a line. So none goes out after the finger is up.
  defp busy?(state, action), do: Line.busy?(line(state, action.entity))

  defp look_again(state, hold_ref) do
    state.clock.({:repeat, hold_ref}, state.timing.key_out)
    state
  end

  # The time between two repeats of a key.
  defp pause(key, action, timing), do: max(pace(key, timing), held(action, timing))

  # The sound gets louder slowly, so that a person can stop where they want. So does a light, up and down.
  defp pace(:volume_up, timing), do: timing.louder
  defp pace(key, timing) when key in @levels, do: timing.brighter
  defp pace(_key, timing), do: timing.repeat

  # A hub holds one key at a time. The next one waits for that. If it came sooner, the keys would pile
  # up in Home Assistant, and the screen would go on after the finger is up.
  defp held(%{data: %{hold_secs: hold}}, timing), do: round(hold * 1_000) + timing.between_holds
  defp held(_action, _timing), do: 0

  defp one_less(:infinity), do: :infinity
  defp one_less(left), do: left - 1

  # The key repeats no more, but it is still down. Only a release and a new press start it again.
  defp stop(state, hold_ref) do
    case state.holds do
      %{^hold_ref => _hold} -> put_in(state.holds[hold_ref].left, 0)
      _it_ended -> state
    end
  end

  defp let_go(state, nil), do: state

  defp let_go(state, hold_ref) do
    Process.demonitor(hold_ref, [:flush])
    %{state | holds: Map.delete(state.holds, hold_ref)}
  end

  # The message comes behind all that wait here already.
  defp draw_later(%{old?: true} = state), do: state

  defp draw_later(state) do
    send(self(), :draw)
    %{state | old?: true}
  end

  defp publish(%{old?: false} = state), do: state

  defp publish(last) do
    state = look_at_rooms(%{last | old?: false})
    if state.rooms != last.rooms, do: tell(state.topic, state.rooms)

    if state.with_cameras != last.with_cameras,
      do: tell(with_cameras(state.topic), state.with_cameras)

    state
  end

  defp tell(topic, rooms),
    do: :ok = Phoenix.PubSub.broadcast(Orac.PubSub, topic, {:rooms, rooms})

  defp look_at_rooms(%{house: house, plans: plans} = state) do
    {rooms, with_cameras} = State.both_ways(house, plans)
    %{state | rooms: rooms, with_cameras: with_cameras}
  end
end
