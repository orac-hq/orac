defmodule Orac.Alarms.Home do
  @moduledoc """
  The alarms of the house as one person can mean them, and as they hear of them. `Orac.Alarms` makes one for each wish, and
  asks it which alarms the words can mean (`meant/2`), where a new one rings (`device/2`), and what the person hears of an
  alarm (`shown/2`).

  Each change goes from here to `Orac.Alarms.Server`, and it counts only when it is in the file. Somebody else can count on an
  alarm in another room. So `keep/3` and `put/4` take one away there only when the person has named that room or has said yes,
  and `stop/3` is only for somebody at the device that rings. Another way to change an alarm needs the same rule.

  - `person`: who that is.
  - `alarms`: the ones that are set. The next one comes first. One that still waits for its voice device is here too, and `late` has the
    id of each such one.
  - `bells`: what has just rung on a voice device, or rings there soon. The device of the person comes first.
  - `had_enough?`: whether the person has stopped the one beside them, has taken all alarms away, and does not say plainly that they want
    more sleep (`Orac.Alarms.Ring.wanted?/2`). It is not in `bells` then, and they do not mean one in another room.
  - `missed`: those that never rang, each with the reason. Nobody has heard of these yet.
  - `devices`: the voice devices, as `Orac.Files.Server.voice_devices/1` gives them.
  - `states`: what Home Assistant says of them now, after `look/1`. Before that, it is empty.
  - `now`, `moment`, `at`: the clock, as in `Orac.Alarms.Server.book/1`. `clock?` is whether that is the time of the house. `zone` gives
    the time zone of Home Assistant, or `nil`.
  - `elsewhere`: the ids of the alarms in other rooms that can change too, because the person has named their room, or has said yes to
    them.
  """

  alias Orac.Alarms
  alias Orac.Alarms.{Alarm, Day, Ring, Server, Spoken}
  alias Orac.{Clock, Files, HomeAssistant, House}
  alias Orac.HomeAssistant.Inventory

  @enforce_keys [
    :person,
    :alarms,
    :late,
    :bells,
    :had_enough?,
    :missed,
    :devices,
    :now,
    :moment,
    :at,
    :clock?,
    :zone,
    :server,
    :ask
  ]
  defstruct [states: %{}, elsewhere: []] ++ @enforce_keys

  @type t :: %__MODULE__{
          person: Alarms.person(),
          alarms: [Alarm.t()],
          late: [id :: String.t()],
          bells: [bell()],
          had_enough?: boolean(),
          missed: [{Alarm.t(), Ring.why()}],
          devices: {:ok, [Inventory.voice_device()]} | {:error, :not_known},
          states: Ring.states(),
          elsewhere: [id :: String.t()],
          now: DateTime.t(),
          moment: Alarm.moment(),
          at: (DateTime.t() -> NaiveDateTime.t()),
          clock?: boolean(),
          zone: (-> String.t() | nil),
          server: GenServer.server(),
          ask: (String.t(), map() -> {:ok, term()} | {:error, term()})
        }

  @typedoc """
  What has just rung on a voice device, or `nil`. `soon` are the alarms that ring there for that: once more after some minutes, or as
  soon as the device answers.
  """
  @type bell :: %{
          device: String.t(),
          room: String.t() | nil,
          rang: Ring.t() | nil,
          soon: [Alarm.t()]
        }

  @typedoc """
  Where alarms are: the whole house, or where one alarm, a bell or a person is. That is the same voice device, or another one in the same
  room. With several alarms, it is where each of these is. It can also be only the alarms with these ids, wherever they are.
  """
  @type place ::
          :house
          | [Alarm.t()]
          | %{these: [id :: String.t(), ...]}
          | %{
              :device => String.t() | nil,
              :room => String.t() | nil,
              optional(atom()) => term()
            }

  @doc "What is there now, for this person. The options are those of `Orac.Alarms.carry_out/3`."
  @spec new(Alarms.person(), keyword()) :: t()
  def new(person, opts) do
    server = Keyword.get(opts, :server, Server)
    devices = Keyword.get(opts, :devices, &Files.Server.voice_devices/0).()
    %{now: now, moment: moment, at: at} = book = Server.book(server)
    rings = for {_key, ring} <- book.rings, do: now_in(ring, devices)
    late = for ring <- rings, Ring.late?(ring), do: Ring.as_alarm(ring)
    alarms = for alarm <- book.alarms, do: now_in(alarm, devices)
    alarms = in_order(late ++ alarms, moment)
    late = for %{id: id} <- late, do: id
    plain? = Keyword.get(opts, :plain?, true)
    just_now = Enum.filter(rings, &Ring.just_now?(&1, now))
    {rang, not_again} = Enum.split_with(just_now, &Ring.wanted?(&1, plain?))

    %__MODULE__{
      person: person,
      alarms: alarms,
      late: late,
      bells: bells(rang, alarms, late, person),
      had_enough?: Enum.any?(not_again, &here?(&1, %{person: person})),
      missed: never_rang(rings, now),
      devices: devices,
      now: now,
      moment: moment,
      at: at,
      clock?: Keyword.get_lazy(opts, :clock?, &Clock.known?/0),
      zone: Keyword.get(opts, :zone, fn -> House.region().time_zone end),
      server: server,
      ask: Keyword.get(opts, :ask, &HomeAssistant.ask/2)
    }
  end

  # One whose time is still to come can still ring, because the clock was only ahead (`Orac.Alarms.Server`).
  defp never_rang(rings, now) do
    for %{missed: why} = ring when why != nil <- rings,
        not Ring.early?(ring, now),
        do: {Ring.as_alarm(ring), why}
  end

  # Somebody can have put the device into another room, or a new one into its place.
  defp now_in(alarm, {:ok, devices}) do
    case Alarm.device(alarm, devices) do
      nil -> alarm
      %{device: device, room: room} -> %{alarm | device: device, room: room}
    end
  end

  defp now_in(alarm, {:error, :not_known}), do: alarm

  # One that has rung and does not repeat is none any more.
  defp in_order(alarms, moment) do
    nexts = for alarm <- alarms, next = Alarm.next(alarm, moment), do: {next, alarm}
    for {_next, alarm} <- Enum.sort_by(nexts, &elem(&1, 0), DateTime), do: alarm
  end

  defp bells(rang, alarms, late, person) do
    soon = Enum.filter(alarms, &(&1.snooze? or &1.id in late))

    bells =
      for {device, [%{room: room} | _more]} <- Enum.group_by(rang ++ soon, & &1.device) do
        there? = &(&1.device == device)
        soon = Enum.filter(soon, there?)
        %{device: device, room: room, rang: Enum.find(rang, there?), soon: soon}
      end

    Enum.sort_by(bells, &(&1.device != person.device))
  end

  @doc "Asks Home Assistant what the voice devices do now. When it does not answer, none of them is there."
  @spec look(t()) :: t()
  def look(home) do
    case home.ask.("get_states", %{}) do
      {:ok, states} -> %{home | states: Ring.states(states)}
      {:error, _trouble} -> %{home | states: %{}}
    end
  end

  # ---- Which one the person means

  @doc """
  The alarms that a wish can mean, by its `room`, `time`, `day` and `each`. With `either_half?`, the time is one of two.

  The own ones of the person come first. When they name neither a time nor a room, the ones in other rooms do not count beside these,
  because somebody else would oversleep. After a yes, it can only be one of `these`.
  """
  @spec meant(Alarms.wish(), t()) :: [Alarm.t()]
  def meant(%{these: [_ | _] = ids} = wish, home),
    do: %{these: ids} |> in_place(home) |> that_fit(wish, home)

  def meant(%{room: room, time: time} = wish, home) do
    {own, others} =
      home.alarms
      |> Enum.filter(&(room in [nil, &1.room]))
      |> Enum.split_with(&here?(&1, home))

    case that_fit(own, wish, home) do
      [] when own == [] or time != nil -> that_fit(others, wish, home)
      alarms -> alarms
    end
  end

  defp that_fit(alarms, %{day: day, each: each} = wish, home) do
    alarms
    |> Enum.filter(&(day == nil or Spoken.day_of(&1, day, home) != nil))
    |> at_this_time(wish, home)
    |> on_these_days(each)
  end

  defp at_this_time(alarms, %{time: nil}, _home), do: alarms

  defp at_this_time(alarms, %{time: time, either_half?: true}, home) do
    times = Spoken.can_mean(time, true)
    Enum.filter(alarms, fn alarm -> Enum.any?(times, &Spoken.at?(alarm, &1, home)) end)
  end

  # The one at the time that Claude gives comes first.
  defp at_this_time(alarms, %{time: time}, home) do
    time
    |> Spoken.can_mean(false)
    |> Enum.map(fn time -> Enum.filter(alarms, &Spoken.at?(&1, time, home)) end)
    |> Enum.find([], &(&1 != []))
  end

  # "My weekend alarm" can also be the one for each day, when no other one has only these days. And "for good" is for one that repeats,
  # when there is one.
  defp on_these_days(alarms, []), do: alarms

  defp on_these_days(alarms, :all) do
    case Enum.filter(alarms, &match?(%{rings: {:each, _days, _time}}, &1)) do
      [] -> alarms
      that_repeat -> that_repeat
    end
  end

  defp on_these_days(alarms, each) do
    of_days = for %{rings: {:each, days, _time}} = alarm <- alarms, do: {days, alarm}

    case for({^each, alarm} <- of_days, do: alarm) do
      [] -> for {days, alarm} <- of_days, Enum.any?(days, &(&1 in each)), do: alarm
      with_only_these -> with_only_these
    end
  end

  @doc """
  What has just rung, or rings soon, where the person is, or in the room that they name. Somebody with no alarm of their own can also
  mean the only one that has just rung in the house. After a yes, it is the one with some of `these`, and with no others.
  """
  @spec bell(Alarms.wish(), t()) :: bell() | nil
  def bell(%{these: [_ | _] = ids}, home) do
    Enum.find_value(home.bells, fn bell ->
      soon = Enum.filter(bell.soon, &(&1.id in ids))
      if soon != [], do: %{bell | soon: soon}
    end)
  end

  def bell(%{room: nil}, home) do
    own? = Enum.any?(home.alarms, &here?(&1, home))
    rang = Enum.filter(home.bells, & &1.rang)

    Enum.find(home.bells, &here?(&1, home)) ||
      if(not own? and match?([_only_one], rang), do: hd(rang))
  end

  def bell(%{room: room}, home), do: Enum.find(home.bells, &(&1.room == room))

  @doc """
  Where the alarms are that a person can mean: in the room that they name, else where they are, else in the whole house. After a yes, it
  is only `these`.
  """
  @spec place(Alarms.wish(), t()) :: place()
  def place(%{these: [_ | _] = ids}, _home), do: %{these: ids}

  def place(%{room: nil}, home) do
    if Enum.any?(home.alarms, &here?(&1, home)), do: home.person, else: :house
  end

  def place(%{room: room}, _home), do: %{device: nil, room: room}

  @doc "Whether nobody has told Orac yet that they have stopped it."
  @spec open?(bell()) :: boolean()
  def open?(bell), do: match?(%{rang: %{over?: false}}, bell)

  @doc """
  Whether it still rings now. The switch of its device says that at once, and `Orac.Alarms.Server` looks at it only now and then. With no
  such switch, nobody knows it.
  """
  @spec rings(bell(), t()) :: :yes | :no | :perhaps
  def rings(bell, home), do: if(open?(bell), do: rings_there(bell.device, home), else: :no)

  defp rings_there(device, %{devices: devices, states: states}) do
    with {:ok, devices} <- devices,
         %{ringing: "" <> switch} <- Enum.find(devices, &(&1.device == device)),
         %{"state" => state} when state in ["on", "off"] <- states[switch] do
      if state == "on", do: :yes, else: :no
    else
      _nobody_knows -> :perhaps
    end
  end

  # ---- Where a new one rings

  @doc """
  The voice device for a new alarm: the one in this room. With no room, it is the one of the person, else the one in their room, else
  the only one in the house.
  """
  @spec device(room :: String.t() | nil, t()) ::
          {:ok, Inventory.voice_device()}
          | {:which_room, [String.t(), ...]}
          | {:error, Alarms.trouble()}
  def device(room, %{person: person} = home) do
    with {:ok, devices} <- home.devices do
      # Also when their room has two.
      own = Enum.find(devices, &(&1.device == person.device))
      there = one_in(room || person.room, devices, home)

      cond do
        devices == [] -> {:error, :no_device}
        own != nil and room in [nil, own.room] -> {:ok, own}
        there != nil -> {:ok, there}
        room != nil -> {:error, {:none_in, name(room, home)}}
        true -> the_only_one(devices, home)
      end
    end
  end

  # A broken one can still be in the list of Home Assistant, beside the new one.
  defp one_in(nil, _devices, _home), do: nil

  defp one_in(room, devices, home) do
    there = Enum.filter(devices, &(&1.room == room))
    Enum.find(there, List.first(there), &(not Ring.away?(&1, home.states)))
  end

  defp the_only_one([device], _home), do: {:ok, device}

  defp the_only_one(devices, home) do
    rooms = for %{room: room} <- devices, name(room, home), uniq: true, do: room

    case rooms do
      [] -> {:error, :no_rooms}
      [room] -> {:ok, one_in(room, devices, home)}
      several -> {:which_room, for(room <- several, do: name(room, home))}
    end
  end

  @doc """
  Whether the house has voice devices in more than one place. With one place only, nobody has to hear or to say which one it is.
  """
  @spec several_places?(t()) :: boolean()
  def several_places?(%{devices: {:ok, devices}}),
    do: match?([_one, _another | _more], Enum.uniq_by(devices, &(&1.room || &1.device)))

  # It can have them, so Orac asks.
  def several_places?(%{devices: {:error, :not_known}}), do: true

  # ---- What changes

  @doc """
  Takes some alarms away and sets others, and gives what is there then. One that is in both lists stays as it is.

  In a house with voice devices in several places, each one in `gone` has to be where the person is, or one of those in `elsewhere`.
  Else nothing changes, and it is `{:error, :elsewhere}`: the person can mean one of their own that is gone already, and somebody else
  would oversleep. For words that Siri has brought, that is so in each house.
  """
  @spec keep(gone :: [Alarm.t()], new :: [Alarm.t()], t()) ::
          {:ok, t()} | {:error, :elsewhere | :not_kept}
  def keep(gone, new, home),
    do: if(theirs?(gone, home), do: write(gone, new, home), else: {:error, :elsewhere})

  @doc """
  The same for new alarms, in the place of those in `gone`. `left` is what is left of these. The first one is the alarm itself, and the
  others ring in its place on some days.

  Of two alarms in one place that ring at the same time, only one stays, and `two` has each new one for which that was so. `rings` is the
  one that rings in the place of the first one, and it can be on another device of the room. With no new one, it is `nil`.
  """
  @spec put(new :: [Alarm.t()], gone :: [Alarm.t()], left :: [Alarm.t()], t()) ::
          {:ok, %{home: t(), rings: Alarm.t() | nil, two: [Alarm.t()]}}
          | {:error, :elsewhere | :not_kept}
  def put(new, gone, left, home) do
    beside = beside(new, home.alarms -- gone, home)

    with true <- theirs?(gone, home),
         {:ok, now} <- write(gone ++ beside.goes, left ++ beside.comes, home) do
      {:ok, %{home: now, rings: beside.rings, two: beside.two}}
    else
      false -> {:error, :elsewhere}
      not_kept -> not_kept
    end
  end

  @doc """
  What becomes of new alarms beside `others` that are there. Of two in one place that ring at the same time, only one stays.

  `goes` are the others that a new one covers (`covers?/3`), and `comes` are the new ones that no other one covers. `rings` and `two` are
  those of `put/4`.
  """
  @spec beside(new :: [Alarm.t()], others :: [Alarm.t()], t()) :: %{
          goes: [Alarm.t()],
          comes: [Alarm.t()],
          rings: Alarm.t() | nil,
          two: [Alarm.t()]
        }
  def beside(new, others, home) do
    new = one_for_each_time(new, home)
    first = List.first(new)
    covers = fn alarms, other -> Enum.find(alarms, &covers?(&1, other, home)) end
    {goes, stay} = Enum.split_with(others, &covers.(new, &1))
    there = for alarm <- new, other = covers.(stay, alarm), into: %{}, do: {alarm, other}

    two =
      for alarm <- new,
          is_map_key(there, alarm) or Enum.any?(goes, &covers?(alarm, &1, home)),
          do: alarm

    %{goes: goes, comes: new -- Map.keys(there), rings: Map.get(there, first, first), two: two}
  end

  defp one_for_each_time(alarms, home) do
    Enum.reduce(alarms, [], fn alarm, kept ->
      if Enum.any?(kept, &covers?(&1, alarm, home)),
        do: kept,
        else: Enum.reject(kept, &covers?(alarm, &1, home)) ++ [alarm]
    end)
  end

  defp theirs?(alarms, %{person: person} = home) do
    siri? = Map.get(person, :siri?, false)

    not (siri? or several_places?(home)) or
      Enum.all?(alarms, &(&1.id in home.elsewhere or here?(&1, home)))
  end

  defp write(gone, new, home) do
    with :ok <- Server.change(home.server, gone -- new, new -- gone),
         do: {:ok, %{home | alarms: in_order((home.alarms -- gone) ++ new, home.moment)}}
  end

  @doc """
  Somebody at the voice device has stopped it. `again` is the alarm that rings there some minutes later, or `nil`. An earlier one of that
  kind is gone then.
  """
  @spec stop(bell(), again :: Alarm.t() | nil, t()) :: {:ok, t()} | {:error, :not_kept}
  def stop(%{device: device, rang: rang, soon: soon}, again, home) do
    ids = for %{id: id} <- List.wrap(rang) ++ soon, do: id

    with :ok <- Server.stop_ring(home.server, device, ids, again),
         do:
           {:ok,
            %{home | alarms: in_order((home.alarms -- soon) ++ List.wrap(again), home.moment)}}
  end

  @doc """
  The person has asked for no alarm at all where they are. When none is left there, what has rung there rings again only when they say so
  plainly (`Orac.Alarms.Ring.wanted?/2`). Another room can still have one.
  """
  @spec none_left(t()) :: :ok
  def none_left(home) do
    rang = for %{rang: %{id: id}} = bell <- home.bells, here?(bell, home), do: id

    if Enum.any?(home.alarms, &here?(&1, home)),
      do: :ok,
      else: Server.none_left(home.server, rang)
  end

  @doc "Whether the first one also rings each time that the other one does, in the same place. Then nobody needs the other one."
  @spec covers?(Alarm.t(), Alarm.t(), t()) :: boolean()
  def covers?(alarm, other, home), do: together?(alarm, other) and rings_with?(alarm, other, home)

  defp rings_with?(alarm, %{rings: {:each, days, time}} = other, home) do
    case alarm.rings do
      # A day that somebody has taken out counts only when the other one rings then.
      {:each, more, ^time} ->
        out = left_out(%{alarm | rings: other.rings}, home)
        days -- more == [] and out -- left_out(other, home) == []

      _another_time_or_once ->
        false
    end
  end

  # One that waits for its device had to ring already. So a new one for the same time does not ring with it.
  defp rings_with?(alarm, other, home),
    do: Alarm.rings_at?(alarm, Alarm.next(other, home.moment), home.moment)

  # ---- What the person hears

  @doc """
  Those that never rang and of which this person has to hear: the ones where they are, and each other one whose voice device does not
  answer now. Else its own person would not hear of that one at all.
  """
  @spec missed(t()) :: [{Alarm.t(), Ring.why()}]
  def missed(home) do
    {here, others} = Enum.split_with(home.missed, fn {alarm, _why} -> here?(alarm, home) end)
    looked = if others == [], do: home, else: look(home)
    here ++ Enum.filter(others, fn {alarm, _why} -> no_device?(alarm, looked) end)
  end

  defp no_device?(alarm, %{devices: {:ok, devices}, states: states}),
    do: alarm |> Ring.device(devices, states) |> Ring.away?(states)

  defp no_device?(_alarm, %{devices: {:error, :not_known}}), do: false

  @doc """
  The one that rings next in this place, as a person hears of it, or `nil`. One that waits for its device is the next one only when no
  other one is there.
  """
  @spec next_in(place(), t()) :: Alarms.shown() | nil
  def next_in(place, home) do
    there = in_place(place, home)

    case Enum.find(there, List.first(there), &(not late?(&1, home))) do
      nil -> nil
      alarm -> shown(alarm, home)
    end
  end

  @doc "The alarms in this place."
  @spec in_place(place(), t()) :: [Alarm.t()]
  def in_place(place, home), do: Enum.filter(home.alarms, &together?(&1, place))

  @doc "The alarms in this place that ring on that day."
  @spec on_that_day(place(), Date.t(), t()) :: [Alarm.t()]
  def on_that_day(place, date, home),
    do: place |> in_place(home) |> Enum.filter(&(Spoken.day_of(&1, date, home) != nil))

  defp together?(_alarm, :house), do: true
  defp together?(alarm, places) when is_list(places), do: Enum.any?(places, &together?(alarm, &1))
  defp together?(%{id: id}, %{these: ids}), do: id in ids
  defp together?(%{device: device}, %{device: device}), do: true
  defp together?(%{room: room}, %{room: another}), do: room != nil and room == another

  @doc "Whether it is the one of the person: on the device that heard them, or in their room."
  @spec here?(place(), t() | %{person: Alarms.person()}) :: boolean()
  def here?(%{device: device}, %{person: %{device: device}}), do: true
  def here?(%{room: room}, %{person: person}), do: room != nil and room == person.room

  @doc "Whether it had to ring already, and waits for its device."
  @spec late?(Alarm.t(), t()) :: boolean()
  def late?(%{id: id}, home), do: id in home.late

  @doc "Whether the house has no voice device any more that can ring for this one."
  @spec gone?(Alarm.t() | bell(), t()) :: boolean()
  def gone?(alarm, %{devices: {:ok, devices}}), do: Alarm.device(alarm, devices) == nil
  def gone?(_alarm, %{devices: {:error, :not_known}}), do: false

  @doc "The name of a room, or `nil`."
  @spec name(room :: String.t() | nil, t()) :: String.t() | nil
  def name(room, %{person: %{rooms: rooms}}), do: rooms[room]

  @doc "What a person has to know of an alarm that is set, before they trust it."
  @spec notes(Alarm.t(), t()) :: [Alarms.note()]
  def notes(alarm, home) do
    zone = home.zone.()

    of_its_device(alarm, home) ++
      if zone == nil or Clock.goes_by?(zone), do: [], else: [:other_zone]
  end

  @doc "The same without the time: only what a person has to know of the voice device."
  @spec of_its_device(Alarm.t(), t()) :: [Alarms.note()]
  def of_its_device(alarm, %{devices: {:ok, devices}} = home) do
    device = Ring.device(alarm, devices, home.states)

    cond do
      late?(alarm, home) -> [late: Ring.why_late(device, home.states)]
      device == nil -> [:gone]
      Ring.away?(device, home.states) -> [:away]
      Ring.silent?(device, home.states) -> [:silent]
      true -> []
    end
  end

  def of_its_device(_alarm, %{devices: {:error, :not_known}}), do: [:away]

  @doc "An alarm, several of them, or a time of the clock, as a person hears of it."
  @spec shown(Alarm.t(), t()) :: Alarms.shown()
  @spec shown([Alarm.t()], t()) :: [Alarms.shown()]
  @spec shown(NaiveDateTime.t(), t()) :: Alarms.shown()
  def shown(alarms, home) when is_list(alarms), do: Enum.map(alarms, &shown(&1, home))
  def shown(%Alarm{} = alarm, home), do: shown_at(alarm, Spoken.next(alarm, home), home)

  def shown(%NaiveDateTime{} = rings, home) do
    rings
    |> Spoken.heard(Spoken.here(home))
    |> Map.merge(%{each: [], except: [], room: nil, here?: true})
  end

  @doc "The same for an alarm on one of its days."
  @spec shown_on(Alarm.t(), Date.t(), t()) :: Alarms.shown()
  def shown_on(alarm, date, home),
    do: shown_at(alarm, Day.at(date, Spoken.time(alarm, home)), home)

  defp shown_at(%{rings: rings, room: room} = alarm, time, home) do
    each = with {:each, days, _time} <- rings, do: days, else: (_once -> [])

    time
    |> shown(home)
    |> Map.merge(%{
      each: each,
      except: left_out(alarm, home),
      room: name(room, home),
      here?: at_a_device?(home) and here?(alarm, home)
    })
  end

  # Somebody with a page of a room can sit in another one.
  defp at_a_device?(%{devices: {:ok, devices}, person: person}),
    do: Enum.any?(devices, &(&1.device == person.device))

  defp at_a_device?(_nobody_knows), do: false

  # The days to come on which one that repeats does not ring.
  defp left_out(alarm, home) do
    for date <- Enum.sort(alarm.except, Date),
        Spoken.left_out(alarm, date, home) != nil,
        do: days_until(date, home)
  end

  @doc "In how many days that is. 0 is today."
  @spec days_until(Date.t(), t()) :: integer()
  def days_until(date, home), do: Date.diff(date, Spoken.here(home))
end
