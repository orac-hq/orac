defmodule Orac.Chat.TimerWordsTest do
  use ExUnit.Case, async: true

  alias Orac.Chat.TimerWords

  test "success: what a person wants of a timer has all that would change, and which one it is" do
    for {what, seconds, name, words} <- [
          {:start, 600, "Pasta", "Set a timer for ten minutes"},
          {:stop, 0, nil, "Stop the timer"},
          {:stop, 0, "Pasta", "Stop the Pasta timer"},
          {:stop, 0, "the pasta timer", "Stop the pasta timer"},
          {:stop, 0, "10 minutes", "Stop the timer for ten minutes"},
          {:stop_all, 0, nil, "Stop the timers"},
          {:pause, 0, "Pasta", "Pause the Pasta timer"},
          {:go_on, 0, "Pasta", "Let the Pasta timer go on"},
          {:add, 18_000, nil, "Add five hours to the timer"},
          {:take_off, 240, "Pasta", "Take four minutes off the Pasta timer"},
          {:change_to, 600, "Pasta", "Change the Pasta timer to ten minutes"}
        ],
        do: assert(TimerWords.wish(%{do: what, seconds: seconds, name: name}) == words)
  end

  test "success: a new timer has its length, and its name when it has one" do
    assert says({:started, timer(nil, 600), :rings, []}) == "Timer set for ten minutes."
    assert says({:started, timer("Pasta", 60), :rings, []}) == "Pasta timer set for one minute."

    assert says({:started, timer(nil, 5_430), :rings, []}) ==
             "Timer set for one hour, 30 minutes, and 30 seconds."
  end

  test "success: the person hears of another one with the same name" do
    rice = timer("Rice", 600)
    other = timer("Rice", 1_200, 720)

    assert says({:started, rice, :rings, [other]}) ==
             "Rice timer set for ten minutes. The other one has twelve minutes left."

    assert says({:started, rice, :message, [%{other | runs?: false}]}) ==
             "Rice timer set for ten minutes. The other one is paused, with twelve minutes left. " <>
               "You get a message when each of them ends."

    assert says({:started, rice, :rings, [other, other]}) ==
             "Rice timer set for ten minutes. Two more have that name."
  end

  test "success: on a phone, the person hears once that a message comes" do
    [pasta, rice] = for name <- ["Pasta", "Rice"], do: {:started, timer(name, 600), :message, []}

    assert says(pasta) == "Pasta timer set for ten minutes. You get a message when it ends."

    assert TimerWords.sentences([pasta, rice]) == [
             "Pasta timer set for ten minutes.",
             "Rice timer set for ten minutes.",
             "You get a message when each of them ends."
           ]
  end

  test "success: the time that is left is as exact as a person needs it" do
    for {left, words} <- [
          {5_429, "One hour and 30 minutes left."},
          {629, "Ten minutes left."},
          {596, "Ten minutes left."},
          {252, "Four minutes and ten seconds left."},
          {61, "One minute left."},
          {59, "59 seconds left."},
          {2, "Two seconds left."}
        ],
        do: assert({left, says({:left, [timer("Pasta", 6_000, left)]})} == {left, words})
  end

  test "success: of several timers, it says which one has how long" do
    pasta = timer("Pasta", 480, 240)
    paused = %{timer(nil, 1_200, 720) | runs?: false}

    assert says({:left, [pasta, paused]}) ==
             "Four minutes left on the Pasta timer, and twelve minutes on the paused timer for 20 minutes."

    assert says({:left, [paused]}) == "Twelve minutes left, and the timer is paused."

    # Two can have the same name.
    assert says({:left, [pasta, %{pasta | length: 600, left: 540}]}) ==
             "Four minutes left on the Pasta timer for eight minutes, " <>
               "and nine minutes on the Pasta timer for ten minutes."
  end

  # Somebody who thinks of another timer has to hear which one it is.
  test "success: one that is there has its name or its length, also when it is the only one" do
    for {timers, words} <- [
          {[timer("Pasta", 480)], "Four minutes left on the Pasta timer."},
          {[timer(nil, 300)], "Four minutes left on the timer for five minutes."},
          {[%{timer(nil, 300) | runs?: false}],
           "Four minutes left on the paused timer for five minutes."},
          {[timer("Pasta", 480), timer(nil, 600, 540)],
           "Four minutes left on the Pasta timer, and nine minutes on the timer for ten minutes."}
        ],
        do: assert({timers, says({:there, timers})} == {timers, words})
  end

  test "success: of more than five, it only says how many more there are" do
    timers = for number <- 1..7, do: timer("T#{number}", 600, number * 60)

    for {several, more} <- [{Enum.take(timers, 6), "one more runs"}, {timers, "two more run"}] do
      assert says({:left, several}) ==
               "One minute left on the T1 timer, two minutes on the T2 timer, three minutes on the T3 timer, " <>
                 "four minutes on the T4 timer, five minutes on the T5 timer, and #{more}."
    end

    assert says({:which, timers}) == "There are seven timers. Which one?"
  end

  test "success: after a change, it says how the timer is now" do
    pasta = timer("Pasta", 480, 240)
    ten = timer(nil, 600, 240)

    for {result, words} <- [
          {{:changed, pasta}, "Four minutes left now."},
          {{:changed, %{pasta | runs?: false}},
           "Four minutes left now, and the timer is paused."},
          {{:paused, pasta}, "Pasta timer paused, with four minutes left."},
          {{:goes_on, ten}, "Timer for ten minutes goes on, with four minutes left."},
          {{:too_much, ten}, "The timer for ten minutes has only four minutes left."},
          {{:already, [pasta]}, "The Pasta timer runs already, with four minutes left."},
          {{:already, [%{ten | runs?: false}]},
           "The timer for ten minutes is paused already, with four minutes left."},
          {{:already, [pasta, ten]}, "The timers run already."},
          {{:already, [%{pasta | runs?: false}, %{ten | runs?: false}]},
           "The timers are paused already."},
          {:none, "No timer is running."}
        ],
        do: assert({result, says(result)} == {result, words})
  end

  test "success: it says what stopped, what did not, and what goes on elsewhere" do
    pasta = timer("Pasta", 480)
    ten = timer(nil, 600)

    for {timers, failed, others, words} <- [
          {[pasta], 0, 0, "Pasta timer stopped."},
          {[ten], 0, 1, "Timer for ten minutes stopped. One more runs on another device."},
          {[pasta, ten], 0, 2, "Two timers stopped. Two more run on other devices."},
          {[pasta], 1, 0, "Pasta timer stopped. One did not stop."}
        ] do
      stopped = {:stopped, %{timers: timers, failed: failed, others: others}}
      assert says(stopped) == words
    end
  end

  test "success: when it can be several, it asks with their names" do
    [pasta, rice, ten] = [timer("Pasta", 480), timer("Rice", 1_200), timer(nil, 600)]

    assert says({:which, [pasta, ten]}) ==
             "Which one: the Pasta timer, or the timer for ten minutes?"

    assert says({:which, [pasta, rice, ten]}) ==
             "Which one: the Pasta timer, the Rice timer, or the timer for ten minutes?"

    assert says({:which, [pasta, %{pasta | length: 600}]}) ==
             "Which one: the Pasta timer for eight minutes, or the Pasta timer for ten minutes?"
  end

  test "failure: when nobody can tell two apart, it says so" do
    ten = timer(nil, 600)
    pasta = timer("Pasta", 480)

    assert says({:alike, [ten, ten]}) ==
             "There are two timers for ten minutes, and Orac cannot tell them apart."

    assert says({:alike, [pasta, pasta]}) ==
             "There are two Pasta timers for eight minutes, and Orac cannot tell them apart."
  end

  test "failure: each trouble has one sentence, and a name that is not there has none" do
    for {trouble, words} <- [
          cannot: "This device cannot take a timer.",
          no_answer: "The timers do not answer now.",
          not_started: "The timer did not start.",
          not_changed: "The timer did not change.",
          perhaps_not_started: "The timer may not have started.",
          perhaps_not_changed: "The timer may not have changed."
        ],
        do: assert(says({:error, trouble}) == words)

    assert TimerWords.sentences([{:not_there, [timer("Pasta", 480)]}]) == []
  end

  defp says(result), do: [result] |> TimerWords.sentences() |> Enum.join(" ")

  defp timer(called, length, left \\ 240) do
    %{
      name: called || "",
      called: called,
      length: length,
      left: left,
      runs?: true,
      device: "puck"
    }
  end
end
