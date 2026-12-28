defmodule OracWeb.Chat do
  @moduledoc """
  The page on which a person talks to Orac. Claude answers there, and a person has to know that only when something is wrong
  with the key, the credit or the connection (`Orac.Chat.Words`).

  It draws the chat that the core keeps: what the person said, what Claude answers, and a line for each
  thing that Claude did. Before Claude turns a room off, a card asks the person. The same card asks before anything else that
  needs a yes in this house.

  An answer of Claude has the parts that `OracWeb.Answer` finds in it.
  """

  use OracWeb, :html

  import OracWeb.Parts
  import OracWeb.Screens, only: [name_key: 1]

  alias Orac.Chat
  alias Orac.Chat.{Search, Words}
  alias Orac.House.Room
  alias OracWeb.{Answer, Language, Question}

  @doc "The chat, with the way back to the remote of the room above it, and the words to send below it."
  attr :chat, :map, required: true, doc: "as `Orac.Chat` gives it"
  attr :room, Room, required: true, doc: "the room of the remote"
  attr :rooms, :list, required: true, doc: "every room, for the names that a person can say"
  attr :yes?, :boolean, required: true, doc: "whether the ring is on the yes of a question"
  attr :too_long?, :boolean, required: true, doc: "whether the last words were too many for Orac"
  attr :list, :atom, default: nil, doc: "as for `OracWeb.Screens.name_key/1`"

  def chat(assigns) do
    assigns = assign(assigns, ask: Chat.question(assigns.chat))

    ~H"""
    <header class="top-chat">
      <.name_key
        to={:home}
        label={"Back to the remote, #{@room.name}"}
        buttons={:chat}
        list={@list}
        name={@room.name}
        name_lang={Language.of_room(@room)}
      >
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
    <%!-- Up and Down scroll the lines from each place on this page, so Tab goes past them. --%>
    <section id="lines" class="lines" aria-live="polite" tabindex="-1" phx-hook="Lines">
      <p
        :if={@chat.lines == []}
        id="who"
        hidden
        phx-mounted={JS.remove_attribute("hidden")}
        class="text-quiet"
      >
        Orac is an AI.
      </p>
      <.line
        :for={line <- @chat.lines}
        :if={shown?(line)}
        line={line}
        lang={Language.other(@room.language)}
        grows?={@chat.state == :thinking and line == List.last(@chat.lines)}
      />
      <.lamps :if={@chat.state == :thinking} class="gap-1.5 py-2 *:size-3.5 *:rounded-[0.3125rem]" />
    </section>
    <%!-- The list of the rooms lies over it, and it has the ring for itself. --%>
    <.ask
      :if={@ask}
      to={@ask.id}
      text={Words.question(@ask)}
      answers={answers(@ask)}
      yes?={if @list != :open, do: @yes?}
    />
    <.trouble :if={@too_long?} id="too-long" role="alert">
      That is too long. Send it in parts.
    </.trouble>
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
      <button :if={@chat.state != :thinking} type="submit" id="send" aria-label="Send">
        <.icon name="point_up" stroke={3} class="h-6" />
        <span class="button-name">Enter</span>
      </button>
      <div :if={@chat.state == :thinking} class="contents" phx-mounted={JS.dispatch("question")}>
        <button type="button" id="stop" aria-label="Stop" phx-click="stop">
          <.icon name="stop" class="h-6" />
          <span class="button-name">Enter</span>
        </button>
      </div>
    </form>
    """
  end

  # The native app writes down what a person says. It knows these words then, eg a name of a maker, or Orac's own.
  defp names(rooms) do
    here =
      for %{name: room, tiles: tiles, devices: devices} <- rooms,
          name <- [room | Enum.map(tiles ++ devices, & &1.name)],
          do: name

    Enum.uniq(["Orac" | here])
  end

  defp answers(%{way: way, on?: on?, goes_off: names}),
    do: Question.answers(way, not on?, match?([_, _ | _], names))

  # The card has an open question. After a yes, the line of what Orac did says it all.
  defp shown?(%{kind: :ask, answer: answer}), do: answer in [:no, :dropped]
  defp shown?(_line), do: true

  # Claude writes in the language of the person, and that is most probably the one of the home.
  attr :line, :map, required: true
  attr :lang, :string, required: true, doc: "of what the person says and Claude answers"
  attr :grows?, :boolean, required: true, doc: "whether Claude still writes this line"

  defp line(%{line: %{kind: :person}} = assigns),
    do: ~H|<p id={"line-#{@line.id}"} lang={@lang} class="line-person">{@line.text}</p>|

  # While an answer still grows, what stands below it would move under the finger. And a screen reader begins a part again from
  # its first word each time that the part changes. So it gets the last part when that one is whole.
  defp line(%{line: %{kind: :claude}} = assigns) do
    {whole, growing} = assigns.line.text |> Answer.blocks() |> split(assigns.grows?)
    assigns = assign(assigns, whole: whole, growing: growing)

    ~H"""
    <div id={"line-#{@line.id}"} lang={@lang} class="line-claude">
      <.block :for={block <- @whole} block={block} />
      <.block :for={block <- @growing} block={block} aria-hidden="true" />
    </div>
    <div :if={@line.sources != [] and not @grows?} id={"sources-#{@line.id}"} class="sources">
      <.source :for={source <- @line.sources} source={source} others={@line.sources -- [source]} />
    </div>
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
      <.sign mark={:no} />
      <span><strong>{Words.place(@line)}</strong> {asked(@line)}</span>
    </p>
    """
  end

  defp line(%{line: %{kind: :trouble}} = assigns),
    do: ~H|<.trouble id={"line-#{@line.id}"}>{Words.trouble(@line.reason)}</.trouble>|

  defp split(blocks, true), do: Enum.split(blocks, -1)
  defp split(blocks, false), do: {blocks, []}

  attr :id, :string, required: true
  attr :rest, :global
  slot :inner_block, required: true

  defp trouble(assigns) do
    ~H"""
    <p id={@id} class="line-trouble" {@rest}>
      <span class="flex-none rounded-md bg-red text-paper"><.icon name="cross" stroke={3} class="h-7" /></span>
      <strong>{render_slot(@inner_block)}</strong>
    </p>
    """
  end

  attr :source, :map, required: true, doc: "as `Orac.Chat.Search` gives it"
  attr :others, :list, required: true

  # Two pages of one site need their titles too. A title can be cut, and a site is always whole, because its end says whose it is.
  defp source(assigns) do
    ~H"""
    <.outside to={@source.url} title={@source.title}>
      <span class="wrap-anywhere">{@source.site}</span>
      <span
        :if={Enum.any?(@others, &(&1.site == @source.site))}
        class="shrink-9999 truncate text-quiet"
      >{@source.title}</span>
      <.icon name="more" class="h-4 flex-none" />
    </.outside>
    """
  end

  attr :to, :string, required: true
  attr :title, :string, default: nil
  slot :inner_block, required: true

  # In an app, a link in the same window would take this page away, and there is no way back. The other site hears nothing of
  # this house.
  defp outside(assigns),
    do:
      ~H|<a href={@to} title={@title} target="_blank" rel="noreferrer">{render_slot(@inner_block)}</a>|

  attr :block, :any, required: true, doc: "as `OracWeb.Answer` gives it"
  attr :rest, :global

  # The page keeps the ends of the lines in a paragraph (`.line-claude` in assets/css/app.css). So none can come in here.
  defp block(%{block: {:paragraph, words}} = assigns) do
    assigns = assign(assigns, words: words)
    ~H|<p {@rest}><.words words={@words} /></p>|
  end

  defp block(%{block: {:marks, points}} = assigns) do
    assigns = assign(assigns, points: points)

    ~H"""
    <ul role="list" {@rest}><.point :for={point <- @points} point={point} /></ul>
    """
  end

  defp block(%{block: {:numbers, points}} = assigns) do
    assigns = assign(assigns, points: points)

    ~H"""
    <ol role="list" {@rest}><.point :for={point <- @points} point={point} /></ol>
    """
  end

  attr :point, :any, required: true

  # A person can copy a list, so the marks stand in its text.
  defp point(%{point: {mark, words}} = assigns) do
    assigns = assign(assigns, mark: mark, words: words)

    ~H"""
    <li><span>{@mark}</span> <.words words={@words} /></li>
    """
  end

  attr :words, :list, required: true

  defp words(assigns), do: ~H|<.word :for={word <- @words} word={word} />|

  attr :word, :any, required: true

  defp word(%{word: {:bold, words}} = assigns) do
    assigns = assign(assigns, words: words)
    ~H|<strong><.words words={@words} /></strong>|
  end

  defp word(%{word: {:link, address, address}} = assigns) do
    assigns = assign(assigns, address: address)
    ~H|<.outside to={@address}><bdi>{@address}</bdi></.outside>|
  end

  # A name can say anything. A person has to see where a link goes, so its site stands behind the name.
  defp word(%{word: {:link, name, address}} = assigns) do
    assigns = assign(assigns, name: name, address: address, site: Search.site(address))
    ~H|<.outside to={@address}><bdi>{@name}</bdi> <span>({@site})</span></.outside>|
  end

  defp word(assigns), do: ~H|{@word}|

  defp asked(%{answer: :dropped}), do: "Nothing was sent"
  defp asked(%{answer: :no, way: way, on?: on?}), do: Words.after_no(way, not on?)
end
