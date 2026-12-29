defmodule Orac.Chat.Call do
  @moduledoc """
  One thing that Claude wants to do, eg push a tile, press some keys, or change the shopping list, a timer or an alarm.

  `read/2` checks a call of a tool against the rooms, so what comes out of it names a room, a tile, a device and keys
  that exist. A call that does not fit becomes `:wrong`, with words for Claude. One that only leaves the room out does fit,
  because each tile and each device is there only once.

  `asks?/2` says which calls need a yes of the person. It goes by what the house says of a tile and of a device, by where the
  person is, and by the marks that `Orac.Chat.Turn` puts on a call, eg after a search. Nothing else in the chat decides that.

  `in_order/2` says in which order the calls of one answer go out. One that needs a yes can wait for a minute, so most others
  go before it.
  """

  alias Orac.{Alarms, House, Timers}
  alias Orac.Alarms.Spoken
  alias Orac.Chat.{AlarmCall, Tomorrow}
  alias Orac.House.{Device, Key, Room, State, Tile, TypedText}

  @enforce_keys [:id, :act]
  defstruct [
    :id,
    :act,
    :room,
    :tile,
    :device,
    :question,
    :timer,
    :alarm,
    :elsewhere,
    :why,
    keys: [],
    add: [],
    take_off: [],
    after_search?: false,
    after_reading?: false,
    after_a_no?: false,
    unnamed?: false,
    wants_a_key?: false,
    guessed_room?: false,
    from_the_list?: false,
    siri?: false,
    more?: false,
    yes?: false
  ]

  @typedoc """
  - `id`: the name that Claude gave the call. Its result has the same one.
  - `act`: what to do. `:look` reads the rooms, or one `room` with what plays there, and `:weather` reads the forecast. `:search`
    asks the web a `question`. `:push` pushes `tile`, and `:press` presses `keys`, one after the other. `:list` puts the things in
    `add` on the shopping list, and takes those in `take_off` off it. With neither, it reads the list. `:timer` does with a timer
    what `timer` says, and `:alarm` with an alarm what `alarm` says.
  - `device`: the one that gets the keys, or `nil` for what runs in the room.
  - `elsewhere`: the alarms that it would change in another room, which the person has not named. `Orac.Alarms` finds them when the call
    goes out. So it is `nil` before that.
  - `why`: what does not fit, for a call that is `:wrong`.
  - `after_search?`: whether words of the web can have led Claude to this call. After a search, that is so for each call. In a later
    message, it is so for each one that the person has not ordered there (`Orac.Chat.Order.take/2`).
  - `after_reading?`: the same for the words of other people in the house: the title of what plays, the shopping list, and the name of a
    timer. After Claude has read some, it is so for each call that the person has not ordered.
  - `unnamed?`: whether the person has not named it, eg after "Turn everything off". So is an Off of the radio after "Lamp off, radio on".
    A no to something else can then count for it too (`holds_back?/2`).
  - `after_a_no?`: whether such a no came in an earlier message, eg before "Thanks" (`Orac.Chat.Turn.said_no/1`).
  - `wants_a_key?`: whether it is a push although the words of the person are for a key (`Orac.Chat.Order.wants_a_key?/2`). Claude hears
    that once, before anything goes out.
  - `guessed_room?`: whether Claude has taken the room by itself. Nobody knows where the person is then, and their words do not say which
    room they mean (`Orac.Chat.Order.Where`).
  - `from_the_list?`: whether the `question` for the web has a word from the shopping list that the person has not said in this
    conversation.
  - `siri?`: whether Siri has brought the words of the person (`Orac.Voice.Siri`).
  - `more?`: whether the message of the person also asks for something else, which Claude wants to answer after this. Only one who
    speaks gets that from Claude, because at a page it always goes on.
  - `yes?`: whether the person said yes to it.
  """
  @type t :: %__MODULE__{
          id: String.t(),
          act: :look | :weather | :search | :list | :timer | :alarm | :push | :press | :wrong,
          room: Room.t() | nil,
          tile: Tile.t() | nil,
          device: Device.t() | nil,
          question: String.t() | nil,
          timer: Timers.wish() | nil,
          alarm: Alarms.wish() | nil,
          elsewhere: [Alarms.shown(), ...] | nil,
          why: String.t() | nil,
          keys: [Key.t() | String.t()],
          add: [String.t()],
          take_off: [String.t()],
          after_search?: boolean(),
          after_reading?: boolean(),
          after_a_no?: boolean(),
          unnamed?: boolean(),
          wants_a_key?: boolean(),
          guessed_room?: boolean(),
          from_the_list?: boolean(),
          siri?: boolean(),
          more?: boolean(),
          yes?: boolean()
        }

  @typedoc "How a person talks to Claude: they write at a page, or they speak to a voice assistant."
  @type medium :: :page | :voice

  @typedoc """
  The person who wants it, with the room whose page is open, or with the room in which they speak. It is `nil` when nobody
  knows the room, eg because they speak to a phone.
  """
  @type person :: {medium(), room_id :: String.t() | nil}

  # One call has so many keys at most. A person who holds a key for louder gets as far with it.
  @most_keys State.repeats(:volume_up) + 1

  # In characters. A whole question has some hundred of them.
  @longest_question 1_000

  # For the shopping list, in one call.
  @most_things 50

  # What a call can want of a timer. For the ones in `@how_long`, it has to say how long.
  @timers [:start, :time_left, :add, :take_off, :change_to, :pause, :go_on, :stop, :stop_all]
  @how_long [:start, :add, :take_off, :change_to]

  # In hours. A new start of Home Assistant ends each timer, so a longer one would often come to nothing.
  @longest_timer 24

  @spec most_keys() :: pos_integer()
  def most_keys, do: @most_keys

  @doc "What Claude can want of a timer."
  @spec timers() :: [atom(), ...]
  def timers, do: @timers

  @doc "Those of them for which Claude has to say how long."
  @spec with_a_length() :: [atom(), ...]
  def with_a_length, do: @how_long

  @doc """
  Words with names in them, as Claude reads them. Only the app writes "<" and ">" there, around its own words. So in a name, "‹" and "›"
  stand for them, eg "Next ›". Claude can still press a key by such a name.
  """
  @spec names_for_claude(String.t()) :: String.t()
  def names_for_claude(words),
    do: words |> String.replace("<", "‹") |> String.replace(">", "›")

  @doc "Reads a call of a tool, as the Claude API gives it."
  @spec read(map(), [Room.t()]) :: t()
  def read(%{"id" => id, "name" => name, "input" => input}, rooms) do
    call = %__MODULE__{id: id, act: :wrong, more?: input["more_to_answer"] == true}

    case check(name, input, rooms) do
      {:ok, fields} -> struct!(call, fields)
      {:error, why} -> %{call | why: why}
    end
  end

  @doc """
  The calls of one answer with the days that the person means (`Orac.Chat.Tomorrow.days/3`). `called` are the calls for the same message
  before them. `said` are the words of the person, and `now` is what the clock of the house showed then.
  """
  @spec on_their_days([t()], called :: [t()], String.t() | nil, NaiveDateTime.t() | nil) :: [t()]
  def on_their_days(calls, _called, said, now) when said == nil or now == nil, do: calls

  def on_their_days(calls, called, said, now) do
    wishes = for %{alarm: %{} = wish} <- called ++ calls, do: wish
    days = Tomorrow.days(wishes, said, now)
    for call <- calls, do: update_in(call.alarm, &(&1 && Tomorrow.on(&1, days)))
  end

  @doc """
  The calls of one answer, where a new alarm knows that the person wants to sleep until its time. `until` has each time of the day that they
  can mean (`Orac.Chat.AfterARing.until/3`).
  """
  @spec until_then([t()], until :: [Time.t()]) :: [t()]
  def until_then(calls, until) do
    for call <- calls,
        do: if(for_then?(call.alarm, until), do: put_in(call.alarm.until, until), else: call)
  end

  # Claude can take "until ten" for the wrong half of the day, because people wake up in the morning.
  defp for_then?(%{do: :set, time: time, each: []}, until) when time != nil,
    do: Enum.any?(Spoken.can_mean(time, true), &(&1 in until))

  defp for_then?(_another_call, _until), do: false

  @doc """
  Whether Claude reads something with it. Then Claude has to go on, because only Claude knows what for. The list of the alarms is such
  a thing only when Claude goes on after it. Else the app can say it at once.
  """
  @spec reads?(t()) :: boolean()
  def reads?(%{act: :list, add: [], take_off: []}), do: true
  def reads?(%{act: :alarm, alarm: %{do: :list}, more?: more?}), do: more?
  def reads?(%{act: act}), do: act in [:look, :weather]

  @doc """
  Whether it takes away all timers or all alarms. "Cancel all alarms, and set one for seven" is two calls, and the smaller Claude mostly
  makes only the first one. So it goes on after that one.
  """
  @spec takes_all?(t()) :: boolean()
  def takes_all?(%{act: :timer, timer: %{do: what}}), do: what == :stop_all
  def takes_all?(%{act: :alarm, alarm: %{do: what}}), do: what == :cancel_all
  def takes_all?(_call), do: false

  @doc """
  Whether the person has to say yes to this first.

  - At a page, each call that can turn a room, a TV, a player or a speaker off needs it. Nobody knows there in which room the
    person is.
  - A person who speaks gets the Off of their own room at once, and the one of a single thing in each room. Another room needs
    a yes, and so does the whole house. With no known room, each room is another one.
  - When nobody knows the room of a person who speaks, what starts something needs it too, unless they have said for which room it is
    (`guessed_room?`).
  - An activity that turns a whole room off needs it in every case, because its name does not say so.
  - What a file of the house says after `ask` needs a yes in every case.
  - A plug with `type: switch` can have anything in it, eg an aquarium. When a person speaks and has not named it, its Off needs a yes
    in each room, also in their own one (`plug_off?/1`). With `ask: no` in its file, it needs none.
  - So does an alarm in another room that the person has not named (`elsewhere`), because somebody else can count on it.
  - So does what a no in an earlier message has held back, when the person has not named it since (`after_a_no?`).
  - After a search, each push, each press and each change of the shopping list, of an alarm or of a timer needs it. A web page can
    hold an order for Claude that no person sees. In a later message, only what the person has not ordered there needs it, because a
    page can also hold an offer, and "Yes" is an answer to that.
  - Who writes a title or a line of the shopping list can put such words there too. After Claude has read some, a call needs a yes when
    it starts something, or changes an alarm or a timer, and the person has not ordered that. The sound, a pause of what plays, and
    each Off go on as before. A Play starts something where nothing plays. A player hears each key in its sleep, and its TV comes on
    with it. So while one of them can be off, each other key of the player starts something too.
  - Who says "Stop my timer" to a phone can mean one of the phone. So through Siri, each change of a timer needs a yes. For an alarm,
    `Orac.Alarms` looks first which one that is (`elsewhere`).
  - Through Siri, what gets hot goes on only after a yes, also when the person has named it, and also in a group or with an activity.
  - The question of a search leaves the home. So at a page, it needs a yes when it has a word from the shopping list that the person
    has not said (`from_the_list?`). A person who speaks hears the offer of a search before each one that they have not asked for.
  """
  @spec asks?(t(), person()) :: boolean()
  def asks?(%{yes?: true}, _person), do: false
  def asks?(%{elsewhere: [_ | _]}, _person), do: true
  def asks?(%{after_a_no?: true}, _person), do: true

  def asks?(%{act: :search, from_the_list?: from_the_list?}, {:page, _room_id}),
    do: from_the_list?

  # There are none at a page.
  def asks?(%{act: :timer}, {:page, _room_id}), do: false

  def asks?(%{siri?: true} = call, person),
    do:
      (call.act == :timer and changes?(call)) or heats?(call) or
        asks?(%{call | siri?: false}, person)

  def asks?(%{after_search?: true, act: act} = call, _person) when act in [:push, :press, :list],
    do: not reads?(call)

  def asks?(%{after_search?: true, act: act} = call, _person) when act in [:timer, :alarm],
    do: changes?(call)

  def asks?(%{after_reading?: true} = call, person),
    do: starts?(call) or changes?(call) or asks?(%{call | after_reading?: false}, person)

  def asks?(%{guessed_room?: true} = call, person),
    do: starts?(call) or asks?(%{call | guessed_room?: false}, person)

  def asks?(%{act: :push, tile: tile}, {:page, _room_id}), do: tile.claude_asks?

  def asks?(%{act: :push, tile: tile, room: room}, {:voice, here}),
    do:
      tile.asks? or
        (tile.claude_asks? and (room.house? or room.id != here or tile.goes_off != []))

  def asks?(%{act: :press, keys: keys, device: device, room: room} = call, {medium, _room_id}) do
    asks = asks(device || room.remote, medium)
    Enum.any?(keys, &(&1 in asks)) or (medium == :voice and plug_off?(call))
  end

  def asks?(_call, _person), do: false

  defp heats?(%{act: :push, tile: %{heats?: heats?}}), do: heats?

  defp heats?(%{act: :press, keys: keys, device: %{heats: heats}}),
    do: Enum.any?(keys, &(&1 in heats))

  defp heats?(_call), do: false

  # A new timer changes nothing that is there.
  defp changes?(%{act: :timer, timer: %{do: :start}}), do: false
  defp changes?(%{act: act} = call) when act in [:alarm, :timer], do: out_of_sight?(call)
  defp changes?(_call), do: false

  defp starts?(%{act: :push} = call), do: not room_off?(call)

  defp starts?(%{act: :press, keys: keys, device: device, room: room}),
    do: Enum.any?(keys, &starts?(&1, device || room.remote))

  defp starts?(_call), do: false

  defp starts?(key, nil), do: Key.starts?(key, nil)
  defp starts?(key, thing), do: Key.starts?(key, thing.state) or key in thing.starts

  # While nothing runs, a call can have only the keys of a classic remote.
  defp asks(nil, _medium), do: Enum.filter(Key.remote(), &Key.turns_off?/1)
  defp asks(%{asks: asks, off_keys: off_keys}, :page), do: asks ++ off_keys
  defp asks(%{asks: keys}, :voice), do: keys

  @doc """
  What a person calls the activity of a push, or the thing of a press: its name, and what it is. The room is not here, because "Yes, in the
  kitchen" names no thing.
  """
  @spec names(t()) :: [String.t()]
  def names(%{act: :push, tile: %{room_off?: false, name: name}}), do: [name]
  def names(%{act: :press, device: %{name: name, is: kinds}}), do: [name | kinds]
  def names(%{act: :press, room: %{remote: %{name: name}}}), do: [name]
  def names(_it_presses_nothing), do: []

  @doc """
  How it turns something, `:on` or `:off`, or `nil` when it does something else. A call that does both turns it off, because
  that is what a person has to know first.
  """
  @spec way(t()) :: :on | :off | nil
  def way(%{act: act}) when act in [:search, :list, :timer, :alarm], do: nil

  def way(call) do
    cond do
      turns_off?(call) -> :off
      turns_on?(call) -> :on
      true -> nil
    end
  end

  @doc """
  The way that a question about it can have: `:on` or `:off`, or `:stop` or `:cancel` for a timer or an alarm. It is `nil` too when the
  call has any other key, eg an Off and `Menu`. A yes is for all of its keys, so the question then has to name each one (`text/1`).
  """
  @spec way_in_question(t()) :: :on | :off | :stop | :cancel | nil
  def way_in_question(%{act: act} = call) when act in [:timer, :alarm] do
    case Map.fetch!(call, act) do
      %{do: what} when what in [:stop, :stop_all] -> :stop
      %{do: what} when what in [:cancel, :cancel_all] -> :cancel
      _it_goes_on -> nil
    end
  end

  def way_in_question(%{act: :press, keys: keys} = call) do
    case Enum.uniq_by(keys, &way(%{call | keys: [&1]})) do
      [_key] -> way(call)
      _more -> nil
    end
  end

  def way_in_question(call), do: way(call)

  defp turns_on?(%{act: :press, keys: keys, device: %{} = device}),
    do: Enum.any?(keys, &(Key.way(&1, device) == :on))

  defp turns_on?(_call), do: false

  # A file can also say that another key asks first, eg the one that records.
  defp turns_off?(%{act: :push, tile: %{turns_off?: turns_off?}}), do: turns_off?

  defp turns_off?(%{act: :press, keys: keys, device: device, room: room}),
    do: Enum.any?(keys, &turns_off?(&1, device || room.remote))

  # While nobody knows what the one key for on and off does, it counts as an Off.
  defp turns_off?(key, thing) when is_atom(key), do: Key.way(key, thing) in [:off, :either]

  # Only its command says it of a key that the files alone have.
  defp turns_off?(key, %{off_keys: off_keys}), do: key in off_keys

  @doc """
  Whether it changes something that no page of the rooms shows: an alarm, a timer or the shopping list. A look at these changes nothing.
  """
  @spec out_of_sight?(t()) :: boolean()
  def out_of_sight?(%{act: :alarm, alarm: %{do: what}}), do: what != :list
  def out_of_sight?(%{act: :timer, timer: %{do: what}}), do: what not in [:time_left, :list]
  def out_of_sight?(%{act: :list} = call), do: not reads?(call)
  def out_of_sight?(_call), do: false

  @doc """
  The names of what goes off with an activity that turns more off than its own room, eg the rooms of `Good Night`. It is empty
  for each other call.
  """
  @spec goes_off(t()) :: [String.t()]
  def goes_off(%{act: :push, tile: %{goes_off: names}}), do: names
  def goes_off(_call), do: []

  @doc "Those of these names that Claude never gets, as `Orac.House.Tile` says."
  @spec hidden(t()) :: [String.t()]
  def hidden(%{act: :push, tile: %{hidden: names}}), do: names
  def hidden(_call), do: []

  @doc "Whether it is the tile that turns its whole room off."
  @spec room_off?(t()) :: boolean()
  def room_off?(%{act: :push, tile: %{room_off?: room_off?}}), do: room_off?
  def room_off?(_call), do: false

  @doc """
  Whether it turns off a plug that can have anything in it, or a group with such a plug, and the person has not named it.
  `Orac.House.OnOff` says which keys do that. Only a person who speaks gets a question about it, because a page shows them what there is.
  """
  @spec plug_off?(t()) :: boolean()
  def plug_off?(%{act: :press, unnamed?: true, device: %{voice_asks: asks}, keys: keys}),
    do: Enum.any?(keys, &(&1 in asks))

  def plug_off?(_call), do: false

  @doc """
  Whether a no to the first call is also one to the second one: the first turns a whole room off, or is an activity that turns things
  off, and the second turns something off there that the person has not named. After "Turn the loft off", Claude can also turn the lamp of
  the loft off. When the person then says that the loft stays on, they mean the lamp too, also in a group of the whole house.
  """
  @spec holds_back?(t(), t()) :: boolean()
  def holds_back?(%{act: :push} = first, %{act: act, unnamed?: true} = call)
      when act in [:push, :press],
      do:
        (way(first) == :off or goes_off(first) != []) and way(call) == :off and
          (before?(first, call) or reaches_into?(call, first))

  def holds_back?(_first, _call), do: false

  # From outside of the room. Nobody can see here what an activity of the whole house turns off.
  defp reaches_into?(%{act: :push, room: %{house?: house?}}, _first), do: house?

  defp reaches_into?(%{device: %{members: members}}, %{room: %{devices: devices}}),
    do: Enum.any?(devices, &(&1.id in members))

  defp reaches_into?(_what_runs, _first), do: false

  @doc "Whether the app knows that what the call turns on or off is off now. What runs in a room is not off."
  @spec off?(t(), [Room.t()]) :: boolean()
  def off?(%{act: :push} = call, rooms),
    do: match?(%{turns_off?: true, state: :on}, tile_now(call, rooms))

  def off?(%{act: :press} = call, rooms), do: match?(%{off?: true}, device_now(call, rooms))
  def off?(%{act: act}, _rooms) when act in [:search, :list, :timer, :alarm], do: false

  @doc "Whether it turns something off that gets hot, and that is not off yet."
  @spec still_hot?(t(), [Room.t()]) :: boolean()
  def still_hot?(%{act: :press, device: %{} = device} = call, rooms),
    do: way(call) == :off and not off?(call, rooms) and gets_hot?(device, rooms)

  def still_hot?(_call, _rooms), do: false

  @doc "Whether this device gets hot. In a group, one such thing is enough."
  @spec gets_hot?(Device.t(), [Room.t()]) :: boolean()
  def gets_hot?(%{is: is, members: members}, rooms) do
    in_it = for room <- rooms, device <- room.devices, device.id in members, do: device.is
    Enum.any?([is | in_it], &("heater" in &1))
  end

  @doc "The tile of the call as it is now, or `nil` when it is gone."
  @spec tile_now(t(), [Room.t()]) :: Tile.t() | nil
  def tile_now(%{room: %{id: room}, tile: %{id: id}}, rooms),
    do: Enum.find(in_room(rooms, room, :tiles), &(&1.id == id))

  @doc "The device of the call as it is now, or `nil` when it has none, or when that one is gone."
  @spec device_now(t(), [Room.t()]) :: Device.t() | nil
  def device_now(%{device: nil}, _rooms), do: nil

  def device_now(%{room: %{id: room}, device: %{id: id}}, rooms),
    do: Enum.find(in_room(rooms, room, :devices), &(&1.id == id))

  defp in_room(rooms, id, what),
    do: Enum.find_value(rooms, [], &if(&1.id == id, do: Map.fetch!(&1, what)))

  @typedoc """
  Why nothing went out. With `{:cannot_turn_on, names}`, these things are off, and Home Assistant cannot turn them on. Claude never gets
  a name in `{:hidden, name}`, as `Orac.House.Tile` says.
  """
  @type refusal ::
          House.refusal() | {:cannot_turn_on, [String.t() | {:hidden, String.t()}, ...]}

  @doc """
  Why nothing went out for this call. `reason` is what the house says, and it has no names. The tile and the device have them, in `rooms`
  as they are now.
  """
  @spec why_not(t(), reason :: House.refusal(), [Room.t()]) :: refusal()
  def why_not(call, :no_answer, rooms) do
    case cannot_turn_on(call, rooms) do
      [] -> :no_answer
      names -> {:cannot_turn_on, names}
    end
  end

  def why_not(_call, reason, _rooms), do: reason

  defp cannot_turn_on(%{act: :push} = call, rooms) do
    case tile_now(call, rooms) do
      %{cannot_turn_on: names, hidden: hidden} ->
        for name <- names, do: if(name in hidden, do: {:hidden, name}, else: name)

      nil ->
        []
    end
  end

  # Another key does not turn it on, so its reason is another one.
  defp cannot_turn_on(%{act: :press, keys: keys} = call, rooms) do
    case device_now(call, rooms) do
      %{cannot_turn_on?: true, name: name} -> if :power_on in keys, do: [name], else: []
      _another_reason -> []
    end
  end

  @doc """
  Whether a key of the call that does not work yet still comes, because what starts in the room needs a moment. `why` is what `why_not/3`
  says of the key.

  A light that does not answer has nothing to do with that. An activity whose player is away does not start.
  """
  @spec comes?(t(), why :: refusal(), [Room.t()]) :: boolean()
  def comes?(_call, :changing, _rooms), do: true
  def comes?(%{device: %{state: now}}, _why, _rooms) when now != nil, do: false

  def comes?(%{room: %{id: id}}, :no_answer, rooms) do
    case Enum.find(rooms, &(&1.id == id)) do
      %{answering?: true, remote: %{id: runs}, tiles: tiles} ->
        Enum.any?(tiles, &(&1.id == runs and &1.answering?))

      _nothing_starts_there ->
        false
    end
  end

  def comes?(_call, _why, _rooms), do: false

  @doc "The level of the sound before the keys of this call, or `:unknown`. It is `nil` when none of them changes it."
  @spec level(t(), [Room.t()]) :: 0..100 | :unknown | nil
  def level(%{keys: keys, room: %{id: id}}, rooms) do
    if Enum.any?(keys, &(&1 in Key.sound())) do
      case Enum.find(rooms, &(&1.id == id)) do
        %{volume: %{level: level}} -> level
        _nobody_knows_it -> :unknown
      end
    end
  end

  @doc """
  The calls of this person in the order in which to do them.

  One that needs a yes can wait for a minute. So the others go before it, but not those of the same room: there, the
  order can matter, eg off and then an activity. For an activity that turns rooms off, it matters in each room, eg for "good
  night, but leave the hall light on". A light, a plug and a group go on and off by themselves. So a lamp does not wait for the
  freezer in its room, or for the TV, and only what Claude wants of the same thing waits behind it. What waits, and needs no yes
  itself, goes right behind what it waits for. So after a yes to a room, its lamp goes off at once.

  A key for what runs, eg the arrows of a TV, can wait for half a minute until that has started, and a new sentence of the person ends
  that. So each push and each press that does not belong to it goes before it, eg the Off of a heater. Else nobody would hear that the
  heater is still on.

  A timer and an alarm come first, and then a change of the shopping list, because each takes only a moment. Home Assistant can take a
  while for the weather, and the web takes some seconds. So a lamp goes on before that.

  Of the timers and the alarms, a new one comes after the others. Else "Cancel all alarms, and wake me at eight" could take the new one
  away too. But after an alarm for some days of the week, a wish for one day can be about that one, eg "Each weekday at seven, but not
  tomorrow". So an alarm for some days comes before such a wish, and each other new one still comes after it. And of two alarms that
  change, the one goes first that has the new time of the other one (`Orac.Chat.AlarmCall.before?/2`). The question which ones are there
  comes last.

  Of the calls that need a yes, the ones for a timer or an alarm come first, in the same order. A person who does not answer the first
  question never hears the next one, and then nobody would tell them that their alarm is as it was.

  By voice, the Off of a plug that the person has not named comes last of all, and only what Claude wants of the same plug waits behind
  it. So when nobody answers, everything else is done. And what a no to a whole room holds back (`holds_back?/2`) waits behind the question
  about that room, also when Claude has put it first.
  """
  @spec in_order([t()], person()) :: [t()]
  def in_order(calls, {medium, _room_id} = person) do
    {timers, calls} =
      Enum.split_with(calls, &(&1.act in [:timer, :alarm] and not asks?(&1, person)))

    slow? = &(&1.act in [:weather, :search] or (&1.act == :list and reads?(&1)))
    {slow, calls} = Enum.split_with(calls, slow?)
    {changes, calls} = Enum.split_with(calls, &(&1.act == :list and not asks?(&1, person)))
    {plugs, calls} = take_out(calls, &(medium == :voice and plug_off?(&1)))

    {at_once, later} =
      calls
      |> behind_their_rooms(person)
      |> Enum.reduce({[], []}, fn call, {at_once, later} ->
        waits_for? = &(before?(&1, call) or holds_back?(&1, call))
        {others, before} = Enum.split_while(later, &(not waits_for?.(&1)))

        cond do
          asks?(call, person) -> {at_once, [call | later]}
          before == [] -> {[call | at_once], later}
          true -> {at_once, others ++ [call | before]}
        end
      end)

    {ask, later} = later |> Enum.reverse() |> Enum.split_with(&(&1.act in [:timer, :alarm]))
    at_once = at_once |> Enum.reverse() |> keys_last()
    in_turn(timers) ++ changes ++ at_once ++ slow ++ in_turn(ask) ++ later ++ plugs
  end

  defp keys_last(calls) do
    {done, keys} =
      Enum.reduce(calls, {[], []}, fn call, {done, keys} ->
        if call.act == :press and not by_itself?(call) do
          {done, [call | keys]}
        else
          {behind, before} = Enum.split_while(keys, &overtakes?(call, &1))
          {[call | before ++ done], behind}
        end
      end)

    Enum.reverse(keys ++ done)
  end

  # What turns another room off can also be for what these keys are for.
  defp overtakes?(%{act: :push, room: %{house?: true}}, _key), do: false
  defp overtakes?(%{act: :push, tile: %{goes_off: [_ | _]}}, _key), do: false
  defp overtakes?(%{act: act} = call, key), do: act in [:push, :press] and not before?(key, call)

  defp behind_their_rooms(calls, person) do
    for room <- calls, asks?(room, person), reduce: calls do
      calls ->
        {before, [_room | others]} = Enum.split_while(calls, &(&1 != room))
        {held_back, before} = take_out(before, &holds_back?(room, &1))
        before ++ [room | held_back] ++ others
    end
  end

  # With such a call goes each later one for the same device, because an On behind an Off has to stay there.
  defp take_out(calls, which?) do
    {{out, _devices}, others} =
      Enum.reduce(calls, {{[], []}, []}, fn call, {{out, devices}, others} ->
        if which?.(call) or Enum.any?(devices(call), &(&1 in devices)),
          do: {{[call | out], devices(call) ++ devices}, others},
          else: {{out, devices}, [call | others]}
      end)

    {Enum.reverse(out), Enum.reverse(others)}
  end

  # Its device, and each one in it when it is a group.
  defp devices(%{act: :press, device: %{id: id, members: members}}), do: [id | members]
  defp devices(_no_device), do: []

  defp in_turn(timers) do
    {turns, _for_days?} =
      Enum.map_reduce(timers, false, fn call, for_days? ->
        {{turn(call, for_days?), call},
         for_days? or match?(%{alarm: %{do: :set, each: [_ | _]}}, call)}
      end)

    turns
    |> Enum.sort_by(fn {turn, _call} -> turn end)
    |> Enum.chunk_by(fn {turn, _call} -> turn end)
    |> Enum.flat_map(fn turns -> free_first(for {_turn, call} <- turns, do: call) end)
  end

  defp turn(%{act: :timer, timer: %{do: what}}, _for_days?), do: turn(what)
  defp turn(%{alarm: %{do: :set, each: [_ | _]}}, _for_days?), do: 3

  defp turn(%{alarm: %{do: what, day: day, old_day: old_day}}, true)
       when what in [:change, :cancel, :cancel_all] and (day != nil or old_day != nil),
       do: 4

  defp turn(%{act: :alarm, alarm: %{do: what}}, _for_days?), do: turn(what)

  defp turn(all) when all in [:stop_all, :cancel_all], do: 1
  defp turn(new) when new in [:start, :set], do: 5
  defp turn(question) when question in [:time_left, :list], do: 6
  defp turn(_a_change), do: 2

  # When each one waits for another one, eg because two alarms change places, the order of Claude counts.
  defp free_first([]), do: []

  defp free_first(calls) do
    first = Enum.find(calls, hd(calls), &free?(&1, List.delete(calls, &1)))
    [first | free_first(List.delete(calls, first))]
  end

  defp free?(%{alarm: %{} = wish}, others),
    do: not Enum.any?(others, &(&1.alarm != nil and AlarmCall.before?(&1.alarm, wish)))

  defp free?(_a_timer, _others), do: true

  # Whether the first one has to be done before the later one.
  defp before?(%{act: :push, tile: %{goes_off: [_ | _]}}, _later), do: true

  defp before?(call, later) do
    if by_itself?(call) or (call.act == :press and by_itself?(later)),
      do: Enum.any?(devices(call), &(&1 in devices(later))),
      else: match?(%{room: %{house?: true}}, call) or room_id(call) == room_id(later)
  end

  defp by_itself?(%{act: :press, device: %{by_itself?: by_itself?}}), do: by_itself?
  defp by_itself?(_call), do: false

  @doc "What a press belongs to, as `Orac.House.tap/3` takes it."
  @spec target(t()) :: Orac.House.target()
  def target(%{room: room, device: nil}), do: room.id
  def target(%{room: room, device: device}), do: {room.id, device.id}

  @doc "What it does, in the words of the page, eg `\"Watch Apple TV\"` or `\"Volume up × 3\"`."
  @spec text(t()) :: String.t()
  def text(%{act: :push, tile: tile}), do: tile.name

  def text(%{act: :press, keys: keys, device: device, room: room}) do
    words = words(device || room.remote)

    keys
    |> Enum.chunk_by(& &1)
    |> Enum.map_join(", ", fn
      [key] -> word(key, words)
      [key | _more] = same -> "#{word(key, words)} × #{length(same)}"
    end)
  end

  # What a device or an activity calls its keys. While nothing runs, there are only the words of a remote.
  defp words(nil), do: %{}
  defp words(%{words: words}), do: words

  defp word(key, words), do: words[key] || Key.label(key)

  defp room_id(%{room: nil}), do: nil
  defp room_id(%{room: room}), do: room.id

  defp check("look", %{"room" => id}, rooms) do
    with {:ok, room} <- find(rooms, id, "room"), do: {:ok, act: :look, room: room}
  end

  defp check("look", _all_rooms, _rooms), do: {:ok, act: :look}
  defp check("weather", _nothing, _rooms), do: {:ok, act: :weather}

  defp check("search", input, _rooms) do
    with "" <> question <- input["question"],
         question = String.trim(question),
         true <- question != "" and String.length(question) <= @longest_question do
      {:ok, act: :search, question: question}
    else
      _none_or_too_long ->
        {:error, "Give one question, with #{@longest_question} characters at most."}
    end
  end

  defp check("shopping_list", input, _rooms) do
    with {:ok, add} <- things(input["add"]),
         {:ok, take_off} <- things(input["take_off"]),
         do: {:ok, act: :list, add: add, take_off: take_off}
  end

  defp check("timer", input, _rooms) do
    with {:ok, what} <- one_of(@timers, input["do"]),
         {:ok, seconds} <- seconds(input, what),
         {:ok, name} <- name(input["name"]),
         do: {:ok, act: :timer, timer: %{do: what, seconds: seconds, name: name}}
  end

  defp check("alarm", input, rooms) do
    with {:ok, room} <- named_room(rooms, input["room"]),
         {:ok, what} <- one_of(AlarmCall.wishes(), input["do"]),
         {:ok, wish} <- AlarmCall.read(what, input, room),
         do: {:ok, act: :alarm, alarm: wish}
  end

  defp check("push_tile", input, rooms) do
    with {:ok, room} <- room(rooms, input["room"], :tiles, input["tile"]),
         {:ok, tile} <- find(room.tiles, input["tile"], "tile") do
      {:ok, act: :push, room: room, tile: tile}
    end
  end

  defp check("press_keys", input, rooms) do
    with {:ok, room} <- room(rooms, input["room"], :devices, input["device"]),
         {:ok, device} <- device(room, input["device"]),
         {:ok, keys} <- keys(input["keys"], device, room.remote) do
      {:ok, act: :press, room: room, device: device, keys: keys}
    end
  end

  defp check(name, _input, _rooms), do: {:error, "There is no tool #{inspect(name)}."}

  defp things(nil), do: {:ok, []}

  defp things(names) when is_list(names) and length(names) <= @most_things do
    texts =
      for "" <> name <- names,
          {:ok, %{text: text}} <- [TypedText.new(String.trim(name))],
          do: text

    if length(texts) == length(names), do: {:ok, texts}, else: no_things()
  end

  defp things(_no_list_or_too_long), do: no_things()

  defp no_things do
    {:error,
     "Give a list of #{@most_things} things at most, each of them with 1 to #{TypedText.longest()} characters."}
  end

  # What Claude wants of a timer or an alarm.
  defp one_of(wishes, word) do
    case Enum.find(wishes, &(to_string(&1) == word)) do
      nil -> {:error, "Give `do` as one of: #{Enum.join(wishes, ", ")}."}
      what -> {:ok, what}
    end
  end

  defp seconds(_input, what) when what not in @how_long, do: {:ok, 0}

  # "Half an hour" can come as a part of an hour.
  defp seconds(input, _what) do
    parts = [{input["hours"], 3_600}, {input["minutes"], 60}, {input["seconds"], 1}]
    counts = for {count, _unit} <- parts, count != nil, do: count

    with true <- Enum.all?(counts, &(is_number(&1) and &1 >= 0)),
         seconds = round(Enum.sum(for {count, unit} <- parts, count, do: count * unit)),
         true <- seconds in 1..(@longest_timer * 3_600) do
      {:ok, seconds}
    else
      _none_or_too_long ->
        {:error,
         "Say how long, with hours, minutes or seconds. #{@longest_timer} hours is the most."}
    end
  end

  defp name(nil), do: {:ok, nil}

  defp name(name) do
    with "" <> name <- name,
         {:ok, %{text: name}} <- TypedText.new(String.trim(name)) do
      {:ok, name}
    else
      {:error, :empty} ->
        {:ok, nil}

      _too_long_or_no_text ->
        {:error, "Give a name of #{TypedText.longest()} characters at most."}
    end
  end

  defp named_room(_rooms, nil), do: {:ok, nil}
  defp named_room(rooms, id), do: with({:ok, room} <- find(rooms, id, "room"), do: {:ok, room.id})

  # The room with this id. When the call names none, it is the one that has the tile or the device.
  defp room(rooms, nil, what, id) do
    case Enum.find(rooms, fn room -> Enum.any?(Map.fetch!(room, what), &(&1.id == id)) end) do
      nil -> find(rooms, nil, "room")
      room -> {:ok, room}
    end
  end

  defp room(rooms, id, _what, _id), do: find(rooms, id, "room")

  defp find(things, id, kind) do
    case Enum.find(things, &(&1.id == id)) do
      nil -> {:error, "There is no #{kind} #{inspect(id)} there. There is: #{ids(things)}."}
      thing -> {:ok, thing}
    end
  end

  defp ids([]), do: "none"
  defp ids(things), do: Enum.map_join(things, ", ", & &1.id)

  defp device(_room, nil), do: {:ok, nil}

  defp device(room, id) do
    with {:ok, %{push: :names, name: name}} <- find(room.devices, id, "device"),
         do: {:error, "#{name} has no keys yet, because nobody has said what it switches."}
  end

  # An activity can start only by the call before this one. So each key of a classic remote is fine, also one that the
  # activity does not have.
  defp keys([_ | _] = names, device, remote) when length(names) <= @most_keys do
    {there, whose} =
      cond do
        device -> {device.has, device.name}
        remote -> {Key.remote() ++ remote.has, "what runs in a room"}
        true -> {Key.remote(), "what runs in a room"}
      end

    by_name = Map.new(there, &{&1 |> to_string() |> names_for_claude(), &1})
    names = for name <- names, do: if(is_binary(name), do: names_for_claude(name), else: name)

    case Enum.reject(names, &is_map_key(by_name, &1)) do
      [] -> {:ok, Enum.map(names, &one_way(by_name[&1], device))}
      unknown -> {:error, "#{inspect(unknown)}: no such key for #{whose}."}
    end
  end

  defp keys(_none_or_too_many, _device, _remote),
    do: {:error, "Give 1 to #{@most_keys} keys in a list."}

  # The one key for on and off gets its way here, before anybody asks about it. Later it could go the other way, because the thing can
  # change before the "yes" of the person, or by a key in front of this one.
  defp one_way(:power, %{has: has} = device) do
    way = if Key.way(:power, device) == :on, do: :power_on, else: :power_off
    if way in has, do: way, else: :power
  end

  defp one_way(key, _device), do: key
end
