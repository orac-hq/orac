defmodule OracWeb.Parts do
  @moduledoc """
  The parts that the screens are made of: the tiles and the switches, and the pictures and names on them and on the keys.

  Three attributes tie a part or a key (`OracWeb.Panels`) to a hand. `assets/js/hands.js` reads them.

  - `data-key`: a key of the remote or of a device. A finger on it presses that key, and lets it go.
  - `data-codes`: the buttons that do the same as this part. It lights up when one of them is down.
  - `data-repeats`: a key that repeats while a person holds it. The page then says that it is still down.
  """

  use Phoenix.Component

  alias OracWeb.{Buttons, Fit}

  # Each picture is {width, shapes}, on a grid 24 high.
  @icons %{
    "up" => {24, ~s|<path d="M12 5.5L21 18.5H3z" fill="currentColor"/>|},
    "down" => {24, ~s|<path d="M12 18.5L3 5.5h18z" fill="currentColor"/>|},
    "left" => {24, ~s|<path d="M5.5 12l13-9v18z" fill="currentColor"/>|},
    "right" => {24, ~s|<path d="M18.5 12l-13 9V3z" fill="currentColor"/>|},
    "minus" => {24, ~s|<path d="M4 12h16"/>|},
    "plus" => {24, ~s|<path d="M12 4v16M4 12h16"/>|},
    "tick" => {24, ~s|<path d="M4.5 12.5l5 5 10-11"/>|},
    "cross" => {24, ~s|<path d="M6 6l12 12M18 6L6 18"/>|},
    "back" => {24, ~s|<path d="M15.5 4l-8 8 8 8"/>|},
    "more" => {24, ~s|<path d="M8.5 4l8 8-8 8"/>|},
    "handle" => {24, ~s|<path d="M4.5 7.5h15M4.5 12h15M4.5 16.5h15"/>|},
    "point_up" => {24, ~s|<path d="M12 21V4M4.5 11.5L12 4l7.5 7.5"/>|},
    "sound" =>
      {24,
       ~s|<path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M16.5 9a4 4 0 0 1 0 6M19 6a8 8 0 0 1 0 12"/>|},
    "muted" => {24, ~s|<path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M17 9.5l4 5M21 9.5l-4 5"/>|},
    "play_pause" =>
      {34,
       ~s|<path d="M4 6l10 6-10 6z" fill="currentColor" stroke-width="3"/><path d="M22 6v12M30 6v12" stroke-width="4"/>|},
    "play" => {24, ~s|<path d="M6.5 5l12 7-12 7z" fill="currentColor"/>|},
    "pause" => {24, ~s|<path d="M8 6v12M16 6v12" stroke-width="4"/>|},
    "rewind" => {24, ~s|<path d="M11 6v12l-8.5-6zM21.5 6v12L13 12z" fill="currentColor"/>|},
    "fast_forward" => {24, ~s|<path d="M13 6v12l8.5-6zM2.5 6v12l8.5-6z" fill="currentColor"/>|},
    "skip_back" =>
      {24,
       ~s|<path d="M19.5 6v12L10 12z" fill="currentColor"/><path d="M5 6v12" stroke-width="3"/>|},
    "skip_forward" =>
      {24,
       ~s|<path d="M4.5 6v12l9.5-6z" fill="currentColor"/><path d="M19 6v12" stroke-width="3"/>|},
    "stop" => {24, ~s|<rect x="5" y="5" width="14" height="14" rx="1.5" fill="currentColor"/>|},
    "record" => {24, ~s|<circle cx="12" cy="12" r="7.5" fill="currentColor"/>|},
    "talk" =>
      {24,
       ~s|<rect x="8.5" y="2.5" width="7" height="12" rx="3.5" fill="currentColor"/><path d="M5 11.5a7 7 0 0 0 14 0M12 18.5v3"/>|},
    "settings" =>
      {24,
       ~s|<path d="M10.5 2.5h3l.3 2.4 1.9.8 1.9-1.5 2.2 2.2-1.5 1.9.8 1.9 2.4.3v3l-2.4.3-.8 1.9 1.5 1.9-2.2 2.2-1.9-1.5-1.9.8-.3 2.4h-3l-.3-2.4-1.9-.8-1.9 1.5-2.2-2.2 1.5-1.9-.8-1.9-2.4-.3v-3l2.4-.3.8-1.9-1.5-1.9 2.2-2.2 1.9 1.5 1.9-.8z"/><circle cx="12" cy="12" r="3"/>|},
    "again" => {24, ~s|<path d="M4.5 4v5.5H10"/><path d="M5 9.5a8 8 0 1 1-1 5"/>|},
    "camera" =>
      {24,
       ~s|<rect x="2.5" y="6.5" width="13" height="11" rx="2.5"/><path d="M15.5 10.8l6-3.6v9.6l-6-3.6z"/>|},
    "bulb" =>
      {24,
       ~s|<path d="M8.6 15.6c0-1.3-.6-2.1-1.4-3A6.4 6.4 0 0 1 12 2.4a6.4 6.4 0 0 1 4.8 10.2c-.8.9-1.4 1.7-1.4 3z"/><path d="M9 19h6M10.4 22h3.2"/>|},
    "fan" =>
      {24,
       for(
         turn <- [0, 120, 240],
         into: "",
         do:
           ~s|<path d="M12 12c-5-2-5.5-9.5-.5-9.5s4.5 6 .5 9.5z" transform="rotate(#{turn} 12 12)"/>|
       )},
    "thermometer" =>
      {24,
       ~s|<path d="M9.5 13.8V5a2.5 2.5 0 0 1 5 0v8.8a4.5 4.5 0 1 1-5 0z"/><path d="M12 9v8.5" stroke-width="3"/>|}
  }

  attr :name, :string, required: true
  attr :class, :any, required: true, doc: "its height, eg `h-8`"
  attr :stroke, :any, default: 2

  def icon(assigns) do
    {width, shapes} = Map.fetch!(@icons, assigns.name)
    assigns = assign(assigns, width: width, shapes: shapes)

    ~H"""
    <svg
      aria-hidden="true"
      viewBox={"0 0 #{@width} 24"}
      fill="none"
      stroke="currentColor"
      stroke-width={@stroke}
      stroke-linecap="round"
      stroke-linejoin="round"
      class={["w-auto flex-none", @class]}
    >
      {Phoenix.HTML.raw(@shapes)}
    </svg>
    """
  end

  @doc "The small sign for what became of something."
  attr :mark, :atom, required: true, doc: "`:yes`, `:no` or `:failed`"
  attr :class, :any, default: nil

  def sign(assigns) do
    ~H"""
    <span class={["sign flex-none rounded-md", sign_look(@mark), @class]}>
      <.icon name={if @mark == :yes, do: "tick", else: "cross"} stroke={3.4} class="h-5" />
    </span>
    """
  end

  defp sign_look(:yes), do: "bg-yellow text-ink"
  defp sign_look(:no), do: "bg-edge text-paper"
  defp sign_look(:failed), do: "bg-red text-paper"

  @doc "The name of the button that does the same. Only a screen as large as that of the handheld shows it."
  attr :action, :any, required: true, doc: "as `OracWeb.Buttons` names it"
  attr :buttons, :any, default: [], doc: "as `OracWeb.Buttons.name/2` takes them"

  def button_name(assigns) do
    ~H"""
    <span class="button-name">{Buttons.name(@action, @buttons)}</span>
    """
  end

  @doc """
  One push: something that a person can do in a room, or the way to a device or a camera. One that is `disabled` has no push, and
  needs no `id`.
  """
  attr :id, :string, default: nil
  attr :name, :string, required: true

  attr :lang, :string,
    default: nil,
    doc: "the language of the name, as `OracWeb.Language` gives it"

  attr :shines?, :boolean, default: true, doc: "whether it is yellow while it is on"
  attr :state, :atom, default: :off, doc: "as in `Orac.House.Device`"
  attr :says, :string, default: nil, doc: "below the name, in the place of its mark"

  attr :why, :string,
    default: nil,
    doc: "for a screen reader: why it cannot start or did not work, if Orac knows it"

  attr :opens, :atom,
    default: nil,
    doc: "what a push opens, if a picture at the right says so: a `:page` or a `:camera`"

  attr :ring?, :boolean, required: true, doc: "whether the button A pushes this tile"
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(disabled), doc: "what a push does"

  def tile(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      lang={@lang}
      data-state={@state}
      data-ring={@ring?}
      data-codes={@ring? && Buttons.codes(:push)}
      class={["tile", look(@state, @shines?), @class]}
      {@rest}
    >
      <.tile_name
        name={@name}
        tile={if @opens, do: :arrow, else: :name}
        mark={if !@says and @state != :off, do: @state}
        on={if @shines?, do: "On", else: "Now"}
        why={@why}
      />
      <span :if={@says} class="says">{@says}</span>
      <.opens :if={@opens} what={@opens} />
      <span :if={@ring?} class="ring-name">{Buttons.name(:push)}</span>
    </button>
    """
  end

  attr :what, :atom, required: true

  defp opens(%{what: :page} = assigns) do
    ~H"""
    <span class="opens"><.icon name="more" class="h-6" /></span>
    """
  end

  defp opens(%{what: :camera} = assigns) do
    ~H"""
    <span role="img" aria-label="Camera" class="opens"><.icon name="camera" class="h-6" /></span>
    """
  end

  @doc "The name on a tile. A long one gets smaller letters (`OracWeb.Fit`)."
  attr :name, :string, required: true

  attr :tile, :atom,
    default: :name,
    doc:
      "what stands on the tile: only the `:name`, or also an `:arrow` or a `:switch`. An `:answer` is one on a card. A picture is as wide as an arrow"

  attr :mark, :atom, default: nil, doc: "the state that a mark beside the name says, or `nil`"

  attr :on, :string,
    default: "On",
    doc: "what a screen reader says for the mark of `:on`. Beside `Off`, the word `On` is wrong"

  attr :why, :string, default: nil, doc: "as for `tile/1`"

  def tile_name(assigns) do
    assigns = assign(assigns, :fit, Fit.name(assigns.name, assigns.tile))

    ~H"""
    <span
      class={["tile-text", look_of_name(@fit)]}
      style={@fit && "--two: #{@fit.two}; --three: #{@fit.three}"}
    >
      <span>
        <span :if={@mark} class="tile-mark"><.mark state={@mark} on={@on} why={@why} /></span>
        {@name}
      </span>
    </span>
    """
  end

  defp look_of_name(nil), do: nil

  defp look_of_name(fit),
    do: ["long-name", fit.mark == :last && "mark-last", fit.breaks? && "breaks"]

  @doc "One push that turns something on or off. Its switch says what is so now."
  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :lang, :string, default: nil, doc: "as for `tile/1`"
  attr :state, :atom, required: true, doc: "as in `Orac.House.Device`"
  attr :refused?, :boolean, default: false, doc: "whether the last push on it came to nothing"
  attr :says, :string, default: nil, doc: "below the name, eg until when it is on"
  attr :tile, :atom, default: :switch, doc: "as `OracWeb.Fit` has it, eg `:setting`"

  attr :shines?, :boolean,
    default: false,
    doc: "whether all of it is yellow while it is on, and not only the switch"

  attr :ring?, :boolean, required: true
  attr :class, :any, required: true, doc: "its form, eg `tile`"
  attr :rest, :global, doc: "what a push does"

  def switch(%{state: state, refused?: refused?} = assigns) do
    failed? = refused? and state != :no_answer
    assigns = assign(assigns, shows: if(failed?, do: :failed, else: state))

    ~H"""
    <button
      type="button"
      role="switch"
      aria-checked={to_string(@state == :on)}
      id={@id}
      lang={@lang}
      data-state={@shows}
      data-ring={@ring?}
      data-codes={@ring? && Buttons.codes(:push)}
      disabled={@state == :no_answer}
      class={["has-switch", @class, switch_look(@shows, @shines?)]}
      {@rest}
    >
      <span class="switch-name">
        <.tile_name name={@name} tile={@tile} />
        <span :if={@says} class="says">{@says}</span>
      </span>
      <%= case @shows do %>
        <% :no_answer -> %>
        <% :failed -> %>
          <span class="in-its-place"><.mark state={:failed} /></span>
        <% _on_or_off -> %>
          <span class="switch"><i></i></span>
      <% end %>
      <span :if={@shows == :changing} class="sr-only">One moment</span>
      <span :if={@ring?} class="ring-name">{Buttons.name(:push)}</span>
    </button>
    """
  end

  @doc "The card with a question, eg `Turn off Freezer?`, and its two answers."
  attr :to, :any, required: true, doc: "which question this is. Each answer brings it back"
  attr :text, :string, required: true
  attr :says, :string, default: nil, doc: "below the question"
  attr :answers, :any, required: true, doc: "as `OracWeb.Question.answers/2` gives them"
  attr :yes?, :any, required: true, doc: "whether the ring is on the yes, or `nil` with no ring"
  attr :alike?, :boolean, default: false, doc: "as `OracWeb.Question` has it"

  def ask(%{answers: {no, yes}, yes?: yes?} = assigns) do
    assigns = assign(assigns, answers: [{:no, no, yes? == false}, {:yes, yes, yes? == true}])

    ~H"""
    <div id="ask" role="alertdialog" aria-labelledby="ask-what" class="ask">
      <p id="ask-what">{@text} <span :if={@says}>{@says}</span></p>
      <div>
        <button
          :for={{answer, words, ring?} <- @answers}
          type="button"
          id={"ask-#{answer}"}
          phx-click="answer"
          phx-value-to={@to}
          phx-value-answer={answer}
          data-ring={ring?}
          data-codes={ring? && Buttons.codes(:push)}
          class={["tile text-paper", if(answer == :no or @alike?, do: "bg-edge", else: "bg-ink")]}
        >
          {words}<span :if={ring?} class="ring-name">{Buttons.name(:push)}</span>
        </button>
      </div>
    </div>
    """
  end

  # In a list of switches, the switch alone is yellow.
  defp switch_look(:on, false), do: look(:off, true)
  defp switch_look(state, _shines?), do: look(state, true)

  # Yellow says that something runs. A room that is off is a room at rest, so its tile has only the mark.
  defp look(:on, true), do: "light bg-yellow text-ink"
  defp look(:no_answer, _shines?), do: "dim"
  defp look(_state, _shines?), do: "bg-(--key) text-paper"

  # The mark says what the colour says, for a person who cannot tell the colours apart.
  attr :state, :atom, required: true
  attr :on, :string, default: "On"
  attr :why, :string, default: nil

  defp mark(%{state: :on} = assigns) do
    ~H"""
    <span role="img" aria-label={@on}><.icon name="tick" stroke={3.4} class="h-(--picture)" /></span>
    """
  end

  defp mark(%{state: :changing} = assigns) do
    ~H"""
    <.lamps count={1} class="*:size-(--picture) *:rounded-md" />
    """
  end

  defp mark(%{state: :no_answer} = assigns) do
    ~H"""
    <span class="sr-only">{@why || "Not answering"}</span>
    """
  end

  defp mark(%{state: :failed} = assigns) do
    ~H"""
    <span
      role="img"
      aria-label={@why || "Did not work"}
      class="block rounded-md bg-red text-paper"
    >
      <.icon name="cross" stroke={3.4} class="h-(--picture)" />
    </span>
    """
  end

  @doc "It says that something starts, or stops: one moment."
  attr :count, :integer, default: 3
  attr :class, :any, required: true

  def lamps(assigns) do
    ~H"""
    <span role="img" aria-label="One moment" class={["lamps flex *:bg-edge", @class]}>
      <span :for={_lamp <- 1..@count}></span>
    </span>
    """
  end
end
