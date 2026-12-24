defmodule Orac.Files.Folder do
  @moduledoc """
  The folder on the disk with the files of a house.

  Orac reads every file of its own there, and no other one. A folder can be a link to another place. What nobody can read
  keeps its place in the answer, with the reason, so `Orac.Files` has a message for it.
  """

  alias Orac.Files.Source

  # No file of Orac lies so deep. So a link that leads back to its own folder has an end.
  @levels 6

  # In bytes. A file of a person is much shorter.
  @longest 100_000

  @doc "Every file of Orac in this folder, by its path there."
  @spec read(Path.t()) :: {:ok, Orac.Files.files()} | {:error, File.posix()}
  def read(folder) do
    with {:ok, names} <- names(folder),
         do: {:ok, names |> Enum.flat_map(&look(folder, &1, @levels)) |> Map.new()}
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

  # A name with other letters than UTF-8 comes as it is, so that a person hears of that file too.
  defp names(folder) do
    with {:ok, names} <- :file.list_dir_all(folder) do
      {:ok,
       for(name <- names, name = IO.chardata_to_string(name), not Source.hidden?(name), do: name)}
    end
  end
end
