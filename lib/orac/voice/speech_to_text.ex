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
  """

  use GenServer

  require Logger

  alias Orac.{HomeAssistant, PrivateFile}
  alias Orac.Voice.Choice

  # In milliseconds. When Home Assistant starts, it loads one thing after the other, so Orac waits a moment before it looks.
  @soon 2_000

  # So long a chat waits for the answer to a question of Orac (`Orac.Chat.Server`).
  @question 30_000

  @doc """
  Starts the process. The options are `:file`, where it writes down what it has seen, and `:name`.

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

    state = %{
      file: file,
      ask: Keyword.get(opts, :ask, &HomeAssistant.ask/2),
      begin: Keyword.get(opts, :begin, &Task.start/1),
      now: Keyword.get(opts, :now, fn -> System.monotonic_time(:millisecond) end),
      clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2)),
      choice: read(file),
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

  def handle_call(:answer?, _from, %{asked: nil} = state), do: {:reply, false, state}

  def handle_call(:answer?, _from, state),
    do: {:reply, state.now.() - state.asked < @question, state}

  @impl GenServer
  def handle_cast(:asked, state), do: {:noreply, %{state | asked: state.now.()}}

  @impl GenServer
  def handle_info({:assistants, changes}, state) do
    choice = Enum.reduce(changes, state.choice, &Choice.change(&2, &1))
    {:noreply, state |> know(choice) |> look_soon()}
  end

  def handle_info(:look, state), do: {:noreply, look(%{state | waits?: false})}

  def handle_info({:seen, look, seen}, %{look: look} = state) do
    choice = Choice.services(state.choice, seen.entries, seen.loaded)
    {:noreply, know(state, Choice.assistants(choice, seen.assistants))}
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
    with {:ok, entries} <- ask.("config/entity_registry/list", %{}),
         {:ok, %{"providers" => loaded}} <- ask.("stt/engine/list", %{}),
         {:ok, %{"pipelines" => assistants}} <- ask.("assist_pipeline/pipeline/list", %{}),
         do: {:ok, %{entries: entries, loaded: loaded, assistants: assistants}}
  end

  defp know(state, choice) do
    if Choice.to_map(choice) != Choice.to_map(state.choice), do: write(state.file, choice)
    words = Choice.in_words(choice)
    if words != state.said, do: say(words)
    %{state | choice: choice, said: words}
  end

  defp say(nil), do: :ok
  defp say({level, words}), do: Logger.log(level, words)

  defp read(file) do
    with {:ok, text} <- File.read(file),
         {:ok, map} <- Jason.decode(text),
         {:ok, choice} <- Choice.from_map(map) do
      choice
    else
      {:error, :enoent} ->
        %Choice{}

      _something_else ->
        Logger.error(
          "Orac cannot read which speech-to-text the voice assistants had, so it asks Home Assistant. #{file}"
        )

        %Choice{}
    end
  end

  # With a disk that takes nothing, Orac asks again after its next start.
  defp write(file, choice) do
    PrivateFile.write!(file, choice |> Choice.to_map() |> Jason.encode!())
  rescue
    error in [File.Error, File.RenameError] ->
      Logger.error(
        "Orac cannot write down which speech-to-text the voice assistants had. #{Exception.message(error)}"
      )
  end
end
