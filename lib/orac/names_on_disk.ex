defmodule Orac.NamesOnDisk do
  @moduledoc """
  Makes a new or a changed file safe from a power cut.

  The names of files stand in their folder, and the computer can write them to the disk half a minute later than the files.
  After a power cut in that time, a new file is not there, and a changed one has its text of before. So who writes a file
  calls `keep/1` after it.
  """

  @doc "Waits until the names in this folder are on the disk."
  @spec keep(folder :: Path.t()) :: :ok | {:error, File.posix()}
  def keep(folder) do
    with {:ok, written} <- File.open(folder, [:read, :raw, :directory], &:file.sync/1),
         :ok <- written do
      :ok
    else
      # Some network drives do not know this.
      {:error, reason} when reason in [:einval, :enotsup] -> :ok
      {:error, reason} -> {:error, reason}
    end
  end
end
