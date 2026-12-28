defmodule Orac.Chat.Turn do
  @moduledoc """
  One message of the person, and all that Claude does about it.

  Claude can answer with calls of its tools. The app does them, and Claude answers again. This module keeps what goes
  to Claude in the shape that its API wants:

  - The conversation only grows. Each answer goes back as it came. Only an empty text and a thought at its end stay out,
    because the API does not take these back.
  - The results of all calls of an answer go back together, in the order of the calls, whatever the app did first.

  It also counts. So one message of the person cannot run on for ever, press key after key, or make a room very loud.

  A person who speaks hears what was done, in one answer or with a question of the app. Until then, this module keeps it.

  It also marks each call of an answer, for the question whether it needs a yes (`Orac.Chat.Call.asks?/2`): whether Claude has
  read the words of a stranger before it, whether the person's own words order it (`Orac.Chat.Order`), and whether they say which room it
  is for. And when these words want a key, eg for a pause, a push goes back to Claude once.
  """

  alias Orac.Alarms.Spoken
  alias Orac.Chat.{AfterARing, Aloud, Call, Order, Prompt, Search, Sentence}
  alias Orac.Chat.Order.Where
  alias Orac.House.{Room, State}
  alias Orac.Timers

  @most_answers 8
  @most_keys 30
  @most_searches 2
  @most_things 100
  @most_timers 10

  # In seconds. Who sleeps on after a ring does not sleep for another night.
  @sleeps_on 6 * 3_600

  # As many as one long press on the page gives.
  @most_louder State.repeats(:volume_up) + 1

  @enforce_keys [:before, :person, :messages]
  defstruct [
    :before,
    :person,
    :messages,
    :said,
    :said_at,
    :orders,
    :rang?,
    :answer_before,
    place: :first,
    siri?: false,
    own_words?: true,
    said_before: [],
    said_no: [],
    after_search?: false,
    has_read?: false,
    has_read_a_name?: false,
    on_the_list: [],
    content: [],
    calls: [],
    called: [],
    results: %{},
    note: [],
    did: [],
    heard: [],
    text: "",
    goes_on?: false,
    only_for_the_rest?: false,
    owes?: false,
    sent_back?: false,
    looks?: false,
    may_search?: false,
    sources: [],
    questions: [],
    searched?: false,
    answers: 0,
    keys: 0,
    louder: 0,
    searches: 0,
    things: 0,
    timers: 0
  ]

  @typedoc """
  - `before`: the conversation before this message.
  - `person`: who said it, and in which room.
  - `messages`: the conversation as it goes to Claude.
  - `said`: the words of the person, and `said_at` is when that was, by the clock of the house. `said_before` has their messages before
    this one, in the same conversation. `answer_before` is what they heard last in it, or `nil`.
  - `siri?`: whether Siri has brought these words. `own_words?` is whether they are the wish of the person for sure. Siri writes them
    itself, so after it has heard words of a stranger from Orac, that is not so (`Orac.Voice.Siri`).
  - `orders`: what these words order, and what Claude has done of it. It is `nil` until somebody has to know that.
  - `said_no`: the calls that have got a no before this message, and for which it still counts (`said_no/1`).
  - `after_search?`: whether an answer before them was from the web.
  - `has_read?`: whether Claude has read words of other people in this conversation: the title of what plays, or the shopping list.
    `on_the_list` has the things that it has read there. `has_read_a_name?` is the same for the name of a timer that this person has not
    said.
  - `rang?`: whether an alarm had just rung beside the person when they said that. It is `nil` as long as nobody has to know it. `place`
    is where their words stand behind the last ones of Orac (`Orac.Chat.AfterARing.place/2`).
  - `content`: the answer whose calls the app does now, with the `calls` that wait, and the `results` that are there. A `note` of the app
    goes behind them. `called` has all calls of the message so far.
  - `did`: what became of each call since the person last heard of it. `heard` has what they have heard before that.
  - `text`: what Claude said in its last answer, if the person has not heard it. It is empty when that has no words.
  - `goes_on?`: whether Claude has to see the results of this answer. Without that, the app can say itself what came of them.
  - `only_for_the_rest?`: whether it goes on only because its last call was for all alarms or all timers (`Orac.Chat.Call.takes_all?/1`).
    Claude has not said that there is more to answer, but something of the sentence can be missing.
  - `owes?`: whether Claude has read the forecast and has said nothing since. Only Claude can say what it means for the person.
  - `sent_back?`: whether an answer went back to Claude, because it had a call as words, or only words where it needed a call.
  - `looks?`: whether the app looks after these calls which alarms or timers are set (`look/5`), when the words of Claude can still be
    wrong then.
  - `may_search?`: whether the person's own words ask for a search of the web (`Orac.Chat.Reply.wants_a_search?/1`).
  - `searched?`: whether Claude has got words of the web for this message. `sources` are their pages, until a line of Claude has
    them.
  - `questions`: what the app asks the web when Claude is done. That is so only for a person who speaks.
  - `answers`, `keys`, `louder`, `searches`, `things`, `timers`: how many answers with calls, keys, presses for louder, questions to
    the web, things for the shopping list and calls about timers and alarms this message had so far.
  """
  @type t :: %__MODULE__{
          before: [map()],
          person: Call.person(),
          messages: [map()],
          said: String.t() | nil,
          said_at: NaiveDateTime.t() | nil,
          siri?: boolean(),
          own_words?: boolean(),
          orders: [Order.t()] | nil,
          said_before: [String.t()],
          answer_before: String.t() | nil,
          said_no: [Call.t()],
          after_search?: boolean(),
          has_read?: boolean(),
          has_read_a_name?: boolean(),
          on_the_list: [String.t()],
          rang?: boolean() | nil,
          place: AfterARing.place(),
          content: [map()],
          calls: [Call.t()],
          called: [Call.t()],
          results: %{String.t() => map()},
          note: [map()],
          did: Aloud.did(),
          heard: Aloud.did(),
          text: String.t(),
          goes_on?: boolean(),
          only_for_the_rest?: boolean(),
          owes?: boolean(),
          sent_back?: boolean(),
          looks?: boolean(),
          may_search?: boolean(),
          sources: [Search.source()],
          questions: [String.t()],
          searched?: boolean(),
          answers: non_neg_integer(),
          keys: non_neg_integer(),
          louder: non_neg_integer(),
          searches: non_neg_integer(),
          things: non_neg_integer(),
          timers: non_neg_integer()
        }

  @doc "Begins a turn: what was said before, and the message of this person."
  @spec new([map()], Call.person(), [map()]) :: t()
  def new(before, person, content) do
    messages = before ++ [%{role: "user", content: content}]
    %__MODULE__{before: before, person: person, messages: messages}
  end

  @doc "Takes in an answer that has calls."
  @spec take(t(), [map()], [Room.t()]) :: t()
  def take(turn, content, rooms) do
    turn = with_orders(turn, rooms)
    calls = for %{"type" => "tool_use"} = block <- content, do: Call.read(block, rooms)
    in_rooms = for room <- rooms, do: room.name
    {calls, orders} = Enum.map_reduce(calls, turn.orders, &led(&1, &2, turn, in_rooms))

    calls =
      calls
      |> guessed(turn, rooms)
      |> Enum.map(&Order.to_watch(orders, &1))
      |> Call.on_their_days(turn.called, turn.said, turn.said_at)
      |> Call.until_then(until(turn))

    written? = written_call?(content)
    text = if written?, do: "", else: text(content, turn)
    owes? = turn.owes? and text == ""

    # An early call often says that there is more to answer, and means the next call. So only the word of the last one counts.
    last = List.last(calls)
    more? = owes? or last.more?
    all? = Call.takes_all?(last)
    # It has to see what it reads, and why a call was wrong, whatever it says.
    sees? = Enum.any?(calls, &(&1.act == :wrong or Call.reads?(&1)))
    calls = calls |> Enum.map(&%{&1 | more?: more? or all?}) |> with_what_it_reads()

    %{
      turn
      | orders: orders,
        content: content,
        calls: Call.in_order(calls, turn.person),
        called: turn.called ++ calls,
        results: %{},
        note: [],
        text: text,
        goes_on?: written? or more? or all? or sees?,
        only_for_the_rest?: all? and not (written? or more?),
        looks?: false,
        owes?: owes?,
        answers: turn.answers + 1
    }
  end

  # On a page, everybody sees what starts. And by voice, Claude knows the room of nearly each person.
  defp guessed(calls, %{person: {:voice, nil}, said: "" <> said} = turn, rooms) do
    talk = %{said: said, heard: turn.answer_before, before: turn.said_before}
    Where.guessed(calls, talk, rooms)
  end

  defp guessed(calls, _turn, _rooms), do: calls

  # Who writes on a page is awake, and sees for which half of the day Claude takes their words.
  defp until(%{person: {:page, _room_id}}), do: []
  defp until(%{said: nil}), do: []

  defp until(turn),
    do: AfterARing.until(turn.said, turn.place, List.wrap(turn.answer_before) ++ turn.said_before)

  # After the forecast, Claude goes on in any case. Then it tells of the alarms too, and the app does not.
  defp with_what_it_reads(calls) do
    if Enum.any?(calls, &Call.reads?/1), do: Enum.map(calls, &read_the_list/1), else: calls
  end

  defp read_the_list(%{act: :alarm, alarm: %{do: :list}} = call), do: %{call | more?: true}
  defp read_the_list(call), do: call

  @doc "The same turn with what the person's own words order."
  @spec with_orders(t(), [Room.t()]) :: t()
  def with_orders(%{orders: nil, said: nil} = turn, _rooms), do: %{turn | orders: []}

  def with_orders(%{orders: nil, person: {_medium, here}} = turn, rooms),
    do: %{turn | orders: Order.read(turn.said, rooms, here, turn.said_at)}

  def with_orders(turn, _rooms), do: turn

  # What Claude has read can be the wish of a stranger, and it can lead Claude. Only the person's own words show that they want a call
  # themselves. After a search in the same message, they do not count either, because those words asked for the search.
  defp led(call, orders, turn, rooms) do
    {order, orders} = Order.take(orders, call)
    speaks? = match?({:voice, _room_id}, turn.person)
    order = order || if(speaks?, do: Order.in_any_words(call, turn.said || ""))
    ordered? = order != nil and turn.own_words?

    # Who can give a timer its name can also stop it, so that name holds back no change of a timer. The answer to "Which one: the Pasta
    # timer, or the Rice timer?" gets no second question.
    has_read? = turn.has_read? or (turn.has_read_a_name? and call.act != :timer)

    named? =
      if orders == [], do: named?(call, turn.said, rooms), else: Order.for_later?(orders, call)

    call = if ordered? and (turn.after_search? or has_read?), do: order, else: call

    call = %{
      call
      | after_search?: turn.searched? or (turn.after_search? and not ordered?),
        after_reading?: has_read? and not ordered?,
        unnamed?: not (ordered? or (named? and turn.own_words?)),
        wants_a_key?: wants_a_key?(call, turn),
        siri?: turn.siri?,
        from_the_list?: call.act == :search and from_the_list?(call.question, turn)
    }

    after_a_no? = Enum.any?(turn.said_no, &Call.holds_back?(&1, call))
    {%{call | after_a_no?: after_a_no?}, orders}
  end

  defp from_the_list?(question, turn),
    do: Sentence.word_from?(question, turn.on_the_list, theirs(turn))

  # A person knows their own words, also when Claude reads them somewhere.
  defp theirs(turn), do: Enum.join([turn.said | turn.said_before], " ")

  # After "Pause the Apple TV", the smaller Claude can push the Off of the room, or the tile that is on already. When it calls for the
  # same push again, it has heard why nothing went out. So then the push goes out.
  defp wants_a_key?(%{act: :push, tile: %{id: id}} = call, %{said: "" <> said} = turn) do
    has_heard? = &match?({%{tile: %{id: ^id}}, :wants_a_key}, &1)
    Order.wants_a_key?(said, call) and not Enum.any?(turn.heard ++ turn.did, has_heard?)
  end

  defp wants_a_key?(_another_call, _turn), do: false

  # The name alone is enough only in words that the app cannot read as orders. In "Lamp off, radio on", the radio has its order.
  defp named?(_call, nil, _rooms), do: false
  defp named?(call, said, rooms), do: Order.names?(said, Call.names(call), rooms)

  @doc """
  Whether an answer has a call. Its `stop_reason` does not always say so, because the smaller Claude can end its turn with one.
  """
  @spec calls?([map()]) :: boolean()
  def calls?(content), do: Enum.any?(content, &(&1["type"] == "tool_use"))

  @doc """
  Whether a call stands in the words of an answer, eg `"[press_keys: home/living-room/apple-tv, pause]"`, or
  `"[alarm: set, 07:00]"`.

  The smaller Claude can write that when a sentence asks for a button and for something else. It presses no button and sets no
  alarm, and nobody must hear such words.
  """
  @spec written_call?([map()]) :: boolean()
  def written_call?(content) do
    # Most of these names are everyday words, so they count only in brackets.
    names = Enum.map_join(Prompt.tools(:voice), "|", & &1.name)
    call = ~r/push_tile|press_keys|\bhome\/[\w-]+\/|[\[{<][^\]}>]*\b(#{names})\b/i
    Enum.any?(content, &((&1["text"] || "") =~ call))
  end

  @doc "Whether Claude has called for a change of an alarm or a timer in this turn."
  @spec changed_a_ring?(t()) :: boolean()
  def changed_a_ring?(turn),
    do: Enum.any?(turn.called, &(&1.act in [:alarm, :timer] and Call.out_of_sight?(&1)))

  @doc """
  Whether Claude has called for something that can be this wish of a person who has just heard an alarm (`Orac.Chat.AfterARing`).

  Who wants to sleep on needs something that rings within some hours. "Set an alarm for eight tonight, and let me sleep a bit longer" is
  for two things, and so is a timer for the roast beside such a wish. But an alarm that Claude turns off can be the one that has just rung,
  and the person hears that.
  """
  @spec called_for?(t(), wish :: :snooze | :stop) :: boolean()
  def called_for?(turn, :stop), do: changed_a_ring?(turn)
  def called_for?(turn, :snooze), do: Enum.any?(turn.called, &lets_sleep?(&1, turn.said_at))

  # What has a name is for something else, except eg a "Nap".
  defp lets_sleep?(%{act: :timer, timer: %{do: what, name: name, seconds: seconds}}, _now),
    do:
      what in [:start, :add, :change_to] and seconds <= @sleeps_on and
        (name == nil or AfterARing.wish(name) == :snooze)

  # They want to sleep until then, however far away that is.
  defp lets_sleep?(%{act: :alarm, alarm: %{until: [_ | _]}}, _now), do: true

  defp lets_sleep?(%{act: :alarm, alarm: %{do: what, each: []} = wish}, now)
       when what in [:set, :change],
       do: Spoken.within?(wish, @sleeps_on, now)

  defp lets_sleep?(%{act: :alarm, alarm: %{do: what, day: day, each: []} = wish}, _now)
       when day in [nil, :today],
       do: what in [:snooze, :stop] or (what in [:cancel, :cancel_all] and wish.time == nil)

  defp lets_sleep?(_another_call, _now), do: false

  @doc "Puts a note of the app in front of the words of the person."
  @spec tell(t(), note :: [map()]) :: t()
  def tell(turn, note) do
    {%{content: content} = message, before} = List.pop_at(turn.messages, -1)
    {words, others} = List.pop_at(content, -1)
    %{turn | messages: before ++ [%{message | content: others ++ note ++ [words]}]}
  end

  @doc """
  Sends the last answer back to Claude, with a note of the app that says why. With calls in it, the note goes behind their results.
  """
  @spec send_back(t(), note :: [map()]) :: t()
  def send_back(%{calls: [_ | _]} = turn, note),
    do: %{
      turn
      | text: "",
        goes_on?: true,
        only_for_the_rest?: false,
        note: note,
        sent_back?: true
    }

  def send_back(turn, note) do
    messages = turn.messages ++ [%{role: "user", content: note}]
    %{turn | text: "", messages: messages, sent_back?: true}
  end

  @doc """
  The turn as it is when an answer with calls has not gone back to Claude (`send_back/2`). So it has the words beside the calls again, and
  Claude goes on only for a result that it has to see.
  """
  @spec not_sent_back(t()) :: t()
  def not_sent_back(turn) do
    text = text(turn.content, turn)
    sees? = Enum.any?(turn.did, fn {_call, outcome} -> not Aloud.knows?(outcome) end)
    %{turn | text: text, note: [], sent_back?: false, goes_on?: sees?}
  end

  @doc """
  The turn in which the app looks itself which alarms or timers are set, because the last words of Claude can be wrong. Nobody hears
  these, except what Claude asks (`question`). The look stands in the conversation like a call of Claude, so Claude knows what the person
  has heard. With it, the turn ends.

  `times` are the ones at which something has to ring for the person (`t:Orac.Alarms.wish/0`).
  """
  @spec look(t(), [:alarm | :timer, ...], [Order.Alarm.time()], question :: String.t(), [Room.t()]) ::
          t()
  def look(turn, kinds, times, question, rooms) do
    asks = if question == "", do: [], else: [%{"type" => "text", "text" => question}]
    looks = for {kind, number} <- Enum.with_index(kinds), do: look(kind, turn, number)
    # Nobody waits for more words of Claude, also when it has read the forecast.
    turn = take(%{turn | owes?: false}, asks ++ looks, rooms)

    %{
      turn
      | calls: Enum.map(turn.calls, &for_these_times(&1, times)),
        goes_on?: false,
        only_for_the_rest?: false,
        # The most calls for one message are for Claude.
        timers: 0
    }
  end

  defp look(kind, turn, number) do
    what = if kind == :alarm, do: "list", else: "time_left"

    %{
      "type" => "tool_use",
      "id" => "look_#{length(turn.messages)}_#{number}",
      "name" => to_string(kind),
      "input" => %{"do" => what, "more_to_answer" => false}
    }
  end

  defp for_these_times(%{act: :alarm} = call, times), do: put_in(call.alarm.times, times)
  defp for_these_times(%{act: :timer} = call, _times), do: put_in(call.timer.do, :list)

  # A dash alone is no word. With that, Claude says that nobody spoke to it. The smaller Claude, which answers a voice, sometimes
  # writes the reason beside the dash. Nobody must hear that one. But Siri hears no film: a person has spoken to it, so the words in front
  # of such a dash are their answer.
  defp text(content, %{person: {medium, _room_id}, siri?: siri?}) do
    text = for %{"type" => "text", "text" => text} <- content, into: "", do: text
    text = if siri?, do: String.replace(text, ~r/\n\s*[-–—]\s*\z/u, ""), else: text

    if text =~ ~r/[\p{L}\p{N}]/u and not (medium == :voice and dash?(text)),
      do: String.trim(text),
      else: ""
  end

  # It stands on a line of its own, or at the beginning. In a list, more lines have one.
  defp dash?(text) do
    alone? = text =~ ~r/^\s*[-–—]\s*$/mu
    first? = text =~ ~r/\A\s*[-–—]\s/u
    list? = text =~ ~r/\A\s*[-–—]\s.*^\s*[-–—]\s/msu
    alone? or (first? and not list?)
  end

  @doc "The next call to do."
  @spec next(t()) :: {Call.t(), t()} | :none
  def next(%{calls: []}), do: :none
  def next(%{calls: [call | calls]} = turn), do: {call, %{turn | calls: calls}}

  @doc """
  The calls that one question can be about, with this one first. The others still wait.

  Nobody wants to hear a question for each room after "Turn everything off". So by voice, all rooms that can only go off
  after a yes come together. So do all plugs that the person has not named (`Orac.Chat.Call.plug_off?/1`).
  """
  @spec together(t(), Call.t()) :: {[Call.t()], t()}
  def together(%{person: {:page, _room_id}} = turn, call), do: {[call], turn}

  def together(turn, call) do
    only_off? = fn call, kind? -> kind?.(call) and Call.way_in_question(call) == :off end

    case Enum.find([&Call.room_off?/1, &Call.plug_off?/1], &only_off?.(call, &1)) do
      nil ->
        {[call], turn}

      kind? ->
        also? = &(only_off?.(&1, kind?) and Call.asks?(&1, turn.person))
        {same, others} = Enum.split_with(turn.calls, also?)
        {[call | same], %{turn | calls: others}}
    end
  end

  @doc """
  Puts a call for an alarm behind those that need no yes. The app has found out that this one does.

  Its question comes before the others. When a person does not answer the first one, they never hear the next one, and then nobody
  would tell them that their alarm is as it was.
  """
  @spec later(t(), Call.t()) :: t()
  def later(turn, call) do
    others? = &(Call.asks?(&1, turn.person) and &1.elsewhere == nil)
    {before, others} = Enum.split_while(turn.calls, &(not others?.(&1)))
    %{turn | calls: before ++ [call | others]}
  end

  @doc "Puts these calls in front again. The person said yes to them."
  @spec confirm(t(), [Call.t()]) :: t()
  def confirm(turn, calls),
    do: %{turn | calls: for(call <- calls, do: %{call | yes?: true}) ++ turn.calls}

  @doc """
  The person said no to these calls, or gave no answer. That counts also for what waits for the same answer, eg the lamps of a room that
  has to stay on (`Orac.Chat.Call.holds_back?/2`). Claude hears that nobody has asked about these.
  """
  @spec refuse(t(), [Call.t()], :said_no | :no_answer, now :: NaiveDateTime.t()) :: t()
  def refuse(turn, calls, why, now) do
    turn = results(turn, calls, why, now)
    {held_back, others} = Enum.split_with(turn.calls, &refused(turn, &1))

    for call <- held_back, reduce: %{turn | calls: others} do
      turn -> result(turn, call, refused(turn, call), now)
    end
  end

  @doc """
  The end that this call has already, or `nil`. In the same message, nobody asks again after a no, also when Claude calls for the lamps of
  the room only after it. And a push in place of a key goes back to Claude, so nobody hears a question about it.
  """
  @spec refused(t(), Call.t()) :: Prompt.outcome() | nil
  def refused(_turn, %{wants_a_key?: true, yes?: false}), do: :wants_a_key

  def refused(turn, call) do
    Enum.find_value(turn.heard ++ turn.did, fn {first, outcome} ->
      if no?(outcome) and Call.holds_back?(first, call), do: held_back(first, outcome)
    end)
  end

  # Nobody has asked about the first one either, when another no has held it back.
  defp held_back(_first, {:held_back, _asked, _why} = outcome), do: outcome
  defp held_back(first, why), do: {:held_back, first, why}

  @doc """
  The calls that have got a no, or no answer, and for which the next message can still be about it. After "Thanks", Claude can call for a
  lamp of the room once more, and nobody has said that it may go off by now. Then the person gets a question first. It ends when Orac has
  pushed or pressed something for them.
  """
  @spec said_no(t()) :: [Call.t()]
  def said_no(turn) do
    {no, others} = Enum.split_with(turn.heard ++ turn.did, fn {_call, why} -> no?(why) end)
    calls = for {call, _why} <- no, do: call
    if Enum.any?(others, &moves?/1), do: calls, else: calls ++ turn.said_no
  end

  defp no?({:held_back, _asked, _why}), do: true
  defp no?(outcome), do: outcome in [:said_no, :no_answer]
  defp moves?({_call, :wants_a_key}), do: false
  defp moves?({%{act: act}, _outcome}), do: act in [:push, :press]

  @doc """
  Whether the person has to hear something else after this call: a question about one that still waits, or what Claude says of
  something that it wants to see, eg the weather, or what the web says.
  """
  @spec more_to_hear?(t()) :: boolean()
  def more_to_hear?(turn) do
    turn.goes_on? or turn.questions != [] or
      Enum.any?(
        turn.calls,
        &(&1.act == :search or Call.reads?(&1) or Call.asks?(&1, turn.person))
      )
  end

  @doc """
  Counts the keys of a call, its things for the shopping list, a timer, an alarm, or a question to the web. Or it says that they are
  too many for one message.
  """
  @spec count(t(), Call.t()) :: {:ok, t()} | {:error, Prompt.outcome()}
  # It was counted before the question. What comes along with that one (`together/2`) only turns something off, so nobody counts it.
  def count(turn, %{yes?: yes?, elsewhere: elsewhere}) when yes? or elsewhere != nil,
    do: {:ok, turn}

  def count(%{searches: @most_searches}, %{act: :search}),
    do: {:error, {:limit, :search, @most_searches}}

  def count(turn, %{act: :search}), do: {:ok, %{turn | searches: turn.searches + 1}}

  def count(%{timers: @most_timers}, %{act: act}) when act in [:timer, :alarm],
    do: {:error, {:limit, :timers, @most_timers}}

  def count(turn, %{act: act}) when act in [:timer, :alarm],
    do: {:ok, %{turn | timers: turn.timers + 1}}

  def count(turn, %{act: :list, add: add, take_off: take_off}) do
    things = turn.things + length(add) + length(take_off)

    if things > @most_things,
      do: {:error, {:limit, :things, @most_things}},
      else: {:ok, %{turn | things: things}}
  end

  def count(turn, %{keys: keys}) do
    turn = %{
      turn
      | keys: turn.keys + length(keys),
        louder: turn.louder + Enum.count(keys, &(&1 == :volume_up))
    }

    cond do
      turn.keys > @most_keys -> {:error, {:limit, :all, @most_keys}}
      turn.louder > @most_louder -> {:error, {:limit, :volume_up, @most_louder}}
      true -> {:ok, turn}
    end
  end

  @doc "How the words of the person came."
  @spec way_in(t()) :: Prompt.way_in()
  def way_in(%{siri?: true}), do: :siri
  def way_in(%{person: {medium, _room_id}}), do: medium

  @doc "Keeps what became of a call. `now` is the time by the clock of the house."
  @spec result(t(), Call.t(), Prompt.outcome(), now :: NaiveDateTime.t()) :: t()
  def result(turn, call, outcome, now) do
    # The person answers a question of the app first. If Claude went on now, it could take the answer upon itself. What is still missing
    # of the sentence, it does after the answer.
    waits? = turn.only_for_the_rest? and Aloud.asks?(outcome)
    call = if waits?, do: %{call | more?: false}, else: call

    %{
      took(turn, call, outcome)
      | results: Map.put(turn.results, call.id, Prompt.result(call, outcome, way_in(turn), now)),
        did: turn.did ++ [{call, outcome}],
        goes_on?: (turn.goes_on? and not waits?) or not Aloud.knows?(outcome)
    }
  end

  defp took(turn, %{act: :weather}, _outcome), do: %{turn | owes?: true}

  # What a search brings besides its result.
  defp took(turn, _call, {:searched, {:ok, %{sources: sources}}}),
    do: %{turn | searched?: true, sources: Enum.uniq(turn.sources ++ sources)}

  defp took(turn, %{question: question}, :search_comes),
    do: %{turn | questions: turn.questions ++ [question]}

  # The words of other people. A list with nothing on it has none.
  defp took(turn, _call, {:room, %{devices: devices}}),
    do: %{turn | has_read?: turn.has_read? or Enum.any?(devices, &(&1.playing != nil))}

  defp took(turn, _call, {:list, {:ok, [_ | _] = things}}), do: has_read(turn, things)
  defp took(turn, _call, {:listed, %{still_on: [_ | _] = things}}), do: has_read(turn, things)

  # Somebody else can have given a timer its name.
  defp took(turn, _call, {:timer, result}) do
    new? = &(&1.called != nil and Sentence.word_from?(&1.called, [&1.called], theirs(turn)))
    %{turn | has_read_a_name?: turn.has_read_a_name? or Enum.any?(Timers.in_result(result), new?)}
  end

  defp took(turn, _call, _outcome), do: turn

  defp has_read(turn, things),
    do: %{turn | has_read?: true, on_the_list: Enum.uniq(turn.on_the_list ++ things)}

  @doc "The person has heard what was done, and what Claude said."
  @spec told(t()) :: t()
  def told(turn), do: %{turn | did: [], heard: turn.heard ++ turn.did, text: ""}

  @doc "Gives each of these calls the same end."
  @spec results(t(), [Call.t()], Prompt.outcome(), now :: NaiveDateTime.t()) :: t()
  def results(turn, calls, outcome, now),
    do: Enum.reduce(calls, turn, &result(&2, &1, outcome, now))

  @doc "Gives each call that still waits this same end."
  @spec leave(t(), Prompt.outcome(), now :: NaiveDateTime.t()) :: t()
  def leave(turn, outcome, now), do: results(%{turn | calls: []}, turn.calls, outcome, now)

  @doc "Puts the answer and the results of its calls into the conversation. Each call needs its result by then."
  @spec close(t()) :: t()
  def close(turn) do
    results =
      for %{"type" => "tool_use", "id" => id} <- turn.content, do: Map.fetch!(turn.results, id)

    answers = [answer(turn.content), %{role: "user", content: results ++ turn.note}]
    %{turn | messages: turn.messages ++ answers}
  end

  @doc "All that Claude wants to ask the web, as one question."
  @spec question(t()) :: String.t()
  def question(%{questions: questions}), do: Enum.join(questions, "\n")

  @doc """
  Puts into the conversation what came of the questions to the web, for a person who speaks. With no such question, nothing changes.
  """
  @spec searched(t(), Prompt.outcome()) :: t()
  def searched(%{questions: []} = turn, _outcome), do: turn

  def searched(turn, outcome) do
    note = Prompt.after_search(question(turn), outcome)
    %{turn | questions: [], messages: turn.messages ++ [note]}
  end

  @doc "Whether Claude can go on after its calls."
  @spec more?(t()) :: boolean()
  def more?(turn), do: turn.answers < @most_answers

  @doc "Takes in the last answer of the turn. It can have nothing in it to keep."
  @spec finish(t(), [map()]) :: t()
  def finish(turn, content) do
    turn = %{turn | text: text(content, turn)}

    case answer(content) do
      %{content: []} -> turn
      answer -> %{turn | messages: turn.messages ++ [answer]}
    end
  end

  @doc """
  The conversation after a turn that broke off.

  What the app did stays in it, so that Claude knows of it later. With nothing done, the message of the person goes
  too, and they can say it again.
  """
  @spec break_off(t()) :: [map()]
  def break_off(%{answers: 0} = turn), do: turn.before
  def break_off(turn), do: searched(turn, :no_answer).messages

  # The API can give two things that it does not take back: a text with nothing in it, and thinking at the end.
  defp answer(content) do
    content =
      content
      |> Enum.reject(&match?({"text", ""}, {&1["type"], String.trim(&1["text"] || "")}))
      |> Enum.reverse()
      |> Enum.drop_while(&(&1["type"] in ["thinking", "redacted_thinking"]))
      |> Enum.reverse()

    %{role: "assistant", content: content}
  end
end
