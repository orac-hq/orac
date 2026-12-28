defmodule Orac.FilesPage.House do
  @moduledoc """
  The made-up house of this repo, as it runs with a stand-in for Home Assistant. The pictures take its rooms and its
  things from here, so each preview is what the app makes of the files today.
  """

  alias Orac.{Files, House}
  alias Orac.Files.Folder

  # Two things of the living room are on no page: the file of one says so, and the panel of the room does not name the other.
  @changes %{
    "living-room/speaker.device" =>
      "type: speaker\nentity: media_player.living_room_speaker\nshow: no\n",
    "living-room/living-room.orac" => """
    Watch TV, Watch Apple TV, Play Games, Off, Lights
    Reading Lamp, Ceiling, Christmas Tree
    TV, TV Box, Apple TV, Game Console
    """
  }

  @doc "Starts the app on a copy of the files, with no port."
  def start do
    {Orac.HomeAssistant.StandIn, _opts} = Application.fetch_env!(:orac, :home_assistant)
    folder = Path.join(System.tmp_dir!(), "orac-files-page")
    File.rm_rf!(folder)
    File.cp_r!(Application.app_dir(:orac, "priv/made-up-house"), folder)
    for {name, text} <- @changes, do: File.write!(Path.join([folder, "home", name]), text)
    Application.put_env(:orac, :files, folder)
    {:ok, _apps} = Application.ensure_all_started(:orac)
    :ok = House.subscribe()
    wait(500)
  end

  @doc "The rooms, also as they are with other files. The files stay as they were."
  def rooms, do: House.rooms()

  def rooms(files) do
    paths = for {name, text} <- files, do: {Path.join([folder(), "home", name]), text}
    before = for {path, _text} <- paths, do: {path, File.read(path)}
    for {path, text} <- paths, do: File.write!(path, text)
    look()
    rooms = House.rooms()

    for {path, was} <- before do
      case was do
        {:ok, text} -> File.write!(path, text)
        {:error, :enoent} -> File.rm!(path)
      end
    end

    look()
    rooms
  end

  @doc "The text of a file."
  def text(name), do: File.read!(Path.join([folder(), "home", name]))

  def room(rooms, name), do: Enum.find(rooms, &(&1.name == name))
  def thing(rooms, room, name), do: Enum.find(room(rooms, room).devices, &(&1.name == name))

  @doc "What the check says about this file, as `{line, text}`."
  def wrong(file, text) do
    {:ok, files} = Folder.read(folder())
    {_houses, mistakes} = Files.read(Map.put(files, "home/" <> file, text), names())
    for %{file: ^file, line: line, text: text} <- mistakes, do: {line, text}
  end

  defp folder, do: Application.fetch_env!(:orac, :files)

  # A change counts when two looks in a row see the same. The answer of the server comes after both.
  defp look do
    for _look <- 1..2, do: send(Files.Server, :look)
    _houses = Files.Server.houses()
    wait(500)
  end

  # What Home Assistant has in these pictures.
  defp names do
    %{
      "light.living_room_reading_lamp" => "Reading Lamp",
      "switch.kitchen_coffee_machine" => "Coffee Machine",
      "switch.bedroom_electric_blanket" => "Electric Blanket"
    }
  end

  defp wait(quiet) do
    receive do
      {:rooms, _rooms} -> wait(quiet)
    after
      quiet -> :ok
    end
  end
end

defmodule Orac.FilesPage.Pages do
  @moduledoc """
  The proposed page Files. The parts of the app draw it, and `new.css` has the style of the few new parts. Each message about
  a file is what the check of the app says today.
  """
  use Phoenix.Component
  import OracWeb.Panels, only: [panel: 1, rows: 1]
  import OracWeb.Parts
  import OracWeb.Screens, except: [rooms: 1, device: 1, devices: 1, settings: 1]

  alias Orac.FilesPage.House
  alias Orac.House.Tile
  alias OracWeb.Screens

  @on_no_page ["Heated Throw", "Speaker"]

  defp text(:lamp), do: "type: light\nentity: light.living_room_reading_lamp\n"
  defp text(:wrong_lamp), do: String.replace(text(:lamp), "living_room_r", "livingroom_r")
  defp text(:coffee), do: "type:switch\nentity: switch.kitchen_coffee_machine\n"
  defp text(:blanket), do: "type: blanket\nentity: switch.bedroom_electric_blanket\noff after: 90"
  defp text(:throw), do: House.text("living-room/heated-throw.device")
  defp text(:own_light), do: "On, Off\nBrightness\n"
  defp text(:group), do: "type: group\ndevices: worktop, coffee-machine\n"
  defp text(:tv), do: "On, Off, HDMI 1, [Games](HDMI 3)\nRemote\n"
  defp text(:recorder), do: "recorder:\n  exclude:\n    event_types:\n      - call_service\n"

  defp text(:room_with_it), do: House.text("living-room/living-room.orac") <> "Heated Throw\n"

  # ---- What each page has

  attr :title, :string, required: true
  attr :room, :string, default: nil, doc: "the room of the thing, below its name"
  slot :inner_block, required: true
  slot :card, doc: "a question over the lower end of the page"
  slot :keyboard, doc: "the keyboard of the phone"

  defp files_page(assigns) do
    ~H"""
    <main class={["frame", @keyboard != [] && "types"]} data-screen="files">
      <.name_key to={:rooms} label={@title}>
        <span class="device-name"><span>{@title}</span><span :if={@room} class="device-room">{@room}</span></span>
      </.name_key>
      {render_slot(@inner_block)}
      <div :if={@card != []} class="over-page">{render_slot(@card)}</div>
      <.where_to :if={@keyboard == []} />
    </main>
    {render_slot(@keyboard)}
    """
  end

  defp where_to(assigns) do
    assigns = assign(assigns, rooms: House.rooms())

    ~H"""
    <.pages page={:settings} rooms={@rooms} room={hd(@rooms)} screen={:rooms} />
    """
  end

  attr :only, :list, default: nil, doc: "the names of the rooms to show, or `nil` for all"

  # Each room with a tile for each of its things. A room with nothing in it is a small name at the end, as on the page Rooms.
  defp house(assigns) do
    rooms = Enum.filter(House.rooms(), &(assigns.only == nil or &1.name in assigns.only))
    {empty, full} = Enum.split_with(rooms, &(names(&1) == []))
    assigns = assign(assigns, rooms: full, empty: empty)

    ~H"""
    <.row :for={room <- @rooms} room={room.name} names={names(room)} />
    <div :if={@empty != []} class="empty-rooms">
      <button :for={room <- @empty} type="button" class="room-key bg-brick/25 text-quiet">{room.name}</button>
    </div>
    """
  end

  defp names(room) do
    activities = for %Tile{turns_off?: false, name: name} <- room.tiles, do: name
    devices = for %{id: id, name: name} <- room.devices, id != room.lights, do: name
    hidden = if room.name == "Living Room", do: @on_no_page -- devices, else: []
    activities ++ devices ++ hidden
  end

  attr :room, :string, required: true
  attr :names, :list, required: true

  defp row(assigns) do
    assigns =
      assign(assigns, on_no_page: if(assigns.room == "Living Room", do: @on_no_page, else: []))

    ~H"""
    <section class="row">
      <button type="button" class="room-key bg-brick/60"><span class="line-clamp-2">{@room}</span></button>
      <div class="tiles">
        <.tile
          :for={name <- @names}
          id={name}
          name={name}
          ring?={false}
          class={if name in @on_no_page, do: "is-hidden"}
        />
      </div>
    </section>
    """
  end

  attr :text, :string, required: true
  attr :wrong, :list, default: []
  attr :new, :integer, default: nil, doc: "a line that Orac has written"
  attr :numbers?, :boolean, default: true
  attr :cursor?, :boolean, default: false

  defp lines(assigns) do
    lines = assigns.text |> String.trim_trailing() |> String.split("\n")
    lines = if assigns.numbers? and not assigns.cursor?, do: lines ++ [""], else: lines
    assigns = assign(assigns, lines: Enum.with_index(lines, 1), last: length(lines))

    ~H"""
    <div class={["text-lines", not @numbers? && "no-numbers"]}>
      <div
        :for={{line, number} <- @lines}
        class={["text-line", number in @wrong && "wrong", number == @new && "new"]}
      >
        <i :if={@numbers?}>{number}</i><code>{line}<b
          :if={@cursor? and number == @last}
          class="cursor"
        ></b></code>
      </div>
    </div>
    """
  end

  defp cross(assigns) do
    ~H"""
    <span class="cross"><.icon name="cross" stroke={3.4} class="h-(--picture)" /></span>
    """
  end

  defp arrow(assigns) do
    ~H"""
    <span class="to-it"><.icon name="more" class="h-6" /></span>
    """
  end

  attr :question, :string, required: true
  attr :says, :string, default: nil
  attr :answers, :list, required: true
  attr :deletes?, :boolean, default: false, doc: "whether the last answer deletes something"

  defp asks(assigns) do
    ~H"""
    <div class="ask">
      <p>{@question}<span :if={@says}>{@says}</span></p>
      <div>
        <button type="button" class="tile bg-edge text-paper">{hd(@answers)}</button>
        <button
          type="button"
          class={["tile text-paper", if(@deletes?, do: "bg-ink", else: "bg-edge")]}
        >{List.last(@answers)}</button>
      </div>
    </div>
    """
  end

  # ---- The way in: the settings, for an administrator

  @doc "The page of the rooms, as the app draws it today. The mark on the way to the settings is new."
  def way_in(assigns) do
    assigns = assign(assigns, rooms: House.rooms())

    ~H"""
    <main class="frame" data-screen="rooms">
      <Screens.rooms
        house="Home"
        rooms={@rooms}
        shown={@rooms}
        room={House.room(@rooms, "Living Room")}
        silent={[]}
        ring={nil}
        refused={nil}
      />
      <.pages page={:rooms} rooms={@rooms} room={hd(@rooms)} screen={:rooms} />
    </main>
    """
    |> with_part(~s|aria-label="Settings"|, ">", ~H|<.cross />|)
  end

  @doc "The settings, as the app draws them today. What stands above the rooms is new there."
  def settings(assigns) do
    assigns = assign(assigns, rooms: House.rooms(), moving: nil)

    ~H"""
    <main class="frame" data-screen="settings">
      <Screens.settings rooms={@rooms} hidden={[]} order={[]} moving={@moving} ring={nil} />
      <.pages page={:settings} rooms={@rooms} room={hd(@rooms)} screen={:rooms} />
    </main>
    """
    |> with_part(~s|class="settings"|, ">", ~H"""
    <button type="button" class="setting files-key bg-(--key) text-paper"><span>Files</span><.cross /><.arrow /></button>
    <.switch id="let-in" name="Let phones and tablets in" state={:on} ring?={false} class="setting" />
    <a class="address">http://homeassistant.local:4650</a>
    """)
  end

  # Puts a new part into a page of the app, behind the first `till` that comes after `from`.
  defp with_part(page, from, till, part) do
    [before, rest] = page |> html_of() |> String.split(from, parts: 2)
    [tag, rest] = String.split(rest, till, parts: 2)
    Phoenix.HTML.raw([before, from, tag, till, html_of(part), rest])
  end

  # ---- All files

  attr :file, :string, required: true
  attr :text, :atom, required: true
  attr :name, :string, required: true
  attr :room, :string, required: true

  defp wrong_file(assigns) do
    [{_line, says} | _others] = House.wrong(assigns.file, text(assigns.text))
    assigns = assign(assigns, says: says)

    ~H"""
    <button type="button" class="card-file">
      <.cross /><span class="whose">{@name}<span>{@room}</span></span><.arrow />
      <span class="says-what">{@says}</span>
    </button>
    """
  end

  def all_files(assigns), do: assigns |> assign(two?: false) |> files()
  def with_two_mistakes(assigns), do: assigns |> assign(two?: true) |> files()

  defp files(assigns) do
    ~H"""
    <.files_page title="Files">
      <section class="rows">
        <div class="cards">
          <.wrong_file
            file="living-room/reading-lamp.device"
            text={:wrong_lamp}
            name="Reading Lamp"
            room="Living Room"
          />
          <.wrong_file
            :if={@two?}
            file="kitchen/coffee-machine.device"
            text={:coffee}
            name="Coffee Machine"
            room="Kitchen"
          />
        </div>
        <.house />
      </section>
    </.files_page>
    """
  end

  attr :question, :string, required: true
  attr :ours, :string, required: true
  attr :theirs, :string, required: true

  defp difference(assigns) do
    ~H"""
    <div class="card-file">
      <p class="whose">{@question}</p>
      <div class="answers">
        <button type="button" class="tile bg-edge text-paper">{@ours}<small>Orac</small></button>
        <button type="button" class="tile bg-edge text-paper">{@theirs}<small>Home Assistant</small></button>
      </div>
    </div>
    """
  end

  def end_of_files(assigns) do
    ~H"""
    <.files_page title="Files">
      <section class="rows at-the-end">
        <.house only={["Guest Room", "Loft", "Stairs", "Garage"]} />
        <.row room="Types" names={["light"]} />
        <div class="cards">
          <.difference question="Where is Bedside Lamp?" ours="Bedroom" theirs="Loft" />
          <div class="card-file">
            <p class="says-what">
              Home Assistant keeps what you type on a TV for 10 days. These lines in its configuration.yaml stop that after a restart:
            </p>
            <.lines text={text(:recorder)} numbers?={false} />
            <div class="answers">
              <button type="button" class="tile bg-edge text-paper">Copy</button>
              <button type="button" class="tile bg-edge text-paper">Done</button>
            </div>
          </div>
        </div>
      </section>
    </.files_page>
    """
  end

  # ---- The files of one thing

  attr :title, :string, required: true
  attr :room, :string, default: nil
  attr :files, :list, required: true, doc: "the names of its files"
  attr :open, :string, default: nil, doc: "which of two files is open"
  attr :make?, :boolean, default: false, doc: "whether there is no own panel yet"
  attr :text, :string, required: true
  attr :wrong, :list, default: []
  attr :new, :integer, default: nil
  attr :fix?, :boolean, default: false, doc: "whether Orac knows the right line"
  attr :nowhere?, :boolean, default: false, doc: "whether it is on no page"
  attr :changed?, :boolean, default: false
  attr :cursor?, :boolean, default: false
  slot :preview, doc: "what the files make"
  slot :last
  slot :card
  slot :keyboard

  defp one(assigns) do
    ~H"""
    <.files_page title={@title} room={@room}>
      <section class="file">
        <div class="file-text">
          <div class="file-names">
            <span :if={not match?([_, _ | _], @files)} class="only-name">{hd(@files)}</span>
            <button
              :for={file <- @files}
              :if={match?([_, _ | _], @files)}
              type="button"
              class={["file-name", file == @open && "light"]}
            >{file}</button>
            <button :if={@make?} type="button" class="file-name">Change the panel</button>
          </div>
          <.lines
            text={@text}
            wrong={for {line, _says} <- @wrong, do: line}
            new={@new}
            cursor?={@cursor?}
          />
          <div :for={{line, says} <- @wrong} class="card-file">
            <.cross /><span class="says-what"><b>Line {line}:</b> {says}</span>
            <div :if={@fix?} class="answers one">
              <button type="button" class="tile bg-edge text-paper">Fix it</button>
            </div>
          </div>
          <div :if={@nowhere?} class="card-file">
            <span class="says-what alone">{@title} is on no page.</span>
            <div class="answers one">
              <button type="button" class="tile bg-edge text-paper">Show it</button>
            </div>
          </div>
          <div class="file-keys">
            <button type="button" class="tile bg-(--key) text-paper">Delete</button>
            <button
              type="button"
              disabled={not @changed?}
              class={["tile", if(@changed?, do: "light bg-yellow text-ink", else: "dim")]}
            >Save</button>
          </div>
        </div>
        <div :if={@preview != []} class="preview">{render_slot(@preview)}</div>
        {render_slot(@last)}
      </section>
      <:card :if={@card != []}>{render_slot(@card)}</:card>
      <:keyboard :if={@keyboard != []}>{render_slot(@keyboard)}</:keyboard>
    </.files_page>
    """
  end

  def wrong_line(assigns) do
    file = "living-room/reading-lamp.device"
    assigns = assign(assigns, wrong: House.wrong(file, text(:wrong_lamp)))

    ~H"""
    <.one
      title="Reading Lamp"
      room="Living Room"
      files={["reading-lamp.device"]}
      make?
      text={text(:wrong_lamp)}
      wrong={@wrong}
      fix?
    />
    """
  end

  def right_again(assigns) do
    ~H"""
    <.one
      title="Reading Lamp"
      room="Living Room"
      files={["reading-lamp.device"]}
      make?
      text={text(:lamp)}
      new={2}
      changed?
    >
      <:preview><.of thing={lamp()} /></:preview>
    </.one>
    """
  end

  def typing(assigns) do
    file = "bedroom/electric-blanket.device"
    assigns = assign(assigns, wrong: House.wrong(file, text(:blanket)))

    ~H"""
    <.one
      title="Electric Blanket"
      room="Bedroom"
      files={["electric-blanket.device"]}
      text={text(:blanket)}
      wrong={@wrong}
      changed?
      cursor?
    >
      <:keyboard><Orac.Keyboard.keyboard /></:keyboard>
    </.one>
    """
  end

  def which_panel(assigns) do
    ~H"""
    <.one
      title="Reading Lamp"
      room="Living Room"
      files={["reading-lamp.device"]}
      make?
      text={text(:lamp)}
    >
      <:preview><.of thing={lamp()} /></:preview>
      <:card><.asks question="Change which panel?" answers={["This one", "Every light"]} /></:card>
    </.one>
    """
  end

  def own_panel(assigns) do
    ~H"""
    <.one
      title="Reading Lamp"
      room="Living Room"
      files={["reading-lamp.device", "reading-lamp.orac"]}
      open="reading-lamp.orac"
      text={text(:own_light)}
      changed?
    >
      <:preview>
        <.of thing={lamp(House.rooms(%{"living-room/reading-lamp.orac" => text(:own_light)}))} />
      </:preview>
    </.one>
    """
  end

  def tv_panel(assigns) do
    ~H"""
    <.one
      title="TV"
      room="Living Room"
      files={["tv.device", "tv.orac"]}
      open="tv.orac"
      text={text(:tv)}
      changed?
    >
      <:preview>
        <.of thing={
          House.thing(House.rooms(%{"living-room/tv.orac" => text(:tv)}), "Living Room", "TV")
        } />
      </:preview>
    </.one>
    """
  end

  def delete(assigns) do
    ~H"""
    <.one
      title="Reading Lamp"
      room="Living Room"
      files={["reading-lamp.device"]}
      make?
      text={text(:lamp)}
    >
      <:preview><.of thing={lamp()} /></:preview>
      <:card>
        <.asks
          question="Delete reading-lamp.device?"
          says="Orac then makes a new one."
          answers={["No, keep it", "Yes, delete it"]}
          deletes?
        />
      </:card>
    </.one>
    """
  end

  def on_no_page(assigns) do
    ~H"""
    <.one
      title="Heated Throw"
      room="Living Room"
      files={["heated-throw.device"]}
      text={text(:throw)}
      nowhere?
    >
      <:preview>
        <div class="its-tile">
          <.switch id="throw" name="Heated Throw" state={:off} shines? ring?={false} class="tile" />
        </div>
      </:preview>
    </.one>
    """
  end

  # The lamp is on, so its panel shows what it can.
  defp lamp(rooms \\ House.rooms()) do
    lamp = House.thing(rooms, "Living Room", "Reading Lamp")
    %{lamp | state: :on, keys: lamp.has, levels: %{brightness: 60}, chosen: [:colour_warm]}
  end

  # ---- The files of a room

  def of_a_room(assigns) do
    rooms = House.rooms(%{"living-room/living-room.orac" => text(:room_with_it)})
    assigns = assign(assigns, rooms: rooms, room: House.room(rooms, "Living Room"))

    ~H"""
    <.one
      title="Living Room"
      files={["living-room.orac"]}
      text={text(:room_with_it)}
      new={4}
      changed?
    >
      <:preview>
        <div class="its-pages">
          <Screens.rooms
            house=""
            rooms={@rooms}
            shown={[@room]}
            room={hd(@rooms)}
            silent={[]}
            ring={nil}
            refused={nil}
          />
          <Screens.devices
            rooms={@rooms}
            room={@room}
            silent={[]}
            ring={nil}
            refused={nil}
            buttons={[]}
          />
        </div>
      </:preview>
      <:last>
        <div class="new-files">
          <button
            :for={what <- ["New group", "New activity"]}
            type="button"
            class="tile bg-(--key) text-paper"
          >{what}</button>
        </div>
      </:last>
    </.one>
    """
  end

  def new_group(assigns) do
    rooms = House.rooms(%{"kitchen/morning.device" => text(:group)})
    group = House.thing(rooms, "Kitchen", "Morning")
    assigns = assign(assigns, group: group, rooms: rooms)

    ~H"""
    <.files_page title="New group" room="Kitchen">
      <section class="file">
        <div class="file-text">
          <div class="its-name">Morning</div>
          <.lines text={text(:group)} />
          <div class="file-keys">
            <span></span>
            <button type="button" class="tile light bg-yellow text-ink">Save</button>
          </div>
        </div>
        <div class="preview"><.of thing={%{@group | keys: @group.has}} /></div>
      </section>
    </.files_page>
    """
  end

  # ---- What the files make

  attr :thing, :any, required: true

  defp of(assigns) do
    levels = Map.new(assigns.thing.levels, fn {block, level} -> {block, %{level: level}} end)
    levels = Map.put(levels, :volume, assigns.thing.volume)
    assigns = assign(assigns, levels: levels, rooms: House.rooms())

    ~H"""
    <.panel rows={rows(@thing.panel)} thing={@thing} buttons={[]} levels={@levels}>
      <:tiles :let={parts}>
        <div :for={{:tile, id, _word} <- parts} class="thing">
          <.switch id={id} name={name_of(@rooms, id)} state={:off} shines? ring?={false} class="tile" />
        </div>
      </:tiles>
    </.panel>
    """
  end

  defp name_of(rooms, id),
    do:
      Enum.find_value(rooms, fn room ->
        Enum.find_value(room.devices, &(&1.id == id && &1.name))
      end)

  @doc "One of the pages, by the name of its function."
  def html(page), do: __MODULE__ |> apply(page, [%{__changed__: nil}]) |> html_of()

  defp html_of(part), do: part |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
end
