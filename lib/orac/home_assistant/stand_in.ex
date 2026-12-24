defmodule Orac.HomeAssistant.StandIn do
  @moduledoc """
  Stands in for Home Assistant, the Harmony Hubs, the speakers and the devices of a room with no hub,
  so that a screen can be built with no kit. It reports what they would report, and it logs each
  action that the app sends.

  Drive it from the console of the app (`iex -S mix phx.server`):

      alias Orac.HomeAssistant.StandIn

      # A person uses the Harmony remote.
      StandIn.harmony_remote("remote.living_room", "Watch TV")
      StandIn.harmony_remote("remote.living_room", "PowerOff")

      # Home Assistant goes away, and comes back.
      StandIn.stop_answering()
      StandIn.answer()

      # The next push on an activity does nothing. The tile fails after 10 seconds, or after 50 in a
      # room with no hub: the television does not follow its player there. In a room where only the Apple TV
      # counts, it sleeps on, and it wakes 6 seconds later by the next wake.
      StandIn.miss_next_start()

      # The next activity of a hub starts, and Home Assistant is done with it in time. The hub says 33 seconds later
      # that the activity runs. It takes keys in that time, but Home Assistant holds back the start of another one.
      StandIn.delay_next_last_word()

      # The next activity of a hub starts, and its television misses that and stays off. A key for on helps.
      StandIn.miss_next_television()

      # The television of a hub sleeps deeply. It misses the start of an activity and each key for on. Only its one
      # key for on and off wakes it.
      StandIn.sleep_deeply("remote.living_room")

      # Somebody sets up the devices of a room with no hub. The option `:missing` has the ids of the
      # rooms that wait for it.
      StandIn.set_up("loft")

      # A Roku, or an Apple TV with a remote of its own, hangs and takes no key. Later it takes keys again.
      StandIn.stop_taking_keys("remote.bedroom_roku")
      StandIn.take_keys("remote.bedroom_roku")

      # An app on the Apple TV of a room opens a text field, or leaves it. Then what somebody typed there. In a room with
      # a Roku, `:closed` leaves the field with the Roku's own remote, and the app does not see that.
      StandIn.text_field("loft", :open)
      StandIn.text_field("loft", :closed)
      StandIn.text("loft")

  An activity takes 3 seconds to start. The option `:start_time` changes that, in milliseconds. A
  hub starts one activity at a time, and the next push waits for the end of that start. A push on the
  activity that the hub names already does nothing. Home Assistant is done with a push when the start ends, and the hub
  says at that moment that the activity runs. When its last word is late, the option `:late_time` changes the 33 seconds.

  Only the speaker of a room with a hub shows that its television came on. It turns to the television after a
  third of the start, and it stays there for 10 minutes after the television went off, as a real Sonos speaker does. The
  options `:television_time` and `:quiet_time` change those.

  A Roku, or an Apple TV with a remote of its own, takes 0.1 seconds for a key, as a real Roku does.
  While it hangs, each key ends with an error after 5 seconds. The options `:key_time` and `:hang_time` change
  those. The one of a room with a hub is not connected until a push asks for that, as after a start of Home
  Assistant. Nothing here shows what its keys do.

  An Apple TV sleeps on when a wake comes in the first 10 seconds after its "off", with no error. A real one took
  none after 3.6 seconds, and it took one after 17. The option `:deaf_time` changes that.

  One that takes a wake says 5.5 seconds later that it is awake, as a real one does. The option `:wake_time` changes
  that. Nobody knows what a real one does with an "off" in that time. Here it wakes all the same.

  An old Samsung TV is away while it is off, and it reports no level.

  OK on an Apple TV with a remote of its own opens a text field, as it does on the search of an app. Back, Home and its
  "off" leave the field, and what was in it is gone then. A text goes in only while the field is open, and it takes the
  place of the one before. A Roku takes each text, one letter in the time of one key, and it adds it to the one before
  until Back or Home. A key that goes out before a text takes one letter away. One of those too many leaves the field, and
  the text goes nowhere. Nobody knows if a real one does that.
  """

  @behaviour Orac.HomeAssistant

  use GenServer

  require Logger

  alias Orac.{Harmony, House.Appliance, House.Plan, House.TypedText}

  @services ~w(turn_on turn_off toggle send_command volume_set volume_mute)

  @impl Orac.HomeAssistant
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @impl Orac.HomeAssistant
  def send_action(server, action), do: GenServer.cast(server, {:action, action})

  @doc "Starts an activity as a Harmony remote does, with no push in the app."
  @spec harmony_remote(String.t(), String.t(), GenServer.server()) :: :ok
  def harmony_remote(remote, activity, server \\ __MODULE__),
    do: GenServer.call(server, {:harmony_remote, remote, activity})

  @doc "Goes away, as Home Assistant does when it restarts."
  @spec stop_answering(GenServer.server()) :: :ok
  def stop_answering(server \\ __MODULE__), do: GenServer.call(server, :stop_answering)

  @doc "Comes back, and reports every state again."
  @spec answer(GenServer.server()) :: :ok
  def answer(server \\ __MODULE__), do: GenServer.call(server, :answer)

  @doc "Lets the next start of an activity come to nothing."
  @spec miss_next_start(GenServer.server()) :: :ok
  def miss_next_start(server \\ __MODULE__), do: GenServer.call(server, :miss_next_start)

  @doc "Lets a hub say late that its next activity runs."
  @spec delay_next_last_word(GenServer.server()) :: :ok
  def delay_next_last_word(server \\ __MODULE__),
    do: GenServer.call(server, :delay_next_last_word)

  @doc "Lets the television of the next activity of a hub stay off."
  @spec miss_next_television(GenServer.server()) :: :ok
  def miss_next_television(server \\ __MODULE__),
    do: GenServer.call(server, :miss_next_television)

  @doc "Lets the television of this hub sleep deeply, until its one key for on and off."
  @spec sleep_deeply(String.t(), GenServer.server()) :: :ok
  def sleep_deeply(remote, server \\ __MODULE__),
    do: GenServer.call(server, {:sleep_deeply, remote})

  @doc "Sets up the devices of a room with no hub, as a person does in Home Assistant."
  @spec set_up(String.t(), GenServer.server()) :: :ok
  def set_up(room, server \\ __MODULE__), do: GenServer.call(server, {:set_up, room})

  @doc "Lets a device with a remote of its own hang. It takes no key then."
  @spec stop_taking_keys(String.t(), GenServer.server()) :: :ok
  def stop_taking_keys(remote, server \\ __MODULE__),
    do: GenServer.call(server, {:stop_taking_keys, remote})

  @doc "Lets that device take keys again."
  @spec take_keys(String.t(), GenServer.server()) :: :ok
  def take_keys(remote, server \\ __MODULE__), do: GenServer.call(server, {:take_keys, remote})

  @doc "Opens or closes the text field on the Apple TV of this room."
  @spec text_field(String.t(), :open | :closed, GenServer.server()) :: :ok
  def text_field(room, field, server \\ __MODULE__),
    do: GenServer.call(server, {:text_field, room, field})

  @doc "What is in the text field on the Apple TV or the Roku of this room."
  @spec text(String.t(), GenServer.server()) :: String.t()
  def text(room, server \\ __MODULE__), do: GenServer.call(server, {:text, room})

  @impl GenServer
  def init(opts) do
    plans = Keyword.fetch!(opts, :plans)
    start_time = Keyword.get(opts, :start_time, 3_000)

    state = %{
      owner: Keyword.fetch!(opts, :owner),
      start_time: start_time,
      television_time: Keyword.get(opts, :television_time, div(start_time, 3)),
      quiet_time: Keyword.get(opts, :quiet_time, 600_000),
      key_time: Keyword.get(opts, :key_time, 100),
      hang_time: Keyword.get(opts, :hang_time, 5_000),
      deaf_time: Keyword.get(opts, :deaf_time, 10_000),
      wake_time: Keyword.get(opts, :wake_time, 5_500),
      late_time: Keyword.get(opts, :late_time, 33_000),
      reports: plans |> Enum.flat_map(&reports/1) |> Map.new(),
      rooms: Map.new(plans, &{&1.id, &1}),
      missing: Keyword.get(opts, :missing, []),
      starts: %{},
      started_by: %{},
      sources: %{},
      televisions: %{},
      queues: %{},
      hanging: MapSet.new(),
      texts: %{},
      went_off: %{},
      answering?: true,
      miss_next_start?: false,
      miss_next_television?: false,
      delay_next_last_word?: false
    }

    {:ok, state, {:continue, :report_all}}
  end

  @impl GenServer
  def handle_continue(:report_all, state) do
    missing = Enum.flat_map(state.missing, &Map.fetch!(state.rooms, &1).entities)

    for {entity, report} <- state.reports do
      if entity in missing,
        do: tell(state, {:missing, entity}),
        else: tell(state, {:state, entity, report})
    end

    tell(state, :up)
    {:noreply, state}
  end

  @impl GenServer
  def handle_call({:harmony_remote, remote, activity}, _from, state),
    do: {:reply, :ok, start(state, remote, activity)}

  def handle_call(:stop_answering, _from, state) do
    tell(state, :down)
    {:reply, :ok, %{state | answering?: false}}
  end

  def handle_call(:answer, _from, state),
    do: {:reply, :ok, %{state | answering?: true}, {:continue, :report_all}}

  def handle_call(:miss_next_start, _from, state),
    do: {:reply, :ok, %{state | miss_next_start?: true}}

  def handle_call(:delay_next_last_word, _from, state),
    do: {:reply, :ok, %{state | delay_next_last_word?: true}}

  def handle_call(:miss_next_television, _from, state),
    do: {:reply, :ok, %{state | miss_next_television?: true}}

  def handle_call({:sleep_deeply, remote}, _from, state),
    do: {:reply, :ok, put_in(state.televisions[remote], :sleeps_deeply)}

  def handle_call({:set_up, room}, _from, state) do
    for entity <- Map.fetch!(state.rooms, room).entities,
        do: tell(state, {:state, entity, state.reports[entity]})

    {:reply, :ok, %{state | missing: List.delete(state.missing, room)}}
  end

  def handle_call({:stop_taking_keys, remote}, _from, state),
    do: {:reply, :ok, update_in(state.hanging, &MapSet.put(&1, remote))}

  def handle_call({:take_keys, remote}, _from, state),
    do: {:reply, :ok, update_in(state.hanging, &MapSet.delete(&1, remote))}

  def handle_call({:text_field, room, field}, _from, state) do
    %{remote: remote} = keyboard(state, &(&1.id == room))
    {:reply, :ok, set_field(state, remote, field)}
  end

  def handle_call({:text, room}, _from, state) do
    %{remote: remote} = keyboard(state, &(&1.id == room))
    {:reply, Map.get(state.texts, remote, ""), state}
  end

  @impl GenServer
  def handle_cast({:action, action}, %{answering?: false} = state) do
    send(state.owner, {:home_assistant, {:refused, action, :no_answer}})
    {:noreply, state}
  end

  def handle_cast({:action, action}, state) do
    Logger.info("Stand-in: #{action.service} #{action.entity} #{inspect(action.data)}")

    case answer(state, action) do
      {:at_its_end, activity} ->
        {:noreply, start_or_wait(state, action.entity, {activity, action})}

      {time, answer} ->
        Process.send_after(self(), {:answer, answer}, time)
        {:noreply, if(answer == {:done, action}, do: act(state, action), else: state)}
    end
  end

  @impl GenServer
  def handle_info({:answer, answer}, state) do
    tell(state, answer)
    {:noreply, state}
  end

  def handle_info({:timeout, timer, {speaker, says, source}}, state) do
    case state.sources do
      %{^speaker => ^timer} -> {:noreply, change(state, speaker, says, %{"source" => source})}
      _a_later_change -> {:noreply, state}
    end
  end

  def handle_info({:timeout, timer, {:last_word, remote}}, state) do
    case state.starts do
      %{^remote => ^timer} -> {:noreply, say_last_word(state, remote)}
      _a_later_start -> {:noreply, state}
    end
  end

  def handle_info({:timeout, timer, starting}, state) do
    case state.starts do
      %{^starting => ^timer} -> {:noreply, finish_start(state, starting)}
      _a_later_start -> {:noreply, state}
    end
  end

  # What Home Assistant says of an action, and after how many milliseconds. It is done with an activity that a hub starts
  # at the end of that start.
  defp answer(state, %{service: service, entity: entity} = action) do
    activity = activity(action)

    cond do
      entity in state.hanging -> {state.hang_time, {:refused, action, "Timeout communicating"}}
      activity != nil and starts?(state, entity, activity) -> {:at_its_end, activity}
      no_field?(state, action) -> {0, {:refused, action, "No text input field is focused"}}
      one_at_a_time?(state, action) -> {state.key_time * keys_in(action), {:done, action}}
      String.ends_with?(service, @services) -> {0, {:done, action}}
      true -> {0, {:refused, action, :unknown_service}}
    end
  end

  # The activity of a hub that an action starts, if it is one. With no activity, `remote.turn_on` connects an Apple TV.
  defp activity(%{service: "remote.turn_on", data: %{activity: activity}}), do: activity
  defp activity(%{service: "remote.turn_off"}), do: Harmony.power_off()
  defp activity(_another_action), do: nil

  defp starts?(%{miss_next_start?: true}, _remote, _activity), do: false

  defp starts?(state, remote, activity) do
    activity == Harmony.power_off() or
      state.reports[remote].attributes["current_activity"] != activity
  end

  defp one_at_a_time?(state, action),
    do: Enum.any?(Map.values(state.rooms), &Plan.one_at_a_time?(&1, action))

  defp no_field?(state, %{service: "apple_tv.set_keyboard_text", entity: remote}),
    do: state.reports[sensor(state, remote)].state != "on"

  defp no_field?(_state, _another_action), do: false

  # A Roku takes a text one letter at a time, and each key before it.
  defp keys_in(%{data: %{command: %TypedText{text: "Lit_" <> letters, deletes: deletes}}}),
    do: length(deletes) + String.length(letters)

  defp keys_in(_one_key_or_a_text_for_an_apple_tv), do: 1

  defp reports(%{remote: nil} = plan) do
    others = for entity <- plan.entities, do: {entity, plain("off")}

    others ++
      Enum.flat_map(plan.appliances, fn
        %{kind: :apple_tv} = player ->
          [{player.remote, plain("on")}, {player.player, plain("off")}]

        %{kind: :roku} = player ->
          [{player.remote, plain("on")}, {player.player, plain("idle")}]

        television ->
          for entity <- [television.remote, television.player], do: {entity, off(television)}
      end)
  end

  defp reports(plan) do
    others = for entity <- plan.entities, do: {entity, plain("off")}
    off = %{"current_activity" => Harmony.power_off(), "activity_starting" => nil}

    others ++
      [
        {plan.remote, %{state: "off", attributes: off}},
        {plan.speaker, %{state: "idle", attributes: sound(0.3)}}
      ]
  end

  defp plain(state), do: %{state: state, attributes: %{}}
  defp sound(level), do: %{"volume_level" => level, "is_volume_muted" => false}

  defp off(%{kind: :old_samsung_tv}), do: plain("unavailable")
  defp off(%{kind: :samsung_tv}), do: plain("off")

  # An old television says that it is not mute, also while it is.
  defp on(%{kind: :old_samsung_tv}), do: %{state: "on", attributes: %{"is_volume_muted" => false}}
  defp on(%{kind: :samsung_tv}), do: %{state: "on", attributes: sound(0.2)}

  # With no activity, this connects Home Assistant to an Apple TV.
  defp act(state, %{service: "remote.turn_on", data: data} = action) when data == %{},
    do: switch(state, action)

  # The start of an activity that comes to nothing, or of one that the hub names already.
  defp act(state, %{service: "remote.turn_" <> _on_or_off}),
    do: %{state | miss_next_start?: false}

  defp act(state, %{entity: remote, data: %{text: %TypedText{text: text}}}),
    do: put_in(state.texts[remote], text)

  defp act(state, %{entity: remote, data: %{command: %TypedText{text: "Lit_" <> new} = typed}}) do
    last = Map.get(state.texts, remote, "")

    case String.length(last) - length(typed.deletes) do
      left when left >= 0 -> put_in(state.texts[remote], String.slice(last, 0, left) <> new)
      _one_key_too_many -> set_field(state, remote, :closed)
    end
  end

  defp act(state, %{service: "remote.send_command", entity: remote, data: data} = action) do
    state = use_field(state, remote, data.command)

    case {appliance(state, :remote, remote), room(state, remote)} do
      {{appliance, television}, nil} -> press(state, appliance, television, data.command)
      {nil, %{tiles: tiles}} -> press_by_the_hub(state, tiles, action)
      {nil, nil} -> state
    end
  end

  defp act(state, %{service: "media_player.volume_set", entity: speaker, data: data}),
    do: change(state, speaker, %{"volume_level" => data.volume_level})

  defp act(state, %{service: "media_player.volume_mute", entity: speaker, data: data}),
    do: change(state, speaker, %{"is_volume_muted" => data.is_volume_muted})

  defp act(state, %{service: "media_player.turn_off", entity: player} = action) do
    case appliance(state, :player, player) do
      {television, television} -> switch_off(state, television)
      nil -> switch(state, action)
    end
  end

  defp act(state, action), do: switch(state, action)

  defp switch(state, %{service: service, entity: entity}) do
    case {String.split(service, "."), state.reports[entity]} do
      {[_domain, "turn_on"], _report} ->
        change(state, entity, "on", %{})

      {[_domain, "turn_off"], _report} ->
        change(state, entity, "off", %{})

      {[_domain, "toggle"], %{state: "on"}} ->
        change(state, entity, "off", %{})

      {[_domain, "toggle"], _report} ->
        change(state, entity, "on", %{})
    end
  end

  # A device of a room with no hub, by its remote or its player, and the television of that room.
  defp appliance(state, by, entity) do
    Enum.find_value(state.rooms, fn {_id, %{appliances: appliances}} ->
      appliance = Enum.find(appliances, &(Map.fetch!(&1, by) == entity))
      appliance && {appliance, Enum.find(appliances, &(not Appliance.player?(&1)))}
    end)
  end

  # The way of a text to a device, and what says there whether a text field is open. A Roku has nothing that says it.
  defp keyboard(state, room?) do
    Enum.find_value(state.rooms, fn {_id, room} ->
      if room?.(room), do: room.keyboards |> Map.values() |> List.first()
    end)
  end

  defp sensor(state, remote) do
    Enum.find_value(state.rooms, fn {_id, %{keyboards: keyboards}} ->
      Enum.find_value(keyboards, fn {_activity, way} -> way.remote == remote && way.sensor end)
    end)
  end

  defp use_field(state, remote, "select"), do: set_field(state, remote, :open)

  defp use_field(state, remote, key) when key in ["menu", "back", "home", "suspend"],
    do: set_field(state, remote, :closed)

  defp use_field(state, _remote, _another_key), do: state

  defp set_field(state, remote, :open), do: say_field(state, remote, "on")

  defp set_field(state, remote, :closed),
    do: say_field(%{state | texts: Map.delete(state.texts, remote)}, remote, "off")

  defp say_field(state, remote, on_or_off) do
    case sensor(state, remote) do
      nil -> state
      sensor -> change(state, sensor, on_or_off, %{})
    end
  end

  # An Apple TV that wakes takes the television with it, over HDMI, and so does each key of a Roku. An
  # Apple TV that goes to sleep turns the television off.
  defp press(%{miss_next_start?: true} = state, %{kind: :apple_tv}, television, "wakeup")
       when television == nil or television.kind == :old_samsung_tv,
       do: %{state | miss_next_start?: false}

  defp press(state, %{kind: :apple_tv, player: player}, television, "wakeup") do
    cond do
      state.reports[player].state != "off" -> follow(state, television)
      deaf?(state, player) or is_map_key(state.starts, player) -> state
      true -> start_later(state, player, state.wake_time)
    end
  end

  defp press(state, %{kind: :apple_tv, player: player}, television, "suspend") do
    state = put_in(state.went_off[player], now())
    state |> change(player, "off", %{}) |> switch_off(television)
  end

  defp press(state, %{kind: :roku}, television, _key), do: follow(state, television)

  defp press(state, %{kind: :samsung_tv, player: player}, _itself, "KEY_VOLUP"),
    do: turn(state, player, 0.01)

  defp press(state, %{kind: :samsung_tv, player: player}, _itself, "KEY_VOLDOWN"),
    do: turn(state, player, -0.01)

  defp press(state, %{kind: :samsung_tv, player: player}, _itself, "KEY_MUTE") do
    muted? = state.reports[player].attributes["is_volume_muted"]
    change(state, player, %{"is_volume_muted" => not muted?})
  end

  defp press(state, _appliance, _television, _another_key), do: state

  defp deaf?(state, player) do
    case state.went_off do
      %{^player => time} -> now() - time < state.deaf_time
      _since_the_start -> false
    end
  end

  defp now, do: System.monotonic_time(:millisecond)

  defp turn(state, player, step) do
    level = state.reports[player].attributes["volume_level"] + step
    change(state, player, %{"volume_level" => level |> max(0.0) |> min(1.0)})
  end

  # The television takes a moment to come on.
  defp follow(state, nil), do: state

  defp follow(%{miss_next_start?: true} = state, _television),
    do: %{state | miss_next_start?: false}

  defp follow(state, %{player: player}) do
    if state.reports[player].state == "on" or is_map_key(state.starts, player),
      do: state,
      else: start_later(state, player, state.start_time)
  end

  defp start_later(state, player, time),
    do: put_in(state.starts[player], :erlang.start_timer(time, self(), player))

  defp switch_off(state, nil), do: state

  defp switch_off(state, television) do
    state = %{state | starts: Map.delete(state.starts, television.player)}
    state |> say(television.player, off(television)) |> say(television.remote, off(television))
  end

  # Home Assistant starts one activity of a hub at a time. A Harmony remote does not wait for it.
  defp start_or_wait(state, remote, {activity, action} = start) do
    case state.reports[remote].attributes do
      %{"activity_starting" => nil} -> start(state, remote, activity, action)
      _starting -> put_in(state.queues[remote], queue(state, remote) ++ [start])
    end
  end

  defp queue(state, remote), do: Map.get(state.queues, remote, [])

  # A hub names the new activity at once, and says for some seconds that it still starts. A start by a Harmony remote has
  # no action, and it ends the one that was on its way.
  defp start(state, remote, activity, action \\ nil) do
    state = done(state, remote)
    timer = :erlang.start_timer(state.start_time, self(), remote)
    on_or_off = on_or_off(activity)

    %{
      state
      | starts: Map.put(state.starts, remote, timer),
        started_by: Map.put(state.started_by, remote, action)
    }
    |> change(remote, on_or_off, %{
      "current_activity" => activity,
      "activity_starting" => activity
    })
    |> turn_with_the_hub(remote, on_or_off)
  end

  defp on_or_off(activity), do: if(activity == Harmony.power_off(), do: "off", else: "on")

  defp turn_with_the_hub(%{miss_next_television?: true} = state, _remote, "on"),
    do: %{state | miss_next_television?: false}

  defp turn_with_the_hub(state, remote, on_or_off), do: turn_television(state, remote, on_or_off)

  # Of the keys that go through a hub, only those that turn its television on or off do something here.
  defp press_by_the_hub(state, tiles, %{entity: remote} = action) do
    case Enum.find(tiles, &(action in Map.get(&1, :power, []))) do
      %{on: {:activity, activity}} ->
        turn_television(state, remote, on_or_off(activity))

      nil ->
        if Enum.any?(tiles, &match?(%{television: %{toggle: ^action}}, &1)),
          do: turn_over(state, remote),
          else: state
    end
  end

  # The one key for on and off turns off a television that is on.
  defp turn_over(state, remote) do
    on_or_off = if state.televisions[remote] == "on", do: "off", else: "on"
    state |> put_in([:televisions, remote], nil) |> turn_television(remote, on_or_off)
  end

  defp turn_television(%{televisions: televisions} = state, remote, on_or_off) do
    if televisions[remote] == :sleeps_deeply,
      do: state,
      else: state |> put_in([:televisions, remote], on_or_off) |> turn_speaker(remote, on_or_off)
  end

  defp turn_speaker(state, remote, on_or_off) do
    %{speaker: speaker} = room(state, remote)

    {time, says, source} =
      case on_or_off do
        "on" -> {state.television_time, "playing", "TV"}
        "off" -> {state.quiet_time, "paused", nil}
      end

    timer = :erlang.start_timer(time, self(), {speaker, says, source})
    put_in(state.sources[speaker], timer)
  end

  defp room(state, remote), do: Enum.find(Map.values(state.rooms), &(&1.remote == remote))

  defp finish_start(state, "media_player." <> _name = player) do
    state = %{state | starts: Map.delete(state.starts, player)}

    case appliance(state, :player, player) do
      {%{kind: :apple_tv}, television} ->
        state |> change(player, "idle", %{}) |> follow(television)

      {television, television} ->
        state |> say(player, on(television)) |> say(television.remote, plain("on"))
    end
  end

  defp finish_start(%{delay_next_last_word?: true} = state, remote) do
    timer = :erlang.start_timer(state.late_time, self(), {:last_word, remote})
    state = done(state, remote)
    %{state | starts: Map.put(state.starts, remote, timer), delay_next_last_word?: false}
  end

  defp finish_start(state, remote), do: state |> done(remote) |> say_last_word(remote)

  # Home Assistant is done with the push behind this start, if there was one.
  defp done(state, remote) do
    {action, started_by} = Map.pop(state.started_by, remote)
    if action, do: tell(state, {:done, action})
    %{state | started_by: started_by}
  end

  defp say_last_word(state, remote) do
    state = change(state, remote, %{"activity_starting" => nil})

    case queue(state, remote) do
      [] ->
        state

      [{activity, action} | later] ->
        state.queues[remote] |> put_in(later) |> start(remote, activity, action)
    end
  end

  defp change(state, entity, attributes),
    do: change(state, entity, state.reports[entity].state, attributes)

  defp change(state, entity, on_or_off, attributes) do
    last = state.reports[entity]
    say(state, entity, %{state: on_or_off, attributes: Map.merge(last.attributes, attributes)})
  end

  defp say(state, entity, report) do
    tell(state, {:state, entity, report})
    put_in(state.reports[entity], report)
  end

  defp tell(%{answering?: true, owner: owner}, event), do: send(owner, {:home_assistant, event})
  defp tell(_state, _event), do: :not_answering
end
