defmodule Orac.Voice do
  @moduledoc """
  The contract between the core and a voice assistant.

  Home Assistant hears a person, makes a text of what they say, and brings it here (`Orac.Voice.Connection`). A chat with
  Claude takes it, as on the page (`Orac.Chat`). Home Assistant then says the answer.

  Each conversation with a voice assistant has a chat of its own. Home Assistant gives the conversations their names.

  A voice device is in the room of its area in Home Assistant, so Claude hears which room the person is in. A phone moves, so
  nobody knows its room, and Claude hears that too.

  Before another room goes off, or the whole house, the answer is a question. The next sentence of the conversation can be the
  yes. With anything else, nothing goes off. The same is true before a search of the web, unless the person's own words ask
  for that.

  When an alarm never rang, the person hears that once, before the next answer.

  Siri has a way in of its own, with the same chat and the same answers (`Orac.Voice.Siri`).
  """

  require Logger

  alias Orac.{Alarms, Chat, Files, House}
  alias Orac.Chat.{AlarmWords, Words}
  alias Orac.Voice.WakeWords

  # In milliseconds. Nobody waits longer for their answer because of an alarm, and a later answer can bring that too.
  @patience 1_000

  @typedoc """
  What somebody said.

  - `conversation`: the name of the conversation. One with no name has only this sentence.
  - `satellite`: the entity ID of the voice device that heard it, or `nil`, eg for a phone.
  - `device`: the ID of what heard it, as Home Assistant has it in its list of devices. A phone has one too. A timer runs there.
  - `siri?`: whether Siri has brought it.
  """
  @type sentence :: %{
          :text => String.t(),
          :conversation => String.t() | nil,
          :satellite => String.t() | nil,
          :device => String.t() | nil,
          optional(:siri?) => boolean()
        }

  @typedoc """
  What the person hears. After `:asks`, the voice device listens again. After `:trouble`, Home Assistant also knows that it did
  not work. With an empty text, nobody says anything.
  """
  @type answer :: {:says, String.t()} | {:asks, String.t()} | {:trouble, String.t()}

  @typedoc "What heard a sentence, as its entity and as its device."
  @type heard_by :: %{
          :satellite => String.t() | nil,
          :device => String.t() | nil,
          optional(atom()) => term()
        }

  @typedoc """
  The processes with the rooms and with the files. `alarms` has the options of `Orac.Alarms.missed/2`. For a test, it can also have
  `:patience`: how long an answer waits for the alarms, in milliseconds.
  """
  @type home :: %{
          :house => GenServer.server(),
          :files => GenServer.server(),
          :alarms => keyword(),
          optional(atom()) => term()
        }

  @doc """
  Takes a sentence to its chat.

  It gives the answer, or `:wait`. Then the calling process gets `{:answer, answer}`. When that process ends before it has it,
  the person has taken the sentence back, and Orac does nothing more about it.

  Each answer goes through `aloud/3` before the person hears it.
  """
  @spec hear(sentence(), GenServer.server(), GenServer.server()) :: answer() | :wait
  def hear(%{text: text} = sentence, house \\ House.Server, files \\ Files.Server) do
    if String.trim(text) == "", do: {:says, ""}, else: say(sentence, house, files)
  end

  defp say(%{text: text, satellite: satellite} = sentence, house, files) do
    id = {:voice, sentence.conversation || "#{System.unique_integer([:positive])}"}
    room_id = room_of(satellite, files)

    # Not even the detailed log has the words.
    Logger.debug(
      "Somebody spoke to #{satellite || "no voice device"}, in #{room_id || "no known room"}"
    )

    # Only a voice device rings. A phone gets a message.
    heard_by = %{
      device: sentence.device,
      rings?: satellite != nil,
      siri?: Map.get(sentence, :siri?, false)
    }

    case Chat.say(id, text, room_id, house, heard_by) do
      :ok -> :wait
      # It is too long, or Claude still thinks about the sentence before it.
      {:error, _too_much_for_now} -> {:trouble, Words.trouble(:too_much)}
    end
  end

  defp room_of(nil, _files), do: nil
  defp room_of(satellite, files), do: Files.Server.room_of(files, satellite)

  @doc """
  The answer as the person hears it. It comes behind a sentence for each alarm that never rang (`Orac.Alarms.missed/2`), because the
  person can still wait for it in bed. And no wake word is in it (`Orac.Voice.WakeWords`).

  Nobody says an empty answer, so that sentence then comes with a later one.
  """
  @spec aloud(answer(), heard_by(), home()) :: answer()
  def aloud({_kind, ""} = nothing, _heard_by, _home), do: nothing

  def aloud({kind, words}, heard_by, home),
    do: {kind, WakeWords.take_out(missed_alarms(heard_by, home) <> words)}

  defp missed_alarms(heard_by, %{alarms: alarms} = home) do
    missed = fn -> Alarms.missed(fn -> person(heard_by, home) end, alarms) end
    task = Task.Supervisor.async_nolink(Chat.Requests, missed)
    patience = Keyword.get(alarms, :patience, @patience)

    case Task.yield(task, patience) || Task.shutdown(task, :brutal_kill) do
      {:ok, missed} -> Enum.map_join(missed, &(AlarmWords.missed(&1) <> " "))
      _nobody_knows -> ""
    end
  end

  defp person(%{device: device, satellite: satellite}, %{house: house, files: files}) do
    rooms = for room <- House.rooms(house), into: %{}, do: {room.id, room.name}
    %{device: device, room: room_of(satellite, files), rooms: rooms}
  end
end
