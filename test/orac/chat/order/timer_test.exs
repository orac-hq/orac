defmodule Orac.Chat.Order.TimerTest do
  use Orac.HouseCase, async: true

  import Orac.TestForms

  alias Orac.Chat.{Call, Order}
  alias Orac.Timers

  @den "home/the-den"
  @lengths [%{"minutes" => 5}, %{"minutes" => 10}]

  # What Claude can want of a timer that is there, for some lengths and names.
  @wishes for {what, lengths} <- %{
                "add" => @lengths,
                "take_off" => @lengths,
                "change_to" => @lengths,
                "pause" => [%{}],
                "go_on" => [%{}],
                "stop" => [%{}],
                "stop_all" => [%{}]
              },
              length <- lengths,
              name <- [nil, "Pasta", "Rice", "10 minutes"],
              do: Map.merge(length, %{"do" => what, "name" => name})

  # A stranger can lead Claude to each of these. So each sentence stands beside each of them, and what goes out has only what the person
  # has said.
  test "invariant: only what a person has said of a timer goes out" do
    for {texts, goes} <- [
          {["Stop the timer", "Cancel my timer, please", "Turn the timer off", "Timer off"],
           ["stop"]},
          {[
             "Stop the pasta timer",
             "Get rid of the timer for the pasta",
             "Turn off the pasta timer"
           ], ["stop pasta"]},
          {["Stop the ten-minute timer", "Cancel the timer for ten minutes"], ["stop 600s"]},
          {["Pause the timer", "Hold the timer"], ["pause"]},
          {["Pause the rice timer"], ["pause rice"]},
          {["Resume the timer", "Let the timer go on", "Start the timer"], ["go_on"]},
          {["Continue the pasta timer"], ["go_on pasta"]},
          {[
             "Add five minutes",
             "Five more minutes",
             "Another five minutes, please",
             "Five minutes longer",
             "Give it five more minutes",
             "It needs another five minutes",
             "Add five minutes to the timer"
           ], ["add 300"]},
          {[
             "Add five minutes to the pasta",
             "Give the pasta five more minutes",
             "Five more minutes for the pasta timer",
             "The pasta needs five more minutes"
           ], ["add 300 pasta"]},
          {["Add five minutes to the ten-minute timer"], ["add 300 600s"]},
          {["Take five minutes off", "Take five minutes off the timer", "Five minutes less"],
           ["take_off 300"]},
          {["Take five minutes off the pasta timer"], ["take_off 300 pasta"]},
          {["Set the timer to five minutes", "Change it to five minutes", "Make it five minutes"],
           ["change_to 300"]},
          {["Change the pasta timer to ten minutes", "Set my pasta timer for ten minutes"],
           ["change_to 600 pasta"]}
        ],
        text <- texts,
        do: assert({text, goes_out(text)} == {text, goes})
  end

  # Claude can stop them one by one, each with its name.
  test "success: all timers are each one that Claude names" do
    [each, all] =
      for what <- ["stop", "stop_all"],
          do: for(name <- ["", " 600s", " pasta", " rice"], do: what <> name)

    for text <- [
          "Stop all timers",
          "Cancel both of my timers",
          "Turn all the timers off",
          "Stop every timer",
          "Stop the timers"
        ],
        do: assert({text, goes_out(text)} == {text, each ++ all})
  end

  # With the name of a stranger, the wrong timer would stop.
  test "invariant: the timer has the name that the person says, and none that only Claude has" do
    assert {%Call{timer: %{do: :stop, name: nil}}, _orders} =
             take("Stop the timer", stop("Pasta"))

    assert {%Call{timer: %{do: :stop, name: "pasta"}}, _orders} =
             take("Stop the pasta timer", stop(nil))

    assert {nil, _orders} = take("Stop the pasta timer", stop("Rice"))
    assert {nil, _orders} = take("Stop Jamie's timer", stop("James"))
  end

  test "success: a name counts in each way in which people say it" do
    for {text, name} <- [
          {"Stop the pasta timer", "Pasta timer"},
          {"Stop the egg timer", "Eggs"},
          {"Stop the timer for the eggs", "the egg"},
          {"Stop the timer for the kids", "Kids"},
          {"Stop the potato timer", "Potatoes"},
          {"Stop James's timer", "James"},
          {"Stop the ten-minute timer", "ten minutes"},
          {"Stop the ten-minute timer", "10-minute timer"},
          {"Stop the timer for half an hour", "30 minutes"},
          {"Stop the pizza oven timer", "Pizza oven"}
        ],
        do:
          assert({text, name, match?({%Call{}, _}, take(text, stop(name)))} == {text, name, true})
  end

  test "invariant: an order for one timer is for one, and Claude can try it again" do
    orders = Order.read("Stop the pasta timer and stop the rice timer", [], @den, nil)
    assert {%Call{} = pasta, orders} = Order.take(orders, stop("Pasta"))
    assert {^pasta, ^orders} = Order.take(orders, stop("Pasta"))
    assert {nil, ^orders} = Order.take(orders, stop("pasta timer"))
    assert {%Call{}, orders} = Order.take(orders, stop("Rice"))
    assert {nil, ^orders} = Order.take(orders, stop(nil))
  end

  # "Five more minutes" can be for the alarm that has just rung.
  test "success: some more minutes are an order for the alarm too" do
    for {what, minutes} <- [{"snooze", nil}, {"snooze", 5}, {"snooze", 60}, {"stop", nil}] do
      alarm = call("alarm", %{"do" => what, "minutes" => minutes})

      assert {%Call{alarm: %{do: :snooze, minutes: 5}}, _orders} =
               take("Five more minutes", alarm)
    end
  end

  test "success: other orders beside it stay orders" do
    milk = call("shopping_list", %{"add" => ["milk"]})

    for text <- [
          "Stop the timer and put milk on the shopping list",
          "Add milk to the list and stop the timer",
          "Set a timer for ten minutes and put milk on the list"
        ],
        do: assert({text, match?({%Call{}, _}, take(text, milk))} == {text, true})

    assert {%Call{}, _orders} = take("Add milk to the list and stop the timer", stop(nil))
  end

  # Each of these has the words of an order for a timer.
  test "invariant: what is no order, or not a whole one, lets nothing go" do
    for text <- [
          "Don't stop the timer",
          "Never stop the timer",
          "Stop the timer when the pasta is done",
          "Stop the timer for the pasta after dinner",
          "Stop all timers but the one for the pasta",
          "Stop the timer if it rings",
          "Did you stop the timer?",
          "Can you see a timer?",
          "I stopped the timer",
          "The timer",
          "The pasta timer",
          "Timer",
          "Five minutes",
          "In five minutes",
          "Set a timer for five minutes",
          "Set the timer",
          "Stop the pasta and the timer",
          "Stop the timer and the lamp",
          "Stop the timer. No, let it run.",
          "How long is left?"
        ],
        do: assert({text, goes_out(text)} == {text, []})
  end

  # Each different wish that goes out without a question, for all that Claude can want.
  defp goes_out(text) do
    orders = in_each_form(text, &Order.read(&1, [], @den, nil))

    goes =
      for input <- @wishes,
          {%Call{timer: wish}, _orders} <- [Order.take(orders, call("timer", input))],
          do: words(wish)

    goes |> Enum.uniq() |> Enum.sort()
  end

  defp take(text, call), do: text |> Order.read([], @den, nil) |> Order.take(call)
  defp stop(name), do: call("timer", %{"do" => "stop", "name" => name})

  defp call(tool, input) do
    input = Map.reject(input, fn {_field, value} -> value == nil end)
    Call.read(%{"id" => tool, "name" => tool, "input" => input}, [])
  end

  # A wish in a few words, eg "add 300 pasta". The timer for ten minutes is "600s", whatever Claude calls it.
  defp words(%{do: what, seconds: seconds, name: name}) do
    name =
      case Timers.named(name) do
        nil -> nil
        {:length, seconds} -> "#{seconds}s"
        {:name, name} -> String.downcase(name)
      end

    [what, if(seconds > 0, do: seconds), name] |> Enum.filter(& &1) |> Enum.join(" ")
  end
end
