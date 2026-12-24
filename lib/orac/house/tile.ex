defmodule Orac.House.Tile do
  @moduledoc """
  One thing that a person can do in a room with one push.

  - `id`: the handle for `Orac.House.push/2`, eg `"home/living-room/watch-tv"`. It is unique in the house.
  - `name`: the text on the tile.
  - `state`:
    - `:on`: it runs, or it is on. A tile that turns things off is `:on` while they are off.
    - `:off`: it does not run, or it is off.
    - `:changing`: a push is on its way. An activity takes seconds.
    - `:failed`: the last push did nothing. The next push clears it. A push on what runs already never
      shows this. `Orac.House` says what comes then.
    - `nil`: the tile has no state to show.
  - `turns_off?`: whether a push does nothing else than turn things off. That is the tile that turns the room off, and an
    activity that has no other step. A room can have none, eg while it has only a Roku.
  - `asks?`: whether a push needs the yes of a person first, because the file of one of its things says so. Without it,
    `Orac.House.push/2` gives `{:error, :asks}`.
  - `claude_asks?`: whether Claude asks a person before it pushes this: for each tile with `asks?`, and for one that turns
    things off and starts nothing.
  """

  @enforce_keys [:id, :name, :state]
  defstruct [:id, :name, :state, turns_off?: false, asks?: false, claude_asks?: false]

  @type state :: :on | :off | :changing | :failed | nil
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          state: state(),
          turns_off?: boolean(),
          asks?: boolean(),
          claude_asks?: boolean()
        }
end
