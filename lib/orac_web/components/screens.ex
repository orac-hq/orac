defmodule OracWeb.Screens do
  @moduledoc """
  The pages: the remote of one room, the tiles of every room, the devices of one room, and one device.

  They draw what `Orac.House` gives them. They hold no list of rooms, tiles or devices, so one that
  is added shows here with no change. Which tiles and keys there are, and in which order, comes from the
  panel of the room (`OracWeb.Tiles`), of the activity and of the device (`OracWeb.Panels`).
  """

  use OracWeb, :html

  import OracWeb.Panels
  import OracWeb.Parts
  import OracWeb.Type

  alias Orac.House.{Device, Room, Tile}
  alias OracWeb.{SentText, Tiles}

  @doc "The way to the other pages. The page of one device belongs to the devices. A house with only lamps has no remote."
  attr :page, :atom, required: true
  attr :rooms, :list, required: true
  attr :room, Room, required: true, doc: "the room whose devices the way to them opens"
  attr :screen, :atom, required: true, doc: "as `OracWeb.Buttons` names it"

  def pages(assigns) do
    remote = if Tiles.remotes?(assigns.rooms), do: [home: "Remote"], else: []

    assigns =
      assign(assigns,
        here: if(assigns.page == :device, do: :devices, else: assigns.page),
        pages: remote ++ [rooms: "Rooms", devices: "Devices"]
      )

    ~H"""
    <nav id="pages" class="pages">
      <button
        :for={{page, name} <- @pages}
        type="button"
        id={"page-#{page}"}
        phx-click={go(page, @room)}
        aria-current={page == @here && "page"}
        data-codes={Buttons.on?(@screen, {:go, page}) && Buttons.codes({:go, page}, words(@screen))}
        class={page == @here && "light bg-paper text-ink"}
      >
        {name}
        <.button_name
          :if={page != @here and Buttons.on?(@screen, {:go, page})}
          action={{:go, page}}
          buttons={words(@screen)}
        />
      </button>
    </nav>
    """
  end

  defp words(screen) when screen in [:chat, :asking], do: :chat
  defp words(_screen), do: []

  @doc "The way to the chat, at the top right of each page."
  def talk_key(assigns) do
    ~H"""
    <button
      type="button"
      id="page-chat"
      aria-label="Talk to Claude"
      phx-click={JS.patch(~p"/chat")}
      data-codes={Buttons.codes({:go, :chat})}
      class="talk-key"
    >
      <.icon name="talk" class="h-6" />
      <.button_name action={{:go, :chat}} />
    </button>
    """
  end

  defp go(:home, _room), do: JS.patch(~p"/")
  defp go(:rooms, _room), do: JS.patch(~p"/rooms")
  defp go(:devices, room), do: JS.patch(Tiles.path(room))
  defp go(:houses, _room), do: tell_app("houses")

  # A word for the native app, if this page is in one (assets/js/native_app.js).
  defp tell_app(js \\ %JS{}, word), do: JS.dispatch(js, "app", detail: %{word: word})

  @doc """
  The name of the room, the device or the house that a page is about, on the way to another page.
  """
  attr :to, :atom, required: true
  attr :room, Room, default: nil, doc: "for the way to the devices: their room"
  attr :label, :string, required: true
  attr :buttons, :any, default: [], doc: "as `OracWeb.Buttons.name/2` takes them"

  attr :button?, :boolean,
    default: false,
    doc: "for a way that the pages at the bottom do not name"

  slot :inner_block, required: true

  def name_key(assigns) do
    ~H"""
    <button
      type="button"
      id={"to-#{@to}"}
      aria-label={@label}
      phx-click={go(@to, @room)}
      data-codes={Buttons.codes({:go, @to}, @buttons)}
      class="name-key"
    >
      <span class="flex flex-none flex-col items-center gap-0.5">
        <.icon name="back" class="h-5" />
        <.button_name :if={@button?} action={{:go, @to}} />
      </span>
      {render_slot(@inner_block)}
    </button>
    """
  end

  # ---- The home page

  @doc "The remote of one room, with its activities above the keys."
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :ring, :any, required: true, doc: "as `OracWeb.Ring.place/2` gives it, or `nil`"

  attr :refused, :any,
    required: true,
    doc: "the room and the id of what the last push did not move"

  attr :buttons, :list, required: true, doc: "as `OracWeb.Buttons.of_panel/3` gives them"

  attr :not_taken, :string,
    default: nil,
    doc: "the name of the device that did not take the last key"

  attr :sent, :any, default: nil, doc: "as `OracWeb.SentText` has it"

  def home(assigns) do
    %{rooms: rooms, room: room} = assigns
    thing = of_room(room)

    assigns =
      assign(assigns,
        nothing: nothing(:home, rooms, room),
        thing: thing,
        rows: rows(thing.panel),
        text: SentText.field(assigns.sent, room)
      )

    ~H"""
    <header class="top">
      <.name_key to={:rooms} label={"#{@room.name}, change the room"}>
        <span id="room-name" class="line-clamp-2">{@room.name}</span>
      </.name_key>
      <div :if={!@nothing} id="tiles" class="tiles-row">
        <.tiles rows={Tiles.rows(:home, @rooms, @room)} ring={@ring} refused={@refused} />
      </div>
      <.talk_key />
    </header>
    <.panel
      :if={!@nothing}
      rows={@rows}
      thing={@thing}
      buttons={@buttons}
      levels={%{volume: @room.volume}}
    >
      <:tiles :let={parts}>
        <.things rows={[Tiles.items(@rooms, @room, parts)]} refused={@refused} />
      </:tiles>
      <:instead_of_numbers :if={@text}>
        <.type room_id={@room.id} text={@text} sent={SentText.word(@sent, @room)} />
      </:instead_of_numbers>
      <.start_here :if={!@room.remote} room={@room} />
      <.not_taken :if={@room.remote && @not_taken} device={@not_taken} />
      <.not_taken
        :if={@text && SentText.word(@sent, @room) == :failed}
        id="text-not-taken"
        device={@text.device}
        what="text"
      />
    </.panel>
    <.message :if={@nothing} id="nothing" why={@nothing} rooms={@rooms} room={@room} />
    """
  end

  # While nothing runs in a room, no key works, and the tiles come first. A person who tries a dim key, or a
  # button that does nothing then, gets this card for some seconds (assets/js/hands.js). Its arrow points up
  # to the tiles.
  attr :room, Room, required: true

  defp start_here(assigns) do
    turning_off? = Enum.any?(assigns.room.tiles, &(&1.turns_off? and &1.state == :changing))
    assigns = assign(assigns, turning_off?: turning_off?)

    ~H"""
    <div class="over-keys">
      <p id="start-here" class="card" hidden>
        <%= if @turning_off? do %>
          <strong>This room is turning off.</strong>
        <% else %>
          <.icon name="point_up" stroke={3} class="h-10" />
          <strong>Push an activity first.</strong>
        <% end %>
      </p>
    </div>
    """
  end

  # A key or a text that worked on the screen and not in the room. The card shows for some seconds after each one, and a
  # finger goes through it to the keys, because the next press can work.
  attr :id, :string, default: "not-taken"
  attr :device, :string, required: true
  attr :what, :string, default: "key"

  defp not_taken(assigns) do
    ~H"""
    <div class="over-keys pointer-events-none">
      <p id={@id} class="card" hidden>
        <span class="rounded-md bg-red text-paper"><.icon name="cross" stroke={3} class="h-9" /></span>
        <strong>{@device} did not take that {@what}.</strong>
      </p>
    </div>
    """
  end

  # ---- The rooms

  @doc """
  The tiles of every room, in one row for each room. The name of the house is above them, for a person who has two houses
  in the native app. It shows only there.
  """
  attr :house, :string, required: true, doc: "the name of the house"
  attr :rooms, :list, required: true
  attr :room, Room, required: true, doc: "the room of the remote"
  attr :ring, :any, required: true
  attr :refused, :any, required: true
  slot :last, doc: "what comes after the last room"

  def rooms(assigns) do
    ~H"""
    <.name_key to={:houses} label={"#{@house}, change the house"}>
      <span class="line-clamp-1">{@house}</span>
    </.name_key>
    <.talk_key />
    <section :if={not silent?(@rooms)} id="rooms" class="rows">
      <.row
        :for={{room, number} <- numbered(@rooms)}
        rooms={@rooms}
        room={room}
        number={number}
        here?={room.id == @room.id and Tiles.remote?(@rooms, room)}
        ring={@ring}
        refused={@refused}
      />
      <div :if={@last != []} class="last-row">{render_slot(@last)}</div>
    </section>
    <.message :if={silent?(@rooms)} id="nothing" why={:no_answer} />
    <.message :if={@rooms == []} id="nothing" why={:not_set_up} room={@room} />
    """
  end

  @doc "Each room with its number. The whole house comes first, and it has the 0."
  @spec numbered([Room.t()]) :: [{Room.t(), non_neg_integer()}]
  def numbered([%Room{house?: true} | _rooms] = rooms), do: Enum.with_index(rooms, 0)
  def numbered(rooms), do: Enum.with_index(rooms, 1)

  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :number, :integer, required: true
  attr :here?, :boolean, required: true
  attr :ring, :any, required: true
  attr :refused, :any, required: true

  # The name of a room opens its remote, or its devices if it has nothing to watch.
  defp row(assigns) do
    %{rooms: rooms, room: room} = assigns
    rows = Tiles.rows(:rooms, rooms, room)

    assigns =
      assign(assigns,
        rows: rows,
        empty?: Enum.concat(rows) == [],
        nothing: nothing(:rooms, rooms, room),
        opens: if(Tiles.remote?(rooms, room), do: "the remote", else: "the devices")
      )

    ~H"""
    <section id={"room-#{@room.id}"} class="row">
      <button
        type="button"
        id={"remote-#{@room.id}"}
        aria-label={"#{@room.name}, #{@opens}"}
        aria-current={@here? && "true"}
        phx-click="room"
        phx-value-room={@room.id}
        data-codes={Buttons.codes({:room, @number})}
        class={[
          "room-key",
          cond do
            @here? -> "light bg-paper text-ink"
            @empty? -> "bg-brick/25 text-quiet"
            true -> "bg-brick/60"
          end
        ]}
      >
        <span class="line-clamp-2">{@room.name}</span>
        <.button_name action={{:room, @number}} />
      </button>
      <div class="tiles">
        <p :if={@nothing} class={if(@nothing == :no_answer, do: "not-answering", else: "sr-only")}>
          {in_short(@nothing)}
        </p>
        <.tiles rows={@rows} ring={@ring} refused={@refused} />
      </div>
    </section>
    """
  end

  attr :rows, :list,
    required: true,
    doc: "as `OracWeb.Tiles` gives them. Each one begins a new line"

  attr :ring, :any, required: true
  attr :refused, :any, required: true

  defp tiles(assigns) do
    ~H"""
    <%= for {item, new_line} <- in_lines(@rows) do %>
      <.item item={item} ring={@ring} refused={@refused} class={new_line} />
    <% end %>
    """
  end

  attr :rows, :list, required: true, doc: "as for `tiles/1`"
  attr :ring, :any, default: nil
  attr :refused, :any, required: true

  # The same with arrows: a tile that has more than its push shows the way to it.
  defp things(assigns) do
    ~H"""
    <%= for {item, new_line} <- in_lines(@rows) do %>
      <div class={["thing", new_line]}>
        <.item item={item} ring={@ring} refused={@refused} arrow?={true} />
        <.more :if={match?(%Tiles{more: more} when more != nil, item)} item={item} ring={@ring} />
      </div>
    <% end %>
    """
  end

  defp in_lines(rows) do
    for {row, y} <- Enum.with_index(rows),
        {item, x} <- Enum.with_index(row),
        do: {item, if(x == 0 and y > 0, do: "col-start-1")}
  end

  attr :item, Tiles, required: true
  attr :ring, :any, required: true

  defp more(assigns) do
    assigns = assign(assigns, ring?: assigns.item.place == assigns.ring)

    ~H"""
    <button
      type="button"
      id={"more-" <> Tiles.dom_id(@item.place)}
      aria-label={"#{@item.name}, more"}
      phx-click={JS.patch(@item.more)}
      data-codes={@ring? && Buttons.codes(:more)}
      class="more"
    >
      <.icon name="more" class="h-6" />
      <.button_name :if={@ring?} action={:more} />
    </button>
    """
  end

  attr :item, :any, required: true
  attr :ring, :any, required: true
  attr :refused, :any, required: true
  attr :arrow?, :boolean, default: false, doc: "whether a tile that opens something shows it"
  attr :class, :any, default: nil

  # Nobody knows this word. The tiles beside it work.
  defp item(%{item: {:unknown, word}} = assigns) do
    assigns = assign(assigns, word: word)

    ~H"""
    <button type="button" class={["tile dim", @class]} disabled>
      <span class="tile-text">{@word}</span>
    </button>
    """
  end

  defp item(%{item: %Tiles{}} = assigns) do
    ~H"""
    <.tile
      id={Tiles.dom_id(@item.place)}
      name={@item.name}
      shines?={shines?(@item.thing)}
      state={if @item.of == @refused, do: :failed, else: @item.state}
      says={goes_off(@item.thing)}
      opens?={@arrow? and @item.path != nil}
      ring?={@item.place == @ring}
      class={@class}
      {push(@item)}
    />
    """
  end

  defp shines?(%Tile{turns_off?: true}), do: false
  defp shines?(_any_other), do: true

  defp goes_off(%Device{off_at: %{} = time}), do: Calendar.strftime(time, "Off %H:%M")
  defp goes_off(_thing), do: nil

  defp push(%Tiles{path: nil, place: {room_id, id}}),
    do: %{"phx-click": "push", "phx-value-room": room_id, "phx-value-tile": id}

  defp push(%Tiles{path: path}), do: %{"phx-click": JS.patch(path)}

  # ---- The devices

  @doc "The devices of one room, each with its tile. All lights of the room together are above them."
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :ring, :any, required: true
  attr :refused, :any, required: true
  attr :buttons, :list, required: true, doc: "as on the home page"
  attr :not_taken, :string, default: nil, doc: "as on the home page"

  def devices(assigns) do
    %{rooms: rooms, room: room} = assigns
    nothing = nothing(:devices, rooms, room)

    assigns =
      assign(assigns, nothing: nothing, lights: if(!nothing, do: Tiles.lights(rooms, room)))

    ~H"""
    <header class="top-room">
      <.name_key to={:rooms} label={"#{@room.name}, change the room"}>
        <span id="room-name" class="line-clamp-2">{@room.name}</span>
      </.name_key>
      <.lights :if={@lights} thing={of_lights(@lights.thing)} buttons={@buttons}>
        <.item item={@lights} ring={@ring} refused={@refused} />
      </.lights>
      <.talk_key />
    </header>
    <section :if={!@nothing} id="devices" class="room-things">
      <div class="things">
        <.things rows={Tiles.rows(:devices, @rooms, @room)} ring={@ring} refused={@refused} />
      </div>
      <.not_taken :if={@not_taken} device={@not_taken} />
    </section>
    <.message :if={@nothing} id="nothing" why={@nothing} rooms={@rooms} room={@room} />
    """
  end

  @doc "One device: its panel, with the first row beside its name if there is room for it."
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :device, Device, required: true
  attr :buttons, :list, required: true, doc: "as on the home page"
  attr :ring, :any, default: nil, doc: "on one of its tiles, if it has some"
  attr :refused, :any, required: true, doc: "as on the home page"
  attr :not_taken, :string, default: nil, doc: "as on the home page"

  def device(assigns) do
    %{rooms: rooms, room: room, device: device} = assigns
    {top, rows} = split(device.panel)
    changing? = changing?(device, room)

    # While an activity starts, the keys come in a moment.
    nothing =
      cond do
        silent?(rooms) or (device.state == nil and not room.answering?) -> :no_answer
        device.state == :no_answer -> :device_silent
        device.state == nil and device.keys == [] and not changing? -> :device_off
        true -> nil
      end

    levels = Map.new(device.levels, fn {block, level} -> {block, %{level: level}} end)

    assigns =
      assign(assigns,
        top: top,
        rows: rows,
        changing?: changing?,
        nothing: nothing,
        levels: Map.put(levels, :volume, device.volume)
      )

    ~H"""
    <header class="top-device">
      <.name_key
        to={:devices}
        room={@room}
        label={"#{@device.name}, #{@room.name}, back to the devices"}
        button?={true}
      >
        <span class="device-name">
          <span id="device-name">{@device.name}</span>
          <span :if={not @changing?} class="device-room">{@room.name}</span>
          <.lamps :if={@changing?} class="items-center gap-1 *:size-3.5 *:rounded-[0.3125rem]" />
        </span>
      </.name_key>
      <div :if={@top != [] and !@nothing} class="others">
        <.keys parts={@top} thing={@device} buttons={@buttons} />
      </div>
      <.talk_key />
    </header>
    <.panel
      :if={!@nothing}
      rows={@rows}
      thing={@device}
      buttons={@buttons}
      levels={@levels}
    >
      <:tiles :let={parts}>
        <.things rows={[Tiles.items(@rooms, @room, parts)]} ring={@ring} refused={@refused} />
      </:tiles>
      <.not_taken :if={@not_taken} device={@not_taken} />
    </.panel>
    <.message
      :if={@nothing}
      id="nothing"
      why={@nothing}
      rooms={@rooms}
      room={@room}
      device={@device}
    />
    """
  end

  # The keys of a television change with its activity. Anything else speaks for itself.
  defp changing?(%Device{state: nil}, room), do: Enum.any?(room.tiles, &(&1.state == :changing))
  defp changing?(%Device{state: state}, _room), do: state == :changing

  # ---- Nothing to do

  @doc """
  Over everything, while this page cannot reach the app. The browser shows it, because the app
  cannot.
  """
  def lost(assigns) do
    ~H"""
    <div
      id="lost"
      hidden
      phx-hook="SameApp"
      data-app={System.pid()}
      phx-disconnected={"hidden" |> JS.remove_attribute() |> tell_app("lost")}
      phx-connected={{"hidden", ""} |> JS.set_attribute() |> tell_app("ready")}
      class="fixed inset-0 z-10 bg-(--ground)"
    >
      <div class="frame">
        <.message id="lost-says" why={:no_answer} />
      </div>
    </div>
    """
  end

  # Why a person has nothing to push on one of the pages of a room, or `nil` when there is something. A room can be in the
  # list before its kit is set up, and it can have devices before it has an activity.
  defp nothing(page, rooms, room) do
    cond do
      silent?(rooms) -> :no_answer
      room.panel.rows == [] -> :not_set_up
      not answers?(page, room) -> :no_answer
      page != :devices and room.remote -> nil
      page == :devices and room.lights -> nil
      page |> Tiles.rows(rooms, room) |> Enum.concat() != [] -> nil
      true -> if(page == :devices, do: :no_devices, else: :no_tiles)
    end
  end

  # The lights of a room answer by themselves, also while the rest of its kit is silent.
  defp answers?(:devices, room),
    do: room.answering? or Enum.any?(room.devices, &(&1.state not in [nil, :no_answer]))

  defp answers?(_page, room), do: room.answering?

  # Whether Home Assistant is away. Then nobody can know what a room has, so no room says anything for itself.
  defp silent?(rooms), do: match?([%Room{linked?: false} | _others], rooms)

  # A room with nothing to push has a dim name, and only a screen reader hears why. One that does not answer
  # says so to everybody.
  defp in_short(:not_set_up), do: "Not set up yet"
  defp in_short(:no_answer), do: "Not answering"
  defp in_short(:no_tiles), do: "No activities yet"

  # In the place of the keys.
  attr :id, :string, required: true
  attr :why, :atom, required: true
  attr :rooms, :list, default: []
  attr :room, Room, default: nil, doc: "the room that this page shows"
  attr :device, Device, default: nil, doc: "the device that this page shows"

  defp message(assigns) do
    assigns = assign(assigns, lines: in_full(assigns))

    ~H"""
    <section id={@id} class="grid min-h-0 flex-1 place-content-center px-6 text-center">
      <h1 class="in-turn font-display text-[1.75rem] leading-9 text-balance text-quiet">
        <span :for={line <- @lines}>{line}</span>
      </h1>
    </section>
    """
  end

  # The page has lost the app, or the app has lost the house. Most such gaps are short, so the second line comes only after
  # a moment (`.in-turn` in assets/css/app.css).
  #
  # A name can be anything, eg "The Den" or "Emma's Room". So a sentence puts nothing in front of it.
  defp in_full(%{why: :no_answer, rooms: rooms, room: room}) do
    if room == nil or silent?(rooms),
      do: ["Reconnecting…", "The connection is down."],
      else: ["#{room.name} is not answering."]
  end

  defp in_full(%{why: :not_set_up, room: room}),
    do: ["#{room.name} is not set up yet."]

  defp in_full(%{why: :no_tiles, room: room}),
    do: ["#{room.name} has no activities yet."]

  defp in_full(%{why: :no_devices, room: room}),
    do: ["#{room.name} has no devices yet."]

  defp in_full(%{why: :device_silent, device: device}),
    do: ["#{device.name} is not answering."]

  defp in_full(%{why: :device_off, device: device}) do
    ["#{device.name} is off, or not answering."]
  end
end
