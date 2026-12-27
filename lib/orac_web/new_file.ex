defmodule OracWeb.NewFile do
  @moduledoc """
  The files that a person can make on the page Files: a panel, a group, an activity and a camera.

  Each starts on the page of what it is for. So its address is that of this page, with one of these words in `new`, eg
  `/files/home/kitchen?new=group`:

  - `panel`: the panel of a thing, a room or a type.
  - `type-panel`: the panel of the type that the device has.
  - `group` and `activity`: one more in this room or in the house.
  - `camera`: one that Home Assistant has in this room, and that has no file yet.
  """

  alias Orac.Editor
  alias Orac.Files.Source
  alias OracWeb.{FileOwner, OpenFile}

  @doc """
  The new file for a word on the page of this owner, or `nil` when there is nothing for it, eg because somebody has made it
  meanwhile. `field` is as `OracWeb.OpenFile` has it.
  """
  @spec start(FileOwner.t(), word :: String.t(), field :: String.t(), GenServer.server()) ::
          OpenFile.t() | nil
  def start(owner, word, field, files) do
    with {what, text} <- example(what(owner, word), files),
         do: OpenFile.start(what, path(what, files), field, text)
  end

  @doc "What stands on the key for a new group, activity or camera, and above its text."
  @spec name(word :: String.t() | atom()) :: String.t()
  def name(word), do: "New #{word}"

  @doc "The words for what a person can make on the page of this owner."
  @spec offers(FileOwner.t(), GenServer.server()) :: [String.t()]
  def offers(owner, files),
    do: for(word <- ~w(panel group activity camera), offers?(owner, word, files), do: word)

  @doc """
  The way to the panel of the type of a device: `{:there, path}` when a person has made one already, `:new` when they can, or
  `nil`.
  """
  @spec type_panel(FileOwner.t(), Editor.t(), GenServer.server()) ::
          {:there, path :: String.t()} | :new | nil
  def type_panel(%{type: type} = owner, %{types: types}, files) do
    there = for %{id: ^type, files: own} <- types, path <- own, Source.panel?(path), do: path

    cond do
      there != [] -> {:there, hd(there)}
      offers?(owner, "type-panel", files) -> :new
      true -> nil
    end
  end

  @doc "What the page of a new file is about, when it starts on the page of this owner."
  @spec owner(FileOwner.t(), OpenFile.t(), Editor.t()) :: FileOwner.t()
  def owner(%{name: room}, %{what: {new, _place, _name}}, _all) do
    kind = if new == :camera, do: :device, else: new
    %FileOwner{name: name(new), room: room, kind: kind, files: []}
  end

  def owner(_device, %{what: {:type_panel, type}, path: path}, all) do
    owner = FileOwner.of_type(all, type)
    %{owner | files: owner.files ++ [path]}
  end

  def owner(owner, %{path: path}, _all), do: %{owner | files: owner.files ++ [path]}

  defp what(%{kind: :type, id: id}, "panel"), do: {:type_panel, id}
  defp what(%{kind: kind, id: id}, "panel") when kind != nil, do: {:panel, id}
  defp what(%{type: type}, "type-panel") when type != nil, do: {:type_panel, type}
  defp what(%{kind: :room, id: id}, "group"), do: {:group, id, ""}
  defp what(%{kind: :room, id: id}, "activity"), do: {:activity, id, ""}
  defp what(%{kind: :room, id: id}, "camera"), do: {:camera, id, ""}
  defp what(_owner, _word), do: nil

  defp offers?(owner, word, files), do: example(what(owner, word), files) != nil

  # The new file and the text that it starts with. A group and an activity get their name from the person. A camera has one from
  # Home Assistant, and the person can give it another one.
  defp example(nil, _files), do: nil

  defp example({kind, place, _name} = what, files) do
    case Editor.example({kind, place}, files) do
      nil -> nil
      {name, text} -> {{kind, place, name}, text}
      text -> {what, text}
    end
  end

  defp example(panel, files) do
    text = Editor.example(panel, files)
    text && {panel, text}
  end

  # The path comes from the name, and a person can still change that.
  defp path({_kind, _place, _name}, _files), do: nil

  defp path(panel, files) do
    {:ok, path} = Editor.path(panel, files)
    path
  end
end
