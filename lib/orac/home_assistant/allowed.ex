defmodule Orac.HomeAssistant.Allowed do
  @moduledoc """
  What Orac may ask of Home Assistant. The house looks at this list just before each action goes out, and
  `Orac.HomeAssistant.intent/3` does the same for an intent.

  Everybody on the home network can open the page, with no sign-in, and Claude presses the same keys. So nothing on this
  list opens the house or changes who can get in. There is no lock, no door, no garage, no gate and no valve on it, no
  alarm and no camera.

  A scene, a script, an automation and a helper can do all of that too, eg unlock a door. So none of them is here either.

  A player gets the keys of a remote, and nothing that begins to play. With `media_player.play_media`, somebody could make a
  speaker say anything.

  An intent is what a person can say to Home Assistant's own assistant. Its address takes every one of them, also
  `HassTurnOff`, and that one opens a lock. So only the ones for timers are here.

  No file can add to the list. A thing whose file says `type: tv` and names a lock is still a lock here.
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

  @intents ~w(HassStartTimer HassTimerStatus HassIncreaseTimer HassDecreaseTimer HassPauseTimer HassUnpauseTimer
              HassCancelTimer HassCancelAllTimers)

  # A new timer can also take `conversation_command`, and at its end Home Assistant then does what that says.
  @fields [:name, :seconds, :start_seconds]

  # Home Assistant takes several IDs in one text, with a comma between them. An action here is for one entity.
  @one_id ~r/\A([a-z0-9_]+)\.[a-z0-9_]+\z/

  @doc "Whether this action is on the list."
  @spec allowed?(HomeAssistant.action()) :: boolean()
  def allowed?(%{service: service, entity: entity}) do
    case Regex.run(@one_id, entity) do
      [_id, kind] -> service in Map.get(@allowed, kind, [])
      nil -> false
    end
  end

  @doc "Whether this intent is on the list, with no other field than those that a timer needs."
  @spec intent?(name :: String.t(), fields :: map()) :: boolean()
  def intent?(name, fields), do: name in @intents and Map.keys(fields) -- @fields == []
end
