defmodule OracWeb.FilesLive do
  @moduledoc """
  The page Files. An administrator of Home Assistant finds each file of the house there, sees what is wrong in it, and puts it
  right.

  `Orac.Editor` says what there is and what a text would do, and it writes what a person saves. This page keeps what belongs to
  one screen only: the file that is open, what is in its field (`OracWeb.OpenFile`), and an open question
  (`OracWeb.FileQuestion`).

  Before each change, Home Assistant says whether the person is still an administrator (`OracWeb.Person`).
  """

  use OracWeb, :live_view

  import OracWeb.FileScreens
  import OracWeb.Screens, only: [lost: 1, made_up: 1, pages: 1, question_card: 1]

  alias Orac.{Editor, Files, HomeAssistant, House}
  alias Orac.HomeAssistant.SignIn
  alias OracWeb.{FileOwner, FileQuestion, OpenFile, Person, Question}

  # How long after the last key Orac looks at the text, in milliseconds. Before that, a word can still be half a word.
  @pause 500

  # Eg in Docker, a person says first who they are.
  @impl true
  def mount(_params, _session, %{assigns: %{person: %{administrator?: false}}} = socket) do
    if SignIn.possible?(),
      do: {:ok, redirect(socket, to: ~p"/sign-in/files")},
      else: {:ok, push_navigate(socket, to: ~p"/settings")}
  end

  def mount(_params, session, socket) do
    # A test gives its own house and its own files, and it answers for Home Assistant.
    house = Map.get(session, "house", House.Server)
    files = Map.get(session, "files", Files.Server)
    ask = Map.get(session, "ask", &HomeAssistant.ask/2)
    states = Map.get(session, "states", &HomeAssistant.states/1)
    if connected?(socket), do: :ok = Editor.subscribe(files)

    {:ok,
     socket
     |> assign(house: house, files: files, ask: ask, states: states, from: nil)
     |> assign(path: nil, line: nil, open: nil, trouble: nil, question: nil, soon: nil)
     |> look()}
  end

  # What is there now.
  defp look(%{assigns: %{files: files, house: house}} = socket),
    do: assign(socket, all: Editor.all(files), rooms: House.rooms(house), settled: %{})

  @impl true
  def handle_params(%{"path" => [_ | _] = parts} = params, _uri, socket) do
    path = Enum.join(parts, "/")
    here? = path == socket.assigns.path
    socket = assign(socket, path: path, line: params["line"])
    socket = assign(socket, open: nil, trouble: nil, question: nil)

    case Editor.read(path, socket.assigns.files) do
      {:ok, file} ->
        socket = socket |> open(file) |> show(params["show"]) |> title() |> check()
        {:noreply, if(here?, do: fill(socket), else: socket)}

      {:error, :changed} ->
        {:noreply, push_patch(socket, to: ~p"/files", replace: true)}

      {:error, sentence} ->
        {:noreply, socket |> assign(trouble: sentence) |> title()}
    end
  end

  def handle_params(_all_files, _uri, %{assigns: %{from: from}} = socket) do
    socket = assign(socket, path: nil, open: nil, trouble: nil, question: nil, from: nil)
    socket = if from, do: push_event(socket, "show", %{id: from}), else: socket
    {:noreply, title(socket)}
  end

  defp title(%{assigns: %{path: nil}} = socket), do: assign(socket, page_title: "Files")

  defp title(%{assigns: %{path: path, all: all}} = socket),
    do: assign(socket, page_title: FileOwner.of(all, path).name)

  defp open(%{assigns: %{all: all}} = socket, %{path: path} = file),
    do: assign(socket, open: OpenFile.new(file, Enum.filter(all.mistakes, &(&1.path == path))))

  # `Show it` has opened the file that must change, with the change in it. `hidden` is the path of the thing that comes back.
  defp show(socket, nil), do: socket

  defp show(%{assigns: %{all: all, open: %{path: path} = open}} = socket, hidden) do
    case FileOwner.of(all, hidden).show_it do
      %{path: ^path, text: text} -> assign(socket, open: OpenFile.put(open, text))
      _it_shows_by_now -> socket
    end
  end

  # The browser has a field for itself once it is there, so it has to hear of another text. It keeps a text that nobody has saved
  # (assets/js/file_text.js).
  defp fill(%{assigns: %{open: open}} = socket) do
    text = Map.take(open, [:path, :text, :mark])
    push_event(socket, "text", Map.put(text, :unsaved, OpenFile.unsaved?(open)))
  end

  @impl true
  def handle_info(:files_changed, socket),
    do: {:noreply, socket |> look() |> read_again() |> check()}

  def handle_info(:check, socket), do: {:noreply, check(socket)}

  # Another check can still run. It is about an older text, and in a large house it takes some time.
  defp check(%{assigns: %{open: nil}} = socket), do: socket

  defp check(%{assigns: %{open: open, files: files, house: house, states: states}} = socket) do
    %{path: path, text: text} = open

    socket
    |> cancel_async(:check)
    |> start_async(:check, fn -> {text, Editor.check(path, text, files, house, states)} end)
  end

  defp check_soon(%{assigns: %{soon: soon}} = socket) do
    if soon, do: Process.cancel_timer(soon)
    assign(socket, soon: Process.send_after(self(), :check, @pause))
  end

  @impl true
  def handle_async(:check, {:ok, {text, {:ok, check}}}, %{assigns: %{open: %{}}} = socket),
    do: {:noreply, update(socket, :open, &OpenFile.checked(&1, text, check))}

  # No file is open any more, a newer check has come, or this one has failed and the log says why.
  def handle_async(:check, _nothing, socket), do: {:noreply, socket}

  # What a person has typed stays, also when somebody else has changed the file. The question comes with the save.
  defp read_again(%{assigns: %{path: nil}} = socket), do: socket

  defp read_again(%{assigns: %{path: path, open: open, files: files}} = socket) do
    typed? = open != nil and OpenFile.unsaved?(open)

    case Editor.read(path, files) do
      {:ok, _file} when typed? -> socket
      {:ok, file} -> take(socket, file)
      {:error, :changed} when typed? -> gone(socket)
      {:error, :changed} -> push_patch(socket, to: ~p"/files", replace: true)
      {:error, sentence} -> assign(socket, open: nil, trouble: sentence, question: nil)
    end
  end

  defp take(%{assigns: %{open: %{saved: text, mark: mark}}} = socket, %{text: text, mark: mark}),
    do: socket

  defp take(socket, file),
    do: socket |> open(file) |> assign(trouble: nil, question: nil) |> fill()

  # The text stays in the field, but there is nothing to save it into.
  defp gone(%{assigns: %{open: open}} = socket),
    do: assign(socket, open: %{open | mark: nil}, trouble: "This file is gone.", question: nil)

  @impl true
  def handle_event("open", %{"path" => path} = push, socket) do
    socket = if from = push["from"], do: assign(socket, from: from), else: socket
    {:noreply, leave(socket, file(path, Map.take(push, ["line"])))}
  end

  def handle_event("leave", %{"to" => name}, socket), do: {:noreply, leave(socket, way(name))}

  def handle_event("show_it", _nothing, %{assigns: %{all: all, path: path}} = socket) do
    case FileOwner.of(all, path).show_it do
      %{path: there} -> {:noreply, leave(socket, file(there, show: path))}
      nil -> {:noreply, socket}
    end
  end

  # A field that comes on a page, or comes back with one, says what it has (assets/js/file_text.js).
  def handle_event(
        "field",
        %{"path" => path} = field,
        %{assigns: %{open: %{path: path}}} = socket
      ) do
    %{"text" => text, "mark" => mark} = field
    before = socket.assigns.open
    open = OpenFile.come_back(before, text, mark)
    socket = assign(socket, open: open)
    socket = if open.text == before.text, do: socket, else: check(socket)
    {:noreply, if(OpenFile.same?(text, open.text), do: socket, else: fill(socket))}
  end

  def handle_event(
        "type",
        %{"path" => path, "text" => text},
        %{assigns: %{open: %{path: path}}} = socket
      ),
      do: {:noreply, socket |> update(:open, &OpenFile.type(&1, text)) |> check_soon()}

  # The file was open when the person did that, and it is not any more.
  def handle_event(event, _too_late, %{assigns: %{open: open}} = socket)
      when event in ["field", "type"] or (event in ["fix", "save", "delete"] and open == nil),
      do: {:noreply, socket}

  def handle_event("fix", %{"line" => line, "fix" => fix}, %{assigns: %{open: open}} = socket) do
    case OpenFile.fix(open, String.to_integer(line), fix) do
      ^open -> {:noreply, socket}
      fixed -> {:noreply, socket |> assign(open: fixed) |> fill() |> check()}
    end
  end

  def handle_event("save", _nothing, socket) do
    {_saved?, socket} = save(socket, socket.assigns.open.mark)
    {:noreply, socket}
  end

  def handle_event("delete", _nothing, %{assigns: %{all: all, path: path}} = socket) do
    comes_back? = Editor.comes_back?(path, socket.assigns.files)
    question = FileQuestion.delete(FileOwner.of(all, path), path, comes_back?)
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

  # Home Assistant tells of the other room about a second later. Then everything here is new.
  defp settled(socket, _path, {:error, :changed}), do: look(socket)

  defp settled(%{assigns: %{all: all}} = socket, path, {:error, :exists}) do
    %{there: %{name: room}} = Enum.find(all.differences, &(&1.path == path))
    settled(socket, path, "#{room} has a file with this name already.")
  end

  defp settled(socket, path, {:error, trouble}), do: settled(socket, path, words(trouble))
  defp settled(socket, path, became), do: update(socket, :settled, &Map.put(&1, path, became))

  defp answer(socket, {:leave, way}, "no"), do: socket |> put_back() |> go(way)

  defp answer(socket, {:leave, way}, "yes") do
    case save(socket, socket.assigns.open.mark) do
      {:ok, socket} -> go(socket, way)
      {:error, socket} -> socket
    end
  end

  defp answer(socket, :delete, "no"), do: socket
  defp answer(socket, :delete, "yes"), do: delete(socket)
  defp answer(socket, :changed, "no"), do: socket |> put_back() |> read_again()

  defp answer(%{assigns: %{path: path, files: files}} = socket, :changed, "yes") do
    case Editor.read(path, files) do
      {:ok, %{mark: mark}} -> socket |> save(mark) |> elem(1)
      {:error, _gone} -> gone(socket)
    end
  end

  defp put_back(%{assigns: %{open: open}} = socket),
    do: socket |> assign(open: OpenFile.put_back(open)) |> fill()

  # A text that nobody has saved brings a question first.
  defp leave(%{assigns: %{open: %OpenFile{} = open}} = socket, way) do
    if OpenFile.unsaved?(open),
      do: assign(socket, question: FileQuestion.leave(open.path, way), trouble: nil),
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

  defp file(path, query \\ []), do: {:patch, ~p"/files/#{String.split(path, "/")}?#{query}"}

  # `mark` is that of the text that this one takes the place of.
  defp save(%{assigns: %{open: open, files: files, person: person, ask: ask}} = socket, mark) do
    with {:ok, person} <- Person.now(person, ask),
         {:ok, file} <- Editor.save(person, open.path, open.text, mark, files) do
      socket = assign(socket, open: OpenFile.saved(open, file), trouble: nil)
      {:ok, push_event(socket, "saved", Map.take(file, [:path, :mark]))}
    else
      {:error, :changed} -> {:error, somebody_else(socket)}
      {:error, trouble} -> {:error, assign(socket, trouble: words(trouble))}
    end
  end

  defp somebody_else(%{assigns: %{path: path, files: files}} = socket) do
    case Editor.read(path, files) do
      {:ok, _file} -> assign(socket, question: FileQuestion.changed(), trouble: nil)
      {:error, _gone} -> gone(socket)
    end
  end

  defp delete(%{assigns: %{path: path, open: open, files: files} = assigns} = socket) do
    with {:ok, person} <- Person.now(assigns.person, assigns.ask),
         :ok <- Editor.delete(person, path, open.mark, files) do
      others = FileOwner.of(socket.assigns.all, path).files -- [path]
      socket |> put_back() |> look() |> go(after_delete(Path.extname(path), others))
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

  # A panel leaves the file of its thing behind.
  defp after_delete(".orac", [own | _others]), do: file(own)
  defp after_delete(_another_file, _others), do: way("files")

  defp words(:not_allowed), do: "You are no longer an administrator of Home Assistant."
  defp words(:read_only), do: "Orac cannot write into this folder."
  defp words(sentence) when is_binary(sentence), do: sentence

  # Each mistake that the text makes in another file, with what that file belongs to.
  defp others(nil, _all), do: []

  defp others(%{check: %{others: others}}, all),
    do: for(mistake <- others, do: {FileOwner.of(all, mistake.path), mistake})

  @impl true
  def render(assigns) do
    ~H"""
    <div id="hands" phx-hook="Hands" data-codes="" hidden></div>
    <main id="screen" class="frame" data-screen="files">
      <.made_up />
      <.all_files :if={@path == nil} all={@all} settled={@settled} />
      <.one_file
        :if={@path}
        path={@path}
        owner={FileOwner.of(@all, @path)}
        open={@open}
        others={others(@open, @all)}
        line={@line}
        trouble={@trouble}
        read_only?={@all.read_only?}
      />
      <.question_card :if={@question} question={@question} />
      <.pages page={:files} rooms={@rooms} screen={:files} asks?={true} />
    </main>
    <.lost />
    """
  end
end
