defmodule Orac.Voice.Loudness do
  @moduledoc """
  Hears from the loudness of a sound when a person has said what they wanted to say.

  It goes in steps of 10 milliseconds. Of each step it gets only the power, which is the mean square of the samples. It never
  asks how loud a step is by itself, but only how loud it is beside the others. So a quiet voice from across the room is as good
  as a loud one near by.

  - **Somebody has spoken** when 0.15 seconds in all were 10 dB above the quietest 0.1 seconds. That quiet can also come after the
    words. Before this, there is no end.
  - **It is quiet** while the sound is 18 dB below its loudest 0.15 seconds. Beside a fan it never is. So it is quiet too while
    the sound is less than 8 dB above the quietest moment.
  - **Something quieter goes on** when the last 2.5 seconds are 5 dB below the loudest half second before them, eg a television
    after the words of a person. The quiet moments in these seconds say nothing, so they are left out. So the pauses in a list
    do not look like an end.

  A person can get softer too, eg when they walk away. So `now/1` also says how sure it is that they are done:

  - `:probably`: it was there before too, and about as loud as now. It sounded before the first loud word, or it filled each
    pause of the command. So it is something else, eg a television.
  - `:perhaps`: it was not there before. So it can still be the same person.
  - `:surely`: it has been like this for 6 seconds.

  These numbers come from made-up commands: 4680 with an even voice, and 4430 that name several things, leave something out or get
  softer. They were in a quiet room, beside a fan and beside a television. With pauses of 0.6 seconds in a quiet room, no list
  ended too early, and with pauses of 0.7 seconds, 2 in a hundred did. `@quiet` is the number to change for a house where people
  speak more slowly.
  """

  # Levels in decibels, and times in steps.
  @above_the_quietest 10
  @spoken 15
  @below_the_loudest 18
  @near_the_quietest 8
  @quiet 90
  @quieter 5
  @while 250
  @long 600
  @half_a_second 50

  # Over so many steps goes the level of this moment, each one that can be the quietest, and each one that can be the loudest.
  @of_now 5
  @of_the_quietest 10
  @of_the_loudest 15

  # What was there before the command: for how long it sounded, and how much louder it can be now. A person begins a little
  # before their first loud step.
  @before_the_first_word 30
  @sounded 5
  @as_loud_as_before 6

  # What filled each pause of the command. The quietest pause was louder than the room, but this is the quietest moment of it.
  # A person who has not made a pause yet speaks in each moment too. So this needs a second to look at, and it is nothing when it
  # was quiet for a quarter of a second.
  @nearly_the_quietest 5
  @above_the_quietest_pause 12
  @time_for_a_pause 100
  @a_pause 25

  # What is around a command. A part of it comes with it on each side, because a person can begin and end softly.
  @near_the_loudest 6
  @louder_than_what_goes_on 2
  @part_around 0.5
  @least_around 30

  # A bang: how long it is above the quietest, and how long it is near its loudest 0.05 seconds.
  @short 50
  @hard 13

  # A microphone that is on always hears a little more than this.
  @nothing 1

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
            halves_since_quiet: [@silence],
            quietest: @no_quiet_yet,
            spoken?: false,
            quiet_for: 0

  @typedoc """
  - `before`: how many steps of the sound came before the first one that counts
  - `count`: how many count
  - `powers`: their powers. The last one is in front, as in each list here
  - `levels`: after each of them, the level of the last 0.05 seconds
  - `loudest`: the level of the loudest 0.15 seconds
  - `loudest_halves`: after each of them, the level of the loudest half second until then
  - `halves_since_quiet`: the same, but only for what came after the last `:quiet`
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
          halves_since_quiet: [float()],
          quietest: float(),
          spoken?: boolean(),
          quiet_for: non_neg_integer()
        }

  @typedoc "The mean square of the samples of one step. A sample has 16 bits."
  @type power :: number()

  @typedoc "How sure it is that the person is done, when something quieter goes on."
  @type how_sure :: :surely | :probably | :perhaps

  @doc """
  The power of one step of a sound.

  Some microphones add the same number to each sample. Nobody can hear that, so it does not count.
  """
  @spec power(sound :: binary()) :: power()
  def power(sound) do
    {sum, squares} =
      for <<sample::little-signed-16 <- sound>>, reduce: {0, 0} do
        {sum, squares} -> {sum + sample, squares + sample * sample}
      end

    count = div(byte_size(sound), 2)
    (count * squares - sum * sum) / (count * count)
  end

  @doc "Before the first step. So many steps of the sound do not count."
  @spec new(before :: non_neg_integer()) :: t()
  def new(before \\ 0), do: %__MODULE__{before: before}

  @doc """
  Hears one more step.

  When a device turns its microphone on, there can be only zeros at first. That is no quiet room, so it does not count.
  """
  @spec hear(t(), power()) :: t()
  def hear(%__MODULE__{count: 0} = loudness, power) when power < @nothing,
    do: %{loudness | before: loudness.before + 1}

  def hear(%__MODULE__{} = loudness, power) do
    loudness = %{loudness | count: loudness.count + 1, powers: [power | loudness.powers]}
    now = last(loudness, @of_now, @silence)
    half = last(loudness, @half_a_second, @silence)

    spoken(%{
      loudness
      | levels: [now | loudness.levels],
        loudest: max(loudness.loudest, last(loudness, @of_the_loudest, @silence)),
        loudest_halves: with_the_louder(loudness.loudest_halves, half),
        halves_since_quiet: with_the_louder(loudness.halves_since_quiet, half),
        quietest: min(loudness.quietest, last(loudness, @of_the_quietest, @no_quiet_yet))
    })
  end

  defp with_the_louder([loudest | _before] = halves, half), do: [max(loudest, half) | halves]

  # The quietest moment can come later and be quieter. Then more of the steps before it are above it, and never fewer.
  defp spoken(loudness) do
    spoken? = loudness.spoken? or above_the_quietest(loudness) >= @spoken
    goes_on(%{loudness | spoken?: spoken?}, spoken? and quiet?(loudness, hd(loudness.levels)))
  end

  defp quiet?(loudness, level) do
    level < loudness.loudest - @below_the_loudest or
      level < loudness.quietest + @near_the_quietest
  end

  # Somebody can speak from the first step on. Until the room is quiet for the first time, the quietest moment is one of theirs.
  # Beside that one, the soft end of a sentence seems to be quiet too. So a quieter moment can take steps away again.
  defp goes_on(loudness, true) do
    steps = Enum.take(loudness.levels, loudness.quiet_for + 1)
    %{loudness | quiet_for: steps |> Enum.take_while(&quiet?(loudness, &1)) |> length()}
  end

  defp goes_on(%{quiet_for: steps} = loudness, false) when steps >= @quiet,
    do: %{loudness | quiet_for: 0, halves_since_quiet: [@silence]}

  defp goes_on(loudness, false), do: %{loudness | quiet_for: 0}

  defp above_the_quietest(%{levels: levels, quietest: quietest}),
    do: Enum.count(levels, &(&1 > quietest + @above_the_quietest))

  @doc "For how many steps it has to be quiet after the words, at the least."
  @spec quiet() :: pos_integer()
  def quiet, do: @quiet

  @doc """
  What it is now, or `nil` while the person speaks, or before.

  - `:quiet`: it has been quiet for long enough (`quiet/0`).
  - `{:quieter, how_sure}`: it is not quiet, but something quieter goes on.
  """
  @spec now(t()) :: :quiet | {:quieter, how_sure()} | nil
  def now(%__MODULE__{spoken?: false}), do: nil
  def now(%__MODULE__{quiet_for: steps}) when steps >= @quiet, do: :quiet
  def now(%__MODULE__{quiet_for: steps}) when steps > 0, do: nil

  def now(%__MODULE__{} = loudness) do
    if quieter?(loudness, loudness.loudest_halves, @while) != false,
      do: something_quieter(loudness, there_before?(loudness))
  end

  # A person who has thought for a moment can go on more softly, so only what came after that moment counts. But what was there
  # before the person goes on after it too, eg a television after a pause of its own.
  defp something_quieter(loudness, there?) do
    halves = if there?, do: loudness.loudest_halves, else: loudness.halves_since_quiet
    for_a_while = quieter?(loudness, halves, @while)

    cond do
      for_a_while == false -> nil
      quieter?(loudness, halves, @long) != false -> {:quieter, :surely}
      for_a_while == nil -> nil
      there? -> {:quieter, :probably}
      true -> {:quieter, :perhaps}
    end
  end

  # Whether the last so many steps were quieter than the loudest half second before them. When nearly all of them were quiet, it
  # is `nil`. In 2.5 seconds, that can be a person who makes long pauses.
  defp quieter?(loudness, halves, steps) do
    before = Enum.at(halves, steps, @silence)
    now = without_the_quiet(loudness, steps)

    cond do
      # So long ago, nobody has spoken yet.
      before <= @quieter -> false
      now == nil -> nil
      true -> now < before - @quieter
    end
  end

  # How loud the last so many steps were. The quiet ones do not count, and when nearly all were quiet it is `nil`.
  defp without_the_quiet(loudness, steps) do
    not_quiet =
      for {power, level} <- loudness.powers |> Enum.take(steps) |> Enum.zip(loudness.levels),
          level >= loudness.quietest + @near_the_quietest,
          do: power

    if length(not_quiet) >= @half_a_second, do: level(not_quiet)
  end

  # A person who walks away is louder than what was there before them.
  defp there_before?(loudness) do
    now = without_the_quiet(loudness, @while)
    now != nil and now <= loudest_of_what_was_there(loudness)
  end

  # How loud something can be now that was there before the first loud word, or in each pause after it. With nothing there, it is
  # silence.
  defp loudest_of_what_was_there(loudness) do
    {began, before} = before_the_first_word(loudness)
    command = loudness.powers |> Enum.drop(@while) |> Enum.reverse() |> Enum.drop(began)
    quietest_pause = quietest_moment(command)

    cond do
      before > @silence -> before
      length(command) < @time_for_a_pause -> @silence
      quietest_pause <= loudness.quietest + @nearly_the_quietest -> @silence
      quiet_since?(loudness, began) -> @silence
      true -> quietest_pause + @above_the_quietest_pause
    end
  end

  # Whether it was quiet for a moment after so many steps. A person can say one more thing softly after that.
  defp quiet_since?(loudness, began) do
    loudness.levels
    |> Enum.take(loudness.count - began)
    |> Enum.chunk_by(&(&1 < loudness.quietest + @near_the_quietest))
    |> Enum.any?(fn [level | _] = levels ->
      level < loudness.quietest + @near_the_quietest and length(levels) >= @a_pause
    end)
  end

  # After how many steps the command began, and how loud something can be now that sounded before it.
  defp before_the_first_word(loudness) do
    levels = Enum.reverse(loudness.levels)
    first = Enum.find_index(levels, &(&1 > loudness.loudest - @near_the_loudest))
    began = max(first - @before_the_first_word, 0)

    sounded =
      for {power, level} <-
            loudness.powers |> Enum.reverse() |> Enum.take(began) |> Enum.zip(levels),
          level > loudness.quietest + @above_the_quietest,
          do: power

    {began,
     if(length(sounded) >= @sounded, do: level(sounded) + @as_loud_as_before, else: @silence)}
  end

  @doc "Whether something sounded already before the first word, eg a television."
  @spec there_first?(t()) :: boolean()
  def there_first?(%__MODULE__{count: 0}), do: false

  def there_first?(%__MODULE__{} = loudness),
    do: elem(before_the_first_word(loudness), 1) > @silence

  defp quietest_moment(powers) do
    powers |> levels_over(@of_the_quietest) |> Enum.min(fn -> @no_quiet_yet end)
  end

  @doc """
  For how many steps nothing has sounded that can be the person.

  Somebody can end a sentence so softly that it is quiet already, and still they are louder than the room. What is no louder than
  something that was there before their first word is not the person, eg a television.
  """
  @spec still_for(t()) :: non_neg_integer()
  def still_for(%__MODULE__{} = loudness) do
    {_began, before} = before_the_first_word(loudness)
    limit = max(loudness.quietest + @near_the_quietest, before)
    Enum.find_index(loudness.levels, &(&1 >= limit)) || loudness.count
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
  Where in the sound the command is, when `now/1` says that something quieter goes on: after how many steps it begins, and after
  how many it ends.

  When nothing was there before the person, it is the whole sound, because what goes on can still be the person. Else, eg beside
  a television, the rest has the words of the television. There, the command is what is louder than the television now, with
  something around it. So the end of somebody who gets softer is in it too.
  """
  @spec command(t()) :: {first :: non_neg_integer(), last :: pos_integer()}
  def command(%__MODULE__{before: before, count: count} = loudness) do
    if there_before?(loudness) do
      {first, last} = louder_than_what_goes_on(loudness)
      around = max(@least_around, trunc(@part_around * (last - first)))
      {before + max(first - around, 0), before + min(last + around, count)}
    else
      {0, before + count}
    end
  end

  defp louder_than_what_goes_on(loudness) do
    levels = loudness.powers |> Enum.reverse() |> levels_over(@of_the_loudest)

    # Each level goes over some steps, so the last 2.5 seconds have fewer levels than steps.
    goes_on = levels |> Enum.take(-(@while - @of_the_loudest + 1)) |> Enum.max()
    limit = min(Enum.max(levels) - @near_the_loudest, goes_on + @louder_than_what_goes_on)
    louder = for {level, step} <- Enum.with_index(levels), level > limit, do: step
    {hd(louder), List.last(louder) + @of_the_loudest}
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
    last = max(List.last(loud) - @of_now + 1, first)

    quiet = for {level, step} <- levels, step in first..last, do: quiet?(loudness, level)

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

  defp loudest_part(powers) when length(powers) < @of_the_loudest, do: level(powers)
  defp loudest_part(powers), do: powers |> levels_over(@of_the_loudest) |> Enum.max()

  # The level of each so many steps in a row.
  defp levels_over(powers, steps),
    do: powers |> Enum.chunk_every(steps, 1, :discard) |> Enum.map(&level/1)

  # The level of the last so many steps, or `else_it_is` while there are fewer.
  defp last(%{count: count}, steps, else_it_is) when count < steps, do: else_it_is
  defp last(%{powers: powers}, steps, _else_it_is), do: powers |> Enum.take(steps) |> level()

  defp level(powers), do: 10 * :math.log10(Enum.sum(powers) / length(powers) + 1)
end
