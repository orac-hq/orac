defmodule Orac.VoiceTest do
  use Orac.ChatCase, async: true

  import ExUnit.CaptureLog
  import Orac.TestInventory

  alias Orac.{Files, Voice}

  @den "home/the-den"
  @puck "assist_satellite.den_puck"

  @moduletag :tmp_dir

  # The puck stands in the Den, and Home Assistant has it in that area.
  setup %{test: test, tmp_dir: folder} = context do
    house = start_house(test, Map.get(context, :in_house, []))
    files = start_supervised!({Files.Server, folder: folder, name: nil})
    puck = thing(@puck, "Puck", "the_den")
    :ok = Files.Server.hear(files, {:inventory, inventory([{"the_den", "The Den"}], [puck])})
    chat = start_chat({:voice, to_string(test)}, house: house)
    %{house: house, files: files, chat: chat}
  end

  describe "what somebody says" do
    test "success: Claude hears it, with the room of the puck", context do
      assert {:wait, _since} = hear(context, "Louder")
      assert %{role: "user", content: [%{text: house}, %{text: "Louder"}]} = last_message(asked())
      assert ["<house>", "The person is in The Den.", "The Den: off" <> _ | _] = lines(house)
    end

    test "success: from a phone, Claude hears that nobody knows the room", context do
      assert {:wait, _since} = hear(context, "Louder", nil)
      assert %{content: [%{text: house}, _louder]} = last_message(asked())

      assert ["<house>", "The app does not know in which room the person is." | _rooms] =
               lines(house)
    end

    test "success: the next sentence of a conversation comes behind the first one", context do
      {:wait, since} = hear(context, "Louder")
      answers(asked(), "How much?")
      assert heard(since) == {:says, "How much?"}

      {:wait, _since} = hear(context, "Three")

      assert [%{role: "user"}, %{role: "assistant"}, %{content: [_house, %{text: "Three"}]}] =
               asked().request.messages
    end

    # The stand-in for Claude answers here. It is the one of the app.
    test "success: a sentence with no conversation begins one of its own", context do
      nameless = %{context | chat: {:voice, nil}}

      for _twice <- 1..2 do
        {:wait, since} = hear(nameless, "What is on?")
        assert {:says, "The Den: off" <> _} = heard(since)
      end
    end

    test "success: a sentence with no words needs no answer", context do
      assert hear(context, " ") == {:says, ""}
      refute_received {:asked, _claude, _request}
    end

    test "failure: one that is too long goes nowhere, and neither does a second one at once",
         context do
      too_much = {:trouble, "Ask for one thing at a time."}
      assert hear(context, String.duplicate("a", 1_001)) == too_much

      {:wait, since} = hear(context, "Louder")
      claude = asked()
      assert hear(context, "Quieter") == too_much
      answers(claude, "How much?")
      assert heard(since) == {:says, "How much?"}
    end

    test "invariant: no log has the words, and the detailed one says who heard them", context do
      log_from(Voice, :debug)
      log_from(Chat.Server, :debug)

      log =
        capture_log([level: :debug], fn ->
          {:wait, since} = hear(context, "Play Casablanca")
          let_pass(context.chat, 8_000)
          heard(since)
        end)

      assert log =~ "Somebody spoke to assist_satellite.den_puck, in home/the-den"
      refute log =~ "Casablanca"
    end
  end

  describe "the answer" do
    test "success: it is what Claude says at the end, and not what it says before", context do
      {:wait, since} = hear(context, "Louder")
      claude = asked()
      says(claude, "One moment.")
      calls(claude, [press(@den, @den <> "/speaker", ["volume_up"])])
      answers(asked(), "Now it is at 32.")
      assert heard(since) == {:says, "Now it is at 32."}
    end

    test "success: when Claude does something and says nothing, nobody hears a word", context do
      {:wait, since} = hear(context, "Louder")
      calls(asked(), [press(@den, @den <> "/speaker", ["volume_up"])])
      ends(asked(), {:ok, %{content: [], stop_reason: "end_turn"}})
      assert heard(since) == {:says, ""}
    end

    for {reason, words} <- [
          no_key: "Claude is not set up yet.",
          limit: "Claude has done enough for today. All buttons still work.",
          no_internet: "Claude cannot be reached.",
          other: "Claude could not answer that."
        ] do
      test "failure: with #{reason}, a person hears the words of the page", context do
        {:wait, since} = hear(context, "Louder")
        ends(asked(), {:error, unquote(reason)})
        assert heard(since) == {:trouble, unquote(words)}
      end
    end
  end

  describe "an answer that takes too long" do
    @describetag :capture_log

    test "failure: after 8 seconds the person hears so, and nothing goes out after that",
         context do
      {:wait, since} = hear(context, "Watch TV")
      claude = asked()
      gone = Process.monitor(claude.pid)

      let_pass(context.chat, 7_999)
      assert Chat.open(context.chat).state == :thinking
      let_pass(context.chat, 1)

      assert heard(since) == {:trouble, "Claude cannot be reached."}
      assert_receive {:DOWN, ^gone, :process, _claude, :killed}
      assert sent() == []
    end

    test "success: each answer of Claude has its own 8 seconds", context do
      {:wait, since} = hear(context, "Louder")
      claude = asked()
      let_pass(context.chat, 7_999)
      calls(claude, [{"look", %{}}])
      second = asked()
      let_pass(context.chat, 7_999)
      answers(second, "How much?")
      assert heard(since) == {:says, "How much?"}
    end
  end

  describe "a question of the app" do
    test "success: the person hears the words of the card, and nothing goes off", context do
      {:wait, since} = hear(context, "Turn everything off here")
      calls(asked(), [push(@den, @den <> "/off")])
      assert heard(since) == {:says, "Turn off The Den?"}
      assert sent() == []
    end

    test "failure: another sentence is no yes, so nothing goes off", context do
      {:wait, since} = hear(context, "Turn everything off here")
      calls(asked(), [push(@den, @den <> "/off")])
      heard(since)

      {:wait, since} = hear(context, "Yes")
      claude = asked()
      assert %{content: [%{type: "tool_result", content: "Not done." <> _}]} = before_last(claude)
      answers(claude, "Not yet.")
      assert heard(since) == {:says, "Not yet."}
      assert sent() == []
    end

    # A minute later, nobody expects the TV to go on.
    test "failure: with no answer, nothing goes out, also not what comes after it", context do
      {:wait, since} = hear(context, "Turn it off, and then watch TV")
      calls(asked(), [push(@den, @den <> "/off"), push(@den, @den <> "/watch-tv")])
      heard(since)

      let_pass(context.chat, 60_000)
      assert Chat.open(context.chat).state == :ready
      refute_received {:asked, _claude, _request}
      assert sent() == []

      # Claude hears of it with the next sentence.
      {:wait, _since} = hear(context, "Hello")

      assert %{content: [%{content: "The person did not answer" <> _}, _the_same_for_the_other]} =
               before_last(asked())
    end
  end

  # The wake word again, or the button of the puck: then Home Assistant hangs up.
  describe "a sentence that the person takes back" do
    test "success: Claude stops, and does not hear of it later", context do
      speaker = speak(context, "Watch TV")
      claude = asked()
      hang_up(speaker, claude)

      assert %{state: :ready} = until(:ready)
      assert sent() == []

      {:wait, _since} = hear(context, "Louder")
      assert [%{content: [_house, %{text: "Louder"}]}] = asked().request.messages
    end

    @tag in_house: [activity: "Watch Films"]
    test "success: the keys that are not out yet stay where they are", context do
      speaker = speak(context, "Up, up, up")
      claude = asked()
      calls(claude, [press(@den, ["up", "up", "up"])])
      assert_receive {:chat, %{lines: [_person, %{kind: :did}]}}
      assert [_the_first_one] = sent()

      hang_up(speaker, claude)
      let_pass(context.chat, 60_000)
      assert sent() == []
      assert Chat.open(context.chat).state == :ready
    end

    test "success: after its answer, it changes nothing that Home Assistant hangs up", context do
      speaker = speak(context, "Turn everything off here")
      claude = asked()
      calls(claude, [push(@den, @den <> "/off")])
      until(:asking)
      hang_up(speaker, claude)
      assert Chat.open(context.chat).state == :asking
    end
  end

  defp hear(%{chat: {:voice, name}} = context, text, satellite \\ @puck) do
    sentence = %{text: text, conversation: name, satellite: satellite}
    Voice.hear(sentence, context.house, context.files)
  end

  # What the person hears in the end.
  defp heard(since) do
    assert_receive {:chat, chat}

    case Voice.answer(chat, since) do
      :wait -> heard(since)
      answer -> answer
    end
  end

  # Says this in a process of its own, as a connection does, and that one waits then.
  defp speak(context, text) do
    spawn(fn ->
      {:wait, _since} = hear(context, text)
      Process.sleep(:infinity)
    end)
  end

  # The chat has heard of it when the request of Claude is gone.
  defp hang_up(speaker, claude) do
    [speaker, claude] = for pid <- [speaker, claude.pid], do: {pid, Process.monitor(pid)}
    Process.exit(elem(speaker, 0), :kill)
    for {pid, gone} <- [speaker, claude], do: assert_receive({:DOWN, ^gone, _, ^pid, _reason})
  end

  defp last_message(%{request: %{messages: messages}}), do: List.last(messages)
  defp before_last(%{request: %{messages: messages}}), do: Enum.at(messages, -2)
  defp lines(text), do: String.split(text, "\n")
end
