defmodule Orac.Voice.EarTest do
  use ExUnit.Case, async: true

  import Orac.TestSound

  alias Orac.Voice.Ear

  @all "Turn off the reading lamp."

  describe "a command in a quiet room" do
    test "success: it is over after 0.7 seconds of quiet, and the words are asked for before that" do
      sound = quiet(0.5) <> speech(1.2) <> quiet(5)
      {ear, [{1, asked_at, asked}]} = until_asked(Ear.new(), sound)

      # The quiet begins after 1.7 seconds. The loudness is that of the last 0.05 seconds, so it needs a moment too.
      assert_in_delta asked_at, 1.7 + 0.3, 0.06
      assert asked == binary_part(sound, 0, byte_size(asked))
      assert_in_delta seconds(asked), asked_at, 0.001

      {ear, []} = Ear.words(ear, 1, {:ok, @all})
      assert {at, :quiet, {:ok, @all}} = until_over(ear, rest(sound, asked_at))
      assert_in_delta asked_at + at, 1.7 + 0.7, 0.06
    end

    test "success: when the words come later than the quiet has lasted, they end it at once" do
      {ear, _asked} = until_asked(Ear.new(), quiet(0.5) <> speech(1) <> quiet(1))
      {ear, []} = Ear.hear(ear, quiet(1))
      assert {_ear, [{:over, :quiet, {:ok, @all}}]} = Ear.words(ear, 1, {:ok, @all})
    end

    test "success: a pause of half a second does not end it, and the words of the first half count no more" do
      sound = quiet(0.5) <> speech(0.8) <> quiet(0.5) <> speech(0.8) <> quiet(3)
      {ear, [{1, first_at, _half}]} = until_asked(Ear.new(), sound)
      {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the reading"})

      {ear, [{2, more, all}]} = until_asked(ear, rest(sound, first_at))
      assert_in_delta seconds(all), first_at + more, 0.001

      {ear, []} = Ear.words(ear, 2, {:ok, @all})
      assert {_at, :quiet, {:ok, @all}} = until_over(ear, rest(sound, first_at + more))
    end

    test "success: a person can speak softly at the end, and can be far away" do
      sound = quiet(0.5) <> speech(1) <> softer(4, 0.5) <> quiet(3)
      {_ear, [{1, at, _sound}]} = until_asked(Ear.new(), sound)
      assert_in_delta at, 2.0 + 0.3, 0.06

      # 40 dB less.
      {_ear, [{1, at, _sound}]} =
        until_asked(Ear.new(), softer(9_999, 0.5) <> softer(100, 1.5) <> softer(9_999, 3))

      assert_in_delta at, 2.0 + 0.3, 0.06
    end
  end

  describe "what the words say" do
    test "success: with no words it was a knock, and the ear listens on from there" do
      {ear, at} = asks_after(Ear.new(), quiet(0.5) <> knock() <> quiet(2))

      # The person begins to speak while the ear still waits for the words of the knock.
      {ear, []} = Ear.hear(ear, quiet(0.5) <> speech(0.6))
      assert_in_delta at, 0.7 + 0.3, 0.06
      {ear, []} = Ear.words(ear, 1, {:ok, " ... "})

      {ear, [{2, _at, sound}]} = until_asked(ear, speech(0.6) <> quiet(3))
      assert seconds(sound) > 2.0
      {ear, []} = Ear.words(ear, 2, {:ok, @all})
      assert {_at, :quiet, {:ok, @all}} = until_over(ear, quiet(3))
    end

    test "success: after half a command, the person has two seconds to go on" do
      for half <- ["Turn off the", "Turn off the lamp in.", "Turn on.", "Please."] do
        {ear, _at} = asks_after(Ear.new(language: "en-GB"), quiet(0.5) <> speech(1) <> quiet(1))
        {ear, []} = Ear.words(ear, 1, {:ok, half})
        assert {at, :thinking, {:ok, ^half}} = until_over(ear, quiet(5))
        assert_in_delta at, 0.4 + 2, 0.06
      end
    end

    # In some languages, no word begins with a capital letter, and a sentence ends with another mark.
    test "success: with no mark and no capital letter, only the last word can say that it is half a command" do
      for {language, text, why} <- [
            {"en", "turn off the lamp", :quiet},
            {"en", "turn off the", :thinking},
            {"hi", "लैंप बंद करो।", :quiet}
          ] do
        {ear, _at} = asks_after(Ear.new(language: language), quiet(0.5) <> speech(1) <> quiet(1))
        {ear, []} = Ear.words(ear, 1, {:ok, text})
        assert {^text, {_at, ^why, {:ok, ^text}}} = {text, until_over(ear, quiet(5))}
      end
    end

    # Whisper puts a question mark behind half a question too.
    test "success: after a question that can be half of one, the person has one second to go on" do
      for {half, time} <- [{"What's the weather in?", 1}, {"What's the weather in", 2}] do
        {ear, _at} = asks_after(Ear.new(language: "en"), quiet(0.5) <> speech(1) <> quiet(1))
        {ear, []} = Ear.words(ear, 1, {:ok, half})
        assert {at, :thinking, {:ok, ^half}} = until_over(ear, quiet(5))
        assert_in_delta at, 0.4 + time, 0.06
      end
    end

    test "success: when the person goes on in time, the whole command counts" do
      {ear, _at} = asks_after(Ear.new(language: "en"), quiet(0.5) <> speech(1) <> quiet(1))
      {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the"})

      # Almost two seconds later, and the pause is longer than the words. Until it is quiet again, nobody asks.
      {ear, [{2, more, sound}]} = until_asked(ear, quiet(1.9) <> speech(0.5) <> quiet(3))
      assert_in_delta more, 1.9 + 0.5 + 0.3, 0.06
      assert_in_delta seconds(sound), 1.8 + more, 0.06

      {ear, []} = Ear.words(ear, 2, {:ok, @all})
      assert {_at, :quiet, {:ok, @all}} = until_over(ear, quiet(3))
    end

    test "success: half a command does not hold up a person who went on before its words came" do
      {ear, _at} = asks_after(Ear.new(language: "en"), quiet(0.5) <> speech(1) <> quiet(1))
      {ear, []} = Ear.hear(ear, quiet(0.6) <> speech(0.5) <> quiet(0.5))
      {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the"})

      # It has been quiet for half a second already.
      {ear, [{2, 0.01, _sound}]} = until_asked(ear, quiet(1))
      {ear, []} = Ear.words(ear, 2, {:ok, @all})
      assert {at, :quiet, {:ok, @all}} = until_over(ear, quiet(3))
      assert_in_delta at, 0.7 - 0.5, 0.06
    end

    test "success: a word alone can be a whole command, and in another language each last word can" do
      for {language, words} <- [
            {"en", "Louder"},
            {"en", "Play."},
            {"en", "Both"},
            {"en", "What?"},
            {"de", "Mach das Licht an."}
          ] do
        {ear, _at} =
          asks_after(Ear.new(language: language), quiet(0.5) <> speech(1) <> quiet(1))

        {ear, []} = Ear.words(ear, 1, {:ok, words})
        assert {_at, :quiet, {:ok, ^words}} = until_over(ear, quiet(1))
      end
    end

    test "failure: when nobody finds out the words, it is over all the same" do
      {ear, _at} = asks_after(Ear.new(), quiet(0.5) <> speech(1) <> quiet(1))
      {ear, []} = Ear.words(ear, 1, :no_answer)
      assert {_at, :quiet, :no_answer} = until_over(ear, quiet(1))
    end
  end

  describe "beside a television" do
    test "success: it is over when only something quieter goes on, with the words around the command" do
      sound = television(2) <> speech(1.5) <> television(6)
      {ear, [{1, at, asked}]} = until_asked(Ear.new(), sound)
      assert at < 3.5 + 3

      # All of the command is in it, with 0.8 of its length on each side. The loudness is that of 0.15 seconds, so the command
      # seems to be a little longer than it is.
      assert {start, _length} = :binary.match(sound, asked)
      assert_in_delta start / 32_000, 2 - 0.8 * 1.7, 0.15
      assert_in_delta seconds(asked), 1.7 + 2 * 0.8 * 1.7, 0.15

      # The words of the television can follow, so the last one says nothing.
      assert {_ear, [{:over, :quieter, {:ok, "Louder. And now the"}}]} =
               Ear.words(ear, 1, {:ok, "Louder. And now the"})
    end

    test "success: one that is as loud as the person ends it after 15 seconds" do
      {ear, [{1, at, asked}]} = until_asked(Ear.new(), quiet(0.5) <> speech(20))
      assert at == 15.0
      assert seconds(asked) == 15.0
      assert {ear, []} = Ear.hear(ear, speech(5))
      assert {_ear, [{:over, :too_long, {:ok, ""}}]} = Ear.words(ear, 1, {:ok, ""})
    end
  end

  describe "with no command" do
    test "success: after 8 seconds with nobody it is over, and nobody has to look for words" do
      assert {8.0, :nobody, {:ok, ""}} = until_over(Ear.new(), quiet(20))
    end

    test "success: after a late knock, the person still gets 3 seconds" do
      {ear, at} = asks_after(Ear.new(), quiet(7) <> knock() <> quiet(1))
      {ear, []} = Ear.hear(ear, quiet(0.4))
      {ear, []} = Ear.words(ear, 1, {:ok, ""})
      assert {more, :nobody, {:ok, ""}} = until_over(ear, quiet(10))
      assert_in_delta at + 0.4 + more, 7.1 + 0.7 + 3, 0.1
    end

    test "success: the end of the wake word is no word of the command" do
      assert {8.0, :nobody, {:ok, ""}} = until_over(Ear.new(), speech(0.28) <> quiet(20))
      {_ear, at} = asks_after(Ear.new(wake_word: 0), speech(0.28) <> quiet(20))
      assert at < 1
    end
  end

  describe "an answer to a question" do
    # A door can sound like a "Yeah." to the one who writes down the words.
    test "success: a bang is no answer, and a short word is one" do
      door = quiet(1) <> knock() <> quiet(3)
      {ear, _at} = asks_after(Ear.new(answer?: true), door)
      {ear, []} = Ear.words(ear, 1, {:ok, "Yeah."})
      assert {_at, :nobody, {:ok, ""}} = until_over(ear, quiet(10))

      {ear, _at} = asks_after(Ear.new(), door)
      {ear, []} = Ear.words(ear, 1, {:ok, "Yeah."})
      assert {_at, :quiet, {:ok, "Yeah."}} = until_over(ear, quiet(10))

      {ear, _at} = asks_after(Ear.new(answer?: true), quiet(1) <> speech(0.3) <> quiet(3))
      {ear, []} = Ear.words(ear, 1, {:ok, "Yeah."})
      assert {_at, :quiet, {:ok, "Yeah."}} = until_over(ear, quiet(10))
    end
  end

  describe "when no more sound comes" do
    test "success: the words until then are the command, also half ones" do
      {ear, []} = Ear.hear(Ear.new(), quiet(0.5) <> speech(1))
      assert {ear, [{:ask, 1, sound}]} = Ear.ended(ear)
      assert seconds(sound) == 1.5

      assert {ear, [{:over, :ended, {:ok, "Turn off the"}}]} =
               Ear.words(ear, 1, {:ok, "Turn off the"})

      assert Ear.ended(ear) == {ear, []}
      assert Ear.hear(ear, speech(1)) == {ear, []}
    end

    test "success: words that are on their way count, and nobody asks again" do
      {ear, _at} = asks_after(Ear.new(), quiet(0.5) <> speech(1) <> quiet(1))
      assert {ear, []} = Ear.ended(ear)
      assert {_ear, [{:over, :ended, {:ok, @all}}]} = Ear.words(ear, 1, {:ok, @all})
    end

    test "success: a knock at the very end leaves nobody waiting" do
      {ear, _at} = asks_after(Ear.new(), quiet(0.5) <> knock() <> quiet(1))
      {ear, []} = Ear.hear(ear, quiet(1))
      assert {ear, []} = Ear.ended(ear)
      assert {_ear, [{:over, :quiet, {:ok, ""}}]} = Ear.words(ear, 1, {:ok, ""})
    end

    test "success: with no sound at all, nobody has said anything" do
      assert {_ear, [{:over, :nobody, {:ok, ""}}]} = Ear.ended(Ear.new())
    end
  end

  test "invariant: it makes no difference in which pieces the sound comes" do
    sound = quiet(0.5) <> speech(1) <> quiet(0.4) <> speech(0.7) <> quiet(1.5)
    {whole, all} = Ear.hear(Ear.new(), sound)
    assert [{:ask, 1, _half}, {:ask, 2, _all}] = all

    for size <- [2, 319, 320, 1024, 5000] do
      assert {^whole, ^all} = sound |> pieces(size) |> Enum.reduce({Ear.new(), []}, &hear_more/2)
    end
  end

  test "invariant: neither the sound nor the words are in a report" do
    {ear, _at} = asks_after(Ear.new(), quiet(0.5) <> speech(1) <> quiet(1))
    {ear, []} = Ear.words(ear, 1, {:ok, "Casablanca"})
    report = inspect(ear, limit: :infinity, printable_limit: :infinity)
    refute report =~ "Casablanca"
    refute report =~ "<<"
    assert byte_size(report) < 300
  end

  defp hear_more(piece, {ear, events}) do
    {ear, more} = Ear.hear(ear, piece)
    {ear, events ++ more}
  end

  defp rest(sound, seconds), do: binary_slice(sound, round(seconds * 100) * 320, byte_size(sound))

  # Lets the ear hear this in steps until it asks for words. It gives each request with the second in which it came.
  defp until_asked(ear, sound) do
    sound
    |> pieces(320)
    |> Enum.with_index(1)
    |> Enum.reduce_while(ear, fn {step, count}, ear ->
      case Ear.hear(ear, step) do
        {ear, []} -> {:cont, ear}
        {ear, [{:ask, number, asked}]} -> {:halt, {ear, [{number, count / 100, asked}]}}
      end
    end)
  end

  defp asks_after(ear, sound) do
    {ear, [{_number, at, _sound}]} = until_asked(ear, sound)
    {ear, at}
  end

  # The same until the command is over. It gives the second, why, and the words.
  defp until_over(ear, sound) do
    sound
    |> pieces(320)
    |> Enum.with_index(1)
    |> Enum.reduce_while(ear, fn {step, count}, ear ->
      case Ear.hear(ear, step) do
        {ear, []} -> {:cont, ear}
        {_ear, [{:over, why, words}]} -> {:halt, {count / 100, why, words}}
      end
    end)
  end
end
