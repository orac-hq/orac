defmodule Orac.House.OnOff do
  @moduledoc """
  What goes on and off: a light, a plug, and a group of them. This says what a push and each key do there, and what a
  screen shows.

  - A push turns a thing off that is on, and else it turns the thing on. While that is on its way, another push sends the
    same once more, and never the opposite.
  - A group is on while anything in it is on. A push then turns all of it off, and else all of it on. A thing that is so
    already gets nothing.
  - A group leaves a thing alone that does not answer, and one that asks before its Off, eg a freezer. One that asks before
    its On, eg a fan heater, goes off with the group and never comes on with it.
  - Brighter and darker change the lights that are on, each from its own level. Darker stops at the lowest level, and it
    turns no light off. When no light with a level is on, brighter turns all of these on, at the lowest one.
  - A colour goes to the lights that are on and have it. When none of them is on, it turns on all that have it.

  Home Assistant says what a light can do, eg that it has a level. The file of the light, and the one of a group, can take
  a part of that away. So a lamp in a smart plug has On and Off, and nothing more.

  Some things cannot say whether they are on, eg a plug that gets its orders by radio. Nobody knows what a push would do
  there. So the tile only opens a panel, with On and Off. The tile of a group does that too while it is off, if each thing in
  it asks before its On.

  A file can say that a key asks first, eg `ask: Off` for a freezer. `asks?/3` says when that is so now. Beside that, a push
  and a key do the same there as everywhere.

  A plug with `type: switch` can have anything in it, eg an aquarium. A person who says "Turn everything off" may not think of it. So
  `device/2` also says which keys turn such a plug off. By voice, these need a yes when the person has not named the thing, and
  `Orac.Chat.Call` asks for it. A group with such a plug has them too. With `ask: no` in the file of the plug, or of the group,
  nobody has to answer.

  A file can also say how long a thing may stay on, with `off after`. The count starts when Home Assistant saw the thing go
  on, by whatever that was, and it ends only when the thing says that it is off. A group with that line has it for each thing
  in it that it turns off. With several such times, the shortest one counts.

  A switch can open a gate. Until its file says what it is, it has a tile where a person can say so, and nothing else: no
  push and no key does anything there, and it is in no group. An outlet works at once.
  """

  alias Orac.{Clock, Files, House}
  alias Orac.Files.Type
  alias Orac.House.{Appliance, Heard, Key, Light, Panel, Wanted}

  @enforce_keys [:id, :folder, :name, :is, :type, :parts]
  defstruct [
    :id,
    :folder,
    :name,
    :is,
    :type,
    :parts,
    named?: true,
    group?: false,
    show?: true,
    rows: [],
    standard: []
  ]

  @typedoc """
  One entity of Home Assistant that goes on and off. A chandelier has several, and so has a group.

  `of` and `name` are the device that has it, and `show?` says whether a person sees that one. `keys` has what its file
  leaves in, and in a group only what the group may do with it. `asks?` is for one that asks before it goes on or off,
  `plain?` for a plug of which its file says only that it is a `switch`, and `hot?` for one that gets hot. `off_after` is how many
  seconds it may stay on.
  """
  @type part :: %{
          entity: String.t(),
          of: String.t(),
          name: String.t(),
          keys: [Key.t() | String.t()],
          asks?: boolean(),
          plain?: boolean(),
          hot?: boolean(),
          show?: boolean(),
          off_after: pos_integer() | nil
        }

  @type t :: %__MODULE__{
          id: String.t(),
          folder: String.t(),
          name: String.t(),
          is: [String.t()],
          type: Type.t(),
          parts: [part(), ...],
          named?: boolean(),
          group?: boolean(),
          show?: boolean(),
          rows: [[Panel.draft()]],
          standard: [[Panel.draft()]]
        }

  @typedoc "Since when each light and each plug is on, by its entity."
  @type on_since :: %{(entity :: String.t()) => DateTime.t()}

  @typedoc "What Orac knows now, as `Orac.House.State` has it. It has heard of each entity of the thing."
  @type known :: %{
          :linked? => boolean(),
          :heard => %{(entity :: String.t()) => House.State.heard()},
          :wanted => Wanted.t(),
          :on_since => on_since(),
          :over => on_since(),
          optional(atom()) => term()
        }

  @typedoc "The actions to send, and what a person then wants."
  @type result ::
          {:ok, [Orac.HomeAssistant.action()], Wanted.t()} | {:error, House.refusal()}

  # The first words of the entities that only go on and off, and that open nothing. Their actions begin with the same ones.
  @kinds ~w(light. switch.)

  @power Key.power()
  @levels Key.level()
  @blocks [:brightness, :colours]

  @doc "Whether this entity or this action is one of a light or a plug, eg `\"light.porch\"` or `\"switch.turn_on\"`."
  @spec of_light?(String.t()) :: boolean()
  def of_light?(name), do: String.starts_with?(name, @kinds)

  @doc """
  Everything among these devices that goes on and off. The devices are those of the whole house, because a group can have
  things of several rooms.
  """
  @spec all([Files.Device.t()]) :: [t()]
  def all(devices) do
    single = for device <- devices, single?(device), into: %{}, do: {device.id, single(device)}
    named = Map.filter(single, fn {_id, one} -> one.named? end)
    all = for device <- devices, one = single[device.id] || group(device, named), do: one
    limits = limits(all)

    for one <- all,
        parts = Enum.map(one.parts, &%{&1 | off_after: limits[&1.entity]}),
        do: %{one | parts: parts}
  end

  # How long each entity may stay on.
  defp limits(all) do
    for %{type: %{off_after: time}} = one when time != nil <- all,
        %{entity: entity} <- acting(one),
        reduce: %{},
        do: (limits -> Map.update(limits, entity, time, &min(&1, time)))
  end

  defp single?(%{entities: entities, type: type} = device) do
    entities != [] and "power" in type.can and not Appliance.one?(device) and
      Enum.all?(entities, &of_light?/1)
  end

  defp single(device) do
    part = %{
      of: device.id,
      name: device.name,
      keys: keys(device.type),
      asks?: Type.asks_first?(device.type, :power),
      plain?: plain?(device.type),
      hot?: "heater" in device.type.is,
      show?: device.show?,
      off_after: nil
    }

    parts = for entity <- device.entities, do: Map.put(part, :entity, entity)
    %{new(device, parts) | named?: device.named? or device.outlet?}
  end

  defp group(%{members: members} = device, single) do
    case for(id <- members, one <- List.wrap(single[id]), do: one) do
      [] -> nil
      things -> group(device, things, Enum.flat_map(things, &in_group/1))
    end
  end

  defp group(device, [%{is: is} | others], parts) do
    all_are = Enum.filter(is, fn type -> Enum.all?(others, &(type in &1.is)) end)
    %{new(device, parts) | group?: true, is: device.type.is ++ all_are}
  end

  # A push on a group asks nobody about a thing in it. So the group does not do what that thing asks before.
  defp in_group(%{type: type, parts: parts}),
    do: for(part <- parts, do: %{part | keys: keys_in_group(part.keys, type)})

  defp keys_in_group(keys, type) do
    cond do
      Type.asks_first?(type, :power_off) -> []
      Type.asks_first?(type, :power_on) -> Enum.filter(keys, &(&1 == :power_off))
      true -> Enum.reject(keys, &Type.asks_first?(type, &1))
    end
  end

  defp new(device, parts) do
    %__MODULE__{
      id: device.id,
      folder: device.folder,
      name: device.name,
      is: device.type.is,
      type: device.type,
      parts: parts,
      show?: device.show?,
      rows: device.rows,
      standard: device.standard
    }
  end

  defp keys(type), do: for(%{key: key} <- type.keys, do: key)

  @doc "Every entity of the thing."
  @spec entities(t()) :: [String.t()]
  def entities(%{parts: parts}), do: for(%{entity: entity} <- parts, do: entity)

  @doc "The thing with only those of its entities that are there, or `nil` when none is."
  @spec only(t(), (entity :: String.t() -> boolean())) :: t() | nil
  def only(thing, there?) do
    case Enum.filter(thing.parts, &there?.(&1.entity)) do
      [] -> nil
      parts -> %{thing | parts: parts}
    end
  end

  @doc "The entities that On or Off of the thing is for. In a group, that is not each one."
  @spec turned(t(), :power_on | :power_off) :: [entity :: String.t()]
  def turned(thing, key), do: for(%{entity: entity} <- with_key(thing, key), do: entity)

  @doc "The name of the device with this entity, or `nil` when it is not a part of the thing."
  @spec name_of(t(), entity :: String.t()) :: String.t() | nil
  def name_of(%{parts: parts}, entity),
    do: Enum.find_value(parts, &if(&1.entity == entity, do: &1.name))

  @doc "The ids of what the page of a group shows."
  @spec on_its_page(t()) :: [String.t()]
  def on_its_page(%{rows: rows, standard: standard} = thing) do
    %{rows: rows} = Panel.new(rows, standard, %{tiles: tiles(thing)})
    for {:tile, id, _word} <- List.flatten(rows), do: id
  end

  @doc "The keys that the thing can have by its files. Home Assistant says later which levels and colours a light has."
  @spec can(t()) :: [Key.t()]
  def can(thing) do
    left_in(
      thing,
      Enum.flat_map(acting(thing), fn
        %{entity: "light." <> _id, keys: keys} -> keys
        %{keys: keys} -> Enum.filter(keys, &(&1 in [:power_on, :power_off]))
      end)
    )
  end

  @doc "The blocks that its panel can have with these keys."
  @spec blocks([Key.t()]) :: [Panel.block()]
  def blocks(keys), do: Enum.filter(@blocks, &in_block?(&1, keys))

  @doc "The thing as a screen shows it."
  @spec device(t(), known()) :: House.Device.t()
  def device(%{named?: false} = thing, _known) do
    %House.Device{
      id: thing.id,
      name: thing.name,
      is: thing.is,
      by_itself?: true,
      has: [],
      keys: [],
      off?: false,
      volume: nil,
      push: :names
    }
  end

  def device(thing, known) do
    has = has(thing, known)
    opens? = opens?(thing, known)
    words = Type.own_words(thing.type, has)
    state = state(thing, known)
    asks = Enum.filter(has, &asks?(thing, &1, known))
    keys = Enum.filter(has, &match?({:ok, _actions, _wanted}, press(&1, thing, known)))

    %House.Device{
      id: thing.id,
      name: thing.name,
      is: thing.is,
      by_itself?: true,
      state: state,
      members: tiles(thing),
      has: has,
      keys: keys,
      starts: Enum.filter(keys -- @power, &lights_up?(&1, thing, known)),
      asks: asks,
      voice_asks: Enum.filter(has -- asks, &voice_asks?(thing, &1, known)),
      heats: Enum.filter(has, &heats?(thing, &1, known)),
      off?: state == :off,
      turns: if(state != :no_answer and not opens?, do: turns(thing, known)),
      volume: nil,
      panel: panel(thing, has, words, opens?),
      words: words,
      push: what_a_push_does(thing, known),
      levels: levels(thing, has, known),
      chosen: chosen(thing, has, known),
      off_at: off_at(thing, known)
    }
  end

  defp turns(thing, known), do: if(goes_on?(thing, known), do: :on, else: :off)

  defp what_a_push_does(thing, known) do
    cond do
      opens?(thing, known) -> :opens
      asks?(thing, :push, known) -> :asks
      true -> :acts
    end
  end

  @doc "A push on the tile of the thing. It does nothing where the tile only opens a panel."
  @spec push(t(), known()) :: result()
  def push(%{named?: false}, _known), do: {:error, :not_named}

  def push(thing, known),
    do: if(opens?(thing, known), do: {:error, :unknown_tile}, else: toggle(thing, known))

  @doc "A key of the thing that goes down, or that repeats."
  @spec key(t(), Key.t() | String.t(), known()) :: result()
  def key(%{named?: false}, _key, _known), do: {:error, :not_named}

  def key(thing, key, known),
    do: if(key in has(thing, known), do: press(key, thing, known), else: {:error, :no_such_key})

  @doc """
  Whether a push or this key needs the yes of a person first now, because the file of the thing says so.

  Nobody has to say yes to what sends nothing, eg the Off of a thing that is off. The same holds for what is on its way
  already, so a person who said yes can send it once more.
  """
  @spec asks?(t(), :push | Key.t() | String.t(), known()) :: boolean()
  def asks?(%{named?: false}, _push_or_key, _known), do: false
  def asks?(thing, :push, known), do: asks?(thing, :power, known)

  def asks?(thing, key, known) do
    file_asks?(thing, key, known) and
      match?({:ok, [_ | _], _wanted}, press(key, thing, known))
  end

  # The key between brighter and darker does what On or Off does.
  defp file_asks?(thing, :power, known),
    do: file_asks?(thing, if(goes_on?(thing, known), do: :power_on, else: :power_off), known)

  defp file_asks?(thing, key, known) when key in [:power_on, :power_off],
    do:
      Type.asks_first?(thing.type, key) and
        last_push(thing, known) != {:changing, key == :power_on}

  # Any other key can turn a light on too.
  defp file_asks?(thing, key, known),
    do:
      Type.asks_first?(thing.type, key) or
        (Type.asks_first?(thing.type, :power_on) and lights_up?(key, thing, known))

  # A heater is a switch too, but its type says what it is.
  defp plain?(%{is: is, never_asks?: never_asks?}),
    do: "switch" in is and "heater" not in is and not never_asks?

  # Whether this key turns a plug off that can have anything in it. One that cannot say whether it is on counts as on.
  defp voice_asks?(%{type: %{never_asks?: true}}, _key, _known), do: false

  defp voice_asks?(thing, key, known) do
    turns_off?(thing, key, known) and last_push(thing, known) != {:changing, false} and
      Enum.any?(with_key(thing, :power_off), &(&1.plain? and says(&1, known) in [:on, :unknown])) and
      match?({:ok, [_ | _], _wanted}, press(key, thing, known))
  end

  defp turns_off?(_thing, :power_off, _known), do: true
  defp turns_off?(thing, :power, known), do: not goes_on?(thing, known)
  defp turns_off?(_thing, _key, _known), do: false

  @doc """
  Whether this key turns something on that gets hot. In a group, one such thing is enough. One that cannot say whether it is on counts as
  off, and so does one whose Off is on its way. What is on already, or on its way, gets no hotter.
  """
  @spec heats?(t(), Key.t() | String.t(), known()) :: boolean()
  def heats?(thing, key, known) do
    turns_on?(thing, key, known) and
      Enum.any?(with_key(thing, :power_on), &gets_hot?(&1, known)) and
      match?({:ok, [_ | _], _wanted}, press(key, thing, known))
  end

  defp gets_hot?(%{hot?: false}, _known), do: false

  defp gets_hot?(part, known) do
    case Wanted.on_its_way(known.wanted, part.entity) do
      %{on?: goes_on?} when goes_on? != nil -> not goes_on?
      _none_or_a_level -> says(part, known) in [:off, :unknown]
    end
  end

  defp turns_on?(_thing, :power_on, _known), do: true
  defp turns_on?(thing, :power, known), do: goes_on?(thing, known)
  defp turns_on?(_thing, _key, _known), do: false

  @doc """
  How far the thing is with On or Off, as a part of something bigger: it is `:on` when the thing is as this key wants it. A
  thing that is on is as On wants it, also a group with only one lamp on. It is `nil` when nobody knows.
  """
  @spec step(t(), :power_on | :power_off, known()) ::
          :on | :off | :changing | :failed | :no_answer | nil
  def step(thing, key, known) do
    on? = key == :power_on
    thing = %{thing | parts: with_key(thing, key)}
    said = for part <- thing.parts, do: says(part, known)

    case {last_push(thing, known), Enum.uniq(said)} do
      {_push, [:no_answer]} -> :no_answer
      {{:changing, ^on?}, _said} -> :changing
      {{:changing, _the_opposite}, _said} -> :off
      {{:failed, ^on?}, _said} -> :failed
      {_no_push, said} -> so_far(on?, :on in said, :off in said)
    end
  end

  defp so_far(true, true, _some_are_off?), do: :on
  defp so_far(true, false, true), do: :off
  defp so_far(false, true, _some_are_off?), do: :off
  defp so_far(false, false, true), do: :on
  defp so_far(_on?, false, false), do: nil

  @doc "The entities of the thing that go off by themselves, each with the moment for that."
  @spec off_times(t(), known()) :: [{entity :: String.t(), DateTime.t()}]
  def off_times(%{parts: parts}, known),
    do: for(part <- parts, moment = goes_off(part, known), do: {part.entity, moment})

  @doc "Turns an entity of the thing off, because its time is over."
  @spec time_over(t(), entity :: String.t(), known()) :: {Orac.HomeAssistant.action(), Wanted.t()}
  def time_over(%{id: id, parts: parts}, entity, known) do
    part = Enum.find(parts, &(&1.entity == entity))

    {action(part, false, %{}),
     Wanted.turn(known.wanted, entity, false, report(part, known), [id])}
  end

  # ---- What the parts say

  # Nobody knows it of a part that Home Assistant only guesses at, or that has not said yet whether it is on.
  defp says(%{entity: entity}, known) do
    report = Heard.now(known, entity)

    cond do
      report == nil -> :no_answer
      not sure?(report) -> :unknown
      report.state == "on" -> :on
      true -> :off
    end
  end

  defp sure?(%{attributes: %{"assumed_state" => true}}), do: false
  defp sure?(%{state: state}), do: state in ["on", "off"]

  # The parts that a push is for. A group leaves one alone for which it has no key, so that one has only its own tile.
  defp acting(%{named?: false}), do: []
  defp acting(%{group?: true, parts: parts}), do: Enum.reject(parts, &(&1.keys == []))
  defp acting(%{parts: parts}), do: parts

  # The parts for which On or Off is.
  defp with_key(thing, key), do: Enum.filter(acting(thing), &(key in &1.keys))

  defp any_on?(thing, known), do: Enum.any?(acting(thing), &(says(&1, known) == :on))

  # Nobody knows what a push would do, or it has nothing to turn on. A part that does not answer now is as it was before.
  defp opens?(thing, known) do
    Enum.all?(acting(thing), fn part ->
      report = report(part, known)
      not sure?(report) and report.state != "unavailable"
    end) or (with_key(thing, :power_on) == [] and goes_on?(thing, known))
  end

  defp state(thing, known) do
    # A group can leave each of its things alone. The tile still says whether anything is on.
    parts = with [] <- acting(thing), do: thing.parts
    said = Enum.map(parts, &says(&1, known))

    cond do
      Enum.all?(said, &(&1 == :no_answer)) -> :no_answer
      push = last_push(thing, known) -> elem(push, 0)
      :on in said -> :on
      :off in said -> :off
      true -> nil
    end
  end

  # A thing is on as soon as one part of it is. A push that turns it on has then done its job, and the next one can turn it
  # off.
  defp last_push(thing, known) do
    case Wanted.progress(known.wanted, thing.id, entities(thing)) do
      {_progress, true} = push -> if any_on?(thing, known), do: nil, else: push
      push_or_nil -> push_or_nil
    end
  end

  # ---- On and off

  defp toggle(thing, known), do: thing |> goes_on?(known) |> turn(thing, known)

  # Whether a push turns the thing on. A second one wants what the first one did, until that one is over.
  defp goes_on?(thing, known) do
    case last_push(thing, known) do
      {:changing, on?} -> on?
      _it_failed_or_none -> not any_on?(thing, known)
    end
  end

  defp turn(on?, thing, known) do
    key = if on?, do: :power_on, else: :power_off

    with {:ok, parts} <- answering(key, thing, known) do
      {so, others} = Enum.split_with(parts, &so?(&1, on?, known))
      wanted = Wanted.forget_failed(known.wanted, entities(%{parts: so}))

      wanted =
        for part <- others, reduce: wanted do
          wanted -> Wanted.turn(wanted, part.entity, on?, report(part, known), by(part, thing))
        end

      {:ok, Enum.map(others, &action(&1, on?, %{})), wanted}
    end
  end

  # A part that is so already gets nothing, unless something else is on its way to it.
  defp so?(part, on?, known) do
    case Wanted.on_its_way(known.wanted, part.entity) do
      %{on?: goes_on?} when goes_on? != nil -> false
      _none_or_a_level -> says(part, known) == if(on?, do: :on, else: :off)
    end
  end

  # The parts that have this key now and that answer.
  defp answering(key, thing, known) do
    parts = for part <- acting(thing), key in can(part, known), do: part
    there = for part <- parts, says(part, known) != :no_answer, do: part

    cond do
      parts == [] or key not in keys(thing.type) ->
        {:error, :no_such_key}

      there == [] ->
        {:error, :no_answer}

      true ->
        {:ok, there}
    end
  end

  # The keys of a part. Its file leaves them in, and a light says itself which levels and colours it has.
  defp can(%{keys: keys} = part, known),
    do: for(key <- [:power_on, :power_off | Light.can(report(part, known))], key in keys, do: key)

  defp report(%{entity: entity}, known), do: Map.fetch!(known.heard, entity)

  # A tile shows how far a push is that was for its thing, or for a group with it.
  defp by(part, thing), do: Enum.uniq([part.of, thing.id])

  defp action(%{entity: entity}, on?, data) do
    [kind | _id] = String.split(entity, ".")
    %{service: "#{kind}.#{if on?, do: "turn_on", else: "turn_off"}", entity: entity, data: data}
  end

  # ---- The time that a thing may stay on

  @doc """
  Takes in what an entity says, for the moment since when it is on.

  Home Assistant gives a thing a new moment when it was away and is back, and when Home Assistant itself starts again. An
  electric blanket gets no more time for that, so only an "off" ends its moment. If somebody turned it off and on while
  nobody heard it, it goes off too early, and that is the safe side.
  """
  @spec on_since(on_since(), entity :: String.t(), Orac.HomeAssistant.report()) :: on_since()
  def on_since(moments, entity, %{state: "off"}), do: Map.delete(moments, entity)

  def on_since(moments, entity, %{state: "on", since: %DateTime{} = since}) do
    if of_light?(entity), do: Map.put_new(moments, entity, since), else: moments
  end

  def on_since(moments, _entity, _report), do: moments

  # A thing goes off with its last part. When one of those that are on has no time, nobody knows when that is.
  defp off_at(thing, known) do
    moments = for part <- acting(thing), on?(part, known), do: goes_off(part, known)
    if moments != [] and nil not in moments, do: moments |> Enum.max(DateTime) |> Clock.at()
  end

  # Orac sends one "off" when the time is over. If the part stays on after it, that is all, until nobody can reach it for a
  # moment.
  defp goes_off(%{entity: entity, off_after: time} = part, known) do
    on_since = known.on_since[entity]

    if time != nil and on_since != nil and on?(part, known) and known.over[entity] != on_since,
      do: DateTime.add(on_since, time)
  end

  # What Home Assistant says, also when it only guesses at that.
  defp on?(%{entity: entity}, known), do: match?(%{state: "on"}, Heard.now(known, entity))

  # ---- The keys

  defp press(:power_on, thing, known), do: turn(true, thing, known)
  defp press(:power_off, thing, known), do: turn(false, thing, known)

  defp press(:power, thing, known),
    do: if(opens?(thing, known), do: {:error, :no_such_key}, else: toggle(thing, known))

  defp press(key, thing, known) when key in @levels do
    with {:ok, lights} <- lights(key, thing, known) do
      case {Enum.any?(lights, &lit?(&1, known)), key} do
        {false, :brightness_down} ->
          {:error, :no_answer}

        {false, :brightness_up} ->
          change(Enum.map(lights, &{&1, Light.lowest()}), :level, thing, known)

        {true, key} ->
          change(steps(lights, key, known), :level, thing, known)
      end
    end
  end

  defp press(colour, thing, known) do
    with {:ok, lights} <- lights(colour, thing, known) do
      others = Enum.reject(lights, &(colour(&1, known) == colour))
      change(Enum.map(others, &{&1, colour}), :colour, thing, known)
    end
  end

  # The lights that get a key for a level or a colour: those that are on, or each one while none is.
  defp lights(key, thing, known) do
    with {:ok, parts} <- answering(key, thing, known),
         do: {:ok, with([] <- Enum.filter(parts, &lit?(&1, known)), do: parts)}
  end

  # Whether such a key turns a light on. While Home Assistant only guesses that one is on, it can.
  defp lights_up?(key, thing, known) do
    case lights(key, thing, known) do
      {:ok, lights} -> not Enum.all?(lights, &surely_lit?(&1, known))
      {:error, _no_light_gets_it} -> false
    end
  end

  # Each light with its next level. One that comes on now has not said yet from which level it would count.
  defp steps(lit, key, known) do
    for part <- lit,
        level = level(part, known),
        next = Light.next(level, key),
        next != level,
        do: {part, next}
  end

  defp change(parts, what, thing, known) do
    wishes = for {part, new} <- parts, do: {part, Map.put(%{level: nil, colour: nil}, what, new)}

    wanted =
      for {part, wish} <- wishes, reduce: known.wanted do
        wanted -> Wanted.change(wanted, part.entity, wish, report(part, known), by(part, thing))
      end

    actions =
      for {part, wish} <- wishes, do: action(part, true, Light.data(report(part, known), wish))

    {:ok, actions, wanted}
  end

  # Whether a light is on, or comes on now.
  defp lit?(part, known) do
    case Wanted.on_its_way(known.wanted, part.entity) do
      nil -> report(part, known).state == "on"
      %{on?: on?} -> on? != false
    end
  end

  defp surely_lit?(part, known) do
    case Wanted.on_its_way(known.wanted, part.entity) do
      %{on?: on?} when on? != nil -> on?
      _none_or_a_level -> says(part, known) == :on
    end
  end

  # The level that a light has, or that it gets now. One that comes on has not said its level yet, so there it is `nil`.
  defp level(part, known) do
    report = report(part, known)

    case Wanted.on_its_way(known.wanted, part.entity) do
      %{level: level} when level != nil -> level
      %{on?: true} -> Light.level(report)
      _it_stays_on -> Light.level(report) || Light.highest()
    end
  end

  # The key for the colour that a light has, or that it gets now.
  defp colour(part, known) do
    report = report(part, known)

    case Wanted.on_its_way(known.wanted, part.entity) do
      %{colour: colour} when colour != nil -> colour
      _no_other_colour -> Light.colour(report, Light.can(report))
    end
  end

  # ---- What a screen draws

  defp has(thing, known), do: left_in(thing, Enum.flat_map(acting(thing), &can(&1, known)))

  # What the file of the thing leaves in of these keys. With the keys for a level comes the one between brighter and darker,
  # for on and off.
  defp left_in(thing, keys) do
    there = if Enum.any?(@levels, &(&1 in keys)), do: [:power | keys], else: keys
    left_in = keys(thing.type)
    Enum.filter(Key.all(), &(&1 in there and &1 in left_in))
  end

  # The tile is the key for on and off. So the panel has the two only where the tile does not do that, or where the file of
  # the panel names them. No standard panel has them, so there they come first.
  defp panel(%{rows: rows, standard: standard} = thing, has, words, opens?) do
    on_and_off = [{:key, :power_on, nil}, {:key, :power_off, nil}]
    rows = if opens? and rows == standard, do: [on_and_off | rows], else: rows
    named = for {:key, key, _word} <- List.flatten(rows), do: key
    shown = if opens?, do: [:power_on, :power_off | named], else: named
    keys = Enum.filter(has, &(&1 not in @power or &1 in shown))

    Panel.new(rows, standard, %{
      blocks: Enum.filter(@blocks, &in_block?(&1, has)),
      keys: Enum.map(keys, &{&1, words[&1] || Key.label(&1)}),
      tiles: tiles(thing)
    })
  end

  defp in_block?(block, has), do: Enum.any?(Panel.keys(block) -- @power, &(&1 in has))

  defp tiles(%{group?: false}), do: []
  defp tiles(%{parts: parts}), do: for(%{of: id, show?: true} <- parts, uniq: true, do: id)

  # A group has the middle of its lights that are on.
  defp levels(thing, has, known) do
    levels =
      for part <- lit(@levels, thing, has, known), level = level(part, known), do: level

    if levels == [], do: %{}, else: %{brightness: round(Enum.sum(levels) / length(levels))}
  end

  # A group has a colour only while all its lights that are on have the same one.
  defp chosen(thing, has, known) do
    colours =
      for part <- lit(Panel.keys(:colours), thing, has, known),
          uniq: true,
          do: colour(part, known)

    case colours do
      [colour] -> Enum.filter([colour], &(&1 in has))
      _none_or_several -> []
    end
  end

  # The lights that are on and have one of these keys.
  defp lit(keys, thing, has, known) do
    keys = Enum.filter(keys, &(&1 in has))

    for part <- acting(thing),
        says(part, known) != :no_answer,
        lit?(part, known),
        Enum.any?(can(part, known), &(&1 in keys)),
        do: part
  end
end
