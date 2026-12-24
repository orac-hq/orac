defmodule Orac.Files.Entities do
  @moduledoc """
  The entities of Home Assistant that the lines of a file name.

  `names` has every entity that Home Assistant has, each with its name. It is `nil` when nobody has asked for them. Then
  each entity counts as there.
  """

  alias Orac.Files.{Fields, Word}

  @type names :: %{(entity :: String.t()) => String.t()} | nil

  @typedoc "A hub, and its own name for a thing or for an activity."
  @type hub :: %{entity: String.t(), name: String.t()}

  @doc "Whether Home Assistant has the entity of this line."
  @spec check(Fields.value(), names()) :: :ok | {:error, Fields.wrong()}
  def check({entity, _line}, names) when names == nil or is_map_key(names, entity), do: :ok

  def check({entity, line}, names) do
    [kind, _id] = String.split(entity, ".")
    alike = for {other, _name} <- names, String.starts_with?(other, kind <> "."), do: other
    {:error, {line, "Home Assistant has no #{entity}#{Word.hint(entity, alike)}"}}
  end

  @doc "The hub of a file, or `nil` when the file names none."
  @spec hub(Fields.t(), names()) :: {:ok, hub() | nil} | {:error, Fields.wrong()}
  def hub(%{hub: {entity, _line} = hub, hub_name: {name, _name_line}}, names),
    do: with(:ok <- check(hub, names), do: {:ok, %{entity: entity, name: name}})

  def hub(%{hub: {_entity, line}}, _names),
    do: {:error, {line, "write the line hub name: too, with the name that the hub has for it"}}

  def hub(%{hub_name: {_name, line}}, _names),
    do: {:error, {line, "write the line hub: too, eg hub: remote.living_room"}}

  def hub(_fields, _names), do: {:ok, nil}
end
