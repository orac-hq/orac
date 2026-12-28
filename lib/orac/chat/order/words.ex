defmodule Orac.Chat.Order.Words do
  @moduledoc """
  The words that an order can have, and the place of each of them.

  Beside the names in the house (`Orac.Chat.Order.Names`), these are all that `Orac.Chat.Order.Reader` can read in an order for a thing.
  Any other word has no place, and with one such word outside of a question, nothing in the message is an order. So a word
  that is missing here costs a person a question, and no more than that. Put one in only when its place is the same in each
  sentence. "But", "not", "only" and "when" have none, because they change what the rest of the sentence means.
  """

  alias Orac.Chat.Sentence
  alias Orac.House.Key

  @typedoc """
  - `:nothing`: it changes nothing, eg "please", or a reason that people often give, eg "it's cold". In "It's dark outside, lights on",
    the lights outside are not the ones that they mean. But in "I'm cold outside, heater on", the word says where. `:this` is the same
    for a thing, eg in "this lamp", but "this weekend" is not each one. `:now` is the same for a thing, eg "right away". "Tonight" is
    not, because it can be later.
  - `:for`: whom or what it is for, eg "for the kids". That is a reason too, but a room or a timer can have such a name.
  - `:alone`: it changes nothing while it stands alone between two marks, eg "right" in "Right, lamp on".
  - `:wish`: "I need" and the like. It changes nothing too, but it begins something new. "Turn off the lamp, I need the heater" does not
    say how the heater goes.
  - `:you`: "can you" and the like. With one of these, a question is an order.
  - `:can_i_have`: it is a `:you` and a `:wish` in one, eg in "Can we have the lights on?". But "Can I have a recipe?" only `:asks`.
  - `:asks`: with this word a sentence asks something, eg "what". `:tells` is an order for an answer, eg "tell me".
  - `:turn`: a verb that needs a `:goes` beside it, eg "turn". `:put` and `:set` are also for the hands of a person, eg in "Put up the
    lights" or "Change the lamp". So `:put` has no "up" and no "down". `:set` has no "on" and no "off" either, but it has "to red".
  - `{:goes, keys}`: how something goes, eg "on". The `keys` are the ones that do it. `{:does, keys}` is the same as a verb, eg "mute".
    `{:plays, keys}` is one that is only for what shows or plays something, eg "watch". `{:goes_on, keys}` is the same for what is
    paused, eg "carry on". With no name, that one can also mean that Claude should talk on.
  - `:in`: it stands before a room. `:here` is the room of the person, and `:house` is each room.
  - `:it`: what is no thing in a room, eg "it", "everything" or "the film". `:one` is another thing of the kind that the person has just
    named.
  - `:all` and `:both`: how many of them.
  - `:alarm`: the words about an alarm are for `Orac.Chat.Order.Alarm`.
  """
  @type piece ::
          :nothing
          | :this
          | :now
          | :alone
          | :for
          | :wish
          | :you
          | :can_i_have
          | :asks
          | :tells
          | :turn
          | :put
          | :set
          | {:goes | :does | :plays | :goes_on, [Key.t(), ...]}
          | :in
          | :here
          | :house
          | :it
          | :one
          | :all
          | :both
          | :alarm

  @up [:volume_up, :brightness_up, :temperature_up, :speed_up, :position_up]
  @down [:volume_down, :brightness_down, :temperature_down, :speed_down, :position_down]
  @play [:play, :play_pause]

  # A sentence that begins with one of these asks something. With the second ones, it asks whether something is so.
  @asks ~w(what whats which who whos whose where wheres why how hows whens) ++
          for(is <- ~w(do does did is are was were will can should), do: "when " <> is)
  @asks_whether ~w(is isnt are arent am was were do does did has had should shall can could will would) ++
                  ["have you"]

  # Reasons that people often give, eg "it's a bit dark" or "I'm freezing". None of them says how a thing goes.
  @how ~w(so too very really quite getting) ++ ["a bit", "a little", "getting a bit"]
  @states ~w(cold freezing chilly hot boiling warm dark bright loud quiet late tired)
  @reasons for {who, where} <- [{"im", ""}, {"were", ""}, {"its", ""}, {"its", " outside"}],
               state <- @states ++ for(how <- @how, state <- @states, do: "#{how} #{state}"),
               do: "#{who} #{state}#{where}"

  # A row has words of one piece. A piece can have several rows.
  @rows [
    {:nothing, Enum.join(Sentence.yes(), ", ")},
    {:nothing,
     "please, pls, plz, thanks, thx, ta, cheers, thank you, thank you so much, thank you very much, thanks a lot,
      also, too, as well, again, back, oh, hey, hi, hello, well, so, then, for me, for us,
      a bit, a little, a little bit, good morning, good evening, good night, lets,
      alexa, siri, hey google, ok google, okay google"},
    {:nothing, Enum.join(@reasons, ", ")},
    {:nothing,
     "im home, were home, im going out, were going out, im off to bed, were off to bed, im going to bed, were going to bed,
      im going to sleep, were going to sleep, its bedtime, its time for bed, time for bed,
      i cant see a thing, i cant see anything, i cant hear a thing, i cant hear anything"},
    {:for,
     "for the kids, for the children, for the baby, for the guests, for the cat, for the dog,
      for the news, for the match, for the game, for the film, for the movie"},
    {:wish,
     "i want, i want to, i want you to, i need, i need to, i need you to, we want, we want to, we need, we need to,
      id like, id like to, id like you to, id love to, wed like, wed like to, lets have"},
    {:this, "this, that, these, those, some"},
    {:now,
     "now, right now, right away, straight away, immediately, for now, for the evening, for the night, for tonight, for a while,
      for an hour, for half an hour"},
    {:alone,
     "right, all right, alright, great, perfect, lovely, brilliant, excellent, good, fine, nice, cool, sure"},
    {:you, Enum.map_join(Sentence.can_you(), ", ", &"#{&1}, #{&1} possibly")},
    {:you, "can u, could u, will u, would u"},
    {:can_i_have,
     "can i have, can we have, could i have, could we have, may i have, may we have"},
    {:asks, Enum.join(@asks ++ @asks_whether, ", ")},
    {:tells,
     "tell, say, search, google, look up, look for, find, explain, read, show, write, give me, let me know"},
    {:turn, "turn, switch, flick, make"},
    {:put, "put, pop, stick"},
    {:set, "set, change"},
    {{:goes, [:power_on]}, "on"},
    {{:goes, [:power_off]}, "off"},
    {{:goes, @up}, "up"},
    {{:goes, @down}, "down"},
    {{:goes, [:brightness_up]}, "brighter"},
    {{:goes, [:brightness_down]}, "darker, dimmer"},
    {{:goes, [:temperature_up]}, "warmer, hotter"},
    {{:goes, [:temperature_down]}, "cooler, colder"},
    {{:goes, [:volume_up]}, "louder"},
    {{:goes, [:volume_down]}, "quieter"},
    {{:goes, [:speed_up]}, "faster"},
    {{:goes, [:speed_down]}, "slower"},
    {{:goes, [:colour_red]}, "red, to red"},
    {{:goes, [:colour_orange]}, "orange, to orange"},
    {{:goes, [:colour_yellow]}, "yellow, to yellow"},
    {{:goes, [:colour_green]}, "green, to green"},
    {{:goes, [:colour_blue]}, "blue, to blue"},
    {{:goes, [:colour_purple]}, "purple, to purple"},
    {{:goes, [:colour_white]}, "white, to white"},
    {{:does, [:power_on]}, "start"},
    {{:does, [:power_off, :stop]}, "stop"},
    {{:does, [:power_off]}, "kill"},
    {{:does, [:brightness_up]}, "brighten"},
    {{:does, [:brightness_down]}, "dim"},
    {{:does, [:mute]}, "mute, unmute"},
    {{:does, [:pause, :play_pause]}, "pause"},
    {{:plays, [:power_on]}, "watch, watch a, listen to, switch to, change to"},
    {{:plays, [:power_on | @play]}, "play, play on, start playing, resume"},
    {{:plays, @play}, "press play, press play on, hit play, hit play on, unpause"},
    {{:goes_on, @play},
     "go on, go on with, go on playing, carry on, carry on with, carry on playing, continue, continue with, continue playing,
      you can go on, you can carry on, you can continue, keep going, keep playing, let it play,
      back to film, back to movie, back to music, back to song"},
    {:in, "in"},
    {:here, "here, in here, in this room"},
    {:house, "everywhere, in the house, in the whole house, in every room, in all rooms"},
    {:it, "it, them, everything, film, movie, music, song, sound, volume"},
    {:one, "one, ones"},
    {:all, "all, all of, every, each"},
    {:both, "both, both of"},
    {:alarm,
     "alarm, alarms, wake me, wake us, remind me, remind us, snooze, let me sleep, let us sleep"}
  ]

  # People put these before a name or leave them out.
  @left_out ~w(the my our)

  # Before a word for one thing, eg "alarm", they can also say one of these.
  @its @left_out ++ ~w(this that)

  # With one of these, free words can mean the opposite, eg what a reminder says.
  @changes ~w(no not dont never but if when unless once until till instead)

  # A phrase in the rows can begin with one of these. Then the table has it in full too, eg "i am tired" beside "im tired".
  @in_full %{
    "i cant " => "i cannot ",
    "im " => "i am ",
    "were " => "we are ",
    "its " => "it is ",
    "id " => "i would ",
    "wed " => "we would "
  }
  @begins ~r/^(?:#{@in_full |> Map.keys() |> Enum.join("|")})/

  @table for {piece, row} <- @rows,
             phrase <- String.split(row, ~r/,\s*/),
             words <- [phrase, String.replace(phrase, @begins, &@in_full[&1])],
             into: %{},
             do: {String.split(words) -- @left_out, piece}

  @longest @table |> Map.keys() |> Enum.map(&length/1) |> Enum.max()

  @doc "The words that people put before a name or leave out."
  @spec left_out() :: [String.t(), ...]
  def left_out, do: @left_out

  @doc "The words with which a question begins, eg `\"what\"` or `\"when does\"`."
  @spec asks() :: [String.t(), ...]
  def asks, do: @asks

  @doc "The words with which a question begins when its answer is a yes or a no, eg `\"is\"`. Some of them can begin a wish too."
  @spec asks_whether() :: [String.t(), ...]
  def asks_whether, do: @asks_whether

  @doc "The words that people put before \"alarm\" or \"timer\" when there can be only one, eg `\"this\"`."
  @spec its() :: [String.t(), ...]
  def its, do: @its

  @doc "The words that can change what stands beside them into the opposite, eg `\"unless\"`. So free words may have none of them."
  @spec changes() :: [String.t(), ...]
  def changes, do: @changes

  @doc "The piece for exactly these words, or `nil`. They have none of `left_out/0`."
  @spec piece([String.t()]) :: piece() | nil
  def piece(words), do: @table[words]

  @doc "The same words without those that are one of these pieces, eg `:nothing`. The others stay as they are."
  @spec without([String.t()], [piece(), ...]) :: [String.t()]
  def without([], _pieces), do: []

  def without([word | others] = words, pieces) do
    case Enum.find(@longest..1//-1, &(piece(Enum.take(words, &1)) in pieces)) do
      nil -> [word | without(others, pieces)]
      count -> words |> Enum.drop(count) |> without(pieces)
    end
  end

  @doc """
  The pieces that have keys, eg `{:does, [:pause, :play_pause]}` and `{:goes, [:power_on]}` for "Pause the film and put the heater on". It
  leaves out each word that has no piece. So nobody has to read the words whole.
  """
  @spec with_keys([String.t()]) :: [piece()]
  def with_keys(words), do: words |> Enum.reject(&(&1 in @left_out)) |> in_a_row()

  defp in_a_row([]), do: []

  defp in_a_row(words) do
    count = Enum.find(@longest..1//-1, 1, &piece(Enum.take(words, &1)))
    {said, others} = Enum.split(words, count)

    case piece(said) do
      {_what, _keys} = piece -> [piece | in_a_row(others)]
      _no_key -> in_a_row(others)
    end
  end

  @doc "The words that say something of an order: all but \"please\", \"I want you to\", \"can you\", and the like."
  @spec telling([String.t()]) :: [String.t()]
  def telling(words), do: without(words, [:nothing, :wish, :you, :can_i_have])

  @doc """
  The patterns for some sentences, each beside what Claude can want with it. `short` has what stands for more than one word in them, eg
  `"TIME"`. A sentence is the whole text.
  """
  @spec patterns([{what, sentence :: String.t()}], short :: %{String.t() => String.t()}) :: [
          {what, Regex.t()}
        ]
        when what: term()
  def patterns(sentences, short) do
    for {what, sentence} <- sentences,
        pattern = String.replace(sentence, Map.keys(short), &Map.fetch!(short, &1)),
        do: {what, Regex.compile!("^#{pattern}$")}
  end

  @doc "How many words a piece has at most."
  @spec longest() :: pos_integer()
  def longest, do: @longest

  @doc """
  The sentences of a text, each with its words and its marks in a row, and whether it ends with a question mark.

  A time of the clock is one word, eg `"7:30"`. Each mark is one too, eg `","`, because a mark also needs a place. A quotation is no
  order, also with `'` in front of it.
  """
  @spec sentences(String.t()) :: [{[String.t(), ...], question? :: boolean()}]
  def sentences(text) do
    for sentence <- text |> with_one_look() |> String.split(~r/(?<=[.!?;…])\s+|\n/u),
        words =
          ~r/\d+:\d+|(?:\p{L}\p{M}*|\p{N})+|[^\s\p{L}\p{N}.!?;…]/u
          |> Regex.scan(sentence)
          |> List.flatten(),
        words != [],
        do: {words, sentence =~ ~r/\?[^\p{L}\p{N}]*\z/u}
  end

  @doc """
  A text in which each thing has only one look, in small letters. A person can write "7am", "7 a.m." or "07:00", and so can a
  speech-to-text.

  "The light's on" is a story, and "The lights on" can be an order. "Friday's alarm" is not the one on each Friday. "7.30 a.m.",
  "seven a.m.", "twenty-five", "10-minute" and "an hour and a half" are each one thing, with a mark or an "and" in it.
  """
  @spec with_one_look(String.t()) :: String.t()
  def with_one_look(text) do
    text
    |> String.replace(~r/(?<![\p{L}\p{M}\p{N}])['’]/u, "\"")
    |> String.replace(~r/(?<=[\p{L}\p{M}])['’]s(?=\s+(?:on|off|up|down)\b)/iu, " is")
    |> String.replace(~r/(?<=day|tomorrow|tonight)['’]s\b/iu, "")
    |> Sentence.plain()
    |> String.replace(~r/\b([ap])\.m\b\.?/, "\\1m")
    |> String.replace(~r/(?<=\d)\s*([ap])(?:\.m\b\.?|m\b)/, " \\1m")
    |> String.replace(~r/\b0?(\d{1,2})[.:](\d\d)\b/, "\\1:\\2")
    |> String.replace(~r/(?<=[\p{L}\p{M}\d])-(?=\p{L})/u, " ")
    |> String.replace(" and a half", " ½")
  end
end
