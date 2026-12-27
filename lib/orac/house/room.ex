defmodule Orac.House.Room do
  @moduledoc """
  One room, as a screen shows it.

  - `id`: the handle for the calls in `Orac.House`, eg `"home/living-room"`. It is the path of its folder.
  - `name`: the name on the screen, eg `"Living Room"`.
  - `answering?`: whether the app can reach what plays in the room, eg its hub or its television. While it is `false`,
    the app refuses each key of a TV, a player or a speaker, and the other fields hold what it last knew. A light, a plug
    and a group say for themselves whether they answer, and so does a tile of `tiles`. In a room with nothing else, in one
    that is not set up yet, and for the whole house, it says whether Home Assistant answers.
  - `linked?`: whether Home Assistant answers. It is the same in every room. While it is `true` and the room does not answer,
    only the kit of that room is away, eg its hub.
  - `language`: the language of the names, as Home Assistant has it for the whole house, eg `"de"`. It is the same in every
    room, and `nil` until Home Assistant has said it.
  - `tiles`: what a person can do here, in order: the activities, and then the tile that turns the room off. It is empty in
    a room that is not set up yet, and so is `devices`.
  - `remote`: the keys of the activity that starts or runs, or `nil` when none does.
  - `volume`: what plays the sound of the room says this, eg `%{level: 35, muted?: false}`, with a level from 0 to
    100. That is a speaker or a television. While a speaker starts to play its television, it keeps the old level, as
    `Orac.House` says. It is `nil` while the speaker does not answer. It is `nil` too if nobody reports the level, and the
    volume keys still work then.
  - `devices`: the devices of the room, in order: the groups, the lights and the plugs, then what shows the picture, what
    plays, and the speaker. A person can control each of them, also while nothing runs.
  - `panel`: the tiles and the devices of the room, in the order for a screen, as `Orac.House.Panel` says. Its first row
    is the row of the room among all rooms. It can be empty, eg in a room with no activity. The other rows are the page of
    the room. A room with nothing to show has no rows.
  - `lights`: the id of the device that is all lights of the room together, or `nil` in a room with no light.
  - `house?`: whether this is the whole house, with what belongs to no one room. It comes before all rooms.
  """

  alias Orac.House.{Device, Panel, Remote, Tile}

  @enforce_keys [:id, :name, :answering?, :tiles, :remote, :volume]
  defstruct [
    :id,
    :name,
    :answering?,
    :tiles,
    :remote,
    :volume,
    :lights,
    :language,
    linked?: true,
    house?: false,
    devices: [],
    panel: %Panel{rows: []}
  ]

  @type volume :: %{level: 0..100, muted?: boolean()}

  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          answering?: boolean(),
          linked?: boolean(),
          language: String.t() | nil,
          tiles: [Tile.t()],
          remote: Remote.t() | nil,
          volume: volume() | nil,
          devices: [Device.t()],
          panel: Panel.t(),
          lights: String.t() | nil,
          house?: boolean()
        }

  @doc "Whether the room is on its way to off, or a part of it is, by an activity that only turns things off."
  @spec turning_off?(t()) :: boolean()
  def turning_off?(%__MODULE__{tiles: tiles}),
    do: Enum.any?(tiles, &(&1.turns_off? and &1.state == :changing))

  @doc "Whether the room has nothing to show, eg because nobody has set it up yet."
  @spec empty?(t()) :: boolean()
  def empty?(%__MODULE__{panel: %Panel{rows: rows}}), do: rows == []
end
