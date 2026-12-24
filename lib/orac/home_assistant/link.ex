defmodule Orac.HomeAssistant.Link do
  @moduledoc """
  The real link to Home Assistant, over its WebSocket API.

  It signs in, asks for every state, and then follows the changes. When Home Assistant goes away or
  hangs, the link says `:down`, and it tries again until Home Assistant is back.

  The rest of the app has a name of its own for each entity. The link finds the id for it, as
  `Orac.HomeAssistant.EntityId` says, also for a device that somebody adds later.

  Options, besides those of `Orac.HomeAssistant`:

  - `:url`: where the API is.
  - `:token`: a function that gets a token. The link asks for one at each sign-in and each day, and does not
    keep it. With nothing set, it comes from `Orac.HomeAssistant.SignIn`.
  - `:timing`: other values for the times, in milliseconds.
  - `:clock`: a function that sends a message to the link after a time, in milliseconds. A test gives one
    of its own where a busy machine would change the result.
  """

  @behaviour Orac.HomeAssistant

  use GenServer

  require Logger

  alias Orac.{HomeAssistant.EntityId, HomeAssistant.SignIn, HomeAssistant.Wire, JsonSocket}

  # In milliseconds. Home Assistant counts a refused sign-in as an attack, so the link waits longer
  # after one.
  @timing %{
    retry: 2_000,
    retry_after_refusal: 60_000,
    ping: 5_000,
    new_token: 24 * 60 * 60 * 1_000
  }

  defstruct [
    :owner,
    :url,
    :token,
    :names,
    :timing,
    :clock,
    :socket,
    :states_id,
    :ping_id,
    :trouble,
    phase: :away,
    found: %{},
    seen: MapSet.new(),
    next_id: 1,
    calls: %{}
  ]

  @impl Orac.HomeAssistant
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @impl Orac.HomeAssistant
  def send_action(server, action), do: GenServer.cast(server, {:action, action})

  @impl GenServer
  def init(opts) do
    Process.flag(:trap_exit, true)

    state = %__MODULE__{
      owner: Keyword.fetch!(opts, :owner),
      url: Keyword.fetch!(opts, :url),
      token: Keyword.get(opts, :token, &SignIn.token/0),
      names: opts |> Keyword.fetch!(:plans) |> Enum.flat_map(& &1.entities) |> Enum.uniq(),
      timing: Map.merge(@timing, Map.new(opts[:timing] || [])),
      clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2))
    }

    {:ok, state, {:continue, :connect}}
  end

  @impl GenServer
  def handle_continue(:connect, state), do: {:noreply, connect(state)}

  @impl GenServer
  def handle_cast({:action, action}, %{phase: :up} = state) do
    case state.found[action.entity] do
      {:ok, entity} -> {:noreply, send_out(state, action, entity)}
      _not_found -> {:noreply, refuse(state, action, :no_answer)}
    end
  end

  def handle_cast({:action, action}, state), do: {:noreply, refuse(state, action, :no_answer)}

  @impl GenServer
  def handle_info(:connect, state), do: {:noreply, connect(state)}

  def handle_info({:from_socket, socket, message}, %{socket: socket} = state),
    do: {:noreply, hear(Wire.read(message), state)}

  def handle_info({:EXIT, socket, reason}, %{socket: socket} = state),
    do: {:noreply, lose(state, reason)}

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

  def handle_info({about, _a_connection_that_ended, _what}, state)
      when about in [:from_socket, :EXIT],
      do: {:noreply, state}

  def handle_info({about, _a_connection_that_ended}, state) when about in [:ping, :new_token],
    do: {:noreply, state}

  # The token has to be there before the link knocks: Home Assistant logs each caller that does not
  # sign in.
  defp connect(state) do
    with {:ok, _token} <- state.token.(),
         {:ok, socket} <- JsonSocket.start_link(state.url) do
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
      {:error, _reason} -> Process.exit(state.socket, :kill)
    end

    state
  end

  # The changes come first, so that none is lost between them and the states.
  defp hear(:signed_in, state) do
    {_id, state} = ask(state, &Wire.follow_states/1)
    look(%{state | phase: :asking})
  end

  defp hear({:sign_in_refused, message}, state),
    do: %{say_trouble(state, message) | phase: :refused}

  # After a start, Home Assistant answers before all the devices are there. The house hears which ones
  # are not, whatever they said before, so that no key gets lost on its way to them.
  defp hear({:answer, id, {:ok, states}}, %{states_id: id} = state) do
    reports = for state <- states, into: %{}, do: {state["entity_id"], Wire.report(state)}
    ids = Map.keys(reports)
    found = Map.new(state.names, &{&1, EntityId.find(&1, ids)})

    for {name, result} <- found do
      if result != state.found[name], do: say_missing(name, result)

      case result do
        {:ok, id} -> tell(state, {:state, name, reports[id]})
        {:error, _why} -> tell(state, {:missing, name})
      end
    end

    up(%{state | found: found, seen: MapSet.new(ids), states_id: nil})
  end

  defp hear({:answer, id, result}, state) do
    {asked, calls} = Map.pop(state.calls, id)
    take_answer(result, asked, %{state | calls: calls})
  end

  defp hear({:state, id, report}, %{phase: :up} = state) do
    for {name, {:ok, ^id}} <- state.found do
      # Not the attributes: a speaker has a token among them, for the picture of what plays. One word of them is
      # there: a speaker that turns to its television shows that the television came on.
      Logger.debug("From Home Assistant: #{id} #{report.state}#{television(report)}")
      tell(state, {:state, name, report})
    end

    if id not in state.seen and named?(state, id), do: look(state), else: state
  end

  # Somebody took a device away, or gave an entity another id. That one then comes as a new one.
  defp hear({:gone, id}, %{phase: :up} = state),
    do: if(named?(state, id), do: look(state), else: state)

  defp hear({:pong, id}, %{ping_id: id} = state), do: %{state | ping_id: nil}
  defp hear(_of_no_use, state), do: state

  defp television(%{attributes: %{"source" => "TV"}}), do: " (TV)"
  defp television(_report), do: ""

  defp take_answer({:ok, %{"config_entry_id" => entry}}, {:entry_of, entity, action}, state)
       when is_binary(entry),
       do: call(state, action, entity, &Wire.call_by_entry(&1, action, entry))

  defp take_answer({:ok, _registry}, {:entry_of, _entity, action}, state),
    do: refuse(state, action, "Its device has no entry in Home Assistant")

  defp take_answer({:error, message}, {:entry_of, _entity, action}, state),
    do: refuse(state, action, message)

  defp take_answer(result, action, state) do
    report_result(result, action, state)
    state
  end

  defp report_result({:error, message}, action, state) when action != nil,
    do: tell(state, {:refused, action, message})

  defp report_result({:error, message}, nil, _state),
    do: Logger.error("Home Assistant refused to give the states: #{inspect(message)}")

  defp report_result({:ok, _result}, nil, _state), do: :ok

  # With this line and the one of `call/4`, the log shows how long a device takes for a key. A text that a person typed
  # does not show itself in either.
  defp report_result({:ok, _result}, action, state) do
    Logger.debug("Home Assistant did: #{action.service} #{action.entity} #{inspect(action.data)}")
    tell(state, {:done, action})
  end

  defp lose(%{phase: :refused} = state, _reason),
    do: retry(state, state.timing.retry_after_refusal)

  defp lose(%{phase: :up} = state, reason) do
    tell(state, :down)
    state |> say_trouble(reason) |> retry(state.timing.retry)
  end

  defp lose(state, reason), do: state |> say_trouble(reason) |> retry(state.timing.retry)

  defp retry(state, delay) do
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
  defp describe({:shutdown, how}), do: "the connection ended, #{inspect(how)}"
  defp describe(reason) when is_binary(reason), do: reason
  defp describe(reason) when is_exception(reason), do: Exception.message(reason)
  defp describe(reason), do: inspect(reason)

  # Asks for every state, and with them for every id. An entity that comes or goes can change which one
  # belongs to a name, so the link looks again then. A look that is on its way sees that change too.
  defp look(%{states_id: nil} = state) do
    {id, state} = ask(state, &Wire.all_states/1)
    %{state | states_id: id}
  end

  defp look(state), do: state

  defp named?(state, id), do: Enum.any?(state.names, &EntityId.named?(id, &1))

  defp up(%{phase: :asking} = state) do
    tell(state, :up)
    state.clock.({:ping, state.socket}, state.timing.ping)
    state.clock.({:new_token, state.socket}, state.timing.new_token)
    %{state | phase: :up, trouble: nil}
  end

  defp up(state), do: state

  defp say_missing(_name, {:ok, _id}), do: :ok

  defp say_missing(name, {:error, :none}) do
    Logger.warning(
      "Home Assistant does not have #{name}, or not yet. If it stays away, give it an id there that " <>
        "ends so, or change the config"
    )
  end

  defp say_missing(name, {:error, {:several, ids}}) do
    Logger.warning(
      "Home Assistant has more than one entity for #{name}: #{Enum.join(ids, ", ")}. The app uses " <>
        "none of them. Put the whole id into the config"
    )
  end

  # Some actions go to a device by its entry in Home Assistant's config. The link asks for that each time, because a
  # device gets a new one when somebody sets it up again.
  defp send_out(state, action, entity) do
    if Wire.by_entry?(action) do
      {id, state} = ask(state, &Wire.look_up(&1, entity))
      put_in(state.calls[id], {:entry_of, entity, action})
    else
      call(state, action, entity, &Wire.call(&1, %{action | entity: entity}))
    end
  end

  defp call(state, action, entity, message) do
    Logger.debug("To Home Assistant: #{action.service} #{entity} #{inspect(action.data)}")
    {id, state} = ask(state, message)
    put_in(state.calls[id], action)
  end

  defp refuse(state, action, reason) do
    tell(state, {:refused, action, reason})
    state
  end

  defp tell(state, event), do: send(state.owner, {:home_assistant, event})
end
