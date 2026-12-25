defmodule OracWeb.FileOwner do
  @moduledoc """
  What a file belongs to, with the names that a person knows: a thing in its room, a room, the whole house, or a type. A file in
  a wrong folder belongs to nothing. So it has its own name, and in the place of a room the name of its folder.
  """

  alias Orac.Editor
  alias Orac.Files.Overview
  alias Orac.House.Preview

  @enforce_keys [:name, :files]
  defstruct [:id, :name, :room, :kind, :type, :place, :show_it, :files]

  @typedoc """
  `files` has all files of the same owner. `type`, `place` and `show_it` are as `Orac.Files.Overview` has them for a thing. A
  room is `:hidden`, or its place is `nil`.
  """
  @type t :: %__MODULE__{
          id: String.t() | nil,
          name: String.t(),
          room: String.t() | nil,
          kind: :device | :group | :activity | :room | :type | nil,
          type: String.t() | nil,
          place: atom(),
          show_it: Overview.change() | nil,
          files: [path :: String.t()]
        }

  @doc "What the file with this path belongs to. The id of a room or of the house gives that, also when it has no file."
  @spec of(Editor.t(), path :: String.t()) :: t()
  def of(%{places: places, types: types}, path) do
    owners =
      Enum.flat_map(places, &[room(&1) | things(&1)]) ++ for(type <- types, do: type(type))

    Enum.find(owners, alone(path), &(path in &1.files or (&1.kind == :room and &1.id == path)))
  end

  @doc "The type with this id, also when no person has a file for it."
  @spec of_type(Editor.t(), type :: String.t()) :: t()
  def of_type(%{types: types}, id),
    do: types |> Enum.find(%{id: id, files: []}, &(&1.id == id)) |> type()

  defp room(room) do
    place = if room.show_it, do: :hidden
    struct(__MODULE__, Map.merge(room, %{kind: :room, place: place}))
  end

  defp things(%{name: room, things: things}),
    do: for(thing <- things, do: struct(__MODULE__, Map.put(thing, :room, room)))

  defp type(%{id: id, files: files}),
    do: %__MODULE__{id: id, name: id, kind: :type, files: files}

  defp alone(path),
    do: %__MODULE__{name: Path.basename(path), room: Path.dirname(path), files: [path]}

  @doc """
  Whether a person finds it on no page of the house, and no mistake says why. `shows` is what the text of its file makes now, as
  `Orac.Editor.check/5` says. A person can have taken out the line that hides the thing.
  """
  @spec on_no_page?(t(), shows :: Preview.shown() | nil) :: boolean()
  def on_no_page?(%{place: :no_page}, _shows), do: true
  def on_no_page?(%{place: place}, shows), do: place in [:hidden, :unused] and shows == nil
end
