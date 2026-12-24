defmodule Orac.House.Tile do
  @moduledoc """
  One thing that a person can do in a room with one push.

  - `id`: the handle for `Orac.House.push/2`, eg `"watch_apple_tv"`. It is unique in its room.
    The tile that turns the room off always has the id `"off"`. A room can have none, eg while it has
    only a Roku.
  - `name`: the text on the tile.
  - `state`:
    - `:on`: it runs, or it is on. The tile that turns a room off is `:on` while the room is off.
    - `:off`: it does not run, or it is off.
    - `:changing`: a push is on its way. An activity takes seconds.
    - `:failed`: the last push did nothing. The next push clears it. A push on what runs already never
      shows this. `Orac.House` says what comes then.
    - `nil`: the tile has no state to show.
  """

  @enforce_keys [:id, :name, :state]
  defstruct [:id, :name, :state]

  @type state :: :on | :off | :changing | :failed | nil
  @type t :: %__MODULE__{id: String.t(), name: String.t(), state: state()}
end
