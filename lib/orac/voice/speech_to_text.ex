defmodule Orac.Voice.SpeechToText do
  @moduledoc """
  Knows which speech-to-text of Home Assistant finds the words in what a person says to Orac, eg Whisper.

  Orac hears by itself when a command is over (`Orac.Voice.Ear`), but it finds no words. So Orac can hear a person only in a home
  that has another speech-to-text, and `Orac.Voice.Choice` says which one gets the sound.

  Home Assistant asks what Orac is when it starts, and often the other one is not there yet at that moment. If Orac said then
  that it hears nothing, the voice assistant would not work until somebody loads Orac again. So Orac writes down what it has
  seen.

  Home Assistant can also be slow then, and it waits only some seconds for Orac. So another process asks it, and this one always
  has an answer. Orac asks when Home Assistant is there again, and when something in it has changed.

  Home Assistant asks what Orac can hear only when it loads Orac's card. So when that has changed, eg because somebody has added
  Whisper, Orac lets Home Assistant load the card again. The same is true of who says when a command is over
  (`Orac.Voice.Trial`). Home Assistant does not tell what it knows of that, so Orac writes it down.
  """

  use GenServer

  require Logger

  alias Orac.{Chat, HomeAssistant, PrivateFile, Wyoming}
  alias Orac.Voice.Choice

  # In milliseconds. When Home Assistant starts, it loads one thing after the other, so Orac waits a moment before it looks.
  @soon 2_000

  @doc """
  Starts the process. The options are `:file`, where it writes down what it has seen, `:measures?`, as for the door
  (`Orac.Voice.Door.start_link/1`), and `:name`.

  For a test, `:ask` asks Home Assistant something, `:follow` follows its voice assistants, and `:begin` runs a function beside
  this process. `:now` is a clock, in milliseconds, and `:clock` sends this process a message after a time.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @doc "In which languages Orac can hear somebody. With none, it hears nobody."
  @spec languages(GenServer.server()) :: [String.t()]
  def languages(server \\ __MODULE__), do: Orac.call(server, :languages)

  @doc "Who gets the sound of a command in this language, or why nobody does."
  @spec find(GenServer.server(), language :: String.t()) ::
          {:ok, Choice.service()} | {:error, why :: String.t()}
  def find(server \\ __MODULE__, language), do: Orac.call(server, {:find, language})

  @doc "How many milliseconds this one took for the words of the last sound. Orac may not know it."
  @spec takes(GenServer.server(), entity :: String.t()) :: non_neg_integer() | nil
  def takes(server \\ __MODULE__, entity), do: Orac.call(server, {:takes, entity})

  @doc "This one has found the words in so many milliseconds, or it is `nil` because it has not found them."
  @spec took(GenServer.server(), entity :: String.t(), non_neg_integer() | nil) :: :ok
  def took(server \\ __MODULE__, entity, milliseconds),
    do: GenServer.cast(server, {:took, entity, milliseconds})

  @doc "Orac has asked somebody something aloud."
  @spec asked(GenServer.server()) :: :ok
  def asked(server \\ __MODULE__), do: GenServer.cast(server, :asked)

  @doc "Whether what somebody says now can be the answer to a question of Orac."
  @spec answer?(GenServer.server()) :: boolean()
  def answer?(server \\ __MODULE__), do: Orac.call(server, :answer?)

  @impl GenServer
  def init(opts) do
    file = Keyword.fetch!(opts, :file)
    :ok = Keyword.get(opts, :follow, &HomeAssistant.follow_assistants/0).()
    {choice, measured?} = read(file)

    state = %{
      file: file,
      ask: Keyword.get(opts, :ask, &HomeAssistant.ask/2),
      begin: Keyword.get(opts, :begin, &Task.start/1),
      now: Keyword.get(opts, :now, fn -> System.monotonic_time(:millisecond) end),
      clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2)),
      choice: choice,
      took: %{},
      measures?: Keyword.get(opts, :measures?, false),
      measured?: measured?,
      cards: %{},
      look: nil,
      waits?: false,
      asked: nil,
      said: nil
    }

    {:ok, look(state)}
  end

  @impl GenServer
  def handle_call(:languages, _from, state),
    do: {:reply, Choice.languages(state.choice), state}

  def handle_call({:find, language}, _from, state),
    do: {:reply, Choice.for_command(state.choice, language), state}

  def handle_call({:takes, entity}, _from, state), do: {:reply, state.took[entity], state}
  def handle_call(:answer?, _from, %{asked: nil} = state), do: {:reply, false, state}

  def handle_call(:answer?, _from, state),
    do: {:reply, state.now.() - state.asked < Chat.time_to_answer(:voice), state}

  @impl GenServer
  def handle_cast(:asked, state), do: {:noreply, %{state | asked: state.now.()}}

  def handle_cast({:took, entity, milliseconds}, state),
    do: {:noreply, put_in(state.took[entity], milliseconds)}

  @impl GenServer
  def handle_info({:assistants, changes}, state) do
    choice = Enum.reduce(changes, state.choice, &Choice.change(&2, &1))
    {:noreply, state |> know(choice) |> look_soon()}
  end

  def handle_info(:look, state), do: {:noreply, look(%{state | waits?: false})}

  def handle_info({:seen, look, seen}, %{look: look} = state) do
    choice = Choice.services(state.choice, seen.entries, seen.loaded)
    choice = Choice.assistants(choice, seen.assistants)
    # After a change of the setting, no card is right.
    right = if state.measures? == state.measured?, do: seen.loaded, else: []
    old = Choice.old_cards(choice, seen.entries, right, seen.cards)
    {:noreply, state |> know(choice) |> load_again(old)}
  end

  def handle_info({:seen, _an_old_look, _seen}, state), do: {:noreply, state}

  defp look_soon(%{waits?: true} = state), do: state

  # What another process has seen before the change does not count any more.
  defp look_soon(state) do
    state.clock.(:look, @soon)
    %{state | look: nil, waits?: true}
  end

  # Until Home Assistant answers, what Orac has seen before counts.
  defp look(state) do
    server = self()
    look = make_ref()

    state.begin.(fn ->
      with {:ok, seen} <- see(state.ask), do: send(server, {:seen, look, seen})
    end)

    %{state | look: look}
  end

  defp see(ask) do
    with {:ok, cards} <- ask.("config_entries/get", %{domain: Wyoming.integration()}),
         {:ok, entries} <- ask.("config/entity_registry/list", %{}),
         {:ok, %{"providers" => loaded}} <- ask.("stt/engine/list", %{}),
         {:ok, %{"pipelines" => assistants}} <- ask.("assist_pipeline/pipeline/list", %{}) do
      {:ok, %{cards: cards, entries: entries, loaded: loaded, assistants: assistants}}
    else
      # It tells of its voice assistants when it is back, and then Orac looks again.
      {:error, :down} ->
        :error

      {:error, trouble} ->
        say_unseen(HomeAssistant.why(trouble))

      {:ok, _another_kind_of_answer} ->
        say_unseen("Its answer has none of what Orac needs.")
    end
  end

  defp say_unseen(why) do
    Logger.warning("Orac cannot see which speech-to-text Home Assistant has. #{why}")
    :error
  end

  defp load_again(state, []), do: state

  # When that does not help, eg because the card is of an older Orac, the same languages bring no second try.
  defp load_again(state, old) do
    hears = Choice.languages(state.choice)
    cards = Enum.reject(old, &(state.cards[&1] == hears))

    # Home Assistant asks this process what Orac can hear while it loads the card. So another one waits for it.
    for card <- cards, do: state.begin.(fn -> load(state.ask, card) end)
    state = %{state | cards: Map.merge(state.cards, Map.new(cards, &{&1, hears}))}

    if state.measures? == state.measured?,
      do: state,
      else: write(%{state | measured?: state.measures?})
  end

  defp load(ask, card) do
    data = %{entry_id: card}
    action = %{domain: "homeassistant", service: "reload_config_entry", service_data: data}

    case ask.("call_service", action) do
      {:ok, _done} ->
        Logger.info(
          "Home Assistant has loaded the card of Orac again, so it knows what Orac can do now"
        )

      # It loads each card when it starts.
      {:error, :down} ->
        :ok

      {:error, trouble} ->
        Logger.warning(
          "Home Assistant does not know what Orac can do now. Load the card Orac again there, under Wyoming Protocol. " <>
            HomeAssistant.why(trouble)
        )
    end
  end

  defp know(state, choice) do
    new? = Choice.to_map(choice) != Choice.to_map(state.choice)
    words = Choice.in_words(choice)
    if words != state.said, do: say(words)
    state = %{state | choice: choice, said: words}
    if new?, do: write(state), else: state
  end

  defp say(nil), do: :ok
  defp say({level, words}), do: Logger.log(level, words)

  defp read(file) do
    PrivateFile.read(
      file,
      &known/1,
      {%Choice{}, false},
      {"the voice assistants and their speech-to-text", "it asks Home Assistant"}
    )
  end

  defp known(text) do
    with {:ok, map} <- Jason.decode(text), {:ok, choice, unread} <- Choice.from_map(map) do
      {:ok, {choice, map["measures"] == true}, unread}
    else
      _another_text -> :error
    end
  end

  # With a disk that takes nothing, Orac asks again after its next start.
  defp write(state) do
    known = Map.put(Choice.to_map(state.choice), "measures", state.measured?)

    PrivateFile.write(
      state.file,
      Jason.encode!(known),
      "Orac cannot write down which speech-to-text the voice assistants had."
    )

    state
  end
end
