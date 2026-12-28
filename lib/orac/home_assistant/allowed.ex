defmodule Orac.HomeAssistant.Allowed do
  @moduledoc """
  What Orac may ask of Home Assistant. The house looks at this list just before each action goes out. `Orac.HomeAssistant.intent/3`
  does the same for an intent, and `Orac.HomeAssistant.ask/2` for a question.

  Everybody on the home network can open the page, with no sign-in, and Claude presses the same keys. So this list has no
  lock, no door, no garage, no gate and no valve, no alarm and no camera, and nothing that changes who can get in. A switch
  can still open a gate, and Home Assistant does not say so. An administrator says it when Orac asks what the switch is. From
  then on, only the page `Files` has it (`Orac.SetUp`).

  A scene, a script, an automation and a helper can do all of that too, eg unlock a door. So none of them is here either.

  A player gets the keys of a remote, and nothing that gives it something to play. With `media_player.play_media`, somebody
  could make a speaker say anything.

  An intent is what a person can say to Home Assistant's own assistant. Its address takes every one of them, also
  `HassTurnOff`, and that one opens a lock. So only the ones for timers are here.

  A question can do each of these things too, because one of them calls a service and another one runs a script. So the list has the
  few that Orac needs, each with the fields that it gives. With another field, a change of an entry there could turn off a smoke alarm.
  So Orac can change only the area in such an entry.

  No file can add to the list. A thing whose file says `type: tv` and names a lock is still a lock here.

  A few questions go past this list, because they can change nothing in the house: what the link asks for itself, eg every
  state, what the picture of a camera needs (`Orac.Cameras`), and who has signed in (`Orac.HomeAssistant.SignIn`). The same is
  true for the sound of a person (`Orac.HomeAssistant.words/3`).
  """

  alias Orac.HomeAssistant

  # What can go to an entity, by the first word of its ID.
  @allowed %{
    "light" => ~w(light.turn_on light.turn_off),
    "switch" => ~w(switch.turn_on switch.turn_off),
    "media_player" =>
      ~w(media_player.turn_on media_player.turn_off media_player.volume_set media_player.volume_mute
         media_player.select_source media_player.media_play media_player.media_pause
         media_player.media_play_pause media_player.media_stop media_player.media_previous_track
         media_player.media_next_track webostv.button),
    "remote" => ~w(remote.turn_on remote.turn_off remote.send_command apple_tv.set_keyboard_text)
  }

  # What a question can call: the shopping list, the weather, the old sounds of the voice, the card of Orac there, and the sound of a
  # speaker before an alarm. Each one has the first word of the ID of what it goes to, or `nil` when it names no entity.
  @calls %{
    "media_player.volume_mute" => "media_player",
    "media_player.volume_set" => "media_player",
    "todo.add_item" => "todo",
    "todo.remove_item" => "todo",
    "weather.get_forecasts" => "weather",
    "tts.clear_cache" => nil,
    "homeassistant.reload_config_entry" => nil
  }

  # Each other question, with the fields that it can have.
  @questions %{
    "get_states" => [],
    "todo/item/list" => [:entity_id],
    "stt/engine/list" => [],
    "assist_pipeline/pipeline/list" => [],
    "config_entries/get" => [:domain],
    "config/auth/list" => [],
    "config/entity_registry/list" => [],
    "config/entity_registry/update" => [:entity_id, :area_id],
    "config/device_registry/update" => [:device_id, :area_id],
    "config/area_registry/create" => [:name]
  }

  @intents ~w(HassStartTimer HassTimerStatus HassIncreaseTimer HassDecreaseTimer HassPauseTimer HassUnpauseTimer
              HassCancelTimer HassCancelAllTimers)

  # A new timer can also take `conversation_command`, and at its end Home Assistant then does what that says.
  @fields [:name, :seconds, :start_seconds]

  # Home Assistant takes several IDs in one text, with a comma between them. An action here is for one entity.
  @one_id ~r/\A([a-z0-9_]+)\.[a-z0-9_]+\z/

  @doc "Whether this action is on the list."
  @spec allowed?(HomeAssistant.action()) :: boolean()
  def allowed?(%{service: service, entity: entity}),
    do: service in Map.get(@allowed, kind(entity), [])

  defp kind(entity) do
    case Regex.run(@one_id, entity) do
      [_id, kind] -> kind
      nil -> :none
    end
  end

  @doc "Whether this question is on the list, with its type and its fields as `Orac.HomeAssistant.ask/2` takes them."
  @spec question?(type :: String.t(), fields :: map()) :: boolean()
  def question?("call_service", %{domain: domain, service: name} = fields) do
    kind = with %{target: %{entity_id: entity}} <- fields, do: kind(entity), else: (_none -> nil)
    Map.fetch(@calls, "#{domain}.#{name}") == {:ok, kind}
  end

  def question?(type, fields) do
    case @questions do
      %{^type => allowed} -> Map.keys(fields) -- allowed == []
      _not_on_the_list -> false
    end
  end

  @doc "Whether this intent is on the list, with no other field than those that a timer needs."
  @spec intent?(name :: String.t(), fields :: map()) :: boolean()
  def intent?(name, fields), do: name in @intents and Map.keys(fields) -- @fields == []
end
