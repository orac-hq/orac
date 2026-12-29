defmodule OracWeb.HouseLive do
  @moduledoc """
  The remote of the house, for any screen in it.

  The home page is the remote of one room. The page of the rooms has the tiles of every room that this screen shows, and the
  page of the devices has the devices of one room. A device has a page of its own. In the settings, a person chooses which
  rooms this screen shows, and in which order. They lead to the page that says which Orac runs. The talk with Claude is a page
  here too (`OracWeb.Chat`).

  `Orac.House` says what there is to show and does what a person asks. `OracWeb.Buttons` says
  what a button means. This page keeps what belongs to one screen only: the room and the device that
  it used last, which tile has the ring, and which keys a person holds down. `OracWeb.SettingUp` keeps the questions about
  the devices that are not set up yet.

  `room` is the room of the remote, and `here` is the room whose devices the page shows. They differ only for a room with
  nothing to watch, eg a porch with a light: the remote then stays where it was.

  The page can hear of a change a moment late, and a question can stand there for a while. So the page asks the house for what
  is so now, once before the question and once more before the push that follows the yes. A yes counts only for the question
  that the person saw. What a person types for a television can be a password. So no part of it goes into the log, and it does
  not stay in the page.

  A push on the name of the room brings a list of the rooms. While it is open, `choosing` is the id of the room that has
  the ring in it. Else it is `nil`. So a page that connects again has no list.
  """

  use OracWeb, :live_view

  import OracWeb.Chat
  import OracWeb.Panels, only: [group?: 1, of_lights: 1, of_room: 1]
  import OracWeb.Screens
  import OracWeb.SetUpScreens, except: [lamps: 1]

  require Logger

  alias Orac.{Build, Chat, Editor, Files, HomeAssistant, House, KeptTexts, Phones, SetUp}
  alias Orac.HomeAssistant.SignIn
  alias Orac.House.{Device, Key, Panel, Room}
  alias OracWeb.{AppCameras, AppKeys, Buttons, Doors, HiddenRooms, Language, NewDevices}
  alias OracWeb.{Question, Ring, RoomOrder, SentText, SettingUp, SetUpScreens, Tiles}

  # How long after its text an Apple TV can still say that its field is closed.
  @settles :timer.seconds(1)

  # Two keys that a device did not take in this time count as two in a row, also when it took one between them.
  @in_a_row :timer.seconds(10)

  # What the page shows of a house with no room yet.
  @no_room %Room{id: "", name: "Orac", answering?: true, tiles: [], remote: nil, volume: nil}

  @impl true
  def mount(_params, session, %{assigns: %{person: person}} = socket) do
    # A test gives its own house, its own files, phones, folder, commit and clock, and it answers for Home Assistant.
    house = Map.get(session, "house", House.Server)
    files = Map.get(session, "files", Files.Server)
    phones = Map.get(session, "phones", Phones.Server)
    ask = Map.get(session, "ask", &HomeAssistant.ask/2)
    texts = Map.get_lazy(session, "texts", &KeptTexts.folder/0)
    talk? = Map.get_lazy(session, "talk?", &Chat.possible?/0)
    cameras? = Map.get(session, "cameras?", false)
    commit = Map.get_lazy(session, "commit", &Build.commit/0)
    clock = Map.get(session, "clock", &Process.send_after(self(), &1, &2))

    if connected?(socket) do
      :ok = House.subscribe_with_cameras(house)
      :ok = SetUp.subscribe(files)
      :ok = Phones.subscribe(phones)
    end

    kept = if connected?(socket), do: get_connect_params(socket), else: session
    hidden = HiddenRooms.read(kept["hidden"])
    order = HiddenRooms.read(kept["room_order"])
    rooms = house |> AppCameras.rooms(cameras?) |> RoomOrder.sort(order)
    room = first_room(rooms, hidden, kept["last_room"])

    {:ok,
     assign(socket,
       house: house,
       house_name: House.name(house),
       cameras?: cameras?,
       rooms: rooms,
       hidden: hidden,
       order: order,
       moving: nil,
       choosing: nil,
       silent: Tiles.silent(rooms),
       room: room,
       here: room,
       device: nil,
       held: %{},
       tapped: %{},
       page: nil,
       question: nil,
       too_long?: false,
       asked: nil,
       from_the_app: nil,
       sent: nil,
       texts_kept?: KeptTexts.kept?(texts),
       talk?: talk?,
       files: files,
       ask: ask,
       clock: clock,
       set_up: nil,
       sign_in?: false,
       wrong?: wrong?(person, files),
       let_in?: person.administrator? and Doors.inside?(),
       phones: phones,
       phones?: false,
       commit: commit
     )
     |> SettingUp.hear()
     |> open_chat()}
  end

  # Only an administrator hears that a file has a mistake.
  defp wrong?(person, files), do: person.administrator? and Editor.wrong?(files)

  # The chat belongs to the tab of the browser, and only the connected page knows which one that is.
  defp open_chat(socket) do
    with true <- connected?(socket),
         <<_::binary-size(32)>> = id <- get_connect_params(socket)["chat"] do
      assign(socket, chat_id: id, chat: Chat.open(id), yes?: false)
    else
      _no_chat_yet -> assign(socket, chat_id: nil, chat: %Chat{}, yes?: false)
    end
  end

  # Only this page has an `id` in its path. Behind the `?` of any page, a strange link can have one too.
  @impl true
  def handle_params(%{"id" => [_ | _] = path}, _uri, %{assigns: %{rooms: rooms} = now} = socket)
      when now.live_action == :devices do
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

  def handle_params(_params, _uri, %{assigns: %{live_action: :set_up, room: room}} = socket),
    do: {:noreply, socket |> enter(room) |> open(:set_up) |> SettingUp.begin()}

  def handle_params(_params, _uri, %{assigns: assigns} = socket) do
    %{rooms: rooms, room: room, live_action: page} = assigns

    if page == :home and (assigns.first_day? or not Tiles.remotes?(rooms)),
      do: {:noreply, push_patch(socket, to: ~p"/rooms", replace: true)},
      else: {:noreply, socket |> enter(room) |> open(page)}
  end

  defp enter(%{assigns: %{rooms: rooms, room: before}} = socket, room),
    do: assign(socket, here: room, room: if(Tiles.remote?(rooms, room), do: room, else: before))

  @impl true
  def handle_info({:rooms, rooms}, %{assigns: %{cameras?: cameras?}} = socket),
    do: {:noreply, show(socket, AppCameras.for_a_page(rooms, cameras?))}

  def handle_info(:files_changed, %{assigns: %{files: files, person: person}} = socket) do
    socket = assign(socket, wrong?: wrong?(person, files))
    {:noreply, socket |> SettingUp.hear() |> SettingUp.look()}
  end

  def handle_info(:phones_changed, socket), do: {:noreply, lead_to_phones(socket)}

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
    socket.assigns.clock.({:settled, sent}, @settles)
    socket = assign(socket, sent: sent)

    case word do
      :ok -> {:noreply, push_event(socket, "typed", %{})}
      :failed -> {:noreply, show_card(socket, "text-not-taken")}
    end
  end

  def handle_info({:text, _room_id, _word}, socket), do: {:noreply, socket}

  def handle_info({:settled, sent}, %{assigns: %{sent: sent}} = socket),
    do: {:noreply, assign(socket, sent: %{sent | settling?: false})}

  def handle_info({:settled, _an_older_one}, socket), do: {:noreply, socket}

  def handle_info({:not_taken, target, _key, name}, socket),
    do: {:noreply, not_taken(socket, target, name)}

  # Else the card would stand there for hours, and then one tap would do what needs two.
  def handle_info({:nobody_answered, asked}, %{assigns: %{asked: asked}} = socket),
    do: {:noreply, assign(socket, question: nil)}

  def handle_info({:nobody_answered, _an_older_question}, socket), do: {:noreply, socket}

  # A key that went out after a yes.
  def handle_info({:tapped, ref, result}, %{assigns: %{tapped: tapped}} = socket) do
    {target, tapped} = Map.pop!(tapped, ref)
    socket = assign(socket, tapped: tapped)

    case result do
      :taken -> {:noreply, socket}
      {:not_taken, {:hidden, name}} -> {:noreply, not_taken(socket, target, name)}
      {:not_taken, name} -> {:noreply, not_taken(socket, target, name)}
    end
  end

  @impl true
  def handle_async({:set_up, ref}, result, socket),
    do: {:noreply, SettingUp.done(socket, ref, result)}

  # A button of the handheld, or a key of any keyboard, by its code. A button and a finger also bring times
  # (`late` and `held`, assets/js/hands.js). They are for the log alone.
  @impl true
  def handle_event("button_down", %{"code" => code} = button, %{assigns: assigns} = socket) do
    action = Buttons.action(with_question(assigns), code, buttons(assigns))

    cond do
      not saw?(button, assigns) -> {:noreply, socket}
      card?(assigns) -> {:noreply, act_on_card(action, code, socket)}
      list(assigns) == :open -> {:noreply, act_on_list(action, code, socket)}
      true -> {:noreply, act(action, code, socket)}
    end
  end

  def handle_event("button_up", %{"code" => code}, socket), do: {:noreply, let_go(socket, code)}

  # A finger on a key. The keys of the page can be others by now.
  def handle_event("press", %{"key" => name}, socket) do
    case Enum.find(thing(socket.assigns).has, &(to_string(&1) == name)) do
      nil -> {:noreply, log_refusal(socket, Key.for_log(name), :no_such_key)}
      key -> {:noreply, hold(socket, name, key)}
    end
  end

  def handle_event("release", %{"key" => name}, socket), do: {:noreply, let_go(socket, name)}

  # A key that repeats is still down, under a finger or by a button.
  def handle_event("still", %{"key" => name}, socket), do: {:noreply, still_down(socket, name)}
  def handle_event("still", %{"code" => code}, socket), do: {:noreply, still_down(socket, code)}

  def handle_event("push", %{"room" => room_id, "tile" => id}, socket),
    do: {:noreply, push_tile(socket, {room_id, id})}

  # From the page of the rooms, or from the list of them.
  def handle_event("room", %{"room" => room_id}, socket),
    do: {:noreply, change_room(socket, find_room(socket.assigns.rooms, room_id))}

  def handle_event("open_list", _params, socket), do: {:noreply, open_list(socket)}
  def handle_event("close_list", _params, socket), do: {:noreply, close_list(socket)}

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
    said = Chat.say(id, words, room.id, house)
    {:reply, %{taken: said == :ok}, assign(socket, too_long?: said == {:error, :too_long})}
  end

  def handle_event("stop", _params, socket) do
    :ok = Chat.stop(socket.assigns.chat_id)
    {:noreply, socket}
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
         |> show_card("text-not-taken")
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

      {:error, reason} ->
        {:noreply, log_refusal(socket, inspect(id), reason)}
    end
  end

  def handle_event("again", _params, socket) do
    :ok = Chat.clear(socket.assigns.chat_id)
    {:noreply, socket}
  end

  def handle_event(event, params, socket)
      when event in ~w(answer_about next_device name_room tick_lamps save_lamps close_card),
      do: {:noreply, SettingUp.handle(event, params, socket)}

  # A person who pushes a button twice means the same thing both times. So a push counts only for the card about a new device,
  # or the list of the rooms, that the page showed then. That one can be over by now, or it was not there yet.
  defp saw?(%{"question" => id}, assigns), do: id == over_the_page(assigns)

  # A page that is open since before an update does not say it.
  defp saw?(_button, _assigns), do: true

  # As the page has it in `data-question`.
  defp over_the_page(assigns) do
    cond do
      card?(assigns) -> NewDevices.id(assigns.set_up)
      list(assigns) == :open -> "rooms"
      true -> nil
    end
  end

  # The ways to the other pages work there too.
  defp act_on_card({:go, _page} = way, code, socket), do: act(way, code, socket)
  defp act_on_card(nil, _code, socket), do: socket
  defp act_on_card(action, _code, socket), do: SettingUp.button(socket, action)

  defp turn("on"), do: :power_on
  defp turn("off"), do: :power_off
  defp turn(nil), do: nil

  defp yes_or_no("yes"), do: :yes
  defp yes_or_no("no"), do: :no

  defp answer_claude(socket, id, answer) do
    :ok = Chat.answer(socket.assigns.chat_id, id, answer)
    socket
  end

  defp question(chat), do: with(%{id: id} <- Chat.question(chat), do: id)

  # The page can hear of a change a moment late. So it asks for what is so now, before the question and again before the
  # push.
  defp ask(socket, about) do
    socket = show_now(socket)
    asked = make_ref()
    # As long as a question of Claude.
    socket.assigns.clock.({:nobody_answered, asked}, Chat.time_to_answer(:page))
    question = Question.new(about, socket.assigns.rooms)
    assign(socket, question: question, asked: asked, choosing: nil)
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

  defp confirm(%{assigns: assigns} = socket, {:key, target, key}) do
    case House.confirm_tap(target, key, assigns.house) do
      # After a push on the Lock Screen, `target` is one device on the page of its room. So it does not say which page this is.
      {:ok, ref} -> assign(socket, tapped: Map.put(assigns.tapped, ref, target(assigns)))
      {:error, reason} -> log_refusal(socket, Key.for_log(key), reason)
    end
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, shown: shown(assigns), card?: card?(assigns))
    assigns = assign(assigns, values: values(assigns))

    ~H"""
    <div id="hands" phx-hook="Hands" data-codes={Buttons.taken(screen(assigns))} hidden></div>
    <main
      id="screen"
      class="frame"
      phx-hook="LastRoom"
      data-room={@room.id}
      data-screen={screen(assigns)}
    >
      <.made_up />
      <.first_day
        :if={@shown in [:first_day, :reading]}
        house={@house_name}
        language={Language.of_home(@rooms)}
        waiting={@waiting}
        way={SettingUp.way(@person)}
        sign_in?={@sign_in?}
        trouble={@flash["error"]}
        wrong?={@wrong?}
      />
      <.home
        :for={{:home, ring, buttons, list} <- @values}
        rooms={@rooms}
        room={@room}
        ring={ring}
        refused={@refused}
        buttons={buttons}
        not_taken={@not_taken}
        sent={@sent}
        texts_kept?={@texts_kept?}
        talk?={@talk?}
        list={list}
      />
      <.rooms
        :for={{:rooms, ring} <- @values}
        house={@house_name}
        rooms={@rooms}
        shown={HiddenRooms.shown(@rooms, @hidden)}
        room={@room}
        silent={@silent}
        ring={ring}
        refused={@refused}
        wrong?={@wrong?}
        talk?={@talk?}
      >
        <:not_yet :if={not_yet?(assigns)}>
          <.not_yet waiting={@waiting} ring?={ring == NewDevices.place()} />
        </:not_yet>
      </.rooms>
      <SetUpScreens.lamps
        :if={@shown == :lamps}
        run={@set_up}
        language={Language.of_home(@rooms)}
      />
      <.settings
        :for={{:settings, ring} <- @values}
        rooms={@rooms}
        hidden={@hidden}
        order={@order}
        moving={@moving}
        ring={ring}
        files?={@person.administrator?}
        phones?={@phones?}
        sign_out?={@person.administrator? and SignIn.possible?()}
        wrong?={@wrong?}
        talk?={@talk?}
      >
        <:let_in :if={@let_in?}>
          <.live_component module={OracWeb.LetIn} id="let-in-tile" person={@person} ask={@ask} />
        </:let_in>
      </.settings>
      <.info :if={@shown == :info} version={Build.version()} commit={@commit} talk?={@talk?} />
      <.devices
        :for={{:devices, ring, buttons, list} <- @values}
        rooms={@rooms}
        room={@here}
        silent={@silent}
        ring={ring}
        refused={@refused}
        buttons={buttons}
        not_taken={@not_taken}
        talk?={@talk?}
        list={list}
      />
      <.device
        :for={{:device, device, ring, buttons, list} <- @values}
        rooms={@rooms}
        room={@here}
        device={device}
        ring={ring}
        refused={@refused}
        buttons={buttons}
        not_taken={@not_taken}
        talk?={@talk?}
        list={list}
      />
      <.chat
        :for={{:chat, list} <- @values}
        chat={@chat}
        room={@room}
        rooms={@rooms}
        yes?={@yes?}
        too_long?={@too_long?}
        list={list}
      />
      <.room_list
        :if={list(assigns) == :open}
        rooms={@rooms}
        shown={HiddenRooms.shown(@rooms, @hidden)}
        room={named(assigns)}
        devices?={@page in [:devices, :device]}
        ring={chosen(assigns)}
      />
      <.move_card :if={@moving} rooms={@rooms} id={@moving} />
      <.question_card :if={@question} question={@question} />
      <.card
        :if={@card?}
        run={@set_up}
        language={Language.of_home(@rooms)}
        ring={SettingUp.ring(@set_up)}
        close={SettingUp.close_by_hand(@page)}
        from={@ring || NewDevices.place()}
      />
      <.not_yours :if={@shown in [:home, :rooms, :devices, :device] and not @person.administrator?} />
      <.pages
        :if={@shown not in [:first_day, :reading, :lamps]}
        page={@page}
        rooms={@rooms}
        first_day?={@first_day?}
        room={@here}
        screen={with_question(assigns)}
      />
    </main>
    <.lost />
    """
  end

  # What a person sees at the address of this page. On the first day, a page of the rooms has nothing else to show, and before
  # Orac has read what Home Assistant has, it can say nothing at all. The questions about new devices lie over the page of the
  # rooms, and one of them needs a page for itself.
  defp shown(%{page: page, rooms: rooms} = assigns) when page in [:home, :rooms, :devices] do
    cond do
      assigns.first_day? and Tiles.linked?(rooms) -> :first_day
      rooms == [] and not assigns.nothing? -> :reading
      true -> page
    end
  end

  defp shown(%{page: :set_up, set_up: %{question: :lamps}, rooms: rooms}),
    do: if(Tiles.linked?(rooms), do: :lamps, else: :rooms)

  defp shown(%{page: :set_up}), do: :rooms
  defp shown(%{page: page}), do: page

  # What the functions of this module give to the screen of a page. LiveView takes such a value as new each time, and then the
  # page sends each of its tiles again when one lamp changes. But it compares an entry of a list with the one before. So this
  # is a list, with one entry at most.
  defp values(%{shown: shown} = assigns) when shown in [:home, :devices],
    do: [{shown, ring(assigns), buttons(assigns), list(assigns)}]

  defp values(%{shown: shown} = assigns) when shown in [:rooms, :settings],
    do: [{shown, ring(assigns)}]

  defp values(%{shown: :device} = assigns),
    do: [{:device, open_device(assigns), ring(assigns), buttons(assigns), list(assigns)}]

  defp values(%{shown: :chat} = assigns), do: [{:chat, list(assigns)}]
  defp values(_assigns), do: []

  # While Home Assistant is away, no answer can count. The card comes back with it. A question about a push comes first.
  defp card?(%{set_up: nil}), do: false
  defp card?(%{set_up: %{question: :lamps}}), do: false
  defp card?(%{question: question, rooms: rooms}), do: question == nil and Tiles.linked?(rooms)

  defp not_yet?(%{person: person, waiting: waiting, rooms: rooms}),
    do: person.administrator? and waiting != [] and Tiles.linked?(rooms)

  # The list of the rooms below the name of the room, as `OracWeb.Screens.name_key/1` takes it. With no other room to go to,
  # there is none. While Home Assistant is away, the page of the rooms has no room either.
  defp list(%{rooms: rooms, choosing: choosing} = assigns) do
    cond do
      shown(assigns) not in [:home, :devices, :device, :chat] -> nil
      not Tiles.linked?(rooms) or other_rooms(assigns) == [] -> nil
      choosing == nil -> :closed
      true -> :open
    end
  end

  defp other_rooms(%{rooms: rooms, hidden: hidden} = assigns) do
    %Room{id: id} = named(assigns)
    rooms |> HiddenRooms.shown(hidden) |> Enum.reject(&(&1.id == id))
  end

  # The room whose name stands at the top of this page.
  defp named(%{page: page, here: here}) when page in [:devices, :device], do: here
  defp named(%{room: room}), do: room

  # The room that has the ring in that list. It can be gone by now.
  defp chosen(%{choosing: id} = assigns), do: assigns |> rows_of_list() |> Ring.place([id])

  defp rows_of_list(%{rooms: rooms, hidden: hidden}),
    do: rooms |> HiddenRooms.shown(hidden) |> Ring.list()

  # The page as `OracWeb.Buttons` names it.
  defp screen(assigns), do: assigns |> shown() |> screen(assigns)

  defp screen(:home, %{room: %Room{answering?: false}}), do: :no_answer
  defp screen(:home, %{room: %Room{remote: nil}}), do: :idle
  defp screen(:home, _something_runs), do: :remote
  defp screen(:chat, %{chat: chat}), do: if(question(chat), do: :asking, else: :chat)

  defp screen(:device, assigns),
    do: if(group?(open_device(assigns).panel), do: :group, else: :device)

  defp screen(page, _assigns), do: page

  defp with_question(%{question: %Question{}} = assigns), do: {:question, screen(assigns)}

  defp with_question(%{moving: moving} = assigns) do
    cond do
      moving || card?(assigns) -> {:card, screen(assigns)}
      list(assigns) == :open -> {:list, screen(assigns)}
      true -> screen(assigns)
    end
  end

  # While something runs, the arrows of the handheld are the arrows of the remote. So there is no ring. An open question has
  # the ring for itself, and so have a card about a new device and the list of the rooms. The card that moves a room leaves it
  # on that room.
  defp ring(%{question: nil, moving: "" <> _id} = assigns), do: place(assigns)

  defp ring(assigns) do
    if with_question(assigns) in [:idle, :rooms, :settings, :devices, :group],
      do: place(assigns)
  end

  defp place(%{page: page}) when page in [:info, :chat, :set_up], do: nil
  defp place(assigns), do: Ring.place(rows(assigns), [assigns.ring | wanted(assigns)])

  # Where the ring begins. On the page of the devices of a room, that is at the one that this screen used last.
  defp wanted(%{page: :devices, device: device}), do: [device]

  defp wanted(%{page: page, rooms: rooms, room: room}) when page in [:home, :rooms],
    do: Ring.wanted(rooms, room)

  defp wanted(_assigns), do: []

  defp rows(%{page: :home, rooms: rooms, room: room}), do: Ring.of_remote(rooms, room)

  defp rows(%{page: :rooms, rooms: rooms, hidden: hidden, silent: silent} = assigns) do
    last = if not_yet?(assigns), do: [[NewDevices.place()]], else: []
    Ring.among_rooms(rooms, HiddenRooms.shown(rooms, hidden), silent) ++ last
  end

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

  # While a question or the list of the rooms is open, no button works a key. So the keys show none.
  defp buttons(%{question: %Question{}}), do: []

  defp buttons(%{page: page} = assigns) do
    if card?(assigns) or list(assigns) == :open do
      []
    else
      %{panel: panel, has: has} = thing(assigns)
      screen = if page in [:devices, :device], do: screen(assigns), else: :remote
      Buttons.of_panel(screen, panel.rows, has)
    end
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
  defp started?(%Room{tiles: tiles}), do: Enum.any?(tiles, & &1.room_off?)

  defp rooms_now(%{assigns: %{house: house, cameras?: cameras?}}),
    do: AppCameras.rooms(house, cameras?)

  defp show_now(socket), do: show(socket, rooms_now(socket))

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
    |> keep_list()
    |> update(:question, &Question.keep(&1, rooms))
    |> say_why(socket.assigns.rooms)
    |> leave(here.id)
    |> SettingUp.look()
  end

  # An activity on this remote has just got its cross, because its TV stayed off.
  defp say_why(%{assigns: %{page: :home, rooms: rooms, room: room}} = socket, before) do
    with [_ | _] = all <- Tiles.stayed_off(rooms, room),
         [of | _] <- all -- Tiles.stayed_off(before, room) do
      show_card(socket, Tiles.card_id(of))
    else
      [] -> socket
    end
  end

  defp say_why(socket, _before), do: socket

  # While Home Assistant is away, everything is silent, and the page shows no tile. So this is the first moment that says which
  # things do not answer.
  defp hear_again(%{assigns: %{rooms: before}} = socket, rooms),
    do: if(Tiles.linked?(before), do: socket, else: assign(socket, silent: Tiles.silent(rooms)))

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

  defp open(%{assigns: %{page: before}} = socket, page) do
    socket
    |> forget_word()
    |> assign(page: page, ring: first_ring(before, page), refused: nil, not_taken: nil)
    |> assign(question: nil, too_long?: false, moving: nil, choosing: nil, set_up: nil)
    |> assign(silent: Tiles.silent(socket.assigns.rooms))
    |> lead_to_phones()
    |> title()
    |> scroll()
    |> ask_for_the_app()
  end

  # The settings lead an administrator to the trusted phones, while phones can reach Orac. No way leads to a page that is of no
  # use: the house has a camera, or a phone is on the list already. In the native app, a page stays open for days, so the
  # settings ask each time.
  defp lead_to_phones(%{assigns: %{page: :settings} = assigns} = socket) do
    %{person: person, phones: phones, house: house} = assigns

    phones? =
      person.administrator? and Doors.port_open?() and
        (Phones.all(phones) != [] or AppCameras.any?(house))

    assign(socket, phones?: phones?)
  end

  defp lead_to_phones(socket), do: socket

  # A person who takes a card about a new device away is at the row that asks for them. Without that row, the ring begins as on
  # each page (`wanted/1`).
  defp first_ring(:set_up, :rooms), do: NewDevices.place()
  defp first_ring(_before, _page), do: nil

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
  defp name(%{page: :set_up}), do: "Not set up yet"
  defp name(%{page: :settings}), do: "Settings"
  defp name(%{page: :info}), do: "Info"
  defp name(%{page: :devices}), do: "Devices"
  defp name(%{page: :chat}), do: "Talk to Orac"
  defp name(%{page: :device} = assigns), do: open_device(assigns).name

  # While nothing runs in a room, the page then points to its tiles (assets/js/hands.js).
  defp act(nil, _code, %{assigns: %{question: nil, set_up: nil}} = socket), do: point(socket)

  defp act(nil, _code, socket), do: socket

  # Not every activity has every key, eg only some have channels. The same is true for a device.
  defp act({:key, key}, code, socket) do
    if key in thing(socket.assigns).keys, do: hold(socket, code, key), else: point(socket)
  end

  defp act({:ring, direction}, _code, %{assigns: %{page: :chat}} = socket),
    do: assign(socket, yes?: direction == :right)

  defp act(answer, _code, %{assigns: %{page: :chat, chat: chat, yes?: yes?}} = socket)
       when answer in [:push, :no],
       do: answer_claude(socket, question(chat), said(answer, yes?))

  defp act({:ring, side}, _code, %{assigns: %{question: %Question{}}} = socket),
    do: update(socket, :question, &%{&1 | yes?: side == :right})

  defp act(answer, _code, %{assigns: %{question: %Question{yes?: yes?}}} = socket)
       when answer in [:push, :no],
       do: answer(socket, said(answer, yes?))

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

  defp act(:push, _code, %{assigns: %{page: page} = assigns} = socket) do
    place = ring(assigns)

    cond do
      shown(assigns) == :first_day -> SettingUp.push_first(socket)
      place == nil -> socket
      place == NewDevices.place() -> push_patch(socket, to: ~p"/set-up")
      place == Ring.info() -> push_patch(socket, to: ~p"/info")
      page == :settings -> switch_room(socket, elem(place, 1))
      true -> push_tile(socket, place)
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
      {room, _number} -> change_room(socket, room)
    end
  end

  defp act({:go, :home}, _code, socket), do: push_patch(socket, to: ~p"/")
  defp act({:go, :rooms}, _code, socket), do: push_patch(socket, to: ~p"/rooms")
  defp act({:go, :chat}, _code, %{assigns: %{talk?: false}} = socket), do: socket
  defp act({:go, :chat}, _code, socket), do: push_patch(socket, to: ~p"/chat")
  defp act({:go, :settings}, _code, socket), do: push_patch(socket, to: ~p"/settings")

  defp act({:go, :devices}, _code, socket),
    do: push_patch(socket, to: Tiles.path(socket.assigns.here))

  # A push says what the ring is on.
  defp said(:push, true = _on_the_yes), do: :yes
  defp said(_push_or_no, _yes?), do: :no

  # The numbers and the ways to the other pages do there what they do among the rooms.
  defp act_on_list(nil, _code, socket), do: socket
  defp act_on_list(:no, _code, socket), do: close_list(socket)

  defp act_on_list(:push, _code, %{assigns: %{rooms: rooms} = assigns} = socket),
    do: change_room(socket, find_room(rooms, chosen(assigns)))

  defp act_on_list({:ring, direction}, _code, %{assigns: assigns} = socket),
    do: choose(socket, assigns |> rows_of_list() |> Ring.move(chosen(assigns), direction))

  defp act_on_list(room_or_page, code, socket), do: act(room_or_page, code, socket)

  # It lies over the whole page. So a question or a card there is over, as after a push on anything else.
  defp open_list(%{assigns: assigns} = socket) do
    if list(assigns) == :closed,
      do: socket |> assign(question: nil, set_up: nil) |> choose(named(assigns).id),
      else: socket
  end

  defp close_list(socket), do: assign(socket, choosing: nil)

  # A list that is gone, eg because Home Assistant is away, does not come back by itself.
  defp keep_list(socket),
    do: if(list(socket.assigns) == :open, do: socket, else: close_list(socket))

  # The room with the ring is in sight, also in a long list.
  defp choose(socket, room_id) do
    socket = assign(socket, choosing: room_id)
    push_event(socket, "show", %{id: socket.assigns |> chosen() |> room_key_id()})
  end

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

  defp move_room(%{assigns: %{order: order}} = socket, id, there) do
    rooms = rooms_now(socket)

    socket
    |> assign(order: RoomOrder.move(order, rooms, id, there), ring: HiddenRooms.place(id))
    |> show(rooms)
    |> scroll()
  end

  # From the devices of a room, or from one of them, a person goes on to the devices of the other one.
  defp change_room(%{assigns: %{page: page}} = socket, %Room{} = room)
       when page in [:devices, :device],
       do: push_patch(socket, to: Tiles.path(room))

  defp change_room(socket, room), do: open_room(socket, room)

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

  defp push_tile(%{assigns: %{page: page, rooms: rooms, room: room}} = socket, place) do
    socket = assign(socket, question: nil, set_up: nil)

    case Tiles.push(rooms, place, if(page == :home, do: room.id)) do
      {:open, path} -> push_patch(socket, to: path)
      {:look, camera} -> look(socket, place, camera)
      {:push, of} -> do_push(socket, place, of)
      {:name, of} -> ask_about(socket, place, of)
      {:go_to, silent} -> open_room(socket, silent)
      {:by_hand, room, of} -> socket |> open_remote(room, place) |> show_card(Tiles.card_id(of))
      :point -> socket |> assign(ring: place) |> point()
      :nothing -> assign(socket, ring: place)
    end
  end

  # assets/js/hands.js passes it on to the app.
  defp look(socket, place, %Device{id: id}),
    do: socket |> assign(ring: place, refused: nil) |> push_event("camera", %{id: id})

  defp ask_about(socket, place, of),
    do: socket |> assign(ring: place, refused: nil) |> SettingUp.ask_about(of)

  # The page then says why that does nothing, if it has a card for it (assets/js/hands.js).
  defp point(socket), do: push_event(socket, "point", %{})
  defp show_card(socket, id), do: push_event(socket, "card", %{id: id})

  # When this remote is on the page already, only the ring goes to the tile.
  defp open_remote(%{assigns: %{page: :home, room: %{id: id}}} = socket, %Room{id: id}, place),
    do: assign(socket, ring: place)

  defp open_remote(socket, room, _place), do: open_room(socket, room)

  defp do_push(socket, place, {room_id, id} = of, push \\ &House.push/3) do
    house = socket.assigns.house

    case push.(room_id, id, house) do
      :ok ->
        socket |> assign(ring: place, refused: nil) |> show_now() |> follow(of)

      {:error, :asks} ->
        socket |> assign(ring: place, refused: nil) |> ask({:push, place})

      {:error, reason} ->
        socket |> assign(ring: place, refused: of) |> log_refusal(inspect(id), reason)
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
      {:error, reason} -> log_refusal(socket, Key.for_log(key), reason)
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

  # `target` is what the keys on the page belonged to at the push. They can belong to something else by now.
  defp not_taken(%{assigns: %{not_taken: before} = assigns} = socket, target, name) do
    if target == target(assigns) do
      now = System.monotonic_time(:millisecond)
      again? = match?(%{device: ^name, at: at} when now - at < @in_a_row, before)

      socket
      |> assign(not_taken: %{device: name, at: now, again?: again?})
      |> show_card("not-taken")
    else
      socket
    end
  end

  defp log_refusal(socket, what, reason) do
    Logger.warning("The house refused #{what} for #{inspect(target(socket.assigns))}: #{reason}")
    socket
  end
end
