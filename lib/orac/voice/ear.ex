defmodule Orac.Voice.Ear do
  @moduledoc """
  Hears one command of a person, and when it is over.

  It gets the sound in pieces of any length, from the end of the wake word on. When it needs the words in that sound, it says so,
  and somebody brings them. It knows the time only from the count of the samples. So it waits for nothing, and it asks nobody.

  How loud the sound is says when the person seems to be done (`Orac.Voice.Loudness`). Then the words decide:

  - **No words.** It was a knock on the table, or a cough. The ear forgets how loud that was, and listens on.
  - **The words of half a command**, eg "Turn off the", or only the name of Orac. The person thinks, so the ear waits much longer.
  - **Words after which more can come**, eg a list. The ear waits a little longer.
  - **Words that turn everything off**, eg "Turn off everything downstairs." The next words can be what has to stay on, eg the
    freezer. So the ear waits for longer again. It does not when they are only about the lights, or when they are a question.
  - **Any other words** are the command.

  When the person speaks on, the words of before count no more. The name of Orac before a command or behind it decides nothing.

  Beside a television, it is never quiet, but something quieter goes on. Then the ear asks only for the words in the part of the
  sound with the command, and some words of the television can be in it too. A soft word of the person can be missing there, so an
  earlier text counts when it has more of the command. After words with which more can come, the ear waits until it is sure. A
  person can also get softer in a quiet room, eg when they walk away. There, only a few words are the command at once.

  Some speech-to-texts need only a moment. Then the ear asks for the words early, before it has been quiet for long enough, and
  the person waits less. A slow one does one sound after the other. There, each early request holds up the one that counts, so
  the ear asks only when it has to.

  Somebody can end a sentence so softly that it seems to be quiet already, and then an early request is too early for the last
  word. So when something came after a request that can be the person, the ear asks again. Whisper also leaves out a soft last
  word when no quiet follows it, and it hears words in the bang of a cup. So the ear puts some quiet behind the sound, but none
  beside a television.

  The sound is what somebody said in their home. The ear lets it go when the command is over, and `inspect/1` shows neither the
  sound nor the words.
  """

  alias Orac.Chat.Sentence
  alias Orac.Voice.Loudness

  # One step is 10 milliseconds. The sound has 16,000 samples of 16 bits in each second, and one channel. Home Assistant brings
  # it like that from every device.
  @step 320

  # All times are in steps. The end of the wake word can be in the first ones, and it is no word of the command.
  @wake_word 30

  # For so long it has to be quiet before the ear asks for the words early. That only helps when they are there before it has been
  # quiet for long enough (`Orac.Voice.Loudness.quiet/0`).
  @early 30

  # So much quiet goes behind the sound of a request: 1.5 seconds. With it, Whisper hears softer words, and beside a television
  # these are the wrong ones.
  @some_quiet :binary.copy(<<0>>, 150 * @step)

  # For so long it has to be quiet after words with which more can come, and after half a command. For any others,
  # `Orac.Voice.Loudness` knows how long. In another language than English, the ear knows no such words, and it waits after each
  # command for about as long as Home Assistant does without Orac. Whisper often puts a question mark behind half a question too,
  # eg "What's the weather in?", but most questions with one are whole.
  @careful 170
  @everything_off 250
  @another_language 140
  @half 270
  @half_a_question 170

  # With nobody there, it is over after this. After a knock, the person gets some time in any case.
  @nobody 800
  @after_a_knock 300

  # It is over then, whatever happens. So a television that nobody can tell from a person does not hold the ear for ever.
  @longest 1500

  # No command ends with one of these, as a rule. Somebody who writes words down can put a full stop behind half a command too.
  @open ~w(the a an my our in at to of and or for with from by is are turn switch set make put play watch what what's both all
           except but not don't without if when until after than living dining)

  # Alone, these are a whole command or an answer.
  @alone ~w(play what both all don't)

  # With one of these, the person names more than one thing.
  @names_more ~w(all every everything everywhere whole entire both each other)

  # With one of these and "off", what has to stay on can go off, eg a freezer. When a lamp is named, only "everything" says so.
  @all_of_it ~w(all every everywhere whole entire)
  @lamps ~w(light lights lamp lamps)

  # With one of these, words that look like a question ask for something to go off.
  @turn ~w(turn switch shut)

  # With one of these, the person leaves something out.
  @leaves_out ~w(except but not without apart besides leave keep don't)

  # With one of these they do it too, until they have said on which list the things go.
  @until_the_list ~w(and add)

  # With one of these in a sentence behind a whole command, the person adds something, or takes something back.
  @goes_on ~w(and also no only just stay stays wait stop never) ++ @leaves_out

  # With more words than this, a softer sound that was not there before can still be the same person.
  @a_few 4

  # How sure the ear can be that a person is done when something quieter goes on, from the least to the most.
  @how_sure %{perhaps: 0, probably: 1, surely: 2}

  @derive {Inspect, only: [:steps, :loudness, :over?]}
  defstruct [
    :language,
    :loudness,
    :question,
    :takes,
    answer?: false,
    wake_word: @wake_word,
    needs: :perhaps,
    knock: 0,
    rest: "",
    sound: "",
    steps: 0,
    asked: 0,
    waits_for: %{},
    texts: [],
    ended?: false,
    over?: false,
    says: []
  ]

  # - `steps`: how many steps of the sound it has heard, and `rest` is the beginning of the next one
  # - `waits_for`: each request without an answer yet, by its number, and at which step the ear asked
  # - `texts`: each text that has come in, the last one first
  # - `question`: the request that decides, with its `number`, `at` which step the ear asked, its `words` as soon as they are
  #   there, the same without the name of Orac (`command`), and `why` the ear asked: it was `:quiet`, or something quieter went
  #   on, or no more sound counts (`:last`). The words of the request `before` it stay with it when they were a whole command
  # - `needs`: how sure the ear has to be that the person is done when something quieter goes on
  # - `knock`: at which step the last knock was
  # - `ended?`: whether no more sound comes
  @opaque t :: %__MODULE__{}

  @typedoc "What somebody understood in a sound. The text is empty when there are no words in it."
  @type words :: {:ok, String.t()} | :no_answer

  @typedoc """
  Why it is over:

  - `:quiet`: the person was done, and the room was quiet
  - `:quieter`: the person was done, and something quieter went on
  - `:thinking`: the person did not go on with half a command, or after the name of Orac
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
  - `:takes`: how many milliseconds the words of the last command took, if somebody knows it.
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

  @doc "Takes the words for the request with this number."
  @spec words(t(), pos_integer(), words()) :: {t(), [event()]}
  def words(%__MODULE__{over?: false} = ear, number, words)
      when is_map_key(ear.waits_for, number) do
    {step, waits_for} = Map.pop!(ear.waits_for, number)
    words = plain(words)
    %{ear | waits_for: waits_for} |> remember(words) |> found(number, step, words) |> events()
  end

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
  def ended(%__MODULE__{} = ear), do: %{ear | ended?: true} |> no_more() |> events()

  defp events(ear), do: {%{ear | says: []}, Enum.reverse(ear.says)}

  # What comes after the end counts no more. The longest time can be over while the ear still waits for words, and then no more
  # sound comes in.
  defp step(_sound, %{over?: true} = ear), do: ear
  defp step(_sound, %{steps: @longest} = ear), do: ear
  defp step(sound, ear), do: ear |> add(sound) |> goes_on() |> decide()

  defp add(ear, sound) do
    ear = %{ear | sound: ear.sound <> sound, steps: ear.steps + 1}

    if ear.steps > ear.wake_word,
      do: %{ear | loudness: Loudness.hear(ear.loudness, Loudness.power(sound))},
      else: ear
  end

  # When the person speaks on, the words of before count no more.
  defp goes_on(%{question: %{why: :quiet}, loudness: %{quiet_for: 0}} = ear),
    do: %{ear | question: nil}

  defp goes_on(ear), do: ear

  defp decide(%{steps: @longest} = ear), do: no_more(ear)

  defp decide(%{question: nil, loudness: %{spoken?: false}} = ear) do
    if ear.steps < max(@nobody, ear.knock + @after_a_knock),
      do: ear,
      else: over(ear, :nobody, {:ok, ""})
  end

  # Until the words are there, nothing else decides.
  defp decide(%{question: %{why: {:quieter, _how_sure}}} = ear), do: ear

  defp decide(ear) do
    case Loudness.now(ear.loudness) do
      nil -> ask_early(ear)
      :quiet -> quiet(ear)
      {:quieter, how_sure} -> quieter(ear, how_sure)
    end
  end

  # One request at a time, because a speech-to-text does one sound after the other.
  defp ask_early(ear) do
    if ear.waits_for == %{} and quick?(ear) and early?(ear),
      do: ask_for_all(ear, :quiet),
      else: ear
  end

  defp early?(%{question: nil, loudness: loudness}), do: loudness.quiet_for >= @early

  # The person has ended the sentence softly since the request before.
  defp early?(ear), do: not whole?(ear) and Loudness.still_for(ear.loudness) >= @early

  # Whether nothing that can be the person came after the last request.
  defp whole?(%{question: %{at: at}} = ear),
    do: Loudness.still_for(ear.loudness) >= ear.steps - at

  # The time is in milliseconds, and one step is 10 of them.
  defp quick?(%{takes: time}),
    do: is_integer(time) and time <= (Loudness.quiet() - @early) * 10

  defp quiet(ear) do
    cond do
      ear.answer? and Loudness.bang?(ear.loudness) -> knock(ear, ear.steps)
      ear.question == nil -> ask_for_all(ear, :quiet)
      true -> ear |> ask_early() |> judge()
    end
  end

  defp quieter(ear, how_sure) do
    cond do
      not enough?(how_sure, ear.needs) -> ear
      ear.answer? and Loudness.bang?(ear.loudness) -> knock(ear, ear.steps)
      # The words can say that the person goes on. With a slow speech-to-text, that is one request too many.
      how_sure == :perhaps and not quick?(ear) -> ear
      true -> ask(ear, {:quieter, how_sure}, the_command(ear))
    end
  end

  # A person can speak at once, so the end of the wake word can also be the first word of a command.
  defp the_command(ear) do
    {first, last} = Loudness.command(ear.loudness)
    first = if first > ear.wake_word, do: first, else: 0
    binary_part(ear.sound, first * @step, (last - first) * @step)
  end

  # The words until now are the command, as they are.
  defp no_more(%{question: nil} = ear), do: ask_for_all(ear, :last)
  defp no_more(%{question: %{words: nil}} = ear), do: ear
  defp no_more(%{question: %{words: words}} = ear), do: over(ear, why_no_more(ear), words)

  defp no_more?(ear), do: ear.ended? or ear.steps == @longest
  defp why_no_more(ear), do: if(ear.ended?, do: :ended, else: :too_long)

  # Asks for the words in all of the sound until now.
  defp ask_for_all(ear, why) do
    sound = if Loudness.there_first?(ear.loudness), do: ear.sound, else: ear.sound <> @some_quiet
    ask(ear, why, sound)
  end

  defp ask(ear, why, sound) do
    number = ear.asked + 1

    %{
      ear
      | asked: number,
        waits_for: Map.put(ear.waits_for, number, ear.steps),
        question: %{
          number: number,
          at: ear.steps,
          why: why,
          words: nil,
          command: nil,
          before: nil
        },
        says: [{:ask, number, sound} | ear.says]
    }
  end

  defp remember(ear, {:ok, text}), do: %{ear | texts: [text | ear.texts]}
  defp remember(ear, :no_answer), do: ear

  defp found(%{question: %{number: number}} = ear, number, step, words) do
    cond do
      no_more?(ear) -> over(ear, why_no_more(ear), words)
      words == {:ok, ""} -> knock(ear, step)
      true -> ear |> with_words(words) |> judge()
    end
  end

  # The person has gone on since then. But when there were no words until then, that was no person.
  defp found(ear, _number, step, {:ok, ""}), do: knock(ear, step)
  defp found(ear, _number, _step, _words), do: ear

  # How loud it was until this step says nothing. What came after it counts from the start.
  defp knock(%{knock: later} = ear, step) when later >= step, do: ear

  defp knock(ear, step) do
    question = if ear.question && ear.question.at > step, do: ear.question
    %{ear | loudness: Loudness.forget(ear.loudness, step), knock: step, question: question}
  end

  # The words can be there before it has been quiet for long enough.
  defp judge(%{question: %{words: nil}} = ear), do: ear

  defp judge(%{question: %{why: :quiet, words: words}, loudness: loudness} = ear) do
    {why, steps} = waits(ear.question, ear)

    cond do
      loudness.quiet_for < steps -> ear
      words == :no_answer or long_enough_then?(ear, steps) or whole?(ear) -> over(ear, why, words)
      # Something has sounded since the ear asked, and that can be the soft end of the sentence.
      true -> ear |> ask_for_all(:quiet) |> after_the_words(words, {why, steps})
    end
  end

  defp judge(%{question: %{why: {:quieter, how_sure}, words: words}} = ear) do
    needs = needs(ear.question.command, ear.language)

    if enough?(how_sure, needs),
      do: over(ear, :quieter, words),
      else: %{ear | needs: needs, question: nil}
  end

  # Whether it had been quiet for so long when the ear asked.
  defp long_enough_then?(%{question: %{at: at}, loudness: %{quiet_for: now}} = ear, steps),
    do: now - (ear.steps - at) >= steps

  defp after_the_words(ear, words, waited) do
    before = if waited == {:quiet, Loudness.quiet()}, do: words
    %{ear | question: %{ear.question | before: before}}
  end

  defp with_words(%{question: question} = ear, words) do
    words = fullest(question, words, ear)
    %{ear | question: %{question | words: words, command: command(words, ear.language)}}
  end

  defp fullest(%{why: {:quieter, _how_sure}}, {:ok, text} = words, ear) do
    command = command(words, ear.language)
    {:ok, Enum.find(ear.texts, text, &more_of_it?(command({:ok, &1}, ear.language), command))}
  end

  defp fullest(%{before: before}, words, _ear), do: without_more_sentences(before, words)

  # A speech-to-text can write the name as eg "Alright", with a mark behind it. Then it looks as if more can come.
  defp command({:ok, text}, "en" <> _country), do: {:ok, Sentence.without_name(text)}
  defp command(words, _another_language), do: words

  # Whether an earlier text has more of the same command: it goes on behind the same words, or it leaves something out and the
  # last one does not, eg "Don't turn off the freezer." With more than one sentence, the others can be those of the television.
  defp more_of_it?({:ok, earlier}, {:ok, text}) do
    {earlier_words, words} = {in_words(earlier), in_words(text)}

    not (earlier =~ ~r/[.!?…]\s+\S/u) and same_command?(earlier_words, words) and
      (goes_on_behind?(earlier_words, words) or
         (has?(earlier, @leaves_out) and not has?(text, @leaves_out)))
  end

  defp same_command?(words, others), do: not MapSet.disjoint?(in_threes(words), in_threes(others))
  defp in_threes(words), do: words |> Enum.chunk_every(3, 1, :discard) |> MapSet.new()

  defp goes_on_behind?(earlier, words) when length(earlier) > length(words),
    do: earlier |> Enum.zip(words) |> Enum.all?(&same_word?/1)

  defp goes_on_behind?(_earlier, _words), do: false

  # Whisper writes the same number in digits or as a word, eg "7" and "seven".
  defp same_word?({word, word}), do: true
  defp same_word?({one, other}), do: digits?(one) != digits?(other)

  defp digits?(word), do: word =~ ~r/\A\d+\z/

  # What sounds on after a whole command can also be something else, eg a television. Its words are more sentences, and they
  # do not count. But a person can also say something behind it softly, eg "Except the one in the hall."
  defp without_more_sentences({:ok, before}, {:ok, text}) do
    more = String.replace_prefix(text, before, "")

    if before =~ ~r/[.!?]\z/ and more != text and not has?(more, @goes_on),
      do: {:ok, before},
      else: {:ok, text}
  end

  defp without_more_sentences(_nothing, words), do: words

  defp over(ear, why, words) do
    event = {:over, why, words}
    %{ear | over?: true, question: nil, rest: "", sound: "", texts: [], says: [event | ear.says]}
  end

  # For how long it has to be quiet after these words, and why it is over then.
  defp waits(%{words: :no_answer}, _ear), do: {:quiet, Loudness.quiet()}

  defp waits(%{words: {:ok, words}, command: {:ok, text}}, %{language: language} = ear) do
    cond do
      only_the_name?(words, ear) -> {:thinking, @half}
      half?(text, language) and String.ends_with?(text, "?") -> {:thinking, @half_a_question}
      half?(text, language) -> {:thinking, @half}
      everything_off?(text, language) -> {:quiet, @everything_off}
      more_can_come?(text, language) and english?(language) -> {:quiet, @careful}
      not english?(language) -> {:quiet, @another_language}
      true -> {:quiet, Loudness.quiet()}
    end
  end

  # Somebody can say the name first, and think then. But after a question, a word that sounds like it can be the answer, eg "Alright."
  defp only_the_name?(words, ear),
    do: english?(ear.language) and not ear.answer? and Sentence.only_the_name?(words)

  # How sure it has to be after these words that the person is done, when something quieter goes on.
  defp needs(:no_answer, _language), do: :perhaps

  defp needs({:ok, text}, language) do
    cond do
      more_can_come?(text, language) -> :surely
      length(in_words(text)) > @a_few -> :probably
      true -> :perhaps
    end
  end

  defp enough?(how_sure, needs), do: @how_sure[how_sure] >= @how_sure[needs]

  # Between the parts of a list, there is a mark. What follows it here is more than a "please". Beside a television, it can also
  # stand between the command and other words. Then the ear waits for longer than it has to, and no list is cut.
  defp more_can_come?(text, language),
    do: names_more?(text, language) or text =~ ~r/[.,;:!?…]\s+(?!please\b)\S/iu

  # In another language the ear knows no words, so these can always do it.
  defp names_more?(text, language) do
    not english?(language) or has?(text, @names_more ++ @leaves_out) or
      (has?(text, @until_the_list) and not has?(text, ["list"]))
  end

  defp everything_off?(text, language) do
    english?(language) and has?(text, ["off"]) and not one_question?(text) and
      (has?(text, ["everything"]) or (has?(text, @all_of_it) and not has?(text, @lamps)))
  end

  # A question turns nothing off, eg "Is everything off?" But "Is it possible to turn everything off?" is a command.
  defp one_question?(text),
    do: text =~ ~r/\A(is|are|was|were|did|has)\b[^.!?…]*\?\z/iu and not has?(text, @turn)

  defp has?(text, some), do: Enum.any?(in_words(text), &(&1 in some))

  defp english?(language), do: match?("en" <> _country, language)

  # Whisper writes no mark behind words that are cut, eg "Turn off the", or three full stops. One word alone can have none and be
  # whole, eg "Louder". Some other speech-to-texts never write a mark, and begin with a small letter or write only capital ones.
  # There, only the last word counts.
  defp half?(text, language) do
    words = in_words(text)

    text =~ ~r/(\.\.\.|[…,،、:–—-])\z/u or open?(words, language) or
      (length(words) > 1 and text =~ ~r/\A\p{Lu}(?=.*\p{Ll}).*[\p{L}\p{M}\p{N}]\z/su)
  end

  # In another language, one of these can end a command, eg "an" in German.
  defp open?([word], "en" <> _country) when word in @alone, do: false
  defp open?(["please"], "en" <> _country), do: true

  defp open?([turn, on], "en" <> _country)
       when turn in ["turn", "switch"] and on in ["on", "off"],
       do: true

  defp open?(words, "en" <> _country), do: List.last(words) in @open
  defp open?(_words, _another_language), do: false

  defp in_words(text) do
    text
    |> String.downcase()
    |> String.replace("’", "'")
    |> String.replace(~r/[^\p{L}\p{M}\p{N}' ]/u, "")
    |> String.split()
  end
end
