defmodule Orac.Chat.Aloud do
  @moduledoc """
  What Orac itself says aloud about the calls that it did for Claude.

  So nobody waits for one more answer of Claude, and a person hears the names of the page, eg `"Reading Lamp on."` After a
  key for the sound, a pause or a channel, Orac says nothing: the person hears or sees what it did.

  - A name can be one thing or several, eg `Blankets`. So there is no "is" and no "are" for a thing.
  - Things of which the same is true share a sentence, eg `"Ceiling and Reading Lamp off."`
  - The room comes with a name only when the person needs it: when the same went to several rooms, eg
    `"Lights off in Kitchen and Loft."`, or when it went to another room and the house has more than one with that name. When nobody
    knows where the person is, an activity says its room too, eg `"Watch TV is starting in Living Room."`
  """

  alias Orac.Chat.{AlarmWords, Call, Prompt, TimerWords, Turn, Words}
  alias Orac.House.{Key, Room}

  @typedoc """
  The calls that are over, each with what became of it. `:not_done` is one that the app never began, because the person took their
  sentence back (`Orac.Chat.TakenBack`).
  """
  @type did :: [{Call.t(), Prompt.outcome() | :not_done}]

  @power Key.power()

  @doc """
  Whether Orac can say itself what came of a call. When it cannot, Claude has to go on. It asked for something, or it can try
  another way, or it says why this does not work.
  """
  @spec knows?(Prompt.outcome()) :: boolean()
  # It says that nobody knows.
  def knows?({:list, {:error, :perhaps_not_changed}}), do: true

  def knows?({kind, _what_claude_asked_for})
      when kind in [:rooms, :room, :weather, :list, :wrong],
      do: false

  # Claude looks for what the person meant.
  def knows?({:listed, %{not_there: [_ | _]}}), do: false
  def knows?({kind, {:not_there, _others}}) when kind in [:timer, :alarm], do: false
  def knows?({:limit, _keys, _most}), do: false
  def knows?(:wants_a_key), do: false
  def knows?({:refused, {:cannot_turn_on, _names}}), do: true
  def knows?({:refused, reason}), do: reason == :no_answer
  def knows?({:pressed, %{end: {:refused, _reason} = refused}}), do: knows?(refused)
  def knows?(_it_is_over), do: true

  @doc """
  What Orac asks at the end of all, when it can be more than one timer, alarm, room or day. The next sentence of the person is the
  answer.
  """
  @spec questions(did()) :: [String.t()]
  def questions(did), do: of_timers_and_alarms(did, &which?/1)

  @doc "Whether an outcome is such a question."
  @spec asks?(Prompt.outcome()) :: boolean()
  def asks?({kind, result}) when kind in [:timer, :alarm], do: which?(result)
  def asks?(_outcome), do: false

  @doc """
  All that a person who listens hears at once: first the sentences of the app (`by_the_app`), then what Claude says, and then `words`, eg
  the trouble or what the web says.

  A question comes last, because the voice device listens after it (`:asks`). The next sentence of the person can be a yes or a no to a
  question in `words`, so that one is the last of all. The others are still open then, and the person hears them once more at the end.
  """
  @spec answer(said, by_the_app :: [String.t()], Turn.t()) :: said
        when said: {:says | :asks | :trouble, words :: String.t()}
  def answer({kind, words}, by_the_app, turn) do
    {kind, words} = with_questions(kind, words, turn)
    {kind, (by_the_app ++ [turn.text | words]) |> Enum.reject(&(&1 == "")) |> Enum.join(" ")}
  end

  defp with_questions(:asks, words, turn), do: {:asks, questions(turn.did) ++ [words]}

  defp with_questions(kind, words, turn) do
    case questions(turn.heard ++ turn.did) do
      [] -> {kind, [words]}
      questions -> {:asks, [words | questions]}
    end
  end

  @doc """
  Whether one of these things has not said yet that it is on or off. Only then Orac knows whether the push worked, and until
  when the thing stays on.
  """
  @spec waits?(did(), [Room.t()]) :: boolean()
  def waits?(did, rooms) do
    Enum.any?(did, fn {call, outcome} ->
      match?({:pressed, %{end: :all}}, outcome) and Enum.any?(call.keys, &(&1 in @power)) and
        match?(%{state: :changing}, Call.device_now(call, rooms))
    end)
  end

  @doc """
  The sentences about these calls. `rooms` are the rooms as they are now, `here` is the room of the person, or `nil`, and
  `now` is the time by the clock of the house.
  """
  @spec sentences(did(), [Room.t()], here :: String.t() | nil, now :: NaiveDateTime.t()) :: [
          String.t()
        ]
  def sentences(did, rooms, here, now) do
    facts = for {call, outcome} <- did, fact = fact(call, outcome, rooms, now), do: fact

    shared =
      facts
      |> without_members()
      |> alike(&{&1.is, &1.until, &1.name})
      |> Enum.map(fn [fact | _] = same -> Map.put(fact, :where, where(same, rooms, here)) end)
      |> alike(&{&1.is, &1.until, &1.where})
      |> Enum.map(fn [fact | _] = same ->
        sentence(fact, for(%{name: name} <- same, do: name))
      end)

    after_no(for({call, outcome} <- did, said_no?(outcome), do: call), rooms) ++
      shared ++
      on_the_list(did) ++
      of_timers_and_alarms(did, &(not which?(&1)))
  end

  # What Claude has read, it tells itself.
  defp of_timers_and_alarms(did, these?) do
    for {kind, words} <- [timer: &TimerWords.sentences/1, alarm: &AlarmWords.sentences/1],
        results = results(did, kind, these?),
        sentence <- words.(results),
        do: sentence
  end

  defp results(did, kind, these?) do
    for {call, {^kind, result}} <- did, these?.(result) and not Call.reads?(call), do: result
  end

  defp which?({question, _these}),
    do: question in [:which, :which_room, :which_days, :for_good]

  defp which?({:only_these_days, _alarm, _each}), do: true
  defp which?(_an_answer), do: false

  # What became of the shopping list, also by several calls.
  defp on_the_list(did) do
    all = fn what -> for {_call, {:listed, change}} <- did, name <- change[what], do: name end

    listed =
      for {[_ | _] = names, before, behind} <- [
            {all.(:added), "Added", " to the list"},
            {all.(:taken_off), "Took", " off the list"},
            {all.(:there) -- all.(:added), "On the list already:", ""},
            {all.(:failed), "The list did not take", ""}
          ],
          do: "#{before} #{Words.names(names)}#{behind}."

    not_known =
      for {_call, {:list, {:error, :perhaps_not_changed}}} <- did,
          uniq: true,
          do: Words.perhaps_not_listed()

    listed ++ not_known
  end

  # The lamps of a room that stays on are in it too.
  defp said_no?({:held_back, _asked, why}), do: said_no?(why)
  defp said_no?(outcome), do: outcome == :said_no

  # One question brought them all.
  defp after_no([], _rooms), do: []

  defp after_no([call | _] = calls, rooms) do
    off? = Enum.all?(calls, &Call.off?(&1, rooms))
    [Words.after_no(Call.way_in_question(call), off?) <> "."]
  end

  # ---- What is true after a call

  # A part of an activity did not answer or cannot come on, and nothing else of it is on its way.
  defp fact(call, {:pushed, state}, rooms, now) when state in [:off, :failed],
    do: fact(call, {:refused, Call.why_not(call, :no_answer, rooms)}, rooms, now)

  # The person can hear a name that Claude never gets.
  defp fact(call, {:refused, {:cannot_turn_on, names}}, _rooms, _now),
    do: fact(call, :cannot_turn_on, names |> Enum.map(&in_full/1) |> Words.join())

  defp fact(call, {:pressed, %{end: {:refused, {:cannot_turn_on, _names}} = why}}, rooms, now),
    do: fact(call, why, rooms, now)

  # An activity has a sentence of its own, because it takes an "is".
  defp fact(call, {:pushed, state}, _rooms, _now) do
    cond do
      Call.room_off?(call) -> fact(call, {:room, "off"}, call.room.name)
      state == :on -> fact(call, {call.tile.name, "is on"}, call.tile.name)
      true -> fact(call, {call.tile.name, "is starting"}, call.tile.name)
    end
  end

  defp fact(%{device: %{} = device} = call, {:pressed, %{end: :all}}, rooms, now) do
    device = Call.device_now(call, rooms) || device
    key = List.last(Enum.filter(call.keys, &(&1 in @power)))

    case if(key && says_so?(call.device), do: device.state) do
      # It can still do it.
      :changing -> fact(call, :no_answer_yet, device.name)
      state when state in [:failed, :no_answer] -> fact(call, :no_answer, device.name)
      _it_did_it_or_nobody_knows -> on_or_off(call, word(key, device.state), device, now)
    end
  end

  defp fact(call, {:pressed, %{end: {:not_taken, {:hidden, name}}} = pressed}, rooms, now),
    do: fact(call, {:pressed, %{pressed | end: {:not_taken, name}}}, rooms, now)

  # In a group, it can be one of its things. Then nobody knows here in which room that one is.
  defp fact(call, {:pressed, %{end: {:not_taken, name}}}, _rooms, _now) do
    is = if says_so?(call.device), do: :no_answer, else: :not_taken
    fact = fact(call, is, name || name(call))
    if fact.name == name(call), do: fact, else: %{fact | room: nil}
  end

  defp fact(call, {:pressed, %{end: ending}}, _rooms, _now)
       when ending in [:silence, {:refused, :no_answer}],
       do: fact(call, :no_answer, name(call))

  defp fact(call, {:refused, :no_answer}, rooms, _now),
    do: fact(call, :no_answer, silent(call, rooms))

  defp fact(_call, _it_needs_no_words, _rooms, _now), do: nil

  defp on_or_off(_call, nil, _device, _now), do: nil

  defp on_or_off(call, word, device, now) do
    call
    |> fact({:thing, word}, device.name)
    |> Map.merge(%{members: device.members, until: until(word, device.off_at, now)})
  end

  defp fact(call, is, name) do
    id = if call.device, do: call.device.id
    %{is: is, name: name, room: call.room, id: id, members: [], until: nil}
  end

  defp in_full({:hidden, name}), do: name
  defp in_full(name), do: name

  # An activity can turn several rooms off, and only one of them does not answer.
  defp silent(%{act: :push} = call, rooms) do
    case Call.tile_now(call, rooms) do
      %{silent: [_ | _] = names} -> Words.join(names)
      _it_answers_again_or_is_gone -> name(call)
    end
  end

  defp silent(call, _rooms), do: name(call)

  defp name(%{device: nil, room: room}), do: room.name
  defp name(%{device: device}), do: device.name

  # A light, a plug and a group say whether they are on. A TV, a player and a speaker do not.
  defp says_so?(device), do: match?(%{state: state} when state not in [nil, :no_answer], device)

  # Nobody knows what the one key for on and off did to a TV.
  defp word(:power_on, _state), do: "on"
  defp word(:power_off, _state), do: "off"
  defp word(:power, state) when state in [:on, :off], do: to_string(state)
  defp word(_nobody_knows_or_another_key, _state), do: nil

  defp until("on", %NaiveDateTime{} = off_at, now),
    do: if(Words.soon?(off_at, now), do: Words.until(off_at, now))

  defp until(_word, _never, _now), do: nil

  # ---- One sentence for things of which the same is true

  # A group says it for all that is in it.
  defp without_members(facts) do
    in_groups = for %{is: is, members: members} <- facts, id <- members, do: {is, id}
    Enum.reject(facts, &({&1.is, &1.id} in in_groups))
  end

  # Those with the same answer together, in the order of the first ones.
  defp alike(facts, answer) do
    together = Enum.group_by(facts, answer)
    for one <- facts |> Enum.map(answer) |> Enum.uniq(), do: together[one]
  end

  # The rooms that a person has to hear with a name.
  defp where([%{room: nil} | _], _rooms, _here), do: []
  defp where([%{is: {:room, _off}} | _], _rooms, _here), do: []

  defp where([%{name: name, is: is} | _] = same, rooms, here) do
    case Enum.uniq_by(for(%{room: room} <- same, do: room), & &1.id) do
      [%{id: ^here}] ->
        []

      [room] ->
        somewhere? = here == nil and match?({"" <> _activity, _is}, is) and not room.house?
        if somewhere? or Enum.count(rooms, &has?(&1, name)) > 1, do: [room.name], else: []

      several ->
        for room <- several, do: room.name
    end
  end

  defp has?(room, name), do: Enum.any?(room.tiles ++ room.devices, &(&1.name == name))

  defp sentence(%{is: :no_answer, where: where}, names),
    do: "No answer from #{list(names)}#{in_rooms(where)}."

  defp sentence(%{is: :cannot_turn_on, where: where}, names),
    do: Words.cannot_turn_on([list(names) <> in_rooms(where)])

  defp sentence(%{is: :no_answer_yet, where: where}, names),
    do: "No answer from #{list(names)}#{in_rooms(where)} yet."

  defp sentence(%{is: :not_taken, where: where}, names),
    do: "#{list(names)}#{in_rooms(where)} did not take that."

  defp sentence(%{is: {_what, word}, where: where, until: until}, names),
    do: "#{list(names)} #{word}#{in_rooms(where)}#{if until, do: ", #{until}"}."

  defp list(names), do: Words.join(names)

  defp in_rooms([]), do: ""
  defp in_rooms(rooms), do: " in #{Words.join(rooms)}"
end
