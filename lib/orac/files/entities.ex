defmodule Orac.Files.Entities do
  @moduledoc """
  The entities of Home Assistant that the lines of a file name.

  `names` has every entity that Home Assistant has, each with its name. It is `nil` when nobody has asked for them. Then
  each entity counts as there.

  A file can be there before its device, and Home Assistant can lose one for a while. So a thing stays when its entity is not
  there, and a message says so. It comes into its room as soon as the entity is there (`Orac.House.Plan.only/3`).
  """

  alias Orac.Files.{Fields, Fix, Text, Word}

  @type names :: %{(entity :: String.t()) => String.t()} | nil

  @typedoc "What Home Assistant has, and every entity that a file of the house names."
  @type known :: {names(), named :: [entity :: String.t()]}

  @typedoc "A hub, and its own name for a thing or for an activity."
  @type hub :: %{entity: String.t(), name: String.t()}

  @doc """
  Whether Home Assistant has this entity. It can have one that is in none of its lists, eg a switch from its YAML files with no
  ID of its own. So only the names say it.
  """
  @spec there?(names(), entity :: String.t()) :: boolean()
  def there?(names, entity), do: names == nil or is_map_key(names, entity)

  @doc """
  What is wrong with the entity of this line, when Home Assistant does not have it.

  It asks for the one that the person probably meant, but never for one that a file has already. With that one, the keys of
  this thing would work another one, perhaps in the next room.
  """
  @spec check(Fields.value(), known()) :: [Fields.wrong()]
  def check({entity, line}, {names, named}) do
    if there?(names, entity),
      do: [],
      else: [{line, unknown(entity, Map.keys(names) -- named)}]
  end

  # Every entity of a kind begins with the same letters, eg `media_player.`. So only the rest says how near two of them are.
  defp unknown(entity, free) do
    [kind, id] = String.split(entity, ".")
    ids = for other <- free, [^kind, id] <- [String.split(other, ".")], do: id
    near = Word.near(id, ids)
    Fix.is_it("Home Assistant has no #{entity}", entity, near && "#{kind}.#{near}")
  end

  @doc """
  Every entity ID that stands in a text, outside the notes. It counts also in a line that nobody can read, or in one of a file
  that is in the wrong folder. A file that nobody can read names nothing.
  """
  @spec named(String.t() | {:error, File.posix()}) :: [String.t()]
  def named({:error, _reason}), do: []

  def named(text) do
    for {line, _number} <- Text.lines(text),
        [line | _note] = String.split(line, ~r/(^|\s)#/, parts: 2),
        entity <- Regex.scan(~r/[a-z][a-z0-9_]*\.[a-z0-9_]+/, String.downcase(line)),
        do: hd(entity)
  end

  @doc "The hub of a file, or `nil` when the file names none, and what is wrong with it."
  @spec hub(Fields.t(), known()) ::
          {:ok, hub() | nil, [Fields.wrong()]} | {:error, Fields.wrong()}
  def hub(%{hub: {entity, _line} = hub, hub_name: {name, _name_line}}, known),
    do: {:ok, %{entity: entity, name: name}, check(hub, known)}

  def hub(%{hub: {_entity, line}}, _known),
    do: {:error, {line, "write the line hub name: too, with the name that the hub has for it"}}

  def hub(%{hub_name: {_name, line}}, _known),
    do: {:error, {line, "write the line hub: too, eg hub: remote.living_room"}}

  def hub(_fields, _known), do: {:ok, nil, []}
end
