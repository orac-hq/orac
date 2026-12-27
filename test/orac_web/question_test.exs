defmodule OracWeb.QuestionTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Device, Remote, Room, Tile}
  alias OracWeb.Question

  @leave_on {"No, leave it on", "Yes, turn it off"}
  @leave_off {"No, leave it off", "Yes, turn it on"}

  describe "a push" do
    test "success: a freezer that is on asks before it goes off" do
      assert %{text: "Turn off Freezer?", answers: @leave_on, yes?: false} =
               push(thing(state: :on, turns: :off, push: :asks, asks: [:power, :power_off]))
    end

    test "success: a heater that is off asks before it goes on" do
      heater =
        thing(state: :off, off?: true, turns: :on, push: :asks, asks: [:power, :power_on])

      assert %{text: "Turn on Freezer?", answers: @leave_off} = push(heater)
    end

    # Both ways ask. In a group with one thing on and one off, a push turns it off, and its On asks too.
    test "invariant: the question says what the push does, also when the thing is on in part" do
      asks = [:power, :power_on, :power_off]
      in_part = thing(state: :on, turns: :off, push: :asks, asks: asks)
      assert %{text: "Turn off Freezer?"} = push(in_part)
    end

    test "success: after a push that failed, the question is still right" do
      failed = &push(thing(state: :failed, turns: &1, push: :asks, asks: [:power]))
      assert %{text: "Turn off Freezer?", answers: @leave_on} = failed.(:off)
      assert %{text: "Turn on Freezer?", answers: {"No", "Yes, turn it on"}} = failed.(:on)
    end

    test "success: the tile that turns a room off names the room" do
      off = %Tile{
        id: "den/off",
        name: "Off",
        state: :off,
        turns_off?: true,
        room_off?: true,
        asks?: true
      }

      assert %{text: "Turn off Den?", answers: @leave_on} = push(off)
      # A player there can still be awake, and one more push sends it to sleep.
      assert %{text: "Turn off Den?", answers: {"No", _yes}} = push(%{off | state: :on})

      # What runs there can be a thing with no Off, eg a Roku. Then the room is on.
      runs = [%{watching("roku") | tiles: [%{off | state: :on}]}]
      assert %{answers: @leave_on} = Question.new({:push, {"den", off.id}}, runs)
    end

    test "success: an activity asks by its name" do
      assert %{text: "Watch TV?", answers: {"No", "Yes"}} =
               push(%Tile{id: "den/watch-tv", name: "Watch TV", state: :off, asks?: true})
    end

    # Its name does not say that a freezer goes off, or that another room does.
    test "success: an activity that turns more off names all of that" do
      night = %Tile{id: "den/night", name: "Good Night", state: :off, asks?: true}

      both = %{night | turns_off?: true, goes_off: ["Den", "Freezer"]}
      assert %{text: "Turn off Den and Freezer?", answers: answers} = push(both)
      assert answers == {"No, leave them on", "Yes, turn them off"}
      assert %{answers: {"No", "Yes, turn them off"}} = push(%{both | state: :on})
      assert %{text: "Turn off Loft?", answers: @leave_on} = push(%{both | goes_off: ["Loft"]})

      assert %{text: "Start Good Night and turn off Freezer?", answers: {"No", "Yes"}} =
               push(%{night | goes_off: ["Freezer"]})
    end

    test "failure: what asks nobody has no question, and neither has what is gone" do
      assert push(thing(state: :off, push: :acts)) == nil
      assert Question.new({:push, {"den", "den/gone"}}, [den([])]) == nil
    end
  end

  describe "a key" do
    test "success: a key that turns something off or on says so" do
      tv = thing(asks: [:power_off, :power_on, :sleep])
      assert %{text: "Turn off Freezer?", answers: @leave_on} = key(tv, :power_off)
      assert %{text: "Turn off Freezer?"} = key(tv, :sleep)
      assert %{text: "Turn on Freezer?", answers: {"No", _yes}} = key(tv, :power_on)
      assert %{answers: @leave_off} = key(%{tv | off?: true}, :power_on)
      assert %{answers: {"No", "Yes, turn it off"}} = key(%{tv | off?: true}, :power_off)
    end

    # One key does both, and for a TV behind a hub nobody knows which of the two.
    test "invariant: where nobody knows what a key does, the question has the word on the key" do
      tv = thing(asks: [:power])
      assert %{text: "Freezer: Power?", answers: {"No", "Yes"}} = key(tv, :power)
      assert %{text: "Turn on Freezer?"} = key(%{tv | off?: true, turns: :on}, :power)
    end

    test "success: any other key asks by its word, and a file can have a word of its own for it" do
      box = thing(asks: [:record, :input_hdmi_1, "Reset"], words: words())
      assert %{text: "Freezer: Record?", answers: {"No", "Yes"}} = key(box, :record)
      assert %{text: "Freezer: TV Box?"} = key(box, :input_hdmi_1)
      assert %{text: "Freezer: Reset?"} = key(box, "Reset")
    end

    test "success: a key of the remote has the name of the room" do
      assert %{text: "Den: Record?"} = Question.new({:key, "den", :record}, [watching("tv")])
    end

    test "failure: a key that asks nobody has no question, and neither has one that is gone" do
      assert key(thing(asks: [:power_off]), :record) == nil
      assert Question.new({:key, {"den", "den/gone"}, :record}, [den([])]) == nil
      assert Question.new({:key, "den", :record}, [den([])]) == nil
    end
  end

  describe "while the question is open" do
    test "success: it stays, with its ring, while nothing changes" do
      freezer = thing(state: :on, push: :asks, asks: [:power_off])
      question = %{push(freezer) | yes?: true}
      assert Question.keep(question, [den([%{freezer | name: "Freezer"}])]) == question
    end

    test "success: it goes when somebody else turned the freezer off, or took it away" do
      freezer = thing(state: :on, push: :asks, asks: [:power_off])
      question = push(freezer)
      off = %{freezer | state: :off, off?: true, push: :acts, asks: []}
      assert Question.keep(question, [den([off])]) == nil
      assert Question.keep(question, [den([])]) == nil
    end

    # A push on this heater asks both ways. So the same place still has a question then, but one with other words.
    test "invariant: it goes when a yes would do something else than its words say" do
      on = thing(state: :on, turns: :off, push: :asks, asks: [:power, :power_off])
      off = %{on | state: :off, off?: true, turns: :on, asks: [:power, :power_on]}
      assert Question.keep(push(on), [den([off])]) == nil
    end

    # Both rooms and keys look the same then, and Record would go to another box.
    test "invariant: a question about a key goes when something else runs in the room" do
      question = Question.new({:key, "den", :record}, [watching("tv")])
      assert Question.keep(question, [watching("tv")]) == question
      assert Question.keep(question, [watching("films")]) == nil
    end

    test "success: a question about an activity goes when somebody else started it" do
      tile = %Tile{id: "den/watch-tv", name: "Watch TV", state: :off, asks?: true}
      assert Question.keep(push(tile), [den([%{tile | state: :on}])]) == nil
      assert Question.keep(nil, [den([tile])]) == nil
    end
  end

  defp push(%{id: id} = thing), do: Question.new({:push, {"den", id}}, [den([thing])])
  defp key(%{id: id} = thing, key), do: Question.new({:key, {"den", id}, key}, [den([thing])])

  defp thing(more) do
    struct!(
      %Device{id: "den/freezer", name: "Freezer", has: [], keys: [], off?: false, volume: nil},
      more
    )
  end

  defp words, do: %{"Reset" => "Reset", input_hdmi_1: "TV Box"}

  defp watching(activity) do
    remote = %Remote{
      id: "den/watch-#{activity}",
      name: "Watch",
      state: :on,
      keys: [:record],
      asks: [:record]
    }

    %{den([]) | remote: remote}
  end

  defp den(things) do
    {tiles, devices} = Enum.split_with(things, &is_struct(&1, Tile))

    %Room{
      id: "den",
      name: "Den",
      answering?: true,
      tiles: tiles,
      devices: devices,
      remote: nil,
      volume: nil
    }
  end
end
