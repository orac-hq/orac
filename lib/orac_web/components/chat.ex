defmodule OracWeb.Chat do
  @moduledoc """
  The page on which a person talks to Orac. Claude answers there, and a person has to know that only when something is wrong
  with the key, the credit or the connection (`Orac.Chat.Words`).

  It draws the chat that the core keeps: what the person said, what Claude answers, and a line for each
  thing that Claude did. Before Claude turns a room off, a card asks the person. The same card asks before anything else that
  needs a yes in this house.
  """

  use OracWeb, :html

  import OracWeb.Parts
  import OracWeb.Screens, only: [name_key: 1]

  alias Orac.Chat.Words
  alias Orac.House.Room
  alias OracWeb.Question

  @doc "The chat, with the way back to the remote of the room above it, and the words to send below it."
  attr :chat, :map, required: true, doc: "as `Orac.Chat` gives it"
  attr :room, Room, required: true, doc: "the room of the remote"
  attr :rooms, :list, required: true, doc: "every room, for the names that a person can say"
  attr :yes?, :boolean, required: true, doc: "whether the ring is on the yes of a question"

  def chat(assigns) do
    assigns = assign(assigns, ask: Enum.find(assigns.chat.lines, &open?/1))

    ~H"""
    <header class="top-chat">
      <.name_key to={:home} label={"Back to the remote, #{@room.name}"} buttons={:chat}>
        <span class="truncate">{@room.name}</span>
      </.name_key>
      <h1 class="sr-only">Talk to Orac</h1>
      <button
        :if={@chat.lines != []}
        type="button"
        id="again"
        aria-label="Begin again"
        phx-click="again"
        class="talk-key"
      >
        <.icon name="again" class="h-6" />
      </button>
    </header>
    <section id="lines" class="lines" aria-live="polite" phx-hook="Lines">
      <.line :for={line <- @chat.lines} :if={not open?(line)} line={line} />
      <.lamps :if={@chat.state == :thinking} class="gap-1.5 py-2 *:size-3.5 *:rounded-[0.3125rem]" />
    </section>
    <.ask :if={@ask} to={@ask.id} text={Words.question(@ask)} answers={answers(@ask)} yes?={@yes?} />
    <form id="say" class="say" phx-hook="Words" data-names={Jason.encode!(names(@rooms))}>
      <div id="field" class="contents" phx-update="ignore">
        <textarea
          id="words"
          name="words"
          rows="1"
          aria-label="What you say to Orac"
          placeholder="Ask Orac"
          enterkeyhint="send"
        ></textarea>
        <button type="button" id="listen" aria-label="Speak">
          <.icon name="talk" class="h-6" />
        </button>
      </div>
      <button type="submit" id="send" aria-label="Send" disabled={@chat.state == :thinking}>
        <.icon name="point_up" stroke={3} class="h-6" />
        <span class="button-name">Enter</span>
      </button>
    </form>
    """
  end

  # The native app writes down what a person says. It knows these words then, eg a name of a maker.
  defp names(rooms) do
    for %{name: room, tiles: tiles, devices: devices} <- rooms,
        name <- [room | Enum.map(tiles ++ devices, & &1.name)],
        uniq: true,
        do: name
  end

  defp answers(%{way: way, on?: on?, goes_off: names}),
    do: Question.answers(way, not on?, match?([_, _ | _], names))

  defp open?(line), do: match?(%{kind: :ask, answer: nil}, line)

  attr :line, :map, required: true

  defp line(%{line: %{kind: :person}} = assigns),
    do: ~H|<p id={"line-#{@line.id}"} class="line-person">{@line.text}</p>|

  defp line(%{line: %{kind: :claude, sources: []}} = assigns),
    do: ~H|<p id={"line-#{@line.id}"} class="line-claude">{@line.text}</p>|

  # In an app, a link in the same window would take this page away, and there is no way back.
  defp line(%{line: %{kind: :claude}} = assigns) do
    ~H"""
    <p id={"line-#{@line.id}"} class="line-claude">{@line.text}</p>
    <p id={"sources-#{@line.id}"} class="line-did">
      <a
        :for={source <- @line.sources}
        href={source.url}
        title={source.title}
        target="_blank"
        rel="noreferrer"
        class="underline"
      >{source.site}</a>
    </p>
    """
  end

  defp line(%{line: %{kind: :searched}} = assigns) do
    ~H"""
    <p id={"line-#{@line.id}"} class="line-did">
      <.lamps :if={@line.result == :doing} count={1} class="*:size-5 *:rounded-md" />
      <.sign :if={@line.result != :doing} mark={if @line.result == :ok, do: :yes, else: :failed} />
      <span>
        <strong>Web</strong> {@line.text}
        <span :if={@line.result == :failed}>{Words.no_search(:other)}</span>
      </span>
    </p>
    """
  end

  defp line(%{line: %{kind: :did}} = assigns) do
    ~H"""
    <p id={"line-#{@line.id}"} class="line-did">
      <.lamps :if={@line.result == :doing} count={1} class="*:size-5 *:rounded-md" />
      <.sign :if={@line.result != :doing} mark={if @line.result == :ok, do: :yes, else: :failed} />
      <span>
        <strong>{Words.place(@line)}</strong> {@line.text}<span :if={@line.result == :failed}>. {Words.did_not_work(
          @line
        )}</span>
      </span>
    </p>
    """
  end

  defp line(%{line: %{kind: :ask}} = assigns) do
    ~H"""
    <p id={"line-#{@line.id}"} class="line-did">
      <.sign mark={if @line.answer == :yes, do: :yes, else: :no} />
      <span><strong>{Words.place(@line)}</strong> {asked(@line)}</span>
    </p>
    """
  end

  defp line(%{line: %{kind: :trouble}} = assigns) do
    ~H"""
    <p id={"line-#{@line.id}"} class="line-trouble">
      <span class="flex-none rounded-md bg-red text-paper"><.icon name="cross" stroke={3} class="h-7" /></span>
      <strong>{Words.trouble(@line.reason)}</strong>
    </p>
    """
  end

  defp asked(%{answer: :dropped}), do: "Nothing was sent"
  defp asked(%{answer: :no, way: way, on?: on?}), do: Words.after_no(way, not on?)
  defp asked(%{answer: :yes, way: :off}), do: "Off"
  defp asked(%{answer: :yes, way: :on}), do: "On"
  defp asked(%{answer: :yes, text: text}), do: text
end
