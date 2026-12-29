defmodule Orac.House.Device do
  @moduledoc """
  One device of a room, for a person who wants to control it directly.

  - `id`: the handle for the calls in `Orac.House`, with the id of its room, eg `"home/kitchen/samsung-tv"`.
    It is unique in the house.
  - `name`: a plain name, without the room, eg `"Samsung TV"`.
  - `is`: what it is: its type, and then the types that this one builds on, eg `["blanket", "heater", "switch"]`. A person
    can have types of their own, so a screen takes the first one that it knows. A group is a `"group"` first, and then what
    all its things are, eg `["group", "light"]`.
  - `state`: what the tile of the device shows, as in `Orac.House.Tile`, or `:no_answer` while the device does not answer.
    A TV, a player and a speaker do not answer while their room does not. A player and a speaker also do not answer while
    nothing of their own does, and no key works but those for the sound. A TV that is away can be off. A group is `:on`
    while anything in it is on. It is `nil` when the device answers and nobody knows whether it is on: so for a TV, a player
    and a speaker, and for a thing that cannot say so.
  - `members`: the ids of what is in a group, in its order, without what nobody sees. Each of them is a device of its own,
    and it can be in another room. For anything else, this is empty.
  - `has`: every key of this device, as `Orac.House.Key` names them, and then the ones that only its own files have, by
    their words. It stays the same, so a screen knows which keys to draw. Only a player with no remote can get more of
    them, when it says for the first time that it takes them. The keys for the sound are those of what plays it, as
    `Orac.House` says.
  - `keys`: the ones of them that work now. While the hub starts an activity or turns the room off,
    only the volume and the mute work. In a room with no hub, the keys of a television work while it
    is on, and its key for on works only if Home Assistant can turn it on.
  - `asks`: the ones of `has` that need the yes of a person first now, because a file of the house says so. A press gives
    `{:error, :asks}` there, as `Orac.House` says.
  - `off_keys`: the ones of `has` that can turn a TV, a player or a speaker off. At a page, Claude asks a person before each
    of these too. By voice, such a key goes out at once.
  - `voice_asks`: the ones of `has` that also need a yes when a person speaks and has not named the thing: those that turn off a
    plug of which its file says only that it is a `switch`. Only `Orac.Chat.Call` asks for that yes, and no page needs it.
  - `heats`: the ones of `has` that turn something on now that gets hot. In a group, one such thing is enough. Only `Orac.Chat.Call` asks
    for a yes there, and only through Siri.
  - `starts`: the ones of `keys` that can turn a TV, a player or a speaker on, or make it play. A player hears each key in its
    sleep, and its TV comes on with it. While nobody knows whether that TV is on, they are here too, but not the ones that pause what
    plays. A Play and a Skip are here as long as nobody knows that something plays. For a light, or a group with some, they are the keys
    for its level and its colour that turn a light on, also one of which nobody knows whether it is on. For each other key,
    `Orac.House.Key.starts?/2` says it.
  - `by_itself?`: whether it is a light, a plug, a group or another thing of `Orac.House.OnOff`. Such a thing goes on and off with
    no look at the others in its room.
  - `off?`: whether the app knows that it is off. It never knows that of a device that only a hub reaches,
    so there this is always `false`.
  - `cannot_turn_on?`: whether it is a TV, a player or a speaker that says that it is off, while Home Assistant cannot turn it on.
    Its key for on does nothing then. It is `false` while something that starts in its room can still turn it on.
  - `turns`: what the one key for on and off does to it now, `:on` or `:off`. It is `nil` when nobody knows, eg for a TV that does
    not say that it is off. `Orac.House.Key.way/2` says it for each key.
  - `volume`: the level that its volume keys change, as in `Orac.House.Room`.
  - `plays`: `:playing` while it plays something that a key here can pause or stop, `:paused` while a key can go on with it,
    or `nil`.
  - `playing`: what it plays, as far as it says so, or `nil`. A device that only a hub reaches never does.
  - `panel`: what a screen draws for it, as `Orac.House.Panel` says.
  - `words`: the keys that have another word here than in `Orac.House.Key`, eg `%{input_hdmi_1: "TV Box"}`. Each key that
    only its own files have is here too.
  - `push`: what a push on its tile does. `:acts` turns it on or off at once, `:asks` does so after a person said yes, and
    `:opens` only opens its panel. With `:names`, it is a switch, and nobody has said yet what it switches. It has no key
    then, and its `state` is `nil`. `Orac.SetUp` takes the answer of a person. With `:looks`, it is a camera, and a push shows
    its picture. Only Orac's app can do that, on a phone that the house trusts. It has no key and no panel.
  - `levels`: what each of its levels is at, from 0 to 100, eg `%{brightness: 60}`. A thing that is off has none.
  - `chosen`: the keys that are on now, eg `[:colour_warm]`.
  - `off_at`: when it goes off by itself, by the clock of the house, or `nil`. Its file, its type or a group with it has
    `off after` then.
  """

  alias Orac.House.{Key, Panel, Playing, Room, Tile}

  @enforce_keys [:id, :name, :has, :keys, :off?, :volume]
  defstruct [
    :id,
    :name,
    :state,
    :has,
    :keys,
    :off?,
    :turns,
    :volume,
    :plays,
    :playing,
    :off_at,
    by_itself?: false,
    cannot_turn_on?: false,
    is: [],
    push: :opens,
    members: [],
    levels: %{},
    chosen: [],
    asks: [],
    off_keys: [],
    voice_asks: [],
    heats: [],
    starts: [],
    panel: %Panel{rows: []},
    words: %{}
  ]

  @type state :: Tile.state() | :no_answer

  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          is: [String.t()],
          state: state(),
          members: [String.t()],
          has: [Key.t() | String.t()],
          keys: [Key.t() | String.t()],
          asks: [Key.t() | String.t()],
          off_keys: [Key.t() | String.t()],
          voice_asks: [Key.t() | String.t()],
          heats: [Key.t() | String.t()],
          starts: [Key.t() | String.t()],
          by_itself?: boolean(),
          off?: boolean(),
          cannot_turn_on?: boolean(),
          turns: :on | :off | nil,
          volume: Room.volume() | nil,
          plays: :playing | :paused | nil,
          playing: Playing.t() | nil,
          panel: Panel.t(),
          words: %{optional(Key.t() | String.t()) => String.t()},
          push: :acts | :asks | :opens | :names | :looks,
          levels: %{optional(Panel.block()) => 0..100},
          chosen: [Key.t()],
          off_at: NaiveDateTime.t() | nil
        }

  @doc "Whether a push on its tile turns it on and off, also when that asks a person first."
  @spec switch?(t()) :: boolean()
  def switch?(%__MODULE__{push: push}), do: push in [:acts, :asks]
end
