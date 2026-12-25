defmodule Orac.Files.Entities do
  @moduledoc """
  The entities of Home Assistant that the lines of a file name.

  `names` has every entity that Home Assistant has, each with its name. It is `nil` when nobody has asked for them. Then
  each entity counts as there.

  A file can be there before its device, and Home Assistant can lose one for a while. So a thing stays when its entity is
  not there, and a message says so.
  """

  alias Orac.Files.{Fields, Fix, Text}

  @type names :: %{(entity :: String.t()) => String.t()} | nil

  @typedoc "A hub, and its own name for a thing or for an activity."
  @type hub :: %{entity: String.t(), name: String.t()}

  @doc """
  What is wrong with the entity of this line, when Home Assistant does not have it. `named` has every entity that the line
  names.
  """
  @spec check(Fields.value(), names(), named :: [String.t()]) :: [Fields.wrong()]
  def check({entity, line}, names, named) do
    if names == nil or is_map_key(names, entity),
      do: [],
      else: [{line, unknown(entity, names, named)}]
  end

  # What the line has already is not the one that it should say.
  defp unknown(entity, names, named) do
    [kind, _id] = String.split(entity, ".")

    others =
      for other <- Map.keys(names) -- named, String.starts_with?(other, kind <> "."), do: other

    Fix.near("Home Assistant has no #{entity}", entity, others)
  end

  @doc """
  Every entity ID that stands in a text, outside the notes. It counts also in a line that nobody can read, or in one of a file
  that is in the wrong folder. A file that nobody can read names nothing.
  """
  @spec named(String.t() | {:error, File.posix()}) :: [String.t()]
  def named({:error, _reason}), do: []

  def named(text) do
    for {line, _number} <- Text.lines(text),
        [line | _note] = String.split(line, ~r/(^| )#/, parts: 2),
        entity <- Regex.scan(~r/[a-z][a-z0-9_]*\.[a-z0-9_]+/, String.downcase(line)),
        do: hd(entity)
  end

  @doc "The hub of a file, or `nil` when the file names none, and what is wrong with it."
  @spec hub(Fields.t(), names()) ::
          {:ok, hub() | nil, [Fields.wrong()]} | {:error, Fields.wrong()}
  def hub(%{hub: {entity, _line} = hub, hub_name: {name, _name_line}}, names),
    do: {:ok, %{entity: entity, name: name}, check(hub, names, [entity])}

  def hub(%{hub: {_entity, line}}, _names),
    do: {:error, {line, "write the line hub name: too, with the name that the hub has for it"}}

  def hub(%{hub_name: {_name, line}}, _names),
    do: {:error, {line, "write the line hub: too, eg hub: remote.living_room"}}

  def hub(_fields, _names), do: {:ok, nil, []}
end
