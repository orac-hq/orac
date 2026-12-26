defmodule Orac.Alarms.Server do
  @moduledoc """
  The process that keeps the alarms and lets them ring (`Orac.Alarms`).

  The alarms are in a file. So they are still there after a new start of Orac or of Home Assistant. A person hears that an alarm is set
  only when it is in that file.

  At the time of an alarm, Home Assistant starts a timer of one second on the voice device. At its end, the device rings as after each
  other timer. `Orac.Alarms.Ring` says what to do when it is away, or when it loses its power. One that never rang stays here until a
  person has heard of it.

  When the sound of the device is off, Orac turns it on just before that. It stays on, because the person can want some more minutes.

  The clock of a computer can be ahead for a while, eg after a new start. When it is right again, an alarm that was over only by that
  clock is still to ring.

  Everything that this needs of Home Assistant goes out from here. A chat can give up at any moment, and an alarm never does. The process
  that knows the voice devices also reads the files of the house, and the disk with these can hang. So while that process does not
  answer, an alarm rings on the devices that were there before.

  The log says that an alarm is set, and never for when, or in which room.
  """

  use GenServer, shutdown: 30_000

  require Logger

  alias Orac.Alarms.{Alarm, Kept, Ring}
  alias Orac.{Clock, Files, HomeAssistant, PrivateFile}

  # In milliseconds. The clock of a computer can jump, so no wait is longer than the first one.
  @longest_wait 60_000
  @look_for_the_device 10_000
  @look_at_the_ring 15_000
  @patience 10_000

  # An alarm does not wait longer than that for its sound.
  @for_the_sound 1_000

  # In seconds. Such a long timer ends long after Orac has stopped it.
  @trial 82_800

  @enforce_keys [
    :file,
    :alarms,
    :rings,
    :devices,
    :ask,
    :intent,
    :patience,
    :now,
    :moment,
    :at,
    :clock
  ]
  defstruct [:tick, known: []] ++ @enforce_keys

  @typedoc """
  What is there now, with the clock for it.

  - `now`: the time. `moment` says when the clock of the house shows a time, and `at` what it shows at a moment.
  """
  @type book :: %{
          alarms: [Alarm.t()],
          rings: %{(device :: String.t()) => Ring.t()},
          now: DateTime.t(),
          moment: Alarm.moment(),
          at: (DateTime.t() -> NaiveDateTime.t())
        }

  @doc """
  Starts the process.

  - `:file`: where the alarms are.
  - `:name`: the name of this process, for a test that has one of its own.
  - `:devices`, `:ask`, `:intent`, `:patience`, `:now`, `:moment`, `:at` and `:clock`: for a test. The first one gives the voice
    devices, as `Orac.Files.Server.voice_devices/0` does. `:patience` is how long an answer can take, in milliseconds. The last one
    sends this process a message after a time.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @doc "The alarms that are set, and what rings now or has just rung."
  @spec book(GenServer.server()) :: book()
  def book(server), do: Orac.call(server, :book)

  @doc """
  Whether this voice device can ring. Home Assistant says that only when it starts a timer there. So it starts one that is long, and
  ends it at once.
  """
  @spec try_out(GenServer.server(), device :: String.t()) :: :ok | {:error, :cannot | :no_answer}
  def try_out(server, device), do: Orac.call(server, {:try_out, device})

  @doc """
  Takes some alarms away and sets others, or does nothing of it. One that is gone can also be a ring that still waits for its device
  (`Orac.Alarms.Ring.as_alarm/1`). A new one gets an id here.
  """
  @spec change(GenServer.server(), gone :: [Alarm.t()], new :: [Alarm.t()]) ::
          :ok | {:error, :not_kept}
  def change(server, gone, new), do: Orac.call(server, {:change, gone, new})

  @doc """
  Somebody has stopped the ring of this device. `again` is the alarm that rings there some minutes later, or `nil`. An earlier one of
  that kind is gone then.
  """
  @spec stop_ring(GenServer.server(), device :: String.t(), again :: Alarm.t() | nil) ::
          :ok | {:error, :not_kept}
  def stop_ring(server, device, again), do: Orac.call(server, {:stop_ring, device, again})

  @doc "A person has heard that the alarms with these ids never rang."
  @spec told(GenServer.server(), [id :: String.t()]) :: :ok
  def told(server, ids), do: GenServer.cast(server, {:told, ids})

  @impl true
  def init(opts) do
    # So an alarm is in the file before Orac stops, also on a slow disk. And a question that fails ends only itself.
    Process.flag(:trap_exit, true)
    file = Keyword.fetch!(opts, :file)
    {alarms, rings} = read(file)

    state = %__MODULE__{
      file: file,
      alarms: alarms,
      rings: rings,
      devices: Keyword.get(opts, :devices, &Files.Server.voice_devices/0),
      ask: Keyword.get(opts, :ask, &HomeAssistant.ask/2),
      intent: Keyword.get(opts, :intent, &HomeAssistant.intent/3),
      patience: Keyword.get(opts, :patience, @patience),
      now: Keyword.get(opts, :now, &DateTime.utc_now/0),
      moment: Keyword.get(opts, :moment, &Clock.moment/1),
      at: Keyword.get(opts, :at, &Clock.at/1),
      clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2))
    }

    {:ok, state, {:continue, :look}}
  end

  # What was due while Orac was away can still ring.
  @impl true
  def handle_continue(:look, state), do: {:noreply, state |> look() |> wait()}

  @impl true
  def handle_call(:book, _from, state) do
    book = Map.take(state, [:alarms, :rings, :moment, :at])
    {:reply, Map.put(book, :now, state.now.()), state}
  end

  def handle_call({:try_out, device}, _from, state),
    do: {:reply, start_and_stop(state, device), state}

  def handle_call({:change, gone, new}, _from, state) do
    ids = for %{id: id} <- gone, do: id
    rings = Map.reject(state.rings, fn {_device, ring} -> ring.id in ids end)
    if rings != state.rings, do: Logger.info("Somebody has stopped an alarm")
    keep(state, Enum.reject(state.alarms, &(&1.id in ids)) ++ new, rings)
  end

  def handle_call({:stop_ring, device, again}, _from, state) do
    # The wake word can have done it already.
    if match?(%{over?: false}, state.rings[device]),
      do: Logger.info("Somebody has stopped an alarm")

    left = Enum.reject(state.alarms, &(&1.snooze? and &1.device == device))
    rings = Map.replace_lazy(state.rings, device, &%{&1 | over?: true})
    keep(state, left ++ List.wrap(again), rings)
  end

  # When it cannot be written down, a new start says it once more.
  @impl true
  def handle_cast({:told, ids}, state) do
    left = Map.reject(state.rings, fn {_device, ring} -> ring.id in ids end)
    write(%{state | rings: left})
    {:noreply, %{state | rings: left}}
  end

  @impl true
  def handle_info({:tick, ref}, %{tick: ref} = state), do: {:noreply, state |> look() |> wait()}
  def handle_info(_an_older_tick_or_the_end_of_a_question, state), do: {:noreply, state}

  # What is not in the file does not count, because a new start would lose it.
  defp keep(state, alarms, rings) do
    alarms = for alarm <- alarms, do: %{alarm | id: alarm.id || new_id()}
    kept = %{state | alarms: alarms, rings: rings}

    case write(kept) do
      :ok ->
        if alarms != state.alarms,
          do: Logger.info("Alarms: #{length(state.alarms)} before, and #{length(alarms)} now")

        {:reply, :ok, wait(kept)}

      :error ->
        {:reply, {:error, :not_kept}, state}
    end
  end

  defp new_id, do: Base.url_encode64(:crypto.strong_rand_bytes(6))

  # ---- The time of an alarm

  defp look(before) do
    state = know_devices(before)
    looked = state |> take_what_is_due() |> let_ring()
    if looked != state, do: write(looked)
    looked
  end

  defp know_devices(state) do
    case ask(state, state.devices) do
      {:ok, devices} -> %{state | known: devices}
      {:error, _nobody_says} -> state
    end
  end

  defp take_what_is_due(state) do
    now = state.now.()

    # One that is over stays for a while, because a person can want some more minutes.
    rings =
      Map.filter(state.rings, fn {_device, ring} ->
        not ring.over? or ring.missed != nil or Ring.just_now?(ring, now)
      end)

    {early, rings} = Map.split_with(rings, fn {_device, ring} -> early?(ring, now) end)

    {alarms, rings} =
      Enum.flat_map_reduce(state.alarms, rings, fn alarm, rings ->
        case Alarm.until(alarm, now, state.moment) do
          {nil, nil} -> {[], over_before(rings, alarm, now, state.moment)}
          {left, nil} -> {[left], rings}
          {left, due} -> {List.wrap(left), due(rings, alarm, due, now)}
        end
      end)

    again =
      for {_device, ring} <- early,
          not Enum.any?(alarms, &rings_then?(&1, ring, state.moment)),
          do: Ring.as_alarm(ring)

    %{state | alarms: again ++ alarms, rings: rings}
  end

  # Its time is still to come. So the clock was ahead when it had to ring.
  defp early?(%{rang: rang, due: due}, now), do: rang == nil and DateTime.after?(due, now)

  # One that repeats is still there, and it rings then by itself.
  defp rings_then?(%{device: device} = alarm, %{device: device, due: due}, moment),
    do: Alarm.rings_at?(alarm, due, moment)

  defp rings_then?(_alarm, _ring_of_another_device, _moment), do: false

  defp over_before(rings, alarm, now, moment) do
    Logger.warning(
      "The clock of the house has changed, and the time of an alarm is over now. So it does not ring"
    )

    due = Alarm.next(%{alarm | since: DateTime.from_unix!(0)}, moment)
    put_ring(rings, alarm |> new_ring(due) |> Ring.missed(:clock), now)
  end

  defp due(rings, alarm, due, now) do
    ring = new_ring(alarm, due)

    if Ring.can_still?(due, now) do
      put_ring(rings, ring, now)
    else
      Logger.warning(
        "Orac was away for more than an hour after the time of an alarm, so it does not ring"
      )

      put_ring(rings, Ring.missed(ring, :off), now)
    end
  end

  defp new_ring(%{device: device, room: room}, due),
    do: %Ring{id: new_id(), device: device, room: room, due: due}

  # Two alarms of one device can come at the same time, and it rings once. One that can still ring goes before one that has rung or that
  # never will. Of two such, the later one counts, because it can still ring for longer.
  defp put_ring(rings, %{device: device} = ring, now),
    do: Map.update(rings, device, ring, &Enum.max_by([ring, &1], fn one -> order(one, now) end))

  defp order(%{due: due} = ring, now),
    do: {Ring.late?(ring) and Ring.can_still?(due, now), DateTime.to_unix(due, :microsecond)}

  defp let_ring(state) do
    {over, open} = state.rings |> Map.values() |> Enum.split_with(& &1.over?)

    if open == [] do
      state
    else
      {devices, states} = there(state)
      rings = over ++ for ring <- open, do: look_at(ring, devices, states, state)
      %{state | rings: Map.new(rings, &{&1.device, &1})}
    end
  end

  # While Home Assistant does not answer, no device is there.
  defp there(state) do
    case ask(state, fn -> state.ask.("get_states", %{}) end) do
      {:ok, states} -> {state.known, Ring.states(states)}
      {:error, _no_answer} -> {[], %{}}
    end
  end

  defp look_at(ring, devices, states, state) do
    there = Ring.devices(ring, devices, states)
    device = List.first(there)
    now = state.now.()

    case Ring.what_now(ring, device, states, now) do
      :ring ->
        ring(ring, there, states, state)

      # The device can have been away for a moment. From now on, it is a person who stops it.
      :rings ->
        ring = rung(ring, now)
        Ring.asked(ring, device, states, ring.rang)

      :wait ->
        if ring.rang, do: ring, else: not_yet(ring, "Home Assistant does not reach its device")

      :stopped ->
        ring = rung(ring, now)
        Logger.info("Somebody has stopped an alarm")
        %{ring | over?: true}

      :over ->
        %{ring | over?: true}

      :too_late ->
        Logger.warning("An alarm did not ring for an hour, and now it is too late")
        Ring.missed(ring, Ring.why_not(ring, device, states, now))
    end
  end

  # Home Assistant can refuse it for one device, eg because that one takes no timer any more. Then another one in the room can ring. The
  # alarm still belongs to its own one, because that can be back at the next look.
  defp ring(ring, [%{device: id} = device | others], states, state) do
    sound? = turn_sound_on(device, states, state)
    start = fn -> state.intent.("HassStartTimer", %{name: "Alarm", seconds: 1}, id) end

    case ask(state, start) do
      {:ok, _it_runs} ->
        Logger.info("An alarm rings")
        if not sound?, do: Logger.warning("The sound of its device is off")
        Ring.asked(ring, device, states, state.now.())

      # It can ring all the same.
      {:error, :no_answer = trouble} ->
        ring |> Ring.asked(device, states, nil) |> not_started(trouble)

      {:error, trouble} ->
        if others == [], do: not_started(ring, trouble), else: ring(ring, others, states, state)
    end
  end

  # Whether it is on then. The ring comes a second after its timer has started, so its sound is there in time.
  defp turn_sound_on(device, states, state) do
    case Ring.sound_on(device, states) do
      [] ->
        true

      services ->
        all = fn -> services |> Enum.map(&use_service(&1, state)) |> Enum.all?() end
        on? = ask(%{state | patience: min(state.patience, @for_the_sound)}, all) == true
        if on?, do: Logger.info("Orac has turned on the sound of a voice device for an alarm")
        on?
    end
  end

  defp use_service({service, speaker, data}, state) do
    fields = %{
      domain: "media_player",
      service: service,
      service_data: data,
      target: %{entity_id: speaker}
    }

    match?({:ok, _done}, state.ask.("call_service", fields))
  end

  defp not_started(ring, trouble),
    do: not_yet(ring, "Home Assistant did not start its timer: #{inspect(trouble)}")

  # No answer came to the question for its timer, and it rang all the same.
  defp rung(%{rang: nil} = ring, now) do
    Logger.info("An alarm rings")
    %{ring | rang: now}
  end

  defp rung(ring, _now), do: ring

  defp not_yet(%{tried?: true} = ring, _why), do: ring

  defp not_yet(ring, why) do
    Logger.warning("An alarm cannot ring yet, and Orac tries it for an hour. #{why}")
    %{ring | tried?: true}
  end

  defp start_and_stop(state, device) do
    trial = %{name: "Orac", seconds: @trial}

    case ask(state, fn -> state.intent.("HassStartTimer", trial, device) end) do
      {:error, "failed_to_handle"} ->
        {:error, :cannot}

      # It can run also when no answer came.
      answer ->
        stop_trial(state, device, _tries = 2)
        with {:ok, _it_ran} <- answer, do: :ok, else: (_trouble -> {:error, :no_answer})
    end
  end

  defp stop_trial(_state, _device, 0) do
    Logger.warning(
      ~s(Orac tried whether a voice device can ring, and could not stop the timer for that. Say "Stop the timer." there)
    )
  end

  defp stop_trial(state, device, tries) do
    trial = %{name: "Orac", start_seconds: @trial}

    stop = fn -> state.intent.("HassCancelTimer", trial, device) end
    with {:error, _trouble} <- ask(state, stop), do: stop_trial(state, device, tries - 1)
  end

  # Home Assistant can hang, and so can what is between. The next alarm must not wait for that.
  defp ask(%{patience: patience}, question) do
    task = Task.async(question)

    case Task.yield(task, patience) || Task.shutdown(task, :brutal_kill) do
      {:ok, answer} -> answer
      _none -> {:error, :no_answer}
    end
  end

  # ---- Until the next look

  defp wait(state) do
    now = state.now.()

    alarms =
      for alarm <- state.alarms, do: alarm |> Alarm.next(state.moment) |> time_until(now)

    rings = for {_device, ring} <- state.rings, do: time_until_next_look(ring)

    case alarms ++ rings do
      [] ->
        %{state | tick: nil}

      times ->
        ref = make_ref()
        state.clock.({:tick, ref}, Enum.min([@longest_wait | times]))
        %{state | tick: ref}
    end
  end

  # Its time was over before it began, eg because the clock has another time zone now. The next look takes it away.
  defp time_until(nil, _now), do: 0

  # A tick that comes a moment too early finds nothing.
  defp time_until(next, now), do: max(ceil(DateTime.diff(next, now, :microsecond) / 1_000), 0)

  defp time_until_next_look(%{over?: true}), do: @longest_wait
  defp time_until_next_look(%{rang: nil}), do: @look_for_the_device
  defp time_until_next_look(_it_rang), do: @look_at_the_ring

  # ---- The file

  # Nothing that Orac cannot read is lost. The next alarm gets a new file.
  defp read(file) do
    with {:ok, text} <- File.read(file), {:ok, kept, unread} <- Kept.read(text) do
      if unread > 0,
        do: Logger.error("Orac cannot read #{unread} of the alarms. #{file}: #{copy(file)}")

      kept
    else
      # Nobody has set an alarm yet.
      {:error, :enoent} ->
        {[], %{}}

      trouble ->
        Logger.error(
          "Orac cannot read the alarms, so none is set. #{file}: #{why(trouble)}. #{put_aside(file)}"
        )

        {[], %{}}
    end
  end

  defp why({:error, reason}), do: :file.format_error(reason)
  defp why(:error), do: "Orac did not write this text"

  defp put_aside(file) do
    case File.rename(file, file <> ".old") do
      :ok -> "The file is now #{file}.old"
      {:error, reason} -> "It stays where it is: #{:file.format_error(reason)}"
    end
  end

  # The others stay, so the file does too.
  defp copy(file) do
    case File.cp(file, file <> ".old") do
      :ok -> "The whole text is now also in #{file}.old"
      {:error, reason} -> "There is no copy of the text: #{:file.format_error(reason)}"
    end
  end

  defp write(state) do
    PrivateFile.write!(state.file, Kept.text({state.alarms, state.rings}))
  rescue
    error in [File.Error, File.RenameError] ->
      Logger.error("Orac cannot write the alarms down. #{Exception.message(error)}")
      :error
  end
end
