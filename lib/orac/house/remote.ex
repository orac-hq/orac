defmodule Orac.House.Remote do
  @moduledoc """
  The remote of a room, while an activity starts or runs.

  - `name`: the name of the activity, eg `"Watch Apple TV"`. The tile of that activity has the same
    name, so a screen can find it.
  - `state`: `:changing` while the activity starts, then `:on`.
  - `keys`: the keys that work now, as `Orac.House.Key` names them, and all of them from
    `Orac.House.Key.remote/0`. An activity without channels has no channel keys. While the
    activity starts, there are only the keys that do not go through the hub, eg the volume. While the
    speaker of the room does not answer, there are no keys for its volume.
  - `text`: where a text goes that a person types, or `nil` when nothing in the activity takes one. `device` is the
    name of the device. `field` is `:open` while an app there has a text field open, and only then does a text go out.
    It is `:closed` at all other times. It is `:unknown` for a device that does not say it, and that one takes each
    text.
  """

  @enforce_keys [:name, :state, :keys]
  defstruct [:name, :state, :keys, :text]

  @type text :: %{device: String.t(), field: :open | :closed | :unknown}

  @type t :: %__MODULE__{
          name: String.t(),
          state: :changing | :on,
          keys: [Orac.House.Key.t()],
          text: text() | nil
        }
end
