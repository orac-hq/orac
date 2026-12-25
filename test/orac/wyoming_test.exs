defmodule Orac.WyomingTest do
  use ExUnit.Case, async: true

  alias Orac.Wyoming

  # As the library of Home Assistant writes them.
  @describe ~s({"type": "describe", "version": "1.11.0"}\n)
  @said ~s({"text": "Kaffeemaschine für Zoë an", "context": {"conversation_id": "01AB"}})
  @transcript ~s({"type": "transcript", "version": "1.11.0", "data_length": #{byte_size(@said)}}\n) <>
                @said

  @heard {"transcript",
          %{"text" => "Kaffeemaschine für Zoë an", "context" => %{"conversation_id" => "01AB"}}}

  test "success: an event has its data behind its line, in the line, or none" do
    assert Wyoming.read(@transcript) == {:ok, [@heard], ""}
    assert Wyoming.read(@describe) == {:ok, [{"describe", %{}}], ""}

    in_the_line =
      ~s({"type": "ping", "data": {"text": "1", "more": 1}, "data_length": 13}\n{"text": "2"})

    assert Wyoming.read(in_the_line) == {:ok, [{"ping", %{"text" => "2", "more" => 1}}], ""}
  end

  test "success: several events can come at once" do
    assert Wyoming.read(@describe <> @transcript <> @describe) ==
             {:ok, [{"describe", %{}}, @heard, {"describe", %{}}], ""}
  end

  test "success: an event can come in any two pieces" do
    for size <- 0..(byte_size(@transcript) - 1) do
      <<first::binary-size(^size), second::binary>> = @transcript
      assert {:ok, [], ^first} = Wyoming.read(first)
      assert Wyoming.read(first <> second) == {:ok, [@heard], ""}
    end
  end

  test "success: a sound comes with its event, and the next one begins behind it" do
    sound =
      ~s({"type": "audio-chunk", "data": {"rate": 16000}, "payload_length": 4}\n) <>
        <<0, 10, 13, 255>>

    assert Wyoming.read(sound <> @describe) ==
             {:ok, [{"audio-chunk", %{"rate" => 16_000}, <<0, 10, 13, 255>>}, {"describe", %{}}],
              ""}
  end

  test "invariant: what Orac writes is what the other side reads" do
    events = [{"handled", %{"text" => "Zoë’s lamp\nis on: 60 %"}}, {"pong", %{}}]
    bytes = events |> Enum.map(&Wyoming.write/1) |> IO.iodata_to_binary()
    assert Wyoming.read(bytes) == {:ok, events, ""}
  end

  for {what, bytes} <- [
        {"a request of a browser", "GET / HTTP/1.1\r\n"},
        {"an empty line", "\n"},
        {"JSON with no type", ~s({"data": {}}\n)},
        {"a size below zero", ~s({"type": "ping", "data_length": -1}\n)},
        {"a size in words", ~s({"type": "ping", "payload_length": "four"}\n)},
        {"data that are no object", ~s({"type": "ping", "data": [1]}\n)},
        {"more data that are none", ~s({"type": "ping", "data_length": 2}\n42)},
        {"an event with no end", String.duplicate("a", 70_000)},
        {"one that says how long it is",
         ~s({"type": "audio-chunk", "payload_length": 10000000}\n) <>
           String.duplicate("a", 70_000)}
      ] do
    test "failure: #{what} is no event" do
      assert Wyoming.read(unquote(bytes)) == :error
    end
  end
end
