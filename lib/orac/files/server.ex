defmodule Orac.Files.Server do
  @moduledoc """
  Looks at the files of the house every 2 seconds. So a change counts soon after a person saves it.

  A program can save a file in two steps, and a copy of many files takes a moment. So a change counts only when two looks
  in a row see the same. When nobody can read the folder any more, eg because a network drive is away, the house stays as
  it was.

  A process that called `subscribe/1` gets `{:files, houses}` each time the houses change. With the names of Home Assistant
  (`hear_names/2`), a thing can have its name from there, and a line with an entity that is not there is a mistake.

  The log has each mistake once.
  """

  use GenServer

  require Logger

  alias Orac.Files
  alias Orac.Files.{Entities, Folder, Mistake, Place}

  # In milliseconds.
  @timing %{look: 2_000, look_again: 200}

  defstruct [
    :folder,
    :topic,
    :timing,
    :clock,
    :names,
    :trouble,
    files: %{},
    seen: %{},
    houses: [],
    mistakes: []
  ]

  @doc """
  Starts to look.

  - `:folder`: where the files are. It can be empty, or not there yet.
  - `:name`: the name of the process.
  - `:timing`: other values for the times, in milliseconds.
  - `:clock`: a function that sends a message to this process after a time, in milliseconds. A test gives one of its own.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    opts = Keyword.put_new(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: opts[:name])
  end

  @doc "The houses that the files describe now."
  @spec houses(GenServer.server()) :: [Place.t()]
  def houses(server \\ __MODULE__), do: GenServer.call(server, :houses)

  @doc "Every mistake that is in the files now."
  @spec mistakes(GenServer.server()) :: [Mistake.t()]
  def mistakes(server \\ __MODULE__), do: GenServer.call(server, :mistakes)

  @doc "Sends the calling process `{:files, houses}` each time the houses change."
  @spec subscribe(GenServer.name()) :: :ok | {:error, term()}
  def subscribe(name \\ __MODULE__), do: Phoenix.PubSub.subscribe(Orac.PubSub, topic(name))

  @doc "Takes in every entity that Home Assistant has, each with its name."
  @spec hear_names(GenServer.server(), Entities.names()) :: :ok
  def hear_names(server \\ __MODULE__, names), do: GenServer.cast(server, {:names, names})

  defp topic(name), do: "files:#{inspect(name)}"

  @impl true
  def init(opts) do
    state = %__MODULE__{
      folder: Keyword.fetch!(opts, :folder),
      topic: topic(opts[:name]),
      timing: Map.merge(@timing, Map.new(opts[:timing] || [])),
      clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2))
    }

    # What is there at the start counts at once.
    case Folder.read(state.folder) do
      {:ok, files} ->
        {:ok, state |> take(files) |> later(:look)}

      {:error, :enoent} ->
        Logger.info("The files of the house go into #{state.folder}. There is no such folder yet")
        {:ok, later(state, :look)}

      error ->
        {:ok, look(state, error)}
    end
  end

  @impl true
  def handle_call(:houses, _from, state), do: {:reply, state.houses, state}
  def handle_call(:mistakes, _from, state), do: {:reply, state.mistakes, state}

  @impl true
  def handle_cast({:names, names}, %{names: names} = state), do: {:noreply, state}
  def handle_cast({:names, names}, state), do: {:noreply, read(%{state | names: names})}

  @impl true
  def handle_info(:look, state), do: {:noreply, look(state, Folder.read(state.folder))}

  defp look(%{files: files} = state, {:ok, files}),
    do: later(%{state | seen: files, trouble: nil}, :look)

  defp look(%{seen: files} = state, {:ok, files}), do: state |> take(files) |> later(:look)
  defp look(state, {:ok, files}), do: later(%{state | seen: files, trouble: nil}, :look_again)

  # Nobody has written a file yet.
  defp look(%{files: files} = state, {:error, :enoent}) when files == %{}, do: later(state, :look)
  defp look(%{trouble: reason} = state, {:error, reason}), do: later(state, :look)

  defp look(state, {:error, reason}) do
    Logger.warning(
      "Nobody can read the files of the house in #{state.folder}: #{:file.format_error(reason)}"
    )

    later(%{state | trouble: reason}, :look)
  end

  defp later(state, time) do
    state.clock.(:look, Map.fetch!(state.timing, time))
    state
  end

  defp take(state, files) do
    state = read(%{state | files: files, seen: files, trouble: nil})

    Logger.info(
      "The files of the house are in #{state.folder}. Files: #{map_size(files)}, mistakes: #{length(state.mistakes)}"
    )

    state
  end

  # What the files say now. A process that starts again tells it too, because nobody knows what the one before it said.
  defp read(state) do
    {houses, mistakes} = Files.read(state.files, state.names)
    for mistake <- mistakes -- state.mistakes, do: Logger.warning(Mistake.message(mistake))

    if houses != state.houses,
      do: :ok = Phoenix.PubSub.broadcast(Orac.PubSub, state.topic, {:files, houses})

    %{state | houses: houses, mistakes: mistakes}
  end
end
