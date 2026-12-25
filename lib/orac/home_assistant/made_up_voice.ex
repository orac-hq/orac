defmodule Orac.HomeAssistant.MadeUpVoice do
  @moduledoc """
  The voice device of the made-up house, in the words of Home Assistant. `Orac.HomeAssistant.StandIn` has it.

  It stands in the bedroom, and it has the parts of a Home Assistant Voice that count for an alarm. It rings at the end of a timer,
  until a person stops it there. A real one also stops by itself after 15 minutes.
  """

  @area "bedroom"
  @device "bedroom-voice"
  @satellite "assist_satellite.bedroom_voice"
  @ringing "switch.bedroom_voice_timer_ringing"

  @typedoc "When it came to the house, and whether it rings, and since when that is so."
  @type t :: %{since: DateTime.t(), rings?: boolean(), changed: DateTime.t()}

  @doc "A quiet one, at this time."
  @spec new(DateTime.t()) :: t()
  def new(now), do: %{since: now, rings?: false, changed: now}

  @doc "The same, from the moment at which it begins to ring or stops."
  @spec ring(t(), boolean(), DateTime.t()) :: t()
  def ring(voice, rings?, now), do: %{voice | rings?: rings?, changed: now}

  @doc "Its ID in Home Assistant, for a timer."
  @spec device() :: String.t()
  def device, do: @device

  @doc "Its entities, each with its name, its own name and its area. In a house with no bedroom, there are none."
  @spec entities(areas :: [String.t()]) :: [
          {entity :: String.t(), own_name :: String.t(), area :: String.t()}
        ]
  def entities(areas) do
    for {entity, own_name} <- [
          {@satellite, "Assist satellite"},
          {"media_player.bedroom_voice", "Media player"},
          {"timer_list.bedroom_voice", "Timers"},
          {@ringing, "Timer ringing"},
          {"switch.bedroom_voice_mute", "Mute"},
          {"light.bedroom_voice_led_ring", "LED Ring"}
        ],
        @area in areas,
        do: {entity, own_name, @area}
  end

  @doc "What it says of itself."
  @spec states(t()) :: [map()]
  def states(%{since: since, rings?: rings?, changed: changed}) do
    sound = %{"volume_level" => 0.4, "is_volume_muted" => false}

    [
      state(@satellite, "idle", since),
      state("media_player.bedroom_voice", "idle", since, sound),
      state("timer_list.bedroom_voice", "0", since),
      state(@ringing, if(rings?, do: "on", else: "off"), changed),
      state("switch.bedroom_voice_mute", "off", since),
      state("light.bedroom_voice_led_ring", "off", since)
    ]
  end

  defp state(entity, state, changed, attributes \\ %{}) do
    %{
      "entity_id" => entity,
      "state" => state,
      "last_changed" => DateTime.to_iso8601(changed),
      "attributes" => attributes
    }
  end
end
