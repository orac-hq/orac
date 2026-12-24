defmodule Orac.House.Device do
  @moduledoc """
  One device of a room, for a person who wants to control it directly.

  - `id`: the handle for the calls in `Orac.House`, with the id of its room, eg `"home/kitchen/samsung-tv"`.
    It is unique in the house.
  - `name`: a plain name, without the room, eg `"Samsung TV"`.
  - `state`: what the tile of the device shows, as in `Orac.House.Tile`. It is `nil` for a TV, a player and a speaker.
  - `has`: every key of this device, as `Orac.House.Key` names them, and then the ones that only its own files have, by
    their words. It stays the same, so a screen knows which keys to draw. The keys for the sound are those of what plays
    it, as `Orac.House` says.
  - `keys`: the ones of them that work now. While the hub starts an activity or turns the room off,
    only the volume and the mute work. In a room with no hub, the keys of a television work while it
    is on, and its key for on works only if Home Assistant can turn it on.
  - `asks`: the ones of `has` that Claude presses only after a person said yes. They can turn the device off, or a file
    of the house says so.
  - `off?`: whether the app knows that it is off. It never knows that of a device that only a hub reaches,
    so there this is always `false`.
  - `volume`: the level that its volume keys change, as in `Orac.House.Room`.
  - `panel`: what a screen draws for it, as `Orac.House.Panel` says.
  - `words`: the keys that have another word here than in `Orac.House.Key`, eg `%{input_hdmi_1: "TV Box"}`. Each key that
    only its own files have is here too.
  """

  alias Orac.House.{Key, Panel, Room, Tile}

  @enforce_keys [:id, :name, :has, :keys, :off?, :volume]
  defstruct [
    :id,
    :name,
    :state,
    :has,
    :keys,
    :off?,
    :volume,
    asks: [],
    panel: %Panel{rows: []},
    words: %{}
  ]

  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          state: Tile.state(),
          has: [Key.t() | String.t()],
          keys: [Key.t() | String.t()],
          asks: [Key.t() | String.t()],
          off?: boolean(),
          volume: Room.volume() | nil,
          panel: Panel.t(),
          words: %{optional(Key.t() | String.t()) => String.t()}
        }
end
