defmodule OracWeb.Tiles do
  @moduledoc """
  The tiles of a room, in the rows of its panel, and what stands behind each one.

  The pages draw their tiles from here, and the ring takes its places from here (`OracWeb.Ring`). So the ring goes to each
  tile that a person can push, and to no other one.

  - `place`: where the tile is: the id of the room whose panel has it, and the id of what it stands for.
  - `of`: what it stands for: the id of the room of that, and its id. A panel can name something of another room.
  - `name`: the word on the tile.
  - `lang`: the language of that word, as `OracWeb.Language` gives it.
  - `state`: what it shows, as `state/2` gives it.
  - `path`: the page that a push opens, or `nil` when the push does the whole job.
  - `more`: the page that the arrow beside it opens, or `nil` when it has no arrow.
  - `thing`: what it stands for.
  """

  use OracWeb, :verified_routes

  alias Orac.Files.Type
  alias Orac.House.{Device, Panel, Remote, Room, Tile}
  alias OracWeb.Language

  @enforce_keys [:place, :of, :name, :state, :path, :more, :thing]
  defstruct [:place, :of, :name, :lang, :state, :path, :more, :thing]

  @type place :: {room_id :: String.t(), id :: String.t()}

  @type t :: %__MODULE__{
          place: place(),
          of: place(),
          name: String.t(),
          lang: String.t() | nil,
          state: Device.state(),
          path: String.t() | nil,
          more: String.t() | nil,
          thing: Tile.t() | Device.t()
        }

  @typedoc """
  A tile, or something that nobody can push: a word in the file of the panel that nobody knows, or the name of a camera on a page
  that cannot show its picture (`OracWeb.AppCameras.rooms/2`), with the language of that name.
  """
  @type item ::
          t()
          | {:unknown, word :: String.t()}
          | {:camera, name :: String.t(), lang :: String.t() | nil}

  @typedoc "Some tiles, below the group that they are in, or below nothing."
  @type part :: {group :: t() | nil, [item()]}

  @typedoc "Where the things are that did not answer when the page opened, as `silent/1` gives it."
  @type silent :: [place()]

  @doc """
  The activities of a room for its remote, from all rows of its panel. The remote has no place for more.

  So a room keeps its remote when a person writes only devices into the first row. A word that nobody knows is there too, if
  it stands beside an activity.
  """
  @spec of_remote([Room.t()], Room.t()) :: [item()]
  def of_remote(rooms, %Room{panel: %Panel{rows: rows}} = room) do
    tiles =
      for row <- all(rooms, room, rows),
          Enum.any?(row, &activity?/1),
          item <- row,
          not device?(item),
          do: item

    once(tiles)
  end

  @doc """
  The tiles of a room among all rooms: the first row of its panel, without what goes on and off (`switches/3`) and without
  what comes after the last room (`last/2`).

  What does not answer keeps its place, because mostly it is back after some seconds.
  """
  @spec among_rooms([Room.t()], Room.t(), silent()) :: [item()]
  def among_rooms(rooms, room, silent),
    do: Enum.reject(first(rooms, room), &(switch?(&1) or last?(room, &1, silent)))

  @doc """
  What goes on and off in the same row, eg all lights of the room together. Each of these speaks for itself, so all of them
  are there while the kit of the room is silent.

  The lights are the last one. So they have the same place in each room, at the right.
  """
  @spec switches([Room.t()], Room.t(), silent()) :: [t()]
  def switches(rooms, room, silent) do
    rooms
    |> first(room)
    |> Enum.filter(&(switch?(&1) and not last?(room, &1, silent)))
    |> Enum.sort_by(&all_lights?(&1, room))
  end

  @doc """
  What is for the whole house and did not answer when the page opened. Its place is after the last room, because nobody
  needs it at the top.
  """
  @spec last([Room.t()], silent()) :: [t()]
  def last([%Room{house?: true} = house | _others] = rooms, silent),
    do: Enum.filter(first(rooms, house), &last?(house, &1, silent))

  def last(_rooms, _silent), do: []

  defp last?(%Room{house?: house?}, item, silent), do: house? and of(item) in silent

  @doc "Whether a push turns this on and off, so that it has a switch."
  @spec switch?(item()) :: boolean()
  def switch?(%__MODULE__{thing: thing}), do: acts?(thing)
  def switch?(_no_push), do: false

  defp acts?(%Device{} = device), do: Device.switch?(device)
  defp acts?(%Tile{}), do: false

  @doc """
  What does not answer now. A page asks this when it opens, and keeps the answer. So no tile moves while a finger comes
  down.
  """
  @spec silent([Room.t()]) :: silent()
  def silent(rooms) do
    for %Room{id: room_id, devices: devices} <- rooms,
        %Device{id: id, state: :no_answer} <- devices,
        do: {room_id, id}
  end

  @doc """
  The page of the devices of a room: its lights, then each group with what is in it, and then the rest, in the rows of the
  panel. What did not answer when the page opened comes last: a thing in its part, and a group after all other parts.

  A thing stands there only once, below the first group that has it. An activity is there only if a row below the first one
  names it.
  """
  @spec parts([Room.t()], Room.t(), silent()) :: [part()]
  def parts(rooms, room, silent) do
    rows = devices(rooms, room)
    items = Enum.concat(rows)
    lights = lights(rooms, room)
    lamps = if lights, do: inside(rooms, lights), else: []
    lamps = Enum.filter(items, &(of(&1) in lamps))
    groups = for %__MODULE__{thing: %Device{members: [_ | _]}} = group <- items, do: group

    {groups, shown} =
      Enum.map_reduce(groups, Enum.map(lamps ++ groups, &of/1), fn group, shown ->
        inside = inside(rooms, group) -- shown
        {{group, for(of <- inside, do: at(rooms, {room.id, elem(of, 1)}))}, inside ++ shown}
      end)

    rest = for row <- rows, do: {nil, Enum.reject(row, &(of(&1) in shown))}

    parts =
      for {group, items} <- [{lights, lamps} | groups] ++ rest,
          group != nil or items != [],
          do: {group, silent_last(items, silent)}

    Enum.sort_by(parts, fn {group, _items} -> group != nil and of(group) in silent end)
  end

  defp silent_last(items, silent), do: Enum.sort_by(items, &(of(&1) in silent))

  # Where each thing of a group is.
  defp inside(rooms, %__MODULE__{place: {room_id, _id}, thing: %Device{members: members}}),
    do: for(id <- members, tile = at(rooms, {room_id, id}), do: tile.of)

  # The devices in the rows of the panel. One in the first row stands there only if it does not come again below. All lights
  # of the room together have a place of their own.
  defp devices(rooms, %Room{panel: %Panel{rows: rows}} = room) do
    {first, others} = rooms |> all(room, rows) |> Enum.split(1)
    below = others |> Enum.concat() |> Enum.map(&of/1)
    first = for row <- first, do: Enum.filter(row, &(device?(&1) and of(&1) not in below))
    for row <- first ++ others, do: Enum.reject(row, &all_lights?(&1, room))
  end

  @doc "Whether this is the tile with all lights of the room together. In the picture of a file, the room can have another id."
  @spec all_lights?(item(), Room.t()) :: boolean()
  def all_lights?(%__MODULE__{of: {_room_id, id}}, room), do: id == room.lights
  def all_lights?(_no_push, _room), do: false

  # Nobody knows where a word is that nobody knows, or a camera of which the page has only the name.
  defp of(%__MODULE__{of: of}), do: of
  defp of(no_push), do: no_push

  defp first(rooms, %Room{panel: %Panel{rows: rows}} = room),
    do: items(rooms, room, List.first(rows, []))

  defp all(rooms, room, rows), do: Enum.map(rows, &items(rooms, room, &1))

  # The first row and another one can name the same activity.
  defp once(items) do
    Enum.uniq_by(items, fn
      %__MODULE__{place: place} -> place
      {:unknown, word} -> word
    end)
  end

  defp activity?(item), do: match?(%__MODULE__{thing: %Tile{}}, item)
  defp device?({:camera, _name, _lang}), do: true
  defp device?(item), do: match?(%__MODULE__{thing: %Device{}}, item)

  @doc "Whether Home Assistant answers. While it is away, nobody can know what a room has."
  @spec linked?([Room.t()]) :: boolean()
  def linked?(rooms), do: not match?([%Room{linked?: false} | _others], rooms)

  @doc "Whether a room has something to watch, so that it has a remote. The whole house has none."
  @spec remote?([Room.t()], Room.t()) :: boolean()
  def remote?(_rooms, %Room{house?: true}), do: false

  # Mostly the first row has an activity already. A page asks this for each room after each change.
  def remote?(rooms, %Room{panel: %Panel{rows: rows}} = room),
    do: Enum.any?(rows, fn row -> rooms |> items(room, row) |> Enum.any?(&activity?/1) end)

  @doc """
  Whether the house has a page for a remote: it has something to watch, or nobody has set up anything yet. That page then
  says so. In a house with only lamps, the page of the rooms is the first one.
  """
  @spec remotes?([Room.t()]) :: boolean()
  def remotes?(rooms),
    do: Enum.any?(rooms, &remote?(rooms, &1)) or Enum.all?(rooms, &Room.empty?/1)

  @doc "The page with the devices of a room."
  @spec path(Room.t()) :: String.t()
  def path(%Room{id: id}), do: address(id)

  @doc """
  All lights of a room together, or `nil` in a room with no light. It is `nil` too when the only light there just goes on and
  off, because its own tile does the same.
  """
  @spec lights([Room.t()], Room.t()) :: t() | nil
  def lights(_rooms, %Room{lights: nil}), do: nil

  def lights(rooms, %Room{lights: id} = room) do
    lights = at(rooms, {room.id, id})
    below = rooms |> devices(room) |> Enum.concat() |> places()

    case lights.thing.panel.rows do
      [[{:tile, only, _word}]] -> if {room.id, only} not in below, do: lights
      _more_lights_or_a_level -> lights
    end
  end

  @doc "What stands behind the parts of one row."
  @spec items([Room.t()], Room.t(), [Panel.part()]) :: [item()]
  def items(rooms, room, parts) do
    Enum.flat_map(parts, fn
      {:tile, id, word} -> rooms |> find({room.id, id}, word) |> List.wrap()
      {:unknown, word} -> [{:unknown, word}]
      {:camera, name} -> [{:camera, name, Language.of_name(name, room.language)}]
    end)
  end

  @doc "The tile at this place, or `nil` when what stands behind it is gone."
  @spec at([Room.t()], place()) :: t() | nil
  def at(rooms, place), do: find(rooms, place, nil)

  @doc """
  What the tile of this thing shows, in the words of `Orac.House.Device`. `room` is its own room.

  An activity that can do nothing now says so, also while it runs as far as anybody knows. The tile that turns a room off
  has its mark only while nothing runs there. Something can run that this tile does not look at, eg a Roku, which has no Off.
  """
  @spec state(Tile.t() | Device.t(), Room.t()) :: Device.state()
  def state(%Tile{answering?: false}, _room), do: :no_answer

  def state(%Tile{state: :on, room_off?: true}, %Room{remote: %Remote{}}), do: :off
  def state(%{state: state}, _room), do: state

  @typedoc "Why the remote of a room does not work, as `away/2` gives it."
  @type away :: {:no_answer, name :: String.t()} | {:cannot_turn_on, names :: [String.t(), ...]}

  @doc """
  What is away while the remote of this room does not work: the one thing that does not answer, or else the room.
  Where only a part of the room is away, it is the first thing that the activity needs. It is `nil` while the activity that
  runs answers. While none runs, it is `nil` when one of them can start. The whole house has no remote.

  Some TVs and players can only be turned on by hand. When no activity can start for this reason, it is `:cannot_turn_on`, with
  their names.
  """
  @spec away([Room.t()], Room.t()) :: away() | nil
  def away(_rooms, %Room{house?: true}), do: nil

  def away(rooms, %Room{remote: remote} = room) do
    activities =
      for %__MODULE__{thing: %Tile{turns_off?: false} = tile} <- of_remote(rooms, room), do: tile

    needed = if remote, do: Enum.filter(activities, &(&1.id == remote.id)), else: activities

    cond do
      needed == [] or Enum.any?(needed, & &1.answering?) -> nil
      Enum.all?(needed, &(&1.cannot_turn_on != [])) -> {:cannot_turn_on, all_off(needed)}
      true -> {:no_answer, one_name(room, not_answering(room, needed))}
    end
  end

  defp all_off(activities), do: activities |> Enum.flat_map(& &1.cannot_turn_on) |> Enum.uniq()

  @doc """
  The activities on the remote of this room that have not started after a push, because Home Assistant cannot turn on what they need.
  Eg the Apple TV is awake, and its TV stays off.
  """
  @spec stayed_off([Room.t()], Room.t()) :: [place()]
  def stayed_off(rooms, room) do
    for %__MODULE__{state: :failed, thing: %Tile{cannot_turn_on: [_ | _]}, of: of} <-
          of_remote(rooms, room),
        do: of
  end

  defp one_name(_room, [one]), do: one
  defp one_name(%Room{remote: %Remote{}, answering?: true}, [first | _more]), do: first
  defp one_name(%Room{name: name}, _none_or_more), do: name

  # When nothing that plays in the room answers, its activities name only the room.
  defp not_answering(%Room{answering?: false, devices: devices}, _activities) do
    for %Device{state: :no_answer, is: is, name: name} <- devices,
        Type.plays?(is),
        do: name
  end

  defp not_answering(_room, activities),
    do: activities |> Enum.flat_map(& &1.silent) |> Enum.uniq()

  @typedoc """
  What a push on a tile does.

  - `{:open, path}`: it opens the page of the thing.
  - `{:look, camera}`: the native app opens the picture of the camera, also of one that does not answer.
  - `{:push, of}`: what the tile stands for does its job.
  - `{:name, of}`: nobody has named this thing, so the page asks what it is.
  - `{:go_to, room}`: the activity can do nothing now. The remote of its room says what is away.
  - `:point`: this remote is on the page already, and the page points to what it says.
  - `{:by_hand, room, of}`: a person has to turn something on by hand first. Another activity of the room can start, so the
    remote has a card for this one (`card_id/1`).
  - `:nothing`: the tile says already that the thing does not answer.
  """
  @type push ::
          {:open, path :: String.t()}
          | {:look, Device.t()}
          | {:push | :name, of :: place()}
          | {:go_to, Room.t()}
          | {:by_hand, Room.t(), of :: place()}
          | :point
          | :nothing

  @doc """
  What a push on the tile at this place does. `remote` is the id of the room whose remote is on the page, or `nil` on another page.

  A tile can be gone by now. The push goes out too, and the house says so.
  """
  @spec push([Room.t()], place(), remote :: String.t() | nil) :: push()
  def push(rooms, place, remote) do
    case at(rooms, place) do
      %__MODULE__{path: path} when path != nil -> {:open, path}
      %__MODULE__{thing: %Device{push: :looks} = camera} -> {:look, camera}
      %__MODULE__{state: :no_answer, thing: %Tile{}} = tile -> silent_push(rooms, tile, remote)
      %__MODULE__{state: :no_answer} -> :nothing
      %__MODULE__{thing: %Device{push: :names}, of: of} -> {:name, of}
      %__MODULE__{of: of} -> {:push, of}
      nil -> {:push, place}
    end
  end

  defp silent_push(rooms, %__MODULE__{thing: tile, of: {room_id, _id} = of}, remote) do
    room = Enum.find(rooms, &(&1.id == room_id))

    cond do
      away(rooms, room) == nil and tile.cannot_turn_on != [] -> {:by_hand, room, of}
      away(rooms, room) == nil -> {:push, of}
      room_id == remote -> :point
      true -> {:go_to, room}
    end
  end

  @doc "The places of these tiles, in their order."
  @spec places([item()]) :: [place()]
  def places(items), do: for(%__MODULE__{place: place} <- items, do: place)

  @doc "The id of the tile on a page."
  @spec dom_id(place()) :: String.t()
  def dom_id({room_id, id}), do: "tile-#{room_id}-#{id}"

  @doc "The id of the card on a remote that says why this activity cannot start."
  @spec card_id(of :: place()) :: String.t()
  def card_id(of), do: "card-#{dom_id(of)}"

  # Nearly each thing is in the room of the panel that has it, so the look begins there. A page looks for all its tiles after each
  # change, and a house can have some hundred devices.
  defp find(rooms, {room_id, id} = place, word) do
    own = Enum.find(rooms, &(&1.id == room_id))

    Enum.find_value(List.wrap(own) ++ rooms, fn room ->
      with %{name: name} = thing <- Enum.find(room.tiles ++ room.devices, &(&1.id == id)) do
        page = page(thing)
        acts? = acts?(thing)

        %__MODULE__{
          place: place,
          of: {room.id, id},
          name: word || name,
          lang: Language.of_name(word || name, room.language),
          state: state(thing, room),
          path: if(not acts?, do: page),
          # On the page of their room, each of these lights has a tile of its own.
          more: if(acts? and id != room.lights and more?(thing), do: page),
          thing: thing
        }
      end
    end)
  end

  defp page(%Device{id: id, panel: %Panel{rows: [_ | _]}}), do: address(id)
  defp page(_no_panel), do: nil

  # What is in a group stands right below it on the page of its room. So its own page has something more only if it has keys,
  # eg for a level.
  defp more?(%Device{members: [_ | _], panel: %Panel{rows: rows}}),
    do: rows |> Enum.concat() |> Enum.any?(&(not match?({:tile, _id, _word}, &1)))

  defp more?(_no_group), do: true

  # An id is a path already.
  defp address(id), do: ~p"/devices/#{String.split(id, "/")}"
end
