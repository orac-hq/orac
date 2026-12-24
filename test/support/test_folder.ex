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

  @doc "Nobody can write into this folder until the test is over."
  def read_only(folder) do
    File.chmod!(folder, 0o500)
    on_exit(fn -> File.chmod!(folder, 0o700) end)
  end
end
