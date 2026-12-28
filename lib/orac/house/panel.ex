defmodule Orac.House.Panel do
  @moduledoc """
  What a screen draws for a device, an activity or a room, and in which order.

  A panel has rows, from the top to the bottom. A row has parts, from the left to the right. A screen draws every part
  that it finds here, because the core has left out what the thing cannot do, and each row with nothing in it. No rows at
  all mean that there is no panel: the tile of the thing does the whole job.

  A part is one of these:

  - `{:block, block}`: a ready-made piece with more than one key, eg the whole remote.
  - `{:key, key, word}`: one key, and the word on it.
  - `{:tile, id, word}`: a device, an activity or a group, by the id of its tile. `word` is `nil` when the tile has its
    own name.
  - `{:unknown, word}`: a word in the file of the panel that nobody knows. It keeps its place, as a dim key.
  - `{:camera, name}`: a camera, in a room for a page that cannot show its picture (`OracWeb.AppCameras.rooms/2`).
  """

  alias Orac.House.{Key, Light}

  @enforce_keys [:rows]
  defstruct [:rows]

  @type block :: :remote | :volume | :brightness | :speed | :temperature | :position | :colours

  @type part ::
          {:block, block()}
          | {:key, Key.t() | String.t(), word :: String.t()}
          | {:tile, id :: String.t(), word :: String.t() | nil}
          | {:unknown, word :: String.t()}
          | {:camera, name :: String.t()}

  @type t :: %__MODULE__{rows: [[part()]]}

  @typedoc """
  A part as a file has it. A file can also have one place for all the inputs or all the modes of a device, and one for the
  rest, which is everything that no row names. A key with no word of its own has `nil`.
  """
  @type draft ::
          {:block, block() | :inputs | :modes}
          | {:key, Key.t() | String.t(), word :: String.t() | nil}
          | {:tile, id :: String.t(), word :: String.t() | nil}
          | {:unknown, word :: String.t()}
          | :rest

  @typedoc """
  What a thing has now, each in the standard order. `keys` has the word on each key. `inputs` and `modes` say which of
  these keys are one.
  """
  @type has :: %{
          optional(:blocks) => [block()],
          optional(:keys) => [{Key.t() | String.t(), word :: String.t()}],
          optional(:inputs) => [Key.t() | String.t()],
          optional(:modes) => [Key.t() | String.t()],
          optional(:tiles) => [id :: String.t()]
        }

  @nothing %{blocks: [], keys: [], inputs: [], modes: [], tiles: []}

  # The keys that have a place in a block. With that block on the panel, they need no other place. The middle of a block for a
  # level is one key for on and off.
  @places %{
    remote: Key.remote(),
    volume: Key.sound(),
    brightness: ~w(brightness_up power brightness_down)a,
    speed: ~w(speed_up power speed_down)a,
    temperature: ~w(temperature_up temperature_down)a,
    position: ~w(position_up position_stop position_down)a,
    colours: Light.whites() ++ Light.colours()
  }

  # A thing with one of these has a remote.
  @arrows ~w(up down left right ok)a

  # The first one takes the place of the other two.
  @play_pause ~w(play_pause play pause)a

  # The keys for what plays, in the order for a thing with no remote.
  @playing ~w(skip_back play_pause play pause skip_forward stop)a

  @doc "Whether a thing with these keys has a remote: it has an arrow or OK."
  @spec remote?([Key.t() | String.t()]) :: boolean()
  def remote?(keys), do: Enum.any?(keys, &(&1 in @arrows))

  @doc "Every key that has a place in a block, also the ones that a thing does not have."
  @spec keys(block()) :: [Key.t()]
  def keys(block), do: Map.fetch!(@places, block)

  @doc """
  The keys that a screen draws in a block, for a thing that has these keys.

  The remote has a place for each of its keys, also for one that the thing does not have. But it has one place for play and
  pause: the one key for both stands there, or the only one that the thing has. Of the colours, only the ones that the thing
  has are there.
  """
  @spec keys(block(), has :: [Key.t() | String.t()]) :: [Key.t()]
  def keys(:remote, has) do
    [play_pause | _other] = Enum.filter(@play_pause, &(&1 in has)) ++ [:play_pause]
    keys(:remote) -- (@play_pause -- [play_pause])
  end

  def keys(:colours, has), do: Enum.filter(keys(:colours), &(&1 in has))
  def keys(block, _has), do: keys(block)

  @doc """
  What stands in the place of `Remote` for a thing with no arrow and no OK, eg a radio: the volume and the keys for what
  plays, without those that these rows name themselves.
  """
  @spec in_place_of_remote([[draft()]]) :: [draft()]
  def in_place_of_remote(rows) do
    named = for part <- List.flatten(rows), do: same(part)
    keys = for key <- @playing, do: {:key, key, nil}
    Enum.reject([{:block, :volume} | keys], &(same(&1) in named))
  end

  # A key is the same one, also with another word.
  defp same({:key, key, _word}), do: {:key, key}
  defp same(part), do: part

  @doc """
  The panel of a thing, from the rows of its file and from the standard rows of its type.

  The rest is what the standard rows have beside the file's own, and then everything that has no place yet. In a row of
  its own it keeps these rows. Beside other parts, all of it goes into that row.

  The remote needs an arrow or OK. For a thing with none of them, `in_place_of_remote/1` says what is there.

  A block or a tile that the rows name again does not come again. A key can, with another word.
  """
  @spec new([[draft()]], [[draft()]], has()) :: t()
  def new(rows, standard, has), do: %__MODULE__{rows: rows |> arrange(standard, has) |> tidy()}

  @doc """
  The panel of a room, from the ids of its tiles and its devices. Its first row is the row of the room among all rooms. So
  that one stays, also with nothing in it, and what it names can come again below.
  """
  @spec room([[draft()]], [[draft()]], [id :: String.t()]) :: t()
  def room(rows, standard, tiles) do
    {first, others} = rows |> arrange(standard, %{tiles: tiles}) |> Enum.split(1)
    rows = once(first) ++ tidy(others)
    %__MODULE__{rows: if(Enum.concat(rows) == [], do: [], else: rows)}
  end

  defp arrange(rows, standard, has) do
    has = @nothing |> Map.merge(has) |> add_blocks()
    [rows, standard] = for rows <- [rows, standard], do: remote_or_playing(rows, has)
    taken = taken(rows, has)
    standard = if rows == standard, do: [], else: place(standard, taken, has)
    others = [others(taken ++ taken(standard, has), has)]

    # The standard rows can have a place for the rest too. Else it comes behind them.
    rest =
      if :rest in List.flatten(standard), do: fill(standard, others), else: standard ++ others

    rows |> place([], has) |> fill(rest)
  end

  defp add_blocks(has) do
    keys = for {key, _word} <- has.keys, do: key
    remote = if remote?(keys), do: [:remote], else: []
    volume = if Enum.any?(keys, &(&1 in Key.sound())), do: [:volume], else: []
    %{has | blocks: Enum.uniq(has.blocks ++ remote ++ volume)}
  end

  defp remote_or_playing(rows, has) do
    hidden = for key <- hidden(has), do: {:key, key, nil}

    if :remote in has.blocks,
      do: rows,
      else: change_remote(rows, in_place_of_remote(rows) -- hidden)
  end

  defp change_remote(rows, to),
    do: for(row <- rows, do: Enum.flat_map(row, &if(&1 == {:block, :remote}, do: to, else: [&1])))

  # Everything that these rows show: each key, block and tile, and the keys inside a block.
  defp taken(rows, has) do
    rows
    |> List.flatten()
    |> Enum.flat_map(fn
      {:block, :inputs} -> has.inputs
      {:block, :modes} -> has.modes
      {:block, block} -> if block in has.blocks, do: [block | @places[block]], else: []
      {:key, key, _word} -> [key]
      {:tile, id, _word} -> [{:tile, id}]
      _unknown_or_rest -> []
    end)
  end

  # What the thing has of these rows, without what stands on the panel already.
  defp place(rows, taken, has) do
    named = for {:key, key, _word} <- List.flatten(rows), do: key

    for row <- rows do
      Enum.flat_map(row, fn
        {:block, :inputs} ->
          with_words(has.inputs -- (named ++ taken), has)

        {:block, :modes} ->
          with_words(has.modes -- (named ++ taken), has)

        {:block, block} = part ->
          if block in (has.blocks -- taken), do: [part], else: []

        {:key, key, nil} ->
          with_words([key] -- taken, has)

        {:key, key, word} ->
          for {:key, key, _word} <- with_words([key] -- taken, has), do: {:key, key, word}

        {:tile, id, _word} = part ->
          if id in has.tiles and {:tile, id} not in taken, do: [part], else: []

        unknown_or_rest ->
          [unknown_or_rest]
      end)
    end
  end

  defp with_words(keys, has),
    do: for({key, word} <- has.keys, key in keys, do: {:key, key, word})

  defp others(taken, has) do
    tiles = for id <- has.tiles, {:tile, id} not in taken, do: {:tile, id, nil}

    tiles ++
      for({key, word} <- has.keys, key not in (taken ++ hidden(has)), do: {:key, key, word})
  end

  # With the one key for play and pause, the other two are on a panel only when a row names them.
  defp hidden(has),
    do: if(List.keymember?(has.keys, :play_pause, 0), do: @play_pause -- [:play_pause], else: [])

  # Puts these rows in the place of the rest.
  defp fill(rows, rest) do
    Enum.flat_map(rows, fn
      [:rest] -> rest
      row -> [Enum.flat_map(row, &if(&1 == :rest, do: List.flatten(rest), else: [&1]))]
    end)
  end

  defp tidy(rows), do: rows |> once() |> Enum.reject(&(&1 == []))

  defp once(rows) do
    {rows, _seen} =
      Enum.map_reduce(rows, [], fn row, seen ->
        Enum.flat_map_reduce(row, seen, fn part, seen ->
          same = with {:tile, id, _word} <- part, do: {:tile, id}
          if same in seen, do: {[], seen}, else: {[part], [same | seen]}
        end)
      end)

    rows
  end
end
