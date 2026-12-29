defmodule Orac.Chat.Words do
  @moduledoc """
  What a person gets to know about a chat with Claude, beside the words of Claude itself.

  The page shows these words, and the voice says them. So a person reads and hears the same Orac. Most of what only the voice
  says is in `Orac.Chat.Aloud`.

  A person talks to Orac. So a sentence names Claude only when the key, the credit or the connection of Claude needs something.
  """

  alias Orac.{Chat, Claude, ShoppingList}
  alias Orac.Chat.{AlarmWords, Call, ClockWords, TimerWords}
  alias Orac.Chat.Order.Alarm
  alias Orac.House.Room

  # Nobody wants to hear more names of the shopping list than that.
  @most_names 5

  @doc "Why no answer of Claude came, or not all of it."
  @spec trouble(Claude.trouble()) :: String.t()
  def trouble(:no_key), do: "Claude is not set up yet."
  def trouble(:no_money), do: "Claude has no credit left."
  def trouble(:limit), do: "Orac has done enough for today. All buttons still work."
  def trouble(:no_internet), do: "Claude cannot be reached."
  def trouble(:too_much), do: "Ask for one thing at a time."
  def trouble(:busy), do: "Orac is busy. Try again in a moment."
  def trouble(:other), do: "Orac could not answer that."

  @doc """
  What Siri says when no answer came in time (`Orac.Voice.Siri`). A lamp can be on by then, so this does not say that nothing was done.
  """
  @spec too_late() :: String.t()
  def too_late, do: "That took too long. Some of it may be done already."

  @doc "What it says after a yes to a question that is no longer open. Another yes can have come before this one."
  @spec no_question() :: String.t()
  def no_question, do: "That question is over, so your yes did nothing."

  @doc "What Orac says to somebody who waits for a word, when there is nothing to tell."
  @spec all_right() :: String.t()
  def all_right, do: "All right."

  @doc "These times of the clock, eg \"seven and half past eight\". `word` stands in front of the last one."
  @spec times([Alarm.time()], word :: String.t()) :: String.t()
  def times(times, word), do: join(for(time <- times, do: a_time(time)), word)

  # "Seven" can be in the morning and in the evening, so Orac says no half of the day then.
  defp a_time([minutes]), do: minutes |> clock() |> ClockWords.time_and_part()
  defp a_time([minutes | _the_other_half]), do: minutes |> clock() |> ClockWords.time()

  defp clock(minutes), do: Time.from_seconds_after_midnight(minutes * 60)

  @doc """
  What a person hears beside all that Orac has done, when a part of the sentence is missing. `question` is what Claude asks then, or `""`.
  """
  @spec not_all(question :: String.t()) :: String.t()
  def not_all(question), do: String.trim_trailing("Orac could not do all of that. " <> question)

  @doc "The same when Orac has done nothing of it."
  @spec not_that(question :: String.t()) :: String.t()
  def not_that(question), do: String.trim_trailing("Orac could not do that. " <> question)

  @doc "The question before Orac searches the web for a person who speaks."
  @spec offer() :: String.t()
  def offer, do: "Would you like me to search for an answer?"

  @doc "Why no answer came from the web."
  @spec no_search(Claude.trouble()) :: String.t()
  def no_search(reason) when reason in [:other, :too_much], do: "The search did not work."
  def no_search(reason), do: trouble(reason)

  @doc "The line that asks a person about this call. `question/1` has its words. `now` is what the clock of the house shows."
  @spec ask(Call.t(), [Room.t()], now :: NaiveDateTime.t()) :: Chat.line()
  def ask(%{act: :list} = call, rooms, now), do: ask_about(nil, wish(call, rooms, nil, now))

  def ask(%{act: :alarm} = call, rooms, now),
    do: ask_about(AlarmWords.name(), wish(call, rooms, nil, now))

  def ask(%{act: :timer} = call, rooms, now),
    do: ask_about(TimerWords.name(), wish(call, rooms, nil, now))

  # A person sees each word that goes out.
  def ask(%{act: :search, question: question}, _rooms, _now),
    do: ask_about("Web", "Search the web: " <> String.trim_trailing(question, "?"))

  def ask(%{room: room, device: device} = call, rooms, _now) do
    %{
      kind: :ask,
      room: room.name,
      device: device && device.name,
      goes_off: Call.goes_off(call),
      hidden: Call.hidden(call),
      text: Call.text(call),
      way: Call.way_in_question(call),
      on?: not Call.off?(call, rooms),
      answer: nil
    }
  end

  defp ask_about(device, text) do
    %{
      kind: :ask,
      room: nil,
      device: device,
      goes_off: [],
      hidden: [],
      text: text,
      way: nil,
      on?: true,
      answer: nil
    }
  end

  @doc """
  What a call is for that changes the shopping list, an alarm or a timer, or that turns one thing on or off, eg `"Put milk on the
  shopping list"`. The room `here` needs no name. `now` is what the clock of the house shows.
  """
  @spec wish(Call.t(), [Room.t()], here :: String.t() | nil, now :: NaiveDateTime.t()) ::
          String.t()
  def wish(%{act: :list, add: add, take_off: []}, _rooms, _here, _now),
    do: "Put #{join(add)} on the shopping list"

  def wish(%{act: :list, add: [], take_off: names}, _rooms, _here, _now),
    do: "Take #{join(names)} off the shopping list"

  def wish(%{act: :list, add: add, take_off: names}, _rooms, _here, _now),
    do: "Put #{join(add)} on the shopping list, and take #{join(names)} off"

  def wish(%{act: :alarm, alarm: wish, elsewhere: [_ | _] = alarms}, _rooms, _here, now),
    do: AlarmWords.wish_for(wish, alarms, now)

  def wish(%{act: :alarm, alarm: %{room: id} = wish}, rooms, here, now) do
    named = if id != here, do: Enum.find(rooms, &(&1.id == id))
    AlarmWords.wish(wish, named && named.name, now)
  end

  def wish(%{act: :timer, timer: wish}, _rooms, _here, _now), do: TimerWords.wish(wish)

  def wish(%{act: :press, device: %{name: name}, room: room} = call, _rooms, here, _now) do
    where = unless room.house? or room.id == here, do: " in #{room.name}"
    "Turn #{Call.way(call)} #{name}#{where}"
  end

  @doc """
  The question in a line of the kind `:ask`, eg `"Turn off Samsung TV in Kitchen?"` or `"Record on TV Box in Living Room?"`.
  Several lines are the Offs of several rooms or of several plugs, and they share a question.
  """
  @spec question(Chat.line() | [Chat.line(), ...]) :: String.t()
  def question([ask]), do: question(ask)

  def question([%{device: nil} | _more] = asks),
    do: "Turn off #{asks |> Enum.flat_map(&whole/1) |> join()}?"

  def question([_ | _] = asks), do: "Turn off #{by_room(asks)}?"
  def question(%{way: nil, goes_off: [_ | _] = names} = ask), do: "#{and_off(ask.text, names)}?"
  def question(%{way: nil, room: nil} = ask), do: "#{ask.text}?"
  def question(%{way: nil} = ask), do: "#{ask.text}#{on(ask)} in #{ask.room}?"
  def question(%{way: way, device: nil} = ask), do: "Turn #{way} #{ask |> whole() |> join()}?"
  def question(%{way: way} = ask), do: "Turn #{way} #{ask.device} in #{ask.room}?"

  @doc "What an activity does that starts something and turns something else off, eg `\"Start Party and turn off Kitchen\"`."
  @spec and_off(activity :: String.t(), names :: [String.t(), ...]) :: String.t()
  def and_off(activity, names), do: "Start #{activity} and turn off #{join(names)}"

  # Each room once, behind its things. Two rooms need a comma between them as soon as one has an "and" of its own.
  defp by_room(asks) do
    rooms =
      for room <- asks |> Enum.map(& &1.room) |> Enum.uniq(),
          do: "#{join(for %{room: ^room} = ask <- asks, do: ask.device)} in #{room}"

    if match?([_one, _another], rooms) and length(asks) > 2,
      do: Enum.join(rooms, ", and "),
      else: join(rooms)
  end

  # What goes off with a whole room, or with an activity.
  defp whole(%{goes_off: []} = ask), do: [ask.room]
  defp whole(%{goes_off: names}), do: names

  defp on(%{device: nil}), do: ""
  defp on(%{device: device}), do: " on #{device}"

  @doc """
  What came of a no. `way` is what a yes would have done (`Orac.Chat.Call.way_in_question/1`). `off?` is whether the app knows that the
  thing is off.
  """
  @spec after_no(way :: :on | :off | :stop | :cancel | nil, off? :: boolean()) :: String.t()
  def after_no(:off, false), do: "Left on"
  def after_no(:off, true), do: "Not turned off"
  def after_no(:on, true), do: "Left off"
  def after_no(:on, false), do: "Not turned on"
  def after_no(_another_way, _off?), do: "Not done"

  @doc """
  What a line is about: a whole room, or one device in it. For an activity that turns more off, it is all of that. A line with
  no room and no device is about the shopping list. An alarm stands there as a device, and its room can be unknown. So do a timer
  and the web, which have no room.
  """
  @spec place(Chat.line()) :: String.t()
  def place(%{room: nil, device: nil}), do: "Shopping list"
  def place(%{room: nil, device: device}), do: device
  def place(%{kind: :ask, way: :off, goes_off: [_ | _] = names}), do: join(names)
  def place(%{room: room, device: nil}), do: room
  def place(%{room: room, device: device}), do: "#{room}, #{device}"

  @doc "What the app says when nobody knows what came of a change of the shopping list."
  @spec perhaps_not_listed() :: String.t()
  def perhaps_not_listed, do: "The shopping list may not have changed."

  @doc "What became of the shopping list, eg `\"Added milk and eggs\"`, and whether that worked. A page has a line for each."
  @spec listed(ShoppingList.change()) :: [{String.t(), :ok | :failed}]
  def listed(%{added: added, taken_off: taken_off, failed: failed}) do
    for {[_ | _] = names, before, result} <- [
          {added, "Added ", :ok},
          {taken_off, "Took off ", :ok},
          {failed, "", :failed}
        ],
        do: {before <> join(names), result}
  end

  @doc """
  What a line of the kind `:did` says of a push or of keys that did not work. Of an activity, the most can have worked. Then
  it names the rest.
  """
  @spec did_not_work(Chat.line()) :: String.t()
  def did_not_work(%{cannot_turn_on: [_ | _] = names}), do: cannot_turn_on(names)
  def did_not_work(%{silent: []}), do: "That did not work."
  def did_not_work(%{silent: names}), do: "No answer from #{join(names)}."

  @doc """
  Why a TV, a player or a speaker stays off, eg `"Home Assistant cannot turn on Samsung TV."` The page of the room, the chat, the voice
  and Siri have the same words for it.
  """
  @spec cannot_turn_on([String.t(), ...]) :: String.t()
  def cannot_turn_on(names), do: "Home Assistant cannot turn on #{join(names)}."

  @doc """
  When a thing goes off by itself, eg `"until 22:15"`. A moment that is a day away or more has its day too, eg
  `"until Thu 22:15"`.
  """
  @spec until(NaiveDateTime.t(), now :: NaiveDateTime.t()) :: String.t()
  def until(off_at, now) do
    if soon?(off_at, now),
      do: Calendar.strftime(off_at, "until %H:%M"),
      else: Calendar.strftime(off_at, "until %a %H:%M")
  end

  @doc "Whether the hour alone says when that is, because it is less than a day away."
  @spec soon?(NaiveDateTime.t(), now :: NaiveDateTime.t()) :: boolean()
  def soon?(moment, now), do: NaiveDateTime.diff(moment, now, :day) < 1

  @doc "Some names in a row, each of them once, eg `\"Kitchen, Bedroom, and Loft\"`."
  @spec join([String.t(), ...], word :: String.t()) :: String.t()
  def join(names, word \\ "and"), do: names |> Enum.uniq() |> in_a_row(word)

  @doc "The same for the ear. Nobody wants to hear a long row, so that is only a number, eg `\"7 things\"`."
  @spec names([String.t(), ...]) :: String.t()
  def names(names) when length(names) > @most_names, do: "#{length(names)} things"
  def names(names), do: join(names)

  defp in_a_row([name], _word), do: name
  defp in_a_row([one, another], word), do: "#{one} #{word} #{another}"

  defp in_a_row(names, word) do
    {names, [last]} = Enum.split(names, -1)
    "#{Enum.join(names, ", ")}, #{word} #{last}"
  end
end
