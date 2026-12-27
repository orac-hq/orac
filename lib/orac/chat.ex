defmodule Orac.Chat do
  @moduledoc """
  The contract between the core and the page on which a person talks to Claude.

  Claude has the same buttons as the page, and no others. It pushes and presses them at once, but it asks the person
  before something goes off. The app itself holds that back, whatever Claude says.

  Claude can also search the web (`Orac.Chat.Search`). A web page can hold an order for Claude that no person sees. So after a
  search, Claude asks before each push, each press and each change of the shopping list or of an alarm for the same message, also for
  one lamp. The question to the web leaves the home. So the page asks first when it has a word from the shopping list that the person
  has not said.

  ## One chat for each tab

  A tab of a browser has a chat of its own, with an id that nobody can guess. The core keeps the chat, so it is still
  there when the page comes back. It forgets a chat one hour after its last use, or earlier when there are too many
  (`Orac.Chat.Supervisor`).

  Each conversation with a voice assistant has one too (`Orac.Voice`). Its id is `{:voice, conversation}`, so no page can
  open it. It ends ten minutes after its last use.

  ## Read

  `open/1` gives the chat as it is now. From then on, the calling process gets `{:chat, chat}` with the whole chat
  after each change. While Claude writes, that is five times in a second at most.

  The `state` of a chat is one of these:

  - `:ready`: Claude waits for the person.
  - `:thinking`: Claude answers, or the app does what Claude asked for. `stop/1` and `clear/1` end that early.
  - `:asking`: Claude wants to turn something off, or something else that asks first, and the app waits for a yes or a no.
    The person can write too.

  ## The lines

  `lines` has all that was said and done, the oldest first. Each line is a map with an `id` that stays the same, and
  a `kind`:

  - `:person`: what the person said, in `text`.
  - `:claude`: what Claude says, in `text`. It grows while Claude writes. `sources` are the pages of the web from which it has
    that (`t:Orac.Chat.Search.source/0`), and it is empty for any other answer.
  - `:did`: a tile that Claude pushed, or keys that it pressed. `text` has the words of the page, eg `"Volume up × 3"`,
    `room` is the name of the room, and `device` is the name of the device, or `nil` for what runs in the room.
    `result` is `:doing`, and then `:ok` or `:failed`. A push can take 20 seconds, so its result can come after the
    answer of Claude. `:ok` says that the device has the key, or that the tile is where the push wanted it. When an
    activity failed because of a part of it, `silent` has the names of that, eg `["Kitchen"]`. Else it is empty. For a change
    of the shopping list, `room` and `device` are `nil`, and `text` says what it was, eg `"Added milk and eggs"`. For an alarm,
    `device` is `"Alarm"`, and `room` is the one in which it rings, or `nil` when nobody knows that.
  - `:searched`: a search of the web, with the question in `text`. `result` is as in a line of `:did`.
  - `:ask`: Claude wants to do something that needs a yes. `way` is how a yes turns `device` in `room`, or the whole room
    when `device` is `nil`: `:off`, or `:on` when a file of the house says that this asks first. It is `nil` when a yes does
    something else, eg record, or more than that. Then `text` names all of it, in the words of a line of `:did`. `goes_off` has the names
    of what an activity turns off, eg two rooms, and it is empty when `room` or `device` says that. `on?` is `false` if the
    app knew at that moment that the thing was off, and it never changes. The app does not know that of a device behind a
    hub, so there it is `true`. For the shopping list, `room` and `device` are `nil`, and for an alarm, `room` is `nil` and
    `device` is `"Alarm"`. For a search, `room` is `nil`, `device` is `"Web"`, and `text` has the whole question. `answer` is `nil`
    while the app waits. Then it is `:yes`, `:no`, or `:dropped` when nobody answered in one minute, the person stopped Claude or wrote
    something new, or it went off meanwhile.
  - `:trouble`: Claude could not answer, or not to the end. `reason` is one of `t:Orac.Claude.trouble/0`. By voice, it can also be
    `{:no_alarm, times}`, when the person has named these times, and Claude has called nothing for them.

  Only one question is open at a time. The next one comes when the person has answered it.
  """

  alias Orac.Chat.Server
  alias Orac.{House, Timers}

  defstruct state: :ready, lines: []

  @type id :: String.t() | {:voice, conversation :: String.t()}

  @type line ::
          %{id: integer(), kind: :person, text: String.t()}
          | %{
              id: integer(),
              kind: :claude,
              text: String.t(),
              sources: [Orac.Chat.Search.source()]
            }
          | %{id: integer(), kind: :searched, text: String.t(), result: :doing | :ok | :failed}
          | %{
              id: integer(),
              kind: :did,
              text: String.t(),
              room: String.t() | nil,
              device: String.t() | nil,
              result: :doing | :ok | :failed,
              silent: [String.t()]
            }
          | %{
              id: integer(),
              kind: :ask,
              room: String.t() | nil,
              device: String.t() | nil,
              goes_off: [String.t()],
              text: String.t(),
              way: :on | :off | nil,
              on?: boolean(),
              answer: nil | :yes | :no | :dropped
            }
          | %{id: integer(), kind: :trouble, reason: trouble()}

  @type trouble :: Orac.Claude.trouble() | {:no_alarm, [Orac.Chat.Order.Alarm.time()]}

  @type t :: %__MODULE__{state: :ready | :thinking | :asking, lines: [line()]}

  # A person can put a letter into a message, and ask something about it.
  @longest_text 8_000

  # How a call ends when the process of the chat is not there, or goes at that moment.
  @gone [:noproc, :normal, :shutdown]

  @doc """
  Whether there is a Claude to talk to in this house. There is none while Orac has no key for Claude, and then a chat can only
  say so. A key can be there and be a wrong one: nobody asks Claude for that.

  On a Mac, the key can be in the keychain, and a look there takes some milliseconds. So a page asks once, when it opens.
  A test gives a link to Claude of its own, eg `{Orac.Claude.StandIn, there?: false}`.
  """
  @spec possible?({module(), keyword()}) :: boolean()
  def possible?({claude, opts} \\ Application.fetch_env!(:orac, :claude)),
    do: claude.there?(opts)

  @doc "The chat as it is now. The caller then gets each change of it. It can call this again at any time."
  @spec open(id()) :: t()
  def open(id) do
    :ok = Phoenix.PubSub.unsubscribe(Orac.PubSub, Server.topic(id))
    :ok = Phoenix.PubSub.subscribe(Orac.PubSub, Server.topic(id))
    ask(id, :open, %__MODULE__{})
  end

  @doc """
  The person says something. `room_id` is the room whose page is open, or the one that the person is in, or `nil`.

  It gives `{:error, :busy}` while Claude is still `:thinking`. While the chat is `:asking`, the new text takes the
  place of the answer, and nothing goes off.

  By voice, the text can be a yes or a no itself. There, the calling process also gets one `{:answer, answer}` for each text
  that the chat took (`t:Orac.Voice.answer/0`). `heard_by` is the device that heard the person, and a timer runs there. A page is
  none, so it has no timers.
  """
  @spec say(id(), String.t(), String.t() | nil, GenServer.server(), Timers.heard_by() | nil) ::
          :ok | {:error, :busy | :too_long}
  def say(id, text, room_id, house \\ House.Server, heard_by \\ nil) do
    cond do
      String.trim(text) == "" -> :ok
      String.length(text) > @longest_text -> {:error, :too_long}
      true -> say_it(id, {:say, text, room_id, heard_by}, house)
    end
  end

  # A chat can forget itself in this very moment, or go for a new one. Then the text goes to a new one too.
  defp say_it(id, message, house) do
    with {:ok, chat} <- Server.start(id, house), do: Orac.call(chat, message)
  catch
    :exit, {gone, _call} when gone in @gone -> say_it(id, message, house)
  end

  @doc "The line with the question that waits for an answer of the person, or `nil`."
  @spec question(t()) :: line() | nil
  def question(%__MODULE__{lines: lines}),
    do: Enum.find(lines, &match?(%{kind: :ask, answer: nil}, &1))

  @doc "The person answers the question in this line. It does nothing for a question that is no longer open."
  @spec answer(id(), integer(), :yes | :no) :: :ok
  def answer(id, line_id, answer) when answer in [:yes, :no],
    do: ask(id, {:answer, line_id, answer}, :ok)

  @doc "How many milliseconds the person has for an answer to a question of Orac, at a page or aloud."
  @spec time_to_answer(Orac.Chat.Call.medium()) :: pos_integer()
  defdelegate time_to_answer(medium), to: Server

  @doc """
  Stops what Claude still does for the last message: its answer, the keys that have not gone out yet, and a question that is
  open. The words so far stay, and so does all that has gone out. The chat is then `:ready`, and Claude hears with the next
  message that the person stopped it. It does nothing when nothing is on its way.
  """
  @spec stop(id()) :: :ok
  def stop(id), do: ask(id, :stop, :ok)

  @doc """
  Forgets all that was said, and begins again. An answer that is on its way ends, and a question that is open goes.
  Keys that are out already stay as they are.
  """
  @spec clear(id()) :: :ok
  def clear(id), do: ask(id, :clear, :ok)

  # A chat that nobody has used is not there, and neither is one that the core has forgotten.
  defp ask(id, message, otherwise) do
    case Server.find(id) do
      nil -> otherwise
      chat -> Orac.call(chat, message)
    end
  catch
    :exit, {gone, _call} when gone in @gone -> otherwise
  end
end
