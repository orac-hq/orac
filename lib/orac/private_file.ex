defmodule Orac.PrivateFile do
  @moduledoc "A file with a secret in it. Only the user of this Orac can read it."

  @doc """
  The file belongs to its user alone before the secret is in it. It gets its name when it is whole and on the disk, so a
  power cut leaves no empty file.
  """
  @spec write!(Path.t(), iodata()) :: :ok
  def write!(file, secret) do
    draft = file <> ".new"

    File.mkdir_p!(Path.dirname(file))
    File.write!(draft, "")
    File.chmod!(draft, 0o600)
    File.write!(draft, secret, [:sync])
    File.rename!(draft, file)
  end
end
