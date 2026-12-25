defmodule Orac.Voice do
  @moduledoc """
  The contract between the core and a voice assistant.

  Home Assistant hears a person, makes a text of what they say, and brings it here (`Orac.Voice.Connection`). A chat with
  Claude takes it, as on the page (`Orac.Chat`). Home Assistant then says the answer.

  Each conversation with a voice assistant has a chat of its own. Home Assistant gives the conversations their names.

  A puck is in the room of its area in Home Assistant, so Claude hears which room the person is in. A phone moves, so nobody
  knows its room, and Claude hears that too.

  Before another room goes off, or the whole house, the answer is a question. The next sentence of the conversation can be the
  yes. With anything else, nothing goes off. The same is true before a search of the web, unless the person's own words ask
  for that.
  """

  require Logger

  alias Orac.{Chat, Files, House}
  alias Orac.Chat.Words

  @typedoc """
  What somebody said.

  - `conversation`: the name of the conversation. One with no name has only this sentence.
  - `satellite`: the entity ID of the puck that heard it, or `nil`, eg for a phone.
  - `device`: the ID of what heard it, as Home Assistant has it in its list of devices. A phone has one too. A timer runs there.
  """
  @type sentence :: %{
          text: String.t(),
          conversation: String.t() | nil,
          satellite: String.t() | nil,
          device: String.t() | nil
        }

  @typedoc """
  What the person hears. After `:asks`, the puck listens again. After `:trouble`, Home Assistant also knows that it did not
  work. With an empty text, nobody says anything.
  """
  @type answer :: {:says, String.t()} | {:asks, String.t()} | {:trouble, String.t()}

  @doc """
  Takes a sentence to its chat.

  It gives the answer, or `:wait`. Then the calling process gets `{:answer, answer}`. When that process ends before it has it,
  the person has taken the sentence back, and Orac does nothing more about it.
  """
  @spec hear(sentence(), GenServer.server(), GenServer.server()) :: answer() | :wait
  def hear(%{text: text} = sentence, house \\ House.Server, files \\ Files.Server) do
    if String.trim(text) == "", do: {:says, ""}, else: say(sentence, house, files)
  end

  defp say(%{text: text, satellite: satellite} = sentence, house, files) do
    id = {:voice, sentence.conversation || "#{System.unique_integer([:positive])}"}
    room_id = satellite && Files.Server.room_of(files, satellite)

    # Not even the detailed log has the words.
    Logger.debug("Somebody spoke to #{satellite || "no puck"}, in #{room_id || "no known room"}")

    # Only a puck rings. A phone gets a message.
    heard_by = %{device: sentence.device, rings?: satellite != nil}

    case Chat.say(id, text, room_id, house, heard_by) do
      :ok -> :wait
      # It is too long, or Claude still thinks about the sentence before it.
      {:error, _too_much_for_now} -> {:trouble, Words.trouble(:too_much)}
    end
  end
end
