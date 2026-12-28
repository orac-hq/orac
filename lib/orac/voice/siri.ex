defmodule Orac.Voice.Siri do
  @moduledoc """
  The way in for Siri, eg for "Ask Orac to turn the lamp on".

  The native app gives Siri one tool for all that is for Orac, and brings the sentence here (`OracWeb.AppController.ask/2`). A chat of
  the voice takes it. So the person hears the same questions and the same answers as from each other voice assistant (`Orac.Voice`).
  Neither the app nor Siri has a rule of its own about the house.

  But Siri is a model too. It can put a sentence in other words, and it can write one that nobody has said. So:

  - Its words are never a yes or a no, also when they are "Yes". After a question that needs one, the app itself asks the person. Their
    answer then comes here by itself.
  - Siri hears all that Orac says. After an answer of the web, or after Claude has read words of other people, its next words can be the
    wish of a stranger. So each start and each change needs a yes then, whatever the words say.
  - Who says "Cancel my alarm" to a phone can mean one of the phone. So Orac asks before an alarm or a timer goes away or gets another
    time.

  A phone can be anywhere, so nobody knows the room of the person. No timer can run there.
  """

  alias Orac.{Chat, Voice}
  alias Orac.Chat.Words
  alias Orac.Voice.WakeWords

  # Home Assistant does not know this phone.
  @nowhere %{satellite: nil, device: nil}

  @typedoc """
  What the app brings: the `:words` of Siri, or the person's own `:yes` or `:no`. With these two comes all that Orac has said with the
  question, word for word. When it is another question than the open one, nothing happens.
  """
  @type asked :: {:words, String.t()} | {:yes | :no, String.t()}

  @doc """
  Gives what the person hears. After `:asks`, only their own yes lets anything of the question happen. The answer to any other question,
  eg "Which alarm?", comes as the next words, so here it is no `:asks`.

  `talk` is the name of the conversation. After `within` milliseconds, the person waits no longer. What Orac has done by then stays, and
  it does nothing more for them.
  """
  @spec ask(talk :: String.t(), asked(), Voice.home(), within :: timeout()) :: Voice.answer()
  def ask(talk, asked, home, within) do
    chat = {:voice, "app-" <> talk}

    # When this process ends, the chat knows that nobody waits any more. The one that calls lives on, for the next request of the app.
    task = Task.Supervisor.async_nolink(Chat.Requests, fn -> answer(chat, asked, home) end)

    answer =
      case Task.yield(task, within) || Task.shutdown(task, :brutal_kill) do
        {:ok, answer} -> answer
        {:exit, _reason} -> {:trouble, Words.trouble(:other)}
        nil -> {:trouble, Words.too_late()}
      end

    Voice.aloud(answer, @nowhere, home)
  end

  defp answer({:voice, conversation} = chat, {:words, words}, home) do
    sentence = Map.merge(@nowhere, %{text: words, conversation: conversation, siri?: true})

    case Voice.hear(sentence, home.house, home.files) do
      :wait -> wait(chat)
      # There was no word in it.
      {:says, ""} -> {:trouble, Words.trouble(:other)}
      trouble -> trouble
    end
  end

  defp answer(chat, {yes_or_no, question}, _home) do
    # `Orac.Voice.aloud/3` can have put a sentence about an alarm in front of it.
    this_one? = &String.ends_with?(question, WakeWords.take_out(&1))

    case Chat.reply(chat, yes_or_no, this_one?) do
      :ok -> wait(chat)
      {:error, :no_question} when yes_or_no == :yes -> {:trouble, Words.no_question()}
      # What they do not want does not happen.
      {:error, :no_question} -> {:says, Words.all_right()}
    end
  end

  defp wait(chat) do
    receive do
      {:answer, {:asks, words}} -> {if(Chat.asking?(chat), do: :asks, else: :says), words}
      # After a key for the sound, Orac has no words, because the person hears what it did. Siri needs some.
      {:answer, {:says, ""}} -> {:says, Words.all_right()}
      {:answer, answer} -> answer
    end
  end
end
