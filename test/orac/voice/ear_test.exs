defmodule Orac.Voice.EarTest do
  use ExUnit.Case, async: true

  import Orac.TestSound

  alias Orac.Voice.Ear

  @all "Turn off the reading lamp."

  describe "a command in a quiet room" do
    test "success: it is over after 0.9 seconds of quiet, and the words are asked for before that" do
      sound = quiet(0.5) <> speech(1.2) <> quiet(5)
      {ear, [{1, asked_at, asked}]} = until_asked(quick(), sound)

      # The quiet begins after 1.7 seconds. The loudness is that of the last 0.05 seconds, so it needs a moment too.
      assert_in_delta asked_at, 1.7 + 0.3, 0.06
      assert asked == until(sound, asked_at) <> nothing(1.5)

      {ear, []} = Ear.words(ear, 1, {:ok, @all})
      assert {at, :quiet, {:ok, @all}} = until_over(ear, rest(sound, asked_at))
      assert_in_delta asked_at + at, 1.7 + 0.9, 0.06
    end

    test "success: when the words come later than the quiet has lasted, they end it at once" do
      {ear, _asked} = until_asked(quick(), quiet(0.5) <> speech(1) <> quiet(1))
      {ear, []} = Ear.hear(ear, quiet(1))
      assert {_ear, [{:over, :quiet, {:ok, @all}}]} = Ear.words(ear, 1, {:ok, @all})
    end

    # It does one sound after the other. So an early request would hold up the one that counts.
    test "success: a slow speech-to-text is asked once, after 0.9 seconds of quiet, and so is one that nobody knows yet" do
      sound = quiet(0.5) <> speech(0.8) <> quiet(0.7) <> speech(0.8) <> quiet(3)

      for takes <- [8_000, nil] do
        {ear, [{1, at, _sound}]} = until_asked(quick(takes: takes), sound)
        assert_in_delta at, 2.8 + 0.9, 0.06
        assert {_ear, [{:over, :quiet, {:ok, @all}}]} = Ear.words(ear, 1, {:ok, @all})
      end
    end

    test "invariant: one that is not done before it has been quiet for long enough gets no early request" do
      sound = quiet(0.5) <> speech(1) <> quiet(3)
      asked_at = fn takes -> [takes: takes] |> quick() |> asks_after(sound) |> elem(1) end
      {early, late} = {asked_at.(0), asked_at.(8_000)}
      between = round((late - early) * 1_000)
      assert {asked_at.(between), asked_at.(between + 1)} == {early, late}
    end

    test "success: a quick one gets no early request while it still works on the one before" do
      pauses = String.duplicate(speech(0.5) <> quiet(0.5), 4)
      {ear, [{1, _at, _sound}]} = until_asked(quick(), quiet(0.5) <> pauses)
      assert {_ear, []} = Ear.hear(ear, pauses)
    end

    test "success: a pause of half a second does not end it, and the words of the first half count no more" do
      sound = quiet(0.5) <> speech(0.8) <> quiet(0.5) <> speech(0.8) <> quiet(3)
      {ear, [{1, first_at, _half}]} = until_asked(quick(), sound)
      {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the reading"})

      {ear, [{2, more, all}]} = until_asked(ear, rest(sound, first_at))
      assert all == until(sound, first_at + more) <> nothing(1.5)

      {ear, []} = Ear.words(ear, 2, {:ok, @all})
      assert {_at, :quiet, {:ok, @all}} = until_over(ear, rest(sound, first_at + more))
    end

    test "success: a person can speak softly at the end, and can be far away" do
      sound = quiet(0.5) <> speech(1) <> softer(4, 0.5) <> quiet(3)
      {_ear, [{1, at, _sound}]} = until_asked(quick(), sound)
      assert_in_delta at, 2.0 + 0.3, 0.06

      # 40 dB less.
      {_ear, [{1, at, _sound}]} =
        until_asked(quick(), softer(9_999, 0.5) <> softer(100, 1.5) <> softer(9_999, 3))

      assert_in_delta at, 2.0 + 0.3, 0.06
    end
  end

  # The last words can be 20 dB below the others. Then it seems to be quiet already, and without them it is another command.
  describe "a sentence with a soft end" do
    test "success: the ear asks again when the soft end is over, and the words of before count no more" do
      sound = quiet(0.5) <> speech(1.2) <> softer(10, 1) <> quiet(3)
      {ear, first} = asks_after(quick(), sound)
      assert_in_delta first, 1.7 + 0.3, 0.06
      {ear, []} = Ear.words(ear, 1, {:ok, "Turn everything off."})

      {ear, [{2, more, all}]} = until_asked(ear, rest(sound, first))
      assert_in_delta first + more, 2.7 + 0.3, 0.06
      assert all == until(sound, first + more) <> nothing(1.5)

      words = {:ok, "Turn everything off in the barn."}
      {ear, []} = Ear.words(ear, 2, words)
      assert {at, :quiet, ^words} = until_over(ear, rest(sound, first + more))
      assert_in_delta first + more + at, 1.7 + 2.5, 0.06
    end

    test "success: while something still sounds after a whole command, the ear asks once more. More sentences are no part of it" do
      sound = quiet(0.5) <> speech(1.2) <> softer(10, 3)

      for {words, all} <- [
            {"Turn off the lamp in the barn.", "Turn off the lamp in the barn."},
            {"Turn off the lamp. In other news, the", "Turn off the lamp."}
          ] do
        {ear, first} = asks_after(quick(), sound)
        {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the lamp."})

        {ear, more} = asks_after(ear, rest(sound, first))
        assert_in_delta first + more, 1.7 + 0.9, 0.06
        assert {_ear, [{:over, :quiet, {:ok, ^all}}]} = Ear.words(ear, 2, {:ok, words})
      end
    end

    test "success: a soft sentence behind a whole command counts when it takes something back, or adds something" do
      sound = quiet(0.5) <> speech(1.2) <> softer(10, 1.5) <> quiet(3)

      for {until_now, behind} <- [
            {"Except the", "Except the one in the hall."},
            {"And the TV", "And the TV in the snug."}
          ] do
        {ear, first} = asks_after(quick(), sound)
        {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the lights."})

        # The person still speaks, so the words stop in the middle of the second sentence.
        {ear, more} = asks_after(ear, rest(sound, first))
        assert_in_delta first + more, 1.7 + 0.9, 0.06
        {ear, []} = Ear.words(ear, 2, {:ok, "Turn off the lights. " <> until_now})

        {ear, last} = asks_after(ear, rest(sound, first + more))
        assert_in_delta first + more + last, 3.2 + 0.3, 0.06
        words = {:ok, "Turn off the lights. " <> behind}
        assert {_ear, [{:over, :quiet, ^words}]} = Ear.words(ear, 3, words)
      end
    end

    test "success: a television that was there before the command is no soft end" do
      sound = quiet(0.3) <> softer(10, 1) <> speech(1.2) <> softer(10, 3)
      {ear, first} = asks_after(quick(), sound)
      {ear, []} = Ear.words(ear, 1, {:ok, @all})
      assert {at, :quiet, {:ok, @all}} = until_over(ear, rest(sound, first))
      assert_in_delta first + at, 2.5 + 0.9, 0.06
    end

    test "success: a slow speech-to-text is asked again only when its words show that more can come" do
      sound = quiet(0.5) <> speech(1.2) <> softer(10, 1.5) <> quiet(2)
      {ear, first} = asks_after(quick(takes: 8_000), sound)
      assert_in_delta first, 1.7 + 0.9, 0.06
      {ear, []} = Ear.hear(ear, rest(sound, first))

      all = sound <> nothing(1.5)
      {ear, [{:ask, 2, ^all}]} = Ear.words(ear, 1, {:ok, "Turn everything off."})
      words = {:ok, "Turn everything off in the barn."}
      assert {_ear, [{:over, :quiet, ^words}]} = Ear.words(ear, 2, words)
    end
  end

  # When it is over too soon here, the freezer goes off.
  describe "a command that names several things, or leaves something out" do
    test "success: a person can make a pause of more than a second in it" do
      said = [
        {quiet(0.5), ""},
        {speech(1.8), "Turn off everything downstairs."},
        {quiet(1.2), ""},
        {speech(0.8), "Except the fridge."},
        {quiet(0.8), ""},
        {speech(0.7), "The freezer."},
        {quiet(1.2), ""},
        {speech(1.2), "And the light in the hall."},
        {quiet(3), ""}
      ]

      assert {at, :quiet, {:ok, words}} = until_over_with(quick(), said)
      assert words =~ ~r/downstairs.*fridge.*freezer.*hall/
      assert_in_delta at, 8.2 + 2.5, 0.06
    end

    test "success: a word or a mark in the middle shows it, and then it takes 1.7 seconds. A please is no more to do" do
      for {words, quiet} <- [
            {"Turn off all the lights.", 1.7},
            {"Turn off all the lights in the whole house.", 1.7},
            {"Turn everything on.", 1.7},
            {"Don’t turn it off.", 1.7},
            {"Turn off the TV. The lamp.", 1.7},
            {"Turn off the TV, the lamp.", 1.7},
            {"Turn on the lamp and the TV.", 1.7},
            {"Add milk.", 1.7},
            {"Add milk and eggs to the shopping list.", 0.9},
            {"Turn off the lights, please.", 0.9},
            {"Turn off the lights. Please!", 0.9},
            {"Turn off the lights in the hall.", 0.9}
          ] do
        said = [{quiet(0.5), ""}, {speech(1.5), words}, {quiet(3), ""}]
        assert {^words, {at, :quiet, {:ok, ^words}}} = {words, until_over_with(quick(), said)}
        assert_in_delta at, 2.0 + quiet, 0.06
      end
    end

    # Whisper writes "Orac" as "Alright" and the like, with a mark behind it. That is no list, and no reason to wait.
    test "success: the name of Orac at the start or at the end changes nothing, and it stays in the words" do
      for {words, quiet} <- [
            {"Alright, turn on the lamp.", 0.9},
            {"Orac. Turn on the lamp.", 0.9},
            {"Turn on the lamp, Orak.", 0.9},
            {"Turn on the lamp. All right.", 0.9},
            {"Aurac, turn on the lamp.", 0.9},
            {"Turn on the lamp or at.", 0.9},
            {"Alright, turn on the lamp and the TV.", 1.7},
            {"Iraq, turn off everything.", 2.5},
            {"Alright, is everything off?", 1.7}
          ] do
        said = [{quiet(0.5), ""}, {speech(1.5), words}, {quiet(3), ""}]
        assert {^words, {at, :quiet, {:ok, ^words}}} = {words, until_over_with(quick(), said)}
        assert_in_delta at, 2.0 + quiet, 0.06
      end

      for half <- ["Turn on the, alright", "Set an alarm for seven or at"] do
        said = [{quiet(0.5), ""}, {speech(1.5), half}, {quiet(3), ""}]
        assert {^half, {at, :thinking, {:ok, ^half}}} = {half, until_over_with(quick(), said)}
        assert_in_delta at, 2.0 + 2.7, 0.06
      end
    end

    # A lost "except the freezer" turns the freezer off. A lost "except the lamp" harms nothing.
    test "success: after words that turn everything off, it takes 2.5 seconds, but not for the lights alone, nor for a question" do
      for {words, quiet} <- [
            {"Turn off everything downstairs.", 2.5},
            {"Turn off the lights, and everything in the kitchen.", 2.5},
            {"Turn everything off, except the fridge.", 2.5},
            {"Turn it all off.", 2.5},
            {"Turn the heating off everywhere.", 2.5},
            {"Turn off every plug in the whole house.", 2.5},
            {"Can you turn everything off?", 2.5},
            {"Is it possible to turn everything off?", 2.5},
            {"Is the heater on? Turn everything off.", 2.5},
            {"Is everything off?", 1.7},
            {"Is everything turned off?", 1.7},
            {"Turn every lamp off.", 1.7}
          ] do
        said = [{quiet(0.5), ""}, {speech(1.5), words}, {quiet(3), ""}]
        assert {^words, {at, :quiet, {:ok, ^words}}} = {words, until_over_with(quick(), said)}
        assert_in_delta at, 2.0 + quiet, 0.06
      end
    end

    # The ear knows such words only for English. Without Orac, it takes about as long.
    test "success: in any other language, more can come after each command, and it takes 1.4 seconds" do
      for language <- ["de", nil], text = "Schalte das Licht in der Küche aus." do
        said = [{quiet(0.5), ""}, {speech(1.5), text}, {quiet(3), ""}]
        assert {at, :quiet, {:ok, ^text}} = until_over_with(quick(language: language), said)
        assert_in_delta at, 2.0 + 1.4, 0.06
      end
    end
  end

  describe "what the words say" do
    test "success: with no words it was a knock, and the ear listens on from there" do
      {ear, at} = asks_after(quick(), quiet(0.5) <> knock() <> quiet(2))

      # The person begins to speak while the ear still waits for the words of the knock.
      {ear, []} = Ear.hear(ear, quiet(0.5) <> speech(0.6))
      assert_in_delta at, 0.7 + 0.3, 0.06
      {ear, []} = Ear.words(ear, 1, {:ok, " ... "})

      {ear, [{2, _at, sound}]} = until_asked(ear, speech(0.6) <> quiet(3))
      assert seconds(sound) > 2.0
      {ear, []} = Ear.words(ear, 2, {:ok, @all})
      assert {_at, :quiet, {:ok, @all}} = until_over(ear, quiet(3))
    end

    test "success: after half a command, the person has 2.7 seconds to go on" do
      for half <- [
            "Turn off the",
            "Turn off the lamp in.",
            "Turn on.",
            "Please.",
            "Turn off the lamp...",
            "Turn off the lamp…",
            "Turn off the lamp,",
            "Turn off the lamp -"
          ] do
        {ear, _at} = asks_after(quick(language: "en-GB"), quiet(0.5) <> speech(1) <> quiet(1))
        {ear, []} = Ear.words(ear, 1, {:ok, half})
        assert {^half, {at, :thinking, {:ok, ^half}}} = {half, until_over(ear, quiet(5))}
        assert_in_delta at, 2.7 - 0.3, 0.06
      end
    end

    test "success: so has a person who has said only the name of Orac, but not after a question" do
      for name <- ["Orac.", "Alright.", "Hey Orac"],
          {answer?, why, time} <- [{false, :thinking, 2.7}, {true, :quiet, 0.9}] do
        said = [{quiet(0.5), ""}, {speech(1), name}, {quiet(3), ""}]
        over = until_over_with(quick(answer?: answer?), said)
        assert {^name, {at, ^why, {:ok, ^name}}} = {name, over}
        assert_in_delta at, 1.5 + time, 0.06
      end
    end

    # Some speech-to-texts write no capital letter or only those, and in some languages a sentence ends with another mark.
    test "success: when a text cannot show with a mark that it is whole, only its last word can say that it is half a command" do
      for {language, text, why} <- [
            {"en", "turn off the lamp", :quiet},
            {"en", "turn off the", :thinking},
            {"en", "Turn off the lamp", :thinking},
            {"en", "TURN OFF THE LAMP", :quiet},
            {"en", "TURN OFF THE", :thinking},
            {"el", "Σβήσε το φως;", :quiet},
            {"el", "Σβήσε το", :thinking},
            {"hy", "Անջատիր լույսը։", :quiet},
            {"ja", "TV を消して。", :quiet},
            {"hi", "लैंप बंद करो।", :quiet}
          ] do
        {ear, _at} = asks_after(quick(language: language), quiet(0.5) <> speech(1) <> quiet(1))
        {ear, []} = Ear.words(ear, 1, {:ok, text})
        assert {^text, {_at, ^why, {:ok, ^text}}} = {text, until_over(ear, quiet(5))}
      end
    end

    # Whisper puts a question mark behind half a question too.
    test "success: after a question that can be half of one, the person has 1.7 seconds to go on" do
      for {half, time} <- [{"What's the weather in?", 1.7}, {"What's the weather in", 2.7}] do
        {ear, _at} = asks_after(quick(), quiet(0.5) <> speech(1) <> quiet(1))
        {ear, []} = Ear.words(ear, 1, {:ok, half})
        assert {at, :thinking, {:ok, ^half}} = until_over(ear, quiet(5))
        assert_in_delta at, time - 0.3, 0.06
      end
    end

    test "success: when the person goes on in time, the whole command counts" do
      {ear, _at} = asks_after(quick(), quiet(0.5) <> speech(1) <> quiet(1))
      {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the"})

      # More than two seconds later, and the pause is longer than the words. Until it is quiet again, nobody asks.
      {ear, [{2, more, sound}]} = until_asked(ear, quiet(1.9) <> speech(0.5) <> quiet(3))
      assert_in_delta more, 1.9 + 0.5 + 0.3, 0.06
      assert_in_delta seconds(sound), 1.8 + more + 1.5, 0.06

      {ear, []} = Ear.words(ear, 2, {:ok, @all})
      assert {_at, :quiet, {:ok, @all}} = until_over(ear, quiet(3))
    end

    test "success: half a command does not hold up a person who went on before its words came" do
      {ear, _at} = asks_after(quick(), quiet(0.5) <> speech(1) <> quiet(1))
      {ear, []} = Ear.hear(ear, quiet(0.6) <> speech(0.5) <> quiet(0.5))
      {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the"})

      # It has been quiet for half a second already.
      {ear, [{2, 0.01, _sound}]} = until_asked(ear, quiet(1))
      {ear, []} = Ear.words(ear, 2, {:ok, @all})
      assert {at, :quiet, {:ok, @all}} = until_over(ear, quiet(3))
      assert_in_delta at, 0.9 - 0.5, 0.06
    end

    test "success: a word alone can be a whole command, and in another language each last word can" do
      for {language, words} <- [
            {"en", "Louder"},
            {"en", "Play."},
            {"en", "Both"},
            {"en", "What?"},
            {"de", "Mach das Licht an."}
          ] do
        {ear, _at} = asks_after(quick(language: language), quiet(0.5) <> speech(1) <> quiet(1))
        {ear, []} = Ear.words(ear, 1, {:ok, words})
        assert {^words, {_at, :quiet, {:ok, ^words}}} = {words, until_over(ear, quiet(2))}
      end
    end

    test "failure: when nobody finds out the words, it is over all the same" do
      {ear, _at} = asks_after(quick(), quiet(0.5) <> speech(1) <> quiet(1))
      {ear, []} = Ear.words(ear, 1, :no_answer)
      assert {_at, :quiet, :no_answer} = until_over(ear, quiet(1))
    end
  end

  describe "beside a television" do
    test "success: it is over when only something quieter goes on, with the words around the command" do
      sound = news(2) <> speech(1.5) <> news(6)
      {ear, [{1, at, asked}]} = until_asked(quick(), sound)
      assert at < 3.5 + 2.5

      # All of the command is in it, with half of its length on each side. The loudness is that of 0.15 seconds, so the command
      # seems to be a little longer than it is.
      assert {start, _length} = :binary.match(sound, asked)
      assert_in_delta start / 32_000, 2 - 0.1 - 0.5 * 1.7, 0.1
      assert_in_delta seconds(asked), 1.7 + 2 * 0.5 * 1.7, 0.15

      # The words of the television can follow, so the last one says nothing.
      words = {:ok, "Turn off the lamp in the hall now the"}
      assert {_ear, [{:over, :quieter, ^words}]} = Ear.words(ear, 1, words)
    end

    test "success: when the words name several things, or have a mark in the middle, it is over only when it is sure" do
      for words <- ["Turn off everything downstairs.", "Turn off the lamp. The TV."] do
        sound = news(2) <> speech(1.5) <> news(8)
        {ear, first} = asks_after(quick(), sound)
        {ear, []} = Ear.words(ear, 1, {:ok, words})

        {ear, [{2, more, _around}]} = until_asked(ear, rest(sound, first))
        assert more > 2.5
        assert first + more < 3.5 + 6
        assert {_ear, [{:over, :quieter, {:ok, ^words}}]} = Ear.words(ear, 2, {:ok, words})
      end
    end

    # Eg somebody who walks away while they speak.
    test "success: somebody who gets softer is in the sound to their end" do
      sound = news(2) <> speech(1) <> softer(2.3, 2) <> news(10)
      {ear, first} = asks_after(quick(), sound)
      {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the lights, and the"})

      {_ear, [{2, _more, asked}]} = until_asked(ear, rest(sound, first))
      assert {start, length} = :binary.match(sound, asked)
      assert start / 32_000 <= 2
      assert (start + length) / 32_000 >= 5
    end

    # Until its first pause, it sounds like the same person, only softer.
    test "success: the first pause of the television shows that it is one, and then more than a few words are the command too" do
      words = {:ok, "Turn off the lamp in the hall."}
      said = speech(0.5) <> softer(10, 0.3) <> speech(0.5)
      {ear, _at} = asks_after(quick(), said <> television(3))
      {ear, []} = Ear.words(ear, 1, words)

      {ear, []} = Ear.hear(ear, television(0.5) <> quiet(0.2))
      {ear, [{2, at, _around}]} = until_asked(ear, television(5))
      assert at < 0.5
      assert {_ear, [{:over, :quieter, ^words}]} = Ear.words(ear, 2, words)
    end

    # Without its first word, "Don't turn off the freezer." is another command.
    test "success: a person can begin to speak at once, and their first word is in the sound" do
      for beside <- [news(5), television(5)] do
        sound = speech(1) <> beside
        {_ear, [{1, _at, asked}]} = until_asked(quick(takes: nil), sound)
        assert String.starts_with?(asked, speech(1))
      end
    end

    # The last request is only for the loud part of the sound, and a soft word can be missing there.
    test "success: an earlier text counts when it has more of the same command" do
      sound = news(2) <> speech(1) <> quiet(0.4) <> news(10)

      for {earlier, last, counts} <- [
            {"Don't turn off the freezer.", "Turn off the freezer.",
             "Don't turn off the freezer."},
            {"Turn off the fan at 7 on weekdays.", "Turn off the fan at seven.",
             "Turn off the fan at 7 on weekdays."},
            {"Turn off the lamp in the hall. It stays cold.", "Turn off the lamp in the hall.",
             "Turn off the lamp in the hall."},
            {"Turn off the lamp in the hole", "Turn off the lamp in the hall now.",
             "Turn off the lamp in the hall now."},
            {"The mayor does not come.", "Turn off the freezer.", "Turn off the freezer."}
          ] do
        {ear, first} = asks_after(quick(), sound)
        {ear, []} = Ear.words(ear, 1, {:ok, earlier})

        assert {_at, :quieter, {:ok, ^counts}} =
                 until_over_with(ear, [{rest(sound, first), last}])
      end
    end

    # With the quiet, Whisper would hear the words of the television too: "People cancel the banks." in place of "Cancel."
    test "success: when one sounds before the command, there is no quiet behind the sound" do
      sound = news(1) <> speech(1) <> quiet(2)
      {_ear, [{1, at, asked}]} = until_asked(quick(), sound)
      assert asked == until(sound, at)
    end

    test "success: one that is as loud as the person ends it after 15 seconds" do
      {ear, [{1, at, asked}]} = until_asked(quick(), quiet(0.5) <> speech(20))
      assert at == 15.0
      assert seconds(asked) == 15.0 + 1.5
      assert {ear, []} = Ear.hear(ear, speech(5))
      assert {_ear, [{:over, :too_long, {:ok, ""}}]} = Ear.words(ear, 1, {:ok, ""})
    end
  end

  # Eg somebody who walks away. It sounds like a television that begins after the command.
  describe "a person who gets softer in a quiet room" do
    test "success: after more than a few words, they can still be speaking. The ear hears them to their end" do
      said = [
        {quiet(0.5), ""},
        {speech(1.5), "Turn off the lights in the"},
        {softer(3, 4), "room at the end of the hall."},
        {quiet(3), ""}
      ]

      assert {at, :quiet, {:ok, words}} = until_over_with(quick(), said)
      assert words =~ "hall"
      assert_in_delta at, 6.0 + 0.9, 0.06
    end

    # Right after the wake word, there is no quiet before the first word. So only the pause shows that no television is there.
    test "success: somebody who speaks at once can say one more thing softly after a pause" do
      sound = speech(1.5) <> quiet(0.4) <> softer(4, 1.5) <> quiet(2)
      {_ear, [{1, at, _sound}]} = until_asked(quick(takes: nil), sound)
      assert_in_delta at, 3.4 + 0.9, 0.06

      {ear, first} = asks_after(quick(), sound)
      {ear, []} = Ear.words(ear, 1, {:ok, "Turn off the heaters downstairs."})
      {ear, [{2, more, asked}]} = until_asked(ear, rest(sound, first))
      assert asked == until(sound, first + more)

      assert {_ear, []} =
               Ear.words(ear, 2, {:ok, "Turn off the heaters downstairs. No, just the"})
    end

    test "success: after a few words, the command is over. The ear has heard all of the sound for that" do
      sound = quiet(0.5) <> speech(1) <> softer(3, 6)
      {ear, [{1, at, asked}]} = until_asked(quick(), sound)
      assert at < 1.5 + 2.5
      assert_in_delta seconds(asked), at, 0.001
      assert {_ear, [{:over, :quieter, {:ok, "Louder."}}]} = Ear.words(ear, 1, {:ok, "Louder."})
    end

    test "success: a slow speech-to-text is not asked for that, only when it is quiet or sure" do
      softer = quiet(0.5) <> speech(1.5) <> softer(3, 4)
      {_ear, [{1, at, _sound}]} = until_asked(quick(takes: 8_000), softer <> quiet(3))
      assert_in_delta at, 6.0 + 0.9, 0.06

      {_ear, [{1, at, _sound}]} = until_asked(quick(takes: 8_000), softer <> softer(3, 9))
      assert_in_delta at, 2.0 + 5.4, 0.6
    end
  end

  describe "with no command" do
    test "success: after 8 seconds with nobody it is over, and nobody has to look for words" do
      assert {8.0, :nobody, {:ok, ""}} = until_over(quick(), quiet(20))
    end

    test "success: after a late knock, the person still gets 3 seconds" do
      {ear, at} = asks_after(quick(), quiet(7) <> knock() <> quiet(1))
      {ear, []} = Ear.hear(ear, quiet(0.4))
      {ear, []} = Ear.words(ear, 1, {:ok, ""})
      assert {more, :nobody, {:ok, ""}} = until_over(ear, quiet(10))
      assert_in_delta at + 0.4 + more, at + 3, 0.02
    end

    test "success: the end of the wake word is no word of the command" do
      assert {8.0, :nobody, {:ok, ""}} = until_over(quick(), speech(0.28) <> quiet(20))
      {_ear, at} = asks_after(quick(wake_word: 0), speech(0.28) <> quiet(20))
      assert at < 1
    end
  end

  describe "an answer to a question" do
    # A door can sound like a "Yeah." to the one who writes down the words.
    test "success: a bang is no answer, and a short word is one" do
      door = quiet(1) <> knock() <> quiet(3)
      {ear, _at} = asks_after(quick(answer?: true), door)
      {ear, []} = Ear.words(ear, 1, {:ok, "Yeah."})
      assert {_at, :nobody, {:ok, ""}} = until_over(ear, quiet(10))

      {ear, _at} = asks_after(quick(), door)
      {ear, []} = Ear.words(ear, 1, {:ok, "Yeah."})
      assert {_at, :quiet, {:ok, "Yeah."}} = until_over(ear, quiet(10))

      {ear, _at} = asks_after(quick(answer?: true), quiet(1) <> speech(0.3) <> quiet(3))
      {ear, []} = Ear.words(ear, 1, {:ok, "Yeah."})
      assert {_at, :quiet, {:ok, "Yeah."}} = until_over(ear, quiet(10))
    end

    test "success: a bang is none beside a fan either" do
      sound = together(quiet(1) <> knock() <> quiet(12), softer(8, 13.2))

      assert {_at, :nobody, {:ok, ""}} =
               until_over_with(quick(answer?: true), [{sound, "Yeah."}])
    end

    test "success: a bang is none after a microphone that was not on yet, and a short word is one" do
      for {heard, words} <- [{knock(), ""}, {speech(0.3), "Yeah."}] do
        sound = nothing(0.6) <> quiet(0.5) <> heard <> quiet(12)

        assert {_at, _why, {:ok, ^words}} =
                 until_over_with(quick(answer?: true), [{sound, "Yeah."}])
      end
    end
  end

  describe "when no more sound comes" do
    test "success: the words until then are the command, also half ones" do
      sound = quiet(0.5) <> speech(1)
      {ear, []} = Ear.hear(quick(), sound)
      all = sound <> nothing(1.5)
      assert {ear, [{:ask, 1, ^all}]} = Ear.ended(ear)

      assert {ear, [{:over, :ended, {:ok, "Turn off the"}}]} =
               Ear.words(ear, 1, {:ok, "Turn off the"})

      assert Ear.ended(ear) == {ear, []}
      assert Ear.hear(ear, speech(1)) == {ear, []}
    end

    test "success: words that are on their way count, and nobody asks again" do
      {ear, _at} = asks_after(quick(), quiet(0.5) <> speech(1) <> quiet(1))
      assert {ear, []} = Ear.ended(ear)
      assert {_ear, [{:over, :ended, {:ok, @all}}]} = Ear.words(ear, 1, {:ok, @all})
    end

    test "success: a knock at the very end leaves nobody waiting" do
      {ear, _at} = asks_after(quick(), quiet(0.5) <> knock() <> quiet(1))
      {ear, []} = Ear.hear(ear, quiet(1))
      assert {ear, []} = Ear.ended(ear)
      assert {_ear, [{:over, :ended, {:ok, ""}}]} = Ear.words(ear, 1, {:ok, ""})
    end

    test "success: with no sound at all, nobody has said anything" do
      assert {_ear, [{:over, :nobody, {:ok, ""}}]} = Ear.ended(quick())
    end
  end

  test "invariant: it makes no difference in which pieces the sound comes" do
    sound = quiet(0.5) <> speech(1) <> quiet(0.4) <> speech(0.7) <> quiet(1.5)
    {whole, all} = Ear.hear(quick(), sound)
    assert [{:ask, 1, _half}, {:ask, 2, _all}] = all

    for size <- [2, 319, 320, 1024, 5000] do
      assert {^whole, ^all} = sound |> pieces(size) |> Enum.reduce({quick(), []}, &hear_more/2)
    end
  end

  test "invariant: neither the sound nor the words are in a report" do
    sound = quiet(0.5) <> speech(1) <> quiet(1)
    {ear, _at} = asks_after(quick(), sound)
    {ear, []} = Ear.words(ear, 1, {:ok, "Casablanca"})
    report = inspect(ear, limit: :infinity, printable_limit: :infinity)
    refute report =~ "Casablanca"
    refute report =~ "<<"
    assert byte_size(report) < byte_size(sound)
  end

  # A person who speaks English, and a speech-to-text that needs 0.2 seconds.
  defp quick(opts \\ []), do: Ear.new(Keyword.merge([language: "en", takes: 200], opts))

  defp hear_more(piece, {ear, events}) do
    {ear, more} = Ear.hear(ear, piece)
    {ear, events ++ more}
  end

  defp until(sound, seconds), do: binary_slice(sound, 0, round(seconds * 100) * 320)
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
  defp until_over(ear, sound), do: until_over_with(ear, [{sound, nil}])

  # Each part of the sound comes with its words. When the ear asks, it gets at once all words until then.
  defp until_over_with(ear, parts) do
    parts
    |> Enum.flat_map_reduce([], fn {sound, words}, before ->
      until_now = before ++ [words]
      {Enum.map(pieces(sound, 320), &{&1, until_now}), until_now}
    end)
    |> elem(0)
    |> Enum.with_index(1)
    |> Enum.reduce_while(ear, fn {{step, words}, count}, ear ->
      case ear |> Ear.hear(step) |> answer(words) do
        {ear, []} -> {:cont, ear}
        {_ear, [{:over, why, words}]} -> {:halt, {count / 100, why, words}}
      end
    end)
  end

  defp answer({ear, [{:ask, number, _sound}]}, words),
    do: Ear.words(ear, number, {:ok, words |> Enum.join(" ") |> String.trim()})

  defp answer(nobody_asks, _words), do: nobody_asks
end
