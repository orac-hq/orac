defmodule Orac.DesignSystem.House do
  @moduledoc """
  The made-up house of this repo, as it runs with a stand-in for Home Assistant, and the pages that the app makes of it.
  """

  import Phoenix.ConnTest

  alias Orac.HomeAssistant.StandIn
  alias Orac.House
  alias OracWeb.Tiles

  @endpoint OracWeb.Endpoint

  # What is on in the pictures, and the lamp that has no power.
  @on ~w(living-room/watch-tv living-room/reading-lamp bedroom/electric-blanket)
  @no_power "light.living_room_ceiling"

  @doc "Starts the app on a copy of the files, with no port. A device of the stand-in needs no time here."
  def start do
    folder = Path.join(System.tmp_dir!(), "orac-design-system")
    File.rm_rf!(folder)
    File.cp_r!(Application.app_dir(:orac, "priv/made-up-house"), folder)
    Application.put_env(:orac, :files, folder)
    no_time = [start_time: 0, wake_time: 0, light_time: 0]
    Application.put_env(:orac, :home_assistant, {StandIn, no_time})
    {:ok, _apps} = Application.ensure_all_started(:orac)
    :ok = House.subscribe()
    wait()

    for id <- @on, do: :ok = House.push(Path.dirname("home/" <> id), "home/" <> id)
    :ok = StandIn.cut_power(@no_power)
    wait()
  end

  @doc "What the app sends for this address, and the classes of the `<body>` round it."
  def page(address) do
    html = %{build_conn() | host: "localhost"} |> get(address) |> html_response(200)
    [body] = Regex.run(~r/<body[^>]* class="([^"]*)"/, html, capture: :all_but_first)
    [main] = Regex.run(~r/<main.*<\/main>/s, html)
    {clean(main), body}
  end

  @doc """
  A page without what only its live link needs, and without the words that the made-up house has on each page.

  Its time is always the same one. So the file changes only when the look does.
  """
  def clean(html) do
    html
    |> String.replace(~r/(?<=On until )\d\d:\d\d/, "22:30")
    |> String.replace(~r/<!--.*?-->/s, "")
    |> String.replace(~r/<p[^>]* id="made-up".*?<\/p>/s, "")
    |> String.replace(
      ~r/ (ontouchstart|data-(codes|repeats|names|room)|(data-)?phx-[\w-]+)(="[^"]*")?(?=[ >])/,
      ""
    )
    |> String.replace(~r/\n\s*\n+/, "\n")
  end

  @doc "A room of the house, by its name."
  def room(name), do: Enum.find(House.rooms(), &(&1.name == name))

  @doc "The tile of a thing, as the page of its room has it."
  def tile(id) do
    rooms = House.rooms()
    room = Enum.find(rooms, &(&1.id == Path.dirname("home/" <> id)))
    Tiles.items(rooms, room, [{:tile, "home/" <> id, nil}])
  end

  # Until nothing has changed for half a second.
  defp wait do
    receive do
      {:rooms, _rooms} -> wait()
    after
      500 -> :ok
    end
  end
end

defmodule Orac.DesignSystem.Page do
  @moduledoc """
  The page of the design system, as one file that needs nothing beside it.

  The app draws each part and each page on it, with its own style sheet. The words about the colours come from the README beside
  the page, and their values from the style sheet.
  """
  use OracWeb, :html

  import OracWeb.Parts

  alias Orac.{Chat, Editor}
  alias Orac.DesignSystem.House
  alias OracWeb.{FileOwner, FileScreens, Language, NewFile, OpenFile, Panels, Question, Screens}

  @root Path.expand("../../..", __DIR__)

  # The screens that the pictures show, in the px of a browser.
  @screens [phone: {390, 760}, wide: {1280, 800}, handheld: {640, 480}]

  @pages [
    rooms: "The rooms",
    remote: "A remote",
    list: "The list of the rooms",
    devices: "The devices of a room",
    device: "One device",
    chat: "The chat",
    settings: "The settings",
    info: "The version",
    files: "The files",
    file: "One file"
  ]

  @states [
    off: "Off",
    on: "On",
    changing: "It starts",
    no_answer: "It does not answer",
    failed: "The last push did nothing"
  ]

  # An example of each kind of words, what it is, and where the app has it: on which page, and in which part.
  @type_of [
    {"Turn off Freezer?", "A question", :chat, ".ask > p"},
    {"5", "A number of a remote", :remote, ".key[data-key=digit_5]"},
    {"Living Room", "The name on top of a page", :remote, "#list-key"},
    {"Rooms", "The way to a page", :rooms, ".pages > button"},
    {"Kitchen", "A room", :rooms, ".row > .room-key"},
    {"Menu", "A key of a remote", :remote, ".key[data-key=menu]"},
    {"Watch TV", "A tile", :rooms, ".room-key ~ .tiles > .tile"},
    {"Lights", "A switch beside its room", :rooms, ".room-key ~ .switches > .small"},
    {"CH", "A caption on a key", :remote, ".caption"},
    {"It is 18 degrees outside.", "What somebody says", :chat, ".line-claude"},
    {"Not answering", "A state below a name", :devices, ".says"}
  ]

  @sizes [
    {"The name on top of a page", :remote, ".name-key > :first-child"},
    {"A tile", :rooms, ".room-key ~ .tiles > .tile"},
    {"A room", :rooms, "[id='remote-home/kitchen']"},
    {"A switch beside its room", :rooms, "[id='room-home/kitchen'] .small"},
    {"A number of a remote", :remote, ".key[data-key=digit_5]"},
    {"An answer to a question", :chat, ".ask .tile"},
    {"The ways to the pages", :rooms, ".pages"}
  ]

  @doc "The whole file."
  def html do
    {rooms, body} = House.page("/rooms")

    drawn(
      document(%{
        body: body,
        pages: [
          {:rooms, with_logo(rooms)} | for({page, _title} <- tl(@pages), do: {page, page(page)})
        ],
        colours: colours(),
        from: from(),
        css: css(),
        own_css: read("design/system/source/page.css"),
        js: read("design/system/source/page.js")
      })
    )
  end

  defp page(:remote), do: sent("/")
  defp page(:list), do: drawn(list())
  defp page(:devices), do: sent("/devices/home/living-room")
  defp page(:device), do: sent("/devices/home/living-room/reading-lamp")
  defp page(:chat), do: drawn(chat())
  defp page(:settings), do: sent("/settings")
  defp page(:files), do: sent("/files")
  defp page(:file), do: "home/living-room/living-room.orac" |> file() |> drawn() |> with_lines()

  # Orac knows its commit only from a build. Here it is the one that stands on top of this page.
  defp page(:info) do
    Application.put_env(:orac, :commit, commit("%H"))
    sent("/info")
  end

  defp sent(address), do: address |> House.page() |> elem(0)

  defp drawn(rendered),
    do: rendered |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary() |> House.clean()

  # ---- What it takes from the repo

  # The README has the words, and a test holds its values equal to those of the style sheet (test/orac_web/design_test.exs).
  defp colours do
    [_before, colours] = String.split(read("design/system/README.md"), "\n## The colours\n")
    [colours | _after] = String.split(colours, "\n## ")

    for group <- colours |> String.split("\n### ") |> tl() do
      [title | _rows] = String.split(group, "\n")
      row = ~r/^\| `(\w+)` +\| `(#\w+)` +\| (.*?) *\|$/m
      {title, Regex.scan(row, group, capture: :all_but_first)}
    end
  end

  # The style sheet that `mix assets.build` makes, with its two fonts in it.
  defp css do
    Regex.replace(
      ~r/(?<=url\(")[^"]*(\/fonts\/\w+\.woff2)(?="\))/,
      read("priv/static/assets/css/app.css"),
      fn _url, font -> data("priv/static" <> font, "font/woff2") end
    )
  end

  defp logo(ground), do: data("design/brand/svg/logo/logo-on-#{ground}.svg", "image/svg+xml")
  defp icon, do: data("priv/static/images/icon.svg", "image/svg+xml")

  defp with_logo(html), do: String.replace(html, ~p"/images/logo-on-dark.svg", logo("dark"))

  defp data(file, type), do: "data:#{type};base64," <> Base.encode64(read(file))
  defp read(file), do: File.read!(Path.join(@root, file))

  # The names of all signs, in the order in which the app has them.
  defp signs do
    parts = read("lib/orac_web/components/parts.ex")
    for [name] <- Regex.scan(~r/^    "(\w+)" =>/m, parts, capture: :all_but_first), do: name
  end

  # A commit that only adds this page changes nothing that the page shows.
  @app ~w(-- assets lib priv)

  defp from do
    changes = git(~w(status --porcelain) ++ @app)
    if changes == "", do: commit("%h, %cd"), else: commit("%h, %cd") <> ", with changes"
  end

  defp commit(format) do
    git(["log", "-1", "--abbrev=8", "--date=format:%-d %B %Y", "--format=" <> format | @app])
  end

  defp git(words), do: "git" |> System.cmd(words, cd: @root) |> elem(0) |> String.trim()

  # ---- The page

  defp document(assigns) do
    ~H"""
    <!doctype html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>The design system of Orac</title>
        <link rel="icon" type="image/svg+xml" href={icon()} />
        <style id="look">
          <%= raw(@css) %>
        </style>
        <style>
          <%= raw(@own_css) %>
        </style>
      </head>
      <body class="ds bg-ink font-sans font-semibold text-paper">
        <header>
          <img src={logo("dark")} alt="Orac" />
          <h1>Design system</h1>
          <p>Drawn from {@from}</p>
          <nav>
            <a
              :for={name <- ~w(Logo Colours Type Parts Signs Pages)}
              href={"#ds-#{String.downcase(name)}"}
            >
              {name}
            </a>
          </nav>
        </header>

        <section id="ds-logo">
          <h2>Logo</h2>
          <div class="ds-logos">
            <img src={icon()} alt="The icon: a black remote on yellow" />
            <div class="bg-ink"><img src={logo("dark")} alt="The logo on a dark ground" /></div>
            <div class="bg-paper"><img src={logo("light")} alt="The logo on a light ground" /></div>
          </div>
        </section>

        <section id="ds-colours">
          <h2>Colours</h2>
          <%= for {title, colours} <- @colours do %>
            <h3>{title}</h3>
            <ul class="ds-colours">
              <li
                :for={[name, value, says] <- colours}
                style={"background: var(--color-#{name}); color: var(--color-#{words_on(name)})"}
              >
                <code>{value}</code><strong>{name}</strong><span>{says}</span>
              </li>
            </ul>
          <% end %>
        </section>

        <section id="ds-type">
          <h2>Type and sizes</h2>
          <h3>
            In rem. One rem is <span data-rem="phone"></span>
            px on a phone of {size(:phone)}, <span data-rem="wide"></span>
            px on a computer of {size(:wide)}, and <span data-rem="handheld"></span>
            px on a handheld of {size(:handheld)}.
          </h3>
          <table>
            <thead>
              <tr>
                <th>Letters, and the height of a line</th>
                <th></th>
                <th>Phone</th>
                <th>Wide screen</th>
              </tr>
            </thead>
            <tbody>
              <tr
                :for={{words, what, page, part} <- type_of()}
                data-page={page}
                data-part={part}
                data-shows="type"
              >
                <td data-example>{words}</td>
                <td>{what}</td>
                <td data-on="phone"></td>
                <td data-on="wide"></td>
              </tr>
            </tbody>
          </table>
          <table>
            <thead>
              <tr>
                <th>Height, and the round corner</th>
                <th></th>
                <th>Phone</th>
                <th>Wide screen</th>
              </tr>
            </thead>
            <tbody>
              <tr
                :for={{what, page, part} <- sizes()}
                data-page={page}
                data-part={part}
                data-shows="size"
              >
                <td colspan="2">{what}</td>
                <td data-on="phone"></td>
                <td data-on="wide"></td>
              </tr>
            </tbody>
          </table>
        </section>

        <section id="ds-parts">
          <h2>Parts</h2>
          <.states title="What goes on and off has a switch">
            <:part :let={state}>
              <.switch id={"switch-#{state}"} {switched(state)} shines?={true} class="tile" />
            </:part>
          </.states>
          <.states title="Beside the name of its room, only the switch is yellow">
            <:part :let={state}>
              <.switch id={"small-#{state}"} {switched(state)} class="small" />
            </:part>
          </.states>
          <.states title="An activity has a tick">
            <:part :let={state}>
              <.tile name="Watch TV" state={state} says={says(state)} ring?={false} class="activity" />
            </:part>
          </.states>
          <.states title="What opens a page has an arrow">
            <:part :let={state}>
              <.tile name="TV" state={state} says={says(state)} opens={:page} ring?={false} />
            </:part>
          </.states>

          <h3>More tiles</h3>
          <div class="ds-row">
            <figure>
              <Screens.things items={House.tile("living-room/reading-lamp")} refused={nil} />
              <figcaption>One push, and a page with more</figcaption>
            </figure>
            <figure>
              <Screens.things items={House.tile("bedroom/electric-blanket")} refused={nil} />
              <figcaption>It goes off by itself</figcaption>
            </figure>
            <figure>
              <.tile name="Off" state={:on} shines?={false} ring?={false} class="activity" />
              <figcaption>Nothing runs in this room</figcaption>
            </figure>
            <figure>
              <.tile name="Front Door" opens={:camera} ring?={false} />
              <figcaption>The picture of a camera</figcaption>
            </figure>
          </div>

          <h3>Keys</h3>
          <div class="ds-row">
            <figure :for={{{key, works?, says}, at} <- Enum.with_index(keys())}>
              <Panels.keys
                parts={[{{:key, key, nil}, "#{at}"}]}
                thing={with_key(key, works?)}
                buttons={[]}
              />
              <figcaption>{says}</figcaption>
            </figure>
          </div>

          <h3>Rooms, and the ways to the pages</h3>
          <div class="ds-row">
            <figure :for={{id, says} <- room_keys()}>
              {raw(button(@pages[:rooms], "remote-home/" <> id))}
              <figcaption>{says}</figcaption>
            </figure>
            <figure>
              <Screens.name_key to={:rooms} label="Living Room, change the room">
                Living Room
              </Screens.name_key>
              <figcaption>The name on top, and the way back</figcaption>
            </figure>
            <figure>
              <Screens.talk_key />
              <figcaption>The chat</figcaption>
            </figure>
            <figure class="ds-wide-one">
              <Screens.pages page={:rooms} rooms={Orac.House.rooms()} screen={:rooms} asks?={true} />
              <figcaption>The three pages, at the lower end of each page</figcaption>
            </figure>
            <figure>
              <Screens.settings_key wrong?={true} />
              <figcaption>The settings, while a file has a mistake</figcaption>
            </figure>
          </div>

          <h3>A question comes before something that can go wrong</h3>
          <div class="ds-question">
            <.ask
              to="freezer"
              text="Turn off Freezer?"
              answers={Question.answers(:off, false)}
              yes?={false}
            />
          </div>

          <h3>What became of it</h3>
          <div class="ds-signs">
            <figure>
              <.sign mark={:yes} /><figcaption>It worked</figcaption>
            </figure>
            <figure>
              <.sign mark={:failed} /><figcaption>It did not work</figcaption>
            </figure>
            <figure>
              <.sign mark={:no} /><figcaption>A no</figcaption>
            </figure>
            <figure>
              <.lamps class="gap-1.5 *:size-3.5 *:rounded-[0.3125rem]" />
              <figcaption>One moment</figcaption>
            </figure>
          </div>
        </section>

        <section id="ds-signs">
          <h2>Signs</h2>
          <div class="ds-signs">
            <figure :for={name <- signs()}>
              <.icon name={name} class="h-8" />
              <figcaption>{name}</figcaption>
            </figure>
          </div>
        </section>

        <section id="ds-pages">
          <h2>Pages</h2>
          <h3>A phone</h3>
          <.screens on={:phone} pages={Keyword.keys(@pages)} />
          <h3>A computer or a tablet</h3>
          <.screens on={:wide} pages={~w(rooms remote list devices device chat file)a} />
          <h3>A handheld with buttons</h3>
          <.screens on={:handheld} pages={~w(rooms remote list device chat)a} />
        </section>

        <template :for={{page, html} <- @pages} id={"ds-#{page}"} data-body={@body}>
          {raw(html)}
        </template>
        <script>
          <%= raw(@js) %>
        </script>
      </body>
    </html>
    """
  end

  defp size(screen) do
    {width, height} = @screens[screen]
    "#{width} x #{height}"
  end

  defp type_of, do: @type_of
  defp sizes, do: @sizes

  defp words_on(light) when light in ~w(yellow paper quiet), do: "ink"
  defp words_on(_dark), do: "paper"

  # ---- The parts

  attr :title, :string, required: true
  slot :part, required: true

  # A part in each state that it can have.
  defp states(assigns) do
    assigns = assign(assigns, states: @states)

    ~H"""
    <h3>{@title}</h3>
    <div class="ds-row">
      <figure :for={{state, says} <- @states}>
        {render_slot(@part, state)}
        <figcaption>{says}</figcaption>
      </figure>
    </div>
    """
  end

  # A switch whose last push did nothing is as it was before.
  defp switched(:failed), do: %{switched(:off) | refused?: true}

  defp switched(state),
    do: %{name: "Lamp", state: state, says: says(state), refused?: false, ring?: false}

  defp says(:no_answer), do: "Not answering"
  defp says(_state), do: nil

  defp keys do
    [
      {:menu, true, "A key"},
      {:menu, false, "It does nothing now"},
      {:play_pause, true, "A key with a sign"},
      {:colour_warm, true, "A colour of a lamp"},
      {:colour_cold, :chosen, "The one that it has"}
    ]
  end

  # What a key belongs to, as `OracWeb.Panels` takes it.
  defp with_key(key, works?) do
    keys = if works?, do: [key], else: []
    chosen = if works? == :chosen, do: [key], else: []
    %{has: [key], keys: keys, words: %{}, chosen: chosen}
  end

  defp room_keys do
    [
      {"living-room", "The room of the remote"},
      {"kitchen", "Another room"},
      {"garage", "A room with nothing in it"}
    ]
  end

  # No button has another one in it.
  defp button(html, id),
    do: ~r/<button[^>]* id="#{Regex.escape(id)}".*?<\/button>/s |> Regex.run(html) |> hd()

  # ---- The pages

  attr :on, :atom, required: true
  attr :pages, :list, required: true

  defp screens(assigns) do
    {width, height} = @screens[assigns.on]
    pages = for page <- assigns.pages, do: {page, @pages[page]}
    assigns = assign(assigns, pages: pages, size: "--width: #{width}; --height: #{height}")

    ~H"""
    <div class={["ds-screens", "ds-#{@on}"]} style={@size}>
      <figure :for={{page, title} <- @pages}>
        <div class="ds-screen">
          <iframe data-page={page} data-on={@on} title={title} inert></iframe>
        </div>
        <figcaption>{title}</figcaption>
      </figure>
    </div>
    """
  end

  # A long push on the name of the room brings this list, and it needs a live link. So this page puts it together by itself.
  defp list do
    assigns = %{rooms: Orac.House.rooms(), room: House.room("Living Room")}

    ~H"""
    <main id="screen" class="frame" data-screen="remote">
      <Screens.home rooms={@rooms} room={@room} ring={nil} refused={nil} buttons={[]} list={:open} />
      <Screens.room_list
        rooms={@rooms}
        shown={@rooms}
        room={@room}
        devices?={false}
        ring={@room.id}
      />
      <Screens.pages page={:home} rooms={@rooms} room={@room} screen={:remote} />
    </main>
    """
  end

  # The app sends a chat only to a browser with a live link too. This one is a made-up talk.
  defp chat do
    assigns = %{chat: talk(), room: House.room("Living Room"), rooms: Orac.House.rooms()}

    ~H"""
    <main id="screen" class="frame" data-screen="asking">
      <OracWeb.Chat.chat
        chat={@chat}
        room={@room}
        rooms={@rooms}
        list={:closed}
        yes?={false}
        too_long?={false}
      />
      <Screens.pages page={:chat} rooms={@rooms} room={@room} screen={:asking} />
    </main>
    """
  end

  defp talk do
    lines = [
      %{kind: :person, text: "Turn the coffee machine on. Do I need an umbrella today?"},
      %{
        kind: :did,
        text: "On",
        room: "Kitchen",
        device: "Coffee Machine",
        result: :ok,
        silent: []
      },
      %{
        kind: :claude,
        text:
          "The coffee machine is on. No umbrella today: it is 18 degrees outside, and it stays dry.",
        sources: []
      },
      %{kind: :person, text: "Good. Turn everything off in here."},
      %{
        kind: :ask,
        text: "",
        room: "Living Room",
        device: nil,
        goes_off: [],
        way: :off,
        on?: true,
        answer: nil
      }
    ]

    lines = for {line, id} <- Enum.with_index(lines, 1), do: Map.put(line, :id, id)
    %Chat{state: :asking, lines: lines}
  end

  # The same is true for what a file makes.
  defp file(path) do
    all = Editor.all()
    owner = FileOwner.of(all, path)
    {:ok, file} = Editor.read(path)
    open = OpenFile.new(file, [])
    asked = Map.take(open, [:what, :text])

    assigns = %{
      path: path,
      owner: owner,
      open: OpenFile.checked(open, asked, Editor.check(path, open.text)),
      offers: NewFile.offers(owner, Orac.Files.Server),
      rooms: Orac.House.rooms()
    }

    ~H"""
    <main id="screen" class="frame" data-screen="files">
      <FileScreens.one_file
        path={@path}
        owner={@owner}
        language={Language.of_home(@rooms)}
        open={@open}
        new?={false}
        offers={@offers}
        others={[]}
        read_only?={false}
      />
      <Screens.pages page={:files} rooms={@rooms} screen={:files} asks?={true} />
    </main>
    """
  end

  # In the app, a script of the page draws the numbers of the lines (assets/js/file_text.js).
  defp with_lines(html) do
    [_all, text] = Regex.run(~r/<textarea[^>]*>\n?(.*?)<\/textarea>/s, html)
    lines = for line <- String.split(text, "\n"), do: ["<div>", line, "</div>"]
    String.replace(html, ~r/(class="text-lines"[^>]*>)/, "\\1#{lines}")
  end
end
