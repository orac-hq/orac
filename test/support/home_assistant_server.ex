defmodule Orac.HomeAssistantServer do
  @moduledoc """
  A small server that speaks Home Assistant's WebSocket API, for the tests of the link.

  It answers as Home Assistant 2026.12.3 does in its source. The test gets `{:session, session}` for
  each connection that signed in, `{:asked, message}` for each call, and `:pinged`. It can `push/2` a message,
  `change/3` a state, `refuse_states/1`, `hang/1` so that it answers nothing and only tells the test `{:unanswered, message}`,
  and `close/1`. With `ping/2` it asks as the
  web socket itself does, and the test gets `{:pong, words}`.

  A session hears of a change only when it has asked for changes of this kind, and with the number of that question.

  An entity whose state has an `:entry` is in the registry, with that entry of the config or with `nil`.

  An area with the name `Taken` is there already, and each other change of these lists only tells the test `{:asked, message}`.

  `lists` has the entries of its `"area"`, `"device"` and `"entity"` registry. With `change_list/4` one of them changes, and
  with `hold_lists/1` nobody gets an answer about them until `answer_lists/1`.

  Anna has signed in here. With `"people"` in `lists`, she is an administrator, and these are the people of the house.

  With `"assistants"` in `lists`, these are its voice assistants. With `:refused` it has not loaded them, until
  `load_assistants/2`.

  For a camera, the test gets each offer of a phone as `{:offer, session, message}`, and it answers with `say/3`. With `"channel"` in
  `lists`, a camera needs a data channel with this name, and with `:refused` it has no WebRTC at all.

  The house is in Great Britain. With `"settings"` in `lists`, it has other settings, or none with `:refused`. Each `weather`
  has fog at 21:00.

  With `"hangs"` in `lists`, it takes each connection and then says nothing: from the first word on with `:sign_in`, or from the
  question about the states on with `:states`.
  """

  @behaviour Plug

  @token "a.good.token"

  @settings %{
    "country" => "GB",
    "time_zone" => "Europe/London",
    "location_name" => "Lamp Street 7",
    "latitude" => 1.25,
    "longitude" => 2.5,
    "language" => "en",
    "version" => "2026.12.3"
  }

  def token, do: @token

  @doc "What Home Assistant says about itself and the house."
  def settings(lists), do: Map.get(lists, "settings", @settings)

  @doc "Starts the server for a test, on a port or on a file, and gives its address."
  def start(states, on \\ :port, lists \\ %{}) do
    plug = {__MODULE__, %{test: self(), states: states, lists: lists}}
    Orac.TestServer.start("ws", plug, on) <> "/api/websocket"
  end

  def push(session, message), do: send(session, {:push, message})

  @doc "Says something of the picture whose offer had this id."
  def say(session, id, event), do: push(session, %{id: id, type: "event", event: event})

  @doc "Says that this has happened, eg `\"area_registry_updated\"`."
  def tell(session, kind, data), do: send(session, {:tell, kind, data})

  @doc "Changes the state of an entity, or takes it away with `nil`. The session hears of it."
  def change(session, id, report), do: send(session, {:change, id, report})

  @doc "From now on, this session has an error for each question about the states."
  def refuse_states(session), do: send(session, :refuse_states)

  @doc "Gives one of the lists other entries. The session hears `what` happened, eg `%{action: \"remove\", area_id: \"loft\"}`."
  def change_list(session, list, entries, what),
    do: send(session, {:change_list, list, entries, what})

  @doc "Gives Home Assistant other settings. The session hears of it."
  def change_settings(session, settings), do: send(session, {:change_settings, settings})

  @doc "From now on, Home Assistant has these voice assistants. Nobody hears of it before the next question."
  def load_assistants(session, assistants), do: send(session, {:load_assistants, assistants})

  @doc "Says that a voice assistant has changed."
  def change_assistant(session, how, assistant),
    do: send(session, {:change_assistant, how, assistant})

  @doc "From now on, this session has an error for each question about the lists."
  def refuse_lists(session), do: send(session, :refuse_lists)

  def hold_lists(session), do: send(session, :hold_lists)
  def answer_lists(session), do: send(session, :answer_lists)

  def ping(session, words), do: send(session, {:ping, words})
  def hang(session), do: send(session, :hang)
  def close(session), do: send(session, :close)

  @impl Plug
  def init(options), do: options

  @impl Plug
  def call(%{request_path: "/api/websocket"} = conn, options),
    do: WebSockAdapter.upgrade(conn, __MODULE__.Session, options, [])

  @doc "Anna, as Home Assistant has her in the list of its people."
  def anna(group),
    do: %{"id" => "anna", "is_owner" => false, "is_active" => true, "group_ids" => [group]}

  defmodule Session do
    @moduledoc false
    @behaviour WebSock

    alias Orac.HomeAssistantServer

    # What only this connection knows. `follows` has each kind of change that it has asked for, by the number of that question.
    @new %{hangs?: false, held: nil, follows: %{}}

    @impl true
    def init(%{lists: %{"hangs" => :sign_in}} = state),
      do: {:ok, Map.merge(state, %{@new | hangs?: true})}

    def init(state), do: {:push, text(%{type: "auth_required"}), Map.merge(state, @new)}

    @impl true
    def handle_in({text, opcode: :text}, %{hangs?: true} = state) do
      send(state.test, {:unanswered, Jason.decode!(text)})
      {:ok, state}
    end

    def handle_in({text, opcode: :text}, state), do: text |> Jason.decode!() |> answer(state)

    @impl true
    def handle_control({words, opcode: kind}, state) do
      send(state.test, {kind, words})
      {:ok, state}
    end

    @impl true
    def handle_info({:push, message}, state), do: {:push, text(message), state}
    def handle_info({:ping, words}, state), do: {:push, {:ping, words}, state}

    def handle_info({:tell, kind, data}, state), do: {:push, news(kind, data, state), state}

    def handle_info({:change, id, report}, state) do
      {before, others} = Enum.split_with(state.states, &(&1.entity_id == id))
      now = report && Map.put(report, :entity_id, id)
      change = %{entity_id: id, old_state: List.first(before), new_state: now}
      state = %{state | states: List.wrap(now) ++ others}
      {:push, news("state_changed", change, state), state}
    end

    def handle_info({:change_list, list, entries, what}, state) do
      state = put_in(state.lists[list], entries)
      {:push, news("#{list}_registry_updated", what, state), state}
    end

    def handle_info({:change_settings, settings}, state) do
      state = put_in(state.lists["settings"], settings)
      {:push, news("core_config_updated", settings, state), state}
    end

    def handle_info({:change_assistant, how, %{"id" => id} = assistant}, state) do
      change = %{change_type: how, pipeline_id: id, item: assistant}
      {:push, to_followers(:assistants, [change], state), state}
    end

    def handle_info({:load_assistants, assistants}, state),
      do: {:ok, %{state | lists: Map.put(state.lists, "assistants", assistants)}}

    def handle_info(:hold_lists, state), do: {:ok, %{state | held: []}}

    def handle_info(:answer_lists, state),
      do: {:push, Enum.reverse(state.held), %{state | held: nil}}

    def handle_info(:refuse_lists, state), do: {:ok, %{state | lists: :refused}}
    def handle_info(:refuse_states, state), do: {:ok, %{state | states: :refused}}
    def handle_info(:hang, state), do: {:ok, %{state | hangs?: true}}
    def handle_info(:close, state), do: {:stop, :normal, state}

    defp answer(%{"type" => "auth", "access_token" => token}, state) do
      if token == HomeAssistantServer.token() do
        send(state.test, {:session, self()})
        {:push, text(%{type: "auth_ok"}), state}
      else
        send(state.test, :refused_a_token)
        message = %{type: "auth_invalid", message: "Invalid access token or password"}
        {:stop, :normal, 1000, text(message), state}
      end
    end

    defp answer(%{"type" => "ping", "id" => id}, state) do
      send(state.test, :pinged)
      {:push, text(%{id: id, type: "pong"}), state}
    end

    defp answer(%{"type" => "get_states"}, %{lists: %{"hangs" => :states}} = state),
      do: {:ok, %{state | hangs?: true}}

    defp answer(%{"type" => "get_states", "id" => id}, %{states: :refused} = state),
      do: {:push, error(id, "unknown_error", "Unknown error"), state}

    defp answer(%{"type" => "get_states", "id" => id}, state),
      do: {:push, result(id, state.states), state}

    defp answer(
           %{"type" => "get_config", "id" => id},
           %{lists: %{"settings" => :refused}} = state
         ),
         do: {:push, error(id, "unknown_error", "Unknown error"), state}

    defp answer(%{"type" => "get_config", "id" => id}, state),
      do: {:push, result(id, HomeAssistantServer.settings(state.lists)), state}

    defp answer(%{"type" => "subscribe_events", "id" => id, "event_type" => kind}, state),
      do: {:push, result(id, nil), put_in(state.follows[id], kind)}

    defp answer(
           %{"type" => "assist_pipeline/pipeline/subscribe", "id" => id},
           %{lists: %{"assistants" => :refused}} = state
         ),
         do: {:push, error(id, "unknown_command", "Unknown command."), state}

    # All of them come as one change, and with none this change is empty.
    defp answer(%{"type" => "assist_pipeline/pipeline/subscribe", "id" => id}, state) do
      all = Map.get(state.lists, "assistants", [])
      changes = for one <- all, do: %{change_type: "added", pipeline_id: one["id"], item: one}
      state = put_in(state.follows[id], :assistants)
      {:push, [result(id, nil), text(%{id: id, type: "event", event: changes})], state}
    end

    defp answer(%{"type" => "config/area_registry/list"} = message, state),
      do: list("area", message, state)

    defp answer(%{"type" => "config/device_registry/list"} = message, state),
      do: list("device", message, state)

    defp answer(%{"type" => "config/entity_registry/list"} = message, state),
      do: list("entity", message, state)

    defp answer(
           %{"type" => "config/entity_registry/get", "id" => id, "entity_id" => entity},
           state
         ) do
      case Enum.find(state.states, &(&1.entity_id == entity)) do
        %{entry: entry} -> {:push, result(id, %{config_entry_id: entry}), state}
        _not_there -> {:push, error(id, "not_found", "Entity not found"), state}
      end
    end

    defp answer(%{"type" => "config/area_registry/create", "name" => "Taken", "id" => id}, state),
      do: {:push, error(id, "invalid_info", "The name Taken (taken) is already in use"), state}

    defp answer(
           %{"type" => "auth/current_user", "id" => id},
           %{lists: %{"people" => [%{"id" => "anna", "group_ids" => groups}]}} = state
         ) do
      anna = %{id: "anna", name: "Anna", is_admin: "system-admin" in groups}
      {:push, result(id, anna), state}
    end

    defp answer(%{"type" => "camera/webrtc/offer", "id" => id} = message, state) do
      send(state.test, {:offer, self(), message})
      {:push, [result(id, nil), text(%{id: id, type: "event", event: %{type: "session"}})], state}
    end

    defp answer(
           %{"type" => "camera/webrtc/get_client_config", "id" => id},
           %{lists: %{"channel" => :refused}} = state
         ),
         do: {:push, error(id, "webrtc_get_client_config_failed", "No WebRTC"), state}

    defp answer(%{"type" => "camera/webrtc/get_client_config", "id" => id}, state) do
      channel = for {"channel", name} <- state.lists, into: %{}, do: {:dataChannel, name}
      {:push, result(id, Map.put(channel, :configuration, %{iceServers: []})), state}
    end

    defp answer(%{"type" => "auth/current_user", "id" => id}, state),
      do: {:push, result(id, %{id: "anna", name: "Anna"}), state}

    defp answer(
           %{"type" => "config/auth/list", "id" => id},
           %{lists: %{"people" => people}} = state
         ),
         do: {:push, result(id, people), state}

    defp answer(%{"type" => "config/auth/list", "id" => id}, state),
      do: {:push, error(id, "unauthorized", "Unauthorized"), state}

    defp answer(%{"type" => "config/" <> _change, "id" => id} = message, state) do
      send(state.test, {:asked, message})
      {:push, result(id, %{area_id: "attic"}), state}
    end

    defp answer(%{"type" => "call_service", "service" => "break", "id" => id}, state),
      do: {:push, error(id, "home_assistant_error", "The speaker does not answer"), state}

    # For an error that it did not expect, Home Assistant gives the words of that error.
    defp answer(%{"type" => "call_service", "service" => "crash", "id" => id}, state),
      do: {:push, error(id, "unknown_error", "readexactly() called"), state}

    # Home Assistant gives the answer of an action only when the question wants it.
    defp answer(
           %{"type" => "call_service", "service" => "get_forecasts", "return_response" => true} =
             message,
           state
         ) do
      %{"id" => id, "target" => %{"entity_id" => entity}} = message
      forecast = [%{datetime: "2026-02-03T21:00:00", condition: "fog"}]
      {:push, result(id, %{context: %{}, response: %{entity => %{forecast: forecast}}}), state}
    end

    defp answer(%{"type" => "call_service", "id" => id} = message, state) do
      send(state.test, {:asked, message})
      {:push, result(id, %{context: %{}}), state}
    end

    defp list(list, %{"id" => id}, state) do
      send(state.test, {:asked_for, list})

      answer =
        if state.lists == :refused,
          do: error(id, "unknown_command", "Unknown command."),
          else: result(id, state.lists[list] || [])

      if state.held,
        do: {:ok, %{state | held: [answer | state.held]}},
        else: {:push, answer, state}
    end

    defp news(kind, data, state), do: to_followers(kind, %{event_type: kind, data: data}, state)

    defp to_followers(kind, event, state),
      do: for({id, ^kind} <- state.follows, do: text(%{id: id, type: "event", event: event}))

    defp result(id, result), do: text(%{id: id, type: "result", success: true, result: result})

    defp error(id, code, message) do
      error = %{code: code, message: message}
      text(%{id: id, type: "result", success: false, error: error})
    end

    defp text(message), do: {:text, Jason.encode!(message)}
  end
end
