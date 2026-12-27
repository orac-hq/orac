defmodule Orac.Voice.Connection do
  @moduledoc """
  One connection of Home Assistant to the voice of Orac (`Orac.Voice`). They speak the protocol of `Orac.Wyoming`.

  Home Assistant opens one for each sentence, and closes it after the answer. It also closes it when the person says the wake
  word again, or pushes the button of the puck. Then this process ends, and so the chat knows that nobody waits any more.

  Before that, another connection can bring the sound of the command itself. Then Orac says when it is over, and which words
  were in it (`Orac.Voice.Ear`). It gets the words from another service of Home Assistant (`Orac.Voice.SpeechToText`). The sound
  is in no file and in no log, and it is gone when the command is over.

  Over one more connection, Home Assistant asks what Orac is. It is a service that does what a text says, and one that hears when
  this home has another one for the words. It does not speak itself.
  """

  use ThousandIsland.Handler

  require Logger

  alias Orac.{Files, HomeAssistant, House, Voice, Wyoming}
  alias Orac.Voice.{Door, Ear, Events, SpeechToText, Trial, WakeWords}
  alias ThousandIsland.Socket

  # - `heard_by`: what heard the sentence that this connection brought
  # - `hears`: `Orac.Voice.Ear`, or `Orac.Voice.Trial` when Home Assistant says when a command is over
  # - `ear`: what hears the command that this connection brings, until it is over
  # - `find_words`: gives the words in a sound of that command
  # - `requests`: each task that finds the words in a sound of it, with the number of that sound, by the reference of the task
  # - `trouble`: why the last one of them found none
  @enforce_keys [:from, :house, :files, :alarms, :speech_to_text, :words, :hears]
  defstruct [
    :from,
    :house,
    :files,
    :alarms,
    :heard_by,
    :speech_to_text,
    :words,
    :hears,
    :ear,
    :find_words,
    :trouble,
    rest: "",
    requests: %{}
  ]

  @doc "What a new connection begins with. The options are those of `Orac.Voice.Door.start_link/1`."
  @spec new(keyword()) :: %__MODULE__{}
  def new(opts) do
    %__MODULE__{
      from: Keyword.fetch!(opts, :from),
      house: Keyword.get(opts, :house, House.Server),
      files: Keyword.get(opts, :files, Files.Server),
      alarms: Keyword.get(opts, :alarms, []),
      speech_to_text: Keyword.get(opts, :speech_to_text, SpeechToText),
      words: Keyword.get(opts, :words, &HomeAssistant.words/3),
      hears: if(Keyword.get(opts, :measures?, false), do: Trial, else: Ear)
    }
  end

  @impl ThousandIsland.Handler
  def handle_connection(socket, state) do
    {:ok, {address, _port}} = Socket.peername(socket)

    if Door.lets_in?(address, state.from) do
      {:continue, state}
    else
      Logger.warning(
        "Only Home Assistant can talk to Orac's voice, and it is at #{state.from}. " <>
          "So #{:inet.ntoa(address)} got no answer"
      )

      {:close, state}
    end
  end

  @impl ThousandIsland.Handler
  def handle_data(bytes, socket, state) do
    case Wyoming.read(state.rest <> bytes) do
      {:ok, events, rest} ->
        wishes = Enum.map(events, &Events.read/1)
        {:continue, Enum.reduce(wishes, %{state | rest: rest}, &take(&1, socket, &2))}

      :error ->
        Logger.warning("Something else than a voice assistant is at the port of Orac's voice")
        {:close, state}
    end
  end

  # The answer to the sentence that this connection brought.
  @impl GenServer
  def handle_info({:answer, answer}, {socket, state}),
    do: {:noreply, {socket, give(answer, socket, state)}}

  # The words in a sound of the command.
  def handle_info({reference, words}, {socket, %{requests: requests} = state})
      when is_map_key(requests, reference) do
    Process.demonitor(reference, [:flush])
    {:noreply, {socket, found(reference, words, socket, state)}}
  end

  def handle_info(
        {:DOWN, reference, :process, _pid, _why},
        {socket, %{requests: requests} = state}
      )
      when is_map_key(requests, reference),
      do: {:noreply, {socket, found(reference, {:error, :down}, socket, state)}}

  # Each request is a process of its own, and it has ended. The two clauses above have what came of it.
  def handle_info({:EXIT, _pid, _why}, {socket, state}), do: {:noreply, {socket, state}}

  defp take(:what_are_you, socket, state) do
    languages = SpeechToText.languages(state.speech_to_text)
    send_out(Events.info(languages, state.hears != Trial), socket, state)
  end

  defp take({:back, event}, socket, state), do: send_out(event, socket, state)

  defp take({:sentence, sentence}, socket, state) do
    state = %{state | heard_by: Map.take(sentence, [:satellite, :device])}

    case Voice.hear(sentence, state.house, state.files) do
      :wait -> state
      answer -> give(answer, socket, state)
    end
  end

  # Nothing of an earlier command counts for this one.
  defp take({:command, language}, socket, state) do
    state = over(state)

    case SpeechToText.find(state.speech_to_text, language) do
      {:ok, {entity, language} = service} ->
        answer? = SpeechToText.answer?(state.speech_to_text)
        takes = SpeechToText.takes(state.speech_to_text, entity)
        ear = state.hears.new(language: language, answer?: answer?, takes: takes)
        ways = Map.take(state, [:words, :speech_to_text])
        %{state | ear: ear, find_words: &find_words(ways, service, &1)}

      {:error, why} ->
        not_heard(why, socket, state)
    end
  end

  defp take({:sound, sound}, socket, state) when state.ear != nil,
    do: state.ear |> state.hears.hear(sound) |> heard(socket, state)

  defp take(:sound_ends, socket, state) when state.ear != nil,
    do: state.ear |> state.hears.ended() |> heard(socket, state)

  # Some more of the sound can come after the command is over.
  defp take(_that_or_an_unknown_one, _socket, state), do: state

  defp give(answer, socket, state) do
    {kind, words} = Voice.after_missed_alarms(answer, state.heard_by, state)
    if kind == :asks, do: SpeechToText.asked(state.speech_to_text)
    send_out(Events.answer({kind, WakeWords.take_out(words)}), socket, state)
  end

  # This runs in a process of its own.
  defp find_words(%{words: words, speech_to_text: server}, {entity, language}, sound) do
    {time, found} = :timer.tc(fn -> words.(entity, language, sound) end, :millisecond)
    SpeechToText.took(server, entity, if(match?({:ok, _text}, found), do: time))
    found
  end

  defp heard({ear, events}, socket, state),
    do: Enum.reduce(events, %{state | ear: ear}, &do_next(&1, socket, &2))

  defp do_next({:ask, number, sound}, _socket, %{find_words: find_words} = state) do
    task = Task.async(fn -> find_words.(sound) end)
    put_in(state.requests[task.ref], {task, number})
  end

  # It has only numbers.
  defp do_next({:measured, text}, _socket, state) do
    Logger.info(text)
    state
  end

  defp do_next({:over, why, {:ok, text}}, socket, state) do
    Logger.debug("Orac has heard a command, and it was over: #{why}")
    send_out(Events.words(text), socket, over(state))
  end

  defp do_next({:over, _why, :no_answer}, socket, state) do
    why = HomeAssistant.why(state.trouble)

    not_heard(
      "The speech-to-text of Home Assistant did not find the words. #{why}",
      socket,
      state
    )
  end

  defp found(reference, words, socket, state) do
    {{_task, number}, requests} = Map.pop!(state.requests, reference)
    {words, state} = known(words, %{state | requests: requests})
    state.ear |> state.hears.words(number, words) |> heard(socket, state)
  end

  defp known({:error, trouble}, state), do: {:no_answer, %{state | trouble: trouble}}
  defp known(words, state), do: {words, state}

  defp not_heard(why, socket, state) do
    Logger.warning("Orac did not hear a command. #{why}")
    send_out(Events.not_heard(why), socket, over(state))
  end

  # Another request can still be there, for words that count no more.
  defp over(state) do
    for {_reference, {task, _number}} <- state.requests, do: Task.shutdown(task, :brutal_kill)
    %{state | ear: nil, find_words: nil, requests: %{}, trouble: nil}
  end

  # When Home Assistant has hung up in this moment, this process hears of it next.
  defp send_out(event, socket, state) do
    _sent_or_gone = Socket.send(socket, Wyoming.write(event))
    state
  end
end
