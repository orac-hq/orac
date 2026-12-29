defmodule Orac.House.State do
  @moduledoc """
  What the app knows of the house, and what follows from it.

  The app knows whether Home Assistant answers (`linked?`), where the house is and which language it has
  (`region`), what Home Assistant last said about each entity (`heard`), what a person asked of an entity
  that has not come back yet (`asked`), the push that waits for a busy hub (`next`), and which devices got a
  Pause last (`paused`). The rooms on the screen, and the action behind each push and each key, are worked
  out from those.

  A light, a plug and a group answer for themselves, also in a room that does not answer. `Orac.House.OnOff` works out
  what they do, and `wanted` has what a person asked of them.

  A push on an activity can have several parts, as `Orac.House.Tiles` says: its own steps, the Off of other rooms, and lights
  that go on or off. Each part does what a push on its own tile does, and one that does not answer stops no other one. But
  when the activity cannot start what plays in it, nothing else happens either. While an activity runs, its tile says
  nothing about its lights. A tile with nothing that runs is on when each of its parts is as it wants it.

  While a voice device listens, what gives the sound of its room is muted. `Orac.House.Silence` works out when, and `silence`
  has what it needs for that. Nobody sees this mute: the sound of a room is as it was before.

  Several activities can be on by the same reports, eg those of two players on one television. Then the one counts that a
  person started last (`started`). With none of these, it is the one that fits best.

  A hub does one thing at a time, and Home Assistant can drop a push that comes meanwhile. So the app
  keeps that push until the hub is free, and only the newest one: a room ends in what a person pushed
  last, and does nothing else on the way there.

  A hub can say very late that an activity has started. Home Assistant is done with the start by then, and it passes keys
  on again, but it still holds back the start of another activity. So some seconds after Home Assistant is done, the
  activity counts as started: its tile is on, and its keys go out. A push on another one waits until the hub has said its
  last word. What the app itself sends after a start waits for that word too. After a push for which the one key for on
  and off of the television can still go out, nothing counts as started before the television has given its sign. So no
  key of a person can hold that key back sooner.

  A room with no hub has only the devices that Home Assistant has told the app about. The room itself
  answers a push there, so its id takes the place of an entity in `asked`.

  A hub does not see whether a television is on. When it went off by itself, the hub's own "off" turns it
  on. So when a hub is done with a push, the app waits some seconds and then sends what the plan has for
  that moment. A new push, or a key for a device of that hub, takes it back.

  A television can also miss the keys of the hub at the start of an activity, and stay off. In some rooms the
  speaker shows that, because it turns to the television as soon as that comes on. There, the app looks at the
  speaker when the hub is done with a push. A television with no sign gets its key for on, and later once more. When
  it comes on by that key, it gets the one for the input of the activity too, because it missed that one as well. A
  television that came on by the hub gets nothing. The next push in the room ends this, and so does a key for the
  television.

  A television that was off for a long time can sleep through its key for on, and wake only by its one key for on and
  off. If the file of that television says so, that key goes out as the last one. It would turn off a television that is on. So it
  goes out only while all of this is true:

  - The room was off when the person pushed, and it was off for some minutes before that. The app must have seen all of
    those minutes itself. They begin again when it starts, when the hub or Home Assistant was away, and when somebody
    turns something off in the room.
  - The key for on went out twice, and the last time is some seconds ago.
  - The speaker answers, and it has not turned to the television since the push.
  - Nobody has used anything else in the room since the push. A key that the app refuses is no such use, and a second
    push on the same tile is none either. That push sends the key for on once more, and the seconds begin again.
  - It has not gone out for this push. For some seconds after it, a push on the same tile sends nothing, because a key
    for on can then stop a television that comes on.

  In some activities, the hub's own "off" leaves the television on, unless a key goes out before it. Then a
  push sends that key, and the "off" follows some seconds later. Until then, a push on an activity takes the
  "off" back, and so does a person who uses the Harmony remote for another activity.

  An Apple TV behind a hub can have a remote of its own in Home Assistant. It takes the keys while Home Assistant is
  connected to that Apple TV, and each start of Home Assistant leaves the two apart. So a push on an activity that
  has keys for it also asks for the connection, if there is none. This holds for the activity that runs, too. The push
  does not wait for it, because the keys go through the hub until then. The app never asks for it by itself.

  A speaker that starts to play its television goes to 0 by itself, and about 3 seconds later it is back at
  its level. In that time the room keeps the old level, for the screens and for the volume keys.

  An Apple TV can sleep on after a wake, and it does not say so. So a push in a room with no hub can wake it some
  more times. Those wakes belong to that push alone. They end with it, and as soon as the player was seen awake
  once. A person who turns the room off, or a device of it, ends the push. So does the next push, which has wakes
  of its own. After a break in the link to Home Assistant, no wake follows, because it can have a restart
  behind it.

  A wake can still be on its way when a person turns the room off. The Apple TV then wakes after the "off", and it
  turns the television on. So the app looks at it for some seconds, and the "off" is on its way until then. When the
  Apple TV wakes in that time, the "off" goes out once more, some seconds later, because a television that comes on can
  miss one that is too early. Anything else that a person uses in the room takes this back, and so does a break in the
  link.
  """

  import Bitwise

  alias Orac.{
    Harmony,
    HomeAssistant,
    House,
    House.Appliance,
    House.Camera,
    House.Controls,
    House.Device,
    House.Heard,
    House.Key,
    House.Keyboard,
    House.OnOff,
    House.Plan,
    House.PlayKeys,
    House.Playing,
    House.Remote,
    House.Room,
    House.Silence,
    House.Since,
    House.Tile,
    House.Tiles,
    House.TypedText,
    House.Wanted
  }

  defstruct linked?: false,
            region: %{country: nil, time_zone: nil, language: nil},
            heard: %{},
            asked: %{},
            next: %{},
            paused: MapSet.new(),
            turns: %{},
            off: %{},
            used: MapSet.new(),
            started: [],
            wanted: %{},
            on_since: %{},
            over: %{},
            silence: %Silence{}

  @typedoc """
  A push that is on its way or came to nothing, a push whose key went out and that has not gone out itself, a
  push that the hub took and that has something to send afterwards, or the level that a volume key asked for.

  A push that the hub took can also wait for its television: for the sign that it came on by the keys of the hub
  (`:sign`), for the sign after its key for on (`:turned_on`) or after its one key for on and off (`:toggled`), or
  for the moment when it takes the key for its input (`:input`).

  In a room with no hub, an "off" can come while a wake is on its way. Then the player can still wake (`:can_wake`).
  When it did, the "off" waits until it goes out once more (`:off_again`). Both have what the player says while it is
  awake.
  """
  @type request ::
          {:tile, Tiles.t(), :changing | :failed}
          | {:before, Tiles.hub_tile()}
          | {:afterwards, Tiles.hub_tile()}
          | {:sign | :turned_on | :toggled | :input, Tiles.hub_tile()}
          | {:can_wake | :off_again, off :: Tiles.step_tile(), awake :: Appliance.condition()}
          | {:level, 0..100}

  @typedoc """
  What an entity last said about itself, and whether it is away now. For a speaker that starts to play its television,
  `back_to` is the level that it had before.

  When Home Assistant is done with a start, and the hub has not said yet that the activity runs, `last_word` is
  `:awaited`. After some seconds it is `:late`, and the activity counts as started.

  `can_take` has the keys for what plays that a player has said that it can take, in this report or in an earlier one. So
  they keep their place on a screen while the player has nothing to play.

  `can_turn_on?` says whether a device has said, in this report or in an earlier one, that Home Assistant can turn it on. While
  Home Assistant starts, a TV with an automation for that says for some seconds that it cannot.
  """
  @type heard :: %{
          state: String.t(),
          attributes: map(),
          away?: boolean(),
          back_to: 1..100 | nil,
          last_word: :awaited | :late | nil,
          can_take: PlayKeys.numbers(),
          can_turn_on?: boolean()
        }

  @typedoc """
  What an entity starts: the activity of a hub, or the television of a speaker, with the level now and whether
  the speaker says already that it plays it.
  """
  @type start :: String.t() | {:television, 0..100, plays? :: boolean()}

  @typedoc """
  How long the room of a hub is off, as far as the app saw it. In the first minutes, it is how many more times
  somebody turned something off there. After them it is `:long`.
  """
  @type off :: non_neg_integer() | :long

  @typedoc """
  What the app waits for: an answer to a request, and the end of a start. A push that has woken its player
  waits for that one as `{:wake, tile}`. The end of the first minutes in which a room is off is `{:off, times}`. The last
  word of a hub about an activity, after Home Assistant is done with its start, is `{:last_word, activity}`. A light or a
  plug that goes on or off is `{:power, times}`, and a light with another level or colour is `{:light, times}`. The others are
  for a room that is silent.
  """
  @type wait ::
          {request() | {:wake, Tiles.step_tile()} | nil, start() | nil}
          | {:off, non_neg_integer()}
          | {:last_word, activity :: String.t()}
          | {:power | :light, times :: pos_integer()}
          | Silence.wait()

  @typedoc """
  Who has to say what the app waits for: an entity, or a room by its id. Nobody says how long a room is off. The last
  word of a hub has a time of its own, beside the one for the whole start. A light and a plug are `{:wanted, entity}`.
  """
  @type about ::
          String.t()
          | {:off | :last_word, remote :: String.t()}
          | {:wanted, entity :: String.t()}
          | Silence.about()

  @typedoc "An activity that a person started, beside another one of its room. `on` says when it is on, as in its tile."
  @type started :: %{id: String.t(), entity: String.t(), on: term()}

  @typedoc """
  What the app knows. `used` has the hubs in whose room somebody used something else since the last push. `started` has the
  activities that a person started and that have not ended, the newest one first. `turns` has each TV and each player that got its
  own On or Off, from a key or from a step of an activity, until it says that it did it.

  `on_since` has since when each light and each plug is on. `over` has the same moment of each one that got its "off" because
  its time was over. One that was away after that, or that nobody could reach, is not in it: it gets its "off" again.
  """
  @type t :: %__MODULE__{
          linked?: boolean(),
          region: HomeAssistant.region(),
          heard: %{String.t() => heard()},
          asked: %{String.t() => request()},
          next: %{(remote :: String.t()) => Tiles.hub_tile()},
          paused: MapSet.t({remote :: String.t(), device :: String.t() | nil}),
          turns: %{(player :: String.t()) => :power_on | :power_off},
          off: %{(remote :: String.t()) => off()},
          used: MapSet.t(remote :: String.t()),
          started: [started()],
          wanted: Wanted.t(),
          on_since: OnOff.on_since(),
          over: OnOff.on_since(),
          silence: Silence.t()
        }

  # The bit of `supported_features` that says that Home Assistant can turn a device on.
  @can_turn_on 128

  # The requests of a push that waits for its television.
  @for_television [:sign, :turned_on, :toggled, :input]

  # The requests of an "off" that came while a wake was on its way.
  @after_a_wake [:can_wake, :off_again]

  # The keys that pause or stop what plays, and those that can begin or go on where nothing plays.
  @pauses [:pause, :play_pause, :stop]
  @begins [:play, :play_pause, :skip_back, :skip_forward]

  # Points of the speaker's level, from 0 to 100.
  @volume_step 2
  @volume_lead 10
  @volume_rise 20

  @doc "What the app knows after a new start. `moments` is what `since/1` gave before it."
  @spec new(Since.moments()) :: t()
  def new(moments) do
    {players, others} =
      Map.split_with(moments, fn {entity, _since} ->
        String.starts_with?(entity, "media_player.")
      end)

    %__MODULE__{on_since: others, silence: Silence.new(players)}
  end

  @doc "What has to be there after a new start: since when each light and each plug is on, and since when each player is muted."
  @spec since(t()) :: Since.moments()
  def since(state), do: Map.merge(state.on_since, Silence.since(state.silence))

  @doc "Takes in whether Home Assistant answers. The actions are those that waited for it."
  @spec link(t(), boolean()) :: {[HomeAssistant.action()], t()}
  def link(state, linked?) do
    state = change_requests(state, &nothing_more/1)
    {off, over} = if linked?, do: {state.off, state.over}, else: {%{}, %{}}
    go_on(%{state | linked?: linked?, off: off, over: over}, nil, nil)
  end

  @doc "Takes in where the house is and which language it has."
  @spec region(t(), HomeAssistant.region()) :: t()
  def region(state, region), do: %{state | region: region}

  @doc """
  Takes in what Home Assistant says about an entity.

  Gives the actions that waited for it, and what the app then knows.
  """
  @spec hear(t(), String.t(), HomeAssistant.report()) :: {[HomeAssistant.action()], t()}
  def hear(state, entity, report) do
    last = state.heard[entity]
    heard = update(last, report, state.asked[entity])

    paused =
      if heard.last_word == nil and begins_again?(report),
        do: MapSet.reject(state.paused, &match?({^entity, _device}, &1)),
        else: state.paused

    state =
      state.heard[entity]
      |> put_in(heard)
      |> look_at(entity)
      |> look_for_sign(entity, last)
      |> look_for_off(entity)

    turns = Map.reject(state.turns, &(&1 == {entity, turned(report)}))
    wanted = Wanted.hear(state.wanted, entity, report)
    on_since = OnOff.on_since(state.on_since, entity, report)
    over = if heard.away?, do: Map.delete(state.over, entity), else: state.over
    state = %{state | paused: paused, wanted: wanted, on_since: on_since, over: over}
    state = %{state | turns: turns, silence: Silence.hear(state, entity, last)}
    state |> drop_ended() |> go_on(entity, report)
  end

  @doc """
  Takes in that Home Assistant does not have an entity, or not yet, or no more.

  One that it had before is away, as if it said so itself. One that it never had stays unknown.
  """
  @spec miss(t(), String.t()) :: {[HomeAssistant.action()], t()}
  def miss(state, entity) when is_map_key(state.heard, entity),
    do: hear(state, entity, %{state: "unavailable", attributes: %{}})

  def miss(state, _entity), do: {[], state}

  @doc """
  Takes in that Home Assistant is done with an action.

  This counts for the start of an activity. As a rule, the hub says a moment later that the activity runs. It counts too
  for a light or a plug that says nothing new, because it was so already.
  """
  @spec done(t(), HomeAssistant.action()) :: t()
  def done(state, %{entity: hub, data: %{activity: name}}) do
    case state.heard[hub] do
      %{attributes: %{"activity_starting" => ^name}} ->
        put_in(state.heard[hub].last_word, :awaited)

      _it_said_so_already_or_does_something_else ->
        state
    end
  end

  def done(state, another) do
    wanted = Wanted.done(state.wanted, another)
    %{state | wanted: wanted, silence: Silence.done(state.silence, another)}
  end

  @doc """
  What goes out now because a voice device listens in a room, or has given its answer. `now` is the moment of a new mute.
  """
  @spec silence(t(), now :: DateTime.t()) :: {[HomeAssistant.action()], t()}
  def silence(state, now) do
    {actions, silence} = Silence.next(state, now)
    {actions, %{state | silence: silence}}
  end

  @doc """
  A push on a tile: the actions to send, and what the app then knows. It is the tile of an activity, the one for off, or the
  one of a light, a plug or a group. `said_yes?` is for a push after the question that some of them need.
  """
  @spec push(t(), Plan.t(), String.t(), said_yes? :: boolean()) ::
          {:ok, [HomeAssistant.action()], t()} | {:error, House.refusal()}
  def push(state, plan, tile_id, said_yes? \\ false) do
    plan = there(state, plan)

    case Plan.on_off(plan, tile_id) do
      nil ->
        asks? = not said_yes? and tile_asks?(state, plan, tile_id)
        state |> push_tile(plan, tile_id) |> with_sound(plan) |> only_after_yes(asks?)

      thing ->
        asks? = not said_yes? and OnOff.asks?(thing, :push, state)
        state |> with_wanted(OnOff.push(thing, state)) |> only_after_yes(asks?)
    end
  end

  defp tile_asks?(state, plan, tile_id) do
    case Plan.tile(plan, tile_id) do
      {:ok, tile} ->
        tile = for_the_end(state, plan, tile)
        Enum.any?(tile.parts, &part_asks?(&1, state, plan, tile))

      {:error, :unknown_tile} ->
        false
    end
  end

  # What is on its way already has had its yes, and nobody has to say yes to an Off that finds all of it off. But an Off that sends
  # nothing now can still wait, eg for a player that wakes up at this moment.
  defp part_asks?(:own, state, plan, tile) do
    tile.asks? and own_state(state, plan, tile) != :changing and
      case push_part(:own, [], state, plan, tile) do
        {:ok, [], pushed} -> own_state(pushed, plan, tile) == :changing
        {:ok, _actions, _pushed} -> true
        {:error, _nothing_goes_out} -> false
      end
  end

  defp part_asks?({:room, room}, state, _plan, _tile), do: tile_asks?(state, room, room.place.off)
  defp part_asks?({thing, key}, state, _plan, _tile), do: OnOff.asks?(thing, key, state)

  # Nobody has to answer a question about something that does not work now.
  defp only_after_yes({:ok, _actions, _state}, true), do: {:error, :asks}
  defp only_after_yes(result, _asks?), do: result

  defp with_wanted(state, {:ok, actions, wanted}), do: {:ok, actions, %{state | wanted: wanted}}
  defp with_wanted(_state, {:error, reason}), do: {:error, reason}

  # What a push turns off gets its sound back first. Otherwise it has none the next time.
  defp with_sound({:ok, actions, state}, plan),
    do: {:ok, actions, update_in(state.silence, &Silence.give_back(&1, plan.entities))}

  defp with_sound({:error, reason}, _plan), do: {:error, reason}

  defp push_tile(state, plan, tile_id) do
    with {:ok, tile} <- Plan.tile(plan, tile_id) do
      tile = for_the_end(state, plan, tile)

      {sent, pushed, wrong} =
        Enum.reduce(tile.parts, {[], state, []}, fn part, {sent, state, wrong} ->
          case push_part(part, sent, state, plan, tile) do
            {:ok, sent, state} -> {sent, state, wrong}
            {:error, reason} -> {sent, state, wrong ++ [{part, reason}]}
          end
        end)

      case wrong do
        [{:own, reason} | _others] when tile.runs? -> {:error, reason}
        [{_part, reason} | _others] when length(wrong) == length(tile.parts) -> {:error, reason}
        _something_went_out -> {:ok, sent, pushed}
      end
    end
  end

  # `sent` has the actions of the parts before this one.
  defp push_part(:own, sent, state, plan, tile) do
    state = use_room(state, plan, tile.id)

    with :ok <- own_answers(state, plan, tile),
         shown = own_state(state, plan, tile),
         {:ok, actions, pushed} <- do_push(state, tile, shown) do
      actions = beside(state, tile, shown) ++ actions
      {:ok, sent ++ actions, pushed |> start_counts(plan, tile) |> turn(plan, actions)}
    end
  end

  # A TV gets its Off once, because a second one can turn it on. A room that does not answer can be off already.
  defp push_part({:room, room} = part, sent, state, plan, tile) do
    case push_tile(state, room, room.place.off) do
      {:ok, actions, state} -> {:ok, sent ++ (actions -- sent), state}
      error -> if so_far(part, state, plan, tile) == :on, do: {:ok, sent, state}, else: error
    end
  end

  # The last word counts for a light that a room before this part turns on.
  defp push_part({thing, key}, sent, state, _plan, _tile) do
    with {:ok, actions, state} <- with_wanted(state, OnOff.key(thing, key, state)) do
      now = for %{entity: entity} <- actions, do: entity
      {:ok, Enum.reject(sent, &(&1.entity in now)) ++ actions, state}
    end
  end

  # What a person started last counts only beside another activity that can be on at the same time.
  defp start_counts(state, plan, %{runs?: true, id: id} = tile) do
    others =
      for one <- plan.activities, one.id != id, {:ok, other} = Plan.tile(plan, one.id), do: other

    if tile.on != nil and Enum.any?(others, &both_on?(&1, tile)) do
      before = Enum.reject(state.started, &(&1.id == id))
      %{state | started: [Map.take(tile, [:id, :entity, :on]) | before]}
    else
      state
    end
  end

  defp start_counts(state, _plan, _nothing_runs), do: state

  # A hub runs one of its activities at a time.
  defp both_on?(%{entity: hub, on: {:activity, one}}, %{entity: hub, on: {:activity, another}}),
    do: one == another

  defp both_on?(%{on: on}, _another), do: on != nil

  # Those that are on their way, or that are on by what each device said last.
  defp drop_ended(state) do
    started =
      Enum.filter(state.started, fn %{id: id, entity: entity, on: on} ->
        match?({:tile, %{id: ^id}, _progress}, newest(state, entity)) or
          case on do
            {:all, conditions} -> Enum.all?(conditions, &said?(state, &1))
            of_a_hub -> reported(of_a_hub, state.heard[entity]) != :off
          end
      end)

    %{state | started: started}
  end

  # An activity can have steps of its own for its end. Then those turn the room off. A player that is away does not say that it
  # is off, so the room goes off then as with no such steps, and only the lamps do what the end says.
  defp for_the_end(state, plan, %{stops: stops} = off) when stops != %{} do
    with {:ok, %{id: id}, _progress} <- activity(state, plan),
         %{^id => stop} <- stops do
      {:ok, tile} = Plan.tile(plan, id)
      was_on? = own_state(state, plan, tile) == :was_on
      if was_on?, do: %{off | parts: stop.parts}, else: Map.merge(off, stop)
    else
      _nothing_runs_or_no_such_steps -> off
    end
  end

  defp for_the_end(_state, _plan, tile), do: tile

  @doc """
  A key that goes down, or that repeats: the actions to send, and what the app then knows.

  It is a key of the activity that runs, or of the device with the id in `of`. A key is one action, with two exceptions.
  The key for on of a player in a room with no hub does what a tile does. Its first action is the one for that player, and
  it has none when the push has nothing to send. And a key of a light, a plug or a group has one action for each thing that
  has to change.

  `said_yes?` is as for `push/4`.
  """
  @spec key(t(), Plan.t(), :activity | String.t(), Key.t() | String.t(), said_yes? :: boolean()) ::
          {:ok, [HomeAssistant.action()], t()} | {:error, House.refusal()}
  def key(state, plan, of \\ :activity, key, said_yes? \\ false) do
    plan = there(state, plan)

    case Plan.on_off(plan, of) do
      nil ->
        asks? = not said_yes? and key in asks_of(state, plan, of)
        state |> key_of_room(plan, of, key) |> only_after_yes(asks?)

      thing ->
        asks? = not said_yes? and OnOff.asks?(thing, key, state)
        state |> with_wanted(OnOff.key(thing, key, state)) |> only_after_yes(asks?)
    end
  end

  defp asks_of(state, plan, of) do
    case controls(state, plan, of) do
      {:ok, controls} -> asks(state, plan, controls)
      {:error, _no_keys} -> []
    end
  end

  # The keys that need a yes now. One that does what a tile does asks where that tile asks.
  defp asks(state, plan, %{has: has, asks: asks, uses: uses}) do
    Enum.filter(has, fn key ->
      case uses[key] do
        {:push, tile_id} -> tile_asks?(state, plan, tile_id)
        _its_own_use -> key in asks
      end
    end)
  end

  defp key_of_room(state, plan, of, key) do
    off? = turns_off?(state, plan, of, key)

    with {:ok, actions, state} <- do_key(state, plan, of, key) do
      state = state |> use_room(plan, key) |> turn(plan, actions)
      off = if off?, do: plan.hubs, else: []
      state = Enum.reduce(off, state, &off_again(&2, &1))
      {actions, silence} = end_silence(state, plan, of, key, off?, actions)
      {:ok, actions, %{state | silence: silence}}
    end
  end

  defp turns_off?(state, plan, of, key) do
    case controls(state, plan, of) do
      {:ok, %{off_keys: off_keys}} -> key in off_keys
      {:error, _it_has_no_keys} -> false
    end
  end

  # A key for the sound, or an Off, in a room that Orac itself has muted. The Mute of a person stays after the silence. Before each
  # other one, the sound comes back.
  defp end_silence(%{silence: silence} = state, plan, of, :mute, _off?, actions) do
    case Silence.by_a_person(silence, sound(state, plan, of)) do
      {:already, silence} -> {[], silence}
      {:not_yet, silence} -> {actions, silence}
    end
  end

  defp end_silence(%{silence: silence} = state, plan, of, key, off?, actions) do
    cond do
      key in Key.sound() -> {actions, Silence.give_back(silence, [sound(state, plan, of)])}
      off? -> {actions, Silence.give_back(silence, plan.entities)}
      true -> {actions, silence}
    end
  end

  defp sound(state, plan, of) do
    {:ok, %{level: player}} = controls(state, plan, of)
    player
  end

  @doc """
  A text that a person sends to what runs in a room: the action to send, and what the app then knows.

  It goes out only while the device takes one. An Apple TV does so while an app has a text field open.
  """
  @spec type(t(), Plan.t(), TypedText.t()) ::
          {:ok, HomeAssistant.action(), t()} | {:error, House.refusal() | :closed}
  def type(state, plan, text) do
    plan = there(state, plan)

    with :ok <- room_answers(state, plan),
         {:ok, controls, _progress} <- activity(state, plan),
         {:ok, keyboard} <- keyboard(controls),
         {:ok, field} <- field(state, keyboard),
         :ok <- takes_text(state, keyboard, field) do
      {:ok, Keyboard.type(keyboard, text), use_room(state, plan, :text)}
    end
  end

  @doc """
  What is in front on a player: what it says that it does, and in which app. It is `nil` when the player is away, or when
  nobody has heard of it.
  """
  @spec front(t(), player :: String.t() | nil) ::
          {state :: String.t(), app :: String.t() | nil} | nil
  def front(state, player) do
    case state.heard[player] do
      %{away?: false, state: does, attributes: attributes} -> {does, attributes["app_id"]}
      _away_or_never_heard -> nil
    end
  end

  @doc """
  How many times a key repeats while a person holds it.

  One hold makes the sound louder by 20 points at most. So a finger that rests on the key, or a
  button that sticks, does not take a room to its loudest. It is the same number of steps for a
  television that does not report its level.
  """
  @spec repeats(Key.t() | String.t()) :: non_neg_integer() | :infinity
  def repeats(:volume_up), do: div(@volume_rise, @volume_step) - 1
  def repeats(key), do: if(Key.repeats?(key), do: :infinity, else: 0)

  @doc "How many points one press of a volume key changes the level of a speaker by."
  @spec volume_step() :: pos_integer()
  def volume_step, do: @volume_step

  @doc """
  What the app waits for, by the entity or the room that has to say it.

  A push that waits for a busy hub waits for what that hub does. It has a time of its own only when the
  hub is away and has nothing left to say.
  """
  @spec waits(t()) :: %{about() => wait()}
  def waits(state) do
    off = for {hub, times} when times != :long <- state.off, do: {{:off, hub}, {:off, times}}

    words =
      for {hub, %{last_word: :awaited} = heard} <- state.heard,
          not can_toggle?(state.asked[hub]),
          do: {{:last_word, hub}, {:last_word, starting(heard)}}

    wishes = for {entity, wait} <- Wanted.waits(state.wanted), do: {{:wanted, entity}, wait}
    silence = Silence.waits(state)

    for entity <- Map.keys(state.heard) ++ Map.keys(state.asked),
        wait =
          wait(state.asked[entity], starting(state.heard[entity])) ||
            wait(newest(state, entity), nil),
        into: Map.new(off ++ words ++ wishes ++ silence),
        do: {entity, wait}
  end

  @doc "How long such a wait may take, by the name of that time in `Orac.House.Server`."
  @spec time(wait()) :: atom()
  def time({:off, _times}), do: :long_off
  def time({:last_word, _activity}), do: :last_word
  def time({what, _times} = wait) when what in [:power, :light], do: Wanted.time(wait)
  def time({what, _times} = wait) when what in [:talk, :answered, :sound], do: Silence.time(wait)
  def time({_request, {:television, 0, true}}), do: :television_silence
  def time({_request, {:television, _level, _plays?}}), do: :television_step

  # Home Assistant gives a hub 60 seconds to start an activity.
  def time({_request, starting}) when starting != nil, do: :longest_start
  def time({{:wake, %{wakes: %{left: 0}}}, nil}), do: :tile_answer
  def time({{:wake, _tile}, nil}), do: :wake_again
  def time({{:can_wake, _off, _awake}, nil}), do: :wake_again
  def time({{:off_again, _off, _awake}, nil}), do: :off_again
  def time({{:tile, %{steps: _steps}, _progress}, nil}), do: :room_answer
  def time({{:tile, _tile, _progress}, nil}), do: :tile_answer
  def time({{:before, _tile}, nil}), do: :before
  def time({{:afterwards, _tile}, nil}), do: :afterwards
  def time({{:sign, _tile}, nil}), do: :television_sign

  def time({{:turned_on, %{television: %{left: left}}}, nil}) when left > 0,
    do: :television_again

  def time({{waits, _tile}, nil}) when waits in [:turned_on, :toggled], do: :television_last
  def time({{:input, _tile}, nil}), do: :television_input
  def time({{:level, _level}, nil}), do: :volume_answer

  @doc """
  Ends a wait that takes too long. The actions are those that waited behind it.

  A start that never ends counts as over, also the one of a speaker that says nothing more. A push that
  nobody answers shows on its tile as failed. A push that waited behind one of those goes out, and gets its
  own time. A push that waited for the key before it goes out too, and what a push has to send afterwards
  goes out now. A push whose player sleeps on wakes it once more, as long as it has a wake left. An "off" whose player
  woke after it goes out once more. A push whose television gave no sign turns it on, and one whose television came on
  by that switches it to its input. A room that is off counts as off for a long time then. An activity whose hub says its
  last word late counts as started, but a push on another one goes on to wait. A light or a plug that did not go on or off
  shows that on its tile.
  """
  @spec give_up(t(), about()) :: {[HomeAssistant.action()], t()}
  def give_up(state, {:off, hub}), do: {[], %{state | off: Map.replace(state.off, hub, :long)}}

  def give_up(state, {:wanted, entity}),
    do: {[], update_in(state.wanted, &Wanted.give_up(&1, entity))}

  def give_up(state, {what, _id} = about) when what in [:talk, :sound],
    do: {[], %{state | silence: Silence.give_up(state, about)}}

  def give_up(state, {:last_word, hub}) do
    case state.heard[hub] do
      %{last_word: :awaited} -> {[], put_in(state.heard[hub].last_word, :late)}
      _it_came -> {[], state}
    end
  end

  def give_up(state, entity) do
    case waits(state)[entity] do
      {_request, {:television, _level, _plays?}} ->
        {[], put_in(state.heard[entity].back_to, nil)}

      {_request, starting} when starting != nil ->
        start_next(update_in(state.heard[entity], &end_start/1))

      {{:wake, %{wakes: %{left: left}} = tile}, nil} when left > 0 ->
        wake_again(state, entity, tile)

      {{:wake, tile}, nil} ->
        fail(state, entity, tile)

      {{:tile, tile, :changing}, nil} ->
        fail(state, entity, tile)

      {{:before, tile}, nil} ->
        state = %{state | asked: Map.delete(state.asked, entity)}
        start_next(put_in(state.next[entity], %{tile | before: %{}}))

      {{:afterwards, tile}, nil} ->
        {if_there(state, entity, tile.afterwards), end_push(state, entity)}

      {{waits, %{television: %{left: left}} = tile}, nil} when waits != :input and left > 0 ->
        turn_on_television(state, tile)

      {{:turned_on, %{television: %{toggle: toggle}} = tile}, nil} when toggle != nil ->
        toggle_television(state, tile)

      {{:input, tile}, nil} ->
        {if_there(state, entity, tile.television.input), end_push(state, entity)}

      # The wake came to nothing. A television that got its key for off can still have to answer it.
      {{:can_wake, %{sent: [_ | _]} = off, _awake}, nil} ->
        go_on(ask(state, entity, {:tile, %{off | steps: []}, :changing}), nil, nil)

      {{:off_again, off, _awake}, nil} ->
        off_once_more(end_push(state, entity), off)

      {_the_last_sign_or_a_level, nil} ->
        {[], end_push(state, entity)}

      nil ->
        {[], state}
    end
  end

  @doc "Takes in that Home Assistant refused an action. Gives the actions that waited behind it."
  @spec refuse(t(), HomeAssistant.action()) :: {[HomeAssistant.action()], t()}
  def refuse(state, action) do
    asked =
      for {about, request} <- state.asked,
          request = refused(request, about, action),
          into: %{},
          do: {about, request}

    wanted = Wanted.refuse(state.wanted, action)
    silence = Silence.refuse(state.silence, action)
    start_next(%{state | asked: asked, wanted: wanted, silence: silence})
  end

  @doc """
  Takes in the rooms that there are now. A person can take a room, an activity or a thing away at any time, in the files
  of the house. What was on its way there ends.
  """
  @spec keep(t(), [Plan.t()]) :: t()
  def keep(state, plans) do
    tiles = for plan <- plans, tile <- plan.tiles, do: tile.id

    asked =
      Map.reject(state.asked, fn
        {_speaker, {:level, _level}} -> false
        {_about, request} -> elem(request, 1).id not in tiles
      end)

    next = Map.filter(state.next, fn {_hub, tile} -> tile.id in tiles end)
    started = Enum.filter(state.started, &(&1.id in tiles))
    lit = for plan <- plans, thing <- plan.on_off, entity <- OnOff.entities(thing), do: entity
    {wanted, over} = {Map.take(state.wanted, lit), Map.take(state.over, lit)}
    state = %{state | asked: asked, next: next, started: started, wanted: wanted, over: over}
    update_in(state.silence, &Silence.keep(&1, plans))
  end

  @doc "When the next light or plug goes off by itself, because its file has `off after`. It is `nil` when none does."
  @spec next_off(t(), [Plan.t()]) :: DateTime.t() | nil
  def next_off(state, plans) do
    moments = for {_thing, _entity, moment} <- off_times(state, plans), do: moment
    Enum.min(moments, DateTime, fn -> nil end)
  end

  @doc """
  Turns off each light and each plug whose time is over. Each of them gets one action. When that one does nothing, the tile
  says so, as after a push.
  """
  @spec time_over(t(), [Plan.t()], now :: DateTime.t()) :: {[HomeAssistant.action()], t()}
  def time_over(state, plans, now) do
    over =
      for {thing, entity, moment} <- off_times(state, plans),
          DateTime.compare(moment, now) != :gt,
          do: {entity, thing}

    over
    |> Enum.uniq_by(fn {entity, _thing} -> entity end)
    |> Enum.map_reduce(state, fn {entity, thing}, state ->
      {action, wanted} = OnOff.time_over(thing, entity, state)
      over = Map.put(state.over, entity, state.on_since[entity])
      {action, %{state | wanted: wanted, over: over}}
    end)
  end

  # Each thing says it for itself, so a group has nothing to add.
  defp off_times(state, plans) do
    for %{on_off: things} <- plans,
        %{group?: false} = thing <- things,
        thing = OnOff.only(thing, &is_map_key(state.heard, &1)),
        {entity, moment} <- OnOff.off_times(thing, state),
        do: {thing, entity, moment}
  end

  @doc "The room as a screen shows it."
  @spec room(t(), Plan.t()) :: Room.t()
  def room(state, plan) do
    plan = there(state, plan)
    {remote, level} = remote(state, plan)

    %Room{
      id: plan.id,
      name: plan.name,
      answering?: room_answers(state, plan) == :ok,
      linked?: state.linked?,
      language: state.region.language,
      tiles: Enum.map(plan.tiles, &tile(state, plan, &1)),
      remote: remote,
      volume: volume(state, plan, level),
      devices: Enum.map(plan.devices, &device(state, plan, &1)),
      lights: plan.lights,
      panel: plan.panel,
      house?: plan.house?
    }
  end

  @doc "Whether a push on this tile is on its way. When it fails, the tile shows that."
  @spec changing?(t(), Plan.t(), tile_id :: String.t()) :: boolean()
  def changing?(state, plan, tile_id) do
    room = room(state, plan)
    Enum.any?(room.tiles ++ room.devices, &match?(%{id: ^tile_id, state: :changing}, &1))
  end

  @doc "Every room with its cameras, as `Orac.House.rooms_with_cameras/1` gives them."
  @spec rooms_with_cameras(t(), [Plan.t()]) :: [Room.t()]
  def rooms_with_cameras(state, plans), do: state |> both_ways(plans) |> elem(1)

  @doc """
  Every room with no camera, as `Orac.House.rooms/1` gives them, and the same rooms with their cameras. A house needs both after each
  change, and most of its rooms have no camera. So it works out only the others twice.

  The whole house is there only while it has a tile or a device. A room with nothing in it comes after all others, also when a file
  names it first.
  """
  @spec both_ways(t(), [Plan.t()]) :: {[Room.t()], [Room.t()]}
  def both_ways(state, plans) do
    both =
      for plan <- Plan.in_sight(plans) do
        room = room(state, plan)

        if plan.cameras == [],
          do: {room, room},
          else: {room(state, Plan.without_cameras(plan)), room}
      end

    {rooms, with_cameras} = Enum.unzip(both)
    {for_a_screen(rooms), for_a_screen(with_cameras)}
  end

  defp for_a_screen(rooms) do
    rooms
    |> Enum.reject(&(&1.house? and &1.tiles == [] and &1.devices == []))
    |> Enum.sort_by(&Room.empty?/1)
  end

  @doc "The camera with this id, when it is in one of these rooms. An id of something else is none."
  @spec camera(t(), [Plan.t()], id :: String.t()) :: {:ok, Camera.t()} | :none
  def camera(state, plans, id) do
    devices = Enum.flat_map(rooms_with_cameras(state, plans), & &1.devices)
    camera = plans |> Enum.flat_map(& &1.cameras) |> Enum.find(&(&1.id == id))
    if camera != nil and Enum.any?(devices, &(&1.id == id)), do: {:ok, camera}, else: :none
  end

  @doc "Whether a person can type a text on something in these rooms, eg on an Apple TV, while its activity runs."
  @spec takes_texts?(t(), [Plan.t()]) :: boolean()
  def takes_texts?(state, plans) do
    Enum.any?(Plan.in_sight(plans), fn plan ->
      Enum.any?(there(state, plan).activities, &(text(state, &1) != nil))
    end)
  end

  @doc """
  The remote of each activity of a room, as if that activity ran and each of its keys worked. One in which nothing plays
  never runs, so it has no key.
  """
  @spec remotes(t(), Plan.t()) :: [Remote.t()]
  def remotes(state, plan) do
    plan = there(state, plan)

    never_on =
      for %{runs?: false, id: id, name: name} <- plan.tiles,
          id != plan.place.off,
          do: %Remote{id: id, name: name, state: :on, keys: []}

    for(one <- plan.activities, do: remote(state, plan, one, :on, one.has)) ++ never_on
  end

  defp update(nil, report, _asked) do
    said(report, %{
      away?: report.state == "unavailable",
      back_to: nil,
      last_word: nil,
      can_take: PlayKeys.can(report.attributes),
      can_turn_on?: can_turn_on?(report.attributes)
    })
  end

  defp update(last, %{state: "unavailable"}, _asked), do: go_away(last)

  defp update(last, report, asked) do
    said(report, %{
      away?: false,
      back_to: back_to(last, report, asked),
      last_word: last_word(last, report),
      can_take: last.can_take ||| PlayKeys.can(report.attributes),
      can_turn_on?: last.can_turn_on? or can_turn_on?(report.attributes)
    })
  end

  defp can_turn_on?(%{"supported_features" => features}) when is_integer(features),
    do: (features &&& @can_turn_on) != 0

  defp can_turn_on?(_says_nothing), do: false

  defp said(%{state: state, attributes: attributes}, more),
    do: Map.merge(more, %{state: state, attributes: attributes})

  # An entity that goes away keeps what it last said about itself.
  defp go_away(last), do: %{last | away?: true, back_to: nil}

  # A hub that only says once more what it starts has not said its last word.
  defp last_word(last, report) do
    if last.attributes["activity_starting"] == report.attributes["activity_starting"],
      do: last.last_word
  end

  defp end_start(hub),
    do: %{hub | attributes: %{hub.attributes | "activity_starting" => nil}, last_word: nil}

  # A speaker that starts to play its television says first that it is at 0. A moment later it says that it
  # plays the television. After 2 seconds its level rises again, in steps. The start is over when the speaker
  # has its old level, or the one that a key asked for. It is over too when somebody turns the speaker down.
  # A speaker that plays its television already does not start it, so there a 0 is what a person wants.
  defp back_to(last, report, asked) do
    case {last.back_to, reported_volume(last), reported_volume(report)} do
      {_level, _last, %{level: now}} when asked == {:level, now} ->
        nil

      {nil, %{level: level}, %{level: 0}} when level > 0 ->
        if plays_television?(last), do: nil, else: level

      {level, %{level: last}, %{level: now}} when level != nil and now >= last and now < level ->
        level

      _no_start_or_no_more ->
        nil
    end
  end

  defp plays_television?(%{attributes: attributes}), do: attributes["source"] == "TV"
  defp plays_television?(_never_heard), do: false

  # A room has only the devices that Home Assistant has told the app about, and only the keys that they can take.
  defp there(state, plan) do
    can_take? = fn
      player, :power_on -> state.heard[player].can_turn_on?
      player, key -> PlayKeys.one_of?(key, state.heard[player].can_take)
    end

    Plan.only(plan, &is_map_key(state.heard, &1), can_take?)
  end

  # What a report on an entity changes for each request. A push in a room with no hub takes the steps
  # that waited for it. After that, a request that is answered is over, and a hub can be free.
  defp go_on(state, entity, report) do
    {actions, asked} =
      Enum.flat_map_reduce(state.asked, %{}, fn {about, request}, left ->
        {actions, request} = take_steps(state, request)
        answered? = answered?(state, request, if(about == entity, do: report))

        case if(answered?, do: what_follows(request), else: request) do
          nil -> {actions, left}
          request -> {actions, Map.put(left, about, request)}
        end
      end)

    {next, state} = start_next(%{state | asked: asked})
    {actions ++ next, state}
  end

  defp take_steps(state, {:tile, %{steps: steps} = tile, :changing}) do
    {now, later} = Enum.split_with(steps, &holds?(state, &1.condition))
    actions = Enum.map(now, & &1.action)
    {actions, {:tile, %{tile | steps: later, sent: tile.sent ++ actions}, :changing}}
  end

  defp take_steps(_state, request), do: {[], request}

  # A push sends no more wakes as soon as its player says that it is awake, or goes away. What the player said
  # before the push does not count. Right after an "off" it can still say that it is awake.
  defp look_at(state, player) do
    change_requests(state, fn
      {:tile, %{wakes: %{over: {^player, _states} = over}}, :changing} = push ->
        if holds?(state, over), do: no_more_wakes(push), else: push

      another ->
        another
    end)
  end

  defp no_more_wakes({:tile, tile, progress}), do: {:tile, %{tile | wakes: nil}, progress}

  # The sign that a television came on: its speaker turns to it. One that plays it already can give no sign.
  defp look_for_sign(state, speaker, last) do
    if not plays_television?(last) and plays_television?(state.heard[speaker]),
      do: change_requests(state, &came_on(&1, speaker)),
      else: state
  end

  # A television that came on by the hub has its input from the hub too. One that came on by a later key was still
  # off when the hub sent that.
  defp came_on({:tile, %{television: %{speaker: speaker}} = tile, :changing}, speaker),
    do: {:tile, %{tile | television: nil}, :changing}

  defp came_on({:sign, %{television: %{speaker: speaker}}}, speaker), do: nil

  defp came_on({waits, %{television: %{speaker: speaker}} = tile}, speaker)
       when waits in [:turned_on, :toggled],
       do: {:input, tile}

  defp came_on(request, _speaker), do: request

  # The time in which a room is off begins with the first word of its hub. When the hub does something else or goes
  # away, nobody knows any more how long the television is off.
  defp look_for_off(state, hub) do
    heard = state.heard[hub]
    off? = not heard.away? and reported({:activity, Harmony.power_off()}, heard) == :on
    change = if off?, do: &Map.put_new(&1, hub, 0), else: &Map.delete(&1, hub)
    update_in(state.off, change)
  end

  # Somebody turned the room off once more, or a device there. So that time begins again.
  defp off_again(state, hub) do
    case state.off do
      %{^hub => :long} -> put_in(state.off[hub], 0)
      %{^hub => times} -> put_in(state.off[hub], times + 1)
      _the_room_is_on -> state
    end
  end

  # Somebody pushes a tile or presses a key.
  defp use_room(state, plan, what) do
    state = if what in [plan.place.off, :power_off], do: state, else: stay_awake(state, plan.id)
    Enum.reduce(plan.hubs, state, &use_hub(&2, &1, what))
  end

  # A player that wakes after an "off" stays awake then. Only another "off" says nothing new.
  defp stay_awake(state, room) do
    case state.asked[room] do
      {waits, _off, _awake} when waits in @after_a_wake -> end_push(state, room)
      _nothing_to_take_back -> state
    end
  end

  # The one key for on and off can still go out for a push. A second push on the tile of that push says nothing new.
  # Each request has its tile in the second place.
  defp use_hub(state, hub, what) do
    with request when request != nil <- state.asked[hub],
         %{id: id, television: %{toggle: %{}}} when id != what <- elem(request, 1) do
      update_in(state.used, &MapSet.put(&1, hub))
    else
      _nothing_to_hold_back -> state
    end
  end

  # The link to Home Assistant broke, or it is back. After that, no push wakes a player or a television, and no "off"
  # goes out once more.
  defp nothing_more({:tile, %{wakes: _wakes}, _progress} = push), do: no_more_wakes(push)

  defp nothing_more({:tile, %{television: _television} = tile, progress}),
    do: {:tile, %{tile | television: nil}, progress}

  defp nothing_more({waits, _tile}) when waits in @for_television, do: nil
  defp nothing_more({waits, _off, _awake}) when waits in @after_a_wake, do: nil
  defp nothing_more(request), do: request

  # A request that becomes `nil` is over.
  defp change_requests(state, change) do
    asked =
      for {about, request} <- state.asked,
          request = change.(request),
          into: %{},
          do: {about, request}

    %{state | asked: asked}
  end

  # A television with no sign has probably missed the keys before this one. If it is on after all, this key does
  # nothing. When its speaker can give no sign, the app cannot see what the key does, and no more of them follow.
  defp turn_on_television(state, %{entity: hub, television: %{on: on}} = tile) do
    cond do
      answers(state, hub) != :ok -> {[], end_push(state, hub)}
      can_give_sign?(state, tile) -> {[on], turned_on(state, tile)}
      true -> {[on], end_push(state, hub)}
    end
  end

  # After a second push on its tile, `left` can go below 0. So each key for on gives the television its time again.
  defp turned_on(state, tile),
    do: ask(state, tile.entity, {:turned_on, update_in(tile.television.left, &(&1 - 1))})

  # A television that is on would go off by this key. So nothing may say that it is on, and nobody may have used the
  # room since the push: a person who does can have the picture.
  defp toggle_television(state, %{entity: hub, television: %{toggle: toggle}} = tile) do
    if answers(state, hub) == :ok and can_give_sign?(state, tile) and hub not in state.used,
      do: {[toggle], ask(state, hub, {:toggled, tile})},
      else: {[], end_push(state, hub)}
  end

  # Whether that key can still go out for a push whose television has not given its sign.
  defp can_toggle?({:sign, %{television: %{toggle: toggle}}}), do: toggle != nil
  defp can_toggle?(_another_request), do: false

  defp no_toggle(%{television: %{}} = tile), do: put_in(tile.television.toggle, nil)
  defp no_toggle(tile), do: tile

  # A speaker goes on to play its television for some minutes after that one went off.
  defp can_give_sign?(state, %{television: %{speaker: speaker}}),
    do: answers(state, speaker) == :ok and not plays_television?(state.heard[speaker])

  defp if_there(state, hub, actions), do: if(answers(state, hub) == :ok, do: actions, else: [])

  # The time for the next wake has come. While Home Assistant is not connected to the player, a wake would get
  # lost. So that one stays here. It counts all the same, so that no wake comes long after the push.
  defp wake_again(state, room, %{wakes: wakes} = tile) do
    push = {:tile, %{tile | wakes: %{wakes | left: wakes.left - 1}}, :changing}

    cond do
      # It was awake at the push already, and only its television is late.
      holds?(state, wakes.over) -> {[], ask(state, room, no_more_wakes(push))}
      holds?(state, wakes.condition) -> {[wakes.action], ask(state, room, push)}
      true -> {[], ask(state, room, push)}
    end
  end

  defp fail(state, entity, tile),
    do: start_next(state |> forget(tile) |> ask(entity, {:tile, tile, :failed}))

  # In a room with no hub, all the devices together answer a push.
  defp answered?(state, {:tile, %{steps: _steps} = tile, _progress}, _report),
    do: so?(state, tile)

  defp answered?(state, {:can_wake, _off, awake}, _report), do: holds?(state, awake)

  # Somebody has turned it off meanwhile, or it went away.
  defp answered?(state, {:off_again, _off, awake}, _report), do: not holds?(state, awake)

  defp answered?(_state, _request, nil), do: false

  # A hub names a new activity when it begins to start it. When a person starts another one with a
  # Harmony remote at that moment, the push hears of that one first.
  defp answered?(_state, {:tile, %{on: {:activity, name}}, progress}, report),
    do: running(report) == name or (progress == :failed and starting(report) != nil)

  # A person used the Harmony remote after the push. So the room does what that person wants.
  defp answered?(state, {:before, tile}, _report) do
    hub = state.heard[tile.entity]
    starting(hub) != nil or not is_map_key(tile.before, running(hub))
  end

  defp answered?(_state, {:level, level}, report),
    do: match?(%{level: ^level}, reported_volume(report))

  # There is nothing to send afterwards when the hub does something else by then.
  defp answered?(state, {_afterwards_or_for_television, tile}, _report),
    do: reported(tile.on, state.heard[tile.entity]) == :off

  defp what_follows({:tile, %{afterwards: [_ | _]} = tile, :changing}), do: {:afterwards, tile}
  defp what_follows({:tile, %{television: %{}} = tile, :changing}), do: {:sign, tile}
  defp what_follows({:can_wake, off, awake}), do: {:off_again, off, awake}
  defp what_follows(_another_request), do: nil

  # What is left of a request after Home Assistant refused this action. A push that has another wake goes on:
  # Home Assistant can find out by a wake that it lost the player, and then it connects again.
  defp refused({:tile, %{wakes: %{action: action, left: left}}, :changing} = push, _room, action)
       when left > 0,
       do: push

  defp refused({waits, %{sent: sent} = tile, _progress_or_awake} = request, _room, action)
       when waits in [:tile, :can_wake],
       do: if(action in sent, do: {:tile, tile, :failed}, else: request)

  defp refused({:tile, %{action: action} = tile, :changing}, _entity, action),
    do: {:tile, tile, :failed}

  defp refused({:level, _level}, entity, %{entity: entity}), do: nil
  defp refused(request, _entity, _action), do: request

  # The activity that a hub runs, or "PowerOff".
  defp running(report), do: report.attributes["current_activity"]

  # What an entity starts now, as the type `start` says. A hub that turns a room off starts "PowerOff".
  defp starting(%{attributes: %{"activity_starting" => name}}), do: name

  defp starting(%{back_to: level} = speaker) when level != nil,
    do: {:television, reported_volume(speaker).level, plays_television?(speaker)}

  defp starting(_another_report), do: nil

  # A hub that starts an activity, or a television with no hub that is off. Nothing is paused then.
  defp begins_again?(%{attributes: %{"activity_starting" => name}}), do: name != nil
  defp begins_again?(%{state: state}), do: state == "off"

  # What a TV or a player that says this has done.
  defp turned(%{state: says}), do: if(Appliance.awake?(says), do: :power_on, else: :power_off)
  defp turned(nil), do: nil

  defp wait({:tile, _tile, :failed}, nil), do: nil
  defp wait(nil, nil), do: nil

  # The first wake can itself be a step that waits. The time for the next one begins when it has gone out.
  defp wait({:tile, %{wakes: %{action: wake}, sent: sent} = tile, :changing} = push, nil),
    do: {if(wake in sent, do: {:wake, tile}, else: push), nil}

  defp wait(request, starting), do: {request, starting}

  # What goes out with a push on an activity of a hub, for the devices that the hub does not reach. While an "off" is on its
  # way, a second key for off can turn a television on.
  defp beside(_state, %{runs?: false}, :changing), do: []

  defp beside(state, %{beside: steps}, _shown) do
    for %{condition: condition, action: action} <- steps, holds?(state, condition), do: action
  end

  defp beside(_state, _tile_of_no_hub, _shown), do: []

  # In a room with no hub, a push sends each step that can go out now, and some of the others wait. It can also
  # have nothing to send, because the room is like that already: eg "off", while a player does not wake up. Then
  # it only ends the push that is on its way. A wake that is out can still turn the room on after an "off".
  defp do_push(state, %{steps: steps, entity: room} = tile, shown) do
    {now, others} = Enum.split_with(steps, &holds?(state, &1.condition))
    actions = Enum.map(now, & &1.action)
    later = Enum.filter(others, & &1.waits?)

    cond do
      shown == :was_on -> {:error, :no_answer}
      shown in [:on, :changing] and not again?(state, tile, shown) -> {:ok, [], state}
      shown == :on -> {:ok, actions, state}
      not tile.runs? and wakes?(state, room) -> {:ok, actions, look_out(state, tile, actions)}
      actions == [] and so?(state, tile) -> {:ok, [], end_push(state, room)}
      # What is left of this push comes by itself, eg a TV that its player turns on over HDMI.
      actions == [] and shown == :changing -> {:ok, [], state}
      actions == [] -> {:error, :no_answer}
      tile.on == nil and later == [] -> {:ok, actions, end_push(state, room)}
      true -> {:ok, actions, wait_for(state, tile, actions, later)}
    end
  end

  defp do_push(state, %{on: {:activity, _name}} = tile, :on), do: push_again(state, tile)

  # A push on what the hub does already also takes back the push that waits.
  defp do_push(state, %{on: {:activity, name}, entity: hub} = tile, _shown) do
    case on_its_way(state, hub) do
      nil ->
        {actions, state} = send_out(state, hub, tile)
        {:ok, actions, state}

      ^name ->
        {:ok, [], %{state | next: Map.delete(state.next, hub)}}

      _something_else ->
        {actions, state} = take_turn(state, hub, tile)
        {:ok, actions, state}
    end
  end

  # The hub does that already, so this push is for the television. One that is off comes on and misses the key for
  # its input. So with no sign until now, the push goes on as one after which the television stayed off. Its one key for
  # on and off can still come from the push that started the activity, and never from a later one.
  defp push_again(state, %{television: nil} = tile),
    do: {:ok, tile.power, off_again(state, tile.entity)}

  defp push_again(state, %{entity: hub, television: %{on: on, input: input}} = tile) do
    case state.asked[hub] do
      {:toggled, _tile} ->
        {:ok, [], state}

      {:input, _tile} ->
        {:ok, [on | input], state}

      {waits, pushed} when waits in @for_television ->
        {:ok, [on | input], state |> end_push(hub) |> watch_television(pushed)}

      _nothing_waits ->
        {:ok, [on | input], watch_television(state, no_toggle(tile))}
    end
  end

  defp watch_television(state, tile),
    do: if(can_give_sign?(state, tile), do: turned_on(state, tile), else: state)

  # What a hub does now, or does next because of a push. Until its last word, it does that.
  defp on_its_way(state, hub) do
    case state.asked[hub] do
      {:tile, %{on: {:activity, name}}, :changing} -> name
      {:before, %{on: {:activity, name}}} -> name
      _no_push -> starting(state.heard[hub])
    end
  end

  # An "off" that waits for the key before it has not gone out, so a push on an activity takes its place. A
  # hub that is busy gets the push when it is free. The hub did something else before that push, so its television did
  # not sleep for a long time.
  defp take_turn(state, hub, tile) do
    case state.asked[hub] do
      {:before, _off} -> start(state, hub, tile)
      _the_hub_is_busy -> {[], put_in(state.next[hub], no_toggle(tile))}
    end
  end

  # The push that waits goes out when its hub is free.
  defp start_next(state) do
    Enum.flat_map_reduce(state.next, state, fn {hub, tile}, state ->
      if answers(state, hub) == :ok and on_its_way(state, hub) == nil,
        do: start(forget(state, tile), hub, tile),
        else: {[], state}
    end)
  end

  # The hub can do that already: a person started it with a Harmony remote meanwhile, or the push before
  # it came to nothing.
  defp start(state, hub, tile) do
    if reported(tile.on, state.heard[hub]) == :on,
      do: {[], %{state | asked: Map.delete(state.asked, hub)}},
      else: send_out(state, hub, tile)
  end

  defp send_out(state, hub, tile) do
    state = update_in(state.used, &MapSet.delete(&1, hub))

    case tile.before[running(state.heard[hub])] do
      nil -> {[tile.action], ask(state, hub, {:tile, for_television(state, tile), :changing})}
      key -> {[key], ask(state, hub, {:before, tile})}
    end
  end

  # When another activity runs and the speaker plays the television, that one is on. The one key for on and off is only
  # for the television of a room that was off for a long time.
  defp for_television(state, %{entity: hub, television: %{speaker: speaker}} = tile) do
    off? = running(state.heard[hub]) == Harmony.power_off()

    cond do
      state.off[hub] == :long -> tile
      not off? and plays_television?(state.heard[speaker]) -> %{tile | television: nil}
      true -> no_toggle(tile)
    end
  end

  defp for_television(_state, tile), do: tile

  defp forget(state, tile),
    do: %{state | next: Map.reject(state.next, fn {_hub, waiting} -> waiting == tile end)}

  defp again?(state, %{again: again}, shown) do
    case again do
      %{^shown => conditions} -> Enum.all?(conditions, &holds?(state, &1))
      _once -> false
    end
  end

  defp wait_for(state, tile, sent, later) do
    tile = Map.merge(tile, %{steps: later, sent: sent})
    ask(state, tile.entity, {:tile, tile, :changing})
  end

  defp end_push(state, room), do: %{state | asked: Map.delete(state.asked, room)}

  # What a push on the tile for off sends now. It sends nothing when the player went away meanwhile.
  defp off_once_more(state, off) do
    case do_push(state, off, :off) do
      {:ok, actions, state} -> {actions, state}
      {:error, :no_answer} -> {[], state}
    end
  end

  # Whether a wake is on its way in this room.
  defp wakes?(state, room) do
    case state.asked[room] do
      {:tile, %{wakes: %{action: wake}, sent: sent}, :changing} -> wake in sent
      _no_push_that_wakes -> false
    end
  end

  # A person turned the room off meanwhile, and this is what went out for that.
  defp look_out(state, %{entity: room} = off, sent) do
    {:tile, %{wakes: %{awake: awake}}, :changing} = state.asked[room]
    ask(state, room, {:can_wake, Map.put(off, :sent, sent), awake})
  end

  # Whether everything is as this tile with steps wants it. Where nothing reports, that is so when all of them went out.
  defp so?(_state, %{on: nil, steps: steps}), do: steps == []
  defp so?(state, %{on: {:all, conditions}}), do: Enum.all?(conditions, &holds?(state, &1))

  defp do_key(state, plan, of, key) do
    with {:ok, controls} <- controls(state, plan, of),
         :ok <- thing_answers(state, plan, controls),
         {:ok, use} <- Plan.key(controls, key) do
      used = use_key(use, key, state, plan, controls)
      done? = used == {:error, :no_answer} and done?(state, plan, controls, key, use)
      if done?, do: {:ok, [], state}, else: used
    else
      {:error, reason} -> with :ok <- room_answers(state, plan), do: {:error, reason}
    end
  end

  # On for what is on already has nothing to send, and neither has Off for what is off, as for a light. So a key that comes behind it
  # can go out. But what is on its way can still change that. `working/3` does not ask this, because the screen has only the keys that
  # do something.
  defp done?(state, plan, %{on: [_ | _] = on, player: player}, :power_on, _use),
    do: Enum.all?(on, &holds?(state, &1)) and :power_off not in on_their_way(state, plan, player)

  # Home Assistant also says "off" of an Apple TV that it is not connected to. That key waits for the connection, so it is not done.
  defp done?(state, plan, %{player: player}, :power_off, {:if, {player, _while_on}, _action}) do
    match?(%{state: "off"}, Heard.now(state, player)) and
      :power_on not in on_their_way(state, plan, player)
  end

  defp done?(_state, _plan, _controls, _another_key, _use), do: false

  # What can still turn this device on or off: its own last On or Off, and what starts or ends in its room. A push can also wait
  # until a hub is free.
  defp on_their_way(state, plan, player) do
    off = [plan.place.off, Harmony.power_off()]
    tiles = for {:tile, %{id: id}, :changing} <- [newest(state, plan.id)], do: id
    now = for hub <- plan.hubs, name = on_its_way(state, hub), do: name
    next = for hub <- plan.hubs, %{on: {:activity, name}} <- [state.next[hub]], do: name

    in_room =
      for one <- tiles ++ now ++ next, do: if(one in off, do: :power_off, else: :power_on)

    [state.turns[player] | in_room]
  end

  defp controls(state, plan, :activity) do
    with {:ok, controls, _progress} <- activity(state, plan), do: {:ok, controls}
  end

  defp controls(_state, plan, device_id), do: Plan.device(plan, device_id)

  defp use_key({:push, tile_id}, _key, state, plan, _controls),
    do: push_tile(state, plan, tile_id)

  defp use_key({:direct, own, by_hub}, key, state, plan, controls) do
    case use_key(own, key, state, plan, controls) do
      {:ok, actions, state} -> {:ok, actions, remember(state, key, player(by_hub))}
      {:error, _reason} -> use_key(by_hub, key, state, plan, controls)
    end
  end

  defp use_key({:if, condition, action}, key, state, plan, _controls) do
    if holds?(state, condition) do
      {:ok, [action], state |> turn_off(key, plan) |> remember(key, player(action))}
    else
      why_not(state, condition)
    end
  end

  # Nobody tells the app whether a film plays, so it goes by what it sent last to that device.
  defp use_key(:play_or_pause, _key, state, plan, %{uses: uses} = controls) do
    turn = if MapSet.member?(state.paused, player(uses.pause)), do: :play, else: :pause
    use_key(uses[turn], turn, state, plan, controls)
  end

  defp use_key({:speaker, speaker}, key, state, plan, _controls) do
    case volume(state, plan, speaker) do
      nil -> {:error, :no_answer}
      volume -> use_speaker(key, volume, state, speaker)
    end
  end

  defp use_key(%{entity: hub} = by_hub, key, state, _plan, _controls) do
    cond do
      answers(state, hub) != :ok ->
        {:error, :no_answer}

      takes_keys?(state, hub) ->
        {:ok, [by_hub], state |> take_back(by_hub) |> remember(key, player(by_hub))}

      true ->
        {:error, :changing}
    end
  end

  # A player that answers can take this key at another moment, eg when something plays there.
  defp why_not(state, {:takes, {player, _states}, _numbers}),
    do: with(:ok <- answers(state, player), do: {:error, :no_such_key})

  defp why_not(_state, _condition), do: {:error, :no_answer}

  # While a hub starts an activity, Home Assistant keeps every key for it, and at the end it sends them all at once. So
  # the app sends none. When only the last word of the hub is late, Home Assistant passes them on. A push that waits
  # for that word starts another activity soon.
  defp takes_keys?(state, hub) do
    case state.heard[hub] do
      %{last_word: :late} -> not is_map_key(state.next, hub)
      _no_late_word -> on_its_way(state, hub) == nil
    end
  end

  # A person who uses a device of the hub now wants it as it is. A television that should be on is different: a
  # person can press the keys of another device while they wait for the picture. So only a key for that television
  # takes back what it gets.
  defp take_back(state, %{entity: hub, data: %{device: device}}) do
    case state.asked[hub] do
      {:afterwards, _tile} ->
        end_push(state, hub)

      {waits, %{television: %{on: %{data: %{device: ^device}}}}} when waits in @for_television ->
        end_push(state, hub)

      _another_request ->
        state
    end
  end

  # A person who turns a device of the room off does not want what is on its way there. An "off" that is on its way
  # goes on.
  defp turn_off(state, :power_off, %{id: room} = plan) do
    off = Enum.find(plan.tiles, &match?(%{stops: _of_the_whole_room, steps: _with_no_hub}, &1))

    case state.asked[room] do
      {waits, _off, _awake} when waits in @after_a_wake ->
        state

      _push ->
        if off && wakes?(state, room), do: look_out(state, off, []), else: end_push(state, room)
    end
  end

  defp turn_off(state, _another_key, _plan), do: state

  # What goes out can be the On or the Off of a TV or a player. One that says already that it did this has nothing more to say.
  defp turn(state, plan, actions) do
    turns =
      for action <- actions,
          %{player: player} = one <- plan.things,
          turns = Appliance.turns(one, action),
          turned(state.heard[player]) not in [nil, turns],
          into: state.turns,
          do: {player, turns}

    %{state | turns: turns}
  end

  defp remember(state, :pause, player), do: %{state | paused: MapSet.put(state.paused, player)}
  defp remember(state, :play, player), do: %{state | paused: MapSet.delete(state.paused, player)}
  defp remember(state, _key, _player), do: state

  # What plays: a device and the remote of its hub, or a device's own remote. One with both ways goes by its hub.
  defp player({:direct, _own, by_hub}), do: player(by_hub)
  defp player({:if, _condition, action}), do: player(action)
  defp player(%{entity: remote, data: data}), do: {remote, data[:device]}
  defp player(:play_or_pause), do: nil

  defp use_speaker(:mute, volume, state, speaker) do
    data = %{is_volume_muted: not volume.muted?}
    {:ok, [%{service: "media_player.volume_mute", entity: speaker, data: data}], state}
  end

  # The app sends the level, not a step: Home Assistant can lose one of two steps that overlap.
  defp use_speaker(key, %{level: heard}, state, speaker) do
    level = next_level(key, state.asked[speaker], heard)
    data = %{volume_level: level / 100}

    {:ok, [%{service: "media_player.volume_set", entity: speaker, data: data}],
     ask(state, speaker, {:level, level})}
  end

  # The next step starts from the level that the last press asked for, because the speaker's report
  # comes later than the next press. It stays near the level of the speaker: if the speaker hangs while a
  # person holds the key, the sound must not jump when the speaker comes back.
  defp next_level(key, asked, speaker) do
    from =
      case asked do
        {:level, level} -> level
        nil -> speaker
      end

    (from + step(key))
    |> max(speaker - @volume_lead)
    |> min(speaker + @volume_lead)
    |> max(0)
    |> min(100)
  end

  defp step(:volume_up), do: @volume_step
  defp step(:volume_down), do: -@volume_step

  defp ask(state, entity, request), do: %{state | asked: Map.put(state.asked, entity, request)}

  # An activity for the whole house has things of other rooms, and each of them answers for itself.
  defp room_answers(%{linked?: true}, %{house?: true}), do: :ok
  defp room_answers(state, plan), do: here_answers(state, plan)

  # One hub or one device that answers is enough. A room with nothing in it yet answers as soon as Home Assistant does.
  defp here_answers(%{linked?: true}, %{answers: []}), do: :ok

  defp here_answers(state, %{answers: answers}) do
    if Enum.any?(answers, &(answers(state, &1) == :ok)), do: :ok, else: {:error, :no_answer}
  end

  # A speaker can play music while nothing else in its room answers. So its own answer is enough for its keys.
  defp thing_answers(state, plan, %{is: is, player: player}) do
    with {:error, _reason} = no_answer <- here_answers(state, plan),
         do: if("speaker" in is, do: answers(state, player), else: no_answer)
  end

  # A hub that is away takes no push, also while another device in its room answers.
  defp own_answers(state, plan, tile) do
    with :ok <- room_answers(state, plan), do: tile_answers(state, tile)
  end

  defp tile_answers(_state, %{steps: _of_a_room_that_answers}), do: :ok
  defp tile_answers(state, %{entity: entity}), do: answers(state, entity)

  defp holds?(state, {:can_turn_on, television}) do
    with :ok <- answers(state, television),
         %{state: "off", attributes: attributes} <- state.heard[television] do
      can_turn_on?(attributes)
    else
      _on_or_away -> false
    end
  end

  # After a start of Home Assistant, a TV has no list until it was on once.
  defp holds?(state, {:has_input, {television, _states} = on, name}) do
    inputs = if holds?(state, on), do: state.heard[television].attributes["source_list"]
    is_list(inputs) and name in inputs
  end

  # A player can take other keys from one minute to the next.
  defp holds?(state, {:takes, {player, _states} = on, numbers}),
    do: holds?(state, on) and PlayKeys.takes?(state.heard[player].attributes, numbers)

  defp holds?(state, {entity, states}) do
    case Heard.now(state, entity) do
      %{state: does} -> does in states
      nil -> state.linked? and "unavailable" in states
    end
  end

  # What an entity said last, also when it is away now.
  defp said?(state, {entity, states}), do: state.heard[entity].state in states

  # The last word of a player still counts while it is away, whatever its remote says: Home Assistant reports the two one after
  # the other. That of a TV does not, because a TV that is away can be off.
  defp held?(state, plan, {entity, _states} = condition) do
    one = Enum.find(plan.things, &(&1.player == entity))
    not Appliance.is?(one, "tv") and said?(state, condition) and answers(state, entity) != :ok
  end

  defp answers(state, entity),
    do: if(Heard.now(state, entity), do: :ok, else: {:error, :no_answer})

  defp tile(state, plan, %{id: id} = tile) do
    asks? = tile_asks?(state, plan, id)
    shown = shown(state, plan, tile)
    answering? = answering?(state, plan, id)
    stay_off = if shown == :failed or not answering?, do: stay_off(state, plan, tile), else: []

    silent =
      if stay_off == [], do: Enum.flat_map(tile.parts, &silent(&1, state, plan, tile)), else: []

    goes_off = goes_off(state, plan, for_the_end(state, plan, tile))

    %Tile{
      id: id,
      name: tile.name,
      state: shown,
      answering?: answering?,
      silent: names(silent),
      cannot_turn_on: names(stay_off),
      turns_off?: tile.turns_off?,
      room_off?: id == plan.place.off,
      asks?: asks?,
      claude_asks?: asks? or tile.claude_asks?,
      goes_off: names(goes_off),
      hidden: for({name, false} <- silent ++ stay_off ++ goes_off, uniq: true, do: name),
      heats?: heats?(state, plan, id),
      beside_a_player: beside_a_player(plan, id)
    }
  end

  # The TV that brings this tile by itself, where its room has a player too.
  defp beside_a_player(%{place: %{activities: activities}}, id),
    do: Enum.find_value(activities, &(&1.id == id and &1.beside_a_player? and &1.remote))

  defp names(names), do: for({name, _show?} <- names, uniq: true, do: name)

  # The name of a room or of a thing, as `Orac.House.Plan.name_of/2` gives that of a device.
  defp name(%{name: name, show?: show?}), do: {name, show?}

  # Whether a push turns something on that gets hot. The end of what runs in a room can do that too.
  defp heats?(state, plan, tile_id) do
    case Plan.tile(plan, tile_id) do
      {:ok, tile} -> Enum.any?(for_the_end(state, plan, tile).parts, &part_heats?(&1, state))
      {:error, :unknown_tile} -> false
    end
  end

  # A TV, a player and a speaker do not get hot.
  defp part_heats?(:own, _state), do: false
  defp part_heats?({:room, room}, state), do: heats?(state, room, room.place.off)
  defp part_heats?({thing, key}, state), do: OnOff.heats?(thing, key, state)

  # Whether a push does something now, or finds that all of it is done.
  defp answering?(state, plan, tile_id),
    do: push_tile(state, plan, tile_id) != {:error, :no_answer}

  # What keeps an activity off, because Home Assistant cannot turn it on. When something else is away, or is not as the activity wants
  # it, that can be the reason too. Then this is empty.
  defp stay_off(state, plan, %{on: {:all, wanted}, steps: steps}) do
    off =
      for %{condition: {:can_turn_on, player}, action: action} <- steps,
          stays_off?(state, player),
          do: {player, Plan.name_of(plan, action)}

    others = Enum.reject(wanted, fn {entity, _states} -> List.keymember?(off, entity, 0) end)

    if Enum.all?(steps, &step_answers?(state, &1)) and Enum.all?(others, &holds?(state, &1)),
      do: for({_player, name} <- off, do: name),
      else: []
  end

  defp stay_off(_state, _plan, _of_a_hub), do: []

  # It says that it is off, and Home Assistant cannot turn it on.
  defp stays_off?(state, player),
    do: holds?(state, {player, ["off"]}) and not holds?(state, {:can_turn_on, player})

  # The names of what does not answer in a part, or did not do what a push asked of it. When nothing in the room of the tile
  # answers, that is the name of the room.
  defp silent(:own, state, plan, tile) do
    so_far = own_state(state, plan, tile)
    steps = Map.get(tile, :steps, [])
    away = Enum.reject(steps, &step_answers?(state, &1))

    cond do
      so_far == :on -> []
      not plan.house? and own_answers(state, plan, tile) != :ok -> [name(plan.place)]
      away != [] -> for %{action: action} <- away, do: Plan.name_of(plan, action)
      so_far != :failed and answering?(state, plan, tile.id) -> []
      plan.house? -> for %{action: action} <- steps, do: Plan.name_of(plan, action)
      true -> [name(plan.place)]
    end
  end

  defp silent(part, state, plan, tile),
    do:
      if(so_far(part, state, plan, tile) in [:no_answer, :failed],
        do: [part_name(part)],
        else: []
      )

  defp part_name({:room, room}), do: name(room.place)
  defp part_name({thing, _key}), do: name(thing)

  # One device can have two entities: one takes the keys, and the other one says what they did.
  defp step_answers?(state, %{condition: condition, action: %{entity: entity}}) do
    says =
      case condition do
        {:can_turn_on, player} -> player
        {_what, {player, _states}, _more} -> player
        {entity, _states} -> entity
      end

    Enum.all?([entity, says], &(answers(state, &1) == :ok))
  end

  # The names for a question before the push: each room that goes off, and each thing that asks before its Off. The tile's own
  # room is there only beside those, because the question of today already names it. The whole house has no such name.
  defp goes_off(state, plan, %{parts: parts} = tile) do
    rooms = for {:room, room} <- parts, do: name(room.place)

    things =
      for {thing, :power_off} <- parts, OnOff.asks?(thing, :power_off, state), do: name(thing)

    own =
      cond do
        :own not in parts or tile.runs? -> []
        plan.house? -> for %{action: action} <- tile.steps, do: Plan.name_of(plan, action)
        rooms ++ things == [] -> []
        true -> [name(plan.place)]
      end

    own ++ rooms ++ things
  end

  # How far a tile is, as a screen shows it.
  defp shown(state, plan, %{runs?: true} = tile) do
    case own_state(state, plan, tile) do
      on when on in [:on, :was_on] -> if fits_best?(state, plan, tile, on), do: :on, else: :off
      so_far -> so_far
    end
  end

  # The other parts of an Off are only in `stops`.
  defp shown(state, plan, %{parts: [:own]} = tile), do: own_state(state, plan, tile)

  defp shown(state, plan, %{parts: parts} = tile) do
    all = for part <- parts, so_far = so_far(part, state, plan, tile), uniq: true, do: so_far

    cond do
      all == [] -> nil
      :off in all -> :off
      :changing in all -> :changing
      all in [[:on], [:failed]] -> hd(all)
      true -> :off
    end
  end

  # How far one part of a push is. It is `:on` when all is as the push wants it, and `nil` when nobody knows.
  defp so_far(:own, state, plan, tile), do: own_state(state, plan, tile)

  # A TV that goes away with its Off is off, also when nothing else in its room answers.
  defp so_far({:room, room}, state, _plan, _tile) do
    {:ok, off} = Plan.tile(room, room.place.off)

    case own_state(state, %{room | answers: []}, off) do
      :on -> :on
      so_far -> if answering?(state, room, off.id), do: so_far, else: :no_answer
    end
  end

  defp so_far({thing, key}, state, _plan, _tile), do: OnOff.step(thing, key, state)

  # The activities of a plan stand in the order in which they fit. Two of them with nothing in common can both be on. One that
  # was on before its player went away comes after each one that is on, but not when a person started it last. It also comes before
  # one that needs only a part of the same, eg the TV alone.
  defp fits_best?(state, plan, %{id: id, on: on}, so_far) do
    others =
      for one <- plan.activities,
          {:ok, tile} = Plan.tile(plan, one.id),
          so_far == :was_on or alike?(tile.on, on),
          do: {own_state(state, plan, tile), tile}

    was_on = for {:was_on, tile} <- others, do: tile
    on_now = for {:on, tile} <- others, do: tile
    {parts, first} = Enum.split_with(on_now, &Enum.any?(was_on, fn one -> part?(&1, one) end))
    alike = for tile <- first ++ was_on ++ parts, do: tile.id

    case Enum.find(state.started, &(&1.id in alike)) do
      nil -> List.first(alike, id) == id
      started -> started.id == id
    end
  end

  defp alike?({:all, some}, {:all, others}),
    do: Enum.any?(some, fn {_entity, states} = one -> "on" in states and one in others end)

  defp alike?(on, another), do: on == another

  # Whether the first one needs nothing that the other one does not need too.
  defp part?(%{on: {:all, some}}, %{on: {:all, all}}), do: some -- all == []
  defp part?(_of_a_hub, _another), do: false

  # How far a tile is with what it does itself.
  defp own_state(state, plan, tile), do: own_state(state, plan, tile, newest(state, tile.entity))

  # What a person asked for last, as far as it is not done.
  defp newest(state, entity) do
    case {state.next[entity], state.asked[entity]} do
      {nil, {:before, tile}} -> {:tile, tile, :changing}
      {nil, {waits, off, _awake}} when waits in @after_a_wake -> {:tile, off, :changing}
      {nil, request} -> request
      {tile, _request} -> {:tile, tile, :changing}
    end
  end

  defp own_state(_state, _plan, %{id: id}, {:tile, %{id: id}, progress}), do: progress
  defp own_state(_state, _plan, %{on: nil}, _request), do: nil
  defp own_state(_state, _plan, _tile, {:tile, _other, :changing}), do: :off

  # A room that does not answer keeps what it said last. So does an activity whose player is away alone, and that is `:was_on`.
  defp own_state(state, plan, %{on: {:all, conditions}} = tile, _request) do
    all? = &Enum.all?(conditions, &1)

    cond do
      room_answers(state, plan) != :ok -> if all?.(&said?(state, &1)), do: :on, else: :off
      all?.(&holds?(state, &1)) -> :on
      tile.runs? and all?.(&(holds?(state, &1) or held?(state, plan, &1))) -> :was_on
      true -> :off
    end
  end

  defp own_state(state, _plan, tile, _request), do: reported(tile.on, state.heard[tile.entity])

  # With a late last word, the activity counts as started. The hub names it as the one that runs from the first word on.
  defp reported(on, %{last_word: :late} = hub), do: reported(on, end_start(hub))
  defp reported({:activity, name}, %{attributes: %{"activity_starting" => name}}), do: :changing

  defp reported({:activity, _name}, %{attributes: %{"activity_starting" => other}})
       when is_binary(other),
       do: :off

  defp reported({:activity, name}, %{attributes: %{"current_activity" => name}}), do: :on
  defp reported(_on, _report), do: :off

  # The remote of the activity that starts or runs, and what reports the level of its sound.
  defp remote(state, plan) do
    case activity(state, plan) do
      {:ok, controls, progress} ->
        keys = working(state, plan, controls)
        {remote(state, plan, controls, progress, keys), controls.level}

      {:error, :nothing_runs} ->
        {nil, plan.level}
    end
  end

  defp remote(state, plan, controls, progress, keys) do
    %Remote{
      id: controls.id,
      name: controls.name,
      state: progress,
      has: controls.has,
      keys: keys,
      asks: asks(state, plan, controls),
      off_keys: controls.off_keys,
      starts: starts(state, controls, keys),
      text: text(state, controls),
      panel: controls.panel,
      words: controls.words
    }
  end

  defp text(state, controls) do
    with {:ok, keyboard} <- keyboard(controls),
         {:ok, field} <- field(state, keyboard) do
      %{device: keyboard.device, field: field}
    else
      {:error, :no_such_key} -> nil
    end
  end

  defp keyboard(%{keyboard: nil}), do: {:error, :no_such_key}
  defp keyboard(%{keyboard: keyboard}), do: {:ok, keyboard}

  # Whether an app has a text field open. An Apple TV whose sensor nobody has heard of takes no text. One whose sensor
  # is away has no field open.
  defp field(_state, %{sensor: nil}), do: {:ok, :unknown}

  defp field(state, %{sensor: sensor, takes_text: takes_text}) do
    cond do
      not is_map_key(state.heard, sensor) -> {:error, :no_such_key}
      holds?(state, takes_text) -> {:ok, :open}
      true -> {:ok, :closed}
    end
  end

  defp takes_text(_state, _keyboard, :closed), do: {:error, :closed}

  defp takes_text(state, %{takes_text: takes_text}, _open_or_unknown),
    do: if(holds?(state, takes_text), do: :ok, else: {:error, :no_answer})

  defp device(state, _plan, %OnOff{} = thing), do: OnOff.device(thing, state)
  defp device(state, _plan, %Camera{} = camera), do: Camera.device(camera, state)

  defp device(state, plan, controls) do
    keys = working(state, plan, controls)
    off? = controls.asleep != [] and Enum.all?(controls.asleep, &holds?(state, &1))

    %Device{
      id: controls.id,
      name: controls.name,
      is: controls.is,
      state: device_state(state, plan, controls, keys),
      has: controls.has,
      keys: keys,
      asks: asks(state, plan, controls),
      off_keys: controls.off_keys,
      starts: starts(state, controls, keys),
      off?: off?,
      cannot_turn_on?: cannot_turn_on?(state, plan, controls),
      turns: if(off?, do: :on),
      volume: volume(state, plan, controls.level),
      plays: plays(state, controls.player, keys),
      playing: playing(state, controls.player),
      panel: controls.panel,
      words: controls.words
    }
  end

  # What starts in the room can still turn it on, eg its player over HDMI.
  defp cannot_turn_on?(state, plan, %{uses: %{power_on: {:if, {:can_turn_on, player}, _action}}}),
    do: stays_off?(state, player) and :power_on not in on_their_way(state, plan, player)

  defp cannot_turn_on?(_state, _plan, _it_goes_on_in_another_way), do: false

  # What is on already does not come on. When nobody knows whether it is, each key that can wake it counts, but not the ones that
  # pause what plays. A Play starts something on what is on too, as long as nobody knows that something plays there. `keys` are those
  # that work now.
  defp starts(state, %{wake_keys: wake_keys, on: on, player: player}, keys) do
    plays? = plays(state, player, keys) == :playing

    wakes =
      cond do
        on == nil and plays? -> wake_keys -- @pauses
        on != nil and Enum.all?(on, &holds?(state, &1)) -> []
        true -> wake_keys
      end

    begins = if plays?, do: [], else: @begins
    Enum.filter(keys, &(&1 in wakes or &1 in begins))
  end

  # A player or a speaker is away when nothing of its own answers, also while its room does. A TV that is away can be off. A
  # stick that has its power from its TV is away too then, but its On works.
  defp device_state(state, plan, %{is: is} = controls, keys) do
    cond do
      thing_answers(state, plan, controls) != :ok -> :no_answer
      "tv" in is or here_answers(state, controls) == :ok -> nil
      keys -- Key.sound() != [] -> nil
      true -> :no_answer
    end
  end

  # What a person can pause here, or go on with. `keys` are those that work now.
  defp plays(state, player, keys) do
    says = if answers(state, player) == :ok, do: state.heard[player].state
    one_of? = &Enum.any?(&1, fn key -> key in keys end)

    cond do
      says in ["playing", "buffering"] and one_of?.(@pauses) -> :playing
      says == "paused" and one_of?.([:play, :play_pause]) -> :paused
      true -> nil
    end
  end

  # A player that is away keeps its last report, and that can be hours old.
  defp playing(state, player),
    do: if(answers(state, player) == :ok, do: Playing.read(state.heard[player]))

  # A key is on the screen when a press of it would do something now, and only then.
  @spec working(t(), Plan.t(), Controls.t()) :: [Key.t() | String.t()]
  defp working(state, plan, %{has: has, uses: uses} = controls) do
    if thing_answers(state, plan, controls) == :ok,
      do: Enum.filter(has, &match?({:ok, _, _}, use_key(uses[&1], &1, state, plan, controls))),
      else: []
  end

  # The activity that starts or runs. Two with nothing in common can be on, eg one with steps beside the one of a hub. Then
  # the one that starts counts, and after that the one that a person started last.
  defp activity(state, plan) do
    running =
      for %{id: id} = controls <- plan.activities,
          {:ok, tile} = Plan.tile(plan, id),
          shown = shown(state, plan, tile),
          shown in [:changing, :on],
          do: {controls, shown}

    newest =
      Enum.find_value(state.started, fn %{id: id} ->
        Enum.find(running, fn {controls, _shown} -> controls.id == id end)
      end)

    case List.keyfind(running, :changing, 1, newest || List.first(running)) do
      nil -> {:error, :nothing_runs}
      {controls, shown} -> {:ok, controls, shown}
    end
  end

  # What this entity reports of its sound. A speaker keeps the old level while it starts to play its television. A
  # television has no such start. A mute of Orac itself is nothing that a person has to know of.
  defp volume(state, plan, entity) do
    heard = Silence.without(state.silence, entity, state.heard[entity])

    with %{} = volume <- reported_volume(heard) do
      before = if entity in plan.speakers, do: heard.back_to
      %{volume | level: before || volume.level}
    end
  end

  defp reported_volume(%{away?: true}), do: nil

  defp reported_volume(%{attributes: %{"volume_level" => level} = attributes})
       when is_number(level),
       do: %{level: round(level * 100), muted?: attributes["is_volume_muted"] == true}

  defp reported_volume(_report), do: nil
end
