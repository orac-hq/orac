defmodule Orac.NewDevice.House do
  @moduledoc """
  A made-up home as many strangers have one: some of its things have brought their room along into Home Assistant, and the
  others have none. The app runs on the files of those with a room, with a stand-in for Home Assistant. So the pages below are
  what the app makes of such a home today.
  """

  alias Orac.House

  @lamps %{
    "bedroom" => ["Bedside"],
    "kitchen" => ["Counter", "Table"],
    "living-room" => ["Ceiling 1", "Ceiling 2", "Floor Lamp", "Table Lamp", "TV Light"]
  }

  @doc "Starts the app on these files, with no port."
  def start do
    {Orac.HomeAssistant.StandIn, _opts} = Application.fetch_env!(:orac, :home_assistant)
    folder = Path.join(System.tmp_dir!(), "orac-new-device")
    File.rm_rf!(folder)

    for {room, lamps} <- @lamps do
      write(folder, room, "speaker", "type: speaker\nentity: media_player.#{under(room)}\n")

      for lamp <- lamps do
        text = "type: light\nentity: light.#{under("#{room} #{lamp}")}\nname: #{lamp}\n"
        write(folder, room, slug(lamp), text)
      end
    end

    Application.put_env(:orac, :files, folder)
    {:ok, _apps} = Application.ensure_all_started(:orac)
    :ok = House.subscribe()
    wait(500)
    for room <- ["kitchen", "living-room"], do: House.push("home/#{room}", "home/#{room}/lights")
    wait(1000)
  end

  @doc "The rooms."
  def rooms, do: House.rooms()

  defp write(folder, room, name, text) do
    path = Path.join([folder, "home", room, name <> ".device"])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, text)
  end

  defp slug(words), do: words |> String.downcase() |> String.replace(" ", "-")
  defp under(words), do: words |> slug() |> String.replace("-", "_")

  defp wait(quiet) do
    receive do
      {:rooms, _rooms} -> wait(quiet)
    after
      quiet -> :ok
    end
  end
end

defmodule Orac.NewDevice.Pages do
  @moduledoc """
  What Orac asks about a device that is not set up yet: in which room it is, and for a plug or a switch, what it is. The parts
  of the app draw the pages, and `new.css` has the style of the few new parts.
  """
  use Phoenix.Component
  import OracWeb.Parts
  import OracWeb.Screens, except: [rooms: 1, device: 1, devices: 1, settings: 1]

  alias Orac.NewDevice.House
  alias OracWeb.Screens

  # A home as many strangers have one. Each device by what it is, with its name in Home Assistant and its true room.
  @devices [
    {"TVs and players",
     [
       {"Bedroom Display", "Bedroom"},
       {"Chromecast", "Living Room"},
       {"LG webOS TV OLED55C1", "Living Room"}
     ]},
    {"Speakers", [{"Kitchen", "Kitchen"}, {"Living Room", "Living Room"}]},
    {"Lights",
     [
       {"Bedside", "Bedroom"},
       {"Floor Lamp", "Living Room"},
       {"Table Lamp", "Living Room"},
       {"TV Light", "Living Room"}
     ]},
    {"Plugs and switches",
     [
       {"Bathroom Light", "Bathroom"},
       {"Fan", "Bedroom"},
       {"Freezer", "Garage"},
       {"Garage Door", "Garage"},
       {"Hall Light", "Hall"},
       {"Kettle", "Kitchen"},
       {"Kitchen Ceiling Light", "Kitchen"},
       {"Kitchen Counter", "Kitchen"},
       {"Porch Light", "Porch"},
       {"Router", "Living Room"},
       {"Workbench Light", "Garage"}
     ]}
  ]

  @plugs @devices |> List.last() |> elem(1)

  # What a plug or a switch can be.
  @answers ["A lamp", "It gets hot", "It stays on", "It opens a door or a gate", "Something else"]

  # In a home where some devices have brought their room along.
  @not_yet [
    "Bedroom Display",
    "Chromecast",
    "LG webOS TV OLED55C1",
    "Freezer",
    "Garage Door",
    "Kettle"
  ]

  # ---- A home where no room has anything

  def nothing_yet(assigns) do
    assigns = assign(assigns, number: @devices |> Enum.flat_map(&elem(&1, 1)) |> length())

    ~H"""
    <main class="frame" data-screen="rooms">
      <header class="top-rooms">
        <button type="button" class="talk-key" aria-label="Settings">
          <.icon name="settings" class="h-6" />
        </button>
      </header>
      <section class="first-day">
        <h1>{@number} devices are not set up yet.</h1>
        <button type="button" class="tile light bg-yellow text-ink">Set them up</button>
      </section>
    </main>
    """
  end

  # The same home after the push. The card asks about the first device, and its name says where it probably is.
  def the_first_one(assigns) do
    rooms = for room <- House.rooms(), do: with_nothing(room)
    assigns = assign(assigns, not_yet: names(), rooms: rooms)

    ~H"""
    <.page_of_rooms rooms={@rooms} not_yet={@not_yet}>
      <.asks
        question="Where is Bedroom Display?"
        answers={places(@rooms)}
        probably="Bedroom"
        more?
      />
    </.page_of_rooms>
    """
  end

  # Later on the way: the lights have their rooms, and now a wall switch is in a room that Home Assistant does not have yet.
  def new_room(assigns) do
    [bedroom, kitchen, living_room] = House.rooms()

    assigns =
      assign(assigns,
        not_yet: for({name, _room} <- @plugs, do: name),
        rooms: [bedroom, with_nothing(kitchen), living_room]
      )

    ~H"""
    <.page_of_rooms rooms={@rooms} not_yet={@not_yet} types?>
      <div class="over-page">
        <div class="ask new-room">
          <p>Where is Bathroom Light?</p>
          <div>
            <div class="its-name">Bathroom<span class="cursor"></span></div>
            <button type="button" class="tile light bg-yellow text-ink">Save</button>
          </div>
        </div>
      </div>
    </.page_of_rooms>
    """
  end

  defp names, do: for({_kind, devices} <- @devices, {name, _room} <- devices, do: name)

  defp places(rooms), do: Enum.map(rooms, & &1.name) ++ ["New room", "Hide it"]

  defp with_nothing(room), do: %{room | panel: %{room.panel | rows: []}}

  # ---- One question about many plugs and switches

  # A person ticks each one that is a lamp. One with `Light` or `Lamp` in its name is ticked already.
  def lamps(assigns) do
    assigns = assign(assigns, plugs: @plugs)

    ~H"""
    <main class="frame" data-screen="files">
      <.name_key to={:rooms} label="Which ones are lamps?">Which ones are lamps?</.name_key>
      <section class="rows">
        <div class="things">
          <.pick :for={{name, room} <- @plugs} name={name} room={room} />
        </div>
      </section>
      <button type="button" class="tile save-it light bg-yellow text-ink">Save</button>
    </main>
    """
  end

  attr :name, :string, required: true
  attr :room, :string, required: true

  # The name of a device often has that of its room.
  defp pick(assigns) do
    assigns = assign(assigns, ticked?: String.ends_with?(assigns.name, "Light"))

    ~H"""
    <button
      type="button"
      role="checkbox"
      aria-checked={to_string(@ticked?)}
      class={[
        "tile pick",
        if(@ticked?, do: "light bg-paper text-ink", else: "bg-(--key) text-paper")
      ]}
    >
      <.tile_name name={@name} tile={:arrow} />
      <span :if={not String.contains?(@name, @room)} class="says">{@room}</span>
      <span class="box">
        <.icon :if={@ticked?} name="tick" stroke={3.4} class="h-(--picture)" />
      </span>
    </button>
    """
  end

  # ---- A home where some devices have a room

  def some_have_a_room(assigns) do
    assigns = assign(assigns, not_yet: @not_yet)

    ~H"""
    <.page_of_rooms not_yet={@not_yet} />
    """
  end

  def where_is_it(assigns) do
    assigns = assign(assigns, answers: places(House.rooms()))

    ~H"""
    <.page_of_rooms not_yet={["Plug 4"]}>
      <.asks question="Where is Plug 4?" answers={@answers} />
    </.page_of_rooms>
    """
  end

  def what_is_it(assigns) do
    assigns = assign(assigns, answers: @answers)

    ~H"""
    <.page_of_rooms not_yet={["Plug 4"]}>
      <.asks question="What is Plug 4?" answers={@answers} />
    </.page_of_rooms>
    """
  end

  attr :question, :string, required: true
  attr :answers, :list, required: true
  attr :probably, :string, default: nil, doc: "the answer that the name of the device says"
  attr :more?, :boolean, default: false, doc: "whether the arrow to the next device is there"

  # One question about one device. A push on an answer gives it.
  defp asks(assigns) do
    ~H"""
    <div class="over-page">
      <div class="ask one-of">
        <p>{@question}</p>
        <button :if={@more?} type="button" class="next-one" aria-label="The next device">
          <.icon name="more" class="h-6" />
        </button>
        <div>
          <button :for={answer <- @answers} type="button" class={["tile", look(answer == @probably)]}>
            {answer}
          </button>
        </div>
      </div>
    </div>
    """
  end

  defp look(true), do: "light bg-yellow text-ink"
  defp look(false), do: "bg-edge text-paper"

  attr :rooms, :list, default: nil, doc: "or those of the made-up home"
  attr :not_yet, :list, required: true, doc: "the names in the last row"
  attr :types?, :boolean, default: false, doc: "whether a person types on their phone"
  slot :inner_block, doc: "a question over the page"

  # The page of the rooms, as the app draws it today. The last row is new there.
  defp page_of_rooms(assigns) do
    all = House.rooms()
    assigns = assign(assigns, rooms: assigns.rooms || all, all: all)

    ~H"""
    <main class={["frame", @types? && "types"]} data-screen="rooms">
      {with_a_last_row(assigns)}
      {render_slot(@inner_block)}
      <.pages :if={not @types?} page={:rooms} rooms={@all} room={hd(@all)} screen={:rooms} />
    </main>
    <Orac.Keyboard.keyboard :if={@types?} />
    """
  end

  defp with_a_last_row(assigns) do
    page =
      html_of(~H"""
      <Screens.rooms
        house="Home"
        rooms={@rooms}
        shown={@rooms}
        room={hd(@rooms)}
        silent={[]}
        ring={nil}
        refused={nil}
      />
      """)

    row =
      html_of(~H"""
      <button type="button" class="not-yet">
        <span class="room-key bg-brick/60">Not set up yet</span>
        <span class="which">
          <span :for={name <- Enum.drop(@not_yet, -1)}>{name},</span> <span>{List.last(@not_yet)}</span>
        </span>
      </button>
      """)

    # The list of the rooms is the last section there.
    {at, _length} = page |> :binary.matches("</section>") |> List.last()
    <<before::binary-size(^at), rest::binary>> = page
    Phoenix.HTML.raw([before, row, rest])
  end

  # A room before anybody has said what its plugs and switches are. Home Assistant calls the plug of the freezer an outlet, so it
  # works, and its Off asks first. The others can be anything, so they do nothing yet.
  def before_the_answers(assigns) do
    assigns = assign(assigns, rooms: House.rooms())

    ~H"""
    <main class="frame" data-screen="devices">
      <header class="top-room">
        <.name_key to={:rooms} label="Garage">Garage</.name_key>
        <.talk_key />
      </header>
      <section class="room-things">
        <div class="parts">
          <div class="part">
            <div class="things">
              <div class="thing">
                <.switch id="freezer" name="Freezer" state={:on} shines? ring?={false} class="tile" />
              </div>
              <div :for={name <- ["Garage Door", "Workbench Light"]} class="thing">
                <button type="button" class="tile on-no-page bg-(--key) text-paper">
                  <.tile_name name={name} />
                  <span class="says">What is it?</span>
                </button>
              </div>
            </div>
          </div>
        </div>
      </section>
      <.pages page={:devices} rooms={@rooms} room={hd(@rooms)} screen={:devices} />
    </main>
    """
  end

  @doc "One of the pages, by the name of its function."
  def html(page), do: __MODULE__ |> apply(page, [%{__changed__: nil}]) |> html_of()

  defp html_of(part), do: part |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
end
