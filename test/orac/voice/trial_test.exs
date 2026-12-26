defmodule Orac.Voice.TrialTest do
  use ExUnit.Case, async: true

  import Orac.TestSound

  alias Orac.Voice.Trial

  @said {:ok, "Turn off the reading lamp."}

  test "success: Home Assistant ends the command, and the numbers say when Orac would have done it" do
    assert measured(quiet(0.5) <> speech(1.93) <> quiet(1.1)) ==
             "A command of 1.93 s. Its longest pause: 0.00 s. Its end was 0 dB softer. After its last sound: " <>
               "Orac's end at 0.94 s, quiet, and the one of Home Assistant at 1.10 s"
  end

  test "success: a pause that is too long for Orac gives a number below zero" do
    sound = quiet(0.5) <> speech(1) <> quiet(1.1) <> speech(0.94) <> softer(4, 0.5) <> quiet(1)

    assert measured(sound) ==
             "A command of 3.54 s. Its longest pause: 1.06 s. Its end was 12 dB softer. After its last sound: " <>
               "Orac's end at -1.60 s, quiet, and the one of Home Assistant at 1.00 s"
  end

  test "success: Home Assistant can be sooner than Orac, and nobody has to speak" do
    assert measured(quiet(0.5) <> speech(1) <> quiet(0.5)) =~
             "no end by Orac, and the one of Home Assistant at 0.50 s"

    assert measured(quiet(9)) ==
             "A sound of 9.00 s, and nobody spoke. Orac's end at 8.00 s, nobody, and the one of Home Assistant at 9.00 s"
  end

  test "invariant: Orac ends nothing, and the words are those of the whole sound" do
    sound = quiet(0.5) <> speech(1) <> quiet(1.5) <> speech(1) <> quiet(1.5)
    {trial, events} = hear_all(trial(), sound)
    assert Enum.all?(events, &match?({:ask, _number, _sound}, &1))

    assert {trial, [{:ask, number, ^sound}]} = Trial.ended(trial)
    assert {_trial, [{:measured, numbers}, over]} = Trial.words(trial, number, @said)
    assert over == {:over, :ended, @said}
    refute numbers =~ ~r/turn|off|reading|lamp/i
  end

  test "success: when Home Assistant does not end the command, Orac does, and it says what to do" do
    {trial, events} = hear_all(trial(), quiet(0.5) <> speech(1) <> quiet(14.48))
    assert Enum.all?(events, &match?({:ask, number, _sound} when number > 0, &1))

    assert {trial, [{:ask, 0, all}]} = Trial.hear(trial, quiet(0.02))
    assert seconds(all) == 16
    assert {trial, [{:measured, text}, {:over, :ended, @said}]} = Trial.words(trial, 0, @said)

    assert text =~
             "Orac's end at 0.94 s, quiet, and none by Home Assistant. It has to load the card of Orac again"

    assert {trial, []} = Trial.hear(trial, quiet(1))
    assert {_trial, []} = Trial.ended(trial)
  end

  test "success: without a sound, there is nothing to measure" do
    assert {_trial, [{:over, :ended, {:ok, ""}}]} = Trial.ended(trial())
  end

  test "success: when nobody finds the words, the numbers are there all the same" do
    {trial, _events} = hear_all(trial(), quiet(0.5) <> speech(1) <> quiet(1))
    {trial, [{:ask, number, _sound}]} = Trial.ended(trial)

    assert {_trial, [{:measured, "A command of 1.00 s" <> _more}, {:over, :ended, :no_answer}]} =
             Trial.words(trial, number, :no_answer)
  end

  test "invariant: neither the sound nor the words are in the text of a trial" do
    {trial, _events} = hear_all(trial(), quiet(0.5) <> speech(1) <> quiet(1))
    refute inspect(trial) =~ ~r/<<|lamp/
  end

  # A person who speaks English, and a speech-to-text that needs 0.2 seconds.
  defp trial, do: Trial.new(language: "en", takes: 200)

  # The line for the log after this sound. Each request gets its words at once.
  defp measured(sound) do
    {trial, _events} = hear_all(trial(), sound)
    {trial, [{:ask, number, ^sound}]} = Trial.ended(trial)
    {_trial, [{:measured, text}, _over]} = Trial.words(trial, number, @said)
    text
  end

  defp hear_all(trial, sound) do
    for piece <- pieces(sound, 640), reduce: {trial, []} do
      {trial, before} ->
        {trial, events} = Trial.hear(trial, piece)
        {answer(events, trial), before ++ events}
    end
  end

  defp answer(events, trial) do
    for {:ask, number, _sound} <- events, reduce: trial do
      trial ->
        {trial, []} = Trial.words(trial, number, @said)
        trial
    end
  end
end
