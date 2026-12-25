defmodule Orac.PrivateFile do
  @moduledoc "A file with a secret in it. Only the user of this Orac can read it."

  @doc """
  The file belongs to its user alone before the secret is in it. It gets its name when it is whole and on the disk, so a
  power cut leaves no empty file. And when this function is done, the name is on the disk too. So after a power cut, the new
  text is there, and not the one of before.
  """
  @spec write!(Path.t(), iodata()) :: :ok
  def write!(file, secret) do
    draft = file <> ".new"
    folder = Path.dirname(file)

    File.mkdir_p!(folder)
    File.write!(draft, "")
    File.chmod!(draft, 0o600)
    File.write!(draft, secret, [:sync])
    File.rename!(draft, file)
    keep_names!(folder)
  end

  # The names of files stand in their folder. By itself, the computer can write them down half a minute later.
  defp keep_names!(folder) do
    with {:ok, written} <- File.open(folder, [:read, :raw, :directory], &:file.sync/1),
         :ok <- written do
      :ok
    else
      # Some network drives do not know this.
      {:error, reason} when reason in [:einval, :enotsup] -> :ok
      {:error, reason} -> raise File.Error, reason: reason, action: "write to", path: folder
    end
  end
end
