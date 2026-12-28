defmodule Orac.Chat.Sentence do
  @moduledoc """
  How a sentence for the ear is put together, and how one of a person is taken apart.

  For the ear, there are some small things, eg a capital at the start, and words in a row with an "or". A sentence of a person
  loses here what makes no difference to its meaning: its capitals and its apostrophes, each second form of a word
  (`in_one_form/1`), and the name of Orac (`without_name/1`). So a module that looks for an order or an answer needs a pattern
  for one form only.

  No speech-to-text knows the name of Orac, so it writes another word. That can be "Aurack", but also one with a meaning of
  its own, eg "Iraq" or "all right". Such a word is the name only where nothing else can stand.

  Be careful with the lists here. A new word for the name can take something away that a person has said. And the patterns of
  `Orac.Chat.AfterARing` are written in the one form of each word, so one of them can match nothing after a new pair in
  `@one_form`.
  """

  alias Orac.Files.Word

  # No speech-to-text knows the name of Orac, so it writes a word that sounds like it. These mean nothing else, eg "Orak", "Aurack",
  # "Urek" or "Alrak".
  @by_sound "(?:o|ou|au|a|u)r+(?:(?:a|o|ua|ae)(?:c|k|ck|q|g|ch|x|ct)|e[ckg]|a[dt])|[au]l(?:a|ra|ar)(?:c|k|ck|g|ch)|lorac"

  # No order begins or ends with one of these.
  @nearly_the_name ["ora", "or act", "or rack", "or wrack", "or egg", "or ask"]

  # No order begins with one of these, but it can end with one, eg "Watch The Lorax".
  @only_at_the_start ["all rack", "bora", "lorax"]

  # These have a meaning of their own, eg in "Turn off all right lamps", "Turn on the towel rack" or "What is the weather like in Iraq?".
  # When one of them stands for the name, there is a mark between it and the order.
  @sounds_like_it String.split(
                    "alright, all right, rack, a rack, oh rack, iraq, oracle, borax, aura, oura, or ac, or app, or at, or rag, o rag",
                    ", "
                  )

  # Each of these words has only one form in `in_one_form/1`. "Couldn't" is not here: with "I couldn't sleep at all", nobody knows what a
  # person wants.
  @one_form %{
    "do not" => "dont",
    "did not" => "didnt",
    "have not" => "havent",
    "will not" => "wont",
    "i will not" => "i wont",
    "we will not" => "we wont",
    "cannot" => "cant",
    "can not" => "cant",
    "isnt" => "is not",
    "it is" => "its",
    "it isnt" => "its not",
    "wasnt" => "was not",
    "we arent" => "were not",
    "wouldnt" => "would not",
    "shouldnt" => "should not",
    "mustnt" => "must not",
    "neednt" => "need not",
    "i am" => "im",
    "i will" => "ill",
    "id" => "i would",
    "we are" => "were",
    "we will" => "well",
    "wed" => "we would",
    "itll" => "it will",
    "itd" => "it would",
    "thatll" => "that will",
    "thatd" => "that would",
    "youll" => "you will",
    "there is" => "theres",
    "there isnt" => "theres not",
    "whats" => "what is",
    "whens" => "when is",
    "wheres" => "where is",
    "whos" => "who is",
    "hows" => "how is",
    "gimme" => "give me",
    "lemme" => "let me",
    "gonna" => "going to",
    "gotta" => "got to",
    "wanna" => "want to",
    "till" => "until"
  }

  # The longest ones come first, so that "I will not" is no "I'll not".
  @other_forms @one_form |> Map.keys() |> Enum.sort_by(&(-String.length(&1))) |> Enum.join("|")
  @other_form ~r/\b(?:#{@other_forms})\b/

  @yes ~w(yes yeah yea yep yup aye ok okay)

  # With "you" behind it, each of these makes an order polite.
  @can ~w(can could will would)

  # They say nothing of a thing on a list, eg in "A can of beans" or "One more lemon".
  @small_words ~w(the and for can with from some one more new)

  @doc "The same with a capital at its start."
  @spec capital(String.t()) :: String.t()
  def capital(words) do
    {first, rest} = String.split_at(words, 1)
    String.upcase(first) <> rest
  end

  @doc "The same with a small letter at its start, for the middle of a sentence."
  @spec small(String.t()) :: String.t()
  def small(words) do
    {first, rest} = String.split_at(words, 1)
    String.downcase(first) <> rest
  end

  @doc """
  Some words in a row, eg `"tea, coffee, or milk"` with the word `"or"`. The voice makes a short stop at each comma, so two of them
  have one too.
  """
  @spec in_a_row([String.t(), ...], word :: String.t()) :: String.t()
  def in_a_row([one], _word), do: one
  def in_a_row([one, another], word), do: "#{one}, #{word} #{another}"
  def in_a_row([one | others], word), do: "#{one}, #{in_a_row(others, word)}"

  @doc """
  The same in small letters. `"don't"` is one word there, with each kind of apostrophe. A letter that Unicode can write in two ways, eg
  `"é"`, is always the same there.
  """
  @spec plain(String.t()) :: String.t()
  def plain(text),
    do: text |> String.normalize(:nfc) |> String.downcase() |> String.replace(["'", "’"], "")

  @doc """
  The same as `plain/1`, with one form of each word that has several: `"I do not"` and `"I don't"` are both `"i dont"`, and `"till"` is
  `"until"`. So a pattern for such a text needs only that form.
  """
  @spec in_one_form(String.t()) :: String.t()
  def in_one_form(text), do: text |> plain() |> String.replace(@other_form, &@one_form[&1])

  @doc "The words for a yes, eg `\"yep\"`. In front of an order, they say nothing."
  @spec yes() :: [String.t(), ...]
  def yes, do: @yes

  @doc "The words that make an order polite, eg `\"could you\"`."
  @spec can_you() :: [String.t(), ...]
  def can_you, do: for(can <- @can, do: can <> " you")

  @doc """
  The words of a text, eg `["dont", "wake", "me"]`. What a word is, `Orac.Files.Word.slug/1` says. So a vowel sign of Hindi or Thai is a
  part of its word, and a picture is none.
  """
  @spec words(String.t()) :: [String.t()]
  def words(text), do: text |> plain() |> Word.slug() |> String.split("-", trim: true)

  @doc """
  Whether a text has a word from one of these things that `known` does not have. So `"How long does spinach keep?"` has one from
  `"A bag of spinach"`. A number says nothing of a thing, and neither does a word of one or two letters or a small one, eg "the".
  """
  @spec word_from?(String.t(), things :: [String.t()], known :: String.t()) :: boolean()
  def word_from?(text, things, known) do
    new = things |> Enum.flat_map(&telling_words/1) |> Kernel.--(telling_words(known))
    Enum.any?(telling_words(text), &(&1 in new))
  end

  # With no ending, so "tomatoes" and "tomato" are the same.
  defp telling_words(text) do
    for word <- words(text),
        word =~ ~r/\A[\p{L}\p{M}]{3,}\z/u and word not in @small_words,
        uniq: true,
        do: String.replace(word, ~r/(?<=\p{L}{3})[eisy]+\z/u, "")
  end

  @doc "The same with the name where a speech-to-text wrote a word that sounds like it: `\"Orac, stop.\"` for `\"Aurack, stop.\"`."
  @spec with_name(String.t()) :: String.t()
  def with_name(text), do: String.replace(text, ~r/\b(?:#{@by_sound})\b(?!['’])/iu, "Orac")

  @doc "The name of Orac, and the other words that can stand for it, in small letters. A text goes through `with_name/1` first."
  @spec names() :: [String.t(), ...]
  def names, do: ["orac"] ++ @nearly_the_name ++ @only_at_the_start ++ @sounds_like_it

  @doc """
  What a person says to Orac, without the name: `"Orac, turn the lamp on."` is `"Turn the lamp on."`, and `"Can Orac turn it on?"` is
  `"Can you turn it on?"`.

  A word of `names/0` with a meaning of its own is the name only where nothing else can stand: before the first mark, behind
  the last one, behind a "hey" or a "can", or between "I want" and a "to". Alone it is an answer, eg "All right."

  This is for the app, where it reads the words itself. Claude gets them as they are.
  """
  @spec without_name(String.t()) :: String.t()
  def without_name(text) do
    {name, any} = {one_of(["orac"]), one_of(names())}
    first = one_of(["orac"] ++ @nearly_the_name ++ @only_at_the_start)
    # Half an order can end with "or at", but it has no mark behind it then.
    last = one_of(["orac", "or at(?=[.!?…])"] ++ @nearly_the_name)
    mark = "[.,;:!?…–—]"
    the_end = "\\s*#{mark}*\\s*\\z"

    said =
      text
      |> with_name()
      |> String.replace(~r/\b(#{Enum.join(@can, "|")}) #{any}/iu, "\\1 you")
      |> String.replace(~r/\b(want|need|like|love) #{any}(?= to\b)/iu, "\\1 you")
      |> String.replace(~r/\A(?:#{any}\s*#{mark}+\s*)+/iu, "")
      |> String.replace(
        ~r/\A(?:(?:hey|hi|ok|okay)[,\s]+(?:#{any}(?=\s*#{mark})|#{first})|(?:or |for )?#{first})\s*#{mark}*\s*/iu,
        ""
      )
      |> String.replace(~r/[,;:–—]\s*#{any}(?=#{the_end})/iu, "")
      |> String.replace(~r/(?<=[.!?…])\s*#{any}#{the_end}/iu, "")
      |> String.replace(~r/\s+#{last}(?=#{the_end})|[,\s]*#{name}/iu, "")

    cond do
      said == text -> text
      said == "" and not (with_name(text) =~ ~r/#{name}/iu) -> text
      text =~ ~r/\A\p{Lu}/u -> capital(said)
      true -> said
    end
  end

  @doc """
  Whether somebody says only the name, or a word that stands for it, eg `"Orac."`, `"Alright."` or `"Hey Orac."`. For the "hey"
  too, a speech-to-text can write another short word, eg `"They alright."`.
  """
  @spec only_the_name?(String.t()) :: boolean()
  def only_the_name?(text) do
    text |> with_name() |> plain() =~
      ~r/\A\W*(?:(?:hey|hi|ok|okay|a|eh|he|say|they)\W+)?#{one_of(["or i" | names()])}\W*\z/u
  end

  # As whole words. "Orac's" is no call.
  defp one_of(words), do: "\\b(?:#{Enum.join(words, "|")})\\b(?!['’])"
end
