defmodule Orac.Files.Folder do
  @moduledoc """
  The folder on the disk with the files of a house.

  Orac reads every file of its own there, and no other one. A folder can be a link to another place. What nobody can read
  keeps its place in the answer, with the reason, so `Orac.Files` has a message for it.

  It also writes there, and only files of its own. A new text is there as a whole, or the old one stays, also when the
  power goes. When `keep_names/2` is done, it is the new one. Orac writes over no text that it does not know: `change/4` and
  `delete/3` take the mark of the text for which the change is, eg the one that a person has read on a page.
  """

  import Bitwise

  alias Orac.Files.Source
  alias Orac.NamesOnDisk

  # No file of Orac lies so deep. So a link that leads back to its own folder has an end.
  @levels 6

  # In bytes. A file of a person is much shorter.
  @longest 100_000

  @typedoc "Stands for one text of a file. Another text has another mark."
  @type mark :: String.t()

  @typedoc """
  Why nothing has changed on the disk:

  - `:changed`: the file has another text by now, or it is gone.
  - `:exists`: there is a file with this name already.
  - `:read_only`: Orac may not write there.
  - `:outside`: the path leads out of the folder, it is no file of Orac, or the file to move is a link.
  - Any other reason of the disk, eg `:enospc` when it is full.
  """
  @type trouble :: :changed | :exists | :read_only | :outside | File.posix()

  @doc "Every file of Orac in this folder, by its path there."
  @spec read(Path.t()) :: {:ok, Orac.Files.files()} | {:error, File.posix()}
  def read(folder) do
    with {:ok, names} <- names(folder),
         do: {:ok, names |> Enum.flat_map(&look(folder, &1, @levels)) |> Map.new()}
  end

  @doc "The text of one file of `read/1`, by its path there."
  @spec read(Path.t(), path :: String.t()) ::
          {:ok, text :: binary()} | {:error, :outside | File.posix()}
  def read(folder, path) do
    with :ok <- allowed(path) do
      case look(folder, path, 1) do
        [{^path, {:error, reason}}] -> {:error, reason}
        [{^path, text}] -> {:ok, text}
        [] -> {:error, :enoent}
      end
    end
  end

  defp look(folder, path, levels) do
    case File.stat(Path.join(folder, path)) do
      {:ok, %{type: :directory}} -> inside(folder, path, levels - 1)
      {:ok, %{type: :regular, size: size}} -> file(folder, path, size)
      {:ok, _no_file} -> []
      {:error, reason} -> [{path, {:error, reason}}]
    end
  end

  defp inside(_folder, _path, 0), do: []

  defp inside(folder, path, levels) do
    case names(Path.join(folder, path)) do
      {:ok, names} -> Enum.flat_map(names, &look(folder, Path.join(path, &1), levels))
      {:error, reason} -> [{path, {:error, reason}}]
    end
  end

  defp file(folder, path, size) do
    cond do
      not Source.ours?(path) -> []
      size > @longest -> [{path, {:error, :efbig}}]
      true -> [{path, text(Path.join(folder, path))}]
    end
  end

  defp text(file) do
    with {:ok, text} <- File.read(file), do: text
  end

  @doc """
  Whether Orac may write into this folder, or into the nearest one around it while it is not there yet. Each file can still
  have another answer.
  """
  @spec writable?(Path.t()) :: boolean()
  def writable?(folder) do
    case File.stat(folder) do
      {:ok, %{access: access}} -> access in [:write, :read_write]
      {:error, :enoent} -> writable?(Path.dirname(folder))
      {:error, _reason} -> false
    end
  end

  @doc "Whether nothing is in this folder, or it is not there. A file whose name begins with a dot does not count."
  @spec empty?(Path.t()) :: boolean()
  def empty?(folder), do: names(folder) in [{:ok, []}, {:error, :enoent}]

  @doc "The mark of a text."
  @spec mark(String.t()) :: mark()
  def mark(text), do: :sha256 |> :crypto.hash(text) |> Base.url_encode64(padding: false)

  @doc """
  Writes a new file, with each folder that it needs.

  The file and the folders get the owner of the folder around them. On Docker, Orac is root, and a person who is not could
  not change such a file.
  """
  @spec create(Path.t(), path :: String.t(), text :: String.t()) :: :ok | {:error, trouble()}
  def create(folder, path, text) do
    file = Path.join(folder, path)
    around = Path.dirname(file)

    answer(
      with :ok <- allowed(path),
           :ok <- make(around),
           {:ok, owner} <- File.stat(around),
           do: with_draft(file, text, owner, &put(&1, file))
    )
  end

  @doc "Looks whether a file still has the text of this mark."
  @spec unchanged(Path.t(), path :: String.t(), mark()) :: :ok | {:error, trouble()}
  def unchanged(folder, path, mark),
    do: answer(with :ok <- allowed(path), do: folder |> Path.join(path) |> unchanged(mark))

  @doc """
  Writes another text into a file, if the old one still has this mark. The file keeps its rights. When Orac is root, as on
  Docker, it keeps its owner too.
  """
  @spec change(Path.t(), path :: String.t(), text :: String.t(), mark()) ::
          :ok | {:error, trouble()}
  def change(folder, path, text, mark) do
    file = folder |> Path.join(path) |> behind_links()

    answer(
      with :ok <- allowed(path),
           :ok <- unchanged(file, mark),
           {:ok, before} <- File.stat(file) do
        with_draft(file, text, before, fn draft ->
          # On a slow disk, the draft can take a while, and a person can save the file in that time.
          with :ok <- File.chmod(draft, before.mode &&& 0o7777),
               :ok <- unchanged(file, mark),
               do: File.rename(draft, file)
        end)
      end
    )
  end

  @doc "Deletes a file, if its text still has this mark."
  @spec delete(Path.t(), path :: String.t(), mark()) :: :ok | {:error, trouble()}
  def delete(folder, path, mark) do
    file = Path.join(folder, path)
    answer(with :ok <- allowed(path), :ok <- unchanged(file, mark), do: File.rm(file))
  end

  @doc "Gives a file another place, with each folder that it needs there. A file that is a link stays where it is."
  @spec move(Path.t(), from :: String.t(), to :: String.t()) :: :ok | {:error, trouble()}
  def move(folder, from, to) do
    [old, new] = Enum.map([from, to], &Path.join(folder, &1))

    answer(
      with :ok <- allowed(from),
           :ok <- allowed(to),
           :ok <- no_link(old),
           :ok <- make(Path.dirname(new)),
           do: put(old, new)
    )
  end

  @doc """
  Waits until the names of these files are on the disk, as `Orac.NamesOnDisk` says. After many changes, one call for all of them is
  enough. The files are right also when the disk refuses this.
  """
  @spec keep_names(Path.t(), [path :: String.t()]) :: :ok | {:error, File.posix()}
  def keep_names(folder, paths) do
    places = for path <- paths, place <- places(folder, path), uniq: true, do: place
    places |> Enum.map(&NamesOnDisk.keep/1) |> Enum.find(:ok, &(&1 != :ok))
  end

  # The name of a new folder stands in the one around it. And a file that is a link has its text in another folder.
  defp places(folder, path) do
    inside = path |> Path.dirname() |> Path.split() |> Enum.scan(&Path.join(&2, &1))
    file = folder |> Path.join(path) |> behind_links()
    [folder | Enum.map(inside, &Path.join(folder, &1))] ++ [Path.dirname(file)]
  end

  # A page or a name can hold anything, so each path comes by here.
  defp allowed(path) do
    parts = String.split(path, "/")

    if String.printable?(path) and Source.ours?(path) and
         not Enum.any?(parts, &(&1 == "" or Source.hidden?(&1))),
       do: :ok,
       else: {:error, :outside}
  end

  # The way that a link says can lead nowhere from another folder.
  defp no_link(file),
    do: if(match?({:ok, _place}, File.read_link(file)), do: {:error, :outside}, else: :ok)

  defp unchanged(file, mark) do
    case File.read(file) do
      {:ok, text} -> if mark(text) == mark, do: :ok, else: {:error, :changed}
      {:error, :enoent} -> {:error, :changed}
      {:error, reason} -> {:error, reason}
    end
  end

  # Nobody could read it again.
  defp with_draft(_file, text, _owner, _finish) when byte_size(text) > @longest,
    do: {:error, :efbig}

  # The text is whole and on the disk before the file gets its name. Nobody reads a file whose name begins with a dot.
  defp with_draft(file, text, owner, finish) do
    draft = Path.join(Path.dirname(file), "." <> Path.basename(file) <> ".new")

    written =
      with :ok <- File.write(draft, text, [:sync]) do
        give(draft, owner)
        finish.(draft)
      end

    # After `File.rename/2` it is gone already.
    File.rm(draft)
    written
  end

  # A second name for a file fails where there is one with this name, and `File.rename/2` would write over that one. Some
  # network drives know no second names.
  defp put(old, new) do
    case File.ln(old, new) do
      :ok -> leave(old, new)
      {:error, reason} when reason in [:eexist, :enoent] -> {:error, reason}
      {:error, _no_second_name} -> put_without_link(old, new)
    end
  end

  # With both names, the house would have the thing twice.
  defp leave(old, new) do
    with {:error, reason} <- File.rm(old) do
      File.rm(new)
      {:error, reason}
    end
  end

  defp put_without_link(old, new),
    do: if(File.exists?(new), do: {:error, :eexist}, else: File.rename(old, new))

  # A file can be a link to another place. The link then stays, and the text goes to that place.
  defp behind_links(file, links \\ @levels)
  defp behind_links(file, 0), do: file

  defp behind_links(file, links) do
    case File.read_link(file) do
      {:ok, place} -> place |> Path.expand(Path.dirname(file)) |> behind_links(links - 1)
      {:error, _no_link} -> file
    end
  end

  defp make(folder) do
    if File.dir?(folder) do
      :ok
    else
      around = Path.dirname(folder)

      with :ok <- make(around), {:ok, owner} <- File.stat(around), :ok <- File.mkdir(folder) do
        give(folder, owner)
        :ok
      end
    end
  end

  # Only root can give a file to somebody else. What another user writes stays their own, so an error here is none.
  defp give(file, owner) do
    File.chown(file, owner.uid)
    File.chgrp(file, owner.gid)
  end

  defp answer({:error, :eexist}), do: {:error, :exists}

  defp answer({:error, reason}) when reason in [:erofs, :eacces, :eperm],
    do: {:error, :read_only}

  defp answer(answer), do: answer

  # A name with other letters than UTF-8 comes as it is, so that a person hears of that file too.
  defp names(folder) do
    with {:ok, names} <- :file.list_dir_all(folder) do
      {:ok,
       for(name <- names, name = IO.chardata_to_string(name), not Source.hidden?(name), do: name)}
    end
  end
end
