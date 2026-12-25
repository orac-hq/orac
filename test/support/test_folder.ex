defmodule Orac.TestFolder do
  @moduledoc "The folder with the files of a house, for a test that writes them as a person does."

  import ExUnit.Callbacks, only: [on_exit: 1]

  @doc "Writes these files, each by its path in the folder."
  def write(folder, files), do: for({path, text} <- files, do: write(folder, path, text))

  @doc "Writes one file, and the folders that it needs."
  def write(folder, path, text) do
    file = Path.join(folder, path)
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, text)
  end

  @doc """
  What the disk says of this file: it stays the same as long as nobody writes to it. The time when somebody read it last is
  not in it, because each start of Orac reads the files.
  """
  def stat(folder, path), do: %{File.stat!(Path.join(folder, path)) | atime: nil}

  @doc "Nobody can write into this folder until the test is over."
  def read_only(folder) do
    File.chmod!(folder, 0o500)
    on_exit(fn -> File.chmod!(folder, 0o700) end)
  end
end
