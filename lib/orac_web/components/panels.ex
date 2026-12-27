defmodule OracWeb.Panels do
  @moduledoc """
  The keys of a device or an activity, in the rows of its panel.

  `Orac.House.Panel` says what is there, and in which order. This module says how each part looks, and
  assets/css/app.css how much room it gets. A row is a row on a wide screen. On an upright one, eg a phone, its parts
  stand below each other. The remote, the keys for what plays and the tiles always have the whole width.
  """

  use OracWeb, :html

  import OracWeb.Parts

  alias Orac.House.{Device, Key, Panel, Room}

  # What stands on a key of a block: a picture, or a bar of its colour. Any other key shows its word.
  @pictures %{
    up: "up",
    down: "down",
    left: "left",
    right: "right",
    volume_up: "plus",
    volume_down: "minus",
    channel_up: "plus",
    channel_down: "minus",
    play_pause: "play_pause",
    play: "play",
    pause: "pause",
    rewind: "rewind",
    fast_forward: "fast_forward",
    skip_back: "skip_back",
    skip_forward: "skip_forward",
    stop: "stop",
    record: "record",
    brightness_up: "plus",
    brightness_down: "minus",
    speed_up: "plus",
    speed_down: "minus",
    temperature_up: "plus",
    temperature_down: "minus",
    position_up: "up",
    position_down: "down"
  }

  @plays ~w(skip_back rewind play_pause play pause fast_forward skip_forward stop record)a

  @bars %{red: "bg-red", green: "bg-green", yellow: "bg-yellow", blue: "bg-blue"}

  # Every level looks the same: a key for more, a key for less, and between them the picture of what it is the level of.
  # That picture is a key too, if the thing has the key that stands there. The position has a key there at all times.
  @levels %{
    volume: {"Volume", [:volume_up, :mute, :volume_down], "sound"},
    brightness: {"Brightness", [:brightness_up, :power, :brightness_down], "bulb"},
    speed: {"Speed", [:speed_up, :power, :speed_down], "fan"},
    temperature: {"Temperature", [:temperature_up, nil, :temperature_down], "thermometer"},
    position: {"Position", [:position_up, :position_stop, :position_down], nil}
  }

  @arrows ~w(back up home left ok right menu down info)a
  @numbers ~w(digit_1 digit_2 digit_3 red digit_4 digit_5 digit_6 green
              digit_7 digit_8 digit_9 yellow list digit_0 exit blue)a

  @no_keys %{panel: %Panel{rows: []}, has: [], keys: [], words: %{}}
  @nothing_runs %{@no_keys | panel: %Panel{rows: [[{:block, :remote}]]}}

  @typedoc """
  What has a panel: an `Orac.House.Device`, an `Orac.House.Remote`, or a room in which nothing runs. That one has a remote
  with no key that works.
  """
  @type thing :: %{
          panel: Panel.t(),
          has: [Key.t() | String.t()],
          keys: [Key.t() | String.t()],
          words: %{optional(Key.t()) => String.t()}
        }

  @typedoc "Each part with its place, eg `\"2-1\"`. A key can be on a panel twice, and each one has an id of its own."
  @type rows :: [[{Panel.part(), place :: String.t()}]]

  @doc "What the home page of a room shows."
  @spec of_room(Room.t()) :: thing()
  def of_room(%Room{remote: nil}), do: @nothing_runs
  def of_room(%Room{remote: remote}), do: remote

  @doc """
  What the page of the devices of a room has as keys: the two for the brightness of all its lights together. `lights` is
  that device, or `nil`.
  """
  @spec of_lights(Device.t() | nil) :: thing()
  def of_lights(nil), do: @no_keys

  def of_lights(%Device{has: has} = lights) do
    keys = for key <- [:brightness_down, :brightness_up], key in has, do: {:key, key, nil}
    %{lights | panel: %Panel{rows: [keys]}}
  end

  @doc "What each level of a device is at, for `panel/1`."
  @spec levels(Device.t()) :: %{Panel.block() => %{level: 0..100}}
  def levels(%Device{levels: levels, volume: volume}) do
    levels = Map.new(levels, fn {block, level} -> {block, %{level: level}} end)
    Map.put(levels, :volume, volume)
  end

  @doc "The rows of a panel, for `panel/1`."
  @spec rows(Panel.t()) :: rows()
  def rows(%Panel{rows: rows}) do
    for {row, y} <- Enum.with_index(rows, 1),
        do: for({part, x} <- Enum.with_index(row, 1), do: {part, "#{y}-#{x}"})
  end

  @doc """
  The same, without the keys that go beside the name of a device, for `keys/1`. These are the first row, if it has only
  keys and a block comes after it.
  """
  @spec split(Panel.t()) :: {top :: [{Panel.part(), String.t()}], rows()}
  def split(panel) do
    with [first | others] <- rows(panel),
         [:keys] <- first |> kinds() |> Enum.uniq(),
         true <- others |> Enum.concat() |> Enum.any?(&match?({{:block, _block}, _place}, &1)) do
      {first, others}
    else
      _no_such_row -> {[], rows(panel)}
    end
  end

  @doc """
  Whether this is the panel of a group: tiles that the arrows of the handheld go to. A remote needs the arrows for itself.
  """
  @spec group?(Panel.t()) :: boolean()
  def group?(%Panel{rows: rows}) do
    parts = List.flatten(rows)
    Enum.any?(parts, &match?({:tile, _id, _word}, &1)) and {:block, :remote} not in parts
  end

  @doc "The keys, tiles and blocks of these rows."
  attr :rows, :list, required: true, doc: "as `rows/1` or `split/1` gives them"
  attr :thing, :map, required: true, doc: "what the keys belong to"
  attr :buttons, :list, required: true, doc: "as `OracWeb.Buttons.of_panel/3` gives them"

  attr :levels, :map,
    required: true,
    doc: "what each level is at, as far as anybody knows, by its block"

  slot :instead_of_numbers, doc: "on the remote"
  slot :tiles, doc: "draws the tiles of a row, from their parts"
  slot :inner_block, doc: "what stands over the keys"

  def panel(assigns) do
    ~H"""
    <section id="panel" class="panel">
      <div :for={row <- bands(@rows)} class="panel-row">
        <.band
          :for={{kind, parts} <- row}
          kind={kind}
          parts={parts}
          thing={@thing}
          buttons={@buttons}
          levels={@levels}
          instead_of_numbers={@instead_of_numbers}
          tiles={@tiles}
        />
      </div>
      <%!-- It comes last. When it comes or goes, the browser then leaves the keys as they are, also a key
            under a finger. --%>
      {render_slot(@inner_block)}
    </section>
    """
  end

  @doc "All lights of a room together: less, their switch, and more. Without a level, only the switch."
  attr :thing, :map, required: true, doc: "as `of_lights/1` gives it"
  attr :buttons, :list, required: true
  slot :inner_block, required: true, doc: "the switch"

  def lights(assigns) do
    assigns =
      assign(assigns, dim?: :brightness_up in assigns.thing.has, here: here(assigns, "lights"))

    ~H"""
    <div class="together">
      <.key :if={@dim?} key={:brightness_down} {@here} />
      {render_slot(@inner_block)}
      <.key :if={@dim?} key={:brightness_up} {@here} />
    </div>
    """
  end

  # The parts of a row that belong together, eg some keys. What needs the whole width has a row of its own.
  defp bands(rows) do
    plays? = plays?(rows)

    for row <- rows, parts <- row |> kinds(plays?) |> Enum.zip(row) |> Enum.chunk_by(&wide/1) do
      for band <- Enum.chunk_by(parts, fn {kind, _part} -> kind end) do
        {[kind | _same], parts} = Enum.unzip(band)
        {kind, parts}
      end
    end
  end

  defp wide({kind, _part}), do: kind in [:remote, :plays, :tiles] && kind

  # A thing with a volume and no remote, eg a speaker. Its keys for what plays look as they do on a remote, but a word of a
  # person's own stays. Anything else with such a key shows the word, eg the Pause of a vacuum cleaner.
  defp plays?(rows) do
    parts = for {part, _place} <- List.flatten(rows), do: part
    {:block, :volume} in parts and {:block, :remote} not in parts
  end

  # A word that nobody knows looks like what stands beside it.
  defp kinds(row, plays? \\ false) do
    kinds =
      for {part, _place} <- row, do: if(plays? and plays(part), do: :plays, else: kind(part))

    unknown = if :tiles in kinds, do: :tiles, else: :keys
    for kind <- kinds, do: kind || unknown
  end

  defp plays({:key, key, word}), do: key in @plays and word == Key.label(key)
  defp plays(_no_key), do: false

  defp kind({:block, block}) when block in [:remote, :colours], do: block
  defp kind({:block, _level}), do: :levels
  defp kind({:tile, _id, _word}), do: :tiles
  defp kind({:key, _key, _word}), do: :keys
  defp kind({:unknown, _word}), do: nil

  attr :kind, :atom, required: true
  attr :parts, :list, required: true
  attr :thing, :map, required: true
  attr :buttons, :list, required: true
  attr :levels, :map, required: true
  attr :instead_of_numbers, :list, required: true
  attr :tiles, :list, required: true

  defp band(%{kind: :remote, parts: [{_remote, place}]} = assigns) do
    assigns = assign(assigns, here: here(assigns, place), has: assigns.thing.has)

    ~H"""
    <div class="remote">
      <div class="hand">
        <.level block={:volume} level={@levels[:volume]} here={@here} />
        <div class="arrows">
          <.key :for={key <- arrows()} key={key} {@here} />
        </div>
        <div role="group" aria-label="Channels" class="rocker">
          <.key key={:channel_up} {@here} />
          <.key key={:guide} {@here}>
            <span class="caption">CH</span>{@thing.words[:guide] || Key.label(:guide)}
          </.key>
          <.key key={:channel_down} {@here} />
        </div>
        <.key :for={key <- tape(@has)} key={key} {@here} />
      </div>
      {render_slot(@instead_of_numbers)}
      <div :if={@instead_of_numbers == []} class="pad">
        <.key :for={key <- numbers()} key={key} {@here} />
      </div>
    </div>
    """
  end

  defp band(%{kind: :levels} = assigns) do
    ~H"""
    <div class="levels">
      <.level
        :for={{{:block, block}, place} <- @parts}
        block={block}
        level={@levels[block]}
        here={here(assigns, place)}
      />
    </div>
    """
  end

  defp band(%{kind: :colours, parts: [{_colours, place}]} = assigns) do
    assigns = assign(assigns, here: here(assigns, place), has: assigns.thing.has)

    ~H"""
    <div role="group" aria-label="Colours" class="colours">
      <.key :for={key <- Panel.keys(:colours, @has)} key={key} {@here} />
    </div>
    """
  end

  defp band(%{kind: :plays} = assigns) do
    ~H"""
    <div class="plays">
      <.key :for={{{:key, key, _word}, place} <- @parts} key={key} {here(assigns, place)} />
    </div>
    """
  end

  defp band(%{kind: :keys} = assigns) do
    ~H"""
    <div class="keys" style={beside(length(@parts))}>
      <.keys parts={@parts} thing={@thing} buttons={@buttons} />
    </div>
    """
  end

  defp band(%{kind: :tiles} = assigns) do
    ~H"""
    <div class="things">{render_slot(@tiles, for({part, _place} <- @parts, do: part))}</div>
    """
  end

  defp arrows, do: @arrows
  defp numbers, do: @numbers

  defp tape(has) do
    play = Enum.find([:play_pause, :play, :pause], &(&1 in Panel.keys(:remote, has)))
    [:rewind, play, :fast_forward, :stop, :record]
  end

  # How many keys stand beside each other when they fill their place, and in how many rows: few on a phone and beside a
  # block, and else many.
  defp beside(count) do
    {few, many} =
      cond do
        count <= 4 -> {1, count}
        count <= 12 -> {2, 4}
        true -> {3, 5}
      end

    "--few: #{few}; --few-rows: #{ceil(count / few)}; --many: #{many}; --many-rows: #{ceil(count / many)}"
  end

  defp here(assigns, place), do: %{place: place, thing: assigns.thing, buttons: assigns.buttons}

  attr :block, :atom, required: true
  attr :level, :map, required: true, doc: "as `Orac.House.Room` has its volume, or `nil`"
  attr :here, :map, required: true

  # An Apple TV makes its television louder and quieter, and it cannot mute it. There the middle is no key. It
  # says what the two keys beside it are for, as on a classic remote.
  #
  # The middle is yellow while the sound is muted, or while the light is on. Its name says what a press does now.
  defp level(assigns) do
    {name, [more, middle, less], picture} = Map.fetch!(@levels, assigns.block)
    %{has: has} = thing = assigns.here.thing
    muted? = match?(%{muted?: true}, assigns.level)
    on? = middle == :power and thing.state == :on

    assigns =
      assign(assigns,
        name: name,
        more: more,
        middle: if(picture == nil or middle in has or more not in has, do: middle),
        less: less,
        picture: if(muted?, do: "muted", else: picture),
        shines?: muted? or on?,
        label:
          cond do
            muted? -> "Sound on"
            middle != :power -> nil
            Key.way(:power, thing) == :off -> "Turn off"
            true -> "Turn on"
          end
      )

    ~H"""
    <div role="group" aria-label={@name} class="rocker">
      <.key key={@more} {@here} />
      <%= cond do %>
        <% @middle == nil -> %>
          <p class="rocker-name"><.now picture={@picture} level={@level} /></p>
        <% @picture == nil -> %>
          <.key key={@middle} {@here} />
        <% true -> %>
          <.key
            key={@middle}
            label={@label}
            class={@shines? && "light is-on"}
            {@here}
          >
            <.now picture={@picture} level={@level} />
          </.key>
      <% end %>
      <.key key={@less} {@here} />
    </div>
    """
  end

  attr :picture, :string, required: true
  attr :level, :map, required: true

  defp now(assigns) do
    ~H"""
    <span class="level">
      <.icon name={@picture} class="h-[1lh]" />
      <span :if={@level}>{@level.level}</span>
    </span>
    """
  end

  @doc "Keys with no block round them. Each shows its word. A word that nobody knows is a key that does nothing."
  attr :parts, :list, required: true
  attr :thing, :map, required: true
  attr :buttons, :list, required: true

  def keys(assigns) do
    ~H"""
    <%= for {part, place} <- @parts do %>
      <%= case part do %>
        <% {:key, key, word} -> %>
          <.key key={key} word={word} {here(assigns, place)} />
        <% {:unknown, word} -> %>
          <button type="button" class="key" disabled>{word}</button>
      <% end %>
    <% end %>
    """
  end

  attr :key, :any, required: true, doc: "as `Orac.House.Panel` has it"
  attr :word, :string, default: nil, doc: "for a key that shows its word, and no picture"
  attr :label, :any, default: nil, doc: "for a key whose words depend on the moment"
  attr :class, :any, default: nil
  attr :place, :string, required: true
  attr :thing, :map, required: true
  attr :buttons, :list, required: true
  slot :inner_block, doc: "for a key that shows more than its own picture or word"

  # A key that does nothing now is dim, and keeps its place.
  defp key(assigns) do
    %{key: key, thing: thing, place: place} = assigns
    word = assigns.word || thing.words[key]
    bar = @bars[key]

    assigns =
      assign(assigns,
        id: if(assigns.word, do: "key-#{place}", else: "key-#{place}-#{key}"),
        works?: key in thing.keys,
        label: assigns.label || word || Key.label(key),
        word: if(bar == nil or word != Key.label(key), do: word),
        picture: @pictures[key],
        bar: bar,
        light?: Panel.keys(:colours, [key]) == [key],
        chosen?: chosen?(thing, key)
      )

    # While a person holds a key, an iPhone can take the finger for a gesture of its own, and then the page
    # never hears it come up. `ontouchstart` stops such a gesture before it starts. It is here and not in
    # hands.js, because an iPhone does not wait for a listener that comes after its first drawing.
    ~H"""
    <button
      type="button"
      id={@id}
      aria-label={@label}
      data-key={@key}
      data-codes={Buttons.codes({:key, @key}, @buttons)}
      data-repeats={Key.repeats?(@key)}
      disabled={not @works?}
      aria-pressed={@chosen? && "true"}
      class={["key", @light? && "light", @chosen? && "chosen", @class]}
      ontouchstart="event.preventDefault()"
    >
      <span :if={@bar} class={["key-colour", @bar]}></span>
      <%= cond do %>
        <% @inner_block != [] -> %>
          {render_slot(@inner_block)}
        <% @word -> %>
          {@word}
        <% @picture -> %>
          <.icon name={@picture} class="key-icon" />
        <% @bar -> %>
        <% true -> %>
          {@label}
      <% end %>
      <.button_name action={{:key, @key}} buttons={@buttons} />
    </button>
    """
  end

  # A light says which of its colours it has now. A remote says nothing like that.
  defp chosen?(%{chosen: chosen}, key), do: key in chosen
  defp chosen?(_remote, _key), do: false
end
