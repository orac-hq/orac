defmodule Orac.House.PlayKeys do
  @moduledoc """
  Play, Pause, Stop and Skip for a player that has no `remote` in Home Assistant, eg a Chromecast or a Sonos.

  Each of these keys is an action of its `media_player`. The number `supported_features` in the report of the player says
  which ones it takes, and that can change from one minute to the next:

  - Google Cast takes Play, Pause and Stop only while something plays, and Skip only in a list.
  - DLNA takes only the one of Play and Pause that fits the moment.
  - Sonos says at any time that it takes all of them. But nobody can pause the sound of a TV there, and Home Assistant says
    no word about that.

  So Orac looks at the report just before it sends one.

  The numbers are those of `components/media_player/const.py` in Home Assistant 2026.12.3.
  """

  import Bitwise

  alias Orac.House.{Appliance, Key}

  # Each key with its number and its action.
  @keys [
    play: {16_384, "media_player.media_play"},
    pause: {1, "media_player.media_pause"},
    play_pause: {16_385, "media_player.media_play_pause"},
    stop: {4_096, "media_player.media_stop"},
    skip_back: {16, "media_player.media_previous_track"},
    skip_forward: {32, "media_player.media_next_track"}
  ]

  @each_number Enum.reduce(@keys, 0, fn {_key, {number, _service}}, sum -> number ||| sum end)

  # With the first of these, a player can begin to play something that somebody sends to it. With the other one, it has
  # sources, eg the sockets of a receiver.
  @play_media 512
  @select_source 2_048

  @typedoc "The numbers of some of these keys, in one."
  @type numbers :: non_neg_integer()

  @doc "Each of these keys."
  @spec all() :: [Key.t()]
  def all, do: Keyword.keys(@keys)

  @doc """
  What this key does on a player. `on` has the states in which the player is on.

  Only a Play can also go to a player that is off, if the player says that it takes one then. `off` has the states for that.
  """
  @spec use_for(Key.t(), player :: String.t(), on :: [String.t()], off :: [String.t()]) ::
          Appliance.use()
  def use_for(:play, player, on, off), do: take(player, on ++ off, :play)

  # Home Assistant has one action for both, for a player that takes both. Any other one gets the one that fits.
  def use_for(:play_pause, player, on, off) do
    pause = take(player, on -- ["idle", "paused"], :pause)
    play = take(player, (on -- ["playing", "buffering"]) ++ off, :play)
    {:direct, take(player, on, :play_pause), {:direct, pause, play}}
  end

  def use_for(key, player, on, _off), do: take(player, on, key)

  defp take(player, states, key) do
    {number, service} = Keyword.fetch!(@keys, key)
    {:if, {:takes, {player, states}, number}, %{service: service, entity: player, data: %{}}}
  end

  @doc "Whether the player takes the keys with these numbers now, by the attributes of its report."
  @spec takes?(attributes :: map(), numbers()) :: boolean()
  def takes?(%{"device_class" => "speaker", "source" => "TV"}, _numbers), do: false

  def takes?(%{"supported_features" => features}, numbers) when is_integer(features),
    do: (features &&& numbers) == numbers

  def takes?(_says_nothing, _numbers), do: false

  @doc """
  The keys that the player can take, as far as this report says so.

  With nothing to play, a Chromecast says that it takes none of them. Each of them can come there, because somebody can send it
  something to play. A player with sources can say the same, and some of those never take one, eg a receiver of Onkyo. So
  their keys come when the player says so for the first time.
  """
  @spec can(attributes :: map()) :: numbers()
  def can(%{"supported_features" => features}) when is_integer(features) do
    case features &&& @each_number do
      0 when (features &&& (@play_media ||| @select_source)) == @play_media -> @each_number
      numbers -> numbers
    end
  end

  def can(_says_nothing), do: 0

  @doc "Whether this key is one of those that `can/1` gave. The one key for both needs only one of the two."
  @spec one_of?(Key.t(), numbers()) :: boolean()
  def one_of?(key, numbers) do
    {number, _service} = Keyword.fetch!(@keys, key)
    (number &&& numbers) != 0
  end
end
