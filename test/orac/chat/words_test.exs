defmodule Orac.Chat.WordsTest do
  use ExUnit.Case, async: true

  alias Orac.Chat.{Call, Words}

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

  test "success: for an activity that turns rooms off, the question names all of them" do
    night = ask(room: "Home", text: "Good Night", goes_off: ["Kitchen", "Loft", "Freezer"])
    assert Words.question(night) == "Turn off Kitchen, Loft, and Freezer?"
    assert Words.place(night) == "Kitchen, Loft, and Freezer"

    # Its yes also starts something, so its no is about more than the room.
    party = ask(text: "Party", way: nil, goes_off: ["Loft"])
    assert Words.question(party) == "Start Party and turn off Loft?"
    assert Words.place(party) == "Kitchen"
  end

  test "success: one question for several of them has each name once" do
    asks = [ask([]), ask(room: "Home", goes_off: ["Loft", "Kitchen"]), ask(room: "Bedroom")]
    assert Words.question(asks) == "Turn off Kitchen, Loft, and Bedroom?"
  end

  test "success: one question for several things names each of them with its room" do
    [aquarium, router, pump, fan] =
      for {device, room} <- [
            {"Aquarium", "Den"},
            {"Router", "Den"},
            {"Pump", "Garden"},
            {"Fan", "Loft"}
          ],
          do: ask(device: device, room: room)

    for {asks, things} <- [
          {[aquarium], "Aquarium in Den"},
          {[aquarium, router], "Aquarium and Router in Den"},
          {[aquarium, pump], "Aquarium in Den and Pump in Garden"},
          {[aquarium, pump, router], "Aquarium and Router in Den, and Pump in Garden"},
          {[aquarium, router, pump, fan],
           "Aquarium and Router in Den, Pump in Garden, and Fan in Loft"}
        ],
        do: assert(Words.question(asks) == "Turn off #{things}?")
  end

  test "success: a question about the shopping list has all that would change" do
    for {add, take_off, question} <- [
          {["milk", "tea"], [], "Put milk and tea on the shopping list?"},
          {[], ["Bread"], "Take Bread off the shopping list?"},
          {["rice milk"], ["Milk"], "Put rice milk on the shopping list, and take Milk off?"}
        ] do
      ask = Words.ask(%Call{id: "call_1", act: :list, add: add, take_off: take_off}, [], @tuesday)
      assert Words.question(ask) == question
      assert Words.place(ask) == "Shopping list"
      assert Words.after_no(ask.way, not ask.on?) == "Not done"
    end
  end

  test "success: a question about a timer says which one it is" do
    call = %Call{id: "call_1", act: :timer, timer: %{do: :stop, seconds: 0, name: "Pasta"}}
    ask = Words.ask(call, [], @tuesday)
    assert Words.question(ask) == "Stop the Pasta timer?"
    assert Words.place(ask) == "Timer"
    assert Words.after_no(ask.way, not ask.on?) == "Not done"
  end

  test "success: a question about a search has all that goes to the web" do
    for {question, asks} <- [
          {"How long do eggs keep?", "Search the web: How long do eggs keep?"},
          {"Recipe with eggs and bread", "Search the web: Recipe with eggs and bread?"}
        ] do
      ask = Words.ask(%Call{id: "call_1", act: :search, question: question}, [], @tuesday)
      assert Words.question(ask) == asks
      assert Words.place(ask) == "Web"
      assert Words.after_no(ask.way, not ask.on?) == "Not done"
    end
  end

  test "success: a question about an alarm has its time and its room" do
    wish = %{
      do: :set,
      time: ~T[07:00:00],
      old_time: nil,
      day: :tomorrow,
      old_day: nil,
      each: [],
      from: nil,
      but: [],
      minutes: nil,
      room: "home/loft",
      either_half?: false,
      until: [],
      times: [],
      these: nil
    }

    rooms = [%{id: "home/kitchen", name: "Kitchen"}, %{id: "home/loft", name: "Loft"}]
    call = %Call{id: "call_1", act: :alarm, alarm: wish}
    ask = Words.ask(call, rooms, @tuesday)
    assert Words.question(ask) == "Set an alarm for seven tomorrow morning in Loft?"
    assert Words.place(ask) == "Alarm"
    assert Words.after_no(ask.way, not ask.on?) == "Not done"

    # One that Orac has found in another room.
    seven = %{
      rings: ~N[2026-02-04 07:00:00],
      days: 1,
      early?: false,
      each: [],
      except: [],
      room: "Kitchen",
      here?: false
    }

    ask = Words.ask(%{call | alarm: %{wish | do: :cancel}, elsewhere: [seven]}, rooms, @tuesday)
    assert Words.question(ask) == "Cancel the alarm for seven tomorrow morning in Kitchen?"
  end

  test "success: a line about an alarm has its room, when that is known" do
    did = %{kind: :did, room: "Loft", device: "Alarm"}
    assert Words.place(did) == "Loft, Alarm"
    assert Words.place(%{did | room: nil}) == "Alarm"
  end

  test "success: a page has a line for each thing that a call did to the shopping list" do
    change = %{added: ["milk", "tea"], taken_off: ["Bread"], failed: ["6 eggs"], there: ["jam"]}

    assert Words.listed(change) == [
             {"Added milk and tea", :ok},
             {"Took off Bread", :ok},
             {"6 eggs", :failed}
           ]

    assert Words.listed(%{added: [], taken_off: [], failed: [], there: ["jam"]}) == []
  end

  # Only a person can do something about the key, the credit and the connection of Claude.
  test "failure: after a search that did not work, they name Claude only when that needs something" do
    for {reason, words} <- [
          other: "The search did not work.",
          too_much: "The search did not work.",
          no_key: "Claude is not set up yet.",
          no_money: "Claude has no credit left.",
          no_internet: "Claude cannot be reached.",
          limit: "Orac has done enough for today. All buttons still work."
        ],
        do: assert({reason, Words.no_search(reason)} == {reason, words})
  end

  test "success: a question of Claude comes behind the sentence for what is missing" do
    assert Words.not_all("") == "Orac could not do all of that."
    assert Words.not_all("Which one?") == "Orac could not do all of that. Which one?"
    assert Words.not_that("") == "Orac could not do that."
    assert Words.not_that("Which one?") == "Orac could not do that. Which one?"
  end

  # "Seven" can be in the morning or in the evening, and Orac says it as the person did.
  test "success: a time of the clock has the half of the day only when that is known" do
    for {times, words} <- [
          {[[420, 1140]], "seven"},
          {[[1170]], "half past seven in the evening"},
          {[[420, 1140], [510, 1230]], "seven or half past eight"}
        ],
        do: assert({times, Words.times(times, "or")} == {times, words})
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
    Map.merge(ask, Map.new([goes_off: [], on?: true, answer: nil] ++ changes))
  end
end
