defmodule Orac.HomeAssistant.Wire do
  @moduledoc """
  The messages of Home Assistant's WebSocket API, as far as Orac needs them: what to send, and what an answer says. Nothing
  here has a connection. `Orac.HomeAssistant.Link` has the one of the house, `Orac.HomeAssistant.OneQuestion` one for a single
  question, and `Orac.Cameras.Picture` one for the picture of a camera.

  This module also holds back what the rest of Orac must not have:

  - The settings of Home Assistant have the name of the house and its place on the map too. `region/1` takes the country, the
    time zone and the language out of them, and nothing else.
  - The words of an error about a picture can have the password of the camera. `of_a_picture/1` takes only its code.
  - Each device and each app can write what it wants into a name. `in_one_line/1` makes one short line of it.

  The API is at https://developers.home-assistant.io/docs/api/websocket. Every message after the sign-in has a number, and the
  answer to it has the same one.
  """

  alias Orac.HomeAssistant
  alias Orac.OneLine

  # The three lists of what Home Assistant has, each with its name there.
  @lists %{areas: "area_registry", devices: "device_registry", entities: "entity_registry"}
  @changes for {_list, name} <- @lists, do: name <> "_updated"

  # In characters. Nobody reads a longer name.
  @longest 200

  @typedoc "One of the lists that `Orac.HomeAssistant.Inventory` reads."
  @type which :: :areas | :devices | :entities

  @type message ::
          :sign_in_first
          | :signed_in
          | {:sign_in_refused, String.t()}
          | {:state, String.t(), HomeAssistant.report()}
          | {:gone, String.t()}
          | {:removed, area_id_or_entity :: String.t()}
          | :other_lists
          | :other_settings
          | {:assistants, [{how :: String.t(), assistant :: map()}]}
          | {:answer, pos_integer(),
             {:ok, term()} | {:error, String.t() | {:unexpected, String.t()}}}
          | {:pong, pos_integer()}
          | :of_no_use

  @doc "Where this API is, for a Home Assistant whose pages are at this address, eg `http://homeassistant.local:8123`."
  @spec address(home_assistant :: String.t()) :: String.t()
  def address(home_assistant),
    do: String.replace_prefix(home_assistant, "http", "ws") <> "/api/websocket"

  @spec sign_in(String.t()) :: map()
  def sign_in(token), do: %{type: "auth", access_token: token}

  @doc "Asks for each change of a state from now on."
  @spec follow_states(pos_integer()) :: map()
  def follow_states(id), do: %{id: id, type: "subscribe_events", event_type: "state_changed"}

  @doc "Asks for every state as it is now."
  @spec all_states(pos_integer()) :: map()
  def all_states(id), do: %{id: id, type: "get_states"}

  @doc "Every one of these lists."
  @spec lists() :: [which()]
  def lists, do: Map.keys(@lists)

  @doc "Asks for one of them as it is now."
  @spec all_of(pos_integer(), which()) :: map()
  def all_of(id, list), do: %{id: id, type: "config/#{@lists[list]}/list"}

  @doc "Asks for each change of one of them from now on. The message about it does not have the new entries."
  @spec follow_list(pos_integer(), which()) :: map()
  def follow_list(id, list),
    do: %{id: id, type: "subscribe_events", event_type: @lists[list] <> "_updated"}

  @doc "Asks for the settings of Home Assistant. `region/1` reads them."
  @spec settings(pos_integer()) :: map()
  def settings(id), do: %{id: id, type: "get_config"}

  @doc "Asks for each change of them from now on."
  @spec follow_settings(pos_integer()) :: map()
  def follow_settings(id),
    do: %{id: id, type: "subscribe_events", event_type: "core_config_updated"}

  @doc "Asks for each change of a voice assistant from now on. The first message about it has all that are there."
  @spec follow_assistants(pos_integer()) :: map()
  def follow_assistants(id), do: %{id: id, type: "assist_pipeline/pipeline/subscribe"}

  @doc "The country, the time zone and the language in these settings, and nothing else of them."
  @spec region(map()) :: HomeAssistant.region()
  def region(settings) do
    %{
      country: settings["country"],
      time_zone: settings["time_zone"],
      language: settings["language"]
    }
  end

  @doc "Asks anything else that the API has."
  @spec question(pos_integer(), type :: String.t(), fields :: map()) :: map()
  def question(id, type, fields), do: Map.merge(fields, %{id: id, type: type})

  @doc """
  Asks for the picture of a camera, with the offer of a phone. `of_a_picture/1` reads what comes then. When the connection ends, Home
  Assistant is done with this picture.
  """
  @spec picture(pos_integer(), entity :: String.t(), offer :: String.t()) :: map()
  def picture(id, entity, offer),
    do: %{id: id, type: "camera/webrtc/offer", entity_id: entity, offer: offer}

  @spec ping(pos_integer()) :: map()
  def ping(id), do: %{id: id, type: "ping"}

  @doc """
  Whether an action goes to a device by its entry in the config of Home Assistant, and not by an entity. The own
  actions for an Apple TV do.
  """
  @spec by_entry?(HomeAssistant.action()) :: boolean()
  def by_entry?(%{service: service}), do: String.starts_with?(service, "apple_tv.")

  @doc "Asks what the registry has about an entity. The entry of its device is in the answer, as `config_entry_id`."
  @spec look_up(pos_integer(), String.t()) :: map()
  def look_up(id, entity), do: %{id: id, type: "config/entity_registry/get", entity_id: entity}

  @doc "Does an action, with the entity that it names."
  @spec call(pos_integer(), HomeAssistant.action()) :: map()
  def call(id, %{entity: entity, data: data} = action),
    do: id |> call_service(action, data) |> Map.put(:target, %{entity_id: entity})

  @doc "Does an action with the device that has this entry. Home Assistant refuses one that names an entity too."
  @spec call_by_entry(pos_integer(), HomeAssistant.action(), entry :: String.t()) :: map()
  def call_by_entry(id, %{data: data} = action, entry),
    do: call_service(id, action, Map.put(data, :config_entry_id, entry))

  defp call_service(id, %{service: service}, data) do
    [domain, name] = String.split(service, ".", parts: 2)
    %{id: id, type: "call_service", domain: domain, service: name, service_data: data}
  end

  @doc "What a message from Home Assistant says."
  @spec read(map()) :: message()
  def read(%{"type" => "auth_required"}), do: :sign_in_first
  def read(%{"type" => "auth_ok"}), do: :signed_in
  def read(%{"type" => "auth_invalid", "message" => message}), do: {:sign_in_refused, message}
  def read(%{"type" => "pong", "id" => id}), do: {:pong, id}

  def read(%{"type" => "result", "id" => id, "success" => true, "result" => result}),
    do: {:answer, id, {:ok, result}}

  def read(%{"type" => "result", "id" => id, "success" => false, "error" => error}),
    do: {:answer, id, {:error, why(error)}}

  def read(%{
        "type" => "event",
        "event" => %{"event_type" => "state_changed", "data" => %{"entity_id" => id} = data}
      }) do
    case data["new_state"] do
      nil -> {:gone, id}
      state -> {:state, id, report(state)}
    end
  end

  def read(%{
        "type" => "event",
        "event" => %{
          "event_type" => "area_registry_updated",
          "data" => %{"action" => "remove", "area_id" => id}
        }
      }),
      do: {:removed, id}

  def read(%{
        "type" => "event",
        "event" => %{
          "event_type" => "entity_registry_updated",
          "data" => %{"action" => "remove", "entity_id" => entity}
        }
      }),
      do: {:removed, entity}

  def read(%{"type" => "event", "event" => %{"event_type" => type}}) when type in @changes,
    do: :other_lists

  def read(%{"type" => "event", "event" => %{"event_type" => "core_config_updated"}}),
    do: :other_settings

  # Only the voice assistants come as a list of changes.
  def read(%{"type" => "event", "event" => [%{"pipeline_id" => _id} | _more] = changes}),
    do: {:assistants, for(%{"change_type" => how, "item" => item} <- changes, do: {how, item})}

  def read(_message), do: :of_no_use

  @doc """
  What a message says on a connection that is only for the picture of a camera (`picture/3`).

  Of an error, it is only the code. The words beside it can have the address of the camera, with the password in it.
  """
  @spec of_a_picture(map()) ::
          :sign_in_first
          | :signed_in
          | {:sign_in_refused, String.t()}
          | {:answer, sdp :: String.t()}
          | {:candidate, map()}
          | {:error, code :: String.t()}
          | :of_no_use
  def of_a_picture(%{"type" => "auth_" <> _sign_in} = message), do: read(message)

  def of_a_picture(%{"type" => "result", "success" => false} = message),
    do: {:error, code(message["error"])}

  def of_a_picture(%{"type" => "event", "event" => %{"type" => "error"} = error}),
    do: {:error, code(error)}

  def of_a_picture(%{"event" => %{"type" => "answer", "answer" => "" <> sdp}}), do: {:answer, sdp}

  def of_a_picture(%{"event" => %{"type" => "candidate", "candidate" => %{} = candidate}}),
    do: {:candidate, candidate}

  def of_a_picture(_message), do: :of_no_use

  # A code is one word of a program, eg `go2rtc_webrtc_offer_failed`.
  defp code(%{"code" => "" <> code}),
    do: if(code =~ ~r/\A[a-z0-9_]{1,60}\z/, do: code, else: "an error with no code")

  defp code(_nothing), do: "an error with no code"

  @doc """
  Whether Home Assistant has loaded or lost something that a voice assistant uses, eg a speech-to-text. The state of one also
  changes each time that somebody speaks to it, and that does not count.
  """
  @spec other_voices?(map()) :: boolean()
  def other_voices?(%{
        "type" => "event",
        "event" => %{"event_type" => "state_changed", "data" => %{"entity_id" => id} = data}
      }) do
    String.starts_with?(id, ["stt.", "conversation."]) and
      loaded?(data["old_state"]) != loaded?(data["new_state"])
  end

  def other_voices?(_message), do: false

  # For a thing that is not loaded, Home Assistant itself fills in a state.
  defp loaded?(nil), do: false
  defp loaded?(%{"attributes" => %{"restored" => true}}), do: false
  defp loaded?(_state), do: true

  # Home Assistant has a fixed sentence for each error that it knows. For any other one it gives the words of the code that
  # broke, and those can repeat a part of the action.
  defp why(%{"code" => "unknown_error", "message" => words}), do: {:unexpected, words}
  defp why(%{"message" => sentence}), do: sentence

  @doc """
  A name or a title as one line of up to #{@longest} characters. Each device and each app can write there what it wants, also a line
  break.
  """
  @spec in_one_line(String.t()) :: String.t()
  def in_one_line(text) do
    text
    |> String.slice(0, @longest)
    |> OneLine.of()
    |> String.split()
    |> Enum.join(" ")
  end

  @doc """
  The name of an entity that a person sees, in one line. With no name of its own, it is the last part of its id, as in Home
  Assistant.
  """
  @spec name(entity :: String.t(), HomeAssistant.report()) :: String.t()
  def name(entity, %{attributes: %{"friendly_name" => "" <> text}}),
    do: with("" <- in_one_line(text), do: by_its_id(entity))

  def name(entity, _report), do: by_its_id(entity)

  defp by_its_id(entity) do
    [_domain, id] = String.split(entity, ".", parts: 2)
    String.replace(id, "_", " ")
  end

  @doc """
  What an entity says of itself, or `nil` while its device is not there. After a start, Home Assistant itself fills in for
  each device that it still waits for.

  `inputs` has the names of what a TV can show, eg its sockets and its apps. It is `nil` while nobody says them, eg while the
  TV is away.
  """
  @spec said(entity :: String.t(), HomeAssistant.report()) ::
          %{name: String.t(), class: String.t() | nil, inputs: [String.t()] | nil} | nil
  def said(_entity, %{attributes: %{"restored" => true}}), do: nil

  def said(entity, %{attributes: attributes} = report) do
    inputs = with [] <- attributes["source_list"], do: nil
    %{name: name(entity, report), class: attributes["device_class"], inputs: inputs}
  end

  @doc "The report on an entity, from its state as Home Assistant sends it."
  @spec report(map()) :: HomeAssistant.report()
  def report(%{"state" => state, "attributes" => attributes} = entity),
    do: %{state: state, attributes: attributes, since: moment(entity["last_changed"])}

  # Another level or another title does not change this moment, only another state does.
  defp moment("" <> text) do
    case DateTime.from_iso8601(text) do
      {:ok, moment, _offset} -> moment
      {:error, _reason} -> nil
    end
  end

  defp moment(_nobody_says_it), do: nil
end
