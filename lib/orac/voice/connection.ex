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
  alias Orac.Voice.{Door, Ear, SpeechToText, Trial, WakeWords}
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
    trouble: :no_answer_in_time,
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
        {:continue, Enum.reduce(events, %{state | rest: rest}, &take(&1, socket, &2))}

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

  defp take({"describe", _nothing}, socket, state) do
    hears = state.speech_to_text |> SpeechToText.languages() |> hears(state.hears)
    send_out({"info", Map.put(hears, :handle, [service()])}, socket, state)
  end

  defp take({"ping", data}, socket, state),
    do: send_out({"pong", Map.take(data, ["text"])}, socket, state)

  defp take({"transcript", %{"text" => "" <> text} = data}, socket, state) do
    context = data["context"] || %{}

    sentence = %{
      text: text,
      conversation: context["conversation_id"],
      satellite: context["satellite_id"],
      device: context["device_id"]
    }

    state = %{state | heard_by: Map.take(sentence, [:satellite, :device])}

    case Voice.hear(sentence, state.house, state.files) do
      :wait -> state
      answer -> give(answer, socket, state)
    end
  end

  # A command begins. Its sound comes next, in pieces, until Orac says which words were in it.
  defp take({"transcribe", data}, socket, state) do
    case SpeechToText.find(state.speech_to_text, data["language"] || "en") do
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

  # Home Assistant brings each sound like this.
  defp take(
         {"audio-chunk", %{"rate" => 16_000, "width" => 2, "channels" => 1}, sound},
         socket,
         state
       )
       when state.ear != nil,
       do: state.ear |> state.hears.hear(sound) |> heard(socket, state)

  defp take({"audio-stop", _nothing}, socket, state) when state.ear != nil,
    do: state.ear |> state.hears.ended() |> heard(socket, state)

  # Each service leaves out what it does not know.
  defp take(_another_event, _socket, state), do: state

  defp give(answer, socket, state) do
    {kind, words} = Voice.after_missed_alarms(answer, state.heard_by, state)
    say({kind, WakeWords.take_out(words)}, socket, state)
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
    send_out({"transcript", %{text: text}}, socket, over(state))
  end

  defp do_next({:over, _why, :no_answer}, socket, state) do
    not_heard(
      "The speech-to-text of Home Assistant did not find the words. #{why(state.trouble)}",
      socket,
      state
    )
  end

  defp why(:no_answer_in_time), do: "It did not answer in time."
  defp why(trouble), do: HomeAssistant.why(trouble)

  defp found(reference, words, socket, state) do
    {{_task, number}, requests} = Map.pop!(state.requests, reference)
    {words, state} = known(words, %{state | requests: requests})
    state.ear |> state.hears.words(number, words) |> heard(socket, state)
  end

  defp known({:error, trouble}, state), do: {:no_answer, %{state | trouble: trouble}}
  defp known(words, state), do: {words, state}

  # The log of Home Assistant has these words too.
  defp not_heard(why, socket, state) do
    Logger.warning("Orac did not hear a command. #{why}")
    send_out({"error", %{text: why, code: "not-heard"}}, socket, over(state))
  end

  # Another request can still be there, for words that count no more.
  defp over(state) do
    for {_reference, {task, _number}} <- state.requests, do: Task.shutdown(task, :brutal_kill)
    %{state | ear: nil, find_words: nil, requests: %{}, trouble: :no_answer_in_time}
  end

  defp say({:says, text}, socket, state),
    do: send_out({"handled", %{text: text}}, socket, state)

  # The puck then listens again, with no wake word.
  defp say({:asks, text}, socket, state) do
    SpeechToText.asked(state.speech_to_text)
    send_out({"handled", %{text: text, continue_conversation: true}}, socket, state)
  end

  # Home Assistant also says the text of `not-handled`.
  defp say({:trouble, text}, socket, state),
    do: send_out({"not-handled", %{text: text}}, socket, state)

  # When Home Assistant has hung up in this moment, this process hears of it next.
  defp send_out(event, socket, state) do
    _sent_or_gone = Socket.send(socket, Wyoming.write(event))
    state
  end

  # With no languages, Home Assistant takes each one.
  defp service, do: Map.merge(orac(), %{models: [model([])], supports_home_control: true})

  defp hears([], _ear_or_trial), do: %{}

  # As a rule, Orac says when a command is over, so Home Assistant does not have to find that out. It also does nothing to the
  # sound then.
  defp hears(languages, ear_or_trial) do
    ear = %{
      models: [model(languages)],
      requires_external_vad: ear_or_trial == Trial,
      prefers_auto_gain_enabled: false,
      prefers_noise_reduction_enabled: false
    }

    %{asr: [Map.merge(orac(), ear)]}
  end

  defp model(languages), do: Map.put(orac(), :languages, languages)

  # Home Assistant wants each of these fields, for each service and for its one model.
  defp orac do
    %{
      name: "Orac",
      description: "One remote control for the whole house",
      attribution: %{name: "Orac", url: "https://github.com/builtwith-orac/orac"},
      installed: true,
      version: to_string(Application.spec(:orac, :vsn))
    }
  end
end
