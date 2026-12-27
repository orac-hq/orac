defmodule Orac.TestFiles do
  @moduledoc """
  The files of a house with a server of their own, for a test that changes them. Its clock goes on only when the test says so
  (`Orac.TestClock`).
  """

  import ExUnit.Callbacks, only: [start_supervised!: 1]
  import Orac.TestInventory, only: [inventory: 3]

  alias Orac.Files.{Folder, Server}
  alias Orac.TestClock

  @doc "Starts a server for the files in this folder, and gives its name. With `memory:`, the files follow Home Assistant."
  def start(folder, options \\ []) do
    name = Module.concat(__MODULE__, "Files#{System.unique_integer([:positive])}")
    more = [folder: folder, name: name, clock: TestClock.new(:files)]
    start_supervised!({Server, more ++ options})
    name
  end

  @doc """
  Says what Home Assistant has: these areas, each with its id, and these things. `removed` has the ids of the areas and the entity IDs
  that somebody has removed there.
  """
  def hear(files, areas, things, removed \\ []) do
    names = for %{name: name} = thing <- things, into: %{}, do: {thing.entity, name}
    :ok = Server.hear(files, {:names, names})
    :ok = Server.hear(files, {:inventory, inventory(areas, things, removed)})
    Server.houses(files)
  end

  @doc "Lets the time pass in which a change in the folder counts."
  def pass(files), do: TestClock.pass(:files, files, 2_200, fn -> Server.houses(files) end)

  @doc "Every file that is in the folder now, with its text."
  def on_the_disk(folder) do
    {:ok, files} = Folder.read(folder)
    files
  end
end
