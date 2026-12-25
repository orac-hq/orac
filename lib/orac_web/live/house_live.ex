defmodule OracWeb.HouseLive do
  @moduledoc """
  The remote of the house, for any screen in it.

  The home page is the remote of one room. The page of the rooms has the tiles of every room, and the
  page of the devices has the devices of one room. A device has a page of its own. In the settings, a person chooses which
  rooms this screen shows, and in which order.

  `Orac.House` says what there is to show and does what a person asks. `OracWeb.Buttons` says
  what a button means. This page keeps what belongs to one screen only: the room and the device that
  it used last, which tile has the ring, and which keys a person holds down.

  `room` is the room of the remote, and `here` is the room whose devices the page shows. They differ only for a room with
  nothing to watch, eg a porch with a light: the remote then stays where it was.
  """

  use OracWeb, :live_view

  import OracWeb.Chat
  import OracWeb.Panels, only: [of_lights: 1, of_room: 1]
  import OracWeb.Screens

  require Logger

  alias Orac.{Chat, Editor, Files, House, KeptTexts}
  alias Orac.HomeAssistant.SignIn
  alias Orac.House.{Device, Panel, Room}

  alias OracWeb.{
    AppKeys,
    Buttons,
    Doors,
    HiddenRooms,
    Question,
    Ring,
    RoomOrder,
    SentText,
    Tiles
  }

  # How long after its text an Apple TV can still say that its field is closed.
  @settles :timer.seconds(1)

  # How long a question waits for its answer. One of Claude waits as long (Orac.Chat).
  @question_waits :timer.minutes(1)

  # What the page shows of a house with no room yet.
  @no_room %Room{id: "", name: "Orac", answering?: true, tiles: [], remote: nil, volume: nil}

  @impl true
  def mount(_params, session, %{assigns: %{person: person}} = socket) do
    # A test gives its own house, its own files and its own folder.
    house = Map.get(session, "house", House.Server)
    files = Map.get(session, "files", Files.Server)
    texts = Map.get_lazy(session, "texts", &KeptTexts.folder/0)
    if connected?(socket), do: :ok = House.subscribe(house)
    if connected?(socket) and person.administrator?, do: :ok = Editor.subscribe(files)
    kept = if connected?(socket), do: get_connect_params(socket), else: session
    hidden = HiddenRooms.read(kept["hidden"])
    order = HiddenRooms.read(kept["room_order"])
    rooms = house |> House.rooms() |> RoomOrder.sort(order)
    room = first_room(rooms, hidden, kept["last_room"])

    {:ok,
     assign(socket,
       house: house,
       house_name: House.name(house),
       rooms: rooms,
       hidden: hidden,
       order: order,
       moving: nil,
       silent: Tiles.silent(rooms),
       room: room,
       here: room,
       device: nil,
       held: %{},
       page: nil,
       question: nil,
       asked: nil,
       from_the_app: nil,
       sent: nil,
       texts_kept?: KeptTexts.kept?(texts),
       files: files,
       wrong?: person.administrator? and Editor.wrong?(files),
       let_in?: person.administrator? and Doors.inside?()
     )
     |> open_chat()}
  end

  # The chat belongs to the tab of the browser, and only the connected page knows which one that is.
  defp open_chat(socket) do
    with true <- connected?(socket),
         <<_::binary-size(32)>> = id <- get_connect_params(socket)["chat"] do
      assign(socket, chat_id: id, chat: Chat.open(id), yes?: false)
    else
      _no_chat_yet -> assign(socket, chat_id: nil, chat: %Chat{}, yes?: false)
    end
  end

  @impl true
  def handle_params(%{"id" => [_ | _] = path}, _uri, socket) do
    rooms = socket.assigns.rooms
    id = Enum.join(path, "/")

    case {find_room(rooms, id), Enum.find(rooms, &page?(&1, id))} do
      {%Room{} = room, _device} ->
        {:noreply, socket |> enter(room) |> open(:devices)}

      {nil, %Room{} = room} ->
        {:noreply, socket |> enter(room) |> assign(device: {room.id, id}) |> open(:device)}

      {nil, nil} ->
        {:noreply, push_patch(socket, to: ~p"/devices", replace: true)}
    end
  end

  def handle_params(_params, _uri, %{assigns: assigns} = socket) do
    %{rooms: rooms, room: room, live_action: page} = assigns

    if page == :home and not Tiles.remotes?(rooms),
      do: {:noreply, push_patch(socket, to: ~p"/rooms", replace: true)},
      else: {:noreply, socket |> enter(room) |> open(page)}
  end

  defp enter(%{assigns: %{rooms: rooms, room: before}} = socket, room),
    do: assign(socket, here: room, room: if(Tiles.remote?(rooms, room), do: room, else: before))

  @impl true
  def handle_info({:rooms, rooms}, socket), do: {:noreply, show(socket, rooms)}

  # Only an administrator hears of the files.
  def handle_info(:files_changed, socket),
    do: {:noreply, assign(socket, wrong?: Editor.wrong?(socket.assigns.files))}

  # A push on a tile that runs already leaves the tile as it is, so the page itself marks it.
  def handle_info({:push_not_taken, room_id, tile_id, _name}, socket),
    do: {:noreply, assign(socket, refused: {room_id, tile_id})}

  # The ring of a new question starts on the no.
  def handle_info({:chat, chat}, socket) do
    yes? = socket.assigns.yes? and question(chat) == question(socket.assigns.chat)
    {:noreply, assign(socket, chat: chat, yes?: yes?)}
  end

  # The page can have sent a text to another room by now.
  def handle_info(
        {:text, room_id, word},
        %{assigns: %{sent: %SentText{room_id: room_id, word: :doing} = sent}} = socket
      ) do
    sent = %{sent | word: word}
    Process.send_after(self(), {:settled, sent}, @settles)
    socket = assign(socket, sent: sent)

    case word do
      :ok -> {:noreply, push_event(socket, "typed", %{})}
      :failed -> {:noreply, push_event(socket, "card", %{id: "text-not-taken"})}
    end
  end

  def handle_info({:text, _room_id, _word}, socket), do: {:noreply, socket}

  def handle_info({:settled, sent}, %{assigns: %{sent: sent}} = socket),
    do: {:noreply, assign(socket, sent: %{sent | settling?: false})}

  def handle_info({:settled, _an_older_one}, socket), do: {:noreply, socket}

  # The keys on the page can belong to something else by now.
  def handle_info({:not_taken, target, _key, name}, socket) do
    if target == target(socket.assigns),
      do: {:noreply, not_taken(socket, name)},
      else: {:noreply, socket}
  end

  # Else the card would stand there for hours, and then one tap would do what needs two.
  def handle_info({:nobody_answered, asked}, %{assigns: %{asked: asked}} = socket),
    do: {:noreply, assign(socket, question: nil)}

  def handle_info({:nobody_answered, _an_older_question}, socket), do: {:noreply, socket}

  # A key that went out after a yes.
  def handle_info({:tapped, _ref, {:not_taken, name}}, socket),
    do: {:noreply, not_taken(socket, name)}

  def handle_info({:tapped, _ref, :taken}, socket), do: {:noreply, socket}

  # A button of the handheld, or a key of any keyboard, by its code. A button and a finger also bring times
  # (`late` and `held`, assets/js/hands.js). They are for the log alone.
  @impl true
  def handle_event("button_down", %{"code" => code}, socket) do
    action = Buttons.action(with_question(socket.assigns), code, buttons(socket.assigns))
    {:noreply, act(action, code, socket)}
  end

  def handle_event("button_up", %{"code" => code}, socket), do: {:noreply, let_go(socket, code)}

  # A finger on a key. The keys of the page can be others by now.
  def handle_event("press", %{"key" => name}, socket) do
    case Enum.find(thing(socket.assigns).has, &(to_string(&1) == name)) do
      nil -> {:noreply, log_refusal(socket, name, :no_such_key)}
      key -> {:noreply, hold(socket, name, key)}
    end
  end

  def handle_event("release", %{"key" => name}, socket), do: {:noreply, let_go(socket, name)}

  # A key that repeats is still down, under a finger or by a button.
  def handle_event("still", %{"key" => name}, socket), do: {:noreply, still_down(socket, name)}
  def handle_event("still", %{"code" => code}, socket), do: {:noreply, still_down(socket, code)}

  def handle_event("push", %{"room" => room_id, "tile" => id}, socket),
    do: {:noreply, push_tile(socket, {room_id, id})}

  def handle_event("room", %{"room" => room_id}, socket),
    do: {:noreply, open_room(socket, find_room(socket.assigns.rooms, room_id))}

  def handle_event("show_room", %{"room" => room_id}, socket),
    do: {:noreply, switch_room(socket, room_id)}

  def handle_event("take_room", %{"room" => room_id}, socket),
    do: {:noreply, take_room(socket, room_id)}

  # The card stays, because a person can want to go further.
  def handle_event("move_room", %{"room" => room_id, "there" => there}, socket),
    do: {:noreply, move_room(socket, room_id, there)}

  # A finger has dragged it.
  def handle_event("drop_room", %{"room" => room_id, "there" => there}, socket),
    do: {:noreply, socket |> assign(moving: nil) |> move_room(room_id, there)}

  def handle_event("say", %{"words" => words}, socket) do
    %{chat_id: id, room: room, house: house} = socket.assigns
    taken? = Chat.say(id, words, room.id, house) == :ok
    {:reply, %{taken: taken?}, socket}
  end

  # One text at a time, because the word of the house does not say which one it is for.
  def handle_event("type", _params, %{assigns: %{sent: %SentText{word: :doing}}} = socket),
    do: {:noreply, socket}

  # The text can be a password. So no part of it goes into the log, and it does not stay here.
  def handle_event("type", %{"text" => text}, socket) do
    %{room: room, house: house} = socket.assigns

    case House.send_text(room.id, text, house) do
      :ok ->
        {:noreply, assign(socket, sent: %SentText{room_id: room.id, word: :doing})}

      {:error, reason} ->
        sent = %SentText{room_id: room.id, word: :failed, settling?: false}

        {:noreply,
         socket
         |> assign(sent: sent)
         |> push_event("card", %{id: "text-not-taken"})
         |> log_refusal("a text", reason)}
    end
  end

  def handle_event(
        "answer",
        %{"to" => id, "answer" => word},
        %{assigns: %{page: :chat}} = socket
      ),
      do: {:noreply, answer_claude(socket, String.to_integer(id), yes_or_no(word))}

  # An answer is for the question that the person saw, and that one can be over by now.
  def handle_event("answer", %{"to" => text, "answer" => word}, socket) do
    case socket.assigns.question do
      %Question{text: ^text} -> {:noreply, answer(socket, yes_or_no(word))}
      _another_or_none -> {:noreply, socket}
    end
  end

  # A push on a key of the native app, eg on the Lock Screen, that needs a yes. The page with the thing shows the question. So
  # the person then sees what the answer does.
  def handle_event("ask", %{"id" => id} = push, %{assigns: %{rooms: rooms}} = socket) do
    case AppKeys.question(id, turn(push["turn"]), rooms) do
      {:ok, room, about} ->
        {:noreply, socket |> assign(from_the_app: about) |> show_thing(room, id)}

      :error ->
        {:noreply, socket}
    end
  end

  def handle_event("again", _params, socket) do
    :ok = Chat.clear(socket.assigns.chat_id)
    {:noreply, socket}
  end

  defp turn("on"), do: :power_on
  defp turn("off"), do: :power_off
  defp turn(nil), do: nil

  defp yes_or_no("yes"), do: :yes
  defp yes_or_no("no"), do: :no

  defp answer_claude(socket, id, answer) do
    :ok = Chat.answer(socket.assigns.chat_id, id, answer)
    socket
  end

  defp question(chat),
    do: Enum.find_value(chat.lines, &(match?(%{kind: :ask, answer: nil}, &1) && &1.id))

  # The page can hear of a change a moment late. So it asks for what is so now, before the question and again before the
  # push.
  defp ask(socket, about) do
    socket = show_now(socket)
    asked = make_ref()
    Process.send_after(self(), {:nobody_answered, asked}, @question_waits)
    assign(socket, question: Question.new(about, socket.assigns.rooms), asked: asked)
  end

  defp answer(socket, :no), do: assign(socket, question: nil)

  defp answer(socket, :yes) do
    socket = show_now(socket)

    case socket.assigns.question do
      %Question{about: about} -> socket |> assign(question: nil) |> confirm(about)
      nil -> socket
    end
  end

  defp confirm(socket, {:push, place}) do
    %Tiles{of: of} = Tiles.at(socket.assigns.rooms, place)
    do_push(socket, place, of, &House.confirm_push/3)
  end

  defp confirm(socket, {:key, target, key}) do
    case House.confirm_tap(target, key, socket.assigns.house) do
      {:ok, _ref} -> socket
      {:error, reason} -> log_refusal(socket, key, reason)
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id="hands" phx-hook="Hands" data-codes={Buttons.codes()} hidden></div>
    <main
      id="screen"
      class="frame"
      phx-hook="LastRoom"
      data-room={@room.id}
      data-screen={screen(assigns)}
    >
      <.made_up />
      <.home
        :if={@page == :home}
        rooms={@rooms}
        room={@room}
        ring={ring(assigns)}
        refused={@refused}
        buttons={buttons(assigns)}
        not_taken={@not_taken}
        sent={@sent}
        texts_kept?={@texts_kept?}
      />
      <.rooms
        :if={@page == :rooms}
        house={@house_name}
        rooms={@rooms}
        shown={HiddenRooms.shown(@rooms, @hidden)}
        room={@room}
        silent={@silent}
        ring={ring(assigns)}
        refused={@refused}
        wrong?={@wrong?}
      />
      <.settings
        :if={@page == :settings}
        rooms={@rooms}
        hidden={@hidden}
        order={@order}
        moving={@moving}
        ring={ring(assigns)}
        files?={@person.administrator?}
        sign_out?={@person.administrator? and SignIn.possible?()}
        wrong?={@wrong?}
      >
        <:let_in :if={@let_in?}>
          <.live_component module={OracWeb.LetIn} id="let-in-tile" />
        </:let_in>
      </.settings>
      <.devices
        :if={@page == :devices}
        rooms={@rooms}
        room={@here}
        silent={@silent}
        ring={ring(assigns)}
        refused={@refused}
        buttons={buttons(assigns)}
        not_taken={@not_taken}
      />
      <.device
        :if={@page == :device}
        rooms={@rooms}
        room={@here}
        device={open_device(assigns)}
        ring={ring(assigns)}
        refused={@refused}
        buttons={buttons(assigns)}
        not_taken={@not_taken}
      />
      <.chat :if={@page == :chat} chat={@chat} room={@room} rooms={@rooms} yes?={@yes?} />
      <.move_card :if={@moving} rooms={@rooms} id={@moving} />
      <.question_card :if={@question} question={@question} />
      <.pages page={@page} rooms={@rooms} room={@here} screen={with_question(assigns)} />
    </main>
    <.lost />
    """
  end

  defp screen(%{page: :home, room: %Room{answering?: false}}), do: :no_answer
  defp screen(%{page: :home, room: %Room{remote: nil}}), do: :idle
  defp screen(%{page: :home}), do: :remote
  defp screen(%{page: :chat, chat: chat}), do: if(question(chat), do: :asking, else: :chat)

  # The arrows of the handheld go to the tiles of a group. A remote needs them for itself.
  defp screen(%{page: :device} = assigns) do
    parts = List.flatten(open_device(assigns).panel.rows)
    tiles? = Enum.any?(parts, &match?({:tile, _id, _word}, &1))
    if tiles? and {:block, :remote} not in parts, do: :group, else: :device
  end

  defp screen(%{page: page}), do: page

  defp with_question(%{question: nil, moving: nil} = assigns), do: screen(assigns)
  defp with_question(%{question: nil} = assigns), do: {:card, screen(assigns)}
  defp with_question(assigns), do: {:question, screen(assigns)}

  # While something runs, the arrows of the handheld are the arrows of the remote. So there is no ring. An open question has
  # the ring for itself.
  defp ring(%{question: %Question{}}), do: nil

  defp ring(assigns),
    do: if(screen(assigns) in [:idle, :rooms, :settings, :devices, :group], do: place(assigns))

  defp place(%{page: :chat}), do: nil
  defp place(assigns), do: Ring.place(rows(assigns), [assigns.ring | wanted(assigns)])

  # Where the ring begins. On the page of the devices of a room, that is at the one that this screen used last.
  defp wanted(%{page: :devices, device: device}), do: [device]

  defp wanted(%{page: page, rooms: rooms, room: room}) when page in [:home, :rooms],
    do: Ring.wanted(rooms, room)

  defp wanted(_assigns), do: []

  defp rows(%{page: :home, rooms: rooms, room: room}), do: Ring.of_remote(rooms, room)

  defp rows(%{page: :rooms, rooms: rooms, hidden: hidden, silent: silent}),
    do: Ring.among_rooms(rooms, HiddenRooms.shown(rooms, hidden), silent)

  defp rows(%{page: :settings, rooms: rooms}), do: Ring.settings(HiddenRooms.choice(rooms))

  defp rows(%{page: :devices, rooms: rooms, here: here, silent: silent}),
    do: Ring.devices(rooms, here, silent)

  defp rows(%{page: :device, rooms: rooms, here: here} = assigns),
    do: Ring.of_panel(open_device(assigns).panel, rooms, here)

  # Whether a device of this room has a page.
  defp page?(room, id),
    do: match?(%Device{panel: %Panel{rows: [_ | _]}}, find_device(room, id))

  # The device that this page is about.
  defp open_device(%{here: here, device: {_room_id, id}}), do: find_device(here, id)

  defp find_device(room, id), do: Enum.find(room.devices, &(&1.id == id))

  # What the keys of this page belong to, as `Orac.House.press/2` takes it.
  defp target(%{page: :device, device: device}), do: device
  defp target(%{page: :devices, here: here}), do: {here.id, here.lights}
  defp target(%{room: room}), do: room.id

  # What the keys of this page belong to, and what they look like. The other pages have no keys.
  defp thing(%{page: :device} = assigns), do: open_device(assigns)
  defp thing(%{page: :devices, here: here}), do: here |> find_device(here.lights) |> of_lights()
  defp thing(%{room: room}), do: of_room(room)

  # While a question is open, no button works a key. So the keys show none.
  defp buttons(%{question: %Question{}}), do: []

  defp buttons(%{page: page} = assigns) do
    %{panel: panel, has: has} = thing(assigns)
    screen = if page in [:devices, :device], do: screen(assigns), else: :remote
    Buttons.of_panel(screen, panel.rows, has)
  end

  # The room of the remote. A screen that has used no room yet begins in one that it shows, and where something runs. A room
  # with no Off does not count for that, because something always runs there, eg on a Roku, which never sleeps.
  defp first_room(rooms, hidden, last) do
    remotes = Enum.filter(rooms, &Tiles.remote?(rooms, &1))
    shown = HiddenRooms.shown(remotes, hidden)

    find_room(remotes, last) || Enum.find(shown, &started?/1) || List.first(shown ++ remotes) ||
      List.first(rooms, @no_room)
  end

  defp find_room(rooms, id), do: Enum.find(rooms, &(&1.id == id))

  defp started?(%Room{remote: nil}), do: false
  defp started?(%Room{tiles: tiles}), do: Enum.any?(tiles, & &1.turns_off?)

  defp show_now(socket), do: show(socket, House.rooms(socket.assigns.house))

  # A person can take a room or a device away at any time, in the files of the house. Its page then gives way to another one.
  defp show(%{assigns: %{room: before, here: here, sent: sent}} = socket, rooms) do
    %{hidden: hidden, order: order, moving: moving} = socket.assigns
    rooms = RoomOrder.sort(rooms, order)
    now = first_room(rooms, hidden, before.id)
    sent = if now.id == before.id, do: SentText.change(sent, before, now)

    socket
    |> hear_again(rooms)
    |> assign(rooms: rooms, room: now, here: find_room(rooms, here.id) || now, sent: sent)
    |> assign(moving: if(find_room(rooms, moving), do: moving))
    |> update(:question, &Question.keep(&1, rooms))
    |> leave(here.id)
  end

  # While Home Assistant is away, everything is silent, and the page shows no tile. So this is the first moment that says which
  # things do not answer.
  defp hear_again(%{assigns: %{rooms: [%Room{linked?: false} | _others]}} = socket, rooms),
    do: assign(socket, silent: Tiles.silent(rooms))

  defp hear_again(socket, _rooms), do: socket

  defp leave(%{assigns: %{page: page, here: here, device: device, rooms: rooms}} = socket, before) do
    cond do
      page == :home and not Tiles.remotes?(rooms) ->
        push_patch(socket, to: ~p"/rooms")

      page == :devices and here.id != before ->
        push_patch(socket, to: Tiles.path(here))

      page == :device and not page?(here, elem(device, 1)) ->
        push_patch(socket, to: Tiles.path(here))

      true ->
        socket
    end
  end

  defp open(socket, page) do
    socket
    |> forget_word()
    |> assign(page: page, ring: nil, refused: nil, not_taken: nil, question: nil, moving: nil)
    |> assign(silent: Tiles.silent(socket.assigns.rooms))
    |> title()
    |> scroll()
    |> ask_for_the_app()
  end

  defp ask_for_the_app(%{assigns: %{from_the_app: nil}} = socket), do: socket

  defp ask_for_the_app(%{assigns: %{from_the_app: about}} = socket),
    do: socket |> assign(from_the_app: nil) |> ask(about)

  # A person who leaves the remote has seen what became of the text, unless that is still open.
  defp forget_word(%{assigns: %{page: :home, sent: %SentText{word: word}}} = socket)
       when word != :doing,
       do: assign(socket, sent: nil)

  defp forget_word(socket), do: socket

  defp title(%{assigns: assigns} = socket), do: assign(socket, page_title: name(assigns))

  defp name(%{page: :home, room: room}), do: room.name
  defp name(%{page: :rooms}), do: "Rooms"
  defp name(%{page: :settings}), do: "Settings"
  defp name(%{page: :devices}), do: "Devices"
  defp name(%{page: :chat}), do: "Talk to Orac"
  defp name(%{page: :device} = assigns), do: open_device(assigns).name

  # While nothing runs in a room, the page then points to its tiles (assets/js/hands.js).
  defp act(nil, _code, %{assigns: %{question: nil}} = socket),
    do: push_event(socket, "card", %{id: "start-here"})

  defp act(nil, _code, socket), do: socket

  # Not every activity has every key, eg only some have channels. The same is true for a device.
  defp act({:key, key}, code, socket) do
    if key in thing(socket.assigns).keys, do: hold(socket, code, key), else: socket
  end

  defp act({:ring, direction}, _code, %{assigns: %{page: :chat}} = socket),
    do: assign(socket, yes?: direction == :right)

  defp act(answer, _code, %{assigns: %{page: :chat, chat: chat, yes?: yes?}} = socket)
       when answer in [:push, :no],
       do:
         answer_claude(socket, question(chat), if(answer == :push and yes?, do: :yes, else: :no))

  defp act({:ring, side}, _code, %{assigns: %{question: %Question{}}} = socket),
    do: update(socket, :question, &%{&1 | yes?: side == :right})

  defp act(answer, _code, %{assigns: %{question: %Question{yes?: yes?}}} = socket)
       when answer in [:push, :no],
       do: answer(socket, if(answer == :push and yes?, do: :yes, else: :no))

  # The arrows move the room that a person has taken to where the ring would go. Any other button of a tile puts it down.
  defp act({:ring, direction}, _code, %{assigns: %{moving: id}} = socket) when id != nil do
    {_settings, there} = Ring.move(rows(socket.assigns), HiddenRooms.place(id), direction)
    move_room(socket, id, there)
  end

  defp act(action, _code, %{assigns: %{moving: id}} = socket)
       when id != nil and action in [:push, :more, :no],
       do: take_room(socket, id)

  defp act({:ring, direction}, _code, socket) do
    case ring(socket.assigns) do
      nil ->
        socket

      place ->
        socket |> assign(ring: Ring.move(rows(socket.assigns), place, direction)) |> scroll()
    end
  end

  defp act(:push, _code, %{assigns: %{page: page}} = socket) do
    case ring(socket.assigns) do
      nil -> socket
      {_settings, room_id} when page == :settings -> switch_room(socket, room_id)
      place -> push_tile(socket, place)
    end
  end

  defp act(:more, _code, %{assigns: %{page: :settings}} = socket) do
    case ring(socket.assigns) do
      nil -> socket
      {_settings, room_id} -> take_room(socket, room_id)
    end
  end

  # In a tile that has no more than its push, nothing opens.
  defp act(:more, _code, %{assigns: %{rooms: rooms}} = socket) do
    with {_room_id, _id} = place <- ring(socket.assigns),
         %Tiles{path: path, more: more} when path != nil or more != nil <- Tiles.at(rooms, place) do
      push_patch(socket, to: path || more)
    else
      _nothing_more -> socket
    end
  end

  # The browser alone can put a person into the field.
  defp act(:type, _code, socket), do: push_event(socket, "type", %{})

  # A number can stand for no room.
  defp act({:room, number}, _code, %{assigns: %{rooms: rooms, hidden: hidden}} = socket) do
    case rooms |> HiddenRooms.shown(hidden) |> numbered() |> List.keyfind(number, 1) do
      nil -> socket
      {room, _number} -> open_room(socket, room)
    end
  end

  defp act({:go, :home}, _code, socket), do: push_patch(socket, to: ~p"/")
  defp act({:go, :rooms}, _code, socket), do: push_patch(socket, to: ~p"/rooms")
  defp act({:go, :chat}, _code, socket), do: push_patch(socket, to: ~p"/chat")
  defp act({:go, :settings}, _code, socket), do: push_patch(socket, to: ~p"/settings")

  defp act({:go, :devices}, _code, socket),
    do: push_patch(socket, to: Tiles.path(socket.assigns.here))

  # The remote then leaves a room that this screen does not show any more.
  defp switch_room(%{assigns: %{rooms: rooms, hidden: hidden, room: room}} = socket, id) do
    hidden = HiddenRooms.switch(hidden, id)
    room = if room.id in hidden, do: first_room(rooms, hidden, nil), else: room
    place = HiddenRooms.place(id)
    assign(socket, hidden: hidden, room: room, here: room, ring: place, moving: nil)
  end

  # A push on the handle of a room takes it, so that a person can move it without a drag. The next one puts it down.
  defp take_room(%{assigns: %{moving: id}} = socket, id), do: assign(socket, moving: nil)

  defp take_room(%{assigns: %{rooms: rooms}} = socket, id) do
    if find_room(HiddenRooms.choice(rooms), id),
      do: socket |> assign(moving: id, ring: HiddenRooms.place(id)) |> scroll(),
      else: socket
  end

  defp move_room(%{assigns: %{house: house, order: order}} = socket, id, there) do
    rooms = House.rooms(house)

    socket
    |> assign(order: RoomOrder.move(order, rooms, id, there), ring: HiddenRooms.place(id))
    |> show(rooms)
    |> scroll()
  end

  # Its remote, or its devices if it has nothing to watch. A room can be gone by now.
  defp open_room(socket, nil), do: socket

  defp open_room(%{assigns: %{rooms: rooms}} = socket, room) do
    if Tiles.remote?(rooms, room),
      do: socket |> assign(room: room) |> push_patch(to: ~p"/"),
      else: push_patch(socket, to: Tiles.path(room))
  end

  # The page that has the tile of this thing. An activity is on the remote of its room.
  defp show_thing(socket, room, id) do
    if find_device(room, id),
      do: push_patch(socket, to: Tiles.path(room)),
      else: open_room(socket, room)
  end

  # A room can have more tiles than fit on a screen. The one with the ring, or the one that runs,
  # must be in sight.
  defp scroll(socket) do
    case place(socket.assigns) do
      nil -> socket
      place -> push_event(socket, "show", %{id: Tiles.dom_id(place)})
    end
  end

  # The tile of a device with a panel opens its page. Any other tile does something in its room, unless it says already that
  # it does not answer.
  defp push_tile(%{assigns: %{rooms: rooms}} = socket, place) do
    socket = assign(socket, question: nil)

    case Tiles.at(rooms, place) do
      %Tiles{path: path} when path != nil -> push_patch(socket, to: path)
      %Tiles{state: :no_answer} -> assign(socket, ring: place)
      %Tiles{of: of} -> do_push(socket, place, of)
      nil -> do_push(socket, place, place)
    end
  end

  defp do_push(socket, place, {room_id, id} = of, push \\ &House.push/3) do
    house = socket.assigns.house

    case push.(room_id, id, house) do
      :ok ->
        socket |> assign(ring: place, refused: nil) |> show_now() |> follow(of)

      {:error, :asks} ->
        socket |> assign(ring: place, refused: nil) |> ask({:push, place})

      {:error, reason} ->
        socket |> assign(ring: place, refused: of) |> log_refusal(id, reason)
    end
  end

  # From any page but its own, a push on an activity opens the remote, also when the activity runs already. Any other tile
  # opens nothing.
  defp follow(%{assigns: %{page: page, rooms: rooms}} = socket, {room_id, id})
       when page != :home do
    with %Room{} = room <- find_room(rooms, room_id),
         %{id: ^id} <- Ring.running(room) do
      open_room(socket, room)
    else
      _another_tile_or_none -> socket
    end
  end

  defp follow(%{assigns: %{page: :home}} = socket, _of), do: socket

  # A key belongs to the room or the device for which it went down, also when the page shows another
  # one by the time that it comes up. `by` is what holds it: the code of a button, or the key under a
  # finger.
  defp hold(socket, by, key) do
    target = target(socket.assigns)
    socket = assign(socket, question: nil)

    case House.press(target, key, socket.assigns.house) do
      :ok -> update(socket, :held, &Map.put(&1, by, {target, key}))
      {:error, :asks} -> ask(socket, {:key, target, key})
      {:error, reason} -> log_refusal(socket, key, reason)
    end
  end

  # The word can come after its release, or for a key that the house refused. Then nothing is held.
  defp still_down(socket, by) do
    with {target, key} <- socket.assigns.held[by],
         do: :ok = House.still_down(target, key, socket.assigns.house)

    socket
  end

  defp let_go(socket, by) do
    {hold, held} = Map.pop(socket.assigns.held, by)

    with {target, key} <- hold, do: :ok = House.release(target, key, socket.assigns.house)
    assign(socket, held: held)
  end

  defp not_taken(socket, name),
    do: socket |> assign(not_taken: name) |> push_event("card", %{id: "not-taken"})

  defp log_refusal(socket, what, reason) do
    Logger.warning("The house refused #{what} for #{inspect(target(socket.assigns))}: #{reason}")
    socket
  end
end
