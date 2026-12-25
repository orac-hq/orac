defmodule Orac.Voice.Ear do
  @moduledoc """
  Hears one command of a person, and when it is over.

  It gets the sound in pieces of any length, from the end of the wake word on. When it needs the words in that sound, it says so,
  and somebody brings them. It knows the time only from the count of the samples. So it waits for nothing, and it asks nobody.

  How loud the sound is says when the person seems to be done (`Orac.Voice.Loudness`). Then the words decide:

  - **No words.** It was a knock on the table, or a cough. The ear forgets how loud that was, and listens on.
  - **The words of half a command**, eg "Turn off the". The person thinks, so the ear waits a little longer.
  - **Any other words** are the command.

  Beside a television, its words follow those of the person. So then the ear asks only for the words in the part of the sound
  around the command, and takes them as they are.

  The ear asks for the words early, when it has been quiet for a moment. They are there then when the quiet has lasted long
  enough, and the person waits less. If the person speaks on, these words count no more.

  The sound is what somebody said in their home. The ear lets it go when the command is over, and `inspect/1` shows neither the
  sound nor the words.
  """

  alias Orac.Voice.Loudness

  # One step is 10 milliseconds. The sound has 16,000 samples of 16 bits in each second, and one channel. Home Assistant brings
  # it like that from every device.
  @step 320

  # All times are in steps. The end of the wake word can be in the first ones, and it is no word of the command.
  @wake_word 30

  # For so long it has to be quiet before the ear asks for the words.
  @early 30

  # With nobody there, it is over after this. After a knock, the person gets some time in any case.
  @nobody 800
  @after_a_knock 300

  # For so long the person can think in the middle of a command. Whisper often puts a question mark behind half a question too,
  # eg "What's the weather in?", but most questions with one are whole.
  @think 200
  @think_after_a_question 100

  # It is over then, whatever happens. So a television that nobody can tell from a person does not hold the ear for ever.
  @longest 1500

  # No command ends with one of these, as a rule. Somebody who writes words down can put a full stop behind half a command too.
  @open ~w(the a an my our in at to of and or for with from by is are turn switch set make put play watch what what's both all)

  # Alone, these are a whole command or an answer.
  @alone ~w(play what both all)

  @derive {Inspect, only: [:steps, :loudness, :over?]}
  defstruct [
    :language,
    :loudness,
    :early,
    :early_words,
    :question,
    :think_until,
    answer?: false,
    wake_word: @wake_word,
    knock: 0,
    rest: "",
    sound: "",
    steps: 0,
    asked: 0,
    ended?: false,
    over?: false,
    says: []
  ]

  # - `steps`: how many steps of the sound it has heard, and `rest` is the beginning of the next one
  # - `early`: the number of the request that went out early, and `early_words` what came of it
  # - `question`: what waits for words now. `why` is why it seems to be over, `number` is the request, and `at` the step
  # - `think_until`: until which step the ear waits for the rest of the command
  # - `knock`: at which step the last knock was
  # - `ended?`: whether no more sound comes
  @opaque t :: %__MODULE__{}

  @typedoc "What somebody understood in a sound. The text is empty when there are no words in it."
  @type words :: {:ok, String.t()} | :no_answer

  @typedoc """
  Why it is over:

  - `:quiet`: the person was done, and the room was quiet
  - `:quieter`: the person was done, and something quieter went on
  - `:thinking`: the person did not go on with half a command
  - `:nobody`: nobody has said anything
  - `:too_long`: somebody or something did not stop
  - `:ended`: no more sound came, eg because the person pushed the button again
  """
  @type why :: :quiet | :quieter | :thinking | :nobody | :too_long | :ended

  @typedoc """
  What to do next:

  - `{:ask, number, sound}`: find out which words are in this sound, and give them to `words/3` with this number.
  - `{:over, why, words}`: the command is over. It comes once, and nothing comes after it.
  """
  @type event :: {:ask, pos_integer(), binary()} | {:over, why(), words()}

  @doc """
  An ear that has heard nothing yet.

  - `:language`: the language of the person, eg `"en-GB"`. The ear knows only for English which words no command ends with.
  - `:answer?`: whether the person answers a question. A door that bangs can sound like a "Yeah.", so then a bang never counts.
  - `:wake_word`: how many steps at the start can be the end of the wake word.
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    ear = struct!(__MODULE__, opts)
    %{ear | loudness: Loudness.new(ear.wake_word)}
  end

  @doc "Hears the next piece of the sound. With no event, the command goes on."
  @spec hear(t(), binary()) :: {t(), [event()]}
  def hear(%__MODULE__{over?: true} = ear, _sound), do: {ear, []}

  def hear(%__MODULE__{} = ear, sound) do
    {steps, rest} = in_steps(ear.rest <> sound)
    steps |> Enum.reduce(%{ear | rest: rest}, &step/2) |> events()
  end

  @doc "How many whole steps of 10 milliseconds a sound has."
  @spec length_of(binary()) :: non_neg_integer()
  def length_of(sound), do: div(byte_size(sound), @step)

  @doc "A sound in steps of 10 milliseconds, and the beginning of the next one."
  @spec in_steps(binary()) :: {[binary()], rest :: binary()}
  def in_steps(sound), do: in_steps(sound, [])

  defp in_steps(<<step::binary-size(@step), rest::binary>>, steps),
    do: in_steps(rest, [step | steps])

  defp in_steps(rest, steps), do: {Enum.reverse(steps), rest}

  @doc "Takes the words for the request with this number. Words that count no more change nothing."
  @spec words(t(), pos_integer(), words()) :: {t(), [event()]}
  def words(%__MODULE__{question: %{number: number}} = ear, number, words),
    do: ear |> judge(plain(words)) |> events()

  def words(%__MODULE__{early: number} = ear, number, words) when is_integer(number),
    do: {%{ear | early_words: plain(words)}, []}

  def words(%__MODULE__{} = ear, _number, _words), do: {ear, []}

  @doc "The words alone. For a sound with no words, the text can still have a mark in it, eg `\"...\"`."
  @spec plain(words()) :: words()
  def plain({:ok, text}),
    do: {:ok, if(text =~ ~r/[\p{L}\p{N}]/u, do: String.trim(text), else: "")}

  def plain(:no_answer), do: :no_answer

  @doc "How many steps at the start can be the end of the wake word."
  @spec wake_word(t()) :: non_neg_integer()
  def wake_word(%__MODULE__{wake_word: steps}), do: steps

  @doc "How long the sound is that it has heard, in steps of 10 milliseconds. After the end of the command, it hears nothing."
  @spec steps(t()) :: non_neg_integer()
  def steps(%__MODULE__{steps: steps}), do: steps

  @doc "No more sound comes. The ear takes the words that it has heard until now, as they are."
  @spec ended(t()) :: {t(), [event()]}
  def ended(%__MODULE__{over?: true} = ear), do: {ear, []}
  def ended(%__MODULE__{sound: ""} = ear), do: ear |> over(:nobody, {:ok, ""}) |> events()

  def ended(%__MODULE__{question: nil} = ear),
    do: %{ear | ended?: true} |> question(:ended) |> events()

  def ended(%__MODULE__{} = ear), do: {%{ear | ended?: true}, []}

  defp events(ear), do: {%{ear | says: []}, Enum.reverse(ear.says)}

  # What comes after the end counts no more. The longest time can be over while the ear still waits for words, and then no more
  # sound comes in.
  defp step(_sound, %{over?: true} = ear), do: ear
  defp step(_sound, %{steps: @longest} = ear), do: ear
  defp step(sound, ear), do: ear |> add(sound) |> decide() |> ask_early()

  defp add(ear, sound) do
    ear = %{ear | sound: ear.sound <> sound, steps: ear.steps + 1}

    if ear.steps > ear.wake_word,
      do: goes_on(%{ear | loudness: Loudness.hear(ear.loudness, Loudness.power(sound))}),
      else: ear
  end

  # When the person speaks on, the words of before count no more, and nobody has to wait for the rest of the command.
  defp goes_on(%{loudness: %{quiet_for: 0}} = ear),
    do: %{ear | early: nil, early_words: nil, think_until: nil}

  defp goes_on(ear), do: ear

  defp ask_early(%{loudness: %{quiet_for: steps}, early: nil, question: nil, over?: false} = ear)
       when steps >= @early,
       do: ask_for_all(ear)

  defp ask_early(ear), do: ear

  defp ask_for_all(ear) do
    ear = ask(ear, ear.sound)
    %{ear | early: ear.asked}
  end

  defp ask(ear, sound) do
    number = ear.asked + 1
    %{ear | asked: number, says: [{:ask, number, sound} | ear.says]}
  end

  # The ear waits for words, and those decide.
  defp decide(%{question: %{}} = ear), do: ear
  defp decide(%{steps: @longest} = ear), do: question(ear, :too_long)

  defp decide(%{think_until: until} = ear) when is_integer(until),
    do: if(ear.steps < until, do: ear, else: over(ear, :thinking, ear.early_words))

  defp decide(%{loudness: %{spoken?: false}} = ear) do
    if ear.steps < max(@nobody, ear.knock + @after_a_knock),
      do: ear,
      else: over(ear, :nobody, {:ok, ""})
  end

  defp decide(ear) do
    case Loudness.now(ear.loudness) do
      nil -> ear
      why -> if why == :quiet and bang?(ear), do: knock(ear, ear.steps), else: question(ear, why)
    end
  end

  defp bang?(ear), do: ear.answer? and Loudness.bang?(ear.loudness)

  # The part around the command is another sound than that of an early request.
  defp question(ear, :quieter) do
    {first, last} = Loudness.command(ear.loudness)
    ear = ask(ear, binary_part(ear.sound, first * @step, (last - first) * @step))
    %{ear | question: %{why: :quieter, number: ear.asked, at: ear.steps}}
  end

  defp question(ear, why) do
    ear = if ear.early, do: ear, else: ask_for_all(ear)
    ear = %{ear | question: %{why: why, number: ear.early, at: ear.steps}}
    if ear.early_words, do: judge(ear, ear.early_words), else: ear
  end

  # When no more sound comes in, there is nothing to wait for.
  defp judge(%{question: %{why: why, at: step}} = ear, words) do
    last? = ear.ended? or ear.steps == @longest

    cond do
      last? or words == :no_answer -> over(ear, why, words)
      words == {:ok, ""} -> knock(ear, step)
      why == :quiet and half?(words, ear.language) -> think(ear, words)
      true -> over(ear, why, words)
    end
  end

  # What came while the ear waited for the words counts from the start.
  defp knock(ear, step) do
    loudness = Loudness.forget(ear.loudness, step)
    %{ear | loudness: loudness, knock: step, question: nil, early: nil, early_words: nil}
  end

  # The person can have gone on already, before the words came. Then there is nothing to wait for.
  defp think(%{early: number, question: %{number: number}} = ear, {:ok, text} = words) do
    time = if String.ends_with?(text, "?"), do: @think_after_a_question, else: @think
    %{ear | question: nil, early_words: words, think_until: ear.steps + time}
  end

  defp think(ear, _words), do: %{ear | question: nil}

  defp over(ear, why, words) do
    event = {:over, why, words}
    %{ear | over?: true, question: nil, rest: "", sound: "", says: [event | ear.says]}
  end

  # Whisper writes no mark behind words that are cut, eg "Turn off the". One word alone can have none and be whole, eg "Louder".
  # Some other speech-to-texts never write a mark, and begin with a small letter. There, only the last word counts.
  defp half?({:ok, text}, language) do
    words =
      text |> String.downcase() |> String.replace(~r/[^\p{L}\p{N}' ]/u, "") |> String.split()

    case words do
      [_one] -> open?(words, language)
      _several -> text =~ ~r/\A\p{Lu}.*[^.?!]\z/su or open?(words, language)
    end
  end

  # In another language, one of these can end a command, eg "an" in German.
  defp open?([word], "en" <> _country) when word in @alone, do: false
  defp open?(["please"], "en" <> _country), do: true

  defp open?([turn, on], "en" <> _country)
       when turn in ["turn", "switch"] and on in ["on", "off"],
       do: true

  defp open?(words, "en" <> _country), do: List.last(words) in @open
  defp open?(_words, _another_language), do: false
end
