defmodule Orac.HomeAssistant.StandIn do
  @moduledoc """
  Stands in for Home Assistant, the Harmony Hubs, the speakers and the devices of a room with no hub,
  so that a screen can be built with no kit. It reports what they would report, and it logs each action that the app sends.
  This is the made-up house: Orac runs with it while nothing is set, and in most of its tests.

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

      # Somebody sets up the devices of a room. The option `:missing` has the ids of the rooms that wait for it.
      StandIn.set_up("home/loft")

      # A Roku, or an Apple TV with a remote of its own, hangs and takes no key. Later it takes keys again.
      StandIn.stop_taking_keys("remote.bedroom_roku")
      StandIn.take_keys("remote.bedroom_roku")

      # An app on the Apple TV of a room opens a text field, or leaves it. Then what somebody typed there. In a room with
      # a Roku, `:closed` leaves the field with the Roku's own remote, and the app does not see that.
      StandIn.text_field("home/loft", :open)
      StandIn.text_field("home/loft", :closed)
      StandIn.text("home/loft")

      # A person uses a wall switch, or another app. The light or the plug goes on, or it goes off.
      StandIn.wall_switch("light.living_room_ceiling")

      # A light or a plug has no power, eg because a person pulled it out. Later it has power again.
      StandIn.cut_power("light.living_room_ceiling")
      StandIn.give_power("light.living_room_ceiling")

      # An alarm rings on the voice device in the bedroom, and somebody there stops it.
      StandIn.stop_ring()

  An activity takes 3 seconds to start. The option `:start_time` changes that, in milliseconds. A
  hub starts one activity at a time, and the next push waits for the end of that start. A push on the
  activity that the hub names already does nothing. Home Assistant is done with a push when the start ends, and the hub
  says at that moment that the activity runs. When its last word is late, the option `:late_time` changes the 33 seconds.

  Only the speaker of a television behind a hub shows that this one came on. It turns to the television after a
  third of the start, and it stays there for 10 minutes after the television went off, as a real Sonos speaker does. The
  options `:television_time` and `:quiet_time` change those.

  A Roku, or an Apple TV with a remote of its own, takes 0.1 seconds for a key, as a real Roku does.
  While it hangs, each key ends with an error after 5 seconds. The options `:key_time` and `:hang_time` change
  those. An Apple TV behind a hub is not connected until a push asks for that, as after a start of Home
  Assistant. It is awake while the hub runs an activity with it. Nothing here shows what its keys do.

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

  A player with no remote takes the keys for what plays, as a Sonos speaker does. With the sound of a television, it takes
  them too, and nothing comes of them.

  A light and a plug take 0.3 seconds, and the option `:light_time` changes that. The option `:lights` says what a light can
  do, by its entity and in the words of Home Assistant, eg `%{"light.porch" => ["onoff"]}`. A light that is not there can do
  everything. One that comes on shines as it did the last time. One that hangs, by `stop_taking_keys/1`, ends each action
  with an error.

  Each room is an area, and each thing is in the area of the room that it was in at first. So a file that somebody moves to
  another room makes a difference, as with the real one. Orac can put a thing into another area here, and it can make one.

  The house is in Great Britain, and its clock is the one of this computer. It has a forecast of the weather
  (`Orac.HomeAssistant.MadeUpWeather`) and a shopping list with some things on it.

  When the house has a bedroom, a voice device stands there (`Orac.HomeAssistant.MadeUpVoice`). It takes a new timer, and rings at
  its end. It takes no other wish about a timer, and no other device takes any.

  Nobody there finds the words in a sound, and a camera there has no picture.
  """

  @behaviour Orac.HomeAssistant

  use GenServer

  require Logger

  alias Orac.{Files.Word, Harmony}
  alias Orac.HomeAssistant.{Inventory, MadeUpVoice, MadeUpWeather}
  alias Orac.House.{Appliance, Key, OnOff, Plan, TypedText}

  @services ~w(turn_on turn_off send_command volume_set volume_mute select_source webostv.button media_play media_pause
               media_play_pause media_stop media_previous_track media_next_track)

  # The made-up house: what its lights can do, as far as it is not everything, and what is on when the app starts.
  @lights %{
    "light.living_room_ceiling" => ["color_temp"],
    "light.kitchen_worktop" => ["brightness"],
    "light.stairs" => ["onoff"],
    "light.porch" => ["onoff"],
    "light.garden" => ["onoff"]
  }
  @on_at_the_start ["switch.living_room_christmas_tree", "switch.kitchen_freezer"]
  @voice MadeUpVoice.device()
  @list "todo.shopping_list"
  @shopping ["Bread", "6 eggs"]

  # What a light says only while it is on.
  @dark %{
    "brightness" => nil,
    "color_mode" => nil,
    "color_temp_kelvin" => nil,
    "hs_color" => nil
  }

  @impl Orac.HomeAssistant
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @impl Orac.HomeAssistant
  def send_action(server, action), do: GenServer.cast(server, {:action, action})

  @impl Orac.HomeAssistant
  def follow(server, plans), do: GenServer.cast(server, {:follow, plans})

  @impl Orac.HomeAssistant
  def ask(server, type, fields), do: Orac.call(server, {:ask, type, fields})

  @impl Orac.HomeAssistant
  def intent(_options, "HassTimerStatus", _fields, _device), do: {:ok, %{"timers" => []}}

  def intent(options, "HassStartTimer", %{seconds: seconds}, @voice),
    do: options |> Keyword.get(:name, __MODULE__) |> Orac.call({:timer, seconds})

  def intent(_options, _another_one, _fields, _device), do: {:error, "failed_to_handle"}

  @impl Orac.HomeAssistant
  def words(_options, _speech_to_text, _language, _sound),
    do: {:error, {:unexpected, "status 404"}}

  @impl Orac.HomeAssistant
  def states(server, plans), do: Orac.call(server, {:states, plans})

  @impl Orac.HomeAssistant
  def address(_server), do: :made_up

  @doc "Starts an activity as a Harmony remote does, with no push in the app."
  @spec harmony_remote(String.t(), String.t(), GenServer.server()) :: :ok
  def harmony_remote(remote, activity, server \\ __MODULE__),
    do: Orac.call(server, {:harmony_remote, remote, activity})

  @doc "Goes away, as Home Assistant does when it restarts."
  @spec stop_answering(GenServer.server()) :: :ok
  def stop_answering(server \\ __MODULE__), do: Orac.call(server, :stop_answering)

  @doc "Comes back, and reports every state again."
  @spec answer(GenServer.server()) :: :ok
  def answer(server \\ __MODULE__), do: Orac.call(server, :answer)

  @doc "Lets the next start of an activity come to nothing."
  @spec miss_next_start(GenServer.server()) :: :ok
  def miss_next_start(server \\ __MODULE__), do: Orac.call(server, :miss_next_start)

  @doc "Lets a hub say late that its next activity runs."
  @spec delay_next_last_word(GenServer.server()) :: :ok
  def delay_next_last_word(server \\ __MODULE__),
    do: Orac.call(server, :delay_next_last_word)

  @doc "Lets the television of the next activity of a hub stay off."
  @spec miss_next_television(GenServer.server()) :: :ok
  def miss_next_television(server \\ __MODULE__),
    do: Orac.call(server, :miss_next_television)

  @doc "Lets the television of this hub sleep deeply, until its one key for on and off."
  @spec sleep_deeply(String.t(), GenServer.server()) :: :ok
  def sleep_deeply(remote, server \\ __MODULE__),
    do: Orac.call(server, {:sleep_deeply, remote})

  @doc "Sets up the devices of a room, as a person does in Home Assistant."
  @spec set_up(String.t(), GenServer.server()) :: :ok
  def set_up(room, server \\ __MODULE__), do: Orac.call(server, {:set_up, room})

  @doc "Lets a device with a remote of its own hang. It takes no key then."
  @spec stop_taking_keys(String.t(), GenServer.server()) :: :ok
  def stop_taking_keys(remote, server \\ __MODULE__),
    do: Orac.call(server, {:stop_taking_keys, remote})

  @doc "Lets that device take keys again."
  @spec take_keys(String.t(), GenServer.server()) :: :ok
  def take_keys(remote, server \\ __MODULE__), do: Orac.call(server, {:take_keys, remote})

  @doc "Opens or closes the text field on the Apple TV of this room."
  @spec text_field(String.t(), :open | :closed, GenServer.server()) :: :ok
  def text_field(room, field, server \\ __MODULE__),
    do: Orac.call(server, {:text_field, room, field})

  @doc "What is in the text field on the Apple TV or the Roku of this room."
  @spec text(String.t(), GenServer.server()) :: String.t()
  def text(room, server \\ __MODULE__), do: Orac.call(server, {:text, room})

  @doc "Turns a light or a plug on or off, with no push in the app."
  @spec wall_switch(String.t(), GenServer.server()) :: :ok
  def wall_switch(entity, server \\ __MODULE__),
    do: Orac.call(server, {:wall_switch, entity})

  @doc "Takes the power away from a light or a plug."
  @spec cut_power(String.t(), GenServer.server()) :: :ok
  def cut_power(entity, server \\ __MODULE__), do: Orac.call(server, {:cut_power, entity})

  @doc "Gives that light or that plug its power back. It is then as it was."
  @spec give_power(String.t(), GenServer.server()) :: :ok
  def give_power(entity, server \\ __MODULE__), do: Orac.call(server, {:give_power, entity})

  @doc "Stops the ring of the voice device, as a person does there."
  @spec stop_ring(GenServer.server()) :: :ok
  def stop_ring(server \\ __MODULE__), do: Orac.call(server, :stop_ring)

  @impl GenServer
  def init(opts) do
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
      light_time: Keyword.get(opts, :light_time, 300),
      lights: Keyword.get(opts, :lights, @lights),
      last_lit: %{},
      no_power: %{},
      plans: [],
      things: [],
      inventory: %Inventory{},
      reports: %{},
      missing: Keyword.get(opts, :missing, []),
      starts: %{},
      started_by: %{},
      sources: %{},
      televisions: %{},
      queues: %{},
      hanging: MapSet.new(),
      texts: %{},
      went_off: %{},
      shopping: Enum.map(@shopping, &to_buy/1),
      voice: MadeUpVoice.new(DateTime.utc_now()),
      answering?: true,
      miss_next_start?: false,
      miss_next_television?: false,
      delay_next_last_word?: false
    }

    {:ok, take(state, Keyword.fetch!(opts, :plans).()), {:continue, :report_all}}
  end

  # A thing on the shopping list that nobody has bought yet.
  defp to_buy(name),
    do: %{
      "uid" => "#{System.unique_integer([:positive])}",
      "summary" => name,
      "status" => "needs_action"
    }

  # What was there before stays as it is.
  defp take(state, plans) do
    things = for plan <- plans, thing <- plan.things, uniq: true, do: thing
    now = DateTime.utc_now()

    reports =
      for {entity, report} <- reports(plans, things, state.lights),
          into: %{},
          do: {entity, Map.put(report, :since, now)}

    %{
      state
      | plans: plans,
        things: things,
        inventory: inventory(state.inventory, plans),
        reports: Map.merge(reports, state.reports)
    }
  end

  defp inventory(%{areas: areas, things: things}, plans) do
    more =
      for %{place: place, house?: house?} <- plans do
        area = if not house?, do: area(place.area || place.name)
        {area, for(one <- place.devices, id <- one.entities, do: listed(id, one.name, area[:id]))}
      end

    {more_areas, more_things} = Enum.unzip(more)
    areas = Enum.uniq_by(areas ++ Enum.reject(more_areas, &is_nil/1), & &1.id)
    voice = areas |> Enum.map(& &1.id) |> MadeUpVoice.entities() |> Enum.map(&part_of_the_voice/1)

    %Inventory{
      areas: areas,
      things: Enum.uniq_by(things ++ Enum.concat(more_things) ++ voice, & &1.id)
    }
  end

  # A person sees no card and no file for any of these.
  defp part_of_the_voice({entity, own_name, area}) do
    part = %{own_name: own_name, device: @voice, integration: "esphome", part?: true}
    entity |> listed("Bedroom Voice " <> own_name, area) |> Map.merge(part)
  end

  defp area(name), do: %{id: Word.slug(name), name: name}

  defp listed(entity, name, area) do
    %{
      id: entity,
      entity: entity,
      name: name,
      device_name: nil,
      own_name: nil,
      class: nil,
      inputs: nil,
      area: area,
      own_area?: false,
      device: nil,
      main?: false,
      maker: nil,
      model: nil,
      integration: nil,
      used?: true,
      service?: false,
      part?: false,
      lesser?: false
    }
  end

  @impl GenServer
  def handle_continue(:report_all, state) do
    report(state, Map.keys(state.reports))
    tell(state, :up)
    tell(state, {:region, %{country: "GB", time_zone: nil, language: "en"}})
    tell(state, {:inventory, state.inventory})
    {:noreply, state}
  end

  defp report(state, entities) do
    missing =
      for plan <- state.plans, plan.id in state.missing, entity <- plan.entities, do: entity

    for entity <- entities do
      if entity in missing,
        do: tell(state, {:missing, entity}),
        else: tell(state, {:state, entity, state.reports[entity]})
    end
  end

  @impl GenServer
  def handle_call({:harmony_remote, remote, activity}, _from, state),
    do: {:reply, :ok, start(state, remote, activity)}

  def handle_call({:ask, _type, _fields}, _from, %{answering?: false} = state),
    do: {:reply, {:error, :down}, state}

  def handle_call({:ask, "config/area_registry/create", %{name: name}}, _from, state) do
    %{id: id} = area = area(name)
    state = update_in(state.inventory.areas, &Enum.uniq(&1 ++ [area]))
    tell(state, {:inventory, state.inventory})
    {:reply, {:ok, %{"area_id" => id}}, state}
  end

  def handle_call({:ask, "config/entity_registry/update", fields}, _from, state) do
    %{entity_id: entity, area_id: area} = fields
    {[thing], others} = Enum.split_with(state.inventory.things, &(&1.entity == entity))
    state = put_in(state.inventory.things, [%{thing | area: area, own_area?: true} | others])
    tell(state, {:inventory, state.inventory})
    {:reply, {:ok, %{}}, state}
  end

  # The questions about the weather, the voice device and the shopping list. The real one gives all its entities here.
  def handle_call({:ask, "get_states", _nothing}, _from, state) do
    states = MadeUpWeather.states(DateTime.utc_now()) ++ MadeUpVoice.states(state.voice)
    {:reply, {:ok, states}, state}
  end

  def handle_call({:ask, "config/entity_registry/list", _nothing}, _from, state) do
    list = %{"entity_id" => @list, "platform" => "shopping_list", "disabled_by" => nil}
    {:reply, {:ok, [list]}, state}
  end

  def handle_call({:ask, "camera/webrtc/get_client_config", _camera}, _from, state),
    do: {:reply, {:ok, %{"configuration" => %{}}}, state}

  def handle_call({:ask, "todo/item/list", %{entity_id: @list}}, _from, state),
    do: {:reply, {:ok, %{"items" => state.shopping}}, state}

  def handle_call({:ask, "call_service", %{service: "add_item"} = fields}, _from, state) do
    %{service_data: %{item: %TypedText{text: name}}, target: %{entity_id: @list}} = fields
    {:reply, {:ok, %{}}, update_in(state.shopping, &(&1 ++ [to_buy(name)]))}
  end

  def handle_call({:ask, "call_service", %{service: "remove_item"} = fields}, _from, state) do
    %{service_data: %{item: ids}, target: %{entity_id: @list}} = fields
    {bought, shopping} = Enum.split_with(state.shopping, &(&1["uid"] in ids))
    true = length(bought) == length(ids)
    {:reply, {:ok, %{}}, %{state | shopping: shopping}}
  end

  def handle_call({:ask, "call_service", %{service: "get_forecasts"} = fields}, _from, state) do
    %{service_data: %{type: type}} = fields
    {:reply, {:ok, MadeUpWeather.forecast(type, DateTime.utc_now())}, state}
  end

  def handle_call({:timer, _seconds}, _from, %{answering?: false} = state),
    do: {:reply, {:error, :down}, state}

  def handle_call({:timer, seconds}, _from, state) do
    Process.send_after(self(), :the_timer_ends, seconds * 1_000)
    {:reply, {:ok, %{}}, state}
  end

  def handle_call(:stop_ring, _from, state), do: {:reply, :ok, voice_rings(state, false)}

  def handle_call({:states, _plans}, _from, %{answering?: false} = state),
    do: {:reply, {:error, :down}, state}

  # A new thing says what it would say in the house.
  def handle_call({:states, plans}, _from, state) do
    there = for plan <- plans, plan.id not in state.missing, entity <- plan.entities, do: entity
    {:reply, {:ok, Map.take(take(state, plans).reports, there)}, state}
  end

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
    state = %{state | missing: List.delete(state.missing, room)}
    report(state, plan(state, room).entities)
    {:reply, :ok, state}
  end

  def handle_call({:stop_taking_keys, remote}, _from, state),
    do: {:reply, :ok, update_in(state.hanging, &MapSet.put(&1, remote))}

  def handle_call({:take_keys, remote}, _from, state),
    do: {:reply, :ok, update_in(state.hanging, &MapSet.delete(&1, remote))}

  def handle_call({:text_field, room, field}, _from, state),
    do: {:reply, :ok, set_field(state, keyboard(state, room).remote, field)}

  def handle_call({:text, room}, _from, state),
    do: {:reply, Map.get(state.texts, keyboard(state, room).remote, ""), state}

  def handle_call({:wall_switch, entity}, _from, state) do
    turn = if state.reports[entity].state == "on", do: "turn_off", else: "turn_on"
    [domain | _id] = String.split(entity, ".")
    {:reply, :ok, act(state, %{service: "#{domain}.#{turn}", entity: entity, data: %{}})}
  end

  # An entity that is away says only what it can do.
  def handle_call({:cut_power, entity}, _from, state) do
    state = put_in(state.no_power[entity], state.reports[entity])
    {:reply, :ok, change(state, entity, "unavailable", dark(entity))}
  end

  def handle_call({:give_power, entity}, _from, state) do
    {report, no_power} = Map.pop!(state.no_power, entity)
    {:reply, :ok, say(%{state | no_power: no_power}, entity, report)}
  end

  @impl GenServer
  def handle_cast({:follow, plans}, %{reports: before, inventory: inventory} = state) do
    state = take(state, plans)
    report(state, Map.keys(state.reports) -- Map.keys(before))
    if state.inventory != inventory, do: tell(state, {:inventory, state.inventory})
    {:noreply, state}
  end

  def handle_cast({:action, action}, %{answering?: false} = state) do
    send(state.owner, {:home_assistant, {:refused, action, :no_answer}})
    {:noreply, state}
  end

  def handle_cast({:action, action}, state) do
    Logger.info("Stand-in: #{action.service} #{action.entity} #{inspect(action.data)}")

    case answer(state, action) do
      {:at_its_end, activity} ->
        {:noreply, start_or_wait(state, action.entity, {activity, action})}

      {:lit_after, time} ->
        Process.send_after(self(), {:light, action}, time)
        {:noreply, state}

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

  # Home Assistant does nothing with a light that is away, and it says no word about that.
  def handle_info({:light, action}, state) do
    state = if is_map_key(state.no_power, action.entity), do: state, else: act(state, action)
    tell(state, {:done, action})
    {:noreply, state}
  end

  def handle_info(:the_timer_ends, state) do
    Logger.info("The voice device in the bedroom rings")
    {:noreply, voice_rings(state, true)}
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
      OnOff.of_light?(action.service) -> {:lit_after, state.light_time}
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
    do: Enum.any?(state.plans, &Plan.one_at_a_time?(&1, action))

  defp no_field?(state, %{service: "apple_tv.set_keyboard_text", entity: remote}),
    do: state.reports[sensor(state, remote)].state != "on"

  defp no_field?(_state, _another_action), do: false

  # A Roku takes a text one letter at a time, and each key before it.
  defp keys_in(%{data: %{command: %TypedText{text: "Lit_" <> letters, deletes: deletes}}}),
    do: length(deletes) + String.length(letters)

  defp keys_in(_one_key_or_a_text_for_an_apple_tv), do: 1

  # ---- What each device says at the start

  defp reports(plans, things, lights) do
    others = for plan <- plans, entity <- plan.entities, do: {entity, plain("off")}
    cameras = for plan <- plans, %{entity: entity} <- plan.cameras, do: {entity, plain("idle")}

    lights =
      for plan <- plans, thing <- plan.on_off, entity <- OnOff.entities(thing) do
        on_or_off = if entity in @on_at_the_start, do: "on", else: "off"
        {entity, %{state: on_or_off, attributes: Map.merge(can(entity, lights), dark(entity))}}
      end

    off = %{"current_activity" => Harmony.power_off(), "activity_starting" => nil}
    hubs = for plan <- plans, hub <- plan.hubs, do: {hub, %{state: "off", attributes: off}}
    Map.new(others ++ cameras ++ lights ++ Enum.flat_map(things, &at_the_start/1) ++ hubs)
  end

  defp can("light." <> _id = light, lights) do
    ways = Map.get(lights, light, ["color_temp", "xy"])
    whites = %{"min_color_temp_kelvin" => 2_200, "max_color_temp_kelvin" => 6_500}

    Map.merge(
      %{"supported_color_modes" => ways},
      if("color_temp" in ways, do: whites, else: %{})
    )
  end

  defp can(_plug, _lights), do: %{}

  defp dark("light." <> _id), do: @dark
  defp dark(_plug), do: %{}

  defp at_the_start(thing) do
    says =
      cond do
        Appliance.is?(thing, "speaker") -> %{state: "idle", attributes: speaker()}
        Appliance.is?(thing, "tv") -> off(thing)
        sleeps?(thing) -> plain("off")
        true -> plain("idle")
      end

    says = update_in(says.attributes, &Map.merge(&1, takes(thing)))

    connected = if thing.device.hub && connects?(thing), do: "off", else: "on"
    remote = if Appliance.is?(thing, "tv"), do: off(thing).state, else: connected

    for {"" <> _ = entity, report} <- [{thing.player, says}, {thing.remote, plain(remote)}],
        do: {entity, report}
  end

  # A player with no key for off is awake as long as it has power, eg a Roku.
  defp sleeps?(thing), do: is_map_key(Appliance.uses(thing), :power_off)
  defp connects?(thing), do: Appliance.connect(thing) != []

  # The numbers in `Orac.House.PlayKeys`: Play, Pause, Stop, and Skip in both ways. And the one that says that Home Assistant can
  # turn a television on.
  defp takes(thing) do
    plays = if Appliance.player_keys(thing) == [], do: 0, else: 16_384 + 4_096 + 32 + 16 + 1
    starts = if Appliance.is?(thing, "tv") and not old?(thing), do: 128, else: 0
    if plays + starts == 0, do: %{}, else: %{"supported_features" => plays + starts}
  end

  defp plain(state), do: %{state: state, attributes: %{}}
  defp sound(level), do: %{"volume_level" => level, "is_volume_muted" => false}
  defp speaker, do: Map.put(sound(0.3), "device_class", "speaker")

  defp off(tv),
    do: if(old?(tv), do: plain("unavailable"), else: %{state: "off", attributes: takes(tv)})

  # An old television says that it is not mute, also while it is. One of LG has a list of its inputs.
  defp on(tv) do
    attributes = if old?(tv), do: %{"is_volume_muted" => false}, else: sound(0.2)
    inputs = for %{input?: true, command: name} <- tv.device.type.keys, do: name
    inputs = if Appliance.is?(tv, "lg-tv"), do: %{"source_list" => Enum.sort(inputs)}, else: %{}
    %{state: "on", attributes: attributes |> Map.merge(inputs) |> Map.merge(takes(tv))}
  end

  defp old?(tv), do: Appliance.is?(tv, "old-samsung-tv")

  # ---- What each action does

  # With no activity, this connects Home Assistant to an Apple TV.
  defp act(state, %{service: "remote.turn_on", entity: remote, data: data}) when data == %{} do
    state = change(state, remote, "on", %{})

    case thing(state, :remote, remote) do
      %{device: %{hub: %{entity: hub}}} -> turn_players(state, hub)
      _with_no_hub -> state
    end
  end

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
    case thing(state, :remote, remote) do
      nil -> press_by_the_hub(state, action)
      thing -> press(state, thing, keys(thing, data.command))
    end
  end

  defp act(state, %{service: "webostv.button", entity: player, data: %{button: button}}) do
    thing = thing(state, :player, player)
    press(state, thing, keys(thing, button))
  end

  defp act(state, %{service: "media_player.select_source", entity: player, data: %{source: name}}),
       do: change(state, player, %{"source" => name})

  defp act(state, %{service: "media_player.volume_set", entity: speaker, data: data}),
    do: change(state, speaker, %{"volume_level" => data.volume_level})

  defp act(state, %{service: "media_player.volume_mute", entity: speaker, data: data}),
    do: change(state, speaker, %{"is_volume_muted" => data.is_volume_muted})

  defp act(state, %{service: "media_player.media_" <> key, entity: player}) do
    %{state: says, attributes: attributes} = state.reports[player]

    cond do
      attributes["source"] == "TV" or key in ["next_track", "previous_track"] -> state
      key == "stop" -> change(state, player, "idle", %{})
      key == "pause" or (key == "play_pause" and says == "playing") -> pause(state, player)
      true -> change(state, player, "playing", %{})
    end
  end

  defp act(state, %{service: "media_player.turn_" <> on_or_off, entity: player} = action) do
    case {thing(state, :player, player), on_or_off} do
      {nil, _on_or_off} -> switch(state, action)
      {thing, "on"} -> press(state, thing, [:power_on])
      {thing, "off"} -> press(state, thing, [:power_off])
    end
  end

  defp act(state, %{service: "light.turn_on", entity: light, data: data}) do
    report = state.reports[light]
    ways = report.attributes["supported_color_modes"]

    last =
      if report.state == "on",
        do: report.attributes,
        else: Map.get(state.last_lit, light, at_first(ways))

    change(state, light, "on", shines(ways, last, data))
  end

  defp act(state, %{service: "light.turn_off", entity: light}) do
    lit = Map.take(state.reports[light].attributes, Map.keys(@dark))
    state = if lit["color_mode"], do: put_in(state.last_lit[light], lit), else: state
    change(state, light, "off", @dark)
  end

  defp act(state, action), do: switch(state, action)

  defp switch(state, %{service: service, entity: entity}) do
    on_or_off = if String.ends_with?(service, ".turn_on"), do: "on", else: "off"
    change(state, entity, on_or_off, %{})
  end

  defp pause(state, player) do
    if state.reports[player].state == "playing",
      do: change(state, player, "paused", %{}),
      else: state
  end

  # A light that nobody has used yet comes on at 60 in 100, and warm.
  defp at_first(ways) do
    warm = if "color_temp" in ways, do: 2_700
    %{@dark | "brightness" => 153, "color_mode" => hd(ways), "color_temp_kelvin" => warm}
  end

  # How a light shines after this action: as it did before, with what the action changes.
  defp shines(["onoff"], _last, _data), do: %{"color_mode" => "onoff"}

  defp shines(_ways, last, data) do
    level =
      if percent = data[:brightness_pct],
        do: round(255 * percent / 100),
        else: last["brightness"]

    colour =
      case data do
        %{hs_color: colour} ->
          %{"color_mode" => "xy", "hs_color" => colour}

        %{color_temp_kelvin: white} ->
          %{"color_mode" => "color_temp", "color_temp_kelvin" => white}

        _the_same_colour ->
          Map.take(last, Map.keys(@dark))
      end

    @dark |> Map.merge(colour) |> Map.put("brightness", level)
  end

  defp plan(state, room), do: Enum.find(state.plans, &(&1.id == room))
  defp thing(state, by, entity), do: Enum.find(state.things, &(Map.fetch!(&1, by) == entity))

  # The television of the room that this device is in, if Home Assistant has it.
  defp television(state, %{device: %{folder: folder}}) do
    Enum.find(
      state.things,
      &(&1.device.folder == folder and Appliance.is?(&1, "tv") and &1.player != nil)
    )
  end

  # One command can stand for two keys, eg `menu` on an Apple TV for Back and for Menu.
  defp keys(%{device: %{type: %{keys: keys}}}, command),
    do: for(%{key: key, command: ^command} <- keys, do: key)

  # The way of a text to a device, and what says there whether a text field is open. A Roku has nothing that says it.
  defp keyboard(state, room), do: Enum.find_value(plan(state, room).activities, & &1.keyboard)
  defp sensor(state, remote), do: thing(state, :remote, remote).sensor

  defp use_field(state, remote, keys) do
    cond do
      :ok in keys -> set_field(state, remote, :open)
      Enum.any?([:back, :home, :power_off], &(&1 in keys)) -> set_field(state, remote, :closed)
      true -> state
    end
  end

  defp set_field(state, remote, :open), do: say_field(state, remote, "on")

  defp set_field(state, remote, :closed),
    do: say_field(%{state | texts: Map.delete(state.texts, remote)}, remote, "off")

  defp say_field(state, remote, on_or_off) do
    case sensor(state, remote) do
      nil -> state
      sensor -> change(state, sensor, on_or_off, %{})
    end
  end

  # A hub turns its own devices on and off.
  defp press(state, %{device: %{hub: %{}}, remote: remote}, keys),
    do: use_field(state, remote, keys)

  defp press(state, thing, keys) do
    state = if thing.remote, do: use_field(state, thing.remote, keys), else: state

    if Appliance.is?(thing, "tv"),
      do: press_television(state, thing, keys),
      else: press_player(state, thing, keys)
  end

  defp press_television(state, %{player: player} = tv, keys) do
    on? = state.reports[player].state == "on"

    cond do
      :power_off in keys or (:power in keys and on?) -> switch_off(state, tv)
      Enum.any?([:power, :power_on], &(&1 in keys)) -> switch_on(state, tv)
      Enum.any?(Key.sound(), &(&1 in keys)) and not old?(tv) -> turn(state, player, hd(keys))
      true -> state
    end
  end

  # An Apple TV that wakes takes the television with it, over HDMI, and so does each key of a Roku. An
  # Apple TV that goes to sleep turns the television off.
  defp press_player(state, player, keys) do
    cond do
      Enum.any?(keys, &Appliance.turns_on?(player, &1)) -> wake(state, player)
      :power_off in keys -> put_to_sleep(state, player)
      sleeps?(player) -> state
      true -> switch_on(state, television(state, player))
    end
  end

  defp wake(state, %{player: player} = thing) do
    television = television(state, thing)

    cond do
      state.miss_next_start? and sleeps?(thing) and not counts?(television) ->
        %{state | miss_next_start?: false}

      state.reports[player].state != "off" ->
        switch_on(state, television)

      deaf?(state, player) or is_map_key(state.starts, player) ->
        state

      true ->
        start_later(state, player, state.wake_time)
    end
  end

  # Whether the start of an activity waits for this television. One that only its player turns on does not count.
  defp counts?(nil), do: false
  defp counts?(television), do: Appliance.goes_on_or_off?(television)

  defp put_to_sleep(state, %{player: player} = thing) do
    state = put_in(state.went_off[player], now())
    state |> change(player, "off", %{}) |> switch_off(television(state, thing))
  end

  defp deaf?(state, player) do
    case state.went_off do
      %{^player => time} -> now() - time < state.deaf_time
      _since_the_start -> false
    end
  end

  defp now, do: System.monotonic_time(:millisecond)

  defp turn(state, player, :mute) do
    muted? = state.reports[player].attributes["is_volume_muted"]
    change(state, player, %{"is_volume_muted" => not muted?})
  end

  defp turn(state, player, louder_or_not) do
    step = if louder_or_not == :volume_up, do: 0.01, else: -0.01
    level = state.reports[player].attributes["volume_level"] + step
    change(state, player, %{"volume_level" => level |> max(0.0) |> min(1.0)})
  end

  # The television takes a moment to come on.
  defp switch_on(state, nil), do: state

  defp switch_on(%{miss_next_start?: true} = state, _television),
    do: %{state | miss_next_start?: false}

  defp switch_on(state, %{player: player}) do
    if state.reports[player].state == "on" or is_map_key(state.starts, player),
      do: state,
      else: start_later(state, player, state.start_time)
  end

  defp start_later(state, player, time),
    do: put_in(state.starts[player], :erlang.start_timer(time, self(), player))

  defp switch_off(state, nil), do: state

  defp switch_off(state, television),
    do:
      say_both(%{state | starts: Map.delete(state.starts, television.player)}, television, &off/1)

  # What a television says of itself, by its player and by its remote.
  defp say_both(state, %{player: player, remote: remote} = television, on_or_off) do
    says = on_or_off.(television)
    state = say(state, player, says)
    if remote, do: say(state, remote, plain(says.state)), else: state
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
    |> turn_players(remote)
  end

  defp on_or_off(activity), do: if(activity == Harmony.power_off(), do: "off", else: "on")

  defp turn_with_the_hub(%{miss_next_television?: true} = state, _remote, "on"),
    do: %{state | miss_next_television?: false}

  defp turn_with_the_hub(state, remote, on_or_off), do: turn_television(state, remote, on_or_off)

  # A player behind the hub is awake while the hub runs an activity with it. It says so only while Home Assistant is
  # connected to it.
  defp turn_players(state, hub) do
    activity = state.reports[hub].attributes["current_activity"]

    awake =
      for plan <- state.plans,
          %{hub: %{entity: ^hub, name: ^activity}, remote: id} <- plan.place.activities,
          do: id

    for %{device: %{id: id}, player: "" <> player} = thing <- behind(state, hub),
        not Appliance.is?(thing, "tv") and connected?(state, thing),
        reduce: state do
      state -> change(state, player, if(id in awake, do: "idle", else: "off"), %{})
    end
  end

  defp connected?(_state, %{remote: nil}), do: true
  defp connected?(state, %{remote: remote}), do: state.reports[remote].state == "on"

  defp behind(state, hub),
    do: for(%{device: %{hub: %{entity: ^hub}}} = thing <- state.things, do: thing)

  # Of the keys that go through a hub, only those that turn its television on or off do something here.
  defp press_by_the_hub(state, %{entity: remote} = action) do
    tiles = for plan <- state.plans, tile <- plan.tiles, tile.entity == remote, do: tile

    case Enum.find(tiles, &(action in &1.power)) do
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

  defp turn_television(%{televisions: televisions} = state, hub, on_or_off) do
    if televisions[hub] == :sleeps_deeply do
      state
    else
      state = put_in(state.televisions[hub], on_or_off)

      for thing <- behind(state, hub), Appliance.is?(thing, "tv"), reduce: state do
        state -> state |> say_by_the_hub(thing, on_or_off) |> turn_speaker(thing, on_or_off)
      end
    end
  end

  defp say_by_the_hub(state, %{player: nil}, _on_or_off), do: state
  defp say_by_the_hub(state, television, "on"), do: say_both(state, television, &on/1)
  defp say_by_the_hub(state, television, "off"), do: say_both(state, television, &off/1)

  # The speaker that plays the sound of this television.
  defp turn_speaker(state, %{device: %{seen_by: seen_by, sound: sound}}, on_or_off) do
    {time, says, source} =
      case on_or_off do
        "on" -> {state.television_time, "playing", "TV"}
        "off" -> {state.quiet_time, "paused", nil}
      end

    case Enum.find(state.things, &(&1.device.id in [seen_by, sound])) do
      %{player: "" <> speaker} ->
        timer = :erlang.start_timer(time, self(), {speaker, says, source})
        put_in(state.sources[speaker], timer)

      _no_speaker ->
        state
    end
  end

  # A device that a start turned on, or a hub that finished its start.
  defp finish_start(state, entity) do
    case thing(state, :player, entity) do
      nil -> finish_start_of_hub(state, entity)
      thing -> came_on(%{state | starts: Map.delete(state.starts, entity)}, thing)
    end
  end

  defp came_on(state, %{player: player} = thing) do
    if Appliance.is?(thing, "tv"),
      do: say_both(state, thing, &on/1),
      else: state |> change(player, "idle", %{}) |> switch_on(television(state, thing))
  end

  defp finish_start_of_hub(%{delay_next_last_word?: true} = state, remote) do
    timer = :erlang.start_timer(state.late_time, self(), {:last_word, remote})
    state = done(state, remote)
    %{state | starts: Map.put(state.starts, remote, timer), delay_next_last_word?: false}
  end

  defp finish_start_of_hub(state, remote), do: state |> done(remote) |> say_last_word(remote)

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

  # As in Home Assistant, another level or another title does not change since when it is so.
  defp say(state, entity, %{state: now} = report) do
    since =
      case state.reports[entity] do
        %{state: ^now, since: since} -> since
        _another_state -> DateTime.utc_now()
      end

    report = Map.put(report, :since, since)
    tell(state, {:state, entity, report})
    put_in(state.reports[entity], report)
  end

  defp voice_rings(state, rings?),
    do: update_in(state.voice, &MadeUpVoice.ring(&1, rings?, DateTime.utc_now()))

  defp tell(%{answering?: true, owner: owner}, event), do: send(owner, {:home_assistant, event})
  defp tell(_state, _event), do: :not_answering
end
