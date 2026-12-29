defmodule OracWeb.Screens do
  @moduledoc """
  The pages: the remote of one room, the tiles of every room, the devices of one room, one device, the settings, and which
  Orac runs. The files, the chat and the devices that are not set up yet have modules of their own (`OracWeb.FileScreens`,
  `OracWeb.Chat` and `OracWeb.SetUpScreens`).

  One rule holds on all of them. What goes on and off has a switch, what opens a page has an arrow, and what shows the picture
  of a camera has a small camera. Only the page of the rooms has neither of the last two, because it has no room for them.

  They draw what `Orac.House` gives them. They hold no list of rooms, tiles or devices, so one that
  is added shows here with no change. Which tiles and keys there are, and in which order, comes from the
  panel of the room (`OracWeb.Tiles`), of the activity and of the device (`OracWeb.Panels`).
  """

  use OracWeb, :html

  import OracWeb.Panels
  import OracWeb.Parts
  import OracWeb.Type

  alias Orac.Chat.Words
  alias Orac.{Clock, HomeAssistant}
  alias Orac.House.{Device, Room, Tile}
  alias OracWeb.{HiddenRooms, Language, Question, Ring, RoomOrder, SentText, Tiles}

  # The pages that have no way of their own at the bottom.
  @pages_of_others %{
    device: :devices,
    settings: :rooms,
    info: :rooms,
    files: :rooms,
    phones: :rooms,
    set_up: :rooms
  }

  @doc "The made-up house says on each page that it is one."
  def made_up(assigns) do
    ~H"""
    <p :if={HomeAssistant.made_up?()} id="made-up">Made-up house: nothing real moves</p>
    """
  end

  @doc """
  The way to the other pages. The page of one device belongs to the devices, and the settings and the files to the rooms. A
  house with only lamps has no remote, and neither has one where nobody has set up anything yet.
  """
  attr :page, :atom, required: true
  attr :rooms, :list, required: true
  attr :room, Room, default: nil, doc: "the room whose devices the way to them opens"
  attr :screen, :atom, required: true, doc: "as `OracWeb.Buttons` names it"

  attr :first_day?, :boolean,
    default: false,
    doc: "as `OracWeb.NewDevices.first_day?/2` says"

  attr :asks?, :boolean,
    default: false,
    doc: "whether the page hears first where a person wants to go, as the event `leave`"

  def pages(%{rooms: rooms, first_day?: first_day?} = assigns) do
    remote = if Tiles.remotes?(rooms) and not first_day?, do: [home: "Remote"], else: []

    assigns =
      assign(assigns,
        here: Map.get(@pages_of_others, assigns.page, assigns.page),
        pages: remote ++ [rooms: "Rooms", devices: "Devices"]
      )

    ~H"""
    <nav id="pages" class="pages">
      <button
        :for={{page, name} <- @pages}
        type="button"
        id={"page-#{page}"}
        phx-click={if @asks?, do: leave(page), else: go(page, @room)}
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
  defp words({:list, screen}), do: words(screen)
  defp words(_screen), do: []

  @doc "The way to the chat, at the top right of each page."
  def talk_key(assigns) do
    ~H"""
    <button
      type="button"
      id="page-chat"
      aria-label="Talk to Orac"
      phx-click={JS.patch(~p"/chat")}
      data-codes={Buttons.codes({:go, :chat})}
      class="talk-key"
    >
      <.icon name="talk" class="h-6" />
      <.button_name action={{:go, :chat}} />
    </button>
    """
  end

  @doc "The way to the settings. It stands beside the way to the chat, on the page of the rooms."
  attr :wrong?, :boolean, required: true, doc: "as for `rooms/1`"

  def settings_key(assigns) do
    ~H"""
    <button
      type="button"
      id="page-settings"
      aria-label={if @wrong?, do: "Settings, a file has a mistake", else: "Settings"}
      phx-click={go(:settings, nil)}
      data-codes={Buttons.codes({:go, :settings})}
      class="talk-key"
    >
      <.icon name="settings" class="h-6" />
      <.button_name action={{:go, :settings}} />
      <.sign :if={@wrong?} mark={:failed} class="at-the-corner" />
    </button>
    """
  end

  attr :wrong?, :boolean, required: true, doc: "as for `rooms/1`"

  # Only an administrator has it, in the settings.
  defp files_key(assigns) do
    ~H"""
    <button
      type="button"
      id="page-files"
      aria-label={if @wrong?, do: "Files, one has a mistake", else: "Files"}
      phx-click={go(:files, nil)}
      class="setting leads files-key"
    >
      <span>Files</span>
      <.sign :if={@wrong?} mark={:failed} />
      <.icon name="more" class="h-6" />
    </button>
    """
  end

  # An administrator has it too, while phones can reach Orac and there is something for a trusted one.
  defp phones_key(assigns) do
    ~H"""
    <button
      type="button"
      id="page-phones"
      phx-click={go(:phones, nil)}
      class="setting leads files-key"
    >
      <span>Trusted phones</span><.icon name="more" class="h-6" />
    </button>
    """
  end

  attr :ring?, :boolean, required: true

  # Each person has it, below the rooms.
  defp info_key(assigns) do
    ~H"""
    <button
      type="button"
      id={Tiles.dom_id(Ring.info())}
      phx-click={JS.patch(~p"/info")}
      data-ring={@ring?}
      data-codes={@ring? && Buttons.codes(:push)}
      class="setting leads"
    >
      <span>Info</span><.icon name="more" class="h-6" />
      <span :if={@ring?} class="ring-name">{Buttons.name(:push)}</span>
    </button>
    """
  end

  defp go(:home, _room), do: JS.patch(~p"/")
  defp go(:rooms, _room), do: JS.patch(~p"/rooms")
  defp go(:settings, _room), do: JS.patch(~p"/settings")
  defp go(:files, _room), do: JS.navigate(~p"/files")
  defp go(:phones, _room), do: JS.navigate(~p"/phones")
  defp go(:devices, room), do: JS.patch(Tiles.path(room))
  defp go(:houses, _room), do: tell_app("houses")

  # The page Files can have a text that nobody has saved yet.
  defp leave(page), do: JS.push("leave", value: %{to: page})

  @doc """
  The page of the house that the event `leave` names. The files and the trusted phones are live pages of their own, so they lead
  there with `push_navigate/2`.
  """
  @spec address(page :: String.t()) :: String.t()
  def address("home"), do: ~p"/"
  def address("rooms"), do: ~p"/rooms"
  def address("devices"), do: ~p"/devices"
  def address("settings"), do: ~p"/settings"

  # A word for the native app, if this page is in one (assets/js/native_app.js).
  defp tell_app(js \\ %JS{}, word), do: JS.dispatch(js, "app", detail: %{word: word})

  @doc """
  The name of the room, the device or the house that a page is about, on the way to another page.

  On the pages of a room, these are two keys: the arrow at the left leads to that other page, and the name brings the
  `room_list/1`. A long push on either of them brings it too (assets/js/hands.js).
  """
  attr :to, :atom, required: true
  attr :room, Room, default: nil, doc: "for the way to the devices: their room"
  attr :label, :string, required: true, doc: "of the way to that page"
  attr :lang, :string, default: nil, doc: "of a name at the start of the label"
  attr :buttons, :any, default: [], doc: "as `OracWeb.Buttons.name/2` takes them"

  attr :button?, :boolean,
    default: false,
    doc: "for a way that the pages at the bottom do not name"

  attr :asks?, :boolean, default: false, doc: "as for `pages/1`"

  attr :list, :atom,
    default: nil,
    doc: "whether the list of the rooms is `:open` or `:closed`, or `nil` on a page without one"

  attr :name, :string, default: nil, doc: "for the key that brings that list"

  attr :name_lang, :string,
    default: nil,
    doc: "the language of that name, where the label does not begin with it"

  slot :inner_block, required: true

  def name_key(%{list: nil} = assigns) do
    ~H"""
    <.way_back
      to={@to}
      room={@room}
      label={@label}
      lang={@lang}
      buttons={@buttons}
      button?={@button?}
      asks?={@asks?}
      class="name-key"
    >
      {render_slot(@inner_block)}
    </.way_back>
    """
  end

  def name_key(assigns) do
    ~H"""
    <div class="name-key" data-list={@list}>
      <.way_back
        to={@to}
        room={@room}
        label={@label}
        lang={@lang}
        buttons={@buttons}
        button?={@button?}
        asks?={@asks?}
        class="light"
      />
      <button
        type="button"
        id="list-key"
        lang={@name_lang || @lang}
        aria-label={"#{@name}, list of the rooms"}
        aria-haspopup="dialog"
        aria-expanded={to_string(@list == :open)}
        phx-click={if @list == :open, do: "close_list", else: "open_list"}
        class="light"
      >
        {render_slot(@inner_block)}
        <.icon name="back" class="opens-list" />
      </button>
    </div>
    """
  end

  attr :to, :atom, required: true
  attr :room, Room, default: nil
  attr :label, :string, required: true
  attr :lang, :string, required: true
  attr :buttons, :any, required: true
  attr :button?, :boolean, required: true
  attr :asks?, :boolean, required: true
  attr :class, :string, required: true
  slot :inner_block

  defp way_back(assigns) do
    ~H"""
    <button
      type="button"
      id={"to-#{@to}"}
      lang={@lang}
      aria-label={@label}
      phx-click={if @asks?, do: leave(@to), else: go(@to, @room)}
      data-codes={Buttons.codes({:go, @to}, @buttons)}
      class={@class}
    >
      <span class="flex flex-none flex-col items-center gap-0.5">
        <.icon name="back" class="h-5" />
        <.button_name :if={@button?} action={{:go, @to}} />
      </span>
      {render_slot(@inner_block)}
    </button>
    """
  end

  # The most letters that the name of the whole house can have beside the logo on a phone.
  @beside_the_logo 8

  @doc """
  The picture and the name of Orac, at the left end of the first line of the page of the rooms. It is no key. On a phone, it is
  only the picture beside a long name.
  """
  attr :beside, :string, default: "", doc: "the name on the key that stands beside it"

  def logo(assigns) do
    assigns = assign(assigns, long?: String.length(assigns.beside) > @beside_the_logo)

    ~H"""
    <img
      id="logo"
      src={~p"/images/logo-on-dark.svg"}
      alt="Orac"
      class={["logo", @long? && "beside-long"]}
    />
    """
  end

  @doc "In the native app, a person with two houses has the way to the other one in the first line of the page of the rooms."
  attr :house, :string, required: true, doc: "the name of the house"

  attr :lang, :string,
    default: nil,
    doc: "the language of that name, as `OracWeb.Language` gives it"

  attr :named?, :boolean, default: true, doc: "whether that name stands on it"

  def houses_key(assigns) do
    ~H"""
    <.name_key to={:houses} label={"#{@house}, change the house"} lang={@lang}>
      <span :if={@named?} class="line-clamp-1">{@house}</span>
    </.name_key>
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

  attr :not_taken, :map,
    default: nil,
    doc:
      "the `device` that did not take the last key (`nil` with no name), and whether that was so `again?`"

  attr :sent, :any, default: nil, doc: "as `OracWeb.SentText` has it"
  attr :texts_kept?, :boolean, default: false, doc: "as `Orac.KeptTexts` says"
  attr :talk?, :boolean, default: true, doc: "whether this house has a Claude to talk to"
  attr :list, :atom, default: nil, doc: "as for `name_key/1`"

  def home(assigns) do
    %{rooms: rooms, room: room} = assigns
    thing = of_room(room)
    away = Tiles.away(rooms, room)

    assigns =
      assign(assigns,
        nothing: nothing(:home, rooms, room),
        away: away,
        by_hand: if(away, do: [], else: by_hand(rooms, room)),
        thing: thing,
        rows: rows(thing.panel),
        text: SentText.field(assigns.sent, room)
      )

    ~H"""
    <header class="top">
      <.name_key
        to={:rooms}
        label={"#{@room.name}, change the room"}
        lang={Language.of_room(@room)}
        list={@list}
        name={@room.name}
      >
        <span id="room-name" class="line-clamp-2">{@room.name}</span>
      </.name_key>
      <div :if={!@nothing} id="tiles" class="tiles-row">
        <.item
          :for={{item, ring?, refused?} <- marked(Tiles.of_remote(@rooms, @room), @ring, @refused)}
          item={item}
          ring?={ring?}
          refused?={refused?}
        />
      </div>
      <.talk_key :if={@talk?} />
    </header>
    <.panel
      :if={!@nothing}
      rows={@rows}
      thing={@thing}
      buttons={@buttons}
      levels={%{volume: @room.volume}}
    >
      <:tiles :let={parts}>
        <.things items={Tiles.items(@rooms, @room, parts)} refused={@refused} />
      </:tiles>
      <:instead_of_numbers :if={@text}>
        <.type
          room_id={@room.id}
          text={@text}
          sent={SentText.word(@sent, @room)}
          kept?={@texts_kept?}
          away?={not @room.answering?}
        />
      </:instead_of_numbers>
      <.away :if={@away} says={why_away(@away)} thing={@thing} />
      <.start_here :if={!@away and !@room.remote} room={@room} />
      <.not_taken :for={{id, names} <- @by_hand} id={id} says={Words.cannot_turn_on(names)} />
      <.not_taken
        :if={!@away && @room.remote && @not_taken}
        says={refusal(@not_taken, "#{@not_taken.device} is not answering.")}
      />
      <.not_taken
        :if={@text && SentText.word(@sent, @room) == :failed}
        id="text-not-taken"
        says={SentText.not_taken(@text)}
      />
    </.panel>
    <.message :if={@nothing} id="nothing" why={@nothing} room={@room} />
    """
  end

  # While nothing runs in a room, no key works, and the tiles come first. A person who tries a dim key, or a
  # button that does nothing then, gets this card for some seconds (assets/js/hands.js). Its arrow points up
  # to the tiles.
  attr :room, Room, required: true

  defp start_here(assigns) do
    ~H"""
    <div class="over-keys">
      <p id="start-here" class="card" data-why hidden>
        <%= if Room.turning_off?(@room) do %>
          <strong>This room is turning off.</strong>
        <% else %>
          <.icon name="point_up" stroke={3} class="h-10" />
          <strong>Push an activity first.</strong>
        <% end %>
      </p>
    </div>
    """
  end

  defp why_away({:no_answer, name}), do: "#{name} is not answering."
  defp why_away({:cannot_turn_on, names}), do: Words.cannot_turn_on(names)

  # While something else in the room can start, each activity that cannot has a card of its own. It shows for some seconds after a
  # push on that tile, and when a start has failed for this reason.
  defp by_hand(rooms, room) do
    for %Tiles{thing: %Tile{cannot_turn_on: [_ | _] = names}, of: of} <-
          Tiles.of_remote(rooms, room),
        do: {Tiles.card_id(of), names}
  end

  # What does not answer keeps its keys, and they are dim until it is back. Mostly that is after some seconds, so nothing on
  # the page moves for it. The card stays for all that time, and a push on a dim key knocks on it. While something else here
  # takes a push, eg the volume of the television or the lamps of a group, the card shows only for some seconds after a push
  # on a dim key.
  attr :says, :string, required: true
  attr :thing, :map, required: true, doc: "what the keys belong to"

  defp away(assigns) do
    parts = List.flatten(assigns.thing.panel.rows)
    tiles? = Enum.any?(parts, &match?({:tile, _id, _word}, &1))
    assigns = assign(assigns, stays?: assigns.thing.keys == [] and not tiles?)

    ~H"""
    <div :if={@stays?} class="over-keys">
      <p id="away" class="card stays" data-why role="alert">
        <.cross />
        <strong>{@says}</strong>
      </p>
    </div>
    <div :if={not @stays?} class="over-keys pointer-events-none">
      <p id="away-now" class="card" data-why hidden>
        <.cross />
        <strong>{@says}</strong>
      </p>
    </div>
    """
  end

  # A key or a text that worked on the screen and not in the room. The card shows for some seconds after each one, and a
  # finger goes through it to the keys, because the next press can work.
  attr :id, :string, default: "not-taken"
  attr :says, :string, required: true

  defp not_taken(assigns) do
    ~H"""
    <div class="over-keys pointer-events-none">
      <p id={@id} class="card" hidden>
        <.cross />
        <strong>{@says}</strong>
      </p>
    </div>
    """
  end

  # The second time in a row says more about the device than about the key.
  defp refusal(%{again?: true, device: device}, not_answering) when device != nil,
    do: not_answering

  defp refusal(not_taken, _not_answering), do: refusal(not_taken)

  # The file of the device can have gone in the meantime, and its name with it.
  defp refusal(%{device: nil}), do: "That did not work."
  defp refusal(%{device: device}), do: "#{device} did not take that."

  defp cross(assigns) do
    ~H"""
    <span class="rounded-md bg-red text-paper"><.icon name="cross" stroke={3} class="h-9" /></span>
    """
  end

  # ---- The rooms

  @doc """
  The tiles of every room. The name of a room opens it. What goes on and off stands beside the name, apart from the
  activities. The empty rooms at the end are small names, and what did not answer when the page opened comes after that. The
  last row has what is not set up yet.

  In the native app, a person with two houses has the way to the other one in the first line.
  """
  attr :house, :string, required: true, doc: "the name of the house"
  attr :rooms, :list, required: true
  attr :shown, :list, required: true, doc: "the rooms that this screen shows"
  attr :room, Room, required: true, doc: "the room of the remote"

  attr :silent, :list,
    required: true,
    doc: "as `OracWeb.Tiles.silent/1` gave it when the page opened"

  attr :ring, :any, required: true
  attr :refused, :any, required: true

  attr :wrong?, :boolean,
    default: false,
    doc: "whether a file has a mistake, for a person who can put it right"

  attr :talk?, :boolean, default: true, doc: "as on the home page"

  slot :not_yet, doc: "the last row"

  def rooms(assigns) do
    {_others, empty} = RoomOrder.split(assigns.shown)

    {empty, others} =
      assigns.shown |> numbered() |> Enum.split_with(fn {room, _} -> room in empty end)

    {whole, others} = Enum.split_with(others, fn {room, _} -> room.house? end)
    last = Tiles.last(assigns.rooms, assigns.silent)
    assigns = assign(assigns, whole: whole, others: others, empty: empty, silent_ones: last)

    ~H"""
    <header class="top-rooms">
      <.logo beside={Enum.map_join(@whole, " ", fn {room, _number} -> room.name end)} />
      <.houses_key
        house={@house}
        lang={Language.of_name(@house, Language.of_home(@rooms))}
        named?={@whole == []}
      />
      <.room_key
        :for={{room, number} <- @whole}
        rooms={@rooms}
        room={room}
        number={number}
        here?={false}
      />
      <.settings_key wrong?={@wrong?} />
      <.talk_key :if={@talk?} />
    </header>
    <section :if={Tiles.linked?(@rooms)} id="rooms" class="rows">
      <.line_of_room
        :for={{room, number} <- @whole ++ @others}
        rooms={@rooms}
        room={room}
        number={number}
        here?={room.id == @room.id and Tiles.remote?(@rooms, room)}
        silent={@silent}
        ring={@ring}
        refused={@refused}
      />
      <div :if={@empty != []} id="empty-rooms" class="empty-rooms">
        <.room_key
          :for={{room, number} <- @empty}
          rooms={@rooms}
          room={room}
          number={number}
          here?={false}
        />
      </div>
      <div :if={@silent_ones != []} id="silent" class="silent">
        <.item
          :for={{item, ring?, refused?} <- marked(@silent_ones, @ring, @refused)}
          item={item}
          form="small"
          ring?={ring?}
          refused?={refused?}
        />
      </div>
      {render_slot(@not_yet)}
    </section>
    <.message :if={not Tiles.linked?(@rooms)} id="nothing" why={:no_answer} />
    <.message :if={@rooms == [] and @not_yet == []} id="nothing" why={:not_set_up} room={@room} />
    """
  end

  @doc "Each room with its number. The whole house comes first, and it has the 0."
  @spec numbered([Room.t()]) :: [{Room.t(), non_neg_integer()}]
  def numbered([%Room{house?: true} | _rooms] = rooms), do: Enum.with_index(rooms, 0)
  def numbered(rooms), do: Enum.with_index(rooms, 1)

  @doc """
  One room on the page of the rooms: its name, what goes on and off beside that, and its activities. The name of the whole
  house is not here, because it is in the first line of that page.
  """
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :number, :integer, required: true, doc: "as `numbered/1` gives it"
  attr :here?, :boolean, required: true, doc: "whether it is the room of the remote"
  attr :silent, :list, required: true, doc: "as for `rooms/1`"
  attr :ring, :any, required: true
  attr :refused, :any, required: true

  def line_of_room(assigns) do
    %{rooms: rooms, room: room, silent: silent} = assigns

    assigns =
      assign(assigns,
        nothing: nothing(:rooms, rooms, room),
        switches: Tiles.switches(rooms, room, silent),
        tiles: Tiles.among_rooms(rooms, room, silent)
      )

    ~H"""
    <section
      :if={not @room.house? or @switches != [] or @tiles != []}
      id={"room-#{@room.id}"}
      role="group"
      aria-label={@room.name}
      class={["row", @room.house? && "whole-house"]}
    >
      <.room_key
        :if={not @room.house?}
        rooms={@rooms}
        room={@room}
        number={@number}
        here?={@here?}
      />
      <p :if={@nothing == :no_tiles} class="sr-only">No activities yet</p>
      <div :if={@tiles != []} class="tiles">
        <.item
          :for={{item, ring?, refused?} <- marked(@tiles, @ring, @refused)}
          item={item}
          ring?={ring?}
          refused?={refused?}
        />
      </div>
      <div :if={@switches != []} class="switches">
        <.item
          :for={{item, ring?, refused?} <- marked(@switches, @ring, @refused)}
          item={item}
          form="small"
          ring?={ring?}
          refused?={refused?}
        />
      </div>
    </section>
    """
  end

  @doc """
  The list of the rooms, below the name of the one that is open. The page behind it is dark, and a push there takes the list
  away. It has the names of the page of the rooms, in the same order and with the same numbers.
  """
  attr :rooms, :list, required: true
  attr :shown, :list, required: true, doc: "as for `rooms/1`"
  attr :room, Room, required: true, doc: "the one that is open"

  attr :devices?, :boolean,
    required: true,
    doc: "whether a person goes from devices to devices, and not from remote to remote"

  attr :ring, :string, required: true, doc: "the id of the room that has the ring"

  def room_list(assigns) do
    ~H"""
    <div
      id="room-list"
      phx-hook="RoomList"
      data-question="rooms"
      phx-mounted={JS.dispatch("list") |> JS.focus(to: "#room-list [data-ring]")}
      phx-remove={JS.dispatch("question") |> JS.dispatch("back", to: "#list-key")}
    >
      <%!-- It comes first, because it says how much of the page the list covered (assets/js/hands.js). --%>
      <button
        type="button"
        id="close-list"
        aria-label="Close"
        tabindex="-1"
        phx-click="close_list"
        class="dark-page"
      ></button>
      <div role="dialog" aria-label="Rooms" class="room-list">
        <ul role="list">
          <li :for={{room, number} <- numbered(@shown)}>
            <.room_key
              rooms={@rooms}
              room={room}
              number={number}
              here?={room.id == @room.id}
              devices?={@devices?}
              ring?={room.id == @ring}
            />
          </li>
        </ul>
      </div>
    </div>
    """
  end

  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :number, :integer, required: true
  attr :here?, :boolean, required: true, doc: "whether it is the open one"
  attr :devices?, :boolean, default: false, doc: "as for `room_list/1`"
  attr :ring?, :boolean, default: false

  # The name of a room opens its remote, or its devices if it has nothing to watch.
  defp room_key(assigns) do
    %{rooms: rooms, room: room, number: number, devices?: devices?, ring?: ring?} = assigns
    remote? = not devices? and Tiles.remote?(rooms, room)
    actions = [{:room, number} | if(ring?, do: [:push], else: [])]

    assigns =
      assign(assigns,
        empty?: Room.empty?(room),
        opens: if(remote?, do: "the remote", else: "the devices"),
        codes: Enum.map_join(actions, " ", &Buttons.codes/1)
      )

    ~H"""
    <button
      type="button"
      id={room_key_id(@room.id)}
      lang={Language.of_room(@room)}
      aria-label={"#{@room.name}, #{if @empty?, do: "empty", else: @opens}"}
      aria-current={@here? && "true"}
      phx-click="room"
      phx-value-room={@room.id}
      data-ring={@ring?}
      data-codes={@codes}
      class={[
        "room-key",
        cond do
          @here? -> "light bg-paper text-ink"
          @empty? -> "empty"
          true -> nil
        end
      ]}
    >
      <span class="line-clamp-2">{@room.name}</span>
      <.button_name action={{:room, @number}} />
      <span :if={@ring?} class="ring-name">{Buttons.name(:push)}</span>
    </button>
    """
  end

  @doc "The id on a page of the key with the name of this room."
  @spec room_key_id(room_id :: String.t()) :: String.t()
  def room_key_id(room_id), do: "remote-#{room_id}"

  # ---- The settings

  @doc """
  What an administrator has first, and then which rooms this screen shows, and in which order. Each of the others can choose for
  itself. The last key leads to the page that says which Orac runs (`info/1`).
  """
  attr :rooms, :list, required: true, doc: "in the order of this screen"
  attr :hidden, :list, required: true, doc: "as `OracWeb.HiddenRooms` has them"
  attr :order, :list, required: true, doc: "as `OracWeb.RoomOrder` has it"

  attr :moving, :string,
    required: true,
    doc: "the id of the room with the `move_card/1`, or `nil`"

  attr :ring, :any, required: true
  attr :files?, :boolean, default: false, doc: "whether this person can open the files"
  attr :phones?, :boolean, default: false, doc: "whether they can open the trusted phones"

  attr :sign_out?, :boolean,
    default: false,
    doc: "whether they have signed in for that, in this browser"

  attr :wrong?, :boolean, default: false, doc: "as for `rooms/1`"
  attr :talk?, :boolean, default: true, doc: "as on the home page"
  slot :let_in, doc: "the switch for the phones and the tablets at home"

  def settings(assigns) do
    assigns = assign(assigns, choice: HiddenRooms.choice(assigns.rooms))

    ~H"""
    <header class="top-room">
      <.name_key to={:rooms} label="Settings, back to the rooms" button?={true}>Settings</.name_key>
      <.talk_key :if={@talk?} />
    </header>
    <section
      id="settings"
      class="settings"
      phx-hook="KeptRooms"
      data-hidden={HiddenRooms.write(@hidden)}
      data-room-order={HiddenRooms.write(@order)}
    >
      <.files_key :if={@files?} wrong?={@wrong?} />
      <.form :if={@sign_out?} for={%{}} id="sign-out" action={~p"/sign-out"} class="grid">
        <button class="setting leads files-key"><span>Sign out</span></button>
      </.form>
      {render_slot(@let_in)}
      <.phones_key :if={@phones?} />
      <h2>
        Rooms on this
        <span class="on-a-phone">phone</span><span class="on-a-tablet">tablet</span><span class="on-a-computer">computer</span>
      </h2>
      <ol id="own-rooms" role="list" class="own-rooms" phx-hook="RoomOrder">
        <li :for={room <- @choice} id={"place-#{room.id}"} data-place={room.id} class="thing">
          <.switch
            id={Tiles.dom_id(HiddenRooms.place(room.id))}
            name={room.name}
            lang={Language.of_room(room)}
            state={if room.id in @hidden, do: :off, else: :on}
            says={if Room.empty?(room), do: "Empty"}
            tile={:setting}
            ring?={HiddenRooms.place(room.id) == @ring}
            class="setting"
            phx-click="show_room"
            phx-value-room={room.id}
          />
          <.handle
            :if={match?([_, _ | _], @choice)}
            room={room}
            ring?={HiddenRooms.place(room.id) == @ring}
            moving?={room.id == @moving}
          />
        </li>
      </ol>
      <.info_key ring?={@ring == Ring.info()} />
    </section>
    """
  end

  attr :room, Room, required: true
  attr :ring?, :boolean, required: true
  attr :moving?, :boolean, required: true

  # A finger drags the room by it (assets/js/room_order.js). A push opens the card that moves the room without a drag.
  defp handle(assigns) do
    ~H"""
    <button
      type="button"
      id={"move-#{@room.id}"}
      aria-label={"Move #{@room.name}"}
      aria-pressed={to_string(@moving?)}
      phx-click="take_room"
      phx-value-room={@room.id}
      data-codes={@ring? && Buttons.codes(:more)}
      class={["more handle", @moving? && "light"]}
    >
      <.icon name="handle" class="h-6" />
      <.button_name :if={@ring?} action={:more} />
    </button>
    """
  end

  @doc """
  The card that moves a room by one place, for a person who does not drag. It stays where it is, so the same key moves the room
  again.
  """
  attr :rooms, :list, required: true, doc: "in the order of this screen"
  attr :id, :string, required: true, doc: "of the room"

  def move_card(%{rooms: rooms, id: id} = assigns) do
    rooms = HiddenRooms.choice(rooms)
    at = Enum.find_index(rooms, &(&1.id == id))
    before = if at > 0, do: Enum.at(rooms, at - 1)

    assigns =
      assign(assigns,
        room: Enum.at(rooms, at),
        keys: [{"up", "left", "Up", before}, {"down", "right", "Down", Enum.at(rooms, at + 1)}],
        now: "#{at + 1} of #{length(rooms)}"
      )

    ~H"""
    <div
      class="over-page"
      phx-mounted={JS.dispatch("question") |> JS.focus_first()}
      phx-remove={
        JS.dispatch("question") |> JS.dispatch("back", to: "[id=#{inspect("move-#{@id}")}]")
      }
    >
      <div id="move" role="dialog" aria-labelledby="move-what" class="ask">
        <p id="move-what" lang={Language.of_room(@room)}>{@room.name}</p>
        <div>
          <button
            :for={{way, on_a_wide_one, word, there} <- @keys}
            type="button"
            id={"move-#{way}"}
            aria-label={word}
            disabled={there == nil}
            phx-click="move_room"
            phx-value-room={@id}
            phx-value-there={there && there.id}
            class="tile bg-ink text-paper"
          >
            <.icon name={way} class="h-7" /><.icon name={on_a_wide_one} class="h-7" />
          </button>
          <button
            type="button"
            id="move-done"
            aria-label="Done"
            phx-click="take_room"
            phx-value-room={@id}
            class="tile bg-edge text-paper"
          >
            <.icon name="tick" stroke={3} class="h-7" />
          </button>
        </div>
        <p class="sr-only" role="status">{@now}</p>
      </div>
    </div>
    """
  end

  @doc "Which Orac runs."
  attr :version, :string, required: true
  attr :commit, :string, required: true, doc: "as `Orac.Build` gives it, so it can be `nil`"
  attr :talk?, :boolean, default: true, doc: "as on the home page"

  def info(assigns) do
    ~H"""
    <header class="top-room">
      <.name_key to={:settings} label="Info, back to the settings" button?={true}>Info</.name_key>
      <.talk_key :if={@talk?} />
    </header>
    <dl id="info" class="facts">
      <dt>Version</dt>
      <dd id="version">{@version}</dd>
      <dt :if={@commit}>Commit</dt>
      <dd :if={@commit} id="commit">{short(@commit)}</dd>
    </dl>
    """
  end

  # As GitHub writes the hash of a commit.
  defp short(hash), do: String.slice(hash, 0, 7)

  # ---- The tiles

  @doc "The tiles of a room or of a panel. One that has more than its push has an arrow beside it."
  attr :items, :list, required: true, doc: "as `OracWeb.Tiles` gives them"
  attr :ring, :any, default: nil
  attr :refused, :any, required: true

  def things(assigns) do
    ~H"""
    <div :for={{item, ring?, refused?} <- marked(@items, @ring, @refused)} class="thing">
      <.item item={item} ring?={ring?} refused?={refused?} arrow?={true} />
      <.more :if={match?(%Tiles{more: more} when more != nil, item)} item={item} ring?={ring?} />
    </div>
    """
  end

  # Each tile, whether the ring is on it, and whether the house has refused the last push on it. LiveView compares each of the
  # three with the one before. So a page sends a tile again only when something of this one is new, also while the ring moves.
  defp marked(items, ring, refused), do: Enum.map(items, &mark(&1, ring, refused))

  defp mark(item, ring, refused),
    do: {item, match?(%Tiles{place: ^ring}, item), match?(%Tiles{of: ^refused}, item)}

  attr :item, Tiles, required: true
  attr :ring?, :boolean, required: true

  defp more(assigns) do
    ~H"""
    <button
      type="button"
      id={"more-" <> Tiles.dom_id(@item.place)}
      lang={@item.lang}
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
  attr :ring?, :boolean, required: true
  attr :refused?, :boolean, required: true
  attr :arrow?, :boolean, default: false, doc: "whether a tile that opens something shows it"

  attr :form, :string,
    default: "tile",
    doc:
      "of a switch: a `tile`, `small` beside the name of a room, or `wide` above what is in a group"

  # Nobody knows this word. The tiles beside it work.
  defp item(%{item: {:unknown, word}} = assigns) do
    assigns = assign(assigns, word: word)

    ~H"""
    <button type="button" class="tile dim" disabled>
      <.tile_name name={@word} />
    </button>
    """
  end

  # Only the native app can show its picture (`OracWeb.AppCameras`).
  defp item(%{item: {:camera, name, lang}} = assigns) do
    assigns = assign(assigns, name: name, lang: lang)

    ~H"""
    <.tile
      name={@name}
      lang={@lang}
      state={nil}
      says="Only in the iPhone app"
      opens={if @arrow?, do: :camera}
      ring?={false}
      class="on-no-page"
      disabled
    />
    """
  end

  # A switch that nobody has named asks what it is, and a push on it opens that question.
  defp item(%{item: %Tiles{} = item, refused?: refused?, arrow?: arrow?} = assigns) do
    asks? = match?(%Tiles{thing: %Device{push: :names}}, item)

    assigns =
      assign(assigns,
        switch?: Tiles.switch?(item),
        asks?: asks?,
        says?: if(asks?, do: not refused?, else: arrow?)
      )

    ~H"""
    <.switch
      :if={@switch?}
      id={Tiles.dom_id(@item.place)}
      name={@item.name}
      lang={@item.lang}
      state={@item.state}
      refused?={@refused?}
      says={says(@item, @form)}
      shines?={@form != "small"}
      ring?={@ring?}
      class={@form}
      {push(@item)}
    />
    <.tile
      :if={not @switch?}
      id={Tiles.dom_id(@item.place)}
      name={@item.name}
      lang={@item.lang}
      shines?={shines?(@item.thing)}
      state={if @refused?, do: :failed, else: @item.state}
      says={if @says?, do: says(@item, @form)}
      why={why(@item)}
      opens={if @arrow?, do: opens(@item)}
      ring?={@ring?}
      class={kind(@item.thing, @asks?)}
      {push(@item)}
    />
    """
  end

  # A device that asks nothing has the shade of the other keys.
  defp kind(%Tile{}, _asks?), do: "activity"
  defp kind(_device, true), do: "on-no-page"
  defp kind(_device, false), do: nil

  defp opens(%Tiles{thing: %Device{push: :looks}}), do: :camera
  defp opens(%Tiles{path: path}), do: if(path, do: :page)

  defp shines?(%Tile{turns_off?: true}), do: false
  defp shines?(_any_other), do: true

  # What a person sees below the name.
  defp says(%Tiles{thing: %Device{push: :names}}, _form), do: "What is it?"
  defp says(%Tiles{thing: %Tile{cannot_turn_on: [_ | _]}}, _form), do: nil
  defp says(%Tiles{state: :no_answer}, _form), do: "Not answering"

  defp says(%Tiles{state: :on, thing: %Device{off_at: %{} = time}}, "tile"),
    do: "On " <> Words.until(time, Clock.now())

  defp says(_item, _form), do: nil

  # What a screen reader hears on the tile. The others see the card on the remote.
  defp why(%Tiles{thing: %Tile{cannot_turn_on: [_ | _] = names}}),
    do: Words.cannot_turn_on(names)

  defp why(_item), do: nil

  defp push(%Tiles{path: nil, place: {room_id, id}}),
    do: %{"phx-click": "push", "phx-value-room": room_id, "phx-value-tile": id}

  defp push(%Tiles{path: path}), do: %{"phx-click": JS.patch(path)}

  # ---- The devices

  @doc """
  The devices of one room, each with its tile. All lights of the room together stand above the lights, and each group above
  what is in it.
  """
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :silent, :list, required: true, doc: "as for `rooms/1`"
  attr :ring, :any, required: true
  attr :refused, :any, required: true
  attr :buttons, :list, required: true, doc: "as on the home page"
  attr :not_taken, :map, default: nil, doc: "as on the home page"
  attr :talk?, :boolean, default: true, doc: "as on the home page"
  attr :list, :atom, default: nil, doc: "as for `name_key/1`"

  def devices(assigns) do
    assigns = assign(assigns, nothing: nothing(:devices, assigns.rooms, assigns.room))

    ~H"""
    <header class="top-room">
      <.name_key
        to={:rooms}
        label={"#{@room.name}, change the room"}
        lang={Language.of_room(@room)}
        list={@list}
        name={@room.name}
      >
        <span id="room-name" class="line-clamp-2">{@room.name}</span>
      </.name_key>
      <.talk_key :if={@talk?} />
    </header>
    <.things_of_room
      :if={!@nothing}
      rooms={@rooms}
      room={@room}
      silent={@silent}
      ring={@ring}
      refused={@refused}
      buttons={@buttons}
    >
      <.not_taken :if={@not_taken} says={refusal(@not_taken)} />
    </.things_of_room>
    <.message :if={@nothing} id="nothing" why={@nothing} room={@room} />
    """
  end

  @doc "The same without the head of the page."
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :silent, :list, required: true, doc: "as for `rooms/1`"
  attr :ring, :any, required: true
  attr :refused, :any, required: true
  attr :buttons, :list, required: true, doc: "as on the home page"
  slot :inner_block, doc: "what stands over the tiles"

  def things_of_room(assigns) do
    %{rooms: rooms, room: room, silent: silent, ring: ring, refused: refused} = assigns
    parts = Tiles.parts(rooms, room, silent)
    parts = for {group, items} <- parts, do: {mark(group, ring, refused), items}
    assigns = assign(assigns, parts: parts)

    ~H"""
    <section id="devices" class="room-things">
      <div class="parts">
        <section :for={{{group, ring?, refused?}, items} <- @parts} class="part">
          <.lights
            :if={group && Tiles.all_lights?(group, @room)}
            thing={of_lights(group.thing)}
            buttons={@buttons}
          >
            <.item item={group} form="wide" ring?={ring?} refused?={refused?} />
          </.lights>
          <div :if={group && not Tiles.all_lights?(group, @room)} class="together">
            <.item item={group} form="wide" ring?={ring?} refused?={refused?} />
            <.more :if={group.more} item={group} ring?={ring?} />
          </div>
          <div :if={items != []} class="things">
            <.things items={items} ring={@ring} refused={@refused} />
          </div>
        </section>
      </div>
      {render_slot(@inner_block)}
    </section>
    """
  end

  @doc "One device: its panel, with the first row beside its name if there is room for it."
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :device, Device, required: true
  attr :buttons, :list, required: true, doc: "as on the home page"
  attr :ring, :any, default: nil, doc: "on one of its tiles, if it has some"
  attr :refused, :any, required: true, doc: "as on the home page"
  attr :not_taken, :map, default: nil, doc: "as on the home page"
  attr :talk?, :boolean, default: true, doc: "as on the home page"
  attr :list, :atom, default: nil, doc: "as for `name_key/1`"

  def device(assigns) do
    %{rooms: rooms, room: room, device: device} = assigns
    {top, rows} = split(device.panel)
    changing? = changing?(device, room)

    # While an activity starts, the keys come in a moment.
    nothing =
      cond do
        not Tiles.linked?(rooms) -> :no_answer
        device.keys != [] or changing? -> nil
        device.cannot_turn_on? -> :cannot_turn_on
        device.state == nil -> :device_off
        true -> nil
      end

    assigns =
      assign(assigns,
        top: top,
        rows: rows,
        changing?: changing?,
        nothing: nothing,
        silent?: device.state == :no_answer,
        levels: levels(device)
      )

    ~H"""
    <header class="top-device">
      <.name_key
        to={:devices}
        room={@room}
        label={"#{@device.name}, #{@room.name}, back to the devices"}
        lang={Language.of_name(@device.name, @room.language)}
        button?={true}
        list={@list}
        name={"#{@device.name}, #{@room.name}"}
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
      <.talk_key :if={@talk?} />
    </header>
    <.panel
      :if={!@nothing}
      rows={@rows}
      thing={@device}
      buttons={@buttons}
      levels={@levels}
    >
      <:tiles :let={parts}>
        <.things items={Tiles.items(@rooms, @room, parts)} ring={@ring} refused={@refused} />
      </:tiles>
      <.away :if={@silent?} says="Not answering." thing={@device} />
      <.not_taken :if={!@silent? && @not_taken} says={refusal(@not_taken, "Not answering.")} />
    </.panel>
    <.message :if={@nothing} id="nothing" why={@nothing} room={@room} device={@device} />
    """
  end

  # The keys of a television change with its activity. Anything else speaks for itself.
  defp changing?(%Device{state: nil}, room), do: Enum.any?(room.tiles, &(&1.state == :changing))
  defp changing?(%Device{state: state}, _room), do: state == :changing

  # ---- A question

  @doc """
  The question over the lower end of its page. The page says when the card comes and goes, because the second one of two quick
  taps must not push what is there by then (assets/js/hands.js).

  A screen reader goes to the card, and from there back to what the person pushed.
  """
  attr :question, Question, required: true

  def question_card(assigns) do
    ~H"""
    <div
      class="over-page"
      phx-mounted={JS.dispatch("question") |> JS.focus_first()}
      phx-remove={JS.dispatch("question") |> JS.dispatch("back", to: pushed(@question.about))}
    >
      <.ask
        to={@question.text}
        text={@question.text}
        says={@question.says}
        answers={@question.answers}
        yes?={@question.yes?}
        alike?={@question.alike?}
      />
    </div>
    """
  end

  defp pushed({:push, place}), do: "[id=#{inspect(Tiles.dom_id(place))}]"
  defp pushed({:key, _target, key}), do: "[data-key=#{inspect(to_string(key))}]"
  defp pushed(:delete), do: "#delete"
  defp pushed({:phone, id}), do: "#remove-#{id}"
  defp pushed(:changed), do: "#save"
  defp pushed({:panel, _this_one, _every_one}), do: "#change-panel"
  defp pushed({:leave, _way}), do: "#to-files, #to-room"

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
  # list before it has a device, and it can have devices before it has an activity. With no room at all, the page has the name
  # of Orac at its top.
  defp nothing(page, rooms, room) do
    cond do
      not Tiles.linked?(rooms) -> :no_answer
      rooms == [] -> :not_set_up
      Room.empty?(room) -> :no_devices
      page != :devices and room.remote -> nil
      something?(page, rooms, room) -> nil
      true -> if(page == :devices, do: :no_devices, else: :no_tiles)
    end
  end

  defp something?(:home, rooms, room), do: Tiles.of_remote(rooms, room) != []
  defp something?(:devices, rooms, room), do: Tiles.parts(rooms, room, []) != []

  defp something?(:rooms, rooms, room),
    do: Tiles.among_rooms(rooms, room, []) ++ Tiles.switches(rooms, room, []) != []

  @doc "Why a page has nothing to show, in the place of its keys."
  attr :id, :string, required: true
  attr :why, :atom, required: true
  attr :room, Room, default: nil, doc: "the room that this page shows"
  attr :device, Device, default: nil, doc: "the device, on its own page"

  def message(assigns) do
    assigns = assign(assigns, lines: in_full(assigns))

    ~H"""
    <section id={@id} class="grid min-h-0 flex-1 place-content-center px-6 text-center">
      <h1 class="in-turn font-display text-[1.75rem] leading-9 text-balance text-quiet">
        <span :for={line <- Enum.drop(@lines, -1)}>{line}</span>
        <span role={@why == :no_answer && "alert"}>{List.last(@lines)}</span>
      </h1>
    </section>
    """
  end

  # The page has lost the app, or the app has lost the house. Most such gaps are short, so the first line comes after a moment,
  # and the second one after some seconds (`.in-turn` in assets/css/app.css).
  #
  # A name can be anything, eg "The Den" or "Emma's Room". So a sentence puts nothing in front of it. The name of a thing can
  # also be a plural, eg "Lights". It is at the top of the page, so the lines about a thing leave it out.
  defp in_full(%{why: :no_answer}), do: ["Reconnecting…", "The connection is down."]

  # Orac does not know yet what Home Assistant has. That is mostly over before a person can read a word about it.
  defp in_full(%{why: :reading}), do: ["", "Reconnecting…"]

  defp in_full(%{why: :not_set_up, room: room}),
    do: ["#{room.name} is not set up yet."]

  defp in_full(%{why: :no_tiles, room: room}),
    do: ["#{room.name} has no activities yet."]

  defp in_full(%{why: :no_devices, room: room}),
    do: ["#{room.name} has no devices yet."]

  defp in_full(%{why: :device_off}), do: ["Off, or not answering."]

  defp in_full(%{why: :cannot_turn_on, device: %Device{name: name}}),
    do: [Words.cannot_turn_on([name])]
end
