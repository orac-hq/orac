defmodule Orac.Chat.WordsTest do
  use ExUnit.Case, async: true

  alias Orac.Chat.Words

  @tuesday ~N[2026-02-03 20:00:00]

  test "success: a question names what a yes turns off or on, and its room" do
    for {device, way, question} <- [
          {nil, :off, "Turn off Kitchen?"},
          {"Freezer", :off, "Turn off Freezer in Kitchen?"},
          {"Kettle", :on, "Turn on Kettle in Kitchen?"}
        ],
        do: assert(Words.question(ask(device: device, way: way)) == question)
  end

  test "success: for anything else, it has the words of the button" do
    record = ask(text: "Record", device: "TV Box", way: nil)
    assert Words.question(record) == "Record on TV Box in Kitchen?"
    assert Words.question(ask(text: "Play Games", way: nil)) == "Play Games in Kitchen?"
  end

  test "success: several rooms share one question" do
    rooms = for room <- ["Kitchen", "Bedroom", "Loft"], do: ask(room: room)
    assert Words.question(Enum.take(rooms, 1)) == "Turn off Kitchen?"
    assert Words.question(Enum.take(rooms, 2)) == "Turn off Kitchen and Bedroom?"
    assert Words.question(rooms) == "Turn off Kitchen, Bedroom, and Loft?"
  end

  # A thing that is off is not left on, and nobody knows it of a TV behind a hub.
  test "success: after a no, they say only what the app knows" do
    for {way, off?, words} <- [
          {:off, false, "Left on"},
          {:off, true, "Not turned off"},
          {:on, true, "Left off"},
          {:on, false, "Not turned on"},
          {nil, false, "Not done"},
          {nil, true, "Not done"}
        ],
        do: assert({way, off?, Words.after_no(way, off?)} == {way, off?, words})
  end

  test "success: a time has its day only when it is a day away or more" do
    for {off_at, words} <- [
          {~N[2026-02-03 22:15:00], "until 22:15"},
          {~N[2026-02-04 01:05:00], "until 01:05"},
          {~N[2026-02-04 19:59:59], "until 19:59"},
          {~N[2026-02-04 20:00:00], "until Wed 20:00"}
        ],
        do: assert(Words.until(off_at, @tuesday) == words)
  end

  # A line of the kind `:ask`: the Off of the kitchen, with these changes.
  defp ask(changes) do
    ask = %{id: 1, kind: :ask, room: "Kitchen", device: nil, text: "Off", way: :off}
    Map.merge(ask, Map.new([on?: true, answer: nil] ++ changes))
  end
end
