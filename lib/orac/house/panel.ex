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
  """

  alias Orac.House.Key

  @enforce_keys [:rows]
  defstruct [:rows]

  @type block :: :remote | :volume | :brightness | :speed | :temperature | :position | :colours

  @type part ::
          {:block, block()}
          | {:key, Key.t() | String.t(), word :: String.t()}
          | {:tile, id :: String.t(), word :: String.t() | nil}
          | {:unknown, word :: String.t()}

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

  # The keys that have a place in a block. With that block on the panel, they need no other place.
  @places %{remote: Key.remote(), volume: Key.sound()}

  @doc """
  The panel of a thing, from the rows of its file and from the standard rows of its type.

  The rest is what the standard rows have beside the file's own, and then everything that has no place yet. In a row of
  its own it keeps these rows. Beside other parts, all of it goes into that row.
  """
  @spec new([[draft()]], [[draft()]], has()) :: t()
  def new(rows, standard, has) do
    has = @nothing |> Map.merge(has) |> add_blocks()
    taken = taken(rows, has)
    standard = if rows == standard, do: [], else: place(standard, taken, has)
    others = [others(taken ++ taken(standard, has), has)]

    # The standard rows can have a place for the rest too. Else it comes behind them.
    rest =
      if :rest in List.flatten(standard), do: fill(standard, others), else: standard ++ others

    %__MODULE__{rows: rows |> place([], has) |> fill(rest) |> Enum.reject(&(&1 == []))}
  end

  # The remote and the volume are there when the thing has one of their keys. The volume alone makes no remote.
  defp add_blocks(has) do
    keys = for {key, _word} <- has.keys, do: key
    remote = if Enum.any?(keys, &(&1 in (Key.remote() -- Key.sound()))), do: [:remote], else: []
    volume = if Enum.any?(keys, &(&1 in Key.sound())), do: [:volume], else: []
    %{has | blocks: Enum.uniq(has.blocks ++ remote ++ volume)}
  end

  # Everything that these rows show: each key, block and tile, and the keys inside a block.
  defp taken(rows, has) do
    rows
    |> List.flatten()
    |> Enum.flat_map(fn
      {:block, :inputs} -> has.inputs
      {:block, :modes} -> has.modes
      {:block, block} -> if block in has.blocks, do: [block | @places[block] || []], else: []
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
          keys(has.inputs -- (named ++ taken), has)

        {:block, :modes} ->
          keys(has.modes -- (named ++ taken), has)

        {:block, block} = part ->
          if block in (has.blocks -- taken), do: [part], else: []

        {:key, key, nil} ->
          keys([key] -- taken, has)

        {:key, key, word} ->
          for {:key, key, _word} <- keys([key] -- taken, has), do: {:key, key, word}

        {:tile, id, _word} = part ->
          if id in has.tiles and {:tile, id} not in taken, do: [part], else: []

        unknown_or_rest ->
          [unknown_or_rest]
      end)
    end
  end

  defp keys(keys, has), do: for({key, word} <- has.keys, key in keys, do: {:key, key, word})

  defp others(taken, has) do
    tiles = for id <- has.tiles, {:tile, id} not in taken, do: {:tile, id, nil}
    tiles ++ for({key, word} <- has.keys, key not in taken, do: {:key, key, word})
  end

  # Puts these rows in the place of the rest.
  defp fill(rows, rest) do
    Enum.flat_map(rows, fn
      [:rest] -> rest
      row -> [Enum.flat_map(row, &if(&1 == :rest, do: List.flatten(rest), else: [&1]))]
    end)
  end
end
