defmodule OracWeb.SettingUp do
  @moduledoc """
  What the page of the house does with the questions about new devices (`OracWeb.NewDevices`).

  Five assigns of that page belong to it:

  - `waiting`: what waits, as `Orac.SetUp` gives it. On the first day, everybody sees how many things that are.
  - `first_day?`: whether nobody has set up anything yet.
  - `nothing?`: whether there is nothing in this house for a page. Until Orac knows that, a page with no room says nothing.
  - `set_up`: the run through the questions, or `nil`. Only an administrator has one.
  - `sign_in?`: whether the browser has to send the form for the sign-in now (`push_first/1`).

  The questions have an address of their own, `/set-up`. So the way back of the browser closes them, and after a reload they
  begin again. A push on the dim tile of one thing opens a card about that thing alone, and it lies over the page with that
  tile.

  An answer takes a moment, because Home Assistant first says whether the person is still an administrator, and then it
  changes a room. So it goes out beside the page, and the card stays until the answer counts.
  """

  use OracWeb, :verified_routes

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [push_event: 3, push_patch: 2, start_async: 3]

  require Logger

  alias Orac.{Files, SetUp}
  alias Orac.HomeAssistant.SignIn
  alias OracWeb.{Buttons, NewDevices, Person, Ring, Tiles}
  alias Phoenix.LiveView.{JS, Socket}

  @doc """
  How this person gets to the questions: `:here`, or after a `:sign_in`, or not at all. At Orac's own port, eg in Docker,
  Orac does not know yet who they are.
  """
  @spec way(Person.t()) :: :here | :sign_in | nil
  def way(%{administrator?: true}), do: :here
  def way(_nobody_yet), do: if(SignIn.possible?(), do: :sign_in)

  @doc "The push on the key of the first page, by a button. The browser alone can send the form for the sign-in."
  @spec push_first(Socket.t()) :: Socket.t()
  def push_first(socket) do
    case way(socket.assigns.person) do
      :here -> push_patch(socket, to: ~p"/set-up")
      :sign_in -> assign(socket, sign_in?: true)
      nil -> socket
    end
  end

  @doc "Asks what waits for a person now. `files` is the server of the files."
  @spec hear(Socket.t()) :: Socket.t()
  def hear(%{assigns: %{files: files}} = socket) do
    waiting = SetUp.all(files)
    houses = Files.Server.houses(files)

    assign(socket,
      waiting: waiting,
      first_day?: NewDevices.first_day?(houses, waiting),
      nothing?: NewDevices.nothing?(houses, waiting, Files.Server.heard?(files))
    )
  end

  @doc "Whether nobody has set up anything in the house of these files yet, as `OracWeb.NewDevices` says."
  @spec first_day?(GenServer.server()) :: boolean()
  def first_day?(files),
    do: NewDevices.first_day?(Files.Server.houses(files), SetUp.all(files))

  @doc "Asks about everything that waits. When nothing does, the page of the rooms comes."
  @spec begin(Socket.t()) :: Socket.t()
  def begin(%{assigns: %{person: person, waiting: waiting, rooms: rooms}} = socket),
    do: go_on(socket, if(person.administrator?, do: NewDevices.start(waiting, rooms)))

  @doc "Asks what the thing with this tile is. `place` says where the thing itself is. Everybody else reads who can say it."
  @spec ask_about(Socket.t(), Tiles.place()) :: Socket.t()
  def ask_about(%{assigns: %{person: %{administrator?: true}}} = socket, {_room_id, id} = place) do
    %{waiting: waiting, rooms: rooms} = socket.assigns

    case Enum.find(waiting, &(&1.id == id and &1.what?)) do
      nil ->
        Logger.warning("Nobody can say what #{id} is, because Home Assistant does not have it")
        assign(socket, refused: place)

      %{entity: entity} ->
        assign(socket, set_up: NewDevices.start(waiting, rooms, entity))
    end
  end

  def ask_about(socket, _place), do: push_event(socket, "card", %{id: "not-yours"})

  @doc "Takes in what waits now, and which rooms there are."
  @spec look(Socket.t()) :: Socket.t()
  def look(%{assigns: %{set_up: nil}} = socket), do: socket

  def look(%{assigns: %{set_up: run, waiting: waiting, rooms: rooms}} = socket),
    do: go_on(socket, NewDevices.look(run, waiting, rooms))

  @doc """
  What a push beside the card on this page does. At the address of the questions, the browser itself goes back to the rooms. If
  Orac did that, and the same push led to another page, the browser would show the address of the wrong one.
  """
  @spec close_by_hand(page :: atom()) :: JS.t() | String.t()
  def close_by_hand(:set_up), do: JS.patch(~p"/rooms", replace: true)
  def close_by_hand(_page), do: "close_card"

  # A push on the card's no, or beside the card. No answer goes out.
  defp close(socket), do: go_on(socket, nil)

  # After the last question, a person sees the rooms with everything in them.
  defp go_on(%{assigns: %{page: :set_up}} = socket, nil),
    do: push_patch(socket, to: ~p"/rooms", replace: true)

  defp go_on(socket, run), do: assign(socket, set_up: run)

  @doc "The place of the key on the card that has the ring. It begins on the answer that is probably the right one."
  @spec ring(NewDevices.t()) :: Tiles.place()
  def ring(run), do: run |> Ring.on_a_card() |> Ring.place([run.ring, NewDevices.likely(run)])

  @doc "What a button of the handheld, or a key of a keyboard, does on the card, as `OracWeb.Buttons` says."
  @spec button(Socket.t(), Buttons.action()) :: Socket.t()
  def button(%{assigns: %{set_up: run}} = socket, {:ring, direction}) do
    place = run |> Ring.on_a_card() |> Ring.move(ring(run), direction)

    socket
    |> assign(set_up: %{run | ring: place})
    |> push_event("show", %{id: Tiles.dom_id(place)})
  end

  # The browser alone can put a person into the field for a name.
  def button(%{assigns: %{set_up: run}} = socket, :push) do
    {entity, id} = ring(run)

    if NewDevices.new_room?(id),
      do: push_event(socket, "name_room", %{}),
      else: handle("answer_about", %{"device" => entity, "answer" => id}, socket)
  end

  def button(socket, :more), do: pass(socket)
  def button(socket, :no), do: close(socket)

  @doc """
  What a person does on a card, or on the page with the lamps. Each word has the thing that they saw, because the card can be
  about another one by now.
  """
  @spec handle(event :: String.t(), params :: map(), Socket.t()) :: Socket.t()
  def handle("close_card", _nothing, socket), do: close(socket)

  # The card is gone, or its answer is on its way.
  def handle(_event, _params, %{assigns: %{set_up: nil}} = socket), do: socket
  def handle(_event, _params, %{assigns: %{set_up: %{busy: %{}}}} = socket), do: socket

  def handle("answer_about", %{"device" => entity, "answer" => id}, %{assigns: assigns} = socket),
    do: send_answer(socket, NewDevices.answer(assigns.set_up, entity, id))

  def handle("name_room", %{"device" => entity, "name" => name}, %{assigns: assigns} = socket),
    do: send_answer(socket, NewDevices.new_room(assigns.set_up, entity, name))

  def handle("next_device", %{"device" => entity}, %{assigns: %{set_up: run}} = socket) do
    case run.question do
      {_about, %{entity: ^entity}} -> pass(socket)
      _another_one -> socket
    end
  end

  # The second one of two quick pushes on `Save`. A card is there by now.
  def handle(
        _of_the_lamps,
        _params,
        %{assigns: %{set_up: %{question: {_about, _thing}}}} = socket
      ),
      do: socket

  def handle("tick_lamps", %{"lamps" => ticks}, %{assigns: %{set_up: run}} = socket),
    do: assign(socket, set_up: NewDevices.tick(run, ticks))

  def handle("save_lamps", %{"lamps" => ticks}, %{assigns: %{set_up: run}} = socket) do
    run = NewDevices.tick(run, ticks)

    case NewDevices.save(run, Map.keys(ticks)) do
      nil -> socket |> assign(set_up: NewDevices.lamps_are_done(run)) |> look()
      key -> socket |> assign(set_up: run) |> send_answer(key)
    end
  end

  # Goes on to the next device, if there is one.
  defp pass(%{assigns: %{set_up: %{busy: nil} = run}} = socket),
    do: if(NewDevices.more?(run), do: go_on(socket, NewDevices.pass(run)), else: socket)

  defp pass(socket), do: socket

  defp send_answer(socket, nil), do: socket
  defp send_answer(socket, %{call: nil}), do: socket

  defp send_answer(%{assigns: assigns} = socket, %{call: call} = key) do
    %{set_up: run, person: person, files: files, ask: ask} = assigns
    ref = make_ref()

    socket
    |> assign(set_up: NewDevices.busy(run, key, ref))
    |> start_async({:set_up, ref}, fn ->
      with {:ok, person} <- Person.now(person, ask), do: give(call, person, files, ask)
    end)
  end

  defp give({:put, entity, place}, person, files, ask),
    do: SetUp.put(person, entity, place, files, ask)

  defp give({:say_what, entities, what}, person, files, _ask),
    do: SetUp.say_what(person, Enum.map(entities, &{:entity, &1}), what, files)

  @doc "What became of the answer with this `ref`. A person can have closed its card by now."
  @spec done(Socket.t(), reference(), {:ok, term()} | {:exit, term()}) :: Socket.t()
  def done(socket, ref, result) do
    result = in_words(result)

    case socket.assigns do
      %{set_up: %{busy: %{ref: ^ref}} = run} ->
        socket |> assign(set_up: NewDevices.done(run, result)) |> hear() |> look()

      _that_card_is_gone ->
        socket
    end
  end

  defp in_words({:ok, {:error, trouble}}) do
    Logger.warning("An answer about a new device came to nothing: #{inspect(trouble)}")
    {:error, words(trouble)}
  end

  defp in_words({:ok, done}), do: done
  defp in_words({:exit, reason}), do: in_words({:ok, {:error, reason}})

  defp words(:not_allowed), do: Person.no_administrator()
  defp words(:read_only), do: "Orac cannot write into its folder."
  defp words(sentence) when is_binary(sentence), do: sentence

  # Eg somebody else was first. Then the next question comes, and nobody sees this.
  defp words(_something_else), do: "That did not work. Try again."
end
