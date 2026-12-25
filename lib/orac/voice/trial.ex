defmodule Orac.Voice.Trial do
  @moduledoc """
  Finds out in a real home whether `Orac.Voice.Ear` ends a command at the right moment.

  The numbers of the ear come from made-up voices. A person can pause for longer in the middle of a command, or end more softly.
  So here the ear hears each command too, but it decides nothing: Home Assistant says when the command is over, as in a home where
  Orac does not hear. Then the log gets one line with numbers:

  1. how long the command was,
  2. how long the longest pause in it was,
  3. how much softer its end was than its loudest part,
  4. when the ear would have ended it, counted from the last sound of the person,
  5. when Home Assistant ended it, counted in the same way.

  With a number below zero for the ear, it would have cut the command. The line also says by which of its rules. It has no word
  that somebody said, and it does not say who spoke, or about what. The sound is gone when the command is over.

  A person turns this on with the setting `measure_voice` (`Orac.Settings`), and it counts from the next start of Orac. Home
  Assistant asks only when it loads the card of Orac who says when a command is over, so Orac lets it load the card again
  (`Orac.Voice.SpeechToText`). Until it has done that, it waits for Orac. So Orac ends such a command after 16 seconds, and the
  line says what to do.

  It has the same functions as `Orac.Voice.Ear`.
  """

  alias Orac.Voice.{Ear, Loudness}

  # The request for the words in the whole sound. Those of the ear begin with 1.
  @all 0

  # In steps. Home Assistant ends each command after 15 seconds at the latest.
  @most 1600

  @derive {Inspect, only: [:ear, :would_end, :ended_by]}
  @enforce_keys [:ear, :wake_word]
  defstruct [:ear, :wake_word, :would_end, :ended_by, sound: ""]

  # - `would_end`: why the ear would have ended the command, and after how many steps
  # - `ended_by`: `:home_assistant`, or `:orac` when Home Assistant did not do it
  @opaque t :: %__MODULE__{}

  @typedoc "As from the ear, and `{:measured, text}` is the line for the log."
  @type event :: Ear.event() | {:measured, String.t()}

  @doc "As `Orac.Voice.Ear.new/1`."
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    ear = Ear.new(opts)
    %__MODULE__{ear: ear, wake_word: Ear.wake_word(ear)}
  end

  @doc "Hears the next piece of the sound. What the ear says about the end counts only for the numbers."
  @spec hear(t(), binary()) :: {t(), [event()]}
  def hear(%__MODULE__{ended_by: nil} = trial, sound) do
    {trial, questions} =
      trial.ear |> Ear.hear(sound) |> beside(%{trial | sound: trial.sound <> sound})

    if Ear.length_of(trial.sound) < @most, do: {trial, questions}, else: over(trial, :orac)
  end

  def hear(%__MODULE__{} = trial, _too_late), do: {trial, []}

  @doc "Takes the words for the request with this number."
  @spec words(t(), non_neg_integer(), Ear.words()) :: {t(), [event()]}
  def words(%__MODULE__{} = trial, @all, words),
    do: {trial, [{:measured, numbers(trial)}, {:over, :ended, Ear.plain(words)}]}

  def words(%__MODULE__{} = trial, number, words),
    do: trial.ear |> Ear.words(number, words) |> beside(trial)

  @doc "Home Assistant has ended the command."
  @spec ended(t()) :: {t(), [event()]}
  def ended(%__MODULE__{sound: ""} = trial), do: {trial, [{:over, :ended, {:ok, ""}}]}
  def ended(%__MODULE__{ended_by: nil} = trial), do: over(trial, :home_assistant)
  def ended(%__MODULE__{} = trial), do: {trial, []}

  defp over(trial, by), do: {%{trial | ended_by: by}, [{:ask, @all, trial.sound}]}

  # The ear still asks for words, because they decide too.
  defp beside({ear, events}, trial) do
    {ends, questions} = Enum.split_with(events, &match?({:over, _why, _words}, &1))
    trial = %{trial | ear: ear}

    case ends do
      [] -> {trial, questions}
      [{:over, why, _words}] -> {%{trial | would_end: {why, Ear.steps(ear)}}, questions}
    end
  end

  defp numbers(trial) do
    {steps, _rest} = Ear.in_steps(trial.sound)
    all = length(steps)

    loudness =
      steps
      |> Enum.drop(trial.wake_word)
      |> Enum.reduce(Loudness.new(trial.wake_word), &Loudness.hear(&2, Loudness.power(&1)))

    case Loudness.measure(loudness) do
      nil ->
        "A sound of #{seconds(all)}, and nobody spoke. #{ends(trial, 0, all)}"

      said ->
        "A command of #{seconds(said.last - said.first + 1)}. Its longest pause: #{seconds(said.pause)}. " <>
          "Its end was #{round(said.softer)} dB softer. After its last sound: " <>
          ends(trial, said.last, all)
    end
  end

  defp ends(trial, from, last) do
    orac =
      case trial.would_end do
        nil -> "no end by Orac"
        {why, step} -> "Orac's end at #{seconds(step - from)}, #{why}"
      end

    "#{orac}, and " <> the_other_one(trial.ended_by, last - from)
  end

  defp the_other_one(:home_assistant, steps), do: "the one of Home Assistant at #{seconds(steps)}"

  defp the_other_one(:orac, _steps),
    do: "none by Home Assistant. It has to load the card of Orac again, under Wyoming Protocol"

  defp seconds(steps), do: "#{:erlang.float_to_binary(steps / 100, decimals: 2)} s"
end
