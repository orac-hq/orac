defmodule Orac.Files.Standard do
  @moduledoc """
  The types that come with Orac, as files.

  They are the files in `priv/types/`, and the program has them inside. So nothing in the folder of a house can break them.
  """

  alias Orac.Files.Source

  @folder Path.expand("../../../priv/types", __DIR__)
  @paths Path.wildcard(@folder <> "/*")
  for path <- @paths, do: @external_resource(path)
  @files Map.new(@paths, &{"meta/types/" <> Path.basename(&1), File.read!(&1)})

  @doc "The text of each file, by the path that a person's own file of this type has."
  @spec files() :: %{(path :: String.t()) => String.t()}
  def files, do: @files

  @doc "The same files, as `Orac.Files.Source` reads them."
  @spec sources() :: [Source.t()]
  def sources do
    {sources, [], []} = Source.all(files())
    sources
  end

  # A new file changes none of those that are here, so the compiler would not see it.
  @doc false
  def __mix_recompile__?, do: Path.wildcard(@folder <> "/*") != @paths
end
