defmodule Orac.Chat.TimerWords do
  @moduledoc """
  What Orac says aloud about timers (`Orac.Timers`). Claude reads the same words as the result of its call.

  A timer with a name of its own goes by that, eg `"the Pasta timer"`. Any other one goes by its length, eg `"the timer for ten
  minutes"`.

  Timers are only for a person who speaks, so there are no lines for a page. A phone does not ring, so the person hears that a
  message comes. When Home Assistant hangs, nobody knows what came of a wish. Then the sentence says so, eg
  `"The timer may not have started."`

  Each result of `Orac.Timers` needs a sentence here. One that is missing ends the chat.
  """

  import Orac.Chat.Sentence

  alias Orac.Timers

  # Nobody wants to hear more timers than that.
  @most 5

  @doc "What a line of the chat calls a timer, in the place of a device."
  @spec name() :: String.t()
  def name, do: "Timer"

  @doc "What a person wants of a timer, eg `\"Set a timer for ten minutes\"` or `\"Add two minutes to the Pasta timer\"`."
  @spec wish(Timers.wish()) :: String.t()
  def wish(%{do: :start, seconds: seconds}), do: "Set a timer for #{Timers.in_words(seconds)}"
  def wish(%{do: :pause, name: name}), do: "Pause #{the_one(name)}"
  def wish(%{do: :go_on, name: name}), do: "Let #{the_one(name)} go on"
  def wish(%{do: :stop, name: name}), do: "Stop #{the_one(name)}"
  def wish(%{do: :stop_all}), do: "Stop the timers"

  def wish(%{do: :add, seconds: seconds, name: name}),
    do: "Add #{Timers.in_words(seconds)} to #{the_one(name)}"

  def wish(%{do: :take_off, seconds: seconds, name: name}),
    do: "Take #{Timers.in_words(seconds)} off #{the_one(name)}"

  def wish(%{do: :change_to, seconds: seconds, name: name}),
    do: "Change #{the_one(name)} to #{Timers.in_words(seconds)}"

  defp the_one(name) do
    case Timers.named(name) do
      nil -> "the timer"
      {:length, seconds} -> "the timer for #{Timers.in_words(seconds)}"
      {:name, name} -> "the #{name} timer"
    end
  end

  @doc "The sentences about what came of some wishes. There is none for a timer that is not there, because Claude looks for it."
  @spec sentences([Timers.result()]) :: [String.t()]
  def sentences(results) do
    sentences = for result <- results, sentence = sentence(result), do: sentence

    messages =
      for {:started, timer, :message, beside} <- results, one <- [timer | beside], do: one

    sentences ++ message(length(messages))
  end

  # A phone does not ring, and a person has to know that.
  defp message(0), do: []
  defp message(1), do: ["You get a message when it ends."]
  defp message(_several), do: ["You get a message when each of them ends."]

  defp sentence({:started, timer, _ending, beside}),
    do: "#{capital(short(timer))} set for #{Timers.in_words(timer.length)}.#{beside(beside)}"

  defp sentence({:left, [timer]}),
    do: "#{capital(left(timer))} left#{if not timer.runs?, do: ", and the timer is paused"}."

  defp sentence({kind, timers}) when kind in [:left, :there] do
    {[first | others], more} = Enum.split(timers, @most)
    first = "#{capital(left(first))} left on #{the(first, timers)}"
    others = for timer <- others, do: "#{left(timer)} on #{the(timer, timers)}"
    more = if more == [], do: [], else: [more_run(length(more))]
    in_a_row([first | others] ++ more, "and") <> "."
  end

  defp sentence({:changed, timer}),
    do: "#{capital(left(timer))} left now#{if not timer.runs?, do: ", and the timer is paused"}."

  defp sentence({:paused, timer}),
    do: "#{capital(title(timer))} paused, with #{left(timer)} left."

  defp sentence({:goes_on, timer}),
    do: "#{capital(title(timer))} goes on, with #{left(timer)} left."

  defp sentence({:stopped, %{timers: timers, failed: failed, others: others}}) do
    stopped =
      case timers do
        [timer] -> "#{capital(title(timer))} stopped."
        several -> "#{capital(Timers.number(length(several)))} timers stopped."
      end

    [stopped, did_not(failed), more(others)] |> Enum.reject(&(&1 == "")) |> Enum.join(" ")
  end

  defp sentence({:already, [%{runs?: true} = timer]}),
    do: "#{capital(the(timer, []))} runs already, with #{left(timer)} left."

  defp sentence({:already, [timer]}),
    do: "#{capital(the(timer, []))} is paused already, with #{left(timer)} left."

  defp sentence({:already, [%{runs?: true} | _others]}), do: "The timers run already."
  defp sentence({:already, _several}), do: "The timers are paused already."

  defp sentence({:too_much, timer}),
    do: "#{capital(the(timer, []))} has only #{left(timer)} left."

  defp sentence({:which, timers}) when length(timers) > @most,
    do: "There are #{Timers.number(length(timers))} timers. Which one?"

  defp sentence({:which, timers}),
    do: "Which one: #{timers |> Enum.map(&the(&1, timers)) |> Enum.uniq() |> in_a_row("or")}?"

  defp sentence({:alike, [timer | _others] = timers}) do
    several = Timers.number(length(timers))
    length = Timers.in_words(timer.length)
    name = if timer.called, do: "#{timer.called} ", else: ""
    "There are #{several} #{name}timers for #{length}, and Orac cannot tell them apart."
  end

  defp sentence({:not_there, _timers}), do: nil
  defp sentence(:none), do: "No timer is running."
  defp sentence({:error, :cannot}), do: "This device cannot take a timer."
  defp sentence({:error, :no_answer}), do: "The timers do not answer now."
  defp sentence({:error, :not_started}), do: "The timer did not start."
  defp sentence({:error, :not_changed}), do: "The timer did not change."
  defp sentence({:error, :perhaps_not_started}), do: "The timer may not have started."
  defp sentence({:error, :perhaps_not_changed}), do: "The timer may not have changed."

  # The person may have meant this one, and no second one.
  defp beside([]), do: ""
  defp beside([%{runs?: true} = timer]), do: " The other one has #{left(timer)} left."
  defp beside([timer]), do: " The other one is paused, with #{left(timer)} left."
  defp beside(several), do: " #{capital(Timers.number(length(several)))} more have that name."

  defp did_not(0), do: ""
  defp did_not(failed), do: "#{capital(Timers.number(failed))} did not stop."

  defp more(0), do: ""
  defp more(1), do: "#{capital(more_run(1))} on another device."
  defp more(others), do: "#{capital(more_run(others))} on other devices."

  defp more_run(1), do: "one more runs"
  defp more_run(several), do: "#{Timers.number(several)} more run"

  # ---- A timer, and the time that it still has

  defp short(%{called: nil}), do: "timer"
  defp short(%{called: name}), do: "#{name} timer"

  defp title(%{called: nil, length: length}), do: "timer for #{Timers.in_words(length)}"
  defp title(timer), do: short(timer)

  # Two timers can have the same name, and then the length says which one it is.
  defp the(timer, among) do
    paused = if timer.runs? or among == [], do: "", else: "paused "
    alike? = timer.called && Enum.count(among, &(&1.called == timer.called)) > 1
    length = if alike?, do: " for #{Timers.in_words(timer.length)}", else: ""
    "the #{paused}#{title(timer)}#{length}"
  end

  # A long time needs no seconds, and at the end each one counts.
  defp left(%{left: left}) do
    step =
      cond do
        left >= 600 -> 60
        left >= 60 -> 10
        true -> 1
      end

    Timers.in_words(round(left / step) * step)
  end
end
