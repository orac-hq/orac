defmodule Orac.House.Server do
  @moduledoc """
  The process behind `Orac.House`.

  It hears Home Assistant over the link, sends what a person asks for, and tells every screen when
  a room changes. `Orac.House.State` works out what each of those means. This process adds the
  time: a key repeats while a screen says that it is down, and a request that nobody answers comes to an
  end.

  The rooms come from the files of the house, as `Orac.Files.Server` reads them. When a person changes a file, the rooms
  change too, and everything else goes on.

  A Roku, and an Apple TV with a remote of its own, gets one key at a time, as `Orac.House.Line` says.
  Every other device gets its keys at once. The wake of a push has no place in that line. Home Assistant sends it
  beside a key, so no key of a person waits for it.
  """

  use GenServer

  require Logger

  alias Orac.Files
  alias Orac.House.{Keyboard, Line, Plan, State}

  # In milliseconds. Most of these times come from measurements on real devices, with some room for slower ones.
  #
  # In a room with no hub, the television is the last to answer. Home Assistant looks at it every 10 seconds, and for 35
  # seconds after an "off" it says that it is off.
  #
  # A hub can need 5 to 6 seconds for its "off". A television that came on by it took no key after 2 seconds, and it took
  # one after 9. With a key 2.6 seconds before that "off", the television went off.
  #
  # An iPhone can end a touch and tell the page nothing about it. The page then goes on to say that the key is down, until
  # the next touch, and an arrow runs on. So `longest_hold` is only 4 seconds. The sound still gets louder by its 20
  # points in that time.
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
  @timing %{
    first_repeat: 400,
    repeat: 150,
    louder: 250,
    between_holds: 50,
    longest_hold: 4_000,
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
    text_counts: 120_000
  }

  # How many repeats one word of the page allows. A page says every 0.3 seconds that a key is still down, and the
  # fastest keys repeat every 0.15 seconds. So the words come often enough, and after the last one a key makes
  # these repeats at most.
  @repeats_for_a_word 2

  defstruct [
    :files,
    :name,
    :plans,
    :link,
    :topic,
    :timing,
    :clock,
    house: %State{},
    rooms: [],
    lines: %{},
    out: [],
    holds: %{},
    deadlines: %{},
    not_yet: []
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
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    opts = Keyword.put_new(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: opts[:name])
  end

  @doc "The topic on which the house with this name says that a room changed."
  @spec topic(GenServer.name()) :: String.t()
  def topic(name), do: "house:#{inspect(name)}"

  @doc "The plan of each room, as it is now. The link asks for them when it starts."
  @spec plans(GenServer.server()) :: [Plan.t()]
  def plans(server \\ __MODULE__), do: GenServer.call(server, :plans)

  @impl true
  def init(opts) do
    state =
      take_house(
        %__MODULE__{
          files: opts[:files],
          link: Keyword.fetch!(opts, :link),
          topic: topic(opts[:name]),
          timing: Map.merge(@timing, Map.new(opts[:timing] || [])),
          clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2))
        },
        opts[:plans] || houses(Keyword.fetch!(opts, :files))
      )

    {:ok, %{state | rooms: rooms(state)}}
  end

  # First this process hears of each change, and then it asks. So it misses none.
  defp houses(files) do
    :ok = Files.Server.subscribe(files)
    Files.Server.houses(files)
  end

  defp take_house(state, [%Files.Place{} = house | others]) do
    for %{id: id} <- others,
        do: Logger.warning("Orac runs one house for now, #{house.id}. So it leaves #{id} out")

    %{say_not_yet(state, Plan.not_yet(house)) | name: house.name, plans: Plan.all(house)}
  end

  # Until somebody has written a file, there is no room.
  defp take_house(state, plans), do: %{state | name: "Home", plans: plans}

  # A person changes the files many times. So the log says it only when it is new.
  defp say_not_yet(%{not_yet: not_yet} = state, not_yet), do: state

  defp say_not_yet(state, not_yet) do
    if not_yet != [],
      do: Logger.info("Orac does not use these files yet: #{Enum.join(not_yet, ", ")}")

    %{state | not_yet: not_yet}
  end

  @impl true
  def handle_call(:rooms, _from, state), do: {:reply, state.rooms, state}
  def handle_call(:plans, _from, state), do: {:reply, state.plans, state}
  def handle_call(:name, _from, state), do: {:reply, state.name, state}

  def handle_call({:push, room_id, tile_id}, {caller, _tag}, state) do
    with {:ok, plan} <- plan(state, room_id),
         {:ok, actions, house} <- State.push(state.house, plan, tile_id) do
      {:reply, :ok, perform(state, actions, house, asker(caller, house, plan, tile_id))}
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:press, target, key}, {caller, _tag}, state) do
    id = {caller, target, key}

    with nil <- find_hold(state, id),
         {:ok, actions, house} <- find_actions(state, target, key) do
      hold_ref = Process.monitor(caller)
      state = press(state, actions, house, {hold_ref, id})
      {:reply, :ok, take_hold(state, hold_ref, id, List.first(actions))}
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
      _already_down -> {:reply, :ok, state}
    end
  end

  # A tap has no hold. So nothing can repeat it, and nobody has to let it go.
  def handle_call({:tap, target, key}, {caller, _tag}, state) do
    case find_actions(state, target, key) do
      {:ok, actions, house} ->
        ref = make_ref()
        {:reply, {:ok, ref}, press(state, actions, house, {{:tap, ref}, {caller, target, key}})}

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
  def handle_info({:home_assistant, event}, state), do: {:noreply, hear(state, event)}

  # The link tells the state of what is new. Until then, the rooms do not have it yet.
  def handle_info({:files, houses}, %{link: {module, link}} = state) do
    state = take_house(state, houses)
    :ok = module.follow(link, state.plans)
    {:noreply, settle(state, State.keep(state.house, state.plans))}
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

  def handle_info({time, remote, id}, state)
      when time in [:key_waits, :key_answer, :key_lost, :text_counts],
      do: {:noreply, in_line(state, remote, &Line.time_over(&1, time, id))}

  # When the link ends, it does not say what became of the keys that were on their way. A tap counts as not taken then.
  defp hear(state, link) when link in [:up, :down] do
    Logger.info("The link to Home Assistant is #{link}")

    state =
      Enum.reduce(Map.keys(state.lines), state, &in_line(&2, &1, fn line -> Line.clear(line) end))

    for {action, {{:tap, _ref}, _who} = asker} <- state.out,
        do: say_not_taken(state, asker, action)

    go_on(%{state | out: []}, State.link(state.house, link == :up))
  end

  defp hear(state, {:state, entity, report}),
    do: go_on(state, State.hear(state.house, entity, report))

  defp hear(state, {:missing, entity}), do: go_on(state, {[], State.miss(state.house, entity)})

  # The files read the names. A thing can have its name from there.
  defp hear(%{files: nil} = state, {:names, _names}), do: state

  defp hear(%{files: files} = state, {:names, names}) do
    :ok = Files.Server.hear_names(files, names)
    state
  end

  defp hear(state, {:done, action}), do: answer(state, action, :done)

  defp hear(state, {:refused, action, reason}) do
    why = why(reason, Keyboard.types?(action))
    Logger.warning("Home Assistant refused #{action.service} for #{action.entity}: #{why}")
    answer(state, action, :refused)
  end

  # A text that a person typed can be a password, and the words of such an error can have it in them.
  defp why({:unexpected, _words}, true), do: "an error that it did not expect"
  defp why({:unexpected, words}, false), do: inspect(words)
  defp why(reason, _types?), do: inspect(reason)

  # Most devices get their keys at once. So the same action can be out more than once.
  defp answer(state, action, result) do
    case {List.keytake(state.out, action, 0), one_at_a_time?(state, action)} do
      {{{_action, asker}, out}, _any} -> end_action(%{state | out: out}, action, asker, result)
      {nil, true} -> in_line(state, action.entity, &Line.answer(&1, action, result))
      {nil, false} -> end_action(state, action, :nobody, result)
    end
  end

  defp end_action(state, action, asker, :done),
    do: state |> settle(State.done(state.house, action)) |> say_taken(asker)

  defp end_action(state, action, asker, :refused),
    do: state |> go_on(State.refuse(state.house, action)) |> say_not_taken(asker, action)

  defp go_on(state, {actions, house}), do: perform(state, actions, house, :nobody)

  defp plan(state, room_id) do
    case Enum.find(state.plans, &(&1.id == room_id)) do
      nil -> {:error, :unknown_room}
      plan -> {:ok, plan}
    end
  end

  # Who hears when a device does not take what a push sends. The tile of a push that is on its way says by
  # itself that the push failed, so then it is nobody. A push on what runs already leaves its tile as it is.
  defp asker(caller, house, plan, tile_id) do
    on_its_way? = &match?(%{id: ^tile_id, state: :changing}, &1)

    if Enum.any?(State.room(house, plan).tiles, on_its_way?),
      do: :nobody,
      else: {{:push, make_ref()}, {caller, plan.id, tile_id}}
  end

  # What a key sends now, and what the app knows when that has gone out.
  defp find_actions(state, {room_id, of}, key) do
    with {:ok, plan} <- plan(state, room_id), do: State.key(state.house, plan, of, key)
  end

  defp find_actions(state, room_id, key), do: find_actions(state, {room_id, :activity}, key)

  # Who pressed a key hears of its first action. When the key does what a tile does, that tile shows the others. With
  # nothing to send, everything is as the key wants it.
  defp press(state, [], house, asker), do: state |> settle(house) |> say_taken(asker)

  defp press(state, [action | others], house, asker),
    do: state |> perform([action], house, asker) |> perform(others, house, :nobody)

  # Sends the actions that follow from what the app now knows. `asker` hears of an action that its device did
  # not take. It is the name of the press or the push, and then the process that asked, with what it asked
  # for. It is `:nobody` when a tile shows it.
  defp perform(state, actions, house, asker),
    do: Enum.reduce(actions, settle(state, house), &send_out(&2, &1, asker))

  defp settle(state, house) do
    deadlines = deadlines(state, house)
    publish(%{state | house: house, deadlines: deadlines, lines: lines(state, house)})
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
    if one_at_a_time?(state, action) and not wakes?(state, action, asker) do
      key = %{id: make_ref(), action: action, asker: asker, late?: false}
      in_line(state, action.entity, &Line.add(&1, key))
    else
      send_action(%{state | out: state.out ++ [{action, asker}]}, action)
    end
  end

  defp send_action(%{link: {module, link}} = state, action) do
    :ok = module.send_action(link, action)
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
  defp say_taken(state, {{:tap, ref}, {caller, _target, _key}}) do
    send(caller, {:tapped, ref, :taken})
    state
  end

  defp say_taken(state, {{:text, _ref}, {caller, room_id, :text}}) do
    send(caller, {:text, room_id, :ok})
    state
  end

  defp say_taken(state, _asker), do: state

  defp say_not_taken(state, :nobody, _action), do: state

  # One press brings one message at most. So a key that a person holds repeats no more then, and nobody hears
  # of its repeats that are out already.
  defp say_not_taken(state, {press, {caller, target, what}} = asker, action) do
    name = Enum.find_value(state.plans, &Plan.name_of(&1, action))
    Logger.warning("Not taken: #{what} for #{inspect(target)}, by #{name || "no device"}")
    send(caller, not_taken(press, target, what, name))
    stop(%{state | out: Enum.map(state.out, &forget(&1, asker))}, press)
  end

  defp not_taken({:tap, ref}, _target, _key, name), do: {:tapped, ref, {:not_taken, name}}
  defp not_taken({:text, _ref}, room_id, :text, _name), do: {:text, room_id, :failed}
  defp not_taken({:push, _ref}, room_id, id, name), do: {:push_not_taken, room_id, id, name}
  defp not_taken(_a_press, target, key, name), do: {:not_taken, target, key, name}

  defp forget({action, asker}, asker), do: {action, :nobody}
  defp forget(another, _asker), do: another

  # Each new wait gets a time to end in. The deadline of an older one no longer counts.
  defp deadlines(state, house) do
    before = State.waits(state.house)

    for {entity, wait} <- State.waits(house), wait != before[entity], into: state.deadlines do
      deadline = make_ref()
      state.clock.({:deadline, entity, deadline}, patience(wait, state.timing))
      {entity, deadline}
    end
  end

  defp patience({:off, _times}, timing), do: timing.long_off
  defp patience({:last_word, _activity}, timing), do: timing.last_word
  defp patience({_request, {:television, 0, true}}, timing), do: timing.television_silence
  defp patience({_request, {:television, _level, _plays?}}, timing), do: timing.television_step

  # Home Assistant gives a hub 60 seconds to start an activity.
  defp patience({_request, starting}, timing) when starting != nil, do: timing.longest_start
  defp patience({{:wake, %{wakes: %{left: 0}}}, nil}, timing), do: timing.tile_answer
  defp patience({{:wake, _tile}, nil}, timing), do: timing.wake_again
  defp patience({{:can_wake, _off, _awake}, nil}, timing), do: timing.wake_again
  defp patience({{:off_again, _off, _awake}, nil}, timing), do: timing.off_again
  defp patience({{:tile, %{steps: _steps}, _progress}, nil}, timing), do: timing.room_answer
  defp patience({{:tile, _tile, _progress}, nil}, timing), do: timing.tile_answer
  defp patience({{:before, _tile}, nil}, timing), do: timing.before
  defp patience({{:afterwards, _tile}, nil}, timing), do: timing.afterwards
  defp patience({{:sign, _tile}, nil}, timing), do: timing.television_sign

  defp patience({{:turned_on, %{television: %{left: left}}}, nil}, timing) when left > 0,
    do: timing.television_again

  defp patience({{waits, _tile}, nil}, timing) when waits in [:turned_on, :toggled],
    do: timing.television_last

  defp patience({{:input, _tile}, nil}, timing), do: timing.television_input
  defp patience({{:level, _level}, nil}, timing), do: timing.volume_answer

  # The monitor of the caller also names the press and its hold. A timer of a hold that ended finds none.
  #
  # `left` is how many repeats the hold still has, and `allowed` is how many of them the last word allows.
  # `pause` is the time between two repeats. A hold that `waits?` for a word has no timer.
  defp take_hold(state, hold_ref, {_caller, _target, key} = id, action) do
    state.clock.({:longest_hold, hold_ref}, state.timing.longest_hold)
    state.clock.({:repeat, hold_ref}, state.timing.first_repeat)

    put_in(state.holds[hold_ref], %{
      id: id,
      left: State.repeats(key),
      allowed: 0,
      pause: pause(key, action, state.timing),
      waits?: false
    })
  end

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
    with {:ok, [action], house} <- find_actions(state, target, key),
         false <- busy?(state, action) do
      pause = pause(key, action, state.timing)
      state.clock.({:repeat, hold_ref}, pause)
      hold = %{hold | pause: pause, left: one_less(hold.left), allowed: hold.allowed - 1}
      perform(put_in(state.holds[hold_ref], hold), [action], house, {hold_ref, id})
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

  # The sound gets louder slowly, so that a person can stop where they want.
  defp pause(:volume_up, _action, timing), do: timing.louder

  # A hub holds one key at a time. The next one waits for that. If it came sooner, the keys would pile
  # up in Home Assistant, and the screen would go on after the finger is up.
  defp pause(_key, %{data: %{hold_secs: hold}}, timing),
    do: max(timing.repeat, round(hold * 1_000) + timing.between_holds)

  defp pause(_key, _action, timing), do: timing.repeat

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

  defp rooms(state), do: Enum.map(state.plans, &State.room(state.house, &1))

  defp publish(state) do
    rooms = rooms(state)

    if rooms != state.rooms,
      do: :ok = Phoenix.PubSub.broadcast(Orac.PubSub, state.topic, {:rooms, rooms})

    %{state | rooms: rooms}
  end
end
