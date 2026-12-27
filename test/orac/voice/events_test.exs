defmodule Orac.Voice.EventsTest do
  use ExUnit.Case, async: true

  alias Orac.Voice.Events

  test "success: a sentence comes with its conversation, and with what heard it" do
    puck = "assist_satellite.den_puck"
    context = %{"conversation_id" => "01AB", "satellite_id" => puck, "device_id" => "a-device"}
    known = %{text: "Louder", conversation: "01AB", satellite: puck, device: "a-device"}
    unknown = %{text: "Louder", conversation: nil, satellite: nil, device: nil}

    for {data, sentence} <- [
          {%{"context" => context}, known},
          {%{"context" => %{}}, unknown},
          {%{}, unknown}
        ],
        do:
          assert(
            Events.read({"transcript", Map.put(data, "text", "Louder")}) == {:sentence, sentence}
          )
  end

  test "success: a command is in English when Home Assistant names no language" do
    assert Events.read({"transcribe", %{"language" => "de"}}) == {:command, "de"}
    assert Events.read({"transcribe", %{}}) == {:command, "en"}
  end

  # `Orac.Voice.Ear` counts the time by the number of bytes.
  test "invariant: a sound counts only in the one form that Orac can hear" do
    form = %{"rate" => 16_000, "width" => 2, "channels" => 1}
    assert Events.read({"audio-chunk", form, <<1, 2>>}) == {:sound, <<1, 2>>}

    for other <- [%{form | "rate" => 8_000}, %{form | "width" => 4}, %{form | "channels" => 2}] do
      assert {other, Events.read({"audio-chunk", other, <<1, 2>>})} == {other, :unknown}
    end
  end

  test "success: what Orac does not know is no error" do
    for event <- [
          {"synthesize", %{"text" => "Louder"}},
          {"transcript", %{"text" => nil}},
          {"audio-chunk", %{"rate" => 16_000, "width" => 2, "channels" => 1}}
        ],
        do: assert({event, Events.read(event)} == {event, :unknown})
  end
end
