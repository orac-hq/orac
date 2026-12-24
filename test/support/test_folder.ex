defmodule Orac.TestFolder do
  @moduledoc "The folder with the files of a house, for a test that writes them as a person does."

  @doc "Writes these files, each by its path in the folder."
  def write(folder, files), do: for({path, text} <- files, do: write(folder, path, text))

  @doc "Writes one file, and the folders that it needs."
  def write(folder, path, text) do
    file = Path.join(folder, path)
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, text)
  end
end
