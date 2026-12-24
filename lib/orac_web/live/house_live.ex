defmodule OracWeb.HouseLive do
  @moduledoc """
  The remote of the house, for any screen in it.

  The home page is the remote of one room. The page of the rooms has the tiles of every room, and the
  page of the devices has the devices of every room. A device has a page of its own.

  `Orac.House` says what there is to show and does what a person asks. `OracWeb.Buttons` says
  what a button means. This page keeps what belongs to one screen only: the room and the device that
  it used last, which tile has the ring, and which keys a person holds down.
  """

  use OracWeb, :live_view

  import OracWeb.Chat
  import OracWeb.Panels, only: [of_room: 1]
  import OracWeb.Screens

  require Logger

  alias Orac.{Chat, House}
  alias Orac.House.{Device, Panel, Room}
  alias OracWeb.{Buttons, Layouts, Ring, SentText, Tiles}

  # How long after its text an Apple TV can still say that its field is closed.
  @settles :timer.seconds(1)

  # What the page shows of a house with no room yet.
  @no_room %Room{id: "", name: "Orac", answering?: true, tiles: [], remote: nil, volume: nil}

  @impl true
  def mount(_params, session, socket) do
    # A test gives its own house.
    house = Map.get(session, "house", House.Server)
    if connected?(socket), do: :ok = House.subscribe(house)
    rooms = House.rooms(house)
    room = first_room(rooms, last_room(socket, session))

    {:ok,
     assign(socket,
       house: house,
       house_name: House.name(house),
       rooms: rooms,
       room: room,
       device: nil,
       held: %{},
       page: nil,
       sent: nil,
       made_up?: Layouts.made_up?()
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
  def handle_params(%{"device" => path}, _uri, socket) do
    id = Enum.join(path, "/")

    case Enum.find(socket.assigns.rooms, &page?(&1, id)) do
      nil -> {:noreply, push_patch(socket, to: ~p"/devices")}
      room -> {:noreply, socket |> assign(room: room, device: {room.id, id}) |> open()}
    end
  end

  def handle_params(_params, _uri, socket), do: {:noreply, open(socket)}

  @impl true
  def handle_info({:rooms, rooms}, socket), do: {:noreply, show(socket, rooms)}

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
      do: {:noreply, socket |> assign(not_taken: name) |> push_event("card", %{id: "not-taken"})},
      else: {:noreply, socket}
  end

  # A button of the handheld, or a key of any keyboard, by its code. A button and a finger also bring times
  # (`late` and `held`, assets/js/hands.js). They are for the log alone.
  @impl true
  def handle_event("button_down", %{"code" => code}, socket) do
    action = Buttons.action(screen(socket.assigns), code, buttons(socket.assigns))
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
    do: {:noreply, open_remote(socket, find_room(socket.assigns.rooms, room_id))}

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

  def handle_event("answer", %{"line" => id, "answer" => answer}, socket) do
    answer = if answer == "yes", do: :yes, else: :no
    {:noreply, answer(socket, String.to_integer(id), answer)}
  end

  def handle_event("again", _params, socket) do
    :ok = Chat.clear(socket.assigns.chat_id)
    {:noreply, socket}
  end

  defp answer(socket, id, answer) do
    :ok = Chat.answer(socket.assigns.chat_id, id, answer)
    socket
  end

  defp question(chat),
    do: Enum.find_value(chat.lines, &(match?(%{kind: :ask, answer: nil}, &1) && &1.id))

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
      <p :if={@made_up?} id="made-up">Made-up house: nothing real moves</p>
      <.home
        :if={@page == :home}
        rooms={@rooms}
        room={@room}
        ring={ring(assigns)}
        refused={@refused}
        buttons={buttons(assigns)}
        not_taken={@not_taken}
        sent={@sent}
      />
      <.rooms
        :if={@page == :rooms}
        house={@house_name}
        rooms={@rooms}
        room={@room}
        ring={ring(assigns)}
        refused={@refused}
      >
        <:last :if={@administrator?}>
          <.live_component module={OracWeb.LetIn} id="let-in-tile" />
        </:last>
      </.rooms>
      <.devices
        :if={@page == :devices}
        rooms={@rooms}
        room={@room}
        ring={ring(assigns)}
        refused={@refused}
      />
      <.device
        :if={@page == :device}
        rooms={@rooms}
        room={@room}
        device={open_device(assigns)}
        refused={@refused}
        buttons={buttons(assigns)}
        not_taken={@not_taken}
      />
      <.chat :if={@page == :chat} chat={@chat} room={@room} rooms={@rooms} yes?={@yes?} />
      <.pages page={@page} screen={screen(assigns)} />
    </main>
    <.lost />
    """
  end

  defp screen(%{page: :home, room: %Room{answering?: false}}), do: :no_answer
  defp screen(%{page: :home, room: %Room{remote: nil}}), do: :idle
  defp screen(%{page: :home}), do: :remote
  defp screen(%{page: :chat, chat: chat}), do: if(question(chat), do: :asking, else: :chat)
  defp screen(%{page: page}), do: page

  # While something runs, the arrows of the handheld are the arrows of the remote. So there is no ring.
  defp ring(assigns), do: if(screen(assigns) in [:idle, :rooms, :devices], do: place(assigns))

  defp place(%{page: page}) when page in [:device, :chat], do: nil
  defp place(assigns), do: Ring.place(rows(assigns), [assigns.ring | wanted(assigns)])

  # Where the ring begins. On the page of the devices, that is in the room that this screen used last,
  # at the device that it used last there.
  defp wanted(%{page: :devices, rooms: rooms, room: room, device: device}) do
    {_first, others} = Tiles.rows(rooms, room)
    places = others |> Enum.concat() |> Tiles.places()
    [Enum.find(places, List.first(places), &(&1 == device))]
  end

  defp wanted(%{rooms: rooms, room: room}), do: Ring.wanted(rooms, room)

  defp rows(%{page: page, rooms: rooms, room: room}), do: Ring.rows(page, rooms, room)

  # Whether a device of this room has a page.
  defp page?(room, id),
    do: match?(%Device{panel: %Panel{rows: [_ | _]}}, find_device(room, id))

  # The device that this page is about.
  defp open_device(%{room: room, device: {_room_id, id}}), do: find_device(room, id)

  defp find_device(room, id), do: Enum.find(room.devices, &(&1.id == id))

  # What the keys of this page belong to, as `Orac.House.press/2` takes it.
  defp target(%{page: :device, device: device}), do: device
  defp target(%{room: room}), do: room.id

  # What the keys of this page belong to, and what they look like. The other pages have no keys.
  defp thing(%{page: :device} = assigns), do: open_device(assigns)
  defp thing(%{room: room}), do: of_room(room)

  defp buttons(%{page: page} = assigns) do
    %{panel: panel, has: has} = thing(assigns)
    Buttons.of_panel(if(page == :device, do: :device, else: :remote), panel.rows, has)
  end

  # The first picture of a page comes from the request, and the page then connects.
  defp last_room(socket, session) do
    if connected?(socket),
      do: get_connect_params(socket)["last_room"],
      else: session["last_room"]
  end

  # A screen that has used no room yet begins where something runs. A room with no Off does not count,
  # because something always runs there, eg on a Roku, which never sleeps.
  defp first_room(rooms, last) do
    find_room(rooms, last) || Enum.find(rooms, &started?/1) || List.first(rooms, @no_room)
  end

  defp find_room(rooms, id), do: Enum.find(rooms, &(&1.id == id))

  defp started?(%Room{remote: nil}), do: false
  defp started?(%Room{tiles: tiles}), do: Enum.any?(tiles, & &1.turns_off?)

  # A person can take a room or a device away at any time, in the files of the house. A page of it then shows what is left.
  defp show(%{assigns: %{room: %Room{id: id} = before, sent: sent}} = socket, rooms) do
    case find_room(rooms, id) do
      nil ->
        socket |> assign(rooms: rooms, room: first_room(rooms, nil), sent: nil) |> leave_device()

      now ->
        socket
        |> assign(rooms: rooms, room: now, sent: SentText.change(sent, before, now))
        |> leave_device()
    end
  end

  defp leave_device(%{assigns: %{page: :device, room: room, device: {room_id, id}}} = socket) do
    if room.id == room_id and page?(room, id),
      do: socket,
      else: push_patch(socket, to: ~p"/devices")
  end

  defp leave_device(socket), do: socket

  defp open(socket) do
    socket
    |> forget_word()
    |> assign(page: socket.assigns.live_action, ring: nil, refused: nil, not_taken: nil)
    |> title()
    |> scroll()
  end

  # A person who leaves the remote has seen what became of the text, unless that is still open.
  defp forget_word(%{assigns: %{page: :home, sent: %SentText{word: word}}} = socket)
       when word != :doing,
       do: assign(socket, sent: nil)

  defp forget_word(socket), do: socket

  defp title(%{assigns: assigns} = socket), do: assign(socket, page_title: name(assigns))

  defp name(%{page: :home, room: room}), do: room.name
  defp name(%{page: :rooms}), do: "Rooms"
  defp name(%{page: :devices}), do: "Devices"
  defp name(%{page: :chat}), do: "Talk to Claude"
  defp name(%{page: :device} = assigns), do: open_device(assigns).name

  # While nothing runs in a room, the page then points to its tiles (assets/js/hands.js).
  defp act(nil, _code, socket), do: push_event(socket, "card", %{id: "start-here"})

  # Not every activity has every key, eg only some have channels. The same is true for a device.
  defp act({:key, key}, code, socket) do
    if key in thing(socket.assigns).keys, do: hold(socket, code, key), else: socket
  end

  defp act({:ring, direction}, _code, %{assigns: %{page: :chat}} = socket),
    do: assign(socket, yes?: direction == :right)

  defp act(answer, _code, %{assigns: %{page: :chat, chat: chat, yes?: yes?}} = socket)
       when answer in [:push, :no],
       do: answer(socket, question(chat), if(answer == :push and yes?, do: :yes, else: :no))

  defp act({:ring, direction}, _code, socket) do
    case ring(socket.assigns) do
      nil ->
        socket

      place ->
        socket |> assign(ring: Ring.move(rows(socket.assigns), place, direction)) |> scroll()
    end
  end

  defp act(:push, _code, socket) do
    if place = ring(socket.assigns), do: push_tile(socket, place), else: socket
  end

  # The browser alone can put a person into the field.
  defp act(:type, _code, socket), do: push_event(socket, "type", %{})

  defp act({:room, number}, _code, socket),
    do: open_remote(socket, Enum.at(socket.assigns.rooms, number - 1))

  defp act({:go, :home}, _code, socket), do: push_patch(socket, to: ~p"/")
  defp act({:go, :rooms}, _code, socket), do: push_patch(socket, to: ~p"/rooms")
  defp act({:go, :chat}, _code, socket), do: push_patch(socket, to: ~p"/chat")
  defp act({:go, :devices}, _code, socket), do: push_patch(socket, to: ~p"/devices")

  # A number can stand for no room, and a room can be gone.
  defp open_remote(socket, nil), do: socket
  defp open_remote(socket, room), do: socket |> assign(room: room) |> push_patch(to: ~p"/")

  # A room can have more tiles than fit on a screen. The one with the ring, or the one that runs,
  # must be in sight.
  defp scroll(socket) do
    case place(socket.assigns) do
      nil -> socket
      place -> push_event(socket, "show", %{id: Tiles.dom_id(place)})
    end
  end

  # The tile of a device with a panel opens its page. Any other tile does something in its room.
  defp push_tile(%{assigns: %{rooms: rooms}} = socket, place) do
    case Tiles.at(rooms, place) do
      %Tiles{path: path} when path != nil -> push_patch(socket, to: path)
      %Tiles{of: of} -> do_push(socket, place, of)
      nil -> do_push(socket, place, place)
    end
  end

  defp do_push(socket, place, {room_id, id} = of) do
    house = socket.assigns.house

    case House.push(room_id, id, house) do
      :ok ->
        socket |> assign(ring: place, refused: nil) |> show(House.rooms(house)) |> follow(of)

      {:error, reason} ->
        socket |> assign(ring: place, refused: of) |> log_refusal(id, reason)
    end
  end

  # From the page of the rooms, a push on an activity opens its remote, also when it runs already.
  # Any other tile opens nothing.
  defp follow(%{assigns: %{page: :rooms, rooms: rooms}} = socket, {room_id, id}) do
    with %Room{} = room <- find_room(rooms, room_id),
         %{id: ^id} <- Ring.running(room) do
      open_remote(socket, room)
    else
      _another_tile_or_none -> socket
    end
  end

  defp follow(socket, _of), do: socket

  # A key belongs to the room or the device for which it went down, also when the page shows another
  # one by the time that it comes up. `by` is what holds it: the code of a button, or the key under a
  # finger.
  defp hold(socket, by, key) do
    target = target(socket.assigns)

    case House.press(target, key, socket.assigns.house) do
      :ok -> update(socket, :held, &Map.put(&1, by, {target, key}))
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

  defp log_refusal(socket, what, reason) do
    Logger.warning("The house refused #{what} for #{inspect(target(socket.assigns))}: #{reason}")
    socket
  end
end
