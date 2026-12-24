defmodule OracWeb.Parts do
  @moduledoc """
  The parts that the screens are made of: the keys, the tiles, and the pictures and names on them.

  Three attributes tie a part to a hand. `assets/js/hands.js` reads them.

  - `data-key`: a key of the remote or of a device. A finger on it presses that key, and lets it go.
  - `data-codes`: the buttons that do the same as this part. It lights up when one of them is down.
  - `data-repeats`: a key that repeats while a person holds it. The page then says that it is still down.
  """

  use Phoenix.Component

  alias Orac.House.Key
  alias OracWeb.Buttons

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
    "point_up" => {24, ~s|<path d="M12 21V4M4.5 11.5L12 4l7.5 7.5"/>|},
    "sound" =>
      {24,
       ~s|<path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M16.5 9a4 4 0 0 1 0 6M19 6a8 8 0 0 1 0 12"/>|},
    "muted" => {24, ~s|<path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M17 9.5l4 5M21 9.5l-4 5"/>|},
    "play_pause" =>
      {34,
       ~s|<path d="M4 6l10 6-10 6z" fill="currentColor" stroke-width="3"/><path d="M22 6v12M30 6v12" stroke-width="4"/>|},
    "rewind" => {24, ~s|<path d="M11 6v12l-8.5-6zM21.5 6v12L13 12z" fill="currentColor"/>|},
    "fast_forward" => {24, ~s|<path d="M13 6v12l8.5-6zM2.5 6v12l8.5-6z" fill="currentColor"/>|},
    "stop" => {24, ~s|<rect x="5" y="5" width="14" height="14" rx="1.5" fill="currentColor"/>|},
    "record" => {24, ~s|<circle cx="12" cy="12" r="7.5" fill="currentColor"/>|},
    "talk" =>
      {24,
       ~s|<rect x="8.5" y="2.5" width="7" height="12" rx="3.5" fill="currentColor"/><path d="M5 11.5a7 7 0 0 0 14 0M12 18.5v3"/>|},
    "again" => {24, ~s|<path d="M4.5 4v5.5H10"/><path d="M5 9.5a8 8 0 1 1-1 5"/>|}
  }

  # What stands on a key: one of the pictures above, or a colour. Any other key shows its words.
  @key_icons %{
    up: "up",
    down: "down",
    left: "left",
    right: "right",
    volume_up: "plus",
    volume_down: "minus",
    channel_up: "plus",
    channel_down: "minus",
    play_pause: "play_pause",
    rewind: "rewind",
    fast_forward: "fast_forward",
    stop: "stop",
    record: "record"
  }

  @key_colours %{red: "bg-red", green: "bg-green", yellow: "bg-yellow", blue: "bg-blue"}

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

  def sign(assigns) do
    ~H"""
    <span class={["flex-none rounded-md", sign_look(@mark)]}>
      <.icon name={if @mark == :yes, do: "tick", else: "cross"} stroke={3.4} class="h-5" />
    </span>
    """
  end

  defp sign_look(:yes), do: "bg-yellow text-ink"
  defp sign_look(:no), do: "bg-edge text-paper"
  defp sign_look(:failed), do: "bg-red text-paper"

  @doc "The name of the button that does the same. Only a screen as large as that of the handheld shows it."
  attr :action, :any, required: true, doc: "as `OracWeb.Buttons` names it"
  attr :has, :any, default: [], doc: "as for `key/1`, or `:chat` in the chat"

  def button_name(assigns) do
    ~H"""
    <span class="button-name">{Buttons.name(@action, @has)}</span>
    """
  end

  @doc "A key of the remote or of a device. A key that does nothing now is dim, and keeps its place."
  attr :key, :atom, required: true
  attr :keys, :list, required: true, doc: "the keys that work now"
  attr :has, :list, default: [], doc: "on the page of a device, every key that the page has"
  attr :label, :string, default: nil, doc: "for a key whose words depend on the moment"
  attr :class, :any, default: nil
  slot :inner_block, doc: "for a key that shows more than its own picture or words"

  def key(assigns) do
    assigns =
      assign(assigns,
        words: Key.label(assigns.key),
        icon: @key_icons[assigns.key],
        colour: @key_colours[assigns.key]
      )

    # While a person holds a key, an iPhone can take the finger for a gesture of its own, and then the page
    # never hears it come up. `ontouchstart` stops such a gesture before it starts. It is here and not in
    # hands.js, because an iPhone does not wait for a listener that comes after its first drawing.
    ~H"""
    <button
      type="button"
      id={"key-#{@key}"}
      aria-label={@label || @words}
      data-key={@key}
      data-codes={Buttons.codes({:key, @key}, @has)}
      data-repeats={Key.repeats?(@key)}
      disabled={@key not in @keys}
      class={["key", @class]}
      ontouchstart="event.preventDefault()"
    >
      <%= cond do %>
        <% @inner_block != [] -> %>
          {render_slot(@inner_block)}
        <% @icon -> %>
          <.icon name={@icon} class="key-icon" />
        <% @colour -> %>
          <span class={["key-colour", @colour]}></span>
        <% true -> %>
          {@words}
      <% end %>
      <.button_name action={{:key, @key}} has={@has} />
    </button>
    """
  end

  @doc "One push: something that a person can do in a room, or the way to a device."
  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :turns_off?, :boolean, default: false, doc: "whether it turns a room off"
  attr :state, :atom, default: :off, doc: "as in `Orac.House.Tile`"
  attr :ring?, :boolean, required: true, doc: "whether the button A pushes this tile"
  attr :class, :string, default: nil
  attr :rest, :global, doc: "what a push does"

  def tile(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      data-state={@state}
      data-ring={@ring?}
      data-codes={@ring? && Buttons.codes(:push)}
      class={["tile", look(@state, @turns_off?), @class]}
      {@rest}
    >
      <span class="tile-text">
        <span :if={@state in [:on, :changing, :failed]} class="tile-mark">
          <.mark state={@state} />
        </span>
        {@name}
      </span>
      <span :if={@ring?} class="ring-name">{Buttons.name(:push)}</span>
    </button>
    """
  end

  # A room that is off is a room at rest, so its tile does not shine.
  defp look(:on, true), do: "bg-edge text-paper"
  defp look(:on, false), do: "light bg-yellow text-ink"
  defp look(_state, _turns_off?), do: "bg-brick text-paper"

  # The mark says what the colour says, for a person who cannot tell the colours apart.
  attr :state, :atom, required: true

  defp mark(%{state: :on} = assigns) do
    ~H"""
    <span role="img" aria-label="On"><.icon name="tick" stroke={3.4} class="h-(--picture)" /></span>
    """
  end

  defp mark(%{state: :changing} = assigns) do
    ~H"""
    <.lamps count={1} class="*:size-(--picture) *:rounded-md" />
    """
  end

  defp mark(%{state: :failed} = assigns) do
    ~H"""
    <span role="img" aria-label="Did not work" class="block rounded-md bg-red text-paper">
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
