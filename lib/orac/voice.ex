defmodule Orac.Voice do
  @moduledoc """
  The contract between the core and a voice assistant.

  Home Assistant hears a person, makes a text of what they say, and brings it here (`Orac.Voice.Connection`). A chat with
  Claude takes it, as on the page (`Orac.Chat`). Home Assistant then says the answer.

  Each conversation with a voice assistant has a chat of its own. Home Assistant gives the conversations their names.

  A puck is in the room of its area in Home Assistant, so Claude hears which room the person is in. A phone moves, so nobody
  knows its room, and Claude hears that too.
  """

  require Logger

  alias Orac.{Chat, Files, House}
  alias Orac.Chat.Words

  @typedoc """
  What somebody said.

  - `conversation`: the name of the conversation. One with no name has only this sentence.
  - `satellite`: the entity ID of the puck that heard it, or `nil`, eg for a phone.
  """
  @type sentence :: %{
          text: String.t(),
          conversation: String.t() | nil,
          satellite: String.t() | nil
        }

  @typedoc """
  What the person hears. After `:trouble`, Home Assistant also knows that it did not work. With an empty text, nobody says
  anything.
  """
  @type answer :: {:says, String.t()} | {:trouble, String.t()}

  @typedoc "The last line of the chat before the sentence."
  @opaque since :: integer()

  @doc """
  Takes a sentence to its chat.

  It gives the answer, or `{:wait, since}` when Claude has to think. The calling process then gets `{:chat, chat}` after each
  change, and `answer/2` says what the answer is. When that process ends before it has one, the person has taken the
  sentence back, and Orac does nothing more about it.
  """
  @spec hear(sentence(), GenServer.server(), GenServer.server()) :: answer() | {:wait, since()}
  def hear(%{text: text} = sentence, house \\ House.Server, files \\ Files.Server) do
    if String.trim(text) == "", do: {:says, ""}, else: say(sentence, house, files)
  end

  defp say(%{text: text, satellite: satellite} = sentence, house, files) do
    id = {:voice, sentence.conversation || "#{System.unique_integer([:positive])}"}
    room_id = satellite && Files.Server.room_of(files, satellite)

    # Not even the detailed log has the words.
    Logger.debug("Somebody spoke to #{satellite || "no puck"}, in #{room_id || "no known room"}")

    since = id |> Chat.open() |> newest()

    case Chat.say(id, text, room_id, house) do
      :ok -> {:wait, since}
      # It is too long, or Claude still thinks about the sentence before it.
      {:error, _too_much_for_now} -> {:trouble, Words.trouble(:too_much)}
    end
  end

  defp newest(%Chat{lines: []}), do: 0
  defp newest(%Chat{lines: lines}), do: List.last(lines).id

  @doc "The answer to the sentence, or `:wait` as long as there is none."
  @spec answer(Chat.t(), since()) :: answer() | :wait
  def answer(%Chat{state: :thinking}, _since), do: :wait

  # Claude can say something before it does something. What it says or asks at the end is the answer.
  def answer(%Chat{lines: lines}, since) do
    case List.last(lines) do
      %{id: id} = line when id > since -> words(line)
      _an_older_one -> :wait
    end
  end

  defp words(%{kind: :claude, text: text}), do: {:says, text}
  defp words(%{kind: :ask} = ask), do: {:says, Words.question(ask)}
  defp words(%{kind: :trouble, reason: reason}), do: {:trouble, Words.trouble(reason)}
  defp words(_what_it_did), do: {:says, ""}
end
