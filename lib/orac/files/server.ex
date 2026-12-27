defmodule Orac.Files.Server do
  @moduledoc """
  Looks at the files of the house every 2 seconds. So a change counts soon after a person saves it.

  A program can save a file in two steps, and a copy of many files takes a moment. So a change counts only when two looks
  in a row see the same. When nobody can read the folder any more, eg because a network drive is away, the house stays as
  it was. A drive can also leave its folder behind with nothing in it, and that is the same. At the start, an empty folder is
  a new house.

  This process is also the only one that writes there, with `write/2`. What it writes counts at once.

  This one also takes in what Home Assistant has (`hear/2`). Then a thing can have its name from there, and a line with an
  entity or an area that is not there is a mistake. With the option `:memory`, the files also follow Home Assistant, as
  `Orac.Files.Follow` says. News from there count at once, and so does what a person changes on a page of Orac. After a
  change in the folder, Orac waits until the files have been the same for 10 seconds, because a person can be in the middle
  of something.

  When Orac cannot write a new file, eg because the folder is read-only, the house has the thing all the same. `missing/1`
  has the text of each such file.

  A process that called `subscribe/1` gets `{:files, houses}` each time the houses change, and `{:voice_devices, devices}`
  each time the voice devices or their rooms do. One that called `subscribe_to_files/1` gets `:files_changed` each time a text
  or a mistake is new, or the room of a thing in Home Assistant, or what waits for a person, or a camera that no file names.

  The log has each mistake once.

  When Orac stops, this process first finishes what it writes. Else Orac would take such a file for one of a person after the
  next start.
  """

  use GenServer, shutdown: Orac.time_to_end()

  require Logger

  alias Orac.{Files, HomeAssistant}
  alias Orac.Files.{Entities, Folder, Follow, Memory, Mistake, Place, Step, Waiting}
  alias Orac.HomeAssistant.{Inventory, Registry}

  # In milliseconds.
  @timing %{look: 2_000, look_again: 200, quiet: 10_000}

  defstruct [
    :folder,
    :topic,
    :timing,
    :clock,
    :names,
    :inventory,
    :trouble,
    :memory_file,
    :memory,
    :quiet,
    :told,
    :voice,
    files: %{},
    seen: %{},
    missing: %{},
    failed: [],
    houses: [],
    mistakes: [],
    waiting: [],
    new_cameras: [],
    moves: []
  ]

  @doc """
  Starts to look.

  - `:folder`: where the files are. It can be empty, or not there yet.
  - `:memory`: the file in which Orac remembers what it did there. Without it, Orac changes nothing by itself.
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
  def houses(server \\ __MODULE__), do: ask(server, :houses)

  @doc "Every mistake that is in the files now."
  @spec mistakes(GenServer.server()) :: [Mistake.t()]
  def mistakes(server \\ __MODULE__), do: ask(server, :mistakes)

  @doc "The files that Orac could not write, each with its text."
  @spec missing(GenServer.server()) :: %{(path :: String.t()) => text :: String.t()}
  def missing(server \\ __MODULE__), do: ask(server, :missing)

  @doc "What waits for a person now."
  @spec waiting(GenServer.server()) :: [Waiting.t()]
  def waiting(server \\ __MODULE__), do: ask(server, :waiting)

  @doc "Whether Home Assistant has said what it has. Until then, nothing waits, because nobody knows of anything."
  @spec heard?(GenServer.server()) :: boolean()
  def heard?(server \\ __MODULE__), do: ask(server, :heard?)

  @doc """
  Sends the calling process `{:files, houses}` each time the houses change, and `{:voice_devices, devices}` each time the voice
  devices or their rooms do.
  """
  @spec subscribe(GenServer.name()) :: :ok | {:error, term()}
  def subscribe(name \\ __MODULE__), do: Phoenix.PubSub.subscribe(Orac.PubSub, topic(name))

  @typedoc """
  What `Orac.Editor` needs. `missing` is as in `missing/1`, and `names` as in `Orac.Files.read/5`. `follows?` says whether the
  files follow Home Assistant. `new_cameras` is only for a person who may change the files, and nobody else hears of these cameras.
  """
  @type now :: %{
          files: Files.files(),
          missing: %{(path :: String.t()) => text :: String.t()},
          houses: [Place.t()],
          mistakes: [Mistake.t()],
          waiting: [Waiting.t()],
          new_cameras: [Follow.new_picture()],
          names: Entities.names(),
          inventory: Inventory.t() | nil,
          memory: Memory.t(),
          follows?: boolean(),
          writable?: boolean()
        }

  @doc "Everything that is in the files now."
  @spec now(GenServer.server()) :: now()
  def now(server \\ __MODULE__), do: ask(server, :now)

  @doc "The files of `now/1` with those that Orac could not write. The house has these all the same."
  @spec all_files(%{
          :files => Files.files(),
          :missing => Files.files(),
          optional(atom()) => term()
        }) :: Files.files()
  def all_files(%{files: files, missing: missing}), do: Map.merge(missing, files)

  @doc """
  What other files would say in the same house, eg with a text that nobody has saved yet. This runs in the calling process,
  and nothing changes here.
  """
  @spec read(Files.files(), now()) :: {[Place.t()], [Mistake.t()]}
  def read(files, now) do
    {names, _places, outlets, inputs} = there(now)
    Files.read(files, names, areas(files, now), outlets, inputs)
  end

  @doc "The text that a file has on the disk. After a person has changed it there, `now/1` has it a moment later."
  @spec text(GenServer.server(), path :: String.t()) ::
          {:ok, text :: binary()} | {:error, Folder.trouble()}
  def text(server \\ __MODULE__, path), do: ask(server, {:text, path})

  @doc "The id of the room that a thing of Home Assistant is in by its area, or `nil`."
  @spec room_of(GenServer.server(), entity :: String.t()) :: String.t() | nil
  def room_of(server \\ __MODULE__, entity), do: ask(server, {:room_of, entity})

  @doc "The devices of Home Assistant that hear a person. Before it has said what it has, nobody knows them."
  @spec voice_devices(GenServer.server()) ::
          {:ok, [Inventory.voice_device()]} | {:error, :not_known}
  def voice_devices(server \\ __MODULE__), do: ask(server, :voice_devices)

  @doc "Sends the calling process `:files_changed` each time something of `now/1` is new that a person can see."
  @spec subscribe_to_files(GenServer.name()) :: :ok | {:error, term()}
  def subscribe_to_files(name \\ __MODULE__),
    do: Phoenix.PubSub.subscribe(Orac.PubSub, topic_of_files(topic(name)))

  @doc "Takes in the names or the inventory of Home Assistant, as `Orac.HomeAssistant` tells of them."
  @spec hear(GenServer.server(), HomeAssistant.event()) :: :ok
  def hear(server \\ __MODULE__, {about, _what} = event) when about in [:names, :inventory],
    do: GenServer.cast(server, event)

  @doc """
  Changes the folder for a person, one step after the other, up to the first one that does not work. When one of the files has
  another text by now, Orac takes no step at all. The houses and the mistakes are the new ones when the answer comes. The trouble
  is one for that person, as `Orac.Files.Step.trouble/1` says it.
  """
  @spec write(GenServer.server(), [Step.t()]) :: :ok | {:error, Step.trouble()}
  def write(server \\ __MODULE__, steps) do
    with {:error, reason} <- ask(server, {:write, steps}), do: {:error, Step.trouble(reason)}
  end

  @doc """
  Puts some things into an area of Home Assistant, and makes the area if it is not there yet. It gives the id of their room.
  `ask` is as for `Orac.HomeAssistant.Registry.move/4`, and it runs in the calling process.

  Home Assistant tells of the change only about a second later. This process takes it in at once, and older news do not undo
  it. The id is `nil` when a person has taken the first thing out again in that moment. The error is a sentence for that person.
  """
  @spec move(GenServer.server(), change, Registry.ask()) ::
          {:ok, room_id :: String.t() | nil} | {:error, String.t()}
        when change: %{
               things: [Inventory.thing()],
               others: [Inventory.thing()],
               area: Registry.to()
             }
  def move(server \\ __MODULE__, %{things: things, others: others, area: area}, ask) do
    with {:ok, area} <- Registry.move(things, area, others, ask) do
      done = %{things: things, others: others, area: area, at: System.monotonic_time()}
      ask(server, {:moved, done})
    else
      {:error, trouble} -> {:error, HomeAssistant.why(trouble)}
    end
  end

  # The first files of a large house can take many seconds on a slow disk, eg on the memory card of a small computer.
  defp ask(server, question), do: GenServer.call(server, question, :infinity)

  defp topic(name), do: "files:#{inspect(name)}"
  defp topic_of_files(topic), do: topic <> ":files"

  @impl true
  def init(opts) do
    Process.flag(:trap_exit, true)

    state = %__MODULE__{
      folder: Keyword.fetch!(opts, :folder),
      topic: topic(opts[:name]),
      timing: Map.merge(@timing, Map.new(opts[:timing] || [])),
      memory_file: opts[:memory],
      memory: opts[:memory] && Memory.read(opts[:memory]),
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
  def handle_call(:missing, _from, state), do: {:reply, state.missing, state}
  def handle_call(:waiting, _from, state), do: {:reply, state.waiting, state}
  def handle_call(:heard?, _from, state), do: {:reply, state.inventory != nil, state}

  def handle_call(:now, _from, state) do
    parts = [:files, :missing, :houses, :mistakes, :waiting, :new_cameras, :inventory]
    now = Map.take(state, parts)

    more = %{
      names: names(state),
      memory: state.memory || %Memory{},
      follows?: state.memory != nil,
      writable?: Folder.writable?(state.folder)
    }

    {:reply, Map.merge(now, more), state}
  end

  def handle_call({:text, path}, _from, state),
    do: {:reply, Folder.read(state.folder, path), state}

  def handle_call({:room_of, entity}, _from, state), do: {:reply, its_room(entity, state), state}

  def handle_call(:voice_devices, _from, state) do
    devices = voice(state)
    {:reply, if(devices, do: {:ok, devices}, else: {:error, :not_known}), state}
  end

  # First a look at all of them. Else an activity could go while its panel stays, because somebody has just changed that one.
  def handle_call({:write, steps}, _from, state) do
    looks = for step <- steps, do: {step, unless_away(state, &Step.unchanged(step, &1))}

    case Enum.find(looks, fn {_step, answer} -> answer != :ok end) do
      nil ->
        {answer, files, done} = take_steps(steps, state)
        keep_names(done, state)
        now = if files == state.files, do: state, else: state |> take(files) |> follow()
        {:reply, answer, now}

      {step, error} ->
        log(step, error)
        {:reply, error, state}
    end
  end

  def handle_call({:moved, %{things: [thing | _others]} = move}, _from, state) do
    state = take_in(%{state | moves: state.moves ++ [move]}, state.inventory)
    {:reply, {:ok, its_room(thing.entity, state)}, state}
  end

  @impl true
  def handle_cast({:names, names}, %{names: names} = state), do: {:noreply, state}
  def handle_cast({:names, names}, state), do: {:noreply, read(%{state | names: names})}
  def handle_cast({:inventory, inventory}, state), do: {:noreply, take_in(state, inventory)}

  @impl true
  def handle_info(:look, state), do: {:noreply, look(state, on_the_disk(state))}

  def handle_info({:quiet, ref}, %{quiet: ref} = state),
    do: {:noreply, follow(%{state | quiet: nil})}

  def handle_info({:quiet, _an_older_one}, state), do: {:noreply, state}

  # Before the first news of Home Assistant, nobody knows it.
  defp its_room(_entity, %{inventory: nil}), do: nil

  defp its_room(entity, state) do
    Follow.room_of(all_files(state), state.inventory, state.memory || %Memory{}, entity)
  end

  defp voice(%{inventory: nil}), do: nil
  defp voice(state), do: Inventory.voice_devices(state.inventory, &its_room(&1, state))

  # What Orac has changed in Home Assistant counts on top of lists that can be older than that. What somebody has removed
  # there counts until the files have followed.
  defp take_in(%{inventory: before} = state, inventory) do
    {inventory, moves} = Registry.with_moves(inventory, state.moves)
    inventory = if before, do: Inventory.with_removed(inventory, before.removed), else: inventory
    now = %{state | moves: moves, inventory: inventory}

    cond do
      # Home Assistant changes its lists all day, eg when a speaker begins to play. Orac needs little of that.
      Inventory.same?(inventory, before) -> now
      # Most news are about a thing that no file has a word of.
      there(now) == there(state) -> now |> say() |> follow()
      # An area with a new name first gets it in the file that Orac has for it. Else that line would be a mistake for a moment.
      true -> now |> follow() |> read()
    end
  end

  # The answer, the files after it, and what is done.
  defp take_steps(steps, state) do
    Enum.reduce_while(steps, {:ok, state.files, []}, fn step, {:ok, files, done} ->
      answer = unless_away(state, &Step.take(step, &1))
      log(step, answer)

      if answer == :ok,
        do: {:cont, {:ok, Step.files(step, files), [step | done]}},
        else: {:halt, {answer, files, done}}
    end)
  end

  defp unless_away(state, work),
    do: if(away?(state), do: {:error, :enoent}, else: work.(state.folder))

  # Each step with its answer, and the files after them. What a person saves at the same moment is not in these files yet, so
  # it still needs its two looks.
  defp carry_out(steps, state) do
    {done, files} =
      Enum.map_reduce(steps, state.files, fn step, files ->
        case Step.take(step, state.folder) do
          :ok -> {{step, :ok}, Step.files(step, files)}
          error -> {{step, error}, files}
        end
      end)

    keep_names(for({step, :ok} <- done, do: step), state)
    {done, files}
  end

  # The files are there and count. So a person hears of no trouble, and only the log has it.
  defp keep_names(steps, %{folder: folder}) do
    with {:error, reason} <- Folder.keep_names(folder, Enum.flat_map(steps, &Step.paths/1)) do
      Logger.warning(
        "The last change in #{folder} is not safe from a power cut yet: #{:file.format_error(reason)}"
      )
    end
  end

  defp log(step, :ok), do: Logger.info(Step.words(step, :ok))
  defp log(step, error), do: Logger.warning(Step.words(step, error))

  defp on_the_disk(state) do
    case Folder.read(state.folder) do
      {:ok, files} when files == %{} -> if away?(state), do: {:error, :empty}, else: {:ok, files}
      answer -> answer
    end
  end

  # A person who takes files out leaves folders there. So an empty folder is what a drive leaves behind, and one new file in it
  # would be the whole house.
  defp away?(%{files: files, folder: folder}), do: files != %{} and Folder.empty?(folder)

  defp look(%{files: files} = state, {:ok, files}),
    do: later(%{state | seen: files, trouble: nil}, :look)

  defp look(%{seen: files} = state, {:ok, files}),
    do: state |> take(files) |> wait() |> later(:look)

  defp look(state, {:ok, files}), do: later(%{state | seen: files, trouble: nil}, :look_again)

  # Nobody has written a file yet.
  defp look(%{files: files} = state, {:error, :enoent}) when files == %{}, do: later(state, :look)
  defp look(%{trouble: reason} = state, {:error, reason}), do: later(state, :look)

  defp look(state, {:error, reason}) do
    Logger.warning("Nobody can read the files of the house in #{state.folder}: #{why(reason)}")
    later(%{state | trouble: reason}, :look)
  end

  defp why(:empty), do: "there is nothing in it now"
  defp why(reason), do: :file.format_error(reason)

  defp later(state, time) do
    state.clock.(:look, Map.fetch!(state.timing, time))
    state
  end

  # A person can change several files one after the other. So each change starts the time again.
  defp wait(%{memory: nil} = state), do: state

  defp wait(state) do
    ref = make_ref()
    state.clock.({:quiet, ref}, state.timing.quiet)
    %{state | quiet: ref}
  end

  defp follow(%{memory: memory, inventory: inventory, quiet: quiet} = state)
       when memory == nil or inventory == nil or quiet != nil,
       do: state

  # What a person has saved since the last look is not in `files` yet. And while nobody can read one of the files, there is no
  # step. So `missing` and what somebody has removed then stay as they are for the next time.
  defp follow(%{files: files} = state) do
    case Folder.read(state.folder) do
      {:ok, ^files} -> if Follow.readable?(files), do: follow_now(state), else: state
      {:error, :enoent} when files == %{} -> follow_now(state)
      _another_look_first -> wait(state)
    end
  end

  defp follow_now(%{files: before, inventory: inventory, memory: memory} = state) do
    {done, files} = before |> Follow.steps(inventory, memory) |> carry_out(state)

    # In a folder that is read-only, the same steps fail each time.
    for {step, answer} <- done -- state.failed, do: log(step, answer)
    failed = for {_step, {:error, _reason}} = one <- done, do: one

    missing =
      for {{:create, path, text}, {:error, reason}} <- failed,
          reason != :exists,
          into: %{},
          do: {path, text}

    all = all_files(%{files: files, missing: missing})
    remembered = Follow.remember(all, inventory, memory, done)
    if remembered != memory, do: Memory.write(remembered, state.memory_file)

    changed? = {files, missing} != {before, state.missing}

    # Home Assistant says only once that somebody has removed a thing. So Orac keeps that until its file is gone.
    undone? = Enum.any?(failed, &match?({{:delete, _path, _mark}, _error}, &1))
    inventory = if undone?, do: inventory, else: %{inventory | removed: []}
    state = %{state | inventory: inventory, memory: remembered, missing: missing, failed: failed}
    if changed?, do: take(state, files), else: state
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
    {houses, mistakes} = state |> all_files() |> read(state)
    for mistake <- mistakes -- state.mistakes, do: Logger.warning(Mistake.message(mistake))

    if houses != state.houses, do: tell(state.topic, {:files, houses})
    say(%{state | houses: houses, mistakes: mistakes})
  end

  defp say(state) do
    waiting = Waiting.all(state.houses, new_things(state), names(state))
    state = %{state | waiting: waiting, new_cameras: new_cameras(state)}

    now =
      {state.files, state.missing, state.houses, state.mistakes, places(state.inventory),
       state.waiting, state.new_cameras}

    if now != state.told, do: tell(topic_of_files(state.topic), :files_changed)
    tell_of_voice(%{state | told: now})
  end

  # Another file or another area can put a voice device into another room.
  defp tell_of_voice(state) do
    voice = voice(state)
    if voice != state.voice, do: tell(state.topic, {:voice_devices, voice})
    %{state | voice: voice}
  end

  # While the files do not follow Home Assistant, a thing gets no file, also with a room.
  defp new_things(%{memory: memory, inventory: inventory})
       when memory == nil or inventory == nil,
       do: []

  defp new_things(state),
    do: Follow.new_things(all_files(state), state.inventory, state.memory)

  # A person writes the file of a camera, also while the files do not follow Home Assistant.
  defp new_cameras(%{inventory: nil}), do: []

  defp new_cameras(state),
    do: Follow.new_cameras(all_files(state), state.inventory, state.memory || %Memory{})

  # Each area of Home Assistant, and the one of each thing.
  defp places(%{areas: areas, things: things}),
    do: {areas, for(thing <- things, do: {thing.entity, thing.area})}

  defp places(nil), do: nil

  defp tell(topic, message), do: :ok = Phoenix.PubSub.broadcast(Orac.PubSub, topic, message)

  # The things in a folder can say which area the room is, so this needs the files too.
  defp areas(_files, %{inventory: nil}), do: nil

  defp areas(files, %{inventory: inventory, memory: memory}),
    do: Follow.rooms(files, inventory, memory || %Memory{})

  # What the files need from Home Assistant.
  defp there(%{inventory: nil} = state), do: {names(state), nil, [], %{}}

  defp there(%{inventory: %{things: things} = inventory} = state) do
    outlets = for %{class: "outlet", entity: entity} <- things, do: entity
    inputs = for %{inputs: [_ | _] = names} = tv <- things, into: %{}, do: {tv.entity, names}
    {names(state), places(inventory), outlets, inputs}
  end

  # The inventory knows the better name for a plug.
  defp names(%{names: %{} = names, inventory: %{things: things}}) do
    for %{entity: entity, name: "" <> name} <- things, is_map_key(names, entity), into: names do
      {entity, name}
    end
  end

  defp names(%{names: names}), do: names
end
