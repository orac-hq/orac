defmodule Orac.Files.Memory do
  @moduledoc """
  What Orac remembers from the last time that it brought the files and Home Assistant together.

  So it can tell a change in Home Assistant from one that a person made in the files, also when it was off meanwhile. And it
  knows which files are its own: it wrote them by itself, and nobody has changed them since.

  - `own`: the mark of each file that Orac wrote by itself, by its path. A file with another text by now belongs to a person,
    and so does each one that a person has made on the page Files.
  - `rooms`: the id of the room that each area was, by the id of the area.
  - `things`: each thing that a file of a device names, by its id in Home Assistant. `entity` is its entity ID as the file has
    it, and `area` is the last one that it was in.

  Orac keeps this in `files.json`, with its own data and not with the files of the house, and nobody has to save it. Without
  it, each file belongs to a person, and Orac follows from then on.
  """

  alias Orac.Files.{Folder, Step}
  alias Orac.PrivateFile

  defstruct own: %{}, rooms: %{}, things: %{}

  @type thing :: %{entity: String.t(), area: String.t() | nil}

  @type t :: %__MODULE__{
          own: %{(path :: String.t()) => Folder.mark()},
          rooms: %{(area_id :: String.t()) => room_id :: String.t()},
          things: %{(id :: String.t()) => thing()}
        }

  @doc "Whether Orac wrote this file, and nobody has changed it since."
  @spec own?(t(), path :: String.t(), text :: String.t()) :: boolean()
  def own?(memory, path, text), do: memory.own[path] == Folder.mark(text)

  @doc "The same after a step of Orac itself."
  @spec after_step(Step.t(), t()) :: t()
  def after_step({:create, path, text}, memory), do: put_in(memory.own[path], Folder.mark(text))

  def after_step({:change, path, text, _mark}, memory),
    do: put_in(memory.own[path], Folder.mark(text))

  def after_step({:delete, path, _mark}, memory),
    do: %{memory | own: Map.delete(memory.own, path)}

  # The file of a person stays theirs.
  def after_step({:move, from, to}, memory) do
    {moved, others} = Map.split(memory.own, [from])
    %{memory | own: for({_from, mark} <- moved, into: others, do: {to, mark})}
  end

  @doc "Reads the file. One that is not there yet, or that nobody can read, is an empty memory. A wrong thing takes away only itself."
  @spec read(Path.t()) :: t()
  def read(file) do
    PrivateFile.read(
      file,
      &memory/1,
      %__MODULE__{},
      {"what it remembers of the files of the house", "each of them belongs to a person now"}
    )
  end

  defp memory(text) do
    case Jason.decode(text) do
      {:ok, %{"own" => %{} = own, "rooms" => %{} = rooms, "things" => %{} = entries}} ->
        things =
          for {id, %{"entity" => entity, "area" => area}} <- entries,
              into: %{},
              do: {id, %{entity: entity, area: area}}

        memory = %__MODULE__{own: own, rooms: rooms, things: things}
        {:ok, memory, map_size(entries) - map_size(things)}

      _another_text ->
        :error
    end
  end

  @doc "Writes the file. On a disk that takes nothing, Orac remembers until it stops."
  @spec write(t(), Path.t()) :: :ok | :error
  def write(memory, file) do
    PrivateFile.write(
      file,
      memory |> Map.from_struct() |> Jason.encode!(),
      "Orac cannot write down what it remembers of the files of the house, so a new start forgets it."
    )
  end
end
