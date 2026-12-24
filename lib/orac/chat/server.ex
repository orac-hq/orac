defmodule Orac.Chat.Server do
  @moduledoc """
  The process behind one `Orac.Chat`.

  It takes turns: the person says something, Claude answers, the app does what Claude asks for, and Claude goes on.
  At each moment it waits for one thing, its `step`:

  - `{:claude, asked}`: an answer of Claude. The request runs in a process of its own, so the chat still hears the
    person, and it can stop the request.
  - `{:question, question}`: a yes or a no of the person. `carry_out/3` is the only way to a push or a press, and
    what turns something off gets there only by a yes.
  - `{:press, press}`: the keys of one call. They go out one after the other.
  - `nil`: the next message of the person.

  A push does not hold up a turn. The chat watches the tile, and changes the line of that push when the tile does.

  The id says whether a chat is one of the voice, and three things differ then:

  - It waits less for an answer of Claude, because nothing tells the person meanwhile that something happens.
  - It watches the process that brought the sentence. When that one ends before the answer is there, the person has taken
    the sentence back, and nothing more goes out.
  - After a question, nobody waits for more. So a question with no answer ends the turn.

  `Orac.Chat.Turn` keeps the conversation as Claude gets it, and `Orac.Chat.Prompt` has the words for Claude.
  """

  use GenServer, restart: :temporary

  require Logger

  alias Orac.{Chat, House}
  alias Orac.Chat.{Call, Prompt, Turn}
  alias Orac.Claude.Model
  alias Orac.House.Room

  # In milliseconds.
  #
  # Some keys come late. The volume of an old Samsung TV can work 17 to 27 seconds after a push, because Home Assistant
  # looks for that television every 10 seconds. So a key gets `key_comes`. A hub that starts an activity is done after 10 seconds.
  #
  # `next_key` is longer than a hub needs for one key, so no key piles up in Home Assistant. A device that hangs ends
  # a key after 2.5 seconds, and `taken` is for the case that no word comes at all, eg because Home Assistant hangs.
  #
  # `answer` is for one answer of Claude. Its link ends by itself before that, unless something else in it hangs.
  @timing %{
    answer: 120_000,
    question: 60_000,
    key_comes: 30_000,
    next_key: 300,
    taken: 10_000,
    quiet: 200,
    forget: 3_600_000
  }

  # Home Assistant begins a new conversation after five quiet minutes, and nobody can come back to the old one.
  @timing_of_the_voice %{answer: 8_000, forget: 600_000}

  defstruct [
    :way,
    :topic,
    :house,
    :claude,
    :timing,
    :clock,
    :system,
    :turn,
    :step,
    :listener,
    rooms: [],
    history: [],
    lines: [],
    pushes: %{},
    times: %{},
    shown: %Chat{}
  ]

  @doc "The process of the chat with this id, or `nil`."
  @spec find(Chat.id()) :: pid() | nil
  def find(id) do
    case Registry.lookup(Orac.Chat.Registry, id) do
      [{chat, _value}] -> chat
      [] -> nil
    end
  end

  @doc "The same, and it starts the process when it is not there. That one uses the buttons of this house."
  @spec start(Chat.id(), GenServer.server()) :: {:ok, pid()} | {:error, :busy}
  def start(id, house) do
    case find(id) do
      nil -> start_child(id, house)
      chat -> {:ok, chat}
    end
  end

  defp start_child(id, house) do
    claude = claude(way(id), Application.fetch_env!(:orac, :claude))
    opts = [id: id, house: house, claude: claude]

    case DynamicSupervisor.start_child(Orac.Chat.Chats, {__MODULE__, opts}) do
      {:ok, chat} ->
        {:ok, chat}

      {:error, {:already_started, chat}} ->
        {:ok, chat}

      {:error, reason} ->
        Logger.error("No new chat: #{inspect(reason)}")
        {:error, :busy}
    end
  end

  defp claude(:page, link), do: link

  defp claude(:voice, {link, options}),
    do: {link, Keyword.put(options, :model, Model.of_the_voice())}

  @doc "The topic on which the chat with this id says what changed."
  @spec topic(Chat.id()) :: String.t()
  def topic({:voice, conversation}), do: "voice:#{conversation}"
  def topic(id), do: "chat:#{id}"

  defp way({:voice, _conversation}), do: :voice
  defp way(_id_of_a_tab), do: :page

  @doc """
  Starts a chat.

  - `:id`: the id of the chat.
  - `:house`: the house whose buttons Claude can use.
  - `:claude`: the link to Claude, as `{module, opts}`.
  - `:timing`: other values for the times, in milliseconds.
  - `:clock`: a function that sends a message to the chat after a time, in milliseconds. A test gives one of its
    own, so that time passes only when the test says so.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    name = {:via, Registry, {Orac.Chat.Registry, Keyword.fetch!(opts, :id)}}
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @impl true
  def init(opts) do
    house = Keyword.fetch!(opts, :house)
    way = way(opts[:id])
    :ok = House.subscribe(house)

    state = %__MODULE__{
      way: way,
      topic: topic(opts[:id]),
      house: house,
      claude: Keyword.fetch!(opts, :claude),
      timing: Map.merge(timing(way), Map.new(opts[:timing] || [])),
      clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2)),
      rooms: House.rooms(house)
    }

    {:ok, used(state)}
  end

  defp timing(:page), do: @timing
  defp timing(:voice), do: Map.merge(@timing, @timing_of_the_voice)

  @impl true
  def handle_call(:open, _from, state), do: {:reply, state.shown, used(state)}

  def handle_call({:say, text, room_id}, {from, _tag}, state) do
    if state_of(state) == :thinking do
      {:reply, {:error, :busy}, state}
    else
      state = state |> leave_question(:new_message) |> listen_to(from)
      {:reply, :ok, state |> begin(text, room_id) |> used() |> show()}
    end
  end

  def handle_call(
        {:answer, line, answer},
        _from,
        %{step: {:question, %{line: line, call: call}}} = state
      ) do
    state = state |> stop_time(:question) |> change_line(line, answer: answer)
    state = if answer == :yes, do: carry_out(state, call, true), else: done(state, call, :said_no)
    {:reply, :ok, state |> used() |> show()}
  end

  def handle_call({:answer, _an_old_line, _answer}, _from, state), do: {:reply, :ok, state}

  # No timer of before counts any more, and nothing that comes late finds its step.
  def handle_call(:clear, _from, state) do
    stop_request(state)

    cleared = %{
      state
      | system: nil,
        turn: nil,
        step: nil,
        history: [],
        lines: [],
        pushes: %{},
        times: %{}
    }

    {:reply, :ok, cleared |> used() |> show()}
  end

  @impl true
  def handle_info({:claude, ref, piece}, %{step: {:claude, %{ref: ref}}} = state),
    do: {:noreply, state |> write(piece) |> show_soon()}

  def handle_info({request, result}, %{step: {:claude, %{task: %{ref: request}}}} = state) do
    Process.demonitor(request, [:flush])
    {:noreply, state |> stop_time(:answer) |> hear(result) |> show()}
  end

  def handle_info(
        {:DOWN, request, :process, _pid, _reason},
        %{step: {:claude, %{task: %{ref: request}}}} = state
      ),
      do: {:noreply, state |> stop_time(:answer) |> trouble(:other) |> show()}

  def handle_info({:DOWN, listener, :process, _pid, _reason}, %{listener: listener} = state) do
    state = %{state | listener: nil}

    if state_of(state) == :thinking,
      do: {:noreply, state |> take_back() |> show()},
      else: {:noreply, state}
  end

  # The message is only a sign that something changed. It can be older than the last push of this chat.
  def handle_info({:rooms, _rooms}, state) do
    state = %{state | rooms: House.rooms(state.house)}
    {:noreply, state |> follow_pushes() |> look_again() |> show()}
  end

  def handle_info({:tapped, ref, result}, %{step: {:press, press}} = state) do
    if ref in press.out,
      do: {:noreply, state |> tapped(press, ref, result) |> show()},
      else: {:noreply, state}
  end

  # A push on what runs already leaves its tile as it is. So this is the only word that a device did not take it.
  def handle_info({:push_not_taken, room_id, tile_id, _device}, state) do
    lines = for {line, %{room: ^room_id, tile: ^tile_id}} <- state.pushes, do: line
    {:noreply, state |> change_line(Enum.max(lines, fn -> nil end), result: :failed) |> show()}
  end

  def handle_info({:time, name, ref}, state) do
    case state.times do
      %{^name => ^ref} -> time_over(name, stop_time(state, name))
      _an_older_one -> {:noreply, state}
    end
  end

  def handle_info(_what_came_too_late, state), do: {:noreply, state}

  # A page must not wait for a chat that is gone.
  @impl true
  def terminate(reason, _state) when reason in [:normal, :shutdown], do: :ok

  def terminate(_a_fault, state),
    do: tell(state, %Chat{lines: add_line(state, %{kind: :trouble, reason: :other}).lines})

  ## Turns

  defp begin(state, text, room_id) do
    rooms = House.rooms(state.house)
    turn = Turn.new(state.history, Prompt.message(text, rooms, room_id, state.way))

    %{state | rooms: rooms, turn: turn, system: state.system || Prompt.system(rooms)}
    |> add_line(%{kind: :person, text: text})
    |> ask_claude()
  end

  defp ask_claude(%{claude: {module, opts}} = state) do
    {chat, ref} = {self(), make_ref()}
    request = %{system: state.system, tools: Prompt.tools(), messages: state.turn.messages}
    tell = &send(chat, {:claude, ref, &1})
    work = fn -> module.answer(request, tell, opts) end
    task = Task.Supervisor.async_nolink(Orac.Chat.Requests, work)
    set_time(%{state | step: {:claude, %{task: task, ref: ref, line: nil}}}, :answer)
  end

  defp hear(state, {:ok, %{stop_reason: "tool_use", content: content}}) do
    case Turn.take(state.turn, content, state.rooms) do
      %{calls: []} -> trouble(state, :other)
      turn -> next(%{state | turn: turn})
    end
  end

  defp hear(state, {:ok, %{stop_reason: reason, content: content}})
       when reason in ["end_turn", "stop_sequence"] do
    if nothing_shown?(state),
      do: trouble(state, :other),
      else: end_turn(state, Turn.finish(state.turn, content))
  end

  defp hear(state, {:ok, %{stop_reason: reason}})
       when reason in ["max_tokens", "model_context_window_exceeded"],
       do: trouble(state, :too_much)

  # Claude can decline a message. It then declines each later one too, as long as that message is in the conversation.
  defp hear(state, {:ok, %{stop_reason: "refusal"}}) do
    Logger.warning("Claude declined a message")
    before = state.turn.before
    state |> add_line(%{kind: :trouble, reason: :other}) |> end_turn(before)
  end

  defp hear(state, {:ok, %{stop_reason: reason}}) do
    Logger.warning("Claude stopped for an unknown reason: #{inspect(reason)}")
    trouble(state, :other)
  end

  defp hear(state, {:error, reason}), do: trouble(state, reason)

  defp nothing_shown?(state), do: match?(%{kind: :person}, List.last(state.lines))

  defp trouble(state, reason) do
    history = Turn.break_off(state.turn)
    state |> add_line(%{kind: :trouble, reason: reason}) |> end_turn(history)
  end

  defp end_turn(state, history), do: %{state | history: history, turn: nil, step: nil}

  # A tab that goes away can come back for its answer. Nobody comes back to a voice assistant.
  defp listen_to(%{way: :page} = state, _from), do: state

  defp listen_to(state, from) do
    if state.listener, do: Process.demonitor(state.listener, [:flush])
    %{state | listener: Process.monitor(from)}
  end

  # Claude does not hear of this sentence any more, so it cannot come back to it. What the app has done by then shows in the
  # state of the rooms.
  defp take_back(state) do
    stop_request(state)
    %{end_turn(state, state.turn.before) | times: Map.take(state.times, [:forget])}
  end

  ## Calls

  defp next(state) do
    case Turn.next(state.turn) do
      {call, turn} -> check(%{state | turn: turn}, call)
      :none -> go_on(%{state | turn: Turn.close(state.turn)})
    end
  end

  defp go_on(state),
    do: if(Turn.more?(state.turn), do: ask_claude(state), else: trouble(state, :too_much))

  defp check(state, %{act: :wrong, why: why} = call), do: done(state, call, {:wrong, why})
  defp check(state, %{act: :look, room: nil} = call), do: done(state, call, {:rooms, state.rooms})

  defp check(state, %{act: :look, room: %{id: id}} = call),
    do: done(state, call, {:room, room(state, id)})

  defp check(state, call) do
    case Turn.count(state.turn, call) do
      {:error, limit} -> done(state, call, limit)
      {:ok, turn} -> begin_call(%{state | turn: turn}, call, Call.asks?(call))
    end
  end

  defp begin_call(state, call, false), do: carry_out(state, call, false)
  defp begin_call(state, call, true), do: ask_person(state, call)

  defp done(state, call, outcome),
    do: next(%{state | turn: Turn.result(state.turn, call, outcome), step: nil})

  ## The question before something goes off

  defp ask_person(state, call) do
    off? = off_already?(state, call)

    line = %{
      kind: :ask,
      room: call.room.name,
      device: name(call.device),
      text: Call.text(call),
      turns_off?: Call.turns_off?(call),
      on?: not off?,
      answer: nil
    }

    state = add_line(state, line)
    question = %{call: call, line: newest(state), off?: off?}
    set_time(%{state | step: {:question, question}}, :question)
  end

  # Nothing goes off by a question that nobody answered.
  defp drop_question(%{way: :voice} = state, why), do: leave_question(state, why)

  defp drop_question(%{step: {:question, %{call: call, line: line}}} = state, why),
    do: state |> stop_time(:question) |> change_line(line, answer: :dropped) |> done(call, why)

  # The next message of the person comes behind the results of all calls that were there.
  defp leave_question(%{step: {:question, %{call: call, line: line}}} = state, why) do
    turn = state.turn |> Turn.result(call, why) |> Turn.leave(why) |> Turn.close()

    state
    |> stop_time(:question)
    |> change_line(line, answer: :dropped)
    |> end_turn(turn.messages)
  end

  defp leave_question(state, _no_question), do: state

  # Whether the app knows that what the call turns off is off already.
  defp off_already?(state, call), do: Call.turns_off?(call) and off?(state, call)

  # What runs in a room is not off.
  defp off?(_state, %{act: :press, device: nil}), do: false
  defp off?(state, %{act: :push} = call), do: tile_state(state, call.room.id, call.tile.id) == :on

  defp off?(state, %{act: :press, device: %{id: id}} = call),
    do: Enum.any?(room(state, call.room.id).devices, &(&1.id == id and &1.off?))

  # What waited for a change of the rooms.
  defp look_again(%{step: {:question, %{off?: false, call: call}}} = state),
    do: if(off_already?(state, call), do: drop_question(state, :went_off), else: state)

  defp look_again(%{step: {:press, press}, times: %{key_comes: _waits}} = state),
    do: press(state, press)

  defp look_again(state), do: state

  ## Pushes and presses

  # The house can want a yes that it did not want a moment ago, eg because a person has changed a file.
  defp carry_out(state, %{act: :push, room: room, tile: tile} = call, said_yes?) do
    push = if said_yes?, do: &House.confirm_push/3, else: &House.push/3

    case push.(room.id, tile.id, state.house) do
      :ok ->
        state = %{state | rooms: House.rooms(state.house)}
        now = tile_state(state, room.id, tile.id)
        state = add_line(state, did(call))
        push = %{room: room.id, tile: tile.id}
        put_in(state.pushes[newest(state)], push) |> follow_pushes() |> done(call, {:pushed, now})

      {:error, :asks} ->
        ask_person(state, call)

      {:error, reason} ->
        done(state, call, {:refused, reason})
    end
  end

  defp carry_out(state, %{act: :press} = call, said_yes?) do
    press(state, %{
      call: call,
      tap: if(said_yes?, do: &House.confirm_tap/3, else: &House.tap/3),
      left: call.keys,
      taken: 0,
      out: [],
      line: nil,
      level: level(state, call)
    })
  end

  # Sends the next key. After the last one it waits for the word about those that are out.
  defp press(state, %{left: []} = press), do: set_time(%{state | step: {:press, press}}, :taken)

  defp press(state, %{left: [key | left], call: call} = press) do
    case press.tap.(Call.target(call), key, state.house) do
      {:ok, ref} ->
        state = stop_time(state, :key_comes)
        {state, press} = show_press(state, %{press | left: left, out: [ref | press.out]})
        if left == [], do: press(state, press), else: set_time(state, :next_key)

      {:error, :asks} when press.line == nil ->
        ask_person(state, call)

      {:error, reason} ->
        if comes?(state, call, reason),
          do: wait_for_key(state, press),
          else: end_press(state, press, {:refused, reason})
    end
  end

  # The first key that goes out, or that has to wait, brings the line.
  defp show_press(state, %{line: nil} = press) do
    state = add_line(state, did(press.call))
    show_press(state, %{press | line: newest(state)})
  end

  defp show_press(state, press), do: {%{state | step: {:press, press}}, press}

  # A key that does not work yet, but that comes when what starts in the room is there. A light that does not answer has
  # nothing to do with that.
  defp comes?(_state, _call, :changing), do: true
  defp comes?(_state, %{device: %{state: now}}, _reason) when now != nil, do: false

  defp comes?(state, call, :no_answer) do
    room = room(state, call.room.id)
    room.answering? and room.remote != nil
  end

  defp comes?(_state, _call, _reason), do: false

  defp wait_for_key(state, press) do
    {state, _press} = show_press(state, press)
    if is_map_key(state.times, :key_comes), do: state, else: set_time(state, :key_comes)
  end

  defp tapped(state, press, ref, :taken) do
    case %{press | taken: press.taken + 1, out: List.delete(press.out, ref)} do
      %{left: [], out: []} = press -> end_press(state, press, :all)
      press -> %{state | step: {:press, press}}
    end
  end

  defp tapped(state, press, _ref, not_taken), do: end_press(state, press, not_taken)

  defp end_press(state, %{call: call} = press, ending) do
    pressed = %{taken: press.taken, of: length(call.keys), end: ending, level: press.level}
    result = if ending == :all, do: :ok, else: :failed

    [:next_key, :key_comes, :taken]
    |> Enum.reduce(state, &stop_time(&2, &1))
    |> change_line(press.line, result: result)
    |> done(call, {:pressed, pressed})
  end

  # A push is done when its tile is on, also the one for off. A tile with no state has nothing to wait for.
  defp follow_pushes(state) do
    for %{kind: :did, result: :doing, id: line} <- state.lines,
        push = state.pushes[line],
        result = pushed(tile_state(state, push.room, push.tile)),
        reduce: state do
      state -> change_line(state, line, result: result)
    end
  end

  defp pushed(:changing), do: nil
  defp pushed(state) when state in [nil, :on], do: :ok
  defp pushed(_failed_or_something_else), do: :failed

  ## Rooms

  # A person can take a room away in the files of the house, also while a push there is on its way. Then it has nothing.
  defp room(state, id) do
    gone = %Room{id: id, name: id, answering?: false, tiles: [], remote: nil, volume: nil}
    Enum.find(state.rooms, gone, &(&1.id == id))
  end

  defp tile_state(state, room_id, tile_id) do
    case Enum.find(room(state, room_id).tiles, &(&1.id == tile_id)) do
      nil -> :failed
      tile -> tile.state
    end
  end

  # The level before the keys, for a call that changes the sound.
  defp level(state, %{keys: keys, room: %{id: id}}) do
    case {Enum.any?(keys, &(&1 in House.Key.sound())), room(state, id).volume} do
      {false, _volume} -> nil
      {true, nil} -> :unknown
      {true, %{level: level}} -> level
    end
  end

  ## Lines

  defp add_line(state, line) do
    id = System.unique_integer([:positive, :monotonic])
    %{state | lines: state.lines ++ [Map.put(line, :id, id)]}
  end

  defp newest(state), do: List.last(state.lines).id

  defp change_line(state, id, changes) do
    lines =
      for line <- state.lines,
          do: if(line.id == id, do: Map.merge(line, Map.new(changes)), else: line)

    %{state | lines: lines}
  end

  defp did(call),
    do: %{
      kind: :did,
      text: Call.text(call),
      room: call.room.name,
      device: name(call.device),
      result: :doing
    }

  defp name(nil), do: nil
  defp name(device), do: device.name

  # Each answer of Claude has a line of its own. It begins with the first word.
  defp write(%{step: {:claude, %{line: nil} = asked}} = state, piece) do
    case String.trim_leading(piece) do
      "" ->
        state

      text ->
        state = add_line(state, %{kind: :claude, text: text})
        %{state | step: {:claude, %{asked | line: newest(state)}}}
    end
  end

  defp write(%{step: {:claude, %{line: id}}} = state, piece) do
    %{text: text} = Enum.find(state.lines, &(&1.id == id))
    change_line(state, id, text: text <> piece)
  end

  ## What the page sees

  defp state_of(%{step: nil}), do: :ready
  defp state_of(%{step: {:question, _question}}), do: :asking
  defp state_of(_state), do: :thinking

  defp show(state) do
    case %Chat{state: state_of(state), lines: state.lines} do
      chat when chat == state.shown -> state
      chat -> tell(state, chat)
    end
  end

  # While Claude writes, a page gets the words of some time together.
  defp show_soon(%{times: %{quiet: _time}} = state), do: state
  defp show_soon(state), do: state |> show() |> set_time(:quiet)

  defp tell(state, chat) do
    :ok = Phoenix.PubSub.broadcast(Orac.PubSub, state.topic, {:chat, chat})
    %{state | shown: chat}
  end

  ## Times

  # Each time has a name, and a new one takes the place of the old one.
  defp set_time(state, name) do
    ref = make_ref()
    state.clock.({:time, name, ref}, Map.fetch!(state.timing, name))
    put_in(state.times[name], ref)
  end

  defp stop_time(state, name), do: %{state | times: Map.delete(state.times, name)}

  defp used(state), do: set_time(state, :forget)

  defp time_over(:forget, state), do: {:stop, :normal, tell(state, %Chat{})}

  defp time_over(:quiet, state) do
    if state.lines == state.shown.lines,
      do: {:noreply, state},
      else: {:noreply, show_soon(state)}
  end

  defp time_over(name, state), do: {:noreply, name |> over(state) |> show()}

  defp over(:answer, state) do
    Logger.warning("Claude did not answer in time")
    stop_request(state)
    trouble(state, :no_internet)
  end

  defp over(:question, state), do: drop_question(state, :no_answer)
  defp over(:next_key, %{step: {:press, press}} = state), do: press(state, press)

  defp over(:key_comes, %{step: {:press, press}} = state),
    do: end_press(state, press, :never_came)

  defp over(:taken, %{step: {:press, press}} = state), do: end_press(state, press, :silence)

  defp stop_request(%{step: {:claude, %{task: task}}}), do: Task.shutdown(task, :brutal_kill)
  defp stop_request(_state), do: nil
end
