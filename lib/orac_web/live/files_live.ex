defmodule OracWeb.FilesLive do
  @moduledoc """
  The page Files. An administrator of Home Assistant finds each file of the house there, sees what is wrong in it, and puts it
  right. They can also make one.

  `Orac.Editor` says what there is and what a text would do, and it writes what a person saves. This page keeps what belongs to
  one screen only: the file that is open, what is in its field (`OracWeb.OpenFile`), and an open question
  (`OracWeb.FileQuestion`).

  Below `/files`, an address is one of these:

  - The path of a file.
  - The id of a room or of the house. Without a file of its own, it shows what Orac makes of it by itself.
  - One of the two with `?new=`, for a file that a person can make from there (`OracWeb.NewFile`).

  Before each change, Home Assistant says whether the person is still an administrator (`OracWeb.Person`). At Orac's own port,
  it also says so before the page opens.
  """

  use OracWeb, :live_view

  import OracWeb.FileScreens
  import OracWeb.Screens, only: [lost: 1, made_up: 1, pages: 1, question_card: 1]

  alias Orac.{Editor, Files, HomeAssistant, House, KeptTexts}
  alias Orac.HomeAssistant.SignIn

  alias OracWeb.{
    Buttons,
    Doors,
    FileOwner,
    FileQuestion,
    HiddenRooms,
    Language,
    NewFile,
    OpenFile,
    Person,
    Question,
    RoomOrder,
    SettingUp
  }

  # How long after the last key Orac looks at the text, in milliseconds. Before that, a word can still be half a word.
  @pause 500

  # Eg in Docker, a person says first who they are.
  @impl true
  def mount(_params, _session, %{assigns: %{person: %{administrator?: false}}} = socket),
    do: {:ok, lead_away(socket)}

  # The sign-in at the port can be 30 days old. Inside Home Assistant, the person has their right from the Supervisor just now.
  def mount(_params, session, %{assigns: %{person: person}} = socket) do
    # A test answers for Home Assistant.
    ask = Map.get(session, "ask", &HomeAssistant.ask/2)

    case Doors.inside?() || Person.administrator_now(person, ask) do
      {:error, sentence} -> {:ok, socket |> put_flash(:error, sentence) |> lead_away()}
      _still_an_administrator -> open(assign(socket, ask: ask), session)
    end
  end

  defp lead_away(socket) do
    if SignIn.possible?(),
      do: redirect(socket, to: ~p"/sign-in/files"),
      else: push_navigate(socket, to: ~p"/settings")
  end

  defp open(socket, session) do
    # A test gives its own house, its own files and its own folder.
    house = Map.get(session, "house", House.Server)
    files = Map.get(session, "files", Files.Server)
    states = Map.get(session, "states", &HomeAssistant.states/1)
    texts = Map.get_lazy(session, "texts", &KeptTexts.folder/0)
    if connected?(socket), do: :ok = Editor.subscribe(files)
    kept = if connected?(socket), do: get_connect_params(socket), else: session

    {:ok,
     socket
     |> assign(house: house, files: files, states: states, texts: texts)
     |> assign(order: HiddenRooms.read(kept["room_order"]))
     |> assign(path: nil, new: nil, line: nil, from: nil, open: nil, offers: [])
     |> assign(trouble: nil, question: nil, soon: nil)
     |> look()}
  end

  # What is there now. In a house with nothing that takes a text, Home Assistant has none to keep. The whole house comes first,
  # and then the rooms in the order of this screen.
  defp look(%{assigns: %{files: files, house: house, texts: texts, order: order}} = socket) do
    kept? = KeptTexts.kept?(texts) and House.takes_texts?(house)
    all = Editor.all(files)
    {whole, rooms} = Enum.split(all.places, 1)
    all = %{all | places: whole ++ Enum.sort_by(rooms, &RoomOrder.rank(&1.id, order))}

    socket
    |> assign(all: all, rooms: House.rooms(house), kept?: kept?, settled: %{})
    |> assign(first_day?: SettingUp.first_day?(files))
  end

  @impl true
  def handle_params(%{"path" => [_ | _] = parts} = params, _uri, socket) do
    path = Enum.join(parts, "/")
    socket = assign(socket, path: path, new: params["new"], line: params["line"])
    socket = assign(socket, trouble: nil, question: nil)

    # A new file is open already when a person has just saved it, and so is one that `Show it` changes itself.
    socket =
      case socket.assigns do
        %{new: nil, open: %{what: ^path}} -> show(socket, params["show"], &fill/1)
        _another_one -> socket |> assign(open: nil) |> arrive(params["show"])
      end

    {:noreply, socket |> title() |> offer() |> check()}
  end

  def handle_params(_all_files, _uri, %{assigns: %{from: from}} = socket) do
    socket =
      assign(socket, path: nil, new: nil, open: nil, trouble: nil, question: nil, from: nil)

    socket = if from, do: push_event(socket, "show", %{id: from}), else: socket
    {:noreply, title(socket)}
  end

  defp title(%{assigns: %{path: nil}} = socket), do: assign(socket, page_title: "Files")
  defp title(%{assigns: assigns} = socket), do: assign(socket, page_title: owner(assigns).name)

  # What the page is about. For a new file, that is what the file will belong to.
  defp owner(%{all: all, path: path, new: new, open: open}) do
    owner = FileOwner.of(all, path)

    if new != nil and open != nil and OpenFile.new?(open),
      do: NewFile.owner(owner, open, all),
      else: owner
  end

  # What a person can make from here. On the page of a new file, that is nothing more.
  defp offer(%{assigns: %{path: path, new: new, all: all, files: files}} = socket) do
    offers? = path != nil and new == nil and not all.read_only?

    assign(socket,
      offers: if(offers?, do: all |> FileOwner.of(path) |> NewFile.offers(files), else: [])
    )
  end

  defp arrive(socket, show) do
    case at(socket.assigns) do
      {:ok, open} -> socket |> assign(open: open) |> show(show)
      {:elsewhere, to} -> push_patch(socket, to: to, replace: true)
      {:error, sentence} -> assign(socket, trouble: sentence)
    end
  end

  # What is at an address now: a file, a new one, a room with no file of its own, or a room with nothing in it.
  defp at(%{path: path, new: nil, all: all, files: files}) do
    case FileOwner.of(all, path) do
      %{kind: :room, id: ^path, files: []} = room ->
        {:ok, NewFile.start(room, "panel", path, files)}

      %{kind: :room, id: ^path, files: own} ->
        {:elsewhere, to(List.last(own))}

      _the_owner_of_a_file ->
        read(path, all, files)
    end
  end

  defp at(%{path: path, new: word, all: all, files: files}) do
    field = "#{path}?new=#{word}"

    open =
      if not all.read_only?, do: all |> FileOwner.of(path) |> NewFile.start(word, field, files)

    if open, do: {:ok, open}, else: {:elsewhere, to(path)}
  end

  defp read(path, all, files) do
    case Editor.read(path, files) do
      {:ok, file} -> {:ok, OpenFile.new(file, Enum.filter(all.mistakes, &(&1.path == path)))}
      {:error, :changed} -> {:elsewhere, ~p"/files"}
      {:error, sentence} -> {:error, sentence}
    end
  end

  # `Show it` has opened the file that must change, with the change in it. `hidden` is the path of the thing that comes back.
  defp show(socket, hidden, then \\ & &1)
  defp show(socket, nil, _then), do: socket

  defp show(%{assigns: %{all: all, open: %{path: path} = open}} = socket, hidden, then) do
    case FileOwner.of(all, hidden).show_it do
      %{path: ^path, text: text} -> socket |> assign(open: OpenFile.put(open, text)) |> then.()
      _it_shows_by_now -> socket
    end
  end

  # The browser has a field for itself once it is there, so it has to hear of another text. It keeps a text that nobody has saved
  # (assets/js/file_text.js).
  defp fill(%{assigns: %{open: open}} = socket) do
    push_event(socket, "text", %{
      path: OpenFile.id(open),
      text: open.text,
      name: OpenFile.name(open),
      mark: open.mark,
      unsaved: OpenFile.unsaved?(open)
    })
  end

  @impl true
  def handle_info(:files_changed, socket),
    do: {:noreply, socket |> look() |> read_again() |> offer() |> check()}

  def handle_info(:check, socket), do: {:noreply, check(socket)}

  # Another check can still run. It is about an older text, and in a large house it takes some time.
  defp check(%{assigns: %{open: nil}} = socket), do: socket

  defp check(%{assigns: %{open: open, files: files, house: house, states: states}} = socket) do
    asked = Map.take(open, [:what, :text])
    what = OpenFile.to_check(open, owner(socket.assigns).name)

    socket
    |> wait_no_more()
    |> cancel_async(:check)
    |> start_async(:check, fn -> {asked, Editor.check(what, asked.text, files, house, states)} end)
  end

  defp check_soon(socket),
    do: socket |> wait_no_more() |> assign(soon: Process.send_after(self(), :check, @pause))

  defp wait_no_more(%{assigns: %{soon: soon}} = socket) do
    if soon, do: Process.cancel_timer(soon)
    assign(socket, soon: nil)
  end

  @impl true
  def handle_async(:check, {:ok, {asked, answer}}, %{assigns: %{open: %{}}} = socket),
    do: {:noreply, update(socket, :open, &OpenFile.checked(&1, asked, answer))}

  # No file is open any more, a newer check has come, or this one has failed and the log says why.
  def handle_async(:check, _nothing, socket), do: {:noreply, socket}

  # What a person has typed stays, also when somebody else has changed the file. The question comes with the save.
  defp read_again(%{assigns: %{path: nil}} = socket), do: socket

  defp read_again(%{assigns: %{open: open} = assigns} = socket) do
    typed? = open != nil and OpenFile.unsaved?(open)

    case at(assigns) do
      {:error, sentence} -> assign(socket, open: nil, trouble: sentence, question: nil)
      {:elsewhere, _to} when typed? -> if OpenFile.new?(open), do: socket, else: gone(socket)
      {:elsewhere, to} -> push_patch(socket, to: to, replace: true)
      {:ok, _now} when typed? -> socket
      {:ok, now} -> take(socket, now)
    end
  end

  defp take(%{assigns: %{open: %{saved: text, mark: mark}}} = socket, %{saved: text, mark: mark}),
    do: socket

  defp take(socket, nil), do: assign(socket, open: nil)

  defp take(socket, now),
    do: socket |> assign(open: now, trouble: nil, question: nil) |> fill()

  # The text stays in the field, but there is nothing to save it into.
  defp gone(%{assigns: %{open: open}} = socket),
    do: assign(socket, open: %{open | mark: nil}, trouble: "This file is gone.", question: nil)

  @impl true
  def handle_event("open", %{"path" => path} = push, socket) do
    socket = if from = push["from"], do: assign(socket, from: from), else: socket
    {:noreply, leave(socket, file(path, Map.take(push, ["line"])))}
  end

  # One file was there when the person did that, and by now the page has the list.
  def handle_event(event, push, %{assigns: %{path: nil}} = socket)
      when event in ["new", "show_it"] or push == %{"to" => "room"},
      do: {:noreply, socket}

  # A new group and a new activity come from the page of their room.
  def handle_event("leave", %{"to" => "room"}, %{assigns: %{path: path}} = socket),
    do: {:noreply, leave(socket, file(path))}

  def handle_event("leave", %{"to" => name}, socket), do: {:noreply, leave(socket, way(name))}

  def handle_event("show_it", _nothing, %{assigns: %{all: all, path: path}} = socket) do
    case FileOwner.of(all, path).show_it do
      %{path: there} -> {:noreply, leave(socket, file(there, show: path))}
      nil -> {:noreply, socket}
    end
  end

  # Two files can hold a panel: that of the thing, and that of its type.
  def handle_event("new", %{"what" => "panel"}, %{assigns: %{path: path} = assigns} = socket) do
    owner = FileOwner.of(assigns.all, path)
    this_one = file(path, new: "panel")

    case NewFile.type_panel(owner, assigns.all, assigns.files) do
      nil -> {:noreply, leave(socket, this_one)}
      :new -> {:noreply, ask_which(socket, owner, this_one, file(path, new: "type-panel"))}
      {:there, its_type} -> {:noreply, ask_which(socket, owner, this_one, file(its_type))}
    end
  end

  def handle_event("new", %{"what" => word}, %{assigns: %{path: path}} = socket),
    do: {:noreply, leave(socket, file(path, new: word))}

  # A field that comes on a page, or comes back with one, says what it has (assets/js/file_text.js). When another file is open
  # by now, a word for the older one goes nowhere.
  def handle_event(event, %{"path" => id} = field, %{assigns: %{open: open}} = socket)
      when event in ["field", "type"] do
    if open != nil and OpenFile.id(open) == id,
      do: {:noreply, hear(event, field, socket)},
      else: {:noreply, socket}
  end

  # The file was open when the person did that, and it is not any more.
  def handle_event(event, _too_late, %{assigns: %{open: nil}} = socket)
      when event in ["fix", "save", "delete"],
      do: {:noreply, socket}

  def handle_event("fix", %{"line" => line, "fix" => fix}, %{assigns: %{open: open}} = socket) do
    case OpenFile.fix(open, String.to_integer(line), fix) do
      ^open -> {:noreply, socket}
      fixed -> {:noreply, socket |> assign(open: fixed) |> fill() |> check()}
    end
  end

  def handle_event("save", _nothing, %{assigns: %{open: %{what: what, mark: mark}}} = socket),
    do: {:noreply, save_and_stay(socket, what, mark)}

  def handle_event("delete", _nothing, %{assigns: %{all: all, path: path}} = socket) do
    owner = FileOwner.of(all, path)
    comes_back? = Editor.comes_back?(path, socket.assigns.files)
    question = FileQuestion.delete(owner, FileOwner.of_type(all, owner.type), path, comes_back?)
    {:noreply, assign(socket, question: question, trouble: nil)}
  end

  # An answer is for the question that the person saw, and that one can be over by now.
  def handle_event("answer", %{"to" => text, "answer" => answer}, socket) do
    case socket.assigns.question do
      %Question{text: ^text, about: about} ->
        {:noreply, socket |> assign(question: nil) |> answer(about, answer)}

      _another_or_none ->
        {:noreply, socket}
    end
  end

  def handle_event("settle", %{"path" => path, "room" => room_id}, socket) do
    %{person: person, files: files, ask: ask} = socket.assigns

    became =
      with {:ok, person} <- Person.now(person, ask),
           {:ok, _path} <- Editor.settle(person, path, room_id, files, ask),
           do: :changing

    {:noreply, settled(socket, path, became)}
  end

  # The lines that keep the texts of a TV out of Home Assistant are in.
  def handle_event("texts_stopped", _nothing, %{assigns: %{texts: texts} = assigns} = socket) do
    with {:ok, person} <- Person.now(assigns.person, assigns.ask),
         :ok <- KeptTexts.stopped(person, texts) do
      {:noreply, assign(socket, kept?: false)}
    else
      {:error, trouble} -> {:noreply, assign(socket, trouble: words(trouble))}
    end
  end

  # Home Assistant tells of the other room about a second later. Then everything here is new.
  defp settled(socket, _path, {:error, :changed}), do: look(socket)

  defp settled(%{assigns: %{all: all}} = socket, path, {:error, :exists}) do
    %{there: %{name: room}} = Enum.find(all.differences, &(&1.path == path))
    settled(socket, path, words(:exists, room))
  end

  defp settled(socket, path, {:error, trouble}), do: settled(socket, path, words(trouble))
  defp settled(socket, path, became), do: update(socket, :settled, &Map.put(&1, path, became))

  # A save can have failed because of the name of a new file. That is over once the name is another one.
  defp hear("type", %{"text" => text} = field, %{assigns: %{open: before}} = socket) do
    open = OpenFile.type(before, text, field["name"])
    trouble = if OpenFile.name(open) == OpenFile.name(before), do: socket.assigns.trouble
    socket |> assign(open: open, trouble: trouble) |> check_soon()
  end

  defp hear("field", %{"text" => text, "mark" => mark} = field, socket) do
    before = socket.assigns.open
    open = OpenFile.come_back(before, text, mark, field["name"])
    socket = assign(socket, open: open)
    socket = if open == before, do: socket, else: check(socket)
    if OpenFile.same?(text, open.text), do: socket, else: fill(socket)
  end

  defp ask_which(socket, %{type: type}, this_one, every_one) do
    question = FileQuestion.which_panel(type, this_one, every_one)
    assign(socket, question: question, trouble: nil)
  end

  defp answer(socket, {:leave, way}, "no"), do: socket |> put_back() |> go(way)

  defp answer(%{assigns: %{open: open}} = socket, {:leave, way}, "yes") do
    case save(socket, open.what, open.mark) do
      {:ok, socket} -> go(socket, way)
      {:error, socket} -> socket
    end
  end

  defp answer(socket, {:panel, this_one, _every_one}, "no"), do: leave(socket, this_one)
  defp answer(socket, {:panel, _this_one, every_one}, "yes"), do: leave(socket, every_one)
  defp answer(socket, :delete, "no"), do: socket
  defp answer(socket, :delete, "yes"), do: delete(socket)

  defp answer(%{assigns: %{open: open}} = socket, :changed, "no") do
    if OpenFile.new?(open),
      do: socket |> put_back() |> push_patch(to: to(open.path), replace: true),
      else: socket |> put_back() |> read_again()
  end

  defp answer(%{assigns: %{open: %{path: path}, files: files}} = socket, :changed, "yes") do
    case Editor.read(path, files) do
      {:ok, %{mark: mark}} -> save_and_stay(socket, path, mark)
      {:error, _gone} -> gone(socket)
    end
  end

  defp put_back(%{assigns: %{open: open}} = socket),
    do: socket |> assign(open: OpenFile.put_back(open)) |> fill()

  # A text that nobody has saved brings a question first.
  defp leave(%{assigns: %{open: %OpenFile{} = open}} = socket, way) do
    if OpenFile.unsaved?(open),
      do: assign(socket, question: FileQuestion.leave(open, way), trouble: nil),
      else: go(socket, way)
  end

  defp leave(socket, way), do: go(socket, way)

  defp go(socket, {:patch, to}), do: push_patch(socket, to: to)
  defp go(socket, {:navigate, to}), do: push_navigate(socket, to: to)

  # The pages of the house are another live page than this one.
  defp way("files"), do: {:patch, ~p"/files"}
  defp way("home"), do: {:navigate, ~p"/"}
  defp way("rooms"), do: {:navigate, ~p"/rooms"}
  defp way("devices"), do: {:navigate, ~p"/devices"}
  defp way("settings"), do: {:navigate, ~p"/settings"}

  defp file(path, query \\ []), do: {:patch, to(path, query)}
  defp to(path, query \\ []), do: ~p"/files/#{String.split(path, "/")}?#{query}"

  defp save_and_stay(socket, what, mark) do
    case save(socket, what, mark) do
      {:ok, socket} -> to_its_page(socket)
      {:error, socket} -> socket
    end
  end

  # A new file has an address of its own now. The way back does not lead to that of the new one again.
  defp to_its_page(%{assigns: %{new: nil}} = socket), do: socket

  defp to_its_page(%{assigns: %{open: %{path: path}}} = socket),
    do: socket |> look() |> push_patch(to: to(path), replace: true)

  # `what` and `mark` are those of the file that this text goes into.
  defp save(%{assigns: %{open: open, files: files} = assigns} = socket, what, mark) do
    with {:ok, person} <- Person.now(assigns.person, assigns.ask),
         {:ok, file} <- Editor.save(person, what, open.text, mark, files) do
      {:ok, saved(socket, file)}
    else
      {:error, trouble} -> {:error, not_saved(socket, trouble)}
    end
  end

  # Orac can have written the name of a new file into its text.
  defp saved(%{assigns: %{open: before}} = socket, %{path: path, mark: mark} = file) do
    open = OpenFile.saved(before, file)
    socket = assign(socket, open: open, trouble: nil)
    socket = if open.text == before.text, do: socket, else: fill(socket)
    push_event(socket, "saved", %{path: path, mark: mark, was: OpenFile.id(before)})
  end

  defp not_saved(%{assigns: %{open: %{path: path}} = assigns} = socket, trouble)
       when trouble in [:changed, :exists] and path != nil do
    case Editor.read(path, assigns.files) do
      {:ok, _file} -> assign(socket, question: FileQuestion.changed(), trouble: nil)
      {:error, _gone} -> gone(socket)
    end
  end

  defp not_saved(socket, trouble),
    do: assign(socket, trouble: words(trouble, owner(socket.assigns).room))

  defp delete(%{assigns: %{path: path, open: open, files: files} = assigns} = socket) do
    with {:ok, person} <- Person.now(assigns.person, assigns.ask),
         :ok <- Editor.delete(person, path, open.mark, files) do
      way = after_delete(path, FileOwner.of(assigns.all, path))
      socket |> put_back() |> look() |> go(way)
    else
      {:error, :changed} ->
        socket
        |> put_back()
        |> read_again()
        |> assign(trouble: "Somebody else has changed this file.")

      {:error, trouble} ->
        assign(socket, trouble: words(trouble))
    end
  end

  # After a panel, its thing or its room is still there, with the standard panel.
  defp after_delete(path, %{kind: kind, id: id, files: files}) do
    case {Path.extname(path), files -- [path]} do
      {".orac", [own | _others]} -> file(own)
      {".orac", []} when kind == :room -> file(id)
      _nothing_left -> way("files")
    end
  end

  defp words(trouble, room \\ nil)
  defp words(:not_allowed, _room), do: Person.no_administrator()
  defp words(:read_only, _room), do: "Orac cannot write into this folder."
  defp words(:changed, _room), do: "This room is gone."
  defp words(:exists, room), do: "#{room} has a file with this name already."
  defp words(sentence, _room) when is_binary(sentence), do: sentence

  # Why the last push came to nothing, or why the name of a new file cannot be.
  defp trouble(%{trouble: nil, open: %{name_trouble: trouble}} = assigns) when trouble != nil,
    do: words(trouble, owner(assigns).room)

  defp trouble(%{trouble: trouble}), do: trouble

  # Each mistake that the text makes in another file, with what that file belongs to.
  defp others(nil, _all), do: []

  defp others(%{check: %{others: others}}, all),
    do: for(mistake <- others, do: {FileOwner.of(all, mistake.path), mistake})

  @impl true
  def render(assigns) do
    ~H"""
    <div id="hands" phx-hook="Hands" data-codes={Buttons.taken(:files)} hidden></div>
    <main id="screen" class="frame" data-screen="files">
      <.made_up />
      <.all_files
        :if={@path == nil}
        all={@all}
        language={Language.of_home(@rooms)}
        settled={@settled}
        kept?={@kept?}
        trouble={@trouble}
      />
      <.one_file
        :if={@path}
        path={@path}
        owner={owner(assigns)}
        language={Language.of_home(@rooms)}
        open={@open}
        new?={@new != nil}
        offers={@offers}
        others={others(@open, @all)}
        line={@line}
        trouble={trouble(assigns)}
        read_only?={@all.read_only?}
      />
      <.question_card :if={@question} question={@question} />
      <.pages page={:files} rooms={@rooms} first_day?={@first_day?} screen={:files} asks?={true} />
    </main>
    <.lost />
    """
  end
end
