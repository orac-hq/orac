defmodule Orac.House.Device do
  @moduledoc """
  One device of a room, for a person who wants to control it directly.

  - `id`: the handle for the calls in `Orac.House`, with the id of its room, eg `"samsung_tv"`.
    It is unique in its room. The speaker of a room always has the id `"speaker"`.
  - `name`: a plain name, without the room, eg `"Samsung TV"`.
  - `has`: every key of this device, as `Orac.House.Key` names them. It stays the same, so a screen
    knows which keys to draw. Every device of a room has the volume and the mute of that room, as
    `Orac.House` says.
  - `keys`: the ones of them that work now. While the hub starts an activity or turns the room off,
    only the volume and the mute work. In a room with no hub, the keys of a television work while it
    is on, and its key for on works only if Home Assistant can turn it on.
  - `off?`: whether the app knows that it is off. It never knows that of a device in a room with a hub,
    so there this is always `false`.
  - `volume`: the level that its volume keys change. It is the one of the room, as in
    `Orac.House.Room`.
  - `panel`: what a screen draws for it, as `Orac.House.Panel` says.
  - `words`: the keys that have another word here than in `Orac.House.Key`, eg `%{input_hdmi_1: "TV Box"}`.
  """

  alias Orac.House.{Key, Panel, Room}

  @enforce_keys [:id, :name, :has, :keys, :off?, :volume]
  defstruct [:id, :name, :has, :keys, :off?, :volume, panel: %Panel{rows: []}, words: %{}]

  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          has: [Key.t()],
          keys: [Key.t()],
          off?: boolean(),
          volume: Room.volume() | nil,
          panel: Panel.t(),
          words: %{optional(Key.t()) => String.t()}
        }
end
