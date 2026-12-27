defmodule Orac.House.Silence do
  @moduledoc """
  Mutes a room while its voice device listens, and gives the sound back after the answer. Otherwise the words of a film get into
  what a person says.

  - The silence begins when the device begins to listen, and it ends a moment after the answer. That moment is for a question of Orac.
    Between the question and the answer of the person, the device says for an instant that it does nothing.
  - A device can also hang. So the silence ends in any case when the device has done the same thing for too long.
  - Orac mutes only what gives a sound now, and what says of itself that it is not muted. So a speaker that a person has muted stays
    as it is. So does a television that cannot say it, because one lost key would leave that one with no sound.
  - It never mutes the player of a voice device, because nobody would hear the answer. Music Assistant can have that player a second
    time, so Orac mutes nothing that comes from there.
  - Orac gives back only what it has muted itself, also after a new start. When a person turns the sound on meanwhile, it is on. When
    a person mutes it, it stays muted.
  - Some players have one key for both, and a second one would mute them again. So one action brings the sound back. The next one goes
    out only when the player still says much later that it is muted.

  Nobody sees this mute: on the pages, for Claude, for Siri and for `/mcp`, the sound is as it was before.
  """

  import Bitwise

  alias Orac.HomeAssistant
  alias Orac.House.{Heard, Plan}

  defstruct rooms: %{}, talks: %{}, muted: %{}

  @typedoc """
  - `rooms`: the players that Orac mutes while this device listens.
  - `talks`: each device that somebody speaks to, with the players that are silent for it. `times` goes up by one each time that it does
    something else, and `answered?` says whether it has given its answer.
  - `muted`: each player that Orac has muted, with the level that it had before then. After a new start, nobody knows that one. `left`
    is how many actions can still go out for its sound.
  """
  @type t :: %__MODULE__{
          rooms: %{(device :: String.t()) => [player :: String.t()]},
          talks: %{
            (device :: String.t()) => %{
              silent: [player :: String.t()],
              times: pos_integer(),
              answered?: boolean()
            }
          },
          muted: %{
            (player :: String.t()) => %{
              since: DateTime.t(),
              level: number() | nil,
              step: step(),
              left: non_neg_integer()
            }
          }
        }

  @typedoc """
  How far a mute of Orac is.

  - `:sent`: it has gone out.
  - `:done`: Home Assistant is done with it, and the player has not said yet that it is muted.
  - `:said`: the player says that it is muted.
  - `:back`: the sound is on its way back. It is this too when nobody knows what became of the mute, eg after a new start, or while the
    player is off.
  """
  @type step :: :sent | :done | :said | :back

  @typedoc "What this needs of `Orac.House.State`."
  @type house :: %{
          :linked? => boolean(),
          :heard => %{String.t() => map()},
          :silence => t(),
          optional(atom()) => term()
        }

  @typedoc "What ends the silence, and what looks again whether the sound is back. Each value is a wait of its own."
  @type about :: {:talk, device :: String.t()} | {:sound, player :: String.t()}
  @type wait :: {:talk | :answered, times :: pos_integer()} | {:sound, left :: non_neg_integer()}

  # How many actions can go out for a sound that does not come back. It is an odd number. So a television with one key for both has its
  # sound at the end, also when it never says what it did.
  @at_most 3

  # The bit of `supported_features` that says that Home Assistant can mute a player.
  @can_mute 8

  @doc "After a new start, with what `since/1` gave before it. The next words of each player say whether it is still muted."
  @spec new(%{(player :: String.t()) => DateTime.t()}) :: t()
  def new(since),
    do: %__MODULE__{
      muted: Map.new(since, fn {player, one} -> {player, mute(one, :back)} end)
    }

  defp mute(since, step, level \\ nil),
    do: %{since: since, level: level, step: step, left: @at_most}

  @doc "Since when Orac has muted each player. One stays here until its sound is back."
  @spec since(t()) :: %{(player :: String.t()) => DateTime.t()}
  def since(%{muted: muted}), do: Map.new(muted, fn {player, one} -> {player, one.since} end)

  @doc """
  What a player says, without the mute of Orac itself. A speaker with no mute of its own is at 0 then, because Home Assistant turns it
  down for that. When a person sets another level in the silence, that one counts.
  """
  @spec without(t(), player :: String.t() | nil, heard) :: heard when heard: map() | nil
  def without(%{muted: muted}, player, %{attributes: %{"volume_level" => level} = says} = heard)
      when is_map_key(muted, player) do
    level = if level == 0, do: muted[player].level || level, else: level
    sound = %{"is_volume_muted" => false, "volume_level" => level}
    %{heard | attributes: Map.merge(says, sound)}
  end

  def without(_silence, _player, heard), do: heard

  @doc "Takes in the rooms that there are now, with their voice devices."
  @spec keep(t(), [Plan.t()]) :: t()
  def keep(silence, plans) do
    rooms =
      for %{voice: devices, silent: players} <- plans,
          device <- devices,
          into: %{},
          do: {device, players}

    %{silence | rooms: rooms}
  end

  @doc "Takes in what a voice device or a player says. `last` is what the house knew of it before."
  @spec hear(house(), entity :: String.t(), last :: map() | nil) :: t()
  def hear(%{silence: silence, heard: heard} = house, entity, last) do
    case silence do
      %{rooms: %{^entity => players}} ->
        hear_device(house, entity, players, {does(last), does(heard[entity])})

      %{muted: %{^entity => one}} ->
        hear_player(silence, entity, one, muted?(house, entity))

      _another_entity ->
        silence
    end
  end

  defp does(%{away?: false, state: state}), do: state
  defp does(_away_or_never_heard), do: nil

  defp hear_device(%{silence: silence}, _device, _players, {same, same}), do: silence

  defp hear_device(%{silence: silence} = house, device, players, {_before, "listening"}) do
    case Enum.filter(players, &(is_map_key(silence.muted, &1) or sounds?(house, &1))) do
      [] ->
        %{silence | talks: Map.delete(silence.talks, device)}

      players ->
        times = if talk = silence.talks[device], do: talk.times + 1, else: 1
        put_in(silence.talks[device], %{silent: players, times: times, answered?: false})
    end
  end

  defp hear_device(%{silence: silence}, device, _players, {_before, busy})
       when is_map_key(silence.talks, device) and busy in ["processing", "responding"],
       do: update_in(silence.talks[device], &%{&1 | times: &1.times + 1, answered?: false})

  defp hear_device(%{silence: silence}, device, _players, _idle_or_away)
       when is_map_key(silence.talks, device),
       do: put_in(silence.talks[device].answered?, true)

  defp hear_device(%{silence: silence}, _device, _players, _nobody_speaks), do: silence

  # A player that is off or away can come back with its sound or without it. After a break in the link, each one says something before the
  # link is there again.
  defp hear_player(silence, player, _one, nil), do: put_in(silence.muted[player].step, :back)
  defp hear_player(silence, _player, %{step: :back}, true), do: silence
  defp hear_player(silence, player, %{step: :back}, false), do: sound_is_back(silence, player)
  defp hear_player(silence, player, _one, true), do: put_in(silence.muted[player].step, :said)
  # A person has turned the sound on.
  defp hear_player(silence, player, %{step: :said}, false), do: leave(silence, player)
  # The mute is still on its way.
  defp hear_player(silence, _player, _one, false), do: silence

  defp sound_is_back(silence, player), do: %{silence | muted: Map.delete(silence.muted, player)}

  @doc "Takes in that Home Assistant is done with an action."
  @spec done(t(), HomeAssistant.action()) :: t()
  def done(silence, action) do
    case sent(silence, action) do
      nil -> silence
      player -> put_in(silence.muted[player].step, :done)
    end
  end

  @doc "Takes in that Home Assistant refused an action. A player that takes no mute gets no second one while the device listens."
  @spec refuse(t(), HomeAssistant.action()) :: t()
  def refuse(silence, action) do
    case sent(silence, action) do
      nil -> silence
      player -> give_back(put_in(silence.muted[player].step, :back), [player])
    end
  end

  # The player of a mute that is on its way.
  defp sent(%{muted: muted}, %{entity: player, data: %{is_volume_muted: true}}),
    do: if(match?(%{^player => %{step: :sent}}, muted), do: player)

  defp sent(_silence, _another_action), do: nil

  @doc "Ends the silence of these players, because a person wants to hear them, or turns something off. `next/2` then brings the sound."
  @spec give_back(t(), players :: [String.t()]) :: t()
  def give_back(silence, players) do
    talks =
      Map.new(silence.talks, fn {device, one} ->
        {device, %{one | silent: one.silent -- players}}
      end)

    %{silence | talks: talks}
  end

  @doc """
  A person mutes this player. From now on it is their own mute, so the player stays muted. `:already` says that Orac has muted it, so
  nothing has to go out.
  """
  @spec by_a_person(t(), player :: String.t()) :: {:already | :not_yet, t()}
  def by_a_person(silence, player) do
    how =
      if match?(%{^player => %{step: step}} when step != :back, silence.muted),
        do: :already,
        else: :not_yet

    {how, leave(silence, player)}
  end

  defp leave(silence, player), do: silence |> give_back([player]) |> sound_is_back(player)

  @doc "What goes out now, to mute a player or to give its sound back."
  @spec next(house(), now :: DateTime.t()) :: {[HomeAssistant.action()], t()}
  def next(%{silence: %{talks: talks, muted: muted}} = house, _now)
      when talks == %{} and muted == %{},
      do: {[], house.silence}

  def next(%{silence: %{talks: talks, muted: muted} = silence} = house, now) do
    silent = for {_device, talk} <- talks, player <- talk.silent, uniq: true, do: player
    off = Enum.filter(silent, &(not is_map_key(muted, &1) and sounds?(house, &1)))

    on =
      for {player, %{step: step} = one} <- muted,
          step in [:done, :said] and player not in silent and muted?(house, player) != nil,
          into: %{},
          do: {player, %{one | step: :back, left: one.left - 1}}

    off = for player <- off, into: %{}, do: {player, mute(now, :sent, level(house, player))}

    actions =
      for {players, muted?} <- [{off, true}, {on, false}],
          {player, _one} <- players,
          do: action(player, muted?)

    {actions, %{silence | muted: muted |> Map.merge(off) |> Map.merge(on)}}
  end

  defp level(%{heard: heard}, player), do: heard[player].attributes["volume_level"]

  defp action(player, muted?),
    do: %{service: "media_player.volume_mute", entity: player, data: %{is_volume_muted: muted?}}

  @doc "What this waits for."
  @spec waits(house()) :: [{about(), wait()}]
  def waits(%{silence: silence} = house) do
    talks =
      for {device, %{times: times, answered?: answered?}} <- silence.talks,
          do: {{:talk, device}, {if(answered?, do: :answered, else: :talk), times}}

    sounds =
      for {player, %{step: :back, left: left}} <- silence.muted,
          muted?(house, player) != nil,
          do: {{:sound, player}, {:sound, left}}

    talks ++ sounds
  end

  @doc "How long such a wait may take, by the name of that time in `Orac.House.Server`."
  @spec time(wait()) :: atom()
  def time({:talk, _times}), do: :longest_talk
  def time({:answered, _times}), do: :after_answer
  def time({:sound, _left}), do: :sound_again

  @doc "Ends one of these waits."
  @spec give_up(house(), about()) :: t()
  def give_up(%{silence: silence}, {:talk, device}),
    do: %{silence | talks: Map.delete(silence.talks, device)}

  # When the person speaks again soon after an answer, the player is silent for the next talk, and this wait is an older one.
  def give_up(%{silence: silence} = house, {:sound, player}) do
    case {silence.muted[player], muted?(house, player)} do
      {%{step: :back, left: left}, true} when left > 0 ->
        put_in(silence.muted[player].step, :said)

      {%{step: :back}, _the_sound_is_back_or_does_not_come} ->
        sound_is_back(silence, player)

      _a_later_mute ->
        silence
    end
  end

  # Whether a person can hear this player now, and Orac can mute it for a moment. A television can say `idle` while it shows what
  # comes in over HDMI.
  defp sounds?(house, player) do
    with false <- muted?(house, player),
         %{state: state, attributes: %{"volume_level" => level} = says} when is_number(level) <-
           house.heard[player] do
      (state in ["on", "playing", "buffering"] or
         (state == "idle" and says["device_class"] == "tv")) and
        can_mute?(says["supported_features"]) and not is_map_key(says, "mass_player_type")
    else
      _muted_or_nobody_knows -> false
    end
  end

  defp can_mute?(features), do: is_integer(features) and (features &&& @can_mute) != 0

  # Whether a player says that it is muted. It is `nil` while nobody knows, eg because the player is off.
  defp muted?(house, player) do
    case Heard.now(house, player) do
      %{attributes: %{"is_volume_muted" => muted?}} when is_boolean(muted?) -> muted?
      _off_or_no_answer -> nil
    end
  end
end
