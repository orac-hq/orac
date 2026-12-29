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

    An activity with a TV, a player or a speaker is on by these alone, and its lights do not count. A player or a speaker that
    goes away leaves it on, and `silent` names it. One without them is on while each of its lights and rooms is as it wants
    them.
  - `answering?`: whether a push does something now, or finds that all of it is done. While it is `false`, a push gives
    `{:error, :no_answer}`. What plays in an activity has to answer, and else one light or one other room is enough.
  - `silent`: the names of what does not answer in it, or did not do its part of the last push, eg `["Kitchen"]` for an
    activity that turns two rooms off. It is the name of its own room when nothing there answers.
  - `cannot_turn_on`: the names of the TVs, players and speakers that keep an activity off, eg `["Samsung TV"]`. Each of them says
    that it is off, and Home Assistant cannot turn it on. The names are there while a push can do nothing for that reason, and after
    one that did nothing for that reason. `silent` is empty then. What goes on through a hub is never there.
  - `turns_off?`: whether a push does nothing else than turn things off. That is the tile that turns the room off, and an
    activity that has no other step. A room can have none, eg while it has only a Roku.
  - `room_off?`: whether it is the tile that turns its whole room off. An activity can also turn only things off, eg `Goodnight`,
    and its file can give it any name.
  - `asks?`: whether a push needs the yes of a person first, because the file of one of its things says so. Without it,
    `Orac.House.push/2` gives `{:error, :asks}`.
  - `claude_asks?`: whether Claude asks a person at a page before it pushes this: for each tile with `asks?`, for one that
    turns a whole room off, and for one that turns off a TV, a player or a speaker and starts nothing. By voice, the person's
    own room can go off at once, as `Orac.Chat.Call.asks?/2` says.
  - `goes_off`: what a question before the push names, eg `["Living Room", "Kitchen"]` for an activity that turns both rooms
    off. A thing is there only while its Off asks first. It is empty when the name of the room or of the tile is enough.
  - `hidden`: the names in `silent`, `cannot_turn_on` and `goes_off` that no page shows, because a file says `show: no`. A person can
    read and hear them there, and Claude never gets them. The name counts also when something that a person sees has the same one.
  - `heats?`: whether a push turns something on now that gets hot, eg the fan heater of an activity. Nobody sees the steps that are in a
    hub. Only `Orac.Chat.Call` asks for a yes there, and only through Siri.
  - `beside_a_player`: the id of the TV, for the tile that a TV brings by itself in a room that has a player too, and else `nil`. That
    tile chooses no input, and Claude does not hear of it. After "Watch the TV", `Orac.Chat.Order.to_watch/2` finds it.
  """

  @enforce_keys [:id, :name, :state]
  defstruct [
    :id,
    :name,
    :state,
    :beside_a_player,
    answering?: true,
    silent: [],
    cannot_turn_on: [],
    turns_off?: false,
    room_off?: false,
    asks?: false,
    claude_asks?: false,
    goes_off: [],
    hidden: [],
    heats?: false
  ]

  @type state :: :on | :off | :changing | :failed | nil
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          state: state(),
          answering?: boolean(),
          silent: [String.t()],
          cannot_turn_on: [String.t()],
          turns_off?: boolean(),
          room_off?: boolean(),
          asks?: boolean(),
          claude_asks?: boolean(),
          goes_off: [String.t()],
          hidden: [String.t()],
          heats?: boolean(),
          beside_a_player: String.t() | nil
        }
end
