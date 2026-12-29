defmodule Orac.Alarms do
  @moduledoc """
  Alarms that ring on a voice device, eg "Wake me at seven."

  Home Assistant has timers, and no alarms. So Orac keeps them itself, and `Orac.Alarms.Server` lets them ring. A phone cannot ring for
  Orac. So with no voice device in the house, there is no alarm.

  An alarm belongs to the device that heard the person, or to a room that they name. A person who sits at a page or speaks to a phone
  can set one too, for a room with a voice device.

  The person trusts it with their morning. So Orac says the time and the day back, and it says at once when the device does not answer,
  or when nobody would hear it.

  And a sentence changes only the days and the rooms that the person names. Each other day stays as it is, eg the weekdays after "Change
  my alarm to nine at the weekend", and so does an alarm in another room. When Orac cannot tell what becomes of these, it asks.

  This module only decides what becomes of the alarms. `Orac.Alarms.Spoken` finds the day and the time that the words mean,
  `Orac.Alarms.Exceptions` the days that are different, and `Orac.Alarms.Home` the alarms that the person can mean. Then this
  module gives a result, also when it needs an answer of the person, eg `{:which, alarms}`, and `Orac.Chat.AlarmWords` puts
  that into words.
  """

  alias Orac.Alarms.{Alarm, Day, Exceptions, Home, Ring, Server, Spoken}

  @typedoc """
  What the person wants.

  - `do`: `:set` one, `:list` them all, `:change` or `:cancel` one, or `:cancel_all`. For the one that has just rung, there are
    `:snooze`, to hear it once more a little later, and `:stop`. That one never takes away an alarm that is still to ring. A `:change`
    can be about it too, eg with "Make it half past seven". Then a new one rings, and an alarm that repeats stays for its other days.
  - `time`, `minutes`, `day` and `each` are as in `Orac.Alarms.Spoken`. They say when it rings, or which one it is. For one that
    repeats, a `day` is only this day, and `each` can be only some of its days, or `:all` of them. With neither, Orac asks which days the
    person means.
  - `only`: to change one to the days in `each` with no new time. With `true`, it rings on no others then, and with `false`, it rings on
    these too. With `nil`, the person has not said it.
  - `from`, `but`: for one that repeats, its first day, and the days on which it is different (`Orac.Alarms.Exceptions`). They come with
    `each`, or with `:cancel_all`, and never with a `day`. A first day also says that it goes on with no end.
  - `old_time`, `old_day`: to change one, the time that it has now, and the day when that is another one than `day`.
  - `room`: the id of the room that the person names.
  - `either_half?`: whether the one that is there can also ring in the other half of the day, because the person has only said "seven".
    Then its `time` or its `old_time` is one of two, and Orac asks when there is an alarm at both.
  - `until`: for a new one, when its time is the one until which the person wants to sleep. It has each time of the day that they can
    mean, eg eight in the morning and in the evening for "I don't have to be up until eight". Right after a ring, that is about the
    alarm that has rung. For each other wish, it is empty.
  - `times`: for a `:list`, the times of the clock at which something has to ring for this person, and for which nobody has set anything.
    Each one is in minutes since midnight, and it has one number for each half of the day that they can mean. With none, or when an alarm
    rings at each of them, they want to hear of all alarms.
  - `these`: the ids of alarms in other rooms, after a yes to a change of exactly these. Only the result `:elsewhere` gives them. Before
    that, it is `nil`.
  """
  @type wish :: %{
          do: :set | :list | :change | :cancel | :cancel_all | :snooze | :stop,
          time: Time.t() | nil,
          old_time: Time.t() | nil,
          day: Spoken.day() | nil,
          old_day: Spoken.day() | nil,
          each: [1..7] | :all,
          from: Spoken.day() | nil,
          but: [Exceptions.but()],
          only: boolean() | nil,
          minutes: pos_integer() | nil,
          room: String.t() | nil,
          either_half?: boolean(),
          until: [Time.t()],
          times: [[minute :: 0..1439, ...]],
          these: [id :: String.t(), ...] | nil
        }

  @typedoc """
  Who wants it: the device that heard them, if it has one in Home Assistant, and the id of the room that they are in, or whose page is
  open. `rooms` has the name of each room.

  `siri?` is whether Siri has brought their words. It can put a sentence in other words, and who says "Cancel my alarm" to a phone can
  mean one of the phone. So each alarm that goes away or gets another time is then one of `:elsewhere`, also when the words name its
  room.
  """
  @type person :: %{
          :device => String.t() | nil,
          :room => String.t() | nil,
          :rooms => %{(id :: String.t()) => name :: String.t()},
          optional(:siri?) => boolean()
        }

  @typedoc """
  An alarm as a person hears of it.

  - `rings`: when it rings next, by the clock of the house. `days` is in how many days that is, and 0 is today. For midnight, it is the
    day that ends then (`Orac.Alarms.Day`). `early?` is whether nobody can be sure now which day is "tomorrow"
    (`Orac.Alarms.Spoken.early?/1`).
  - `each`: the days of the week on which it repeats. `except` has the ones to come on which it does not ring, each as in so many days.
  - `room`: the name of its room, or `nil`. `here?` is whether the person can do without that name, because they speak to a voice device
    there. For one that is new or has changed, that is so only when the house has no voice device in another room.
  """
  @type shown :: %{
          rings: NaiveDateTime.t(),
          days: integer(),
          early?: boolean(),
          each: [1..7],
          except: [integer() | {:each, 1..7}],
          room: String.t() | nil,
          here?: boolean()
        }

  @typedoc """
  What came of a wish. Each alarm is as it is after that. When something has gone away, `next` is the one that rings next in that place,
  or `nil`. So a person hears at once when Orac took the wrong one.

  - `{:set, alarm, notes}`: with what a person has to know then.
  - `{:already, alarm, notes}`: this one rings at that time already.
  - `{:changed, alarm, before, notes}`: `before` is how it was.
  - `{:moved, alarm, other, days, notes}`: only some days of an alarm that repeats have another time now, or one of them has gone to another
    day. The `other` one is what is left of it. The day that it has lost is in so many `days`. With `nil`, it rings on all the days that
    it still has. The other one can also be one that rings once, on a day that the person did not name.
  - `{:alarms, alarms, notes}`: these are set. Where a voice device has a note, it comes with the first alarm there.
  - `{:none_for, times, alarms}`: no alarm of the house rings at any of these `times` of the wish. These are set where the person is.
  - `{:skipped, alarms, others, next}`: these do not ring on one day. Each one is here as it would have been on that day. The `others` still
    ring then. `{:no_alarm, alarms, others, next}` is the same, and nothing has changed, because it was so already.
  - `{:cancelled, alarms, next, elsewhere}`: `next` is the one that rings next there, else the next one of the person. With none of these,
    `elsewhere` says how many are still set in other rooms. Here, `except` has the days on which such an alarm still rings, because the
    person has said so. `{:each, 5}` is each Friday.
  - `{:snoozed, seconds, room, notes}`: it rings again after that time. The room is `nil` for somebody who speaks to its device.
  - `{:stopped, again?, next}`: it had just rung. `again?` is whether it would have rung once more.
  - `{:nothing_rings, alarms}`: these are still set there, because the person can mean one of these. Nothing has changed.
  - `{:rings_on, room, then}`: it still rings in this room, and only somebody at the device can stop it. After that, it does what it did
    before (`nil`), or it does not ring again (`:not_again`), or it rings again in so many seconds.
  - `{:perhaps_rings, room, then, alarms}`: the same, but nobody knows whether it still rings, because its device does not say it. These
    alarms are set there.
  - `{:which, alarms}`: it can be each of these. `{:which_room, names}`: there is a voice device in each of these. `{:which_days, alarm}`:
    this one repeats, and the person can mean only its next day. `{:only_these_days, alarm, each}`: it can get these days in the place of
    its own ones, or beside them. `{:for_good, alarms}`: these repeat and would go, except on some single days. The person can also mean
    only the days around these, eg with "No alarms this week, except on Friday".
  - `{:elsewhere, alarms, wish}`: that would change these, which are in other rooms, and the person has not named them. So they have to
    say yes first. `wish` is the one to carry out then. It is for exactly these alarms, and not for one that somebody sets meanwhile.
  - `{:not_there, alarms}`: none goes by those words, and these are set. `:none`: none is set at all.
  """
  @type result ::
          {:set, shown(), [note()]}
          | {:already, shown(), [note()]}
          | {:changed, shown(), before :: shown(), [note()]}
          | {:moved, shown(), other :: shown(), days :: integer() | nil, [note()]}
          | {:alarms, [shown(), ...], [{note(), shown()}]}
          | {:none_for, times :: [[0..1439, ...], ...], [shown()]}
          | {:skipped | :no_alarm, [shown(), ...], others :: [shown()], next :: shown() | nil}
          | {:cancelled, [shown(), ...], next :: shown() | nil, elsewhere :: non_neg_integer()}
          | {:snoozed, seconds :: pos_integer(), room :: String.t() | nil, [note()]}
          | {:stopped, again? :: boolean(), next :: shown() | nil}
          | {:nothing_rings, [shown(), ...]}
          | {:rings_on, room :: String.t() | nil, after_it()}
          | {:perhaps_rings, room :: String.t() | nil, after_it(), [shown()]}
          | {:which, [shown(), ...]}
          | {:which_room, [String.t(), ...]}
          | {:which_days, shown()}
          | {:only_these_days, shown(), [1..7, ...]}
          | {:for_good, [shown(), ...]}
          | {:elsewhere, [shown(), ...], wish()}
          | {:not_there, [shown(), ...]}
          | :none
          | {:error, trouble()}

  @type after_it :: nil | :not_again | (seconds :: pos_integer())

  @typedoc """
  - `:away`: the device does not answer now. `:gone`: Home Assistant does not have it any more.
  - `{:late, why}`: the alarm has not rung yet, because its device does not answer (`:away`), or because it could not (`:cannot`).
  - `:silent`: the volume of the device is 0, or it is muted. Orac turns its sound on for the ring.
  - `:other_zone`: Home Assistant has another time zone than Orac.
  - `{:others, alarms}`: these ring on the same day in that place.
  - `{:still, alarms}`: and these ring on a day on which the new one does not ring, or at another time. Each is here for each such day.
  - `{:one_now, alarm}`: another one was set for its time already, so the two are one now.
  - `{:instead, alarms}`: these ring on the days that the person has named beside the others, eg "but tomorrow at six".
  """
  @type note ::
          :away
          | :gone
          | {:late, :away | :cannot}
          | :silent
          | :other_zone
          | {:others, [shown(), ...]}
          | {:still, [shown(), ...]}
          | {:one_now, shown()}
          | {:instead, [shown(), ...]}

  @typedoc """
  - `:no_clock`: Orac does not know the time of the house (`Orac.Clock.known?/2`).
  - `:no_device`: the house has no voice device. `{:none_in, room}`: that room has none. `:no_rooms`: it has several, and none is in a
    room, so a person cannot say which one.
  - `{:cannot, room}`: the voice device there takes no timer. The room is `nil` when the person speaks to it.
  - `{:over, alarm}`: that time is over. Its `room` counts for nothing.
  - `{:too_far, days}`: the first day is more than so many days away.
  - `{:only_once, alarm}`: this one does not repeat, so it has no days that can be different.
  - `:nothing_rang`: no alarm has just rung there.
  - `:not_kept`: Orac cannot write it down, so nothing has changed. `:not_known`: Orac does not know yet what the house has.
  - `:no_answer`, `:perhaps_not_set`, `:perhaps_not_changed`: something hangs, so nobody knows what came of it.
  """
  @type trouble ::
          :no_clock
          | :no_device
          | {:none_in, String.t()}
          | :no_rooms
          | {:cannot, String.t() | nil}
          | {:over, shown()}
          | {:too_far, pos_integer()}
          | {:only_once, shown()}
          | :nothing_rang
          | :not_kept
          | :not_known
          | :no_answer
          | :perhaps_not_set
          | :perhaps_not_changed

  @doc """
  The alarms that are still set beside a new one, each with the new one in front. The person hears of them in the same answer, eg "The one
  for seven is still set".
  """
  @spec still_set(result()) :: [{new :: shown(), other :: shown()}]
  def still_set({:set, alarm, notes}) do
    for {kind, others} when kind in [:others, :still] <- notes,
        other <- others,
        do: {alarm, other}
  end

  def still_set({:changed, alarm, _before, notes}), do: still_set({:set, alarm, notes})
  def still_set({:moved, alarm, _other, _days, notes}), do: still_set({:set, alarm, notes})
  def still_set(_result), do: []

  # People mean this part of a day when they say "No alarm tomorrow".
  @a_morning ~T[09:00:00]

  # What an alarm clock gives, in minutes.
  @snooze 9

  defguardp has_exceptions(wish) when wish.from != nil or wish.but != []

  @doc "After how many minutes an alarm rings again when a person has not said it."
  @spec usual_snooze() :: pos_integer()
  def usual_snooze, do: @snooze

  @doc """
  Does what the person wants.

  - `:server`: the process that keeps the alarms.
  - `:devices`, `:ask`, `:zone`, `:clock?`: for a test. The first two are as for `Orac.Alarms.Server`. `:zone` gives the time zone of Home
    Assistant, or `nil`, and `:clock?` says whether Orac knows the time of the house.
  - `:plain?`: whether the person says plainly that they want more sleep. "Make it quiet here" does not. When they have taken all alarms
    away after a ring, it is as if none had rung then.
  """
  @spec carry_out(wish(), person(), keyword()) :: result()
  def carry_out(wish, person, opts \\ []) do
    home = Home.new(person, opts)
    result = do_it(wish, %{home | elsewhere: elsewhere(wish, home)})
    if wants_none?(wish, person), do: person |> Home.new(opts) |> Home.none_left()
    result
  end

  # Whether the person asks for no alarm at all where they are.
  defp wants_none?(%{do: :cancel_all, time: nil, day: nil, each: [], room: room}, person),
    do: room in [nil, person.room]

  defp wants_none?(_another_wish, _person), do: false

  @doc """
  The alarms that never rang, for a person to whom Orac says something now. These are the ones of their voice device or of their room, and
  each one whose device does not answer. Each one comes only once. `who` gives that person, and it runs only when there is one.

  The app says it itself, before its answer. It never speaks for that alone, because somebody can sleep there. And Claude does not hear
  of it.
  """
  @spec missed((-> person()), keyword()) :: [{shown(), Ring.why()}]
  def missed(who, opts \\ []) do
    server = Keyword.get(opts, :server, Server)

    if Enum.any?(Server.book(server).rings, fn {_key, ring} -> ring.missed != nil end) do
      home = Home.new(who.(), opts)
      missed = Home.missed(home)
      shown = for {alarm, why} <- missed, do: {Home.shown(alarm, home), why}
      Server.told(server, for({%{id: id}, _why} <- missed, do: id))
      shown
    else
      []
    end
  end

  # The person has said yes to these, or has named their room.
  defp elsewhere(%{these: [_ | _] = ids}, _home), do: ids
  defp elsewhere(_wish, %{person: %{siri?: true}}), do: []
  defp elsewhere(%{room: nil}, _home), do: []
  defp elsewhere(wish, home), do: wish |> Home.place(home) |> Home.in_place(home) |> ids()

  defp ids(alarms), do: for(%{id: id} <- alarms, do: id)

  @doc "Whether an alarm has just rung where this person is. The options are those of `carry_out/3`."
  @spec rang_here?(person(), keyword()) :: boolean()
  def rang_here?(person, opts \\ []) do
    home = Home.new(person, opts)
    Enum.any?(home.bells, &(&1.rang != nil and Home.here?(&1, home)))
  end

  @doc "Lets the one that has just rung ring again after so many seconds."
  @spec ring_again(seconds :: pos_integer(), person(), keyword()) :: result()
  def ring_again(seconds, person, opts \\ []),
    do: again(seconds, %{room: nil, these: nil}, Home.new(person, opts))

  @doc "What to say when nobody knows what came of it, because something hangs."
  @spec no_answer(wish()) :: {:error, trouble()}
  def no_answer(%{do: :list}), do: {:error, :no_answer}
  def no_answer(%{do: what}) when what in [:set, :snooze], do: {:error, :perhaps_not_set}
  def no_answer(_a_change), do: {:error, :perhaps_not_changed}

  @doc """
  Whether this result of a `:snooze` or a `:stop` is about an alarm that has rung, for somebody who hears only the app and no Claude.

  When no alarm has just rung, their words were for something else. A question of the app is not about one either, because nobody would hear
  the answer. A trouble is. Else they think that the alarm rings again.
  """
  @spec about_a_ring?(result()) :: boolean()
  def about_a_ring?(:none), do: false
  def about_a_ring?({:error, :nothing_rang}), do: false
  def about_a_ring?({:elsewhere, _alarms, _wish}), do: false

  def about_a_ring?({what, _alarms_or_names})
      when what in [:nothing_rings, :not_there, :which_room],
      do: false

  def about_a_ring?(_result), do: true

  # A clock that is hours away from the one on the wall wakes nobody at seven.
  defp do_it(%{do: what}, %{clock?: false}) when what in [:set, :change], do: {:error, :no_clock}

  # "I don't have to be up until ten" is about the one that has just rung, also when Claude wants a new one. So it is for the same day:
  # after a ring at nine in the evening, it is ten in the evening. What is to ring there before that time, eg a snooze, still does, because
  # it can be for somebody else who sleeps there.
  defp do_it(%{do: :set, until: [_ | _] = times} = wish, home) do
    wish = %{wish | until: []}

    with %{} = bell <- Home.bell(wish, home),
         true <- Home.here?(bell, home) and on_no_other_day?(wish, home),
         {day, time} <- Spoken.next_that_day(times, rang_at(bell, home), home) do
      do_it(%{wish | time: time, day: day}, home)
    else
      _it_is_like_any_new_one -> do_it(wish, home)
    end
  end

  defp do_it(%{do: :set} = wish, home) do
    with {:ok, rings} <- rings(wish, home),
         home = Home.look(home),
         {:ok, device} <- Home.device(wish.room, home),
         usual = %Alarm{rings: rings, device: device.device, room: device.room, since: home.now},
         {:ok, [new | _others] = news} <- plan(usual, wish, home) do
      case Enum.find(home.alarms, &Home.covers?(&1, new, home)) do
        nil -> for_its_parts(usual, wish, home) || set(news, device, wish, home)
        alarm -> set_already(alarm, wish, home)
      end
    end
  end

  defp do_it(%{do: :snooze} = wish, home) do
    minutes = wish.minutes || @snooze
    again(minutes * 60, %{wish | minutes: minutes}, home)
  end

  defp do_it(%{do: :stop}, %{alarms: [], bells: []}), do: :none

  defp do_it(%{do: :stop} = wish, home) do
    case Home.bell(wish, home) do
      nil -> nothing_to_stop(wish, Home.look(home))
      bell -> stop(bell, wish, home)
    end
  end

  # Right after a ring, a person means this one, or what they have set there since then. If Orac took away the one of the next morning,
  # they would oversleep.
  defp do_it(%{do: :cancel, time: nil, day: nil, each: []} = wish, home) do
    bell = Home.bell(wish, home)

    case {bell, since_the_ring(bell, home)} do
      {nil, []} -> cancel(wish, home)
      {%{soon: []}, [_ | _] = since} -> cancel(%{wish | these: ids(since)}, home)
      {bell, _again} -> stop(bell, wish, home)
    end
  end

  # Right after a ring, "Make it half past seven" is about this morning. If Orac changed the next day, the person would sleep on.
  defp do_it(%{do: :change} = wish, home) do
    bell = Home.bell(wish, home)
    since = since_the_ring(bell, home)

    case {new_time(since, bell, wish, home), rings_anew(bell, since, wish, home)} do
      {{alarms, wish}, _new} -> change_one_of(alarms, wish, home)
      {nil, %{} = new} -> new |> do_it(home) |> beside(that_repeats(bell, home), home)
      {nil, nil} when home.alarms == [] -> :none
      {nil, nil} -> wish |> to_change(home) |> change_one_of(wish, home)
    end
  end

  defp do_it(%{do: :list, times: [_ | _] = times} = wish, home) do
    rings_then? = fn time -> Enum.any?(home.alarms, &(minute(&1, home) in time)) end

    case Enum.reject(times, rings_then?) do
      [] ->
        do_it(%{wish | times: []}, home)

      none_then ->
        here = Enum.filter(home.alarms, &Home.here?(&1, home))
        {:none_for, none_then, Home.shown(here, home)}
    end
  end

  defp do_it(_the_others_need_one, %{alarms: []}), do: :none

  # One alarm says it for each other one on its device.
  defp do_it(%{do: :list}, home) do
    home = Home.look(home)

    notes =
      for alarm <- Enum.uniq_by(home.alarms, & &1.device),
          note <- Home.notes(alarm, home),
          do: {note, Home.shown(alarm, home)}

    {:alarms, Home.shown(home.alarms, home), notes}
  end

  defp do_it(%{do: :cancel} = wish, home), do: cancel(wish, home)

  defp do_it(%{do: :cancel_all, time: nil, each: [], day: day} = wish, home) do
    there = wish |> Home.place(home) |> Home.in_place(home)
    then = on_one_day(there, day, home)

    cond do
      there == [] -> {:not_there, Home.shown(home.alarms, home)}
      then == [] -> none_fits(wish, home)
      day == nil -> all_away(then, wish, home)
      true -> then |> skip(day, home) |> or_ask(then, wish, home)
    end
  end

  # "All my alarms for seven" can still be only one.
  defp do_it(%{do: :cancel_all} = wish, home), do: cancel(wish, home)

  defp minute(alarm, home) do
    time = Spoken.time(alarm, home)
    time.hour * 60 + time.minute
  end

  # One that does not repeat has no days to name.
  defp on_its_days(%{each: :all} = wish, %{rings: {:each, days, _time}}), do: %{wish | each: days}
  defp on_its_days(%{each: :all} = wish, _alarm), do: %{wish | each: []}
  defp on_its_days(wish, _alarm), do: wish

  # "Change my seven o'clock alarm to eight" can be about the one for seven in the evening. Then eight is in the evening too.
  defp in_its_half_of_the_day(%{time: time, old_time: old_time} = wish, alarm, home)
       when time != nil and old_time != nil do
    if Spoken.at?(alarm, old_time, home),
      do: wish,
      else: %{wish | time: Spoken.nearer(time, NaiveDateTime.to_time(Spoken.next(alarm, home)))}
  end

  defp in_its_half_of_the_day(wish, _alarm, _home), do: wish

  # `Orac.Alarms.Home.keep/3` has stopped it, because these are in other rooms.
  defp or_ask({:error, :elsewhere}, alarms, wish, home),
    do: {:elsewhere, Home.shown(alarms, home), %{wish | these: ids(alarms)}}

  defp or_ask(result, _alarms, _wish, _home), do: result

  # ---- A new one

  # The first one is the alarm itself, and the others ring on the days on which it is different.
  defp set([new | others] = news, device, wish, home) do
    with {:ok, notes} <- look_at(device, new, home),
         {:ok, put} <- Home.put(news, [], [], home) do
      notes = one_now(put) ++ notes ++ others(news, wish, put.home) ++ instead(others, home)
      {:set, with_room(new, home), notes}
    end
  end

  # The person has named the days that the new one leaves out. So the one that is there leaves them out too. Before the first day, it goes
  # on as it was, because nobody has said that it must not ring then.
  defp set_already(alarm, %{but: [_ | _]} = wish, home) do
    with {:ok, plan} <- plan(alarm, alarm, wish, home),
         do: replace(alarm, plan.new ++ plan.beside, wish, %{home | elsewhere: [alarm.id]})
  end

  defp set_already(alarm, _wish, home), do: already(alarm, home)

  # "Every day at seven, but not tomorrow" is also about the one that rings each weekday at seven. If that one stayed, it would ring
  # tomorrow. It is `nil` when there is none, or when the first day is too far away for one that is there.
  defp for_its_parts(usual, wish, home) when has_exceptions(wish) do
    parts =
      for %{rings: {:each, _days, _time}} = alarm <- home.alarms,
          Home.covers?(usual, alarm, home),
          do: alarm

    with [_ | _] <- parts,
         old = as_one(parts, home),
         {:ok, plan} <- plan(changed(old, usual, home), old, wish, home) do
      home = %{home | elsewhere: ids(parts)}
      replace(old, parts, plan.new ++ plan.beside, wish, home)
    else
      _none_or_too_far_away -> nil
    end
  end

  defp for_its_parts(_usual, _wish, _home), do: nil

  # One alarm that rings each time that one of these rings. They have the same time of the clock.
  defp as_one([%{rings: {:each, _days, time}} = first | _others] = alarms, home) do
    days = Enum.flat_map(alarms, fn %{rings: {:each, days, _time}} -> days end)
    rings? = fn date -> Enum.any?(alarms, &(Spoken.day_of(&1, date, home) != nil)) end
    out = alarms |> Enum.flat_map(& &1.except) |> Enum.uniq() |> Enum.reject(rings?)
    %{first | rings: {:each, days |> Enum.uniq() |> Enum.sort(), time}, except: out}
  end

  defp plan(new, wish, home) do
    with {:ok, plan} <- plan(new, nil, wish, home), do: {:ok, plan.new ++ plan.beside}
  end

  defp plan(new, old, wish, home) do
    with {:over, time} <- Exceptions.plan(new, old, wish, home),
         do: {:error, {:over, Home.shown(time, home)}}
  end

  defp instead([], _home), do: []
  defp instead(alarms, home), do: [instead: Home.shown(alarms, home)]

  defp rings(words, home) do
    with {:over, time} <- Spoken.rings(words, home),
         do: {:error, {:over, Home.shown(time, home)}}
  end

  # A device that keeps a list of its timers takes them. Each other one has to show that it can ring.
  defp look_at(%{device: id, room: room, timers: list} = device, new, home) do
    can? = Ring.away?(device, home.states) or is_map_key(home.states, list)

    case if(can?, do: :ok, else: Server.try_out(home.server, id)) do
      :ok -> {:ok, Home.notes(new, home)}
      {:error, :no_answer} -> {:ok, [:away | Home.notes(new, home) -- [:silent]]}
      {:error, :cannot} when id == home.person.device -> {:error, {:cannot, nil}}
      {:error, :cannot} -> {:error, {:cannot, Home.name(room, home)}}
    end
  end

  # Somebody who says "Set my alarm to eight" can mean the one for seven. Then they have to hear that it is still set. It is the same with
  # "but not tomorrow", when another one rings then. That one can ring on the first day too, and the person hears of it only once.
  defp others([new | _others] = news, wish, home) do
    still =
      for date <- named_days(news, wish, home),
          alarm <- others_on(date, news, home),
          do: {alarm, date}

    then = others_on(first_date(new, home), news, home) ++ others_each_week(news, home)
    then = Enum.uniq(then) -- for({alarm, _date} <- still, do: alarm)
    still = for {alarm, date} <- still, do: Home.shown_on(alarm, date, home)

    for {kind, [_ | _] = alarms} <- [others: Home.shown(then, home), still: still],
        do: {kind, alarms}
  end

  # Without the new ones, and without one that rings then in the place of a new one.
  defp others_on(date, [new | _others] = news, home) do
    news = Enum.filter(news, &(Spoken.day_of(&1, date, home) != nil))

    for alarm <- Home.on_that_day(new, date, home),
        not Enum.any?(news, &Home.covers?(alarm, &1, home)),
        do: alarm
  end

  # Those that repeat too, for another time on some of the same days. On the first day of the new one, such a one can have rung already.
  defp others_each_week([%{rings: {:each, days, time}} = new | _others], home) do
    for %{rings: {:each, each, another}} = alarm when another != time <- Home.in_place(new, home),
        Enum.any?(each, &(&1 in days)),
        do: alarm
  end

  defp others_each_week(_once, _home), do: []

  # "From Monday on" names none of the days before it, and then Orac names none of them either. But it says "not tomorrow" when tomorrow
  # is the only one.
  defp named_days([new | others] = news, wish, home) do
    first = first_date(new, home)
    out = Enum.flat_map(news, & &1.except)

    out =
      case Enum.split_with(out, &Date.before?(&1, first)) do
        {[_one, _another | _more], later} when wish.from != nil -> later
        _one_or_none -> out
      end

    once = for %{rings: {:once, _time}} = alarm <- others, do: first_date(alarm, home)
    Enum.sort(Enum.uniq(out ++ once), Date)
  end

  defp first_date(alarm, home), do: alarm |> Spoken.next(home) |> Day.of()

  defp already(alarm, home), do: {:already, with_room(alarm, home), Home.notes(alarm, home)}

  # Somebody would oversleep who trusts one that rings two rooms away.
  defp with_room(alarm, home) do
    shown = Home.shown(alarm, home)
    %{shown | here?: shown.here? and not Home.several_places?(home)}
  end

  # ---- To take one away

  defp cancel(_wish, %{alarms: []}), do: :none

  defp cancel(wish, home) do
    case Home.meant(wish, home) do
      [] ->
        none_fits(wish, home)

      [alarm] ->
        wish = on_its_days(wish, alarm)

        with {:error, :elsewhere} <- cancel(alarm, wish, home),
             do: {:elsewhere, [what_goes(alarm, wish, home)], %{wish | these: [alarm.id]}}

      several ->
        {:which, Home.shown(several, home)}
    end
  end

  # Of one that repeats, it can be only one day, or some of its days.
  defp what_goes(%{rings: {:each, _days, _time}} = alarm, %{day: day}, home) when day != nil do
    date = Spoken.day_of(alarm, day, home)
    %{Home.shown_on(alarm, date, home) | each: [], except: []}
  end

  defp what_goes(%{rings: {:each, days, _time}} = alarm, %{each: each}, home),
    do: %{Home.shown(alarm, home) | each: days -- (days -- each)}

  defp what_goes(alarm, _wish, home), do: Home.shown(alarm, home)

  defp cancel(%{rings: {:each, _days, _time}} = alarm, %{day: nil, each: []}, home),
    do: {:which_days, Home.shown(alarm, home)}

  # On a day that the person leaves out, it stays as it is.
  defp cancel(alarm, %{day: nil} = wish, home) do
    with {:ok, %{new: new, beside: beside, left: left}} <- plan(nil, alarm, wish, home) do
      cond do
        left == alarm ->
          {:not_there, Home.shown(home.alarms, home)}

        left != nil ->
          replace(alarm, [changed(alarm, left, home) | new ++ beside], wish, Home.look(home))

        for_a_while?(alarm, wish) ->
          {:for_good, [Home.shown(alarm, home)]}

        true ->
          take_away([alarm], new ++ beside, home)
      end
    end
  end

  defp cancel(%{rings: {:each, _days, _time}} = alarm, %{day: day}, home),
    do: skip([alarm], day, home)

  defp cancel(alarm, _wish, home), do: take_away([alarm], [], home)

  # "No alarms this week, except on Friday" comes with the same words as "Cancel them all, except the one on Friday". If Orac took one
  # away that the person still counts on, they would oversleep in the next week.
  defp for_a_while?(%{rings: {:each, _days, _time}}, %{from: nil, but: [_ | _] = but}),
    do: Enum.all?(but, &match?({day, nil} when not is_tuple(day), &1))

  defp for_a_while?(_alarm, _wish), do: false

  # The same for each of these.
  defp all_away(alarms, wish, home) do
    plans =
      for alarm <- alarms,
          do: plan(nil, alarm, on_its_days(%{wish | each: :all}, alarm), home)

    with nil <- Enum.find(plans, &match?({:error, _trouble}, &1)) do
      changes =
        for {alarm, {:ok, plan}} <- Enum.zip(alarms, plans), plan.left != alarm, do: {alarm, plan}

      gone = for {alarm, _plan} <- changes, do: alarm
      ask_about = Enum.filter(gone, &for_a_while?(&1, wish))

      still =
        for {_alarm, plan} <- changes,
            ring <- plan.new ++ plan.beside ++ List.wrap(plan.left),
            do: ring

      cond do
        gone == [] -> {:not_there, Home.shown(home.alarms, home)}
        ask_about != [] -> {:for_good, Home.shown(ask_about, home)}
        true -> gone |> take_away(still, home) |> or_ask(gone, wish, home)
      end
    end
  end

  # "No alarms on Tuesday" is about one day, also on a Tuesday evening. Then one that has rung today still rings on the next Tuesday. It
  # is the same when they say it twice.
  defp on_one_day(alarms, nil, _home), do: alarms

  defp on_one_day(alarms, day, home) when is_integer(day) do
    dates =
      for alarm <- alarms,
          date = Spoken.day_of(alarm, day, home) || Spoken.left_out(alarm, day, home),
          do: date

    first = Enum.min(dates, Date, fn -> nil end)
    for alarm <- alarms, date = Spoken.day_of(alarm, day, home), date == first, do: alarm
  end

  # The night after this evening belongs to "today" too.
  defp on_one_day(alarms, day, home),
    do: for(alarm <- alarms, Spoken.day_of(alarm, day, home) != nil, do: alarm)

  # With a day, it can be that none rings then anyway, eg when a person says "No alarm tomorrow" twice.
  defp none_fits(%{day: nil}, home), do: {:not_there, Home.shown(home.alarms, home)}

  defp none_fits(%{day: day, room: room} = wish, home) do
    left_out =
      for alarm <- Home.meant(%{wish | day: nil}, home),
          date = Spoken.left_out(alarm, day, home),
          do: {alarm, date}

    case left_out do
      [{alarm, date} | _others] ->
        gone = [Home.shown_on(alarm, date, home)]
        {:no_alarm, gone, still_then(alarm, date, home), Home.next_in(alarm, home)}

      [] when wish.time == nil and wish.each == [] ->
        that_day = day |> Spoken.date(home) |> NaiveDateTime.new!(@a_morning) |> Home.shown(home)
        gone = [%{that_day | room: Home.name(room, home), here?: room == nil}]
        {:no_alarm, gone, [], wish |> Home.place(home) |> Home.next_in(home)}

      [] ->
        {:not_there, Home.shown(home.alarms, home)}
    end
  end

  defp still_then(place, date, home),
    do: place |> Home.on_that_day(date, home) |> Home.shown(home)

  # `still` are the ones that ring on the days that the person leaves out.
  defp take_away(gone, still, home) do
    with {:ok, put} <- Home.put(still, gone, [], home), do: cancelled(gone, still, home, put.home)
  end

  # After a yes, only some alarms of a room can be gone. So the next one is not one of `these`, but one where they were.
  defp cancelled(gone, still, home, now) do
    next = Home.next_in(gone, now) || Home.next_in(home.person, now)

    shown =
      for alarm <- gone,
          do: %{Home.shown(alarm, home) | except: rings_still(alarm, still, home)}

    {:cancelled, shown, next, if(next, do: 0, else: length(now.alarms))}
  end

  defp rings_still(alarm, still, home) do
    for one <- still,
        Home.covers?(alarm, one, home),
        day <- its_days(one, home),
        uniq: true,
        do: day
  end

  defp its_days(%{rings: {:each, days, _time}}, _home), do: for(day <- days, do: {:each, day})
  defp its_days(once, home), do: [once |> first_date(home) |> Home.days_until(home)]

  # One that repeats rings again after that day.
  defp skip([first | _others] = alarms, day, home) do
    then = for alarm <- alarms, do: {alarm, Spoken.day_of(alarm, day, home)}
    gone = for {alarm, date} <- then, do: Home.shown_on(alarm, date, home)

    left =
      for {%{rings: {:each, _days, _time}} = alarm, date} <- then,
          do: %{alarm | except: [date | alarm.except]}

    with {:ok, now} <- Home.keep(alarms, left, home) do
      others = still_then(alarms, Spoken.day_of(first, day, home), now)
      {:skipped, gone, others, Home.next_in(alarms, now)}
    end
  end

  # ---- To change one

  defp change_one_of([], _wish, home), do: {:not_there, Home.shown(home.alarms, home)}

  defp change_one_of([alarm], wish, home) do
    wish = wish |> on_its_days(alarm) |> in_its_half_of_the_day(alarm, home)

    with {:error, :elsewhere} <- change(alarm, wish, Home.look(home)),
         do: {:elsewhere, [Home.shown(alarm, home)], %{wish | these: [alarm.id]}}
  end

  defp change_one_of(several, _wish, home), do: {:which, Home.shown(several, home)}

  # The words for the alarm as it is now.
  defp which(%{old_time: old_time, old_day: old_day, day: day} = wish),
    do: %{wish | time: old_time, day: old_day || day}

  # "Change tomorrow's alarm to eight" names the alarm of that day, and "Move my alarm to Saturday" names a new day. It is the same with
  # the days of the week. So the one that rings then comes first, if it gets a new time.
  defp to_change(%{old_day: old_day, time: time} = wish, home) do
    which = which(wish)
    any_day = %{which | day: nil}

    wishes =
      cond do
        old_day != nil -> [which]
        time != nil -> [which, any_day]
        true -> [any_day]
      end

    (wishes ++ Enum.map(wishes, &%{&1 | each: []}))
    |> Enum.map(&Home.meant(&1, home))
    |> Enum.find([], &(&1 != []))
  end

  defp change(
         %{rings: {:each, _days, time}} = alarm,
         %{day: nil, old_day: nil, each: [], time: new_time},
         home
       ) do
    if new_time == time,
      do: already(alarm, home),
      else: {:which_days, Home.shown(alarm, home)}
  end

  # The days that the person names get another time, and the others stay as they are.
  defp change(
         %{rings: {:each, _days, time}} = alarm,
         %{day: nil, old_day: nil, each: each, time: new_time} = wish,
         home
       )
       when new_time != nil and (new_time != time or has_exceptions(wish)) do
    new = changed(alarm, {:each, each, new_time}, home)

    with {:ok, %{left: left} = plan} <- plan(new, alarm, wish, home) do
      case plan.new ++ plan.beside do
        [] -> already(alarm, home)
        news when left == nil -> replace(alarm, news, wish, home)
        news -> move(alarm, news, left, nil, wish, home)
      end
    end
  end

  # "Change my alarm to weekends" can mean that it rings no more on the other days, and it can mean that it also rings then.
  defp change(
         %{rings: {:each, days, time}} = alarm,
         %{day: nil, old_day: nil, each: each, only: only} = wish,
         home
       ) do
    on = &replace(alarm, [changed(alarm, {:each, &1, time}, home)], wish, home)

    cond do
      days -- each == [] or only == true -> on.(each)
      only == false -> on.(Enum.sort(Enum.uniq(days ++ each)))
      true -> {:only_these_days, Home.shown(alarm, home), each}
    end
  end

  # Only one day has another time then. Else a person oversleeps on the days after it.
  defp change(
         %{rings: {:each, _days, time}} = alarm,
         %{day: new_day, old_day: old_day} = wish,
         home
       ) do
    date = Spoken.day_of(alarm, old_day || new_day, home)
    new_time = wish.time || time
    same_day? = old_day == nil or new_day in [nil, old_day]

    day =
      if same_day? and date != nil,
        do: date |> Day.at(time) |> Spoken.day_at(new_time),
        else: new_day

    with {:ok, rings} <- rings(%{wish | time: new_time, day: day, each: []}, home) do
      new = changed(alarm, rings, home)
      without_it = %{alarm | except: [date | alarm.except]}

      cond do
        Home.covers?(alarm, new, home) -> already(alarm, home)
        date == nil -> move(alarm, [new], alarm, nil, wish, home)
        true -> move(alarm, [new], without_it, Home.days_until(date, home), wish, home)
      end
    end
  end

  # "Change it to eight, but not on Friday" is for one that repeats. The person has to hear that this one does not.
  defp change(alarm, wish, home) when has_exceptions(wish),
    do: {:error, {:only_once, Home.shown(alarm, home)}}

  defp change(alarm, wish, home) do
    before = Spoken.next(alarm, home)
    to_the_minute = to_the_minute(before)
    words = %{wish | time: wish.time || to_the_minute}

    with {:ok, rings} <- rings_then(words, Spoken.day_at(before, words.time), home) do
      new = changed(alarm, rings, home)

      if on_another_day?(alarm, words, words.time == to_the_minute, home),
        do: move(alarm, [new], alarm, nil, wish, home),
        else: replace(alarm, [new], wish, home)
    end
  end

  # Whether the person names other days than the one on which this alarm rings. With no new time, "Change my alarm to Saturday" says that
  # it goes there.
  defp on_another_day?(alarm, %{each: [_ | _] = each} = wish, same_time?, home) do
    day = alarm |> first_date(home) |> Date.day_of_week()
    day not in each and not (same_time? and wish.only == true)
  end

  defp on_another_day?(alarm, %{day: day, old_day: nil}, false, home) when day != nil,
    do: Spoken.day_of(alarm, day, home) == nil

  defp on_another_day?(_alarm, _wish, _same_time?, _home), do: false

  # It stays on its day. When the new time is over on that day, it is the next time that the clock shows it.
  defp rings_then(%{day: nil} = words, date, home) do
    with {:over, _time} <- Spoken.rings(%{words | day: date}, home), do: rings(words, home)
  end

  defp rings_then(words, _date, home), do: rings(words, home)

  defp to_the_minute(time), do: %{NaiveDateTime.to_time(time) | second: 0, microsecond: {0, 0}}

  defp changed(alarm, %{rings: rings, except: except}, home),
    do: %{alarm | id: nil, rings: rings, since: home.now, snooze?: false, except: except}

  defp changed(alarm, rings, home) do
    except = if match?({:each, _days, _time}, rings), do: alarm.except, else: []
    changed(alarm, %{rings: rings, except: except}, home)
  end

  # The first one takes its place, and the others ring on the days on which that one is different. It can stand for several.
  defp replace(alarm, news, wish, home), do: replace(alarm, [alarm], news, wish, home)

  defp replace(%{rings: rings, except: out} = alarm, _, [%{rings: rings, except: out}], _, home),
    do: already(alarm, home)

  defp replace(alarm, gone, [new | _others] = news, wish, home) do
    with {:ok, put} <- Home.put(news, gone, [], home) do
      notes = notes(put, news, wish, home)

      # Only single days are different then.
      if new.rings == alarm.rings,
        do: {:set, with_room(new, home), notes},
        else: {:changed, with_room(new, home), with_room(alarm, home), notes}
    end
  end

  # `left` is what is left of it. That is all of it, when the person did not name any of its days.
  defp move(alarm, [new | _others] = news, left, days, wish, home) do
    with {:ok, put} <- Home.put(news, [alarm], [left], home) do
      {:moved, with_room(new, home), Home.shown(left, home), days, notes(put, news, wish, home)}
    end
  end

  defp notes(%{home: now, rings: alarm} = put, [_new | others] = news, wish, home),
    do: one_now(put) ++ Home.notes(alarm, now) ++ still(news, wish, now) ++ instead(others, home)

  # Those of the first day are no news: the person changes one, and they know the others.
  defp still(news, wish, home),
    do: for({:still, _alarms} = note <- others(news, wish, home), do: note)

  # Else a person who had two of them still counts on the second one. That one can also be the alarm of somebody else in the room.
  defp one_now(%{two: alarms, home: home}),
    do: for(alarm <- alarms, do: {:one_now, Home.shown(alarm, home)})

  # ---- One that has just rung

  # What somebody has set there since the ring, eg a snooze.
  defp since_the_ring(nil, _home), do: []

  defp since_the_ring(%{rang: rang, soon: soon} = bell, home) do
    since? = &(&1 in soon or (rang != nil and DateTime.after?(&1.since, rang.rang)))
    bell |> Home.in_place(home) |> Enum.filter(since?)
  end

  # When the ring itself is long over, a long snooze can still be to come.
  defp rang_at(%{rang: %{due: due}}, home), do: home.at.(due)
  defp rang_at(%{soon: [alarm | _others]}, home), do: Spoken.next(alarm, home)

  # The person has not said "tomorrow" (`Orac.Chat.AfterARing.until/3`), but Claude can add it by itself. If it counted, they could sleep
  # on for a whole day. A day with a name can be a word of theirs, eg in "Friday is my day off".
  defp on_no_other_day?(%{day: day}, _home) when day in [nil, :today, :tomorrow], do: true
  defp on_no_other_day?(wish, home), do: rings(wish, home) == rings(%{wish | day: nil}, home)

  # "Make it half past seven" is about these first, when half past seven is still to come on their day. Else it is `nil`.
  defp new_time([_ | _] = since, bell, %{time: %Time{} = time, each: [], these: nil} = wish, home) do
    new_time = &Spoken.later_that_day(time, Spoken.next(&1, home), home)

    case since |> meant_since(bell, which(wish), home) |> Enum.filter(new_time) do
      [] ->
        nil

      [alarm] ->
        {_day, time} = new_time.(alarm)
        {[alarm], %{wish | time: time}}

      several ->
        {several, wish}
    end
  end

  defp new_time(_since, _bell, _wish, _home), do: nil

  # After a snooze, "the seven o'clock alarm" is the one that rings again.
  defp meant_since(since, %{rang: rang, soon: soon}, %{time: old_time} = which, home) do
    case Home.meant(%{which | these: ids(since)}, home) do
      [] when old_time != nil and rang != nil and soon != [] ->
        if that_time?(which, to_the_minute(home.at.(rang.due)), home),
          do: Home.meant(%{which | time: nil, these: ids(soon)}, home),
          else: []

      alarms ->
        alarms
    end
  end

  # The wish for a new alarm in the place of the one that has just rung, or `nil` when the person can mean another one.
  defp rings_anew(%{rang: %{due: due}} = bell, since, %{each: [], these: nil} = wish, home) do
    rang = home.at.(due)
    date = Day.of(rang)
    that_day? = &(&1 in [nil, :today, date, Date.day_of_week(date)])
    later = if wish.time, do: Spoken.later_that_day(wish.time, rang, home)
    room = if not Home.here?(bell, home), do: bell.room
    new = %{wish | do: :set, old_time: nil, old_day: nil, room: room}

    cond do
      not (that_day?.(wish.old_day) and that_time?(which(wish), to_the_minute(rang), home)) ->
        nil

      later != nil and that_day?.(wish.day) ->
        {day, time} = later
        %{new | time: time, day: day}

      # What is set since then can go to another day.
      since != [] ->
        nil

      wish.time == nil ->
        %{new | time: to_the_minute(rang)}

      Home.meant(which(wish), home) == [] ->
        new

      true ->
        nil
    end
  end

  defp rings_anew(_nothing_rang, _since, _wish, _home), do: nil

  # "The seven o'clock alarm" can be the one that has rung at seven in the evening. But one that is set for seven in the morning comes
  # first.
  defp that_time?(%{time: nil}, _rang, _home), do: true
  defp that_time?(%{time: rang}, rang, _home), do: true

  defp that_time?(%{time: time, either_half?: either_half?}, rang, home) do
    Enum.any?(Spoken.can_mean(time, either_half?), &(Time.compare(&1, rang) == :eq)) and
      not Enum.any?(home.alarms, &Spoken.at?(&1, time, home))
  end

  # The alarm of that ring, when it repeats.
  defp that_repeats(%{rang: %{due: due}} = bell, home) do
    before = DateTime.add(due, -1)

    Enum.find(Home.in_place(bell, home), fn
      %{rings: {:each, _days, _time}} = alarm ->
        Alarm.rings_at?(%{alarm | since: before}, due, home.moment)

      _once ->
        false
    end)
  end

  defp beside({:set, alarm, notes}, each, home) when each != nil,
    do: {:moved, alarm, Home.shown(each, home), nil, notes}

  defp beside(result, _once_or_not_set, _home), do: result

  # A timer rings too, and "Stop the alarm" can be for that one. So this takes away nothing that is still to ring.
  defp nothing_to_stop(wish, home) do
    elsewhere = if wish.room == nil, do: home.bells, else: []
    set = wish |> Home.place(home) |> Home.in_place(home)

    cond do
      rings = still_rings(elsewhere, nil, set, home) -> rings
      home.alarms == [] -> :none
      set == [] -> {:not_there, Home.shown(home.alarms, home)}
      true -> {:nothing_rings, Home.shown(set, home)}
    end
  end

  # The first one of these that still rings, or else one of which nobody knows it. `set` are the alarms that are set there.
  defp still_rings(bells, then, set, home) do
    how = Enum.group_by(bells, &Home.rings(&1, home), &Home.name(&1.room, home))

    case how do
      %{yes: [room | _others]} -> {:rings_on, room, then}
      %{perhaps: [room | _others]} -> {:perhaps_rings, room, then, Home.shown(set, home)}
      _none_rings -> nil
    end
  end

  # Only somebody at the device can stop it now. From elsewhere, Orac can take away a ring that is still to come.
  defp stop(%{device: device, soon: soon} = bell, wish, home) do
    at_it? = device == home.person.device
    theirs? = wish.room != nil or Home.here?(bell, home)

    cond do
      at_it? and (soon != [] or Home.open?(bell)) ->
        with {:ok, now} <- Home.stop(bell, nil, home), do: stopped(bell, wish, home, now)

      # In another room, "Stop the alarm" can be for a timer. If Orac took this one away, somebody else would oversleep.
      soon != [] and (theirs? or wish.do == :cancel) ->
        with {:ok, now} <- Home.keep(soon, [], home) do
          cond do
            rings = still_rings([bell], :not_again, [], Home.look(now)) -> rings
            theirs? -> stopped(bell, wish, home, now)
            true -> cancelled(soon, [], home, now)
          end
        else
          nothing_changed -> or_ask(nothing_changed, soon, wish, home)
        end

      true ->
        rings_or_not(bell, Home.look(home))
    end
  end

  # One that has never rung is an alarm like each other one.
  defp stopped(%{soon: soon} = bell, wish, home, now) do
    next = Home.next_in(bell, now)

    cond do
      Enum.any?(soon, &Home.late?(&1, home)) -> cancelled(soon, [], home, now)
      # After "stop", a person gets up. Then only one more of this morning counts.
      wish.do == :cancel or match?(%{days: 0}, next) -> {:stopped, soon != [], next}
      true -> {:stopped, soon != [], nil}
    end
  end

  defp rings_or_not(bell, home) do
    set = if bell.soon == [], do: Home.in_place(bell, home), else: bell.soon

    cond do
      rings = still_rings([bell], nil, set, home) -> rings
      set == [] -> {:stopped, false, nil}
      true -> {:nothing_rings, Home.shown(set, home)}
    end
  end

  # The one of the person comes first, and then the only one in the house. After "Cancel all alarms", "Leave me alone" is about neither.
  defp again(seconds, %{room: room} = wish, home) do
    rang = Enum.filter(home.bells, &(&1.rang != nil and room in [nil, &1.room]))
    own = Enum.find(rang, &Home.here?(&1, home))
    names = for bell <- rang, name = Home.name(bell.room, home), uniq: true, do: name

    cond do
      rang == [] -> {:error, :nothing_rang}
      own != nil -> snooze(own, seconds, wish, home)
      room == nil and home.had_enough? -> {:error, :nothing_rang}
      match?([_one, _another | _more], names) -> {:which_room, names}
      true -> snooze(hd(rang), seconds, wish, home)
    end
  end

  defp snooze(%{device: device, room: room, soon: soon} = bell, seconds, wish, home) do
    at = DateTime.add(home.now, seconds)
    again = %Alarm{rings: {:at, at}, device: device, room: room, since: home.now, snooze?: true}

    cond do
      device == home.person.device ->
        with {:ok, _now} <- Home.stop(bell, again, home), do: {:snoozed, seconds, nil, []}

      # Somebody has taken it away since then. The person has to hear that nothing wakes them.
      Home.gone?(bell, home) ->
        {:error, none_there(Home.name(room, home), home)}

      # It can ring there again already, and somebody else counts on that. When the new one comes no later, nobody has to say yes.
      true ->
        later? = &DateTime.before?(Alarm.next(&1, home.moment), at)
        free = soon |> Enum.reject(later?) |> ids()

        with {:ok, now} <- Home.keep(soon, [again], %{home | elsewhere: home.elsewhere ++ free}) do
          snoozed(bell, again, seconds, Home.look(now))
        else
          nothing_changed -> or_ask(nothing_changed, soon, wish, home)
        end
    end
  end

  defp none_there(_room, %{devices: {:ok, []}}), do: :no_device
  defp none_there(nil, _home), do: {:cannot, nil}
  defp none_there(room, _home), do: {:none_in, room}

  # With a note, nobody knows whether it still rings, or nobody hears it. So the note says more.
  defp snoozed(bell, again, seconds, home) do
    notes = Home.of_its_device(again, home)
    rings = if notes == [], do: still_rings([bell], seconds, [], home)
    rings || {:snoozed, seconds, Home.name(bell.room, home), notes}
  end
end
