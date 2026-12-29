defmodule Orac.Chat.Server do
  @moduledoc """
  The process behind one `Orac.Chat`.

  It takes turns: the person says something, Claude answers, the app does what Claude asks for, and Claude goes on.
  At each moment it waits for one thing, its `step`:

  - `{:claude, asked}`: an answer of Claude. The request runs in a process of its own, so the chat still hears the
    person, and it can stop the request.
  - `{:ring, look}`: whether an alarm has just rung beside a person who speaks. For words that can mean more sleep, that comes before
    Claude. It comes after Claude where an answer depends on it (`Orac.Chat.OnlyWords`).
  - `{:question, question}`: a yes or a no of the person. `carry_out/2` is the only way to a push or a press, and
    what asks first gets there only by a yes.
  - `{:press, press}`: the keys of one call. They go out one after the other.
  - `{:home_assistant, asked}`: the forecast, or what came of the shopping list, of a timer or of an alarm. A process of its own asks
    for that too.
  - `{:search, asked}`: an answer of the web (`Orac.Chat.Search`), and that also has a process of its own.
  - `:offer`: a yes or a no of a person who speaks, before a search.
  - `{:settle, next}`: the word of a thing that it is on or off now.
  - `nil`: the next message of the person.

  A push does not hold up a turn. The chat watches the tile, and changes the line of that push when the tile does.

  At a page, Claude reads what a search has found, and answers with it. From then on, each push, each press and each change
  for this message asks the person. The next message begins a new conversation with what the page shows, so the pages are not
  in it.

  The answer is, and a page can have put an offer into it, eg "Shall I turn on the heater?". Then "Yes" is an answer to a stranger. So
  until the page is empty again, a call asks the person too when their own message does not order it (`Orac.Chat.Order`).
  The title of what plays, the lines of the shopping list and the name of a timer are words of other people too. After Claude
  has read some, a call that starts something or changes an alarm or a timer asks in the same way, also by voice. And at a
  page, a word from the list goes to the web only after a yes, when the person has not said it themselves.

  ## By voice

  The id says whether a chat is one of the voice. Nobody looks at its lines. The process that brings a sentence is its
  `listener`, and it gets one answer, as `{:answer, answer}` (`t:Orac.Voice.answer/0`).

  - What the app did, it says itself (`Orac.Chat.Aloud`). It asks Claude again only for something that it cannot say. Before
    it says that a lamp is on, it waits a moment for the word of that lamp.
  - A question is an answer too. The person says a yes or a no with their next sentence (`Orac.Chat.Reply`). Any other
    sentence takes the place of the question, and with none, the turn ends.
  - Which timer or which alarm the person means is a question too, but its answer has to go to Claude. So there the turn is over, and
    the voice device listens for the next sentence.
  - A key can come late, after a start. Nobody waits for that. The answer goes out at once, and the key later. When the person
    still has to hear something after it, eg a question, the key does not wait, and they hear that it did not go out.
  - When the listener ends before it has its answer, the person has taken the sentence back, and nothing more goes out. Only the answer of
    Claude says what they wanted, so that one still comes. The app does nothing of it. When it was for an alarm, a timer, the
    shopping list or the Off of something that gets hot, the next answer aloud says so (`Orac.Chat.TakenBack`).
  - The ring of an alarm is over as soon as somebody speaks to the voice device. After it, a plain "Snooze" goes to the alarm at once,
    and Claude hears of it later. And when Claude does not answer, the app itself does what "Let me sleep a bit" or "Stop" asks for.
  - Claude can say that an alarm is set, and call nothing. Such an answer goes back to it (`Orac.Chat.OnlyWords`).
  - A search of the web comes last, and its answer goes to the person and never to the Claude with the buttons. So there,
    nobody can do what a page wants. When the person asks for the answer once more, the app says it itself. Before the search,
    the app asks aloud, unless the person's own words ask for one.
  - The chat waits less for an answer of Claude, because nothing tells the person meanwhile that something happens.
  - Siri writes the words that it brings (`Orac.Voice.Siri`). So they never answer a question, and the person's own yes or no comes by
    itself (`Orac.Chat.reply/3`). And after Siri has heard words of a stranger from Orac, the next ones order nothing.

  `Orac.Chat.Turn` keeps the conversation as Claude gets it, and `Orac.Chat.Prompt` has the words for Claude.
  """

  use GenServer, restart: :temporary

  require Logger

  alias Orac.{
    Alarms,
    Chat,
    Clock,
    Files,
    HomeAssistant,
    House,
    SetUp,
    ShoppingList,
    Timers,
    Weather
  }

  alias Orac.Chat.{AfterARing, AlarmWords, Aloud, Call, OnlyWords, Order, Prompt, Reply, Search}
  alias Orac.Chat.{TakenBack, Turn, Words}
  alias Orac.Claude.Model
  alias Orac.House.Room

  # In milliseconds.
  #
  # Some keys come late. The volume of an old Samsung TV can work 17 to 27 seconds after a push, because Home Assistant
  # looks for that television every 10 seconds. So a key gets `key_comes`. A hub that starts an activity is done after 10 seconds.
  #
  # `next_key` is longer than a hub needs for one key, so no key piles up in Home Assistant. Of a device that gets its keys one
  # at a time (`Orac.House.Line`), the house says after 2.5 seconds that a key is late. `taken` is for the case that no word
  # comes at all, eg because a lamp or Home Assistant hangs.
  #
  # `answer` is for one whole answer of Claude, and a long letter takes two minutes. The link to Claude ends by itself before
  # that, unless something else in it hangs. Home Assistant answers a question about the weather, the shopping list or a timer at
  # once, unless it hangs. The web needs three to ten seconds, and more when one search is not enough.
  @timing %{
    answer: 240_000,
    home_assistant: 10_000,
    search: 60_000,
    question: 60_000,
    key_comes: 30_000,
    next_key: 300,
    taken: 10_000,
    quiet: 200,
    forget: 3_600_000
  }

  # A voice device listens for some seconds after a question. A lamp says that it is on in less than a second, and `settle` is
  # for one that is slow, eg because its maker's cloud is. Home Assistant begins a new conversation after five quiet minutes, and
  # nobody can come back to the old one. The native app has one name for all that comes from Siri, so there, `forget`
  # is what ends a conversation.
  #
  # `silence` is the longest time in which nothing of an answer comes. A short command has its whole answer after one or two
  # seconds. One for the whole house has many calls, and Claude can write for longer than this. The web is slower, and the person
  # knows that Orac searches. So `search` and `search_silence` are longer than the same two for an answer.
  @timing_of_the_voice %{
    silence: 8_000,
    answer: 20_000,
    home_assistant: 4_000,
    search_silence: 12_000,
    search: 25_000,
    question: 30_000,
    settle: 4_000,
    forget: 600_000
  }

  # Why Claude ends an answer that has all of its calls.
  @whole ["tool_use", "end_turn", "stop_sequence"]

  defstruct [
    :id,
    :medium,
    :topic,
    :house,
    :claude,
    :timing,
    :clock,
    :now,
    :ask,
    :intent,
    :alarms,
    :files,
    :system,
    :turn,
    :step,
    :listener,
    :heard_by,
    :just_said,
    :from_the_web,
    has_read?: false,
    has_read_a_name?: false,
    on_the_list: [],
    said_no: [],
    untold: [],
    taken_back: %{},
    rooms: [],
    history: [],
    stopped?: false,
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

  @doc """
  The same, and it starts the process when it is not there. That one uses the buttons of this house.

  When there are too many, the chat goes that nobody has used for the longest time. So a script that opens a hundred chats keeps nobody
  from a new one, eg a person who speaks. When it goes on, it can end the chats of others early.
  """
  @spec start(Chat.id(), GenServer.server()) :: {:ok, pid()} | {:error, :busy}
  def start(id, house) do
    case find(id) do
      nil -> start_child(id, house)
      chat -> {:ok, chat}
    end
  end

  defp start_child(id, house) do
    claude = claude(medium(id), Application.fetch_env!(:orac, :claude))
    opts = [id: id, house: house, claude: claude]

    case DynamicSupervisor.start_child(Orac.Chat.Chats, {__MODULE__, opts}) do
      {:ok, chat} ->
        {:ok, chat}

      {:error, {:already_started, chat}} ->
        {:ok, chat}

      {:error, :max_children} ->
        forget_the_oldest()
        start_child(id, house)

      {:error, reason} ->
        Logger.error("No new chat: #{inspect(reason)}")
        {:error, :busy}
    end
  end

  # The value of a name is the time of the last use (`used/1`). The page of that chat is empty then, and an answer on its way ends.
  defp forget_the_oldest do
    times = Registry.select(Orac.Chat.Registry, [{{:"$1", :_, :"$2"}, [], [{{:"$2", :"$1"}}]}])
    {_time, oldest} = Enum.min(times)
    Logger.warning("There are too many chats, so the oldest one goes")
    :ok = Chat.clear(oldest)

    with chat when is_pid(chat) <- find(oldest),
         do: DynamicSupervisor.terminate_child(Orac.Chat.Chats, chat)
  end

  defp claude(:page, link), do: link

  defp claude(:voice, {link, options}),
    do: {link, Keyword.put(options, :model, Model.of_the_voice())}

  @doc "The topic on which the chat with this id says what changed."
  @spec topic(Chat.id()) :: String.t()
  def topic({:voice, conversation}), do: "voice:#{conversation}"
  def topic(id), do: "chat:#{id}"

  defp medium({:voice, _conversation}), do: :voice
  defp medium(_id_of_a_tab), do: :page

  @doc """
  Starts a chat.

  - `:id`: the id of the chat.
  - `:house`: the house whose buttons Claude can use.
  - `:claude`: the link to Claude, as `{module, opts}`.
  - `:timing`: other values for the times, in milliseconds.
  - `:clock`: a function that sends a message to the chat after a time, in milliseconds. A test gives one of its
    own, so that time passes only when the test says so.
  - `:now`: a function that gives the time by the clock of the house, as `Orac.Clock.now/0` does.
  - `:ask`: a function that asks Home Assistant something, as `Orac.HomeAssistant.ask/2` does. `:intent` is one for the timers, as
    `Orac.HomeAssistant.intent/3`. `:alarms` has the options of `Orac.Alarms.carry_out/3`.
  - `:files`: the process of the files, as for `Orac.SetUp.all/1`.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    name = {:via, Registry, {Orac.Chat.Registry, Keyword.fetch!(opts, :id)}}
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @impl true
  def init(opts) do
    {id, house} = {Keyword.fetch!(opts, :id), Keyword.fetch!(opts, :house)}
    medium = medium(id)
    :ok = House.subscribe(house)

    state = %__MODULE__{
      id: id,
      medium: medium,
      topic: topic(id),
      house: house,
      claude: Keyword.fetch!(opts, :claude),
      timing: Map.merge(timing(medium), Map.new(opts[:timing] || [])),
      clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2)),
      now: Keyword.get(opts, :now, &Clock.now/0),
      ask: Keyword.get(opts, :ask, &HomeAssistant.ask/2),
      intent: Keyword.get(opts, :intent, &HomeAssistant.intent/3),
      alarms: Keyword.get(opts, :alarms, []),
      files: Keyword.get(opts, :files, Files.Server),
      rooms: House.rooms(house)
    }

    {:ok, used(state)}
  end

  @doc "As `Orac.Chat.time_to_answer/1`."
  @spec time_to_answer(Call.medium()) :: pos_integer()
  def time_to_answer(medium), do: timing(medium).question

  defp timing(:page), do: @timing
  defp timing(:voice), do: Map.merge(@timing, @timing_of_the_voice)

  @impl true
  def handle_call(:open, _from, state), do: {:reply, state.shown, used(state)}

  def handle_call({:say, text, room_id, heard_by}, {from, _tag}, state) do
    if busy?(state) do
      {:reply, {:error, :busy}, state}
    else
      state = %{state | heard_by: heard_by} |> listen_to(from) |> hear_person(text, room_id)
      {:reply, :ok, state |> used() |> show()}
    end
  end

  def handle_call({:answer, line, answer}, _from, %{step: {:question, %{lines: [line]}}} = state),
    do: {:reply, :ok, state |> answered(answer) |> used() |> show()}

  def handle_call({:answer, _an_old_line, _answer}, _from, state), do: {:reply, :ok, state}

  def handle_call({:reply, answer, this_one?}, {from, _tag}, state) do
    if asking?(state) and this_one?.(elem(state.just_said, 0)),
      do: {:reply, :ok, state |> listen_to(from) |> replied(answer) |> used() |> show()},
      else: {:reply, {:error, :no_question}, state}
  end

  def handle_call(:asking?, _from, state), do: {:reply, asking?(state), state}

  def handle_call(:stop, _from, %{turn: nil} = state), do: {:reply, :ok, state}

  def handle_call(:stop, _from, state),
    do: {:reply, :ok, %{leave(state, :stopped) | stopped?: true} |> used() |> show()}

  # No timer of before counts any more, and nothing that comes late finds its step.
  def handle_call(:clear, _from, state) do
    stop_request(state)

    cleared = %{
      state
      | system: nil,
        turn: nil,
        step: nil,
        history: [],
        has_read?: false,
        has_read_a_name?: false,
        on_the_list: [],
        said_no: [],
        stopped?: false,
        lines: [],
        pushes: %{},
        times: %{}
    }

    {:reply, :ok, cleared |> used() |> show()}
  end

  @impl true
  def handle_info({:claude, ref, ""}, %{step: {:claude, %{ref: ref}}} = state),
    do: {:noreply, wait_for_more(state)}

  def handle_info({:claude, ref, piece}, %{step: {:claude, %{ref: ref}}} = state),
    do: {:noreply, state |> wait_for_more() |> write(piece) |> show_soon()}

  def handle_info({request, result}, %{step: {:claude, %{task: %{ref: request}}}} = state) do
    Process.demonitor(request, [:flush])
    {:noreply, state |> wait_no_more() |> hear(result) |> show()}
  end

  def handle_info(
        {:DOWN, request, :process, _pid, _reason},
        %{step: {:claude, %{task: %{ref: request}}}} = state
      ),
      do: {:noreply, state |> wait_no_more() |> trouble(:other) |> show()}

  def handle_info({request, ring}, %{step: {:ring, %{task: %{ref: request}}}} = state) do
    Process.demonitor(request, [:flush])
    {:noreply, state |> after_the_look(ring) |> show()}
  end

  def handle_info(
        {:DOWN, request, :process, _pid, _reason},
        %{step: {:ring, %{task: %{ref: request}}}} = state
      ),
      do: {:noreply, state |> after_the_look(:not_known) |> show()}

  def handle_info(
        {request, outcome},
        %{step: {:home_assistant, %{task: %{ref: request}}}} = state
      ) do
    Process.demonitor(request, [:flush])
    {:noreply, state |> home_assistant_says(outcome) |> show()}
  end

  def handle_info(
        {:DOWN, request, :process, _pid, _reason},
        %{step: {:home_assistant, %{task: %{ref: request}, call: call}}} = state
      ),
      do: {:noreply, state |> home_assistant_says(no_answer(call)) |> show()}

  def handle_info({:searching, ref}, %{step: {:search, %{ref: ref}}} = state),
    do: {:noreply, wait_for_the_web(state)}

  def handle_info({request, found}, %{step: {:search, %{task: %{ref: request}}}} = state) do
    Process.demonitor(request, [:flush])
    {:noreply, state |> end_search(found) |> show()}
  end

  def handle_info(
        {:DOWN, request, :process, _pid, _reason},
        %{step: {:search, %{task: %{ref: request}}}} = state
      ),
      do: {:noreply, state |> end_search({:error, :other}) |> show()}

  def handle_info({:DOWN, ref, :process, pid, _reason}, %{listener: {pid, ref}} = state),
    do: {:noreply, state |> take_back() |> show()}

  # Claude's answer to a sentence that the person has taken back.
  def handle_info({request, result}, %{taken_back: requests} = state)
      when is_map_key(requests, request) do
    Process.demonitor(request, [:flush])
    {%{said: said}, requests} = Map.pop!(requests, request)
    left = TakenBack.left(said, [], calls(result, state.rooms), state.rooms)
    {:noreply, still_to_say(%{state | taken_back: requests}, left)}
  end

  def handle_info({:DOWN, request, :process, _pid, _reason}, %{taken_back: requests} = state)
      when is_map_key(requests, request),
      do: {:noreply, %{state | taken_back: Map.delete(requests, request)}}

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

  # Nobody must wait for a chat that is gone.
  @impl true
  def terminate(reason, _state) when reason in [:normal, :shutdown], do: :ok

  def terminate(_a_fault, state) do
    with {listener, _ref} <- state.listener,
         do: send(listener, {:answer, {:trouble, Words.trouble(:other)}})

    tell(state, %Chat{lines: add_line(state, %{kind: :trouble, reason: :other}).lines})
  end

  ## Turns

  # A page has one message at a time. By voice, a key that comes late holds up nobody.
  defp busy?(%{medium: :page} = state), do: state_of(state) == :thinking
  defp busy?(state), do: state.listener != nil

  # A tab that goes away can come back for its answer. Nobody comes back to a voice assistant.
  defp listen_to(%{medium: :page} = state, _from), do: state
  defp listen_to(state, from), do: %{state | listener: {from, Process.monitor(from)}}

  defp hear_person(state, text, room_id) do
    with :other <- in_reply(state, text), nil <- once_more(state, text) do
      state |> leave(:new_message) |> begin(text, room_id)
    else
      "" <> words -> tell_listener(state, {:says, words})
      yes_or_no -> replied(state, yes_or_no)
    end
  end

  # After a question aloud, the words can be the answer to it. Those of Siri never are.
  defp in_reply(%{heard_by: %{siri?: true}}, _text), do: :other

  defp in_reply(%{medium: :voice, step: {:question, question}}, text) do
    %{calls: [call | others]} = question
    Reply.read(text, Call.way_in_question(call), others != [])
  end

  defp in_reply(%{step: :offer}, text), do: Reply.read(text, :search)
  defp in_reply(_no_question, _text), do: :other

  defp replied(%{step: {:question, _question}} = state, answer), do: answered(state, answer)

  defp replied(%{step: :offer} = state, :yes),
    do: state |> stop_time(:question) |> search_aloud()

  defp replied(%{step: :offer} = state, :no),
    do: state |> stop_time(:question) |> end_offer(:said_no, {:says, Words.all_right()})

  # Claude never gets an answer from the web that Orac has said aloud. So the app says it again itself.
  defp once_more(%{turn: nil, from_the_web: {history, words}, history: history}, text),
    do: if(Reply.again?(text), do: words)

  defp once_more(_state, _text), do: nil

  defp begin(state, text, room_id) do
    rooms = House.rooms(state.house)
    person = {state.medium, room_id}
    said_before = for(%{kind: :person, text: text} <- state.lines, do: text)
    turn = Turn.new(state.history, person, Prompt.message(text, rooms, person, moment(state)))

    # Siri hears all that Orac says, and then it writes the next words.
    siri? = match?(%{siri?: true}, state.heard_by)
    web? = siri? and state.from_the_web != nil
    own_words? = not (web? or (siri? and (state.has_read? or state.has_read_a_name?)))

    turn = %{
      turn
      | said: text,
        said_at: state.now.(),
        said_before: said_before,
        answer_before: with({words, _at} <- state.just_said, do: words),
        place: AfterARing.place(just_said(state), said_before),
        siri?: siri?,
        own_words?: own_words?,
        after_search?: web? or after_search?(state.lines),
        has_read?: state.has_read?,
        has_read_a_name?: state.has_read_a_name?,
        on_the_list: state.on_the_list,
        said_no: state.said_no,
        may_search?: own_words? and Reply.wants_a_search?(text),
        did: state.untold
    }

    system = state.system || Prompt.system(rooms, Turn.way_in(turn))

    %{state | rooms: rooms, turn: turn, system: system, stopped?: false, untold: []}
    |> add_line(%{kind: :person, text: text})
    |> snooze_or_ask()
  end

  # A person who has just heard an alarm can fall asleep at any time. So a plain "Snooze" does not wait for Claude, and no wrong answer and
  # no word of a stranger can come between. For other words that can mean more sleep, Claude hears of the ring. With any other sentence,
  # nothing says so to Claude, because that says when somebody gets up.
  defp snooze_or_ask(%{medium: :voice, rooms: rooms} = state) do
    turn = Turn.with_orders(state.turn, rooms)
    state = %{state | turn: turn}

    if AfterARing.wish(turn.said, turn.place) == :snooze,
      do: look_for_a_ring(state, Order.snooze(turn.orders, turn.said), []),
      else: ask_claude(state)
  end

  defp snooze_or_ask(state), do: ask_claude(state)

  # A voice device listens for some seconds after an answer, and then the person can answer it. Later, an alarm can have rung since.
  defp just_said(%{just_said: nil}), do: nil

  defp just_said(%{just_said: {words, at}} = state) do
    if NaiveDateTime.diff(state.now.(), at, :millisecond) in 0..state.timing.question, do: words
  end

  # `answer` is the one of Claude that waits for that.
  defp look_for_a_ring(state, snooze, answer) do
    plain? = not AfterARing.alone?(state.turn.said)
    way = %{way(state) | alarms: about_a_ring(state, plain?)}
    task = Task.Supervisor.async_nolink(Orac.Chat.Requests, fn -> ring(snooze, way) end)
    look = %{task: task, snooze: snooze(snooze, state), answer: answer}
    set_time(%{state | step: {:ring, look}}, :home_assistant)
  end

  # `:snooze` when nobody has to ask Claude.
  defp ring(snooze, way) do
    cond do
      not Alarms.rang_here?(way.person, way.alarms) -> :none
      snooze == nil or (match?({_minutes, true}, snooze) and timer_here?(way)) -> :rang
      true -> :snooze
    end
  end

  # It stays in the conversation as a call of Claude, so Claude hears of it with the next message.
  defp snooze(nil, _state), do: nil

  defp snooze({minutes, _timer?}, %{turn: turn}),
    do: AfterARing.call("snooze_#{length(turn.messages)}", :snooze, minutes)

  # When nobody can say it, an answer goes out as after a ring. Then a person who wants more sleep at least hears that it did not work.
  defp after_the_look(%{step: {:ring, look}, turn: turn} = state, ring) do
    state = stop_time(state, :home_assistant)

    case {look, ring} do
      {%{snooze: snooze}, :snooze} ->
        next(%{state | turn: Turn.take(turn, [snooze], state.rooms)})

      {%{answer: []}, :rang} ->
        ask_claude(%{state | turn: Turn.tell(%{turn | rang?: true}, Prompt.rang())})

      {%{answer: []}, _none_or_not_known} ->
        ask_claude(state)

      {%{answer: answer}, ring} ->
        take_or_finish(put_in(state.turn.rang?, ring != :none), answer)
    end
  end

  # On a page, the words of Claude stay in the conversation, and some of them can be from the web. By voice, none of them can.
  defp after_search?(lines), do: Enum.any?(lines, &match?(%{kind: :searched, result: :ok}, &1))

  defp moment(state) do
    %{country: country} = House.region(state.house)
    untold = said_by_the_app(state, state.untold, nil)

    %{
      time: state.now.(),
      zone: Clock.zone(),
      country: country,
      stopped?: state.stopped?,
      untold: untold,
      not_set_up: length(SetUp.all(state.files))
    }
  end

  defp ask_claude(%{claude: {module, opts}} = state) do
    {chat, ref} = {self(), make_ref()}
    tools = state.turn |> Turn.way_in() |> Prompt.tools()
    request = %{system: state.system, tools: tools, messages: state.turn.messages}
    tell = &send(chat, {:claude, ref, &1})
    work = fn -> module.answer(request, tell, opts) end
    task = Task.Supervisor.async_nolink(Orac.Chat.Requests, work)

    %{state | step: {:claude, %{task: task, ref: ref, line: nil}}}
    |> set_time(:answer)
    |> wait_for_more()
  end

  # A page shows that Claude is still at it. Who speaks hears nothing meanwhile, so they do not wait long for a sign of it.
  defp wait_for_more(%{medium: :page} = state), do: state
  defp wait_for_more(state), do: set_time(state, :silence)

  defp wait_no_more(state), do: state |> stop_time(:answer) |> stop_time(:silence)

  defp hear(state, {:ok, %{stop_reason: reason, content: content}}) when reason in @whole do
    cond do
      Turn.calls?(content) -> take(state, content)
      reason == "tool_use" -> trouble(state, :other)
      state.medium == :page -> finish_the_page(state, content)
      Turn.written_call?(content) -> written_call(state, content)
      true -> finish(state, content)
    end
  end

  defp hear(state, {:ok, %{stop_reason: reason}})
       when reason in ["max_tokens", "model_context_window_exceeded"],
       do: trouble(state, :too_much)

  # Claude can decline a message. It then declines each later one too, as long as that message is in the conversation. What it
  # wrote until then is no answer. A person who swears at an alarm can want more sleep all the same.
  defp hear(%{step: {:claude, %{line: line}}} = state, {:ok, %{stop_reason: "refusal"}}) do
    Logger.warning("Claude declined a message")
    lines = Enum.reject(state.lines, &(&1.id == line))
    trouble(%{state | lines: lines}, :other, state.turn.before)
  end

  defp hear(state, {:ok, %{stop_reason: reason}}) do
    Logger.warning("Claude stopped for an unknown reason: #{inspect(reason)}")
    trouble(state, :other)
  end

  defp hear(state, {:error, reason}), do: trouble(state, reason)

  # At a page, each message needs an answer that a person can see.
  defp finish_the_page(state, content) do
    if List.last(state.lines).kind in [:person, :searched],
      do: trouble(state, :other),
      else: end_turn(state, Turn.finish(state.turn, content).messages)
  end

  defp take_or_finish(state, content),
    do: if(Turn.calls?(content), do: take(state, content), else: finish(state, content))

  # For "Lamp off, and wake me at seven", Claude can call for the lamp alone, and only say that the alarm is set. When it goes on in any
  # case, nobody hears these words, and the call can still come.
  defp take(state, content) do
    turn = Turn.take(state.turn, content, state.rooms)
    what_now = if turn.goes_on?, do: :goes_out, else: OnlyWords.what_now(turn, state.rooms)

    case what_now do
      :goes_out -> next(%{state | turn: turn})
      :goes_back -> next(%{state | turn: only_words(turn)})
      :did_it_ring? -> look_for_a_ring(state, nil, content)
      :ring_again -> ring_again(state, content)
      {:looks, _kinds} -> next(%{state | turn: %{turn | looks?: true}})
      :not_done -> next(%{state | turn: not_all(turn)})
    end
  end

  # What is not true does not stay in the conversation either. The thinking of Claude stays in front, because the API checks that.
  defp not_all(turn) do
    words = turn.text |> OnlyWords.questions() |> Words.not_all()
    others = without_words(turn.content)
    {before, calls} = Enum.split_while(others, &(&1["type"] != "tool_use"))
    %{turn | text: words, content: before ++ [text(words) | calls]}
  end

  # "Sleep well!" lets nothing ring again. So the app makes that call itself, behind those in this answer, and nobody hears the words.
  defp ring_again(%{turn: turn} = state, content) do
    minutes = Order.minutes_of_a_snooze(turn.orders, turn.said)
    take(state, without_words(content) ++ [snooze({minutes, false}, state)])
  end

  defp text(words), do: %{"type" => "text", "text" => words}
  defp without_words(content), do: Enum.reject(content, &(&1["type"] == "text"))

  # A voice assistant also hears a film. Claude then says nothing, and it does not hear that sentence again.
  defp finish(%{turn: before} = state, content) do
    turn = Turn.finish(before, content)
    state = %{state | turn: turn}

    cond do
      turn.text != "" or turn.answers > 0 ->
        case OnlyWords.what_now(turn, state.rooms) do
          :goes_out -> end_aloud(state, turn.messages)
          :goes_back -> ask_claude(%{state | turn: only_words(turn)})
          :did_it_ring? -> look_for_a_ring(%{state | turn: before}, nil, content)
          :ring_again -> ring_again(%{state | turn: before}, content)
          # These words can be wrong, so they do not stay in the conversation.
          {:looks, kinds} -> look(%{state | turn: before}, kinds, turn.text)
          :not_done -> not_done(%{state | turn: before}, turn.text)
        end

      call = after_a_ring(state, AfterARing.perhaps(turn.said, turn.place)) ->
        ask_for_the_ring(state, call, :silence)

      true ->
        say_nothing(state)
    end
  end

  # Siri hears no film. So a person has spoken to it, and waits for an answer.
  defp say_nothing(%{turn: %{siri?: true} = turn} = state),
    do: say_trouble(state, :other, turn.before)

  # What the app still has to say of an earlier sentence waits for an answer that somebody hears.
  defp say_nothing(%{turn: turn} = state),
    do: end_aloud(%{state | untold: turn.did, turn: %{turn | did: []}}, turn.before)

  # Claude has said twice that something is set, and called nothing. Only the app knows whether that is so. When the alarm has just rung,
  # the person can also mean that one, eg with "Turn off the alarm".
  defp look(state, kinds, words) do
    Logger.warning("Claude said it again, so the app looks itself what is set")
    look = {:looks, kinds, OnlyWords.questions(words)}
    turn = %{state.turn | text: ""}
    state = %{state | turn: turn}

    case after_a_ring(state, AfterARing.wish(turn.said, turn.place)) do
      nil -> look_now(state, look)
      call -> ask_for_the_ring(state, call, look)
    end
  end

  defp look_now(%{turn: turn, rooms: rooms} = state, {:looks, kinds, question}) do
    times = OnlyWords.unset(turn)
    next(%{state | turn: Turn.look(turn, kinds, times, question, rooms)})
  end

  # For "Look up how to clean an iron, and turn it off", what the web says still comes. And a question of Claude still goes out.
  # The conversation keeps all of it, so the person can say "Try again".
  defp not_done(%{turn: turn} = state, words) do
    question = OnlyWords.questions(words)
    words = if turn.called == [], do: Words.not_that(question), else: Words.not_all(question)
    turn = Turn.finish(turn, [text(words)])
    end_aloud(%{state | turn: turn}, turn.messages)
  end

  defp only_words(turn) do
    Logger.warning("Claude said that something was done, and called nothing")
    Turn.send_back(turn, turn |> OnlyWords.unset() |> Prompt.only_words())
  end

  defp written_call(%{turn: turn} = state, content) do
    Logger.warning("Claude wrote a call as words, and pressed nothing")

    if turn.sent_back?,
      do: trouble(state, :other),
      else:
        ask_claude(%{
          state
          | turn: turn |> Turn.finish(content) |> Turn.send_back(Prompt.written_call())
        })
  end

  defp trouble(state, reason), do: trouble(state, reason, Turn.break_off(state.turn))

  # `history` is the conversation after it.
  defp trouble(state, reason, history) do
    case after_a_ring(state, AfterARing.wish(state.turn.said, state.turn.place)) do
      nil -> say_trouble(state, reason, history)
      call -> ask_for_the_ring(state, call, {:trouble, reason, history})
    end
  end

  defp say_trouble(state, reason, history) do
    state
    |> add_line(%{kind: :trouble, reason: reason})
    |> speak({:end, {:trouble, Words.trouble(reason)}, history})
  end

  # What the person can want of an alarm that has just rung. Claude can have done it already, before it failed.
  defp after_a_ring(%{medium: :voice, turn: turn, rooms: rooms}, wish) when wish != nil do
    minutes = Order.minutes_of_a_snooze(turn.orders, turn.said)
    call = AfterARing.call("after_a_ring", wish, minutes)
    if not Turn.called_for?(turn, wish), do: Call.read(call, rooms)
  end

  defp after_a_ring(_state, _wish), do: nil

  # Nobody can take something out of a conversation with Claude. So after a search, the next message begins a new one.
  defp end_turn(%{turn: %{searched?: true}} = state, _history),
    do: ended(%{state | system: nil}, Prompt.again(state.lines))

  defp end_turn(state, history), do: ended(state, history)

  # What Claude has read stays in its answers, and so in the conversation.
  defp ended(%{turn: turn} = state, history) do
    %{
      state
      | history: history,
        has_read?: turn.has_read?,
        has_read_a_name?: turn.has_read_a_name?,
        on_the_list: turn.on_the_list,
        said_no: Turn.said_no(turn),
        turn: nil,
        step: nil
    }
  end

  # Claude does not hear of this sentence any more, so it cannot come back to it. A button that the app has pushed by then shows in the
  # state of the rooms. Nothing shows what became of an alarm, of a timer or of the shopping list. So Claude hears of that with the next
  # sentence, and the person with the next answer.
  defp take_back(%{turn: turn, step: step} = state) do
    did = turn.did ++ perhaps_done(step)

    untold =
      TakenBack.left(turn.said, did, not_over(step, state.rooms) ++ turn.calls, state.rooms)

    times = Map.take(state.times, [:forget])
    state = state |> let_claude_end() |> end_turn(turn.before)
    %{state | listener: nil, times: times, untold: untold}
  end

  defp let_claude_end(%{step: {:claude, %{task: %{ref: request} = task}}} = state),
    do: put_in(state.taken_back[request], %{task: task, said: state.turn.said})

  defp let_claude_end(state) do
    stop_request(state)
    state
  end

  # The question was on its way to the person, or the key on its way to the thing. And a look that still runs has found a ring, and
  # Claude has called for the rest.
  defp not_over({:settle, {:ask, calls}}, _rooms), do: calls
  defp not_over({:press, %{call: call}}, _rooms), do: [call]
  defp not_over({:ring, look}, rooms), do: calls(List.wrap(look.snooze) ++ look.answer, rooms)
  defp not_over(_another_step, _rooms), do: []

  # Nobody knows whether this one was done by then. For one of the app itself, mostly no alarm has rung.
  defp perhaps_done({:home_assistant, %{instead: _words}}), do: []
  defp perhaps_done({:home_assistant, %{call: call}}), do: [{call, no_answer(call)}]
  defp perhaps_done(_another_step), do: []

  defp calls({:ok, %{stop_reason: reason, content: content}}, rooms) when reason in @whole,
    do: calls(content, rooms)

  defp calls(content, rooms) when is_list(content),
    do: for(%{"type" => "tool_use"} = block <- content, do: Call.read(block, rooms))

  defp calls(_no_whole_answer, _rooms), do: []

  # The next sentence of the person can be on its way to Claude already.
  defp still_to_say(%{turn: nil} = state, did), do: %{state | untold: state.untold ++ did}

  defp still_to_say(%{turn: turn} = state, did),
    do: %{state | turn: %{turn | did: did ++ turn.did}}

  ## The answer to a person who speaks

  # At a page nobody listens. After an answer that could not wait for a key, nobody does any more.
  defp speak(%{listener: nil} = state, {:ask, calls}), do: open_question(state, calls)
  defp speak(%{listener: nil} = state, {:end, _answer, history}), do: end_turn(state, history)

  defp speak(state, next) do
    if Aloud.waits?(state.turn.did, state.rooms),
      do: set_time(%{state | step: {:settle, next}}, :settle),
      else: say_aloud(state, next)
  end

  defp say_aloud(state, {:end, answer, history}),
    do: state |> reply(answer) |> end_turn(history)

  defp say_aloud(state, :offer),
    do: set_time(%{reply(state, {:asks, Words.offer()}) | step: :offer}, :question)

  defp say_aloud(state, {:ask, calls}) do
    state = open_question(state, calls)
    asks = Enum.take(state.lines, -length(calls))
    reply(state, {:asks, Words.question(asks)})
  end

  defp reply(%{turn: turn} = state, words) do
    {:voice, here} = turn.person
    {_kind, text} = answer = Aloud.answer(words, said_by_the_app(state, turn.did, here), turn)
    state = if text == "", do: state, else: forget_what_is_late(state)
    tell_listener(%{state | turn: Turn.told(turn)}, answer)
  end

  defp said_by_the_app(%{rooms: rooms} = state, did, here) do
    now = state.now.()
    TakenBack.sentences(did, rooms, here, now) ++ Aloud.sentences(did, rooms, here, now)
  end

  # The person can have said the same again, and Orac has done it. After that, nobody must hear that it did not.
  defp forget_what_is_late(state) do
    for {_request, %{task: task}} <- state.taken_back, do: Task.shutdown(task, :brutal_kill)
    %{state | taken_back: %{}}
  end

  defp tell_listener(%{listener: {listener, ref}} = state, {_kind, words} = answer) do
    send(listener, {:answer, answer})
    Process.demonitor(ref, [:flush])
    just_said = if words == "", do: state.just_said, else: {words, state.now.()}
    %{state | listener: nil, just_said: just_said}
  end

  ## Calls

  defp next(state) do
    case Turn.next(state.turn) do
      {call, turn} -> check(%{state | turn: turn}, call)
      :none -> after_its_calls(state)
    end
  end

  # An alarm that was missing can be there from before. The app knows that only after its call for the other one, and it says so itself.
  defp after_its_calls(%{turn: %{note: [_ | _]} = turn} = state) do
    not_back = Turn.not_sent_back(turn)
    there? = OnlyWords.what_now(not_back, state.rooms) == :goes_out
    close(state, if(there?, do: not_back, else: turn))
  end

  defp after_its_calls(%{turn: %{looks?: true, goes_on?: false} = turn} = state) do
    case OnlyWords.what_now(turn, state.rooms) do
      {:looks, kinds} ->
        closed = Turn.close(%{turn | content: without_words(turn.content)})
        look(%{state | turn: closed}, kinds, turn.text)

      _it_is_there ->
        close(state, turn)
    end
  end

  defp after_its_calls(%{turn: turn} = state), do: close(state, turn)

  defp close(state, turn), do: go_on(%{state | turn: Turn.close(turn)})

  # By voice, Claude goes on only when it has to see what came of a call, and when somebody still listens.
  defp go_on(%{medium: :voice, turn: turn, listener: listener} = state)
       when listener == nil or not turn.goes_on?,
       do: end_aloud(state, turn.messages)

  defp go_on(state),
    do: if(Turn.more?(state.turn), do: ask_claude(state), else: trouble(state, :too_much))

  defp check(state, %{act: :wrong, why: why} = call), do: done(state, call, {:wrong, why})
  defp check(state, %{act: :look, room: nil} = call), do: done(state, call, {:rooms, state.rooms})

  defp check(state, %{act: :look, room: %{id: id}} = call),
    do: done(state, call, {:room, room(state, id)})

  defp check(state, %{act: :weather} = call), do: ask_home_assistant(state, call)

  defp check(state, call) do
    case Turn.count(state.turn, call) do
      {:error, limit} -> done(state, call, limit)
      {:ok, turn} -> begin_call(%{state | turn: turn}, call)
    end
  end

  # By voice, that comes after all the rest.
  defp begin_call(%{medium: :voice} = state, %{act: :search} = call),
    do: done(state, call, :search_comes)

  defp begin_call(state, call) do
    refused = Turn.refused(state.turn, call)

    cond do
      refused != nil -> done(state, call, refused)
      not Call.asks?(call, state.turn.person) -> carry_out(state, call)
      no_answer?(state, call) -> done(state, call, {:refused, why_not(state, call, :no_answer)})
      true -> ask_person(state, call)
    end
  end

  # Nothing goes out for such a call, so a yes to it would change nothing.
  defp no_answer?(state, %{act: :push, room: room, tile: tile}),
    do: match?(%{answering?: false}, tile(state, room.id, tile.id))

  defp no_answer?(state, %{act: :press, keys: [:power_on | _later_ones]} = call),
    do: match?({:cannot_turn_on, _names}, why_not(state, call, :no_answer))

  defp no_answer?(_state, _another_call), do: false

  defp why_not(state, call, reason), do: Call.why_not(call, reason, House.rooms(state.house))

  defp done(state, call, outcome),
    do: next(%{state | turn: Turn.result(state.turn, call, outcome, state.now.()), step: nil})

  ## The weather, the shopping list, the timers and the alarms

  # What the app itself looks for goes by the words of the person. After "Cancel all alarms", "Make it quiet here" is about no ring.
  defp about_a_ring(%{alarms: alarms}, plain?), do: [{:plain?, plain?} | alarms]

  # A call of the app itself, when Claude has no answer. `instead` is what the person hears when no alarm has just rung, and after what
  # comes of the call when one has. Claude hears nothing of it. Words that mean nothing to Claude are no plain wish for more sleep.
  defp ask_for_the_ring(%{turn: turn} = state, call, instead) do
    plain? = AfterARing.plain?(turn.said, turn.place)
    more = %{instead: instead, alarms: about_a_ring(state, plain?)}
    ask_home_assistant(state, call, more)
  end

  defp ask_home_assistant(state, call, more \\ %{}) do
    way = way(state)
    work = fn -> outcome(call, Map.merge(way, more)) end
    task = Task.Supervisor.async_nolink(Orac.Chat.Requests, work)
    asked = Map.merge(more, %{task: task, call: call})
    set_time(%{state | step: {:home_assistant, asked}}, :home_assistant)
  end

  # All that a process needs that asks for one of these. A look before the call itself (`timer_here?/1`) can take half of its time.
  defp way(%{timing: timing} = state) do
    state
    |> Map.take([:ask, :intent, :alarms, :heard_by])
    |> Map.merge(%{person: person(state), patience: div(timing.home_assistant, 2)})
  end

  # An alarm wants to know who that is.
  defp person(%{turn: %{person: {_medium, room}} = turn, heard_by: heard_by, rooms: rooms}) do
    device = if heard_by, do: heard_by.device
    names = Map.new(rooms, &{&1.id, &1.name})
    %{device: device, room: room, rooms: names, siri?: turn.siri?}
  end

  defp outcome(%{act: :weather}, %{ask: ask}), do: {:weather, Weather.read(ask)}

  # "Five more minutes" can also be for the alarm that has just rung.
  defp outcome(%{act: :timer, timer: %{do: :add, name: nil} = wish}, way) do
    if Alarms.rang_here?(way.person, way.alarms) and not timer_here?(way),
      do: {:alarm, Alarms.ring_again(wish.seconds, way.person, way.alarms)},
      else: {:timer, Timers.carry_out(wish, way.heard_by, way.intent)}
  end

  defp outcome(%{act: :timer, timer: wish}, %{intent: intent, heard_by: heard_by}),
    do: {:timer, Timers.carry_out(wish, heard_by, intent)}

  # Words that nobody understands count only where the alarm rang.
  defp outcome(%{act: :alarm} = call, %{instead: :silence} = way) do
    if Alarms.rang_here?(way.person, way.alarms),
      do: outcome(call, Map.delete(way, :instead)),
      else: {:alarm, {:error, :nothing_rang}}
  end

  defp outcome(%{act: :alarm, alarm: wish}, %{person: person, alarms: alarms}),
    do: {:alarm, Alarms.carry_out(wish, person, alarms)}

  defp outcome(%{act: :list, add: [], take_off: []}, %{ask: ask}),
    do: {:list, ShoppingList.read(ask)}

  defp outcome(%{act: :list, add: add, take_off: take_off}, %{ask: ask}) do
    case ShoppingList.change(add, take_off, ask) do
      {:ok, change} -> {:listed, change}
      nothing_changed -> {:list, nothing_changed}
    end
  end

  # When Home Assistant does not say it in time, the alarm rings again. One ring too many is better than one too few.
  defp timer_here?(%{heard_by: heard_by, intent: intent, patience: patience}) do
    look = Task.async(fn -> Timers.here?(heard_by, intent) end)

    case Task.yield(look, patience) || Task.shutdown(look, :brutal_kill) do
      {:ok, here?} -> here?
      nil -> false
    end
  end

  defp no_answer(%{act: :weather}), do: {:weather, {:error, :no_answer}}

  defp no_answer(%{act: :list, add: add, take_off: take_off}),
    do: {:list, ShoppingList.no_answer(add, take_off)}

  defp no_answer(%{act: :timer, timer: wish}), do: {:timer, Timers.no_answer(wish)}
  defp no_answer(%{act: :alarm, alarm: wish}), do: {:alarm, Alarms.no_answer(wish)}

  defp home_assistant_says(
         %{step: {:home_assistant, %{instead: instead, call: call}}, turn: turn} = state,
         {:alarm, result} = outcome
       ) do
    rung? = Alarms.about_a_ring?(result)
    did = if rung?, do: turn.did ++ [{call, outcome}], else: turn.did

    state =
      %{state | turn: %{turn | did: did}} |> stop_time(:home_assistant) |> show_change(outcome)

    case instead do
      {:trouble, reason, history} -> say_trouble(state, reason, history)
      {:looks, _kinds, _question} when rung? -> end_aloud(state, Turn.break_off(turn))
      {:looks, _kinds, _question} -> look_now(state, instead)
      :silence when rung? -> end_aloud(state, turn.before)
      :silence -> say_nothing(state)
    end
  end

  # Now the call has all that the question needs. A question before that named no other room, so a yes to that one does not count.
  defp home_assistant_says(
         %{step: {:home_assistant, %{call: call}}} = state,
         {:alarm, {:elsewhere, alarms, wish}}
       ) do
    call = %{call | alarm: wish, elsewhere: alarms, yes?: false}
    state = stop_time(state, :home_assistant)
    next(%{state | turn: Turn.later(state.turn, call), step: nil})
  end

  defp home_assistant_says(%{step: {:home_assistant, %{call: call}}} = state, outcome),
    do: state |> stop_time(:home_assistant) |> show_change(outcome) |> done(call, outcome)

  # What came on the list has a line, and so has what went off it.
  defp show_change(state, {:listed, change}) do
    for {text, result} <- Words.listed(change), reduce: state do
      state -> add_line(state, did(text, nil, nil, result))
    end
  end

  # Each alarm that has changed has one too.
  defp show_change(state, {:alarm, result}) do
    for {room, text} <- AlarmWords.lines(result), reduce: state do
      state -> add_line(state, did(text, room, AlarmWords.name(), :ok))
    end
  end

  defp show_change(state, _nothing_changed), do: state

  ## The web

  # What Claude wants to ask the web comes last. When the person's own words ask for a search, nobody has to ask them.
  defp end_aloud(%{turn: %{questions: []}} = state, history),
    do: speak(state, {:end, {:says, ""}, history})

  defp end_aloud(%{listener: nil} = state, _history),
    do: end_turn(state, Turn.searched(state.turn, :no_answer).messages)

  defp end_aloud(%{turn: %{may_search?: true}} = state, _history), do: search_aloud(state)
  defp end_aloud(state, _history), do: speak(state, :offer)

  defp search_aloud(state), do: search(state, Turn.question(state.turn), %{})

  # `about` has the call and the line that wait for the answer. By voice, nothing does but the person.
  defp search(%{medium: medium, claude: claude} = state, question, about) do
    {chat, ref, moment} = {self(), make_ref(), moment(state)}
    tell = fn _piece -> send(chat, {:searching, ref}) end
    work = fn -> Search.ask(question, medium, moment, claude, tell) end
    task = Task.Supervisor.async_nolink(Orac.Chat.Requests, work)

    %{state | step: {:search, Map.merge(about, %{task: task, ref: ref})}}
    |> set_time(:search)
    |> wait_for_the_web()
  end

  defp wait_for_the_web(%{medium: :page} = state), do: state
  defp wait_for_the_web(state), do: set_time(state, :search_silence)

  defp search_is_over(state), do: state |> stop_time(:search) |> stop_time(:search_silence)

  defp end_search(%{step: {:search, %{call: call, line: line}}} = state, found) do
    result = if match?({:ok, _answer}, found), do: :ok, else: :failed

    state
    |> search_is_over()
    |> change_line(line, result: result)
    |> done(call, {:searched, found})
  end

  defp end_search(state, {:ok, answer} = found) do
    words = Search.aloud(answer)
    state = state |> search_is_over() |> end_offer({:searched, found}, {:says, words})
    %{state | from_the_web: {state.history, words}}
  end

  defp end_search(state, {:error, reason} = trouble) do
    state
    |> search_is_over()
    |> end_offer({:searched, trouble}, {:trouble, Words.no_search(reason)})
  end

  defp end_offer(%{turn: turn} = state, outcome, answer),
    do: state |> reply(answer) |> end_turn(Turn.searched(turn, outcome).messages)

  ## The question before something goes off

  # Nobody is there any more who could say yes.
  defp ask_person(%{medium: :voice, listener: nil} = state, call),
    do: done(state, call, :no_answer)

  defp ask_person(state, call) do
    {calls, turn} = Turn.together(state.turn, call)
    speak(%{state | turn: turn}, {:ask, calls})
  end

  defp open_question(state, calls) do
    {lines, state} =
      Enum.map_reduce(calls, state, fn call, state ->
        state = add_line(state, Words.ask(call, state.rooms, state.now.()))
        {newest(state), state}
      end)

    off? = Enum.any?(calls, &Call.off?(&1, state.rooms))
    question = %{calls: calls, lines: lines, off?: off?}
    set_time(%{state | step: {:question, question}}, :question)
  end

  defp answered(%{step: {:question, %{calls: calls, lines: lines}}} = state, answer) do
    state = state |> stop_time(:question) |> change_lines(lines, answer: answer)

    turn =
      case answer do
        :yes -> Turn.confirm(state.turn, calls)
        :no -> Turn.refuse(state.turn, calls, :said_no, state.now.())
      end

    next(%{state | turn: turn, step: nil})
  end

  # Nothing goes off by a question that nobody answered.
  defp drop_question(%{medium: :voice} = state, why), do: leave(state, why)

  defp drop_question(%{step: {:question, %{calls: [call], lines: lines}}} = state, why) do
    state = state |> stop_time(:question) |> change_lines(lines, answer: :dropped)

    if why == :no_answer,
      do: next(%{state | turn: Turn.refuse(state.turn, [call], why, state.now.()), step: nil}),
      else: done(state, call, why)
  end

  # The next message of the person comes behind the results of all calls that were there.
  defp leave(%{step: {:question, %{calls: calls, lines: lines}}} = state, why) do
    state = state |> stop_time(:question) |> change_lines(lines, answer: :dropped)
    leave_turn(state, Turn.results(state.turn, calls, why, state.now.()), why)
  end

  defp leave(%{step: {:press, press}} = state, why) do
    {state, pressed} = stop_press(state, press, why)
    leave_turn(state, Turn.result(state.turn, press.call, pressed, state.now.()), why)
  end

  # A change of the shopping list, of a timer or of an alarm can be done by then, so nobody knows what is there.
  defp leave(%{step: {:home_assistant, %{call: call}}} = state, why) do
    stop_request(state)
    outcome = if call.act in [:list, :timer, :alarm], do: no_answer(call), else: why
    state = stop_time(state, :home_assistant)
    leave_turn(state, Turn.result(state.turn, call, outcome, state.now.()), why)
  end

  defp leave(%{step: {:search, %{call: call, line: line}}} = state, why) do
    stop_request(state)
    state = state |> search_is_over() |> change_line(line, result: :failed)
    leave_turn(state, Turn.result(state.turn, call, why, state.now.()), why)
  end

  defp leave(%{step: :offer} = state, why),
    do: state |> stop_time(:question) |> end_turn(Turn.searched(state.turn, why).messages)

  # Only a person who stops it gets here. What Claude has written so far is its answer then.
  defp leave(%{step: {:claude, %{line: line}}} = state, _why) do
    stop_request(state)
    words = for %{id: ^line, text: text} <- state.lines, into: "", do: text
    turn = Turn.finish(state.turn, [%{"type" => "text", "text" => String.trim_trailing(words)}])
    state |> wait_no_more() |> end_turn(turn.messages)
  end

  defp leave(state, _nothing_waits), do: state

  defp leave_turn(state, turn, why) do
    turn = turn |> Turn.leave(why, state.now.()) |> Turn.close() |> Turn.searched(why)
    end_turn(state, turn.messages)
  end

  # What waited for a change of the rooms. A question can stay open at a page for a minute, and the room goes off meanwhile.
  defp look_again(%{medium: :page, step: {:question, %{off?: false, calls: [call]}}} = state) do
    if Call.way_in_question(call) == :off and Call.off?(call, state.rooms),
      do: drop_question(state, :went_off),
      else: state
  end

  defp look_again(%{step: {:settle, next}} = state) do
    if Aloud.waits?(state.turn.did, state.rooms),
      do: state,
      else: state |> stop_time(:settle) |> say_aloud(next)
  end

  defp look_again(%{step: {:press, press}, times: %{key_comes: _waits}} = state),
    do: press(state, press)

  defp look_again(state), do: state

  ## Pushes and presses

  defp carry_out(state, %{act: act} = call) when act in [:list, :alarm],
    do: ask_home_assistant(state, call)

  # A page cannot ring.
  defp carry_out(%{heard_by: nil} = state, %{act: :timer} = call),
    do: done(state, call, {:wrong, "Timers work by voice only."})

  defp carry_out(state, %{act: :timer} = call), do: ask_home_assistant(state, call)

  defp carry_out(state, %{act: :search, question: question} = call) do
    state = add_line(state, %{kind: :searched, text: question, result: :doing})
    search(state, question, %{call: call, line: newest(state)})
  end

  # The house can want a yes that it did not want a moment ago, eg because a person has changed a file.
  defp carry_out(state, %{act: :push, room: room, tile: tile} = call) do
    push = if call.yes?, do: &House.confirm_push/3, else: &House.push/3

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
        done(state, call, {:refused, why_not(state, call, reason)})
    end
  end

  defp carry_out(state, %{act: :press} = call) do
    press(state, %{
      call: call,
      tap: if(call.yes?, do: &House.confirm_tap/3, else: &House.tap/3),
      left: call.keys,
      taken: 0,
      out: [],
      line: nil,
      level: Call.level(call, state.rooms)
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
        why = why_not(state, call, reason)

        if Call.comes?(call, why, state.rooms) and can_wait?(state),
          do: wait_for_key(state, press),
          else: end_press(state, press, {:refused, why})
    end
  end

  # The first key that goes out, or that has to wait, brings the line.
  defp show_press(state, %{line: nil} = press) do
    state = add_line(state, did(press.call))
    show_press(state, %{press | line: newest(state)})
  end

  defp show_press(state, press), do: {%{state | step: {:press, press}}, press}

  # What comes behind this key can need somebody who listens.
  defp can_wait?(%{medium: :page}), do: true
  defp can_wait?(state), do: not Turn.more_to_hear?(state.turn)

  # Who speaks does not listen for half a minute. So the answer comes now, and the key later.
  defp wait_for_key(state, press) do
    {state, _press} = show_press(state, press)
    state = if state.listener, do: answer_early(state), else: state
    if is_map_key(state.times, :key_comes), do: state, else: set_time(state, :key_comes)
  end

  # A lamp that they have asked for beside it says in a moment that it is on. As before each other answer, that has its time.
  defp answer_early(%{times: times} = state) do
    cond do
      not Aloud.waits?(state.turn.did, state.rooms) -> say_early(state)
      is_map_key(times, :settle) -> state
      true -> set_time(state, :settle)
    end
  end

  defp say_early(state), do: state |> stop_time(:settle) |> reply({:says, ""})

  defp tapped(state, press, ref, :taken) do
    case %{press | taken: press.taken + 1, out: List.delete(press.out, ref)} do
      %{left: [], out: []} = press -> end_press(state, press, :all)
      press -> %{state | step: {:press, press}}
    end
  end

  defp tapped(state, press, _ref, not_taken), do: end_press(state, press, not_taken)

  defp end_press(state, press, ending) do
    {state, pressed} = stop_press(state, press, ending)
    done(state, press.call, pressed)
  end

  # Ends the keys of a call, and gives what became of it.
  defp stop_press(state, press, ending) do
    pressed = %{taken: press.taken, of: length(press.call.keys), end: ending, level: press.level}
    result = if ending == :all, do: :ok, else: :failed

    state =
      [:next_key, :key_comes, :taken, :settle]
      |> Enum.reduce(state, &stop_time(&2, &1))
      |> change_line(press.line, result: result)

    {state, {:pressed, pressed}}
  end

  # A push is done when its tile is on, also the one for off. A tile with no state has nothing to wait for.
  defp follow_pushes(state) do
    for %{kind: :did, result: :doing, id: line} <- state.lines,
        push = state.pushes[line],
        result = pushed(tile_state(state, push.room, push.tile)),
        reduce: state do
      state -> change_line(state, line, [{:result, result} | silent(state, push, result)])
    end
  end

  # What the line does not name already.
  defp silent(state, %{room: room_id, tile: tile_id}, :failed) do
    case tile(state, room_id, tile_id) do
      nil ->
        []

      %{silent: silent, cannot_turn_on: names, hidden: hidden} ->
        silent = silent -- [room(state, room_id).name]
        [silent: silent, cannot_turn_on: names, hidden: hidden]
    end
  end

  defp silent(_state, _push, :ok), do: []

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
    case tile(state, room_id, tile_id) do
      nil -> :failed
      tile -> tile.state
    end
  end

  defp tile(state, room_id, tile_id),
    do: Enum.find(room(state, room_id).tiles, &(&1.id == tile_id))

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

  defp change_lines(state, ids, changes),
    do: Enum.reduce(ids, state, &change_line(&2, &1, changes))

  defp did(call), do: did(Call.text(call), call.room.name, name(call.device), :doing)

  defp did(text, room, device, result) do
    %{
      kind: :did,
      text: text,
      room: room,
      device: device,
      result: result,
      silent: [],
      cannot_turn_on: [],
      hidden: []
    }
  end

  defp name(nil), do: nil
  defp name(device), do: device.name

  # Each answer of Claude has a line of its own. It begins with the first word.
  defp write(%{step: {:claude, %{line: nil} = asked}} = state, piece) do
    case String.trim_leading(piece) do
      "" ->
        state

      text ->
        %{turn: turn} = state
        state = add_line(state, %{kind: :claude, text: text, sources: turn.sources})
        asked = %{asked | line: newest(state)}
        %{state | turn: %{turn | sources: []}, step: {:claude, asked}}
    end
  end

  defp write(%{step: {:claude, %{line: id}}} = state, piece) do
    %{text: text} = Enum.find(state.lines, &(&1.id == id))
    change_line(state, id, text: text <> piece)
  end

  ## What the page sees

  defp state_of(%{step: nil}), do: :ready
  defp state_of(%{step: {:question, _question}}), do: :asking
  defp state_of(%{step: :offer}), do: :asking
  defp state_of(_state), do: :thinking

  defp asking?(state), do: state_of(state) == :asking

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

  defp used(state) do
    {_now, _before} =
      Registry.update_value(Orac.Chat.Registry, state.id, fn _before ->
        System.monotonic_time()
      end)

    set_time(state, :forget)
  end

  defp time_over(:forget, state), do: {:stop, :normal, tell(state, %Chat{})}

  defp time_over(:quiet, state) do
    if state.lines == state.shown.lines,
      do: {:noreply, state},
      else: {:noreply, show_soon(state)}
  end

  defp time_over(name, state), do: {:noreply, name |> over(state) |> show()}

  defp over(name, state) when name in [:silence, :answer] do
    Logger.warning("Claude did not answer in time")
    stop_request(state)
    state |> wait_no_more() |> trouble(:no_internet)
  end

  defp over(:home_assistant, %{step: {:ring, _look}} = state) do
    Logger.warning("Nobody could say in time whether an alarm had just rung")
    stop_request(state)
    after_the_look(state, :not_known)
  end

  defp over(:home_assistant, %{step: {:home_assistant, %{call: call}}} = state) do
    Logger.warning("Home Assistant did not answer in time about the #{subject(call)}")
    stop_request(state)
    home_assistant_says(state, no_answer(call))
  end

  defp over(name, state) when name in [:search, :search_silence] do
    Logger.warning("The search of the web did not end in time")
    stop_request(state)
    end_search(state, {:error, :other})
  end

  defp over(:question, state), do: drop_question(state, :no_answer)
  defp over(:settle, %{step: {:settle, next}} = state), do: say_aloud(state, next)
  defp over(:settle, %{step: {:press, _press}} = state), do: say_early(state)
  defp over(:next_key, %{step: {:press, press}} = state), do: press(state, press)

  defp over(:key_comes, %{step: {:press, press}} = state),
    do: end_press(state, press, :never_came)

  defp over(:taken, %{step: {:press, press}} = state), do: end_press(state, press, :silence)

  defp subject(%{act: :weather}), do: "weather"
  defp subject(%{act: :list}), do: "shopping list"
  defp subject(%{act: :timer}), do: "timers"
  defp subject(%{act: :alarm}), do: "alarms"

  # The process that waits for Claude, for Home Assistant, or for the web.
  defp stop_request(%{step: {_waits_for, %{task: task}}}), do: Task.shutdown(task, :brutal_kill)
  defp stop_request(_state), do: nil
end
