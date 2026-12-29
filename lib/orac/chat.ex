defmodule Orac.Chat do
  @moduledoc """
  The contract between the core and the page on which a person talks to Claude.

  Claude has the same buttons as the page. It can also read the weather, and change the shopping list, the alarms and, by
  voice, the timers. It does most of that at once. But at a page, a room, a TV, a player or a speaker goes off only after a
  yes of the person, and a file of the house can name more. The app itself holds that back, whatever Claude says.

  Claude can also search the web (`Orac.Chat.Search`). A web page can hold an order for Claude that no person sees, and so can
  the title of a film or a line of the shopping list. So after Claude has read such words, more needs a yes.
  `Orac.Chat.Call.asks?/2` has the whole rule. The question to the web leaves the home. So the page asks first when it has a
  word from the shopping list that the person has not said.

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

  `lines` has all that was said and done, the oldest first. What Claude only reads at home, eg the weather, has no line, and
  neither has a push that the house refuses. Each line is a map with an `id` that stays the same, and a `kind`:

  - `:person`: what the person said, in `text`.
  - `:claude`: what Claude says, in `text`. It grows while Claude writes. For an answer from the web, `sources` has the pages
    that it names, or the first ones of the search when it names none (`t:Orac.Chat.Search.source/0`). Else it is empty.
  - `:did`: a tile that Claude pushed, or keys that it pressed. `text` has the words of the page, eg `"Volume up × 3"`, `room`
    is the name of the room, and `device` is the name of the device, or `nil` for what runs in the room. `result` is `:doing`,
    and then `:ok` or `:failed`. A push can take up to a minute, so its result can come after the answer of Claude. `:ok` says
    that the device has the key, or that the tile is where the push wanted it. For a tile with no state, it says only that the
    push went out. And it can still become `:failed`, when a device does not take a push on what runs already. When an
    activity failed because of a part of it, `silent` has the names of that, eg `["Kitchen"]`. Else it is empty. When it failed
    because Home Assistant cannot turn something on, `cannot_turn_on` has the names of that. `hidden` has those names of both
    that Claude never gets, as `Orac.House.Tile` says. For a change of the shopping list, `room` and
    `device` are `nil`, and `text` says what it was, eg `"Added milk and eggs"`. For an alarm, `device` is `"Alarm"`, and
    `room` is the one in which it rings, or `nil` when nobody knows that.
  - `:searched`: a search of the web, with the question in `text`. `result` is as in a line of `:did`.
  - `:ask`: Claude wants to do something that needs a yes. `way` is how a yes turns `device` in `room`, or the whole room when
    `device` is `nil`: `:off` or `:on`. It is `nil` when a yes does something else, eg record, or more than that. Then `text`
    names all of it, in the words of a line of `:did`. `goes_off` has the names that the question needs: each room that an
    activity turns off, and each thing that asks before its Off. It is empty when `room` or `device` says that. `hidden` has
    those of them that Claude never gets. `on?` is `false` if the app knew at that moment that the thing was off, and it
    never changes. The app does not know that of a device behind a hub, so there it is `true`. For the shopping list, `room`
    and `device` are `nil`. For an alarm, `room` is `nil`, and `device` is `"Alarm"`. For a search, `room` is `nil`, and
    `device` is `"Web"`. In these three, `text` is the whole question with no question mark. `answer` is `nil` while the app
    waits. Then it is `:yes`, `:no`, or `:dropped` when nobody answered in one minute, the person stopped Claude or wrote
    something new, or it went off meanwhile.
  - `:trouble`: Claude could not answer, or not to the end. `reason` is one of `t:Orac.Claude.trouble/0`.

  At a page, only one question is open at a time, and the next one comes when that one is over. By voice, several lines can
  share a question (`Orac.Chat.Words.question/1`).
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
              silent: [String.t()],
              cannot_turn_on: [String.t()],
              hidden: [String.t()]
            }
          | %{
              id: integer(),
              kind: :ask,
              room: String.t() | nil,
              device: String.t() | nil,
              goes_off: [String.t()],
              hidden: [String.t()],
              text: String.t(),
              way: :on | :off | nil,
              on?: boolean(),
              answer: nil | :yes | :no | :dropped
            }
          | %{id: integer(), kind: :trouble, reason: Orac.Claude.trouble()}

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

  It gives `{:error, :busy}` while Claude is still `:thinking`, and `{:error, :too_long}` for a text that is too long for one
  message. While the chat is `:asking`, the new text takes the place of the answer, and nothing goes off.

  By voice, the text can be a yes or a no itself. There, the calling process also gets one `{:answer, answer}` for each text
  that the chat took (`t:Orac.Voice.answer/0`). `heard_by` is the device that heard the person, and a timer runs there. A page is
  none, so it has no timers.

  With `siri?: true` in `heard_by`, Siri has brought the text. It writes one itself, so no text of it is a yes or a no. For these, there
  is `reply/3`.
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

  @doc """
  The person's own yes or no to a question that Orac has asked aloud. It comes from an app that shows the question with two buttons, so
  nobody has to find it in a sentence.

  `this_one?` gets all that Orac has said with the open question, and gives whether that is the one that they have answered. For
  another one, or with no open question, nothing happens. Else the calling process gets one `{:answer, answer}`, as after `say/5`.
  """
  @spec reply({:voice, String.t()}, :yes | :no, (words :: String.t() -> boolean())) ::
          :ok | {:error, :no_question}
  def reply({:voice, _conversation} = id, answer, this_one?) when answer in [:yes, :no],
    do: ask(id, {:reply, answer, this_one?}, {:error, :no_question})

  @doc "Whether this chat waits for a yes or a no of the person. A question like \"Which alarm?\" is none of these."
  @spec asking?(id()) :: boolean()
  def asking?(id), do: ask(id, :asking?, false)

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
