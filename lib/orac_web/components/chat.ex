defmodule OracWeb.Chat do
  @moduledoc """
  The page on which a person talks to Claude.

  It draws the chat that the core keeps: what the person said, what Claude answers, and a line for each
  thing that Claude did. Before Claude turns a room off, a card asks the person. The same card asks before anything else that
  needs a yes in this house.
  """

  use OracWeb, :html

  import OracWeb.Parts
  import OracWeb.Screens, only: [name_key: 1]

  alias Orac.House.Room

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
      <h1 class="sr-only">Talk to Claude</h1>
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
    <div :if={@ask} id="ask" role="alertdialog" aria-labelledby="ask-what" class="ask">
      <p id="ask-what">{question(@ask)}</p>
      <div>
        <button
          :for={
            {answer, words, ring?} <- [
              {:no, no(@ask), not @yes?},
              {:yes, yes(@ask), @yes?}
            ]
          }
          type="button"
          id={"ask-#{answer}"}
          phx-click="answer"
          phx-value-line={@ask.id}
          phx-value-answer={answer}
          data-ring={ring?}
          data-codes={ring? && Buttons.codes(:push)}
          class={["tile text-paper", if(answer == :no, do: "bg-edge", else: "bg-ink")]}
        >
          {words}<span :if={ring?} class="ring-name">{Buttons.name(:push)}</span>
        </button>
      </div>
    </div>
    <form id="say" class="say" phx-hook="Words" data-names={Jason.encode!(names(@rooms))}>
      <div id="field" class="contents" phx-update="ignore">
        <textarea
          id="words"
          name="words"
          rows="1"
          aria-label="What you say to Claude"
          placeholder="Ask Claude"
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

  defp question(%{turns_off?: false} = ask), do: "#{place(ask)}: #{ask.text}?"
  defp question(%{device: nil, room: room}), do: "Turn off #{room}?"
  defp question(%{device: device, room: room}), do: "Turn off #{device} in #{room}?"

  defp no(%{turns_off?: true, on?: true}), do: "No, leave it on"
  defp no(_it_is_off_or_something_else), do: "No"

  defp yes(%{turns_off?: true}), do: "Yes, turn it off"
  defp yes(_something_else), do: "Yes"

  defp open?(line), do: match?(%{kind: :ask, answer: nil}, line)

  attr :line, :map, required: true

  defp line(%{line: %{kind: :person}} = assigns),
    do: ~H|<p id={"line-#{@line.id}"} class="line-person">{@line.text}</p>|

  defp line(%{line: %{kind: :claude}} = assigns),
    do: ~H|<p id={"line-#{@line.id}"} class="line-claude">{@line.text}</p>|

  defp line(%{line: %{kind: :did}} = assigns) do
    ~H"""
    <p id={"line-#{@line.id}"} class="line-did">
      <.lamps :if={@line.result == :doing} count={1} class="*:size-5 *:rounded-md" />
      <.sign :if={@line.result != :doing} mark={if @line.result == :ok, do: :yes, else: :failed} />
      <span>
        <strong>{place(@line)}</strong> {@line.text}<span :if={@line.result == :failed}>. That did not work.</span>
      </span>
    </p>
    """
  end

  defp line(%{line: %{kind: :ask}} = assigns) do
    ~H"""
    <p id={"line-#{@line.id}"} class="line-did">
      <.sign mark={if @line.answer == :yes, do: :yes, else: :no} />
      <span><strong>{place(@line)}</strong> {asked(@line)}</span>
    </p>
    """
  end

  defp line(%{line: %{kind: :trouble}} = assigns) do
    assigns = assign(assigns, says: trouble(assigns.line.reason))

    ~H"""
    <p id={"line-#{@line.id}"} class="line-trouble">
      <span class="flex-none rounded-md bg-red text-paper"><.icon name="cross" stroke={3} class="h-7" /></span>
      <strong>{@says}</strong>
    </p>
    """
  end

  # What a line or a question is about: a whole room, or one device in it.
  defp place(%{room: room, device: nil}), do: room
  defp place(%{room: room, device: device}), do: "#{room}, #{device}"

  defp asked(%{answer: :dropped}), do: "Nothing was sent"
  defp asked(%{turns_off?: false, answer: :yes, text: text}), do: text
  defp asked(%{turns_off?: false, answer: :no}), do: "Nothing was sent"
  defp asked(%{answer: :yes}), do: "Off"
  defp asked(%{answer: :no, on?: true}), do: "Left on"
  defp asked(%{answer: :no}), do: "Not turned off"

  defp trouble(:no_key), do: "Claude is not set up yet."
  defp trouble(:no_money), do: "Claude has no credit left."
  defp trouble(:limit), do: "Claude has done enough for today. All buttons still work."
  defp trouble(:no_internet), do: "Claude cannot be reached."
  defp trouble(:too_much), do: "Ask for one thing at a time."

  defp trouble(:other), do: "Claude could not answer that."
end
