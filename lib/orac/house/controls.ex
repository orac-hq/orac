defmodule Orac.House.Controls do
  @moduledoc """
  The keys of a device or an activity: what each one does, and what a screen shows of them.

  The volume belongs to what plays the sound. So these keys can go to another device than the others:

  - The line `sound` in the file of a device says where its sound comes from.
  - With no such line, a TV and a speaker play their own sound, and a player plays it on the TV of its room.
  - A player has its own keys for the volume where no TV of its room is in Home Assistant.

  When the device with the sound is not in Home Assistant, there are no keys for the volume. Those of another device would
  change a level that nobody hears.

  An activity has the keys of a remote that its own device has, and each other key that its panel names. With a player that
  has no remote, it has all keys for what plays there, also Skip.
  """

  alias Orac.Files.{Activity, Type}
  alias Orac.House.{Appliance, Key, Keyboard, Panel}

  @enforce_keys [:id, :name, :uses, :has]
  defstruct [
    :id,
    :name,
    :uses,
    :has,
    :level,
    :player,
    :keyboard,
    :on,
    is: [],
    wake_keys: [],
    answers: [],
    asks: [],
    claude_asks: [],
    asleep: [],
    words: %{},
    panel: %Panel{rows: []}
  ]

  @typedoc """
  `uses` says what each key does, and `has` has the keys in the order for a screen. `is`, `asks`, `claude_asks`, `words` and
  `panel` are those of `Orac.House.Device`. `level` is the entity that reports the level of the sound, and `player` is the one
  that says what the device plays. `answers` is what answers for a device, as `Orac.House.Appliance.answers/1` says. `asleep`
  is what has to be so while a device is off. It is empty for a device with no report. `wake_keys` can turn a device on, or the one
  that gets the keys of an activity, and `on` is what has to be so while it is on. `Orac.House.Appliance` says both. `keyboard` is
  how a text goes to an activity.
  """
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          is: [String.t()],
          uses: uses(),
          has: [Key.t() | String.t()],
          level: String.t() | nil,
          player: String.t() | nil,
          answers: [String.t()],
          asks: [Key.t() | String.t()],
          claude_asks: [Key.t() | String.t()],
          asleep: [Appliance.condition()],
          wake_keys: [Key.t() | String.t()],
          on: [Appliance.condition()] | nil,
          keyboard: Keyboard.t() | nil,
          words: %{(Key.t() | String.t()) => String.t()},
          panel: Panel.t()
        }

  @typedoc """
  What each key does. Beside the ways of `Orac.House.Appliance`, a key can do what a push on a tile does. The On of a player
  is such a key, because its activity turns the TV on too.
  """
  @type uses :: %{(Key.t() | String.t()) => Appliance.use() | {:push, tile :: String.t()}}

  # The blocks that come from the keys themselves.
  @by_keys [:remote, :volume, :inputs, :modes]

  @doc "The keys of a device. `activities` are those of its room, and `things` are the devices of the whole house."
  @spec of_device(Appliance.t(), [Activity.t()], [Appliance.t()]) :: t()
  def of_device(%{device: device} = appliance, activities, things) do
    sound = sound(appliance, things)
    uses = appliance |> uses(sound) |> plain_power() |> start_by_tile(appliance, activities)

    controls = controls(device, uses, device.type, sound, device)
    level = sound && sound.player

    %{
      controls
      | is: device.type.is,
        answers: Appliance.answers(appliance),
        asleep: asleep(appliance),
        wake_keys: Appliance.wake_keys(appliance, controls.has),
        on: Appliance.on(appliance, things),
        level: level,
        player: appliance.player
    }
  end

  defp asleep(appliance) do
    case Appliance.asleep(appliance) do
      nil -> []
      asleep -> connected(appliance) ++ [asleep]
    end
  end

  # Home Assistant also says "off" of an Apple TV that it is not connected to. Behind a hub, that one can be on then, because
  # its keys go through the hub.
  defp connected(%{remote: "" <> _ = remote, device: %{hub: %{}, type: %{connect_first?: true}}}),
    do: [{remote, ["on"]}]

  defp connected(_appliance), do: []

  @doc """
  The keys of an activity. `appliance` is the one that gets them. An activity can have none, eg one for music. Then it has
  the volume of `sound`.
  """
  @spec of_activity(Activity.t(), Appliance.t() | nil, Appliance.t() | nil, [Appliance.t()]) ::
          t()
  def of_activity(activity, nil, sound, _things) do
    uses = if sound, do: sound |> Appliance.uses() |> Map.take(Key.sound()), else: %{}
    controls = controls(activity, uses, Type.new("activity"), sound, activity)
    %{controls | level: sound && sound.player}
  end

  def of_activity(activity, %{device: %{type: type}} = appliance, _sound, things) do
    sound = sound(appliance, things)
    keys = Key.remote() ++ Appliance.player_keys(appliance) ++ named(activity.rows, type)
    uses = appliance |> uses(sound) |> Map.take(keys)
    controls = controls(activity, uses, type, sound, activity)

    %{
      controls
      | keyboard: Keyboard.new(appliance),
        level: sound && sound.player,
        player: appliance.player,
        wake_keys: Appliance.wake_keys(appliance, controls.has),
        on: on(activity, appliance, things)
    }
  end

  # A hub says itself that its activity runs. But it does not hear when somebody turns the TV off with another remote.
  defp on(%{hub: nil}, appliance, things), do: Appliance.on(appliance, things)
  defp on(_of_a_hub, appliance, things), do: Appliance.tv_on(appliance, things)

  @doc "The device that the sound of this one comes from, as far as Orac can change its volume, or `nil`."
  @spec sound(Appliance.t(), [Appliance.t()]) :: Appliance.t() | nil
  def sound(appliance, things), do: sound(appliance, things, [])

  # Two files can name each other. Then nobody knows where the sound comes from.
  defp sound(%{device: %{id: id}} = appliance, things, before) do
    before = [id | before]

    cond do
      appliance.device.sound != nil ->
        other = Enum.find(things, &(&1.device.id == appliance.device.sound))
        if other && other.device.id not in before, do: sound(other, things, before)

      tv = tv_with_sound(appliance, things) ->
        sound(tv, things, before)

      own_sound?(appliance) ->
        appliance

      true ->
        nil
    end
  end

  # The TV of a player, if somebody can hear it there.
  defp tv_with_sound(player, things) do
    tv = Appliance.tv(player, things)
    if tv && (tv.device.sound != nil or own_sound?(tv)), do: tv
  end

  defp own_sound?(appliance) do
    uses = Appliance.uses(appliance)
    Enum.any?(Key.sound(), &is_map_key(uses, &1))
  end

  defp uses(appliance, sound) do
    volume = if sound, do: sound |> Appliance.uses() |> Map.take(Key.sound()), else: %{}
    appliance |> Appliance.uses() |> Map.drop(Key.sound()) |> Map.merge(volume)
  end

  # With a key for on and a key for off, a person knows what a press does. The third key, which does
  # one or the other, then only adds a doubt.
  defp plain_power(%{power_on: _on, power_off: _off} = uses), do: Map.delete(uses, :power)
  defp plain_power(uses), do: uses

  # Several activities can have the player, eg one that also turns the lights off. The On of the player does the least of them.
  defp start_by_tile(%{power_on: _alone} = uses, %{device: %{id: id, hub: nil}} = one, activities) do
    of_it = for %{remote: ^id, hub: nil} = activity <- activities, do: activity

    least =
      Enum.min_by(of_it, &Enum.count(&1.start, fn step -> not step.plays? end), fn -> nil end)

    if least && Appliance.is?(one, "player"),
      do: %{uses | power_on: {:push, least.id}},
      else: uses
  end

  defp start_by_tile(uses, _appliance, _activities), do: uses

  # The keys that the panel of an activity names, also the ones that no remote has.
  defp named(rows, type) do
    Enum.flat_map(List.flatten(rows), fn
      {:key, key, _word} -> [key]
      {:block, :inputs} -> Type.inputs(type)
      _another_part -> []
    end)
  end

  defp controls(%{id: id, name: name}, uses, type, sound, %{rows: rows, standard: standard}) do
    own = for %{key: key} <- type.keys, is_binary(key), do: key
    has = Enum.filter(Key.all() ++ own, &is_map_key(uses, &1))
    words = Type.own_words(type, has)

    panel =
      Panel.new(rows, standard, %{
        blocks: type.blocks -- @by_keys,
        keys: for(key <- has, do: {key, words[key] || Key.label(key)}),
        inputs: Enum.filter(Type.inputs(type), &(&1 in has))
      })

    asks = Enum.filter(has, &asks_first?(type, sound, &1))

    %__MODULE__{
      id: id,
      name: name,
      uses: uses,
      has: has,
      asks: asks,
      claude_asks: Enum.filter(has, &(&1 in asks or &1 in Type.asks(type))),
      words: words,
      panel: panel
    }
  end

  # The volume keys go to what plays the sound. So the file of that one says whether they ask first.
  defp asks_first?(type, sound, key) do
    if key in Key.sound(),
      do: sound != nil and Type.asks_first?(sound.device.type, key),
      else: Type.asks_first?(type, key)
  end
end
