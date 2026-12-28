defmodule Orac.HomeAssistant.Link do
  @moduledoc """
  The real link to Home Assistant, over its WebSocket API.

  It signs in, asks for every state, and then follows the changes. When Home Assistant goes away or
  hangs, the link says `:down`, and it tries again until Home Assistant is back.

  Its owner hears only of the entities that the rooms need, of the names of all, of the areas and what is in them, and of the
  country, the time zone and the language of the house. After a start of Home Assistant, some devices are there a minute later
  than others. So an entity that was there once keeps its name here.

  Options, besides those of `Orac.HomeAssistant`:

  - `:url`: where the API is.
  - `:api`: where its part over HTTP is. Home Assistant takes an intent and a sound only there, so `intent/4` and `words/4` go
    past the process of the link.
  - `:token`: a function that gets a token. The link asks for one at each sign-in and each day, and does not
    keep it. With nothing set, it comes from `Orac.HomeAssistant.SignIn`.
  - `:timing`: other values for the times, in milliseconds.
  - `:clock`: a function that sends a message to the process that calls it after a time, in milliseconds. A test gives one
    of its own where a busy machine would change the result.
  """

  @behaviour Orac.HomeAssistant

  use GenServer

  require Logger

  alias Orac.{HomeAssistant, JsonRequest, JsonSocket}
  alias Orac.HomeAssistant.{Inventory, SignIn, Wire}

  # In milliseconds. A server that hangs must not hold the link, so it gives up soon and tries again. Home Assistant counts a
  # refused sign-in as an attack, so the link waits longer after one. After a start of Home Assistant, the devices come one
  # after the other, so the link waits a moment for more names. One push of a person there can change many entries of a list, so
  # it also waits before it asks for the lists again. Home Assistant can answer before it has loaded its voice assistants, and
  # refuses the question about them until then. `begin` is how long it may take from the connection to the states of all, and
  # `picture` how long a camera may say nothing after an offer. `words` is how long a speech-to-text may take. Whisper needs about 8
  # seconds for a command on a Raspberry Pi 4, and it can have two sounds of the same person to do.
  @timing %{
    connect: 3_000,
    begin: 30_000,
    retry: 2_000,
    retry_after_refusal: 60_000,
    ping: 5_000,
    new_token: 24 * 60 * 60 * 1_000,
    names: 1_000,
    lists: 1_000,
    assistants: 30_000,
    picture: 30_000,
    words: 20_000
  }

  defstruct [
    :topic,
    :owner,
    :url,
    :token,
    :timing,
    :clock,
    :socket,
    :states_id,
    :ping_id,
    :trouble,
    phase: :away,
    entities: [],
    there: MapSet.new(),
    names: %{},
    names_wait?: false,
    said: %{},
    lists: %{},
    lists_asked: nil,
    lists_wait?: false,
    inventory: nil,
    removed: [],
    told: nil,
    next_id: 1,
    calls: %{}
  ]

  @impl Orac.HomeAssistant
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @impl Orac.HomeAssistant
  def send_action(server, action), do: GenServer.cast(server, {:action, action})

  @impl Orac.HomeAssistant
  def follow(server, plans), do: GenServer.cast(server, {:follow, plans})

  # A connection that hangs ends soon, and then the answer is `:down`.
  @impl Orac.HomeAssistant
  def ask(server, type, fields), do: GenServer.call(server, {:ask, type, fields}, :infinity)

  @impl Orac.HomeAssistant
  def states(server, plans), do: GenServer.call(server, {:states, entities(plans)}, :infinity)

  @impl Orac.HomeAssistant
  def address(server), do: GenServer.call(server, :address, :infinity)

  # The name of a timer is a `TypedText`, so not even the detailed log shows it.
  @impl Orac.HomeAssistant
  def intent(opts, name, fields, device) do
    Logger.debug("To Home Assistant: #{name} #{inspect(fields)}")
    token = Keyword.get(opts, :token, &SignIn.token/0)
    body = {:json, %{name: name, data: fields, device_id: device}}
    url = Keyword.fetch!(opts, :api) <> "/intent/handle"

    with {:ok, token} <- token.(),
         {:ok, answer} <- JsonRequest.post(url, body, [{"authorization", "Bearer #{token}"}]) do
      came_of_it(answer)
    else
      {:error, no_token_or_no_connection} ->
        Logger.warning("#{name} did not get there: #{describe(no_token_or_no_connection)}")
        {:error, :down}
    end
  end

  # No log has a line for this, because it would say when somebody spoke.
  @impl Orac.HomeAssistant
  def words(opts, speech_to_text, language, sound) do
    token = Keyword.get(opts, :token, &SignIn.token/0)
    url = Keyword.fetch!(opts, :api) <> "/stt/" <> speech_to_text

    about =
      "format=wav; codec=pcm; sample_rate=16000; bit_rate=16; channel=1; language=#{language}"

    with {:ok, token} <- token.(),
         # The Supervisor of Home Assistant OS passes the second one on only with exactly these letters.
         headers = [{"Authorization", "Bearer #{token}"}, {"X-Speech-Content", about}],
         {:ok, answer} <- JsonRequest.post_bytes(url, sound, headers, timing(opts).words) do
      found(answer)
    else
      {:error, :no_answer_in_time} -> {:error, :no_answer_in_time}
      {:error, _no_token_or_no_connection} -> {:error, :down}
    end
  end

  defp found({200, %{"result" => "success", "text" => text}}), do: {:ok, text || ""}
  defp found({200, _it_did_not_work}), do: {:error, {:unexpected, "no words"}}
  defp found({status, _its_words}), do: {:error, {:unexpected, "status #{status}"}}

  # An intent that Home Assistant does not know, or a field that is wrong, ends as an error with plain text.
  defp came_of_it({200, %{"response_type" => "error", "data" => %{"code" => code}}}),
    do: {:error, code}

  defp came_of_it({200, %{} = answer}), do: {:ok, Map.get(answer, "speech_slots", %{})}
  defp came_of_it({status, _its_words}), do: {:error, {:unexpected, "status #{status}"}}

  @impl GenServer
  def init(opts) do
    Process.flag(:trap_exit, true)

    state = %__MODULE__{
      topic: opts |> Keyword.get(:name, __MODULE__) |> HomeAssistant.assistants_topic(),
      owner: Keyword.fetch!(opts, :owner),
      url: Keyword.fetch!(opts, :url),
      token: Keyword.get(opts, :token, &SignIn.token/0),
      entities: entities(Keyword.fetch!(opts, :plans).()),
      timing: timing(opts),
      clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2))
    }

    {:ok, state, {:continue, :connect}}
  end

  defp timing(opts), do: Map.merge(@timing, Map.new(opts[:timing] || []))
  defp entities(plans), do: plans |> Enum.flat_map(&(&1.entities ++ &1.voice)) |> Enum.uniq()

  # The link before this one can have ended while it was up, and then the house still counts on it.
  @impl GenServer
  def handle_continue(:connect, state) do
    tell(state, :down)
    {:noreply, connect(state)}
  end

  @impl GenServer
  def handle_cast({:action, action}, %{phase: phase, there: there} = state) do
    if phase == :up and action.entity in there,
      do: {:noreply, send_out(state, action)},
      else: {:noreply, refuse(state, action, :no_answer)}
  end

  # Before `:up`, the answer that is on its way has the states of all.
  def handle_cast({:follow, plans}, %{phase: phase} = state) do
    state = %{state | entities: entities(plans)}
    {:noreply, if(phase == :up, do: look(state), else: state)}
  end

  # The fields can have the name of the home, eg in the id of its forecast. So they are only in the detailed log. What Orac
  # changes in Home Assistant is in each log (`Orac.HomeAssistant.Registry`).
  @impl GenServer
  def handle_call({:ask, type, fields}, from, %{phase: :up} = state) do
    Logger.debug("To Home Assistant: #{type} #{inspect(fields)}")
    {id, state} = ask(state, &Wire.question(&1, type, fields))
    {:noreply, put_in(state.calls[id], {:question, from, & &1})}
  end

  # Home Assistant has one question for all states. A page asks this again and again, so the log does not have it.
  def handle_call({:states, entities}, from, %{phase: :up} = state) do
    read = fn states ->
      for %{"entity_id" => id} = one <- states,
          id in entities,
          into: %{},
          do: {id, Wire.report(one)}
    end

    {id, state} = ask(state, &Wire.all_states/1)
    {:noreply, put_in(state.calls[id], {:question, from, read})}
  end

  def handle_call(:address, _from, %{phase: :up, timing: timing} = state) do
    address = Map.take(state, [:url, :token, :clock])
    times = %{patience: timing.connect, silence: timing.picture}
    {:reply, {:ok, Map.merge(address, times)}, state}
  end

  def handle_call(_question_with_no_link, _from, state), do: {:reply, {:error, :down}, state}

  @impl GenServer
  def handle_info(:connect, state), do: {:noreply, connect(state)}

  def handle_info({:from_socket, socket, message}, %{socket: socket} = state) do
    if Wire.other_voices?(message), do: tell_of_assistants(state, [])
    {:noreply, hear(Wire.read(message), state)}
  end

  def handle_info({:EXIT, socket, reason}, %{socket: socket} = state),
    do: {:noreply, lose(state, reason)}

  # Home Assistant hangs, or its computer has lost its power. Until the link is up, it sends no ping that would show that.
  def handle_info({:begin, socket}, %{socket: socket, phase: phase} = state) when phase != :up do
    Process.exit(socket, :kill)
    {:noreply, state}
  end

  # Home Assistant did not answer the last ping, so the connection is dead.
  def handle_info({:ping, socket}, %{socket: socket, ping_id: id} = state) when id != nil do
    Process.exit(socket, :kill)
    {:noreply, state}
  end

  def handle_info({:ping, socket}, %{socket: socket} = state) do
    {id, state} = ask(state, &Wire.ping/1)
    state.clock.({:ping, socket}, state.timing.ping)
    {:noreply, %{state | ping_id: id}}
  end

  # Home Assistant takes a login away when it gave no token for it in 90 days, and the link can stand longer than that. So
  # the link asks for one that it does not need. Another process waits for the answer, because a key cannot wait.
  def handle_info({:new_token, socket}, %{socket: socket} = state) do
    Task.start(state.token)
    state.clock.({:new_token, socket}, state.timing.new_token)
    {:noreply, state}
  end

  def handle_info({:assistants, socket}, %{socket: socket} = state),
    do: {:noreply, follow_assistants(state)}

  def handle_info(:names, state) do
    tell(state, {:names, state.names})
    {:noreply, tell_inventory(%{state | names_wait?: false})}
  end

  # With no link now, the next one asks for them anyway.
  def handle_info(:lists, state) do
    state = %{state | lists_wait?: false}
    {:noreply, if(state.phase == :up, do: ask_for_lists(state), else: state)}
  end

  def handle_info({about, _a_connection_that_ended, _what}, state)
      when about in [:from_socket, :EXIT],
      do: {:noreply, state}

  def handle_info({about, _a_connection_that_ended_or_is_up}, state)
      when about in [:begin, :ping, :new_token, :assistants],
      do: {:noreply, state}

  # The token has to be there before the link knocks: Home Assistant logs each caller that does not
  # sign in.
  defp connect(state) do
    with {:ok, _token} <- state.token.(),
         {:ok, socket} <- JsonSocket.start_link(state.url, state.timing.connect) do
      state.clock.({:begin, socket}, state.timing.begin)

      %{
        state
        | socket: socket,
          phase: :signing_in,
          next_id: 1,
          calls: %{},
          ping_id: nil,
          states_id: nil
      }
    else
      {:error, reason} -> state |> say_trouble(reason) |> retry(state.timing.retry)
    end
  end

  defp hear(:sign_in_first, state) do
    case state.token.() do
      {:ok, token} -> JsonSocket.send_message(state.socket, Wire.sign_in(token))
      {:error, reason} -> Process.exit(state.socket, {:shutdown, {:no_token, reason}})
    end

    state
  end

  # The changes come first, so that none is lost between them and the states.
  defp hear(:signed_in, state) do
    {_id, state} = ask(state, &Wire.follow_states/1)
    {_id, state} = ask(state, &Wire.follow_settings/1)
    state = follow_assistants(state)

    state =
      for list <- Wire.lists(), reduce: state do
        state -> state |> ask(&Wire.follow_list(&1, list)) |> elem(1)
      end

    look(%{state | phase: :asking})
  end

  defp hear({:sign_in_refused, message}, state),
    do: %{say_trouble(state, message) | phase: :refused}

  # After a start, Home Assistant answers before all the devices are there. The house hears which ones
  # are not, whatever they said before, so that no key gets lost on its way to them.
  defp hear({:answer, id, {:ok, states}}, %{states_id: id} = state) do
    reports = for state <- states, into: %{}, do: {state["entity_id"], Wire.report(state)}

    for entity <- state.entities do
      case reports do
        %{^entity => report} -> tell(state, {:state, entity, report})
        _not_there -> miss(state, entity)
      end
    end

    names = Map.merge(state.names, Map.new(reports, fn {id, one} -> {id, Wire.name(id, one)} end))
    tell(state, {:names, names})
    said = for {id, one} <- reports, said = said(state, id, one), into: state.said, do: {id, said}
    there = MapSet.new(Map.keys(reports))
    up(%{state | names: names, said: said, there: there, states_id: nil})
  end

  # Without the states, the link knows nothing of the house. So it ends this connection and begins again.
  defp hear({:answer, id, {:error, message}}, %{states_id: id} = state) do
    Process.exit(state.socket, {:shutdown, {:no_states, message}})
    state
  end

  defp hear({:answer, id, result}, state) do
    {asked, calls} = Map.pop(state.calls, id)
    take_answer(result, asked, %{state | calls: calls})
  end

  # A device that comes later is there from its first report on.
  defp hear({:state, id, report}, %{phase: :up} = state) do
    if id in state.entities do
      log(id, report)
      tell(state, {:state, id, report})
    end

    state = %{state | there: MapSet.put(state.there, id)}
    name = Wire.name(id, report)
    said = said(state, id, report)

    if {state.names[id], state.said[id]} == {name, said} do
      state
    else
      %{names: names, said: all} = state
      tell_names(%{state | names: Map.put(names, id, name), said: Map.put(all, id, said)})
    end
  end

  # Somebody took a device away, or gave an entity another id. That one then comes as a new one.
  defp hear({:gone, id}, %{phase: :up} = state) do
    if id in state.entities, do: miss(state, id)
    %{there: there, names: names, said: said} = state
    there = MapSet.delete(there, id)
    tell_names(%{state | there: there, names: Map.delete(names, id), said: Map.delete(said, id)})
  end

  # The lists that are on their way can still have this area or this thing.
  defp hear({:removed, id}, state),
    do: ask_again_soon(%{forget_lists(state) | removed: [id | state.removed]})

  defp hear(:other_lists, state), do: ask_again_soon(state)
  defp hear(:other_settings, %{phase: :up} = state), do: ask_for_region(state)

  defp hear({:assistants, changes}, state) do
    tell_of_assistants(state, changes)
    state
  end

  defp hear({:pong, id}, %{ping_id: id} = state), do: %{state | ping_id: nil}
  defp hear(_of_no_use, state), do: state

  # It would say when somebody spoke, and for how long.
  defp log("assist_satellite." <> _name, _report), do: :ok

  # Not the attributes: a speaker has a token among them, for the picture of what plays. One word of them is there: a speaker
  # that turns to its television shows that the television came on.
  defp log(id, report),
    do: Logger.debug("From Home Assistant: #{id} #{report.state}#{television(report)}")

  defp television(%{attributes: %{"source" => "TV"}}), do: " (TV)"
  defp television(_report), do: ""

  defp miss(state, entity) do
    Logger.info("Home Assistant does not have #{entity}, or not yet")
    tell(state, {:missing, entity})
  end

  # What an entity said before counts until it says something else.
  defp said(state, id, report) do
    case {Wire.said(id, report), state.said[id]} do
      {nil, before} -> before
      {%{inputs: nil} = said, %{inputs: inputs}} -> %{said | inputs: inputs}
      {said, _before} -> said
    end
  end

  # Several new names can come one after the other. So the owner gets them a moment later, all together.
  defp tell_names(%{names_wait?: true} = state), do: state

  defp tell_names(state) do
    state.clock.(:names, state.timing.names)
    %{state | names_wait?: true}
  end

  defp ask_again_soon(%{lists_wait?: true} = state), do: state

  defp ask_again_soon(state) do
    state.clock.(:lists, state.timing.lists)
    %{state | lists_wait?: true}
  end

  # An answer that is still on its way is an old one now, and it does not count.
  defp forget_lists(state) do
    calls = Map.reject(state.calls, &match?({_id, {:list, _which}}, &1))
    %{state | lists: %{}, calls: calls}
  end

  defp ask_for_lists(state) do
    for list <- Wire.lists(),
        reduce: forget_lists(%{state | lists_asked: System.monotonic_time()}) do
      state ->
        {id, state} = ask(state, &Wire.all_of(&1, list))
        put_in(state.calls[id], {:list, list})
    end
  end

  defp follow_assistants(state) do
    {id, state} = ask(state, &Wire.follow_assistants/1)
    put_in(state.calls[id], :assistants)
  end

  defp ask_for_region(state) do
    {id, state} = ask(state, &Wire.settings/1)
    put_in(state.calls[id], :region)
  end

  # Before the first lists there is nothing to tell. Later the owner hears of each new list, and of each change of a name.
  defp tell_inventory(%{inventory: nil} = state), do: state

  defp tell_inventory(state) do
    inventory = Inventory.with_names(state.inventory, state.said)
    if inventory != state.told, do: tell(state, {:inventory, inventory})
    %{state | told: inventory}
  end

  defp take_answer({:ok, entries}, {:list, list}, state) do
    lists = Map.put(state.lists, list, entries)

    if Enum.all?(Wire.lists(), &is_map_key(lists, &1)) do
      inventory = %{Inventory.new(lists, state.removed) | asked: state.lists_asked}
      tell_inventory(%{state | lists: %{}, removed: [], inventory: inventory})
    else
      %{state | lists: lists}
    end
  end

  # What the owner heard before still counts.
  defp take_answer({:error, message}, {:list, list}, state) do
    Logger.warning("Home Assistant refused to list its #{list}: #{inspect(message)}")
    state
  end

  defp take_answer({:ok, settings}, :region, state) do
    tell(state, {:region, Wire.region(settings)})
    state
  end

  defp take_answer({:error, message}, :region, state) do
    Logger.warning("Home Assistant does not say in which country it is: #{inspect(message)}")
    state
  end

  defp take_answer({:ok, _nothing}, :assistants, state), do: state

  defp take_answer({:error, _not_loaded_yet}, :assistants, state) do
    state.clock.({:assistants, state.socket}, state.timing.assistants)
    state
  end

  defp take_answer({:ok, %{"config_entry_id" => entry}}, {:entry_of, action}, state)
       when is_binary(entry),
       do: call(state, action, &Wire.call_by_entry(&1, action, entry))

  defp take_answer({:ok, _registry}, {:entry_of, action}, state),
    do: refuse(state, action, "Its device has no entry in Home Assistant")

  defp take_answer({:error, message}, {:entry_of, action}, state),
    do: refuse(state, action, message)

  defp take_answer(answer, {:question, from, read}, state) do
    answer = with {:ok, result} <- answer, do: {:ok, read.(result)}
    GenServer.reply(from, answer)
    state
  end

  defp take_answer(result, action, state) do
    report_result(result, action, state)
    state
  end

  defp report_result({:error, message}, action, state) when action != nil,
    do: tell(state, {:refused, action, message})

  defp report_result({:error, message}, nil, _state),
    do: Logger.error("Home Assistant refused to tell of the changes: #{inspect(message)}")

  defp report_result({:ok, _result}, nil, _state), do: :ok

  # With this line and the one of `call/4`, the log shows how long a device takes for a key. A text that a person typed
  # does not show itself in either.
  defp report_result({:ok, _result}, action, state) do
    Logger.debug("Home Assistant did: #{action.service} #{action.entity} #{inspect(action.data)}")
    tell(state, {:done, action})
  end

  # The next try finds no login either, and that is the same trouble.
  defp lose(state, {:shutdown, {:no_token, reason}}), do: lose(state, reason)

  defp lose(%{phase: :refused} = state, _reason),
    do: retry(state, state.timing.retry_after_refusal)

  defp lose(%{phase: :up} = state, reason) do
    tell(state, :down)
    state |> say_trouble(reason) |> retry(state.timing.retry)
  end

  defp lose(state, reason), do: state |> say_trouble(reason) |> retry(state.timing.retry)

  defp retry(state, delay) do
    for {_id, {:question, from, _read}} <- state.calls, do: GenServer.reply(from, {:error, :down})
    state.clock.(:connect, delay)
    %{state | socket: nil, phase: :away, calls: %{}}
  end

  defp ask(%{next_id: id} = state, message) do
    JsonSocket.send_message(state.socket, message.(id))
    {id, %{state | next_id: id + 1}}
  end

  # The link tries every few seconds, and says the same trouble only once.
  defp say_trouble(%{trouble: reason} = state, reason), do: state

  defp say_trouble(state, reason) do
    Logger.warning("No link to Home Assistant: #{describe(reason)}")
    %{state | trouble: reason}
  end

  defp describe(:no_token), do: "nobody has signed in there for Orac. Open Orac's page for that"
  defp describe(:killed), do: "it stopped answering"

  defp describe({:shutdown, {:no_states, message}}),
    do: "it refused to give the states, #{inspect(message)}"

  defp describe({:shutdown, how}), do: "the connection ended, #{describe(how)}"
  defp describe(reason) when is_binary(reason), do: reason
  defp describe(reason) when is_exception(reason), do: Exception.message(reason)
  defp describe(reason), do: inspect(reason)

  # Asks for every state. A look that is on its way sees a change too.
  defp look(%{states_id: nil} = state) do
    {id, state} = ask(state, &Wire.all_states/1)
    %{state | states_id: id}
  end

  defp look(state), do: state

  defp up(%{phase: :asking} = state) do
    tell(state, :up)
    tell_of_assistants(state, [])
    state.clock.({:ping, state.socket}, state.timing.ping)
    state.clock.({:new_token, state.socket}, state.timing.new_token)
    ask_for_lists(ask_for_region(%{state | phase: :up, trouble: nil}))
  end

  defp up(state), do: state

  # Some actions go to a device by its entry in Home Assistant's config. The link asks for that each time, because a
  # device gets a new one when somebody sets it up again.
  defp send_out(state, action) do
    if Wire.by_entry?(action) do
      {id, state} = ask(state, &Wire.look_up(&1, action.entity))
      put_in(state.calls[id], {:entry_of, action})
    else
      call(state, action, &Wire.call(&1, action))
    end
  end

  defp call(state, action, message) do
    Logger.debug("To Home Assistant: #{action.service} #{action.entity} #{inspect(action.data)}")
    {id, state} = ask(state, message)
    put_in(state.calls[id], action)
  end

  defp refuse(state, action, reason) do
    tell(state, {:refused, action, reason})
    state
  end

  defp tell(state, event), do: send(state.owner, {:home_assistant, event})

  defp tell_of_assistants(state, changes),
    do: :ok = Phoenix.PubSub.broadcast(Orac.PubSub, state.topic, {:assistants, changes})
end
