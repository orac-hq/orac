defmodule Orac.Voice.Loudness do
  @moduledoc """
  Hears from the loudness of a sound when a person has said what they wanted to say.

  It goes in steps of 10 milliseconds. Of each step it gets only the power, which is the mean square of the samples. It never
  asks how loud a step is by itself, but only how loud it is beside the others. So a quiet voice from across the room is as good
  as a loud one near by.

  - **Somebody has spoken** when 0.15 seconds in all were 10 dB above the quietest 0.1 seconds. That quiet can also come after the
    words. Before this, there is no end.
  - `:quiet`: the sound has been 18 dB below its loudest 0.15 seconds for 0.7 seconds.
  - `:quieter`: the last 2.5 seconds are 5 dB below the loudest half second before them. The person is done, and something
    quieter goes on, eg a television. After a `:quiet`, only what comes then counts for this, because the pause itself is quieter
    than any words.

  These numbers come from a measurement with 4680 made-up commands: nine ways to speak, in a quiet room, beside a fan and beside
  a television. With 0.35 seconds between two of its words, a command never ended too early. With more than 0.7 seconds, it can.
  So `:quiet` is the number to change for a house where people speak more slowly.
  """

  # Levels in decibels, and times in steps.
  @above_the_quietest 10
  @spoken 15
  @below_the_loudest 18
  @quiet 70
  @quieter 5
  @while 250
  @half_a_second 50

  # What is around a command. A part of it comes with it on each side, because a person can begin and end softly.
  @near_the_loudest 6
  @part_around 0.8
  @least_around 30

  # A bang: how long it is above the quietest, and how long it is near its loudest 0.05 seconds.
  @short 50
  @hard 13

  # No level is below 0, and the loudest sample of 16 bits gives 90.
  @silence 0.0
  @no_quiet_yet 100.0

  @derive {Inspect, only: [:before, :count, :spoken?, :quiet_for]}
  defstruct before: 0,
            count: 0,
            powers: [],
            levels: [],
            loudest: @silence,
            loudest_halves: [@silence],
            quietest: @no_quiet_yet,
            spoken?: false,
            quiet_for: 0

  @typedoc """
  - `before`: how many steps of the sound came before the first one that counts
  - `count`: how many count
  - `powers`: their powers. The last one is in front, as in each list here
  - `levels`: after each of them, the level of the last 0.05 seconds
  - `loudest`: the level of the loudest 0.15 seconds
  - `loudest_halves`: after each step since the last `:quiet`, the level of the loudest half second until then
  - `quietest`: the level of the quietest 0.1 seconds, also of a sound that counts no more
  - `quiet_for`: for how many steps it has been quiet after the words. With 0, somebody speaks, or nobody has spoken yet
  """
  @type t :: %__MODULE__{
          before: non_neg_integer(),
          count: non_neg_integer(),
          powers: [power()],
          levels: [float()],
          loudest: float(),
          loudest_halves: [float()],
          quietest: float(),
          spoken?: boolean(),
          quiet_for: non_neg_integer()
        }

  @typedoc "The mean square of the samples of one step. A sample has 16 bits."
  @type power :: number()

  @doc "The power of one step of a sound, or of a longer piece."
  @spec power(sound :: binary()) :: power()
  def power(sound) do
    squares =
      for <<sample::little-signed-16 <- sound>>, reduce: 0 do
        sum -> sum + sample * sample
      end

    squares / div(byte_size(sound), 2)
  end

  @doc "Before the first step. So many steps of the sound do not count."
  @spec new(before :: non_neg_integer()) :: t()
  def new(before \\ 0), do: %__MODULE__{before: before}

  @doc "Hears one more step."
  @spec hear(t(), power()) :: t()
  def hear(%__MODULE__{} = loudness, power) do
    loudness = %{loudness | count: loudness.count + 1, powers: [power | loudness.powers]}
    now = last(loudness, 5, @silence)
    half = max(hd(loudness.loudest_halves), last(loudness, @half_a_second, @silence))

    spoken(%{
      loudness
      | levels: [now | loudness.levels],
        loudest: max(loudness.loudest, last(loudness, 15, @silence)),
        loudest_halves: [half | loudness.loudest_halves],
        quietest: min(loudness.quietest, last(loudness, 10, @no_quiet_yet))
    })
  end

  # The quietest moment can come later and be quieter. Then more of the steps before it are above it, and never fewer.
  defp spoken(loudness) do
    spoken? = loudness.spoken? or above_the_quietest(loudness) >= @spoken
    quiet? = spoken? and hd(loudness.levels) < loudness.loudest - @below_the_loudest
    goes_on(%{loudness | spoken?: spoken?}, quiet?)
  end

  defp goes_on(loudness, true), do: %{loudness | quiet_for: loudness.quiet_for + 1}

  defp goes_on(%{quiet_for: steps} = loudness, false) when steps >= @quiet,
    do: %{loudness | quiet_for: 0, loudest_halves: [@silence]}

  defp goes_on(loudness, false), do: %{loudness | quiet_for: 0}

  defp above_the_quietest(%{levels: levels, quietest: quietest}),
    do: Enum.count(levels, &(&1 > quietest + @above_the_quietest))

  @doc "What it is now: `:quiet`, `:quieter`, or `nil` while the person speaks, or before."
  @spec now(t()) :: :quiet | :quieter | nil
  def now(%__MODULE__{spoken?: false}), do: nil
  def now(%__MODULE__{quiet_for: steps}) when steps >= @quiet, do: :quiet

  def now(%__MODULE__{} = loudness) do
    before = Enum.at(loudness.loudest_halves, @while, @silence)
    if last(loudness, @while, @silence) < before - @quieter, do: :quieter
  end

  @doc """
  Whether what somebody heard was very probably a bang and no word, eg a door. It is short, and it is loud only for a moment.

  One word in a hundred is like that too, eg a very short "Yep.". So ask this only where a bang can do harm.
  """
  @spec bang?(t()) :: boolean()
  def bang?(%__MODULE__{levels: levels} = loudness) do
    loudest = Enum.max(levels, fn -> @silence end)

    above_the_quietest(loudness) < @short and
      Enum.count(levels, &(&1 > loudest - @near_the_loudest)) < @hard
  end

  @doc """
  Forgets how loud everything up to this step of the sound was, eg because it was a knock on the table. What came after that step
  counts from the start. The quietest moment stays.
  """
  @spec forget(t(), step :: non_neg_integer()) :: t()
  def forget(%__MODULE__{} = loudness, step) do
    later = Enum.take(loudness.powers, loudness.before + loudness.count - step)
    fresh = %__MODULE__{before: step, quietest: loudness.quietest}
    later |> Enum.reverse() |> Enum.reduce(fresh, &hear(&2, &1))
  end

  @doc """
  Where in the sound the command is, with something around it: after how many steps it begins, and after how many it ends.

  Beside a television, the rest has the words of the television.
  """
  @spec command(t()) :: {first :: non_neg_integer(), last :: pos_integer()}
  def command(%__MODULE__{before: before, count: count, powers: powers}) when count >= 15 do
    levels = powers |> Enum.reverse() |> Enum.chunk_every(15, 1, :discard) |> Enum.map(&level/1)
    loudest = Enum.max(levels)

    near =
      for {level, step} <- Enum.with_index(levels), level > loudest - @near_the_loudest, do: step

    {first, last} = {hd(near), List.last(near) + 15}
    around = max(@least_around, trunc(@part_around * (last - first)))
    {before + max(first - around, 0), before + min(last + around, count)}
  end

  @doc """
  How somebody has said a command, after all of its sound. With nobody there, it is `nil`.

  - `first` and `last`: at which steps the voice began and ended
  - `pause`: how many steps the longest pause between two words had. It is as quiet there as after a command
  - `softer`: how many decibels the loudest part of the last half second was below the loudest one of all
  """
  @spec measure(t()) ::
          %{first: pos_integer(), last: pos_integer(), pause: non_neg_integer(), softer: float()}
          | nil
  def measure(%__MODULE__{spoken?: false}), do: nil

  def measure(%__MODULE__{} = loudness) do
    levels = loudness.levels |> Enum.reverse() |> Enum.with_index(1)
    loud = for {level, step} <- levels, level > loudness.quietest + @above_the_quietest, do: step

    # A level is that of the last 0.05 seconds, so the voice ended a little before the last loud one.
    first = hd(loud)
    last = max(List.last(loud) - 4, first)

    quiet =
      for {level, step} <- levels,
          step in first..last,
          do: level < loudness.loudest - @below_the_loudest

    pause =
      quiet
      |> Enum.chunk_by(& &1)
      |> Enum.filter(&hd/1)
      |> Enum.map(&length/1)
      |> Enum.max(fn -> 0 end)

    end_of_it =
      loudness.powers
      |> Enum.reverse()
      |> Enum.slice(max(last - @half_a_second, first - 1)..(last - 1))
      |> loudest_part()

    %{
      first: loudness.before + first,
      last: loudness.before + last,
      pause: pause,
      softer: max(loudness.loudest - end_of_it, 0.0)
    }
  end

  defp loudest_part(powers) when length(powers) < 15, do: level(powers)

  defp loudest_part(powers),
    do: powers |> Enum.chunk_every(15, 1, :discard) |> Enum.map(&level/1) |> Enum.max()

  # The level of the last so many steps, or `else_it_is` while there are fewer.
  defp last(%{count: count}, steps, else_it_is) when count < steps, do: else_it_is
  defp last(%{powers: powers}, steps, _else_it_is), do: powers |> Enum.take(steps) |> level()

  defp level(powers), do: 10 * :math.log10(Enum.sum(powers) / length(powers) + 1)
end
