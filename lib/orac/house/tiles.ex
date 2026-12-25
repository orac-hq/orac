defmodule Orac.House.Tiles do
  @moduledoc """
  The tiles of a room, and what a push on each one does.

  A Harmony Hub does the steps of its own activities, so a push there is one action. Every other activity has steps, from
  its file. With no steps there, Orac knows the way: it wakes the player, turns the TV on, and switches it to the input of
  the player.

  One more tile turns the room off, as soon as there is an activity and something that goes off.

  A light, a plug and a group have a tile too. It is the one of a device, and `Orac.House.OnOff` says what a push on it
  does.
  """

  alias Orac.{Harmony, HomeAssistant}
  alias Orac.Files.{Place, Type}
  alias Orac.House.{Appliance, Key}

  @typedoc """
  A tile. `on` says when it is on: while that activity of a hub runs, while all of those conditions hold, or `nil` for a
  tile that has no state. `turns_off?`, `asks?` and `claude_asks?` are those of `Orac.House.Tile`.
  """
  @type t :: hub_tile() | step_tile()

  @typedoc """
  An activity of a hub, or the one that turns its room off. A push on it is one action. While the hub
  does that already, a push sends `power` instead: the key for on, or for off, of the TV.
  `before` has the key that goes out some seconds before that action, by the activity that runs.
  `afterwards` goes out some seconds after the hub is done with a push. `television` is for a TV
  that missed the keys of the hub. `beside` has the steps for what the hub does not reach. They go out with the push, as
  far as their condition holds then.
  """
  @type hub_tile :: %{
          id: String.t(),
          name: String.t(),
          entity: String.t(),
          turns_off?: boolean(),
          asks?: boolean(),
          claude_asks?: boolean(),
          on: {:activity, String.t()},
          action: HomeAssistant.action(),
          before: %{optional(activity :: String.t()) => HomeAssistant.action()},
          power: [HomeAssistant.action()],
          afterwards: [HomeAssistant.action()],
          television: television() | nil,
          beside: [Appliance.step()]
        }

  @typedoc """
  What turns on the TV of an activity when it missed the keys of the hub: its key for on, and the key
  for the input of the activity, if there is one. `left` is how many times the app sends the key for on by itself.
  `speaker` turns to the TV as soon as that comes on. Nothing else shows it. So a TV has this only
  if its file says which speaker does that.

  `toggle` is the one key for on and off, for a TV that can sleep through its key for on. It is `nil` if the
  file of the TV does not say that. It is `nil` too in a push after which that key must not go out.
  """
  @type television :: %{
          speaker: String.t(),
          on: HomeAssistant.action(),
          input: [HomeAssistant.action()],
          left: integer(),
          toggle: HomeAssistant.action() | nil
        }

  @typedoc """
  An activity with steps, or the tile that turns a room with no hub off. The whole room answers a push on it, so `entity` is
  the id of the room. `again` has the states of the tile in which a push sends the steps once more,
  each with the conditions for that. `wakes` has the wakes that can follow, for a player that sleeps on. The tile for off
  also has `stops`: other steps for it, and when it is on, by the activity that runs.
  """
  @type step_tile :: %{
          required(:id) => String.t(),
          required(:name) => String.t(),
          required(:entity) => String.t(),
          required(:turns_off?) => boolean(),
          required(:asks?) => boolean(),
          required(:claude_asks?) => boolean(),
          required(:on) => on_by_reports(),
          required(:steps) => [Appliance.step()],
          required(:again) => %{optional(:changing | :on) => [Appliance.condition()]},
          required(:wakes) => Appliance.wakes() | nil,
          optional(:stops) => %{
            String.t() => %{on: on_by_reports(), steps: [Appliance.step()]}
          }
        }

  @typedoc "When a tile with steps is on: while all of these hold. It is `nil` where nothing reports."
  @type on_by_reports :: {:all, [Appliance.condition(), ...]} | nil

  # How many times a TV gets its key for on by itself, at most, when it missed the keys of the hub.
  @times_on 2

  @doc """
  The tiles for the activities of a room, then the one for off. `things` are the devices of the whole house that are there.

  An activity of a hub is always there. Another one needs something that is there.
  """
  @spec all(Place.t(), [Appliance.t()]) :: [t()]
  def all(place, things) do
    here = Enum.filter(things, &(&1.device.folder == place.id))
    {by_hub, by_steps} = Enum.split_with(place.activities, & &1.hub)
    by_hub = for activity <- by_hub, do: {activity, hub_tile(activity, here, things)}

    by_steps =
      for activity <- by_steps,
          [_ | _] = keys <- [keys(activity.start, activity, things)],
          do: {activity, step_tile(activity, keys, place)}

    for({_activity, tile} <- by_hub ++ by_steps, do: tile) ++
      off(place, by_hub, by_steps, here, things)
  end

  defp thing(things, id), do: Enum.find(things, &(&1.device.id == id))

  # ---- The activities of a hub

  defp hub_tile(%{hub: %{entity: hub, name: name}} = activity, here, things) do
    remote = thing(things, activity.remote)
    tv = tv(activity, here, things)
    input = activity.input || (remote && remote.device.input)

    %{
      id: activity.id,
      name: activity.name,
      entity: hub,
      turns_off?: false,
      asks?: false,
      claude_asks?: false,
      on: {:activity, name},
      action: action("remote.turn_on", hub, %{activity: name}),
      before: %{},
      power: power(tv, :power_on),
      afterwards: [],
      television: television(tv, input, things),
      beside: if(remote, do: Appliance.connect(remote), else: [])
    }
  end

  # The TV that shows an activity of a hub: the one that gets its keys, or else the only one of the room.
  defp tv(activity, here, things) do
    remote = thing(things, activity.remote)

    case {remote && Appliance.is?(remote, "tv"), Enum.filter(here, &Appliance.is?(&1, "tv"))} do
      {true, _tvs} -> remote
      {_player, [tv]} -> if(shows_something?(activity, remote), do: tv)
      {_player, _none_or_nobody_knows} -> nil
    end
  end

  # An activity can be for music alone. It says no input, and it has no remote, or that of a speaker.
  defp shows_something?(%{input: nil, remote: nil}, _remote), do: false
  defp shows_something?(%{input: nil}, %{} = remote), do: not Appliance.is?(remote, "speaker")
  defp shows_something?(_activity, _remote), do: true

  # A hub does not see a person who turns the TV off or on with another remote. So a push on
  # what the hub does already sends this key to the TV of those activities. That changes
  # nothing if the TV agrees with the hub. One with a single key for on and off never gets it.
  defp power(nil, _key), do: []

  defp power(tv, key) do
    case {Appliance.by_hub(tv, :power_on), Appliance.by_hub(tv, :power_off)} do
      {%{} = _on, %{} = _off} -> [Appliance.by_hub(tv, key)]
      _one_key_for_both -> []
    end
  end

  defp television(%{device: %{seen_by: "" <> id, type: type}} = tv, input, things) do
    with [on] <- power(tv, :power_on), %{player: "" <> speaker} <- thing(things, id) do
      %{
        speaker: speaker,
        on: on,
        input: List.wrap(input && Appliance.by_hub(tv, input)),
        left: @times_on,
        # This key can turn the TV off. So only a TV whose file names it gets it.
        toggle: type.wakes_by && Appliance.by_hub(tv, type.wakes_by)
      }
    else
      _nobody_shows_it_or_no_key_for_on -> nil
    end
  end

  defp television(_no_tv_or_nobody_shows_it, _input, _things), do: nil

  # ---- The activities with steps

  # What gets which key at the start, in this order. Only a player needs a TV.
  defp keys([], activity, things) do
    case thing(things, activity.remote) do
      nil ->
        []

      remote ->
        [{remote, :power_on} | remote |> Appliance.tv(things) |> keys_for_tv(remote)]
    end
  end

  defp keys(steps, _activity, things),
    do: for(%{thing: id, key: key} <- steps, one = thing(things, id), do: {one, key})

  # A TV that goes on and off with its player, over HDMI, can be late to say so. So it does not count.
  defp keys_for_tv(nil, _player), do: []

  defp keys_for_tv(tv, %{device: %{input: input}}) do
    if Appliance.goes_on_or_off?(tv),
      do: for(key <- [:power_on, input], key != nil, do: {tv, key}),
      else: []
  end

  # An activity that is on can still show something else: the app does not see which input the
  # TV has. So a push also goes out then, unless something plays that it would stop. With no
  # TV there, the app does not even see whether it is on, and each push goes out.
  defp step_tile(activity, keys, place) do
    woken = for {one, key} <- keys, Appliance.turns_on?(one, key), do: one
    {tvs, players} = Enum.split_with(woken, &Appliance.is?(&1, "tv"))
    playing = if tvs == [], do: [], else: Enum.map(players, &Appliance.idle/1)
    first = Enum.sort_by(woken, &(&1.device.id != activity.remote))

    %{
      id: activity.id,
      name: activity.name,
      entity: place.id,
      turns_off?: Enum.all?(keys, &match?({_one, :power_off}, &1)),
      asks?: asks?(keys),
      claude_asks?: asks?(keys) or only_off?(keys),
      on: on(keys),
      steps: steps(keys),
      again: Map.put(on_its_way(keys), :on, Enum.reject(playing, &is_nil/1)),
      wakes: Enum.find_value(first, &Appliance.wakes/1)
    }
  end

  # A file says so of one of the keys.
  defp asks?(keys), do: Enum.any?(keys, fn {one, key} -> key in one.device.type.ask end)

  # An activity can turn one thing off and start another. Then a person who asks Claude for it gets it at once.
  defp only_off?(keys) do
    Enum.all?(keys, fn {one, key} ->
      key in Type.asks(one.device.type) and not Appliance.turns_on?(one, key)
    end)
  end

  # A second push is what a person does when nothing happens, so it goes out while the activity is on its way. But a second
  # key for off can turn a TV on.
  defp on_its_way(keys) do
    if Enum.any?(keys, fn {_one, key} -> Key.turns_off?(key) end), do: %{}, else: %{changing: []}
  end

  defp steps(keys), do: Enum.flat_map(keys, fn {one, key} -> Appliance.steps(one, key) end)

  # What gets its Off is off then. What gets its On is on, and so is a TV that gets any other key.
  defp on(keys) do
    conditions =
      for {one, key} <- keys, condition = condition(one, key), uniq: true, do: condition

    if conditions != [], do: {:all, conditions}
  end

  defp condition(one, :power_off), do: Appliance.asleep(one)

  # Nobody knows whether a TV is on after its one key for on and off.
  defp condition(one, key) do
    on? = Appliance.turns_on?(one, key)

    if on? or (Appliance.is?(one, "tv") and not Key.turns_off?(key)),
      do: Appliance.awake(one)
  end

  # ---- The tile that turns the room off

  defp off(%{off: nil}, _by_hub, _by_steps, _here, _things), do: []

  # The TVs come first: the first thing that goes off says whether the room is off.
  defp off(place, by_hub, by_steps, here, things) do
    goes_off =
      for kind <- ["tv", "player"],
          one <- here,
          Appliance.is?(one, kind),
          is_map_key(Appliance.uses(one), :power_off),
          do: one

    case {by_hub, by_steps, goes_off} do
      {[_ | _], _by_steps, _goes_off} -> [hub_off(place, by_hub, goes_off, here, things)]
      {[], [_ | _], [_ | _]} -> [step_off(place, by_steps, goes_off, things)]
      _nothing_to_turn_off -> []
    end
  end

  # When a TV went off by itself, the hub's own "off" turns it on: the hub sends the one key for on
  # and off first, and the key for off comes while the TV still starts. So that key goes out again.
  defp hub_off(place, by_hub, goes_off, here, things) do
    [hub | other_hubs] = for {activity, _tile} <- by_hub, uniq: true, do: activity.hub.entity
    tvs = for {activity, _tile} <- by_hub, tv = tv(activity, here, things), uniq: true, do: tv
    off = Enum.flat_map(tvs, &power(&1, :power_off))

    %{
      id: place.off,
      name: Key.label(:power_off),
      entity: hub,
      turns_off?: true,
      # The hub turns off each device that is behind it, except what plays the sound.
      asks?:
        asks?(
          for %{device: device} = one <- here,
              one in goes_off or (device.hub != nil and not Appliance.is?(one, "speaker")),
              do: {one, :power_off}
        ),
      claude_asks?: true,
      on: {:activity, Harmony.power_off()},
      action: action("remote.turn_off", hub, %{}),
      before: before_off(by_hub, hub, things),
      power: off,
      afterwards: off,
      television: nil,
      beside:
        steps(for %{device: %{hub: nil}} = one <- goes_off, do: {one, :power_off}) ++
          for other <- other_hubs do
            %{
              condition: {other, ["on"]},
              action: action("remote.turn_off", other, %{}),
              waits?: false
            }
          end
    }
  end

  # The key goes through the hub, also for a device with a way of its own.
  defp before_off(by_hub, hub, things) do
    for {%{hub: %{entity: ^hub, name: name}, before_off: key} = activity, _tile} <- by_hub,
        key != nil,
        remote = thing(things, activity.remote),
        action = Appliance.by_hub(remote, key),
        into: %{},
        do: {name, action}
  end

  # A player can still be awake while its TV is off, and one more push sends it to sleep. A push that is on its way never
  # goes out twice: the second one could turn a TV on.
  defp step_off(place, by_steps, goes_off, things) do
    off = for one <- goes_off, do: {one, :power_off}

    own =
      for {%{stop: [_ | _] = stop} = activity, _tile} <- by_steps,
          [_ | _] = keys <- [keys(stop, activity, things)],
          into: %{},
          do: {activity.id, keys}

    %{
      id: place.off,
      name: Key.label(:power_off),
      entity: place.id,
      turns_off?: true,
      asks?: asks?(off ++ Enum.concat(Map.values(own))),
      claude_asks?: true,
      on: on_while_off(goes_off),
      steps: steps(off),
      again: %{on: []},
      wakes: nil,
      stops: Map.new(own, fn {id, keys} -> {id, %{on: on(keys), steps: steps(keys)}} end)
    }
  end

  # The room is off while its TV is, or else while its player sleeps.
  defp on_while_off([one]), do: on([{one, :power_off}])

  # With several players and no TV, it is off while all of them sleep. One that does not answer counts too, eg a stick that
  # gets its power from the TV.
  defp on_while_off([first | _] = goes_off) do
    if Appliance.is?(first, "tv") do
      on_while_off([first])
    else
      with {:all, conditions} <- on(for one <- goes_off, do: {one, :power_off}),
           do: {:all, for({player, states} <- conditions, do: {player, ["unavailable" | states]})}
    end
  end

  defp action(service, entity, data), do: %{service: service, entity: entity, data: data}
end
