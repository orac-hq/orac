defmodule Orac.Files.Server do
  @moduledoc """
  Looks at the files of the house every 2 seconds. So a change counts soon after a person saves it.

  A program can save a file in two steps, and a copy of many files takes a moment. So a change counts only when two looks
  in a row see the same. When nobody can read the folder any more, eg because a network drive is away, the house stays as
  it was.

  This process is also the only one that writes there, with `write/2`. What Orac writes counts at once.

  A process that called `subscribe/1` gets `{:files, houses}` each time the houses change. This one also takes in what Home
  Assistant has (`hear/2`). Then a thing can have its name from there, and a line with an entity or an area that is not
  there is a mistake.

  The log has each mistake once.
  """

  use GenServer

  require Logger

  alias Orac.{Files, HomeAssistant}
  alias Orac.Files.{Folder, Mistake, Place}

  # In milliseconds.
  @timing %{look: 2_000, look_again: 200}

  @typedoc "One change of the folder, as the functions of `Orac.Files.Folder` take it."
  @type step ::
          {:create, path :: String.t(), text :: String.t()}
          | {:change, path :: String.t(), text :: String.t(), Folder.mark()}
          | {:delete, path :: String.t(), Folder.mark()}
          | {:move, from :: String.t(), to :: String.t()}

  defstruct [
    :folder,
    :topic,
    :timing,
    :clock,
    :names,
    :areas,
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

  @doc "Takes in the names or the inventory of Home Assistant, as `Orac.HomeAssistant` tells of them."
  @spec hear(GenServer.server(), HomeAssistant.event()) :: :ok
  def hear(server \\ __MODULE__, {about, _what} = event) when about in [:names, :inventory],
    do: GenServer.cast(server, event)

  @doc """
  Changes the folder, one step after the other, and says what became of each. A step that does not work stops no other one.
  The houses and the mistakes are the new ones when the answer comes.
  """
  @spec write(GenServer.server(), [step()]) :: [:ok | {:error, Folder.trouble()}]
  def write(server \\ __MODULE__, steps), do: GenServer.call(server, {:write, steps}, :infinity)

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

  def handle_call({:write, steps}, _from, state) do
    {answers, files} = Enum.map_reduce(steps, state.files, &step(&1, &2, state.folder))
    {:reply, answers, if(files == state.files, do: state, else: take(state, files))}
  end

  @impl true
  def handle_cast({:names, names}, %{names: names} = state), do: {:noreply, state}
  def handle_cast({:names, names}, state), do: {:noreply, read(%{state | names: names})}
  def handle_cast({:inventory, %{areas: areas}}, %{areas: areas} = state), do: {:noreply, state}

  def handle_cast({:inventory, %{areas: areas}}, state),
    do: {:noreply, read(%{state | areas: areas})}

  @impl true
  def handle_info(:look, state), do: {:noreply, look(state, Folder.read(state.folder))}

  # What a person saves at the same moment is not in `files` yet, so it still needs its two looks.
  defp step(step, files, folder) do
    case on_the_disk(step, folder) do
      :ok ->
        Logger.info("Orac #{did(step)}")
        {:ok, after_it(step, files)}

      {:error, reason} = error ->
        Logger.warning("Orac left #{elem(step, 1)} as it is: #{why(reason)}")
        {error, files}
    end
  end

  defp did({:create, path, _text}), do: "wrote the new file #{path}"
  defp did({:change, path, _text, _mark}), do: "wrote #{path}"
  defp did({:delete, path, _mark}), do: "deleted #{path}"
  defp did({:move, from, to}), do: "moved #{from} to #{to}"

  defp why(:changed), do: "somebody has changed it meanwhile"
  defp why(:exists), do: "there is a file with this name already"
  defp why(:read_only), do: "it may not write there"
  defp why(:outside), do: "this is no place for a file of Orac"
  defp why(reason), do: :file.format_error(reason)

  defp on_the_disk({:create, path, text}, folder), do: Folder.create(folder, path, text)

  defp on_the_disk({:change, path, text, mark}, folder),
    do: Folder.change(folder, path, text, mark)

  defp on_the_disk({:delete, path, mark}, folder), do: Folder.delete(folder, path, mark)
  defp on_the_disk({:move, from, to}, folder), do: Folder.move(folder, from, to)

  defp after_it({:create, path, text}, files), do: Map.put(files, path, text)
  defp after_it({:change, path, text, _mark}, files), do: Map.put(files, path, text)
  defp after_it({:delete, path, _mark}, files), do: Map.delete(files, path)

  defp after_it({:move, from, to}, files) do
    {moved, others} = Map.split(files, [from])
    for {_from, text} <- moved, into: others, do: {to, text}
  end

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
    {houses, mistakes} = Files.read(state.files, state.names, state.areas)
    for mistake <- mistakes -- state.mistakes, do: Logger.warning(Mistake.message(mistake))

    if houses != state.houses,
      do: :ok = Phoenix.PubSub.broadcast(Orac.PubSub, state.topic, {:files, houses})

    %{state | houses: houses, mistakes: mistakes}
  end
end
