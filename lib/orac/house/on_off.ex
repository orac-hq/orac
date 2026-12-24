defmodule Orac.House.OnOff do
  @moduledoc """
  What goes on and off: a light, a plug, and a group of them. This says what a push and each key do there, and what a
  screen shows.

  - A push turns a thing off that is on, and else it turns the thing on. While that is on its way, another push sends the
    same once more, and never the opposite.
  - A group is on while anything in it is on. A push then turns all of it off, and else all of it on. A thing that is so
    already gets nothing.
  - A group leaves a thing alone that does not answer, and one that asks first, eg a freezer.
  - Brighter and darker change the lights that are on, each from its own level. Darker stops at the lowest level, and it
    turns no light off. When no light with a level is on, brighter turns all of these on, at the lowest one.
  - A colour goes to the lights that are on and have it. When none of them is on, it turns on all that have it.

  Home Assistant says what a light can do, eg that it has a level. The file of the light, and the one of a group, can take
  a part of that away. So a lamp in a smart plug has On and Off, and nothing more.

  Some things cannot say whether they are on, eg a plug that gets its orders by radio. Nobody knows what a push would do
  there. So the tile only opens a panel, with On and Off.

  A thing whose file has `ask: Off` opens its panel too. Nobody asks a person on a screen yet, so its Off does nothing. The
  same holds for each other key after `ask`.
  """

  alias Orac.{Files, House}
  alias Orac.Files.Type
  alias Orac.House.{Appliance, Key, Light, Panel, Wanted}

  @enforce_keys [:id, :folder, :name, :type, :parts]
  defstruct [
    :id,
    :folder,
    :name,
    :type,
    :parts,
    group?: false,
    show?: true,
    rows: [],
    standard: []
  ]

  @typedoc """
  One entity of Home Assistant that goes on and off. A chandelier has several, and so has a group.

  `of` and `name` are the device that has it, and `show?` says whether a person sees that one. `keys` has what its file
  leaves in, and `asks?` is for one that asks before it goes on or off.
  """
  @type part :: %{
          entity: String.t(),
          of: String.t(),
          name: String.t(),
          keys: [Key.t() | String.t()],
          asks?: boolean(),
          show?: boolean()
        }

  @type t :: %__MODULE__{
          id: String.t(),
          folder: String.t(),
          name: String.t(),
          type: Type.t(),
          parts: [part(), ...],
          group?: boolean(),
          show?: boolean(),
          rows: [[Panel.draft()]],
          standard: [[Panel.draft()]]
        }

  @typedoc "What Orac knows now, as `Orac.House.State` has it. It has heard of each entity of the thing."
  @type known :: %{
          :linked? => boolean(),
          :heard => %{(entity :: String.t()) => House.State.heard()},
          :wanted => Wanted.t(),
          optional(atom()) => term()
        }

  @typedoc "The actions to send, and what a person then wants."
  @type result ::
          {:ok, [Orac.HomeAssistant.action()], Wanted.t()} | {:error, House.refusal()}

  # The first words of the entities that only go on and off, and that open nothing.
  @kinds ~w(light. switch.)

  @power [:power, :power_on, :power_off]
  @levels [:brightness_up, :brightness_down]

  @doc """
  Everything among these devices that goes on and off. The devices are those of the whole house, because a group can have
  things of several rooms.

  A plug or a switch whose file does not say what it is stays out, also of a group: it can open a gate.
  """
  @spec all([Files.Device.t()]) :: [t()]
  def all(devices) do
    single = for device <- devices, single?(device), into: %{}, do: {device.id, single(device)}
    for device <- devices, one = single[device.id] || group(device, single), do: one
  end

  defp single?(%{named?: named?, entities: entities, type: type} = device) do
    named? and entities != [] and "power" in type.can and not Appliance.one?(device) and
      Enum.all?(entities, &String.starts_with?(&1, @kinds))
  end

  defp single(device) do
    part = %{
      of: device.id,
      name: device.name,
      keys: keys(device.type),
      asks?: Enum.any?(@power, &(&1 in device.type.ask)),
      show?: device.show?
    }

    new(device, for(entity <- device.entities, do: Map.put(part, :entity, entity)))
  end

  defp group(%{members: members} = device, single) do
    case for(id <- members, one <- List.wrap(single[id]), part <- one.parts, do: part) do
      [] -> nil
      parts -> %{new(device, parts) | group?: true}
    end
  end

  defp new(device, parts) do
    %__MODULE__{
      id: device.id,
      folder: device.folder,
      name: device.name,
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

  @doc "The name of the device with this entity, or `nil` when it is not a part of the thing."
  @spec name_of(t(), entity :: String.t()) :: String.t() | nil
  def name_of(%{parts: parts}, entity),
    do: Enum.find_value(parts, &if(&1.entity == entity, do: &1.name))

  @doc "The thing as a screen shows it."
  @spec device(t(), known()) :: House.Device.t()
  def device(thing, known) do
    has = has(thing, known)
    opens? = opens?(thing, known)
    words = Type.own_words(thing.type, has)
    state = state(thing, known)

    %House.Device{
      id: thing.id,
      name: thing.name,
      state: state,
      has: has,
      keys: Enum.filter(has, &match?({:ok, _actions, _wanted}, press(&1, thing, known))),
      asks: Enum.filter(has, &(&1 in thing.type.ask)),
      off?: state == :off,
      volume: nil,
      panel: panel(thing, has, words, opens?),
      words: words,
      push: if(opens?, do: :opens, else: :acts),
      levels: levels(thing, has, known),
      chosen: chosen(thing, has, known)
    }
  end

  @doc "A push on the tile of the thing. It does nothing where the tile only opens a panel."
  @spec push(t(), known()) :: result()
  def push(thing, known),
    do: if(opens?(thing, known), do: {:error, :unknown_tile}, else: toggle(thing, known))

  @doc "A key of the thing that goes down, or that repeats."
  @spec key(t(), Key.t() | String.t(), known()) :: result()
  def key(thing, key, known),
    do: if(key in has(thing, known), do: press(key, thing, known), else: {:error, :no_such_key})

  # ---- What the parts say

  # Nobody knows it of a part that Home Assistant only guesses at, or that has not said yet whether it is on.
  defp says(%{entity: entity}, known) do
    report = Map.fetch!(known.heard, entity)

    cond do
      not known.linked? or report.away? -> :no_answer
      not sure?(report) -> :unknown
      report.state == "on" -> :on
      true -> :off
    end
  end

  defp sure?(%{attributes: %{"assumed_state" => true}}), do: false
  defp sure?(%{state: state}), do: state in ["on", "off"]

  # The parts that a push is for. A thing that asks first has only its own tile, and a group leaves it alone.
  defp acting(%{group?: true, parts: parts}), do: Enum.reject(parts, & &1.asks?)
  defp acting(%{parts: parts}), do: parts

  defp any_on?(thing, known), do: Enum.any?(acting(thing), &(says(&1, known) == :on))

  # A part that does not answer now is as it was before.
  defp opens?(thing, known) do
    Enum.any?(@power, &(&1 in thing.type.ask)) or
      Enum.all?(acting(thing), fn %{entity: entity} ->
        report = Map.fetch!(known.heard, entity)
        not sure?(report) and report.state != "unavailable"
      end)
  end

  defp state(thing, known) do
    # Each thing of a group can be one that asks first. The tile still says whether anything is on.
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

  # A second push wants what the first one did, until that one is over.
  defp toggle(thing, known) do
    case last_push(thing, known) do
      {:changing, on?} -> turn(on?, thing, known)
      _it_failed_or_none -> turn(not any_on?(thing, known), thing, known)
    end
  end

  defp turn(on?, thing, known) do
    key = if on?, do: :power_on, else: :power_off

    with {:ok, parts} <- with_key(key, thing, known) do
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
  defp with_key(key, thing, known) do
    parts = for part <- acting(thing), key in can(part, known), do: part
    answering = for part <- parts, says(part, known) != :no_answer, do: part

    cond do
      parts == [] or key in thing.type.ask or key not in keys(thing.type) ->
        {:error, :no_such_key}

      answering == [] ->
        {:error, :no_answer}

      true ->
        {:ok, answering}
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

  # ---- The keys

  defp press(:power_on, thing, known), do: turn(true, thing, known)
  defp press(:power_off, thing, known), do: turn(false, thing, known)

  defp press(:power, thing, known),
    do: if(opens?(thing, known), do: {:error, :no_such_key}, else: toggle(thing, known))

  defp press(key, thing, known) when key in @levels do
    with {:ok, parts} <- with_key(key, thing, known) do
      case {Enum.filter(parts, &lit?(&1, known)), key} do
        {[], :brightness_down} ->
          {:error, :no_answer}

        {[], :brightness_up} ->
          change(Enum.map(parts, &{&1, Light.lowest()}), :level, thing, known)

        {lit, key} ->
          change(steps(lit, key, known), :level, thing, known)
      end
    end
  end

  defp press(colour, thing, known) do
    with {:ok, parts} <- with_key(colour, thing, known) do
      parts = with [] <- Enum.filter(parts, &lit?(&1, known)), do: parts
      others = Enum.reject(parts, &(colour(&1, known) == colour))
      change(Enum.map(others, &{&1, colour}), :colour, thing, known)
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

  # With the keys for a level comes the one between brighter and darker, for on and off.
  defp has(thing, known) do
    there = Enum.flat_map(acting(thing), &can(&1, known))
    there = if Enum.any?(@levels, &(&1 in there)), do: [:power | there], else: there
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
      blocks: Enum.filter([:brightness, :colours], &in_block?(&1, has)),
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
