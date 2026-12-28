defmodule Orac.Files.Step do
  @moduledoc """
  One change of the files of a house, as Orac makes it on the disk.

  A step is only data, so nothing happens while somebody plans one. `Orac.Files.Follow` plans the steps that Orac takes by
  itself, and `Orac.Editor` those of a person. Only `Orac.Files.Server` takes them to the disk, with `take/2`. `files/2` says
  what the files are after a step, with no look at the disk. With it, `Orac.Files.Follow` plans one step after the other, and
  the editor shows what a text would do before anybody saves it.

  A step that changes or deletes a file has the mark of the old text (`Orac.Files.Folder.mark/1`). If somebody has changed the
  file meanwhile, the step does nothing. For several steps of a person, the server first asks `unchanged/2` for each one, and
  takes none of them when one would fail there.
  """

  alias Orac.Files
  alias Orac.Files.Folder

  @typedoc "A new file, another text, a file that goes away, or another place for one. A mark is that of the old text."
  @type t ::
          {:create, path :: String.t(), text :: String.t()}
          | {:change, path :: String.t(), text :: String.t(), Folder.mark()}
          | {:delete, path :: String.t(), Folder.mark()}
          | {:move, from :: String.t(), to :: String.t()}

  @type answer :: :ok | {:error, Folder.trouble()}

  @typedoc "Why a change of a person did not work: a word that a page knows, or a sentence for the person."
  @type trouble :: :changed | :exists | :read_only | String.t()

  @doc "Makes the change in this folder."
  @spec take(t(), folder :: Path.t()) :: answer()
  def take({:create, path, text}, folder), do: Folder.create(folder, path, text)
  def take({:change, path, text, mark}, folder), do: Folder.change(folder, path, text, mark)
  def take({:delete, path, mark}, folder), do: Folder.delete(folder, path, mark)
  def take({:move, from, to}, folder), do: Folder.move(folder, from, to)

  @doc "Looks whether the file still has the text that the change is for. A new file and a new place are for no text."
  @spec unchanged(t(), folder :: Path.t()) :: answer()
  def unchanged({:change, path, _text, mark}, folder), do: Folder.unchanged(folder, path, mark)
  def unchanged({:delete, path, mark}, folder), do: Folder.unchanged(folder, path, mark)
  def unchanged(_for_no_text, _folder), do: :ok

  @doc "The files that the change is about. One that moves has two paths."
  @spec paths(t()) :: [path :: String.t()]
  def paths({:move, from, to}), do: [from, to]
  def paths(step), do: [elem(step, 1)]

  @doc "The files when the change is made."
  @spec files(t(), Files.files()) :: Files.files()
  def files({:create, path, text}, files), do: Map.put(files, path, text)
  def files({:change, path, text, _mark}, files), do: Map.put(files, path, text)
  def files({:delete, path, _mark}, files), do: Map.delete(files, path)

  def files({:move, from, to}, files) do
    {moved, others} = Map.split(files, [from])
    for {_from, text} <- moved, into: others, do: {to, text}
  end

  @doc "What Orac did, or why it did not, for the log."
  @spec words(t(), answer()) :: String.t()
  def words(step, :ok), do: "Orac " <> did(step)

  def words({:create, path, _text}, {:error, reason}) when reason not in [:exists, :outside],
    do: "Orac cannot write the new file #{path}: #{why(reason)}"

  def words(step, {:error, reason}),
    do: "Orac left #{elem(step, 1)} as it is: #{why(reason)}"

  defp did({:create, path, _text}), do: "wrote the new file #{path}"
  defp did({:change, path, _text, _mark}), do: "wrote #{path}"
  defp did({:delete, path, _mark}), do: "deleted #{path}"
  defp did({:move, from, to}), do: "moved #{from} to #{to}"

  @doc "The same reason for the person who wanted the change."
  @spec trouble(Folder.trouble()) :: trouble()
  def trouble(reason) when reason in [:changed, :exists, :read_only], do: reason
  def trouble(reason), do: "Orac cannot write this file: #{why(reason)}."

  @doc "Why something did not work with a file, in words that follow a colon."
  @spec why(Folder.trouble()) :: String.t()
  def why(:changed), do: "somebody has changed it meanwhile"
  def why(:exists), do: "there is a file with this name already"
  def why(:read_only), do: "it may not write there"
  def why(:outside), do: "this is no place for a file of Orac"
  def why(reason), do: to_string(:file.format_error(reason))
end
