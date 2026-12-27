defmodule Orac.House.Remote do
  @moduledoc """
  The remote of a room, while an activity starts or runs.

  - `id`: the id of the tile of that activity, so a screen can find it.
  - `name`: the name of the activity, eg `"Watch Apple TV"`.
  - `state`: `:changing` while the activity starts, then `:on`.
  - `has`: every key of the activity, as in `Orac.House.Device`.
  - `keys`: the ones of them that work now. An activity without channels has no channel keys. While the
    activity starts, there are only the keys that do not go through the hub, eg the volume. While the
    speaker of the room does not answer, there are no keys for its volume.
  - `text`: where a text goes that a person types, or `nil` when nothing in the activity takes one. `device` is the
    name of the device. `field` is `:open` while an app there has a text field open, and only then does a text go out.
    It is `:closed` at all other times. It is `:unknown` for a device that does not say it, and that one takes each
    text.
  - `asks`, `claude_asks`, `starts`, `panel` and `words`: as in `Orac.House.Device`.
  """

  alias Orac.House.{Key, Panel}

  @enforce_keys [:id, :name, :state, :keys]
  defstruct [
    :id,
    :name,
    :state,
    :keys,
    :text,
    has: [],
    asks: [],
    claude_asks: [],
    starts: [],
    panel: %Panel{rows: []},
    words: %{}
  ]

  @type text :: %{device: String.t(), field: :open | :closed | :unknown}

  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          state: :changing | :on,
          has: [Key.t() | String.t()],
          keys: [Key.t() | String.t()],
          asks: [Key.t() | String.t()],
          claude_asks: [Key.t() | String.t()],
          starts: [Key.t() | String.t()],
          text: text() | nil,
          panel: Panel.t(),
          words: %{optional(Key.t() | String.t()) => String.t()}
        }
end
