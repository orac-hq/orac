defmodule OracWeb.PhonesLive do
  @moduledoc """
  The page with the trusted phones. Only such a phone opens what needs Face ID, eg a camera (`Orac.Phones`).

  An administrator of Home Assistant trusts one more there. They write its name, because a phone tells an app only what make it
  is. Then a card shows a QR code, which the camera of that phone reads. On a phone or a tablet, the card also has the same link
  as a key, because nobody can read their own screen with its camera.

  The card goes when that phone has come. It also goes after ten minutes, when its code does not work any more. When the person
  closes the card, the code ends too.

  Before each change, Home Assistant says whether the person is still an administrator (`OracWeb.Person`). At Orac's own port, eg
  in Docker, they also sign in anew before they trust a phone (`OracWeb.Person.new_for/2`).
  """
  use OracWeb, :live_view

  import OracWeb.Screens,
    only: [address: 1, lost: 1, made_up: 1, name_key: 1, pages: 1, question_card: 1]

  alias Orac.{Clock, Files, House, Phones}
  alias Orac.HomeAssistant.SignIn
  alias OracWeb.{AppCameras, Doors, Person, QrCode, Question, SettingUp, TrustLink}

  on_mount {OracWeb.OnlyAdministrators, :phones}

  @impl true
  def mount(_params, session, socket) do
    # A test gives its own ones.
    phones = Map.get(session, "phones", Phones.Server)
    files = Map.get(session, "files", Files.Server)
    house = Map.get(session, "house", House.Server)
    clock = Map.get(session, "clock", &Process.send_after(self(), &1, &2))
    if connected?(socket), do: :ok = Phones.subscribe(phones)

    {:ok,
     socket
     |> assign(page_title: "Trusted phones")
     |> assign(rooms: AppCameras.rooms(house, false), first_day?: SettingUp.first_day?(files))
     |> assign(server: phones, address: Doors.address(socket.host_uri.host), clock: clock)
     |> assign(new: nil, question: nil, trouble: nil)
     |> sign_in_first(session["person"])
     |> look()}
  end

  # The page stays open, so it hears when the sign-in is not new any more. Without a way to sign in, Home Assistant itself has
  # said who the person is.
  defp sign_in_first(%{assigns: %{clock: clock}} = socket, kept) do
    seconds = if SignIn.possible?(), do: Person.new_for(kept)
    if connected?(socket) && seconds, do: clock.(:old_sign_in, :timer.seconds(seconds))
    assign(socket, sign_in_first?: seconds == 0)
  end

  # A card can be about a phone that is there by now, and a question about one that is gone. A question can also need the day by
  # now, because another phone with the same name has come.
  defp look(%{assigns: %{server: phones, new: new, question: question}} = socket) do
    phones = Phones.all(phones)
    new = if new && phone(new.id, phones) == nil, do: new
    question = question && ask_first(id(question), phones)
    assign(socket, phones: phones, new: new, question: question)
  end

  defp phone(id, phones), do: Enum.find(phones, &(&1.id == id))

  defp id(%Question{about: {:phone, id}}), do: id

  @impl true
  def handle_info(:phones_changed, socket), do: {:noreply, look(socket)}

  def handle_info({:over, id}, %{assigns: %{new: %{id: id}}} = socket),
    do: {:noreply, assign(socket, new: nil)}

  def handle_info({:over, _an_older_one}, socket), do: {:noreply, socket}
  def handle_info(:old_sign_in, socket), do: {:noreply, assign(socket, sign_in_first?: true)}

  @impl true
  def handle_event("trust", _name, %{assigns: %{sign_in_first?: true}} = socket),
    do: {:noreply, socket}

  def handle_event("trust", %{"name" => name}, %{assigns: assigns} = socket) do
    with {:ok, person} <- Person.now(assigns.person, assigns.ask),
         {:ok, %{phone: id, code: code, until: until}} <-
           Phones.code(person, name, assigns.server) do
      seconds = max(until - System.os_time(:second), 0)
      assigns.clock.({:over, id}, :timer.seconds(seconds))
      new = %{id: id, name: String.trim(name), link: TrustLink.new(code, assigns.address)}
      {:noreply, assign(socket, new: new, question: nil, trouble: nil)}
    else
      {:error, trouble} -> {:noreply, assign(socket, trouble: words(trouble))}
    end
  end

  def handle_event("close", _nothing, socket), do: {:noreply, close(socket)}

  def handle_event("remove", %{"phone" => id}, %{assigns: %{phones: phones}} = socket) do
    case ask_first(id, phones) do
      nil -> {:noreply, socket}
      question -> {:noreply, socket |> close() |> assign(question: question, trouble: nil)}
    end
  end

  # An answer is for the question that the person saw, and that one can be over by now.
  def handle_event("answer", %{"to" => text, "answer" => answer}, socket) do
    case socket.assigns.question do
      %Question{text: ^text} = question ->
        {:noreply, socket |> assign(question: nil) |> answer(id(question), answer)}

      _another_or_none ->
        {:noreply, socket}
    end
  end

  def handle_event("leave", %{"to" => page}, socket),
    do: {:noreply, push_navigate(socket, to: address(page))}

  # On a computer, Escape leads back, and from a card or a question to the page itself.
  def handle_event("button_down", %{"code" => code}, %{assigns: assigns} = socket) do
    {:go, page} = Buttons.action(:phones, code)

    if assigns.new || assigns.question,
      do: {:noreply, socket |> close() |> assign(question: nil)},
      else: {:noreply, push_navigate(socket, to: address(to_string(page)))}
  end

  def handle_event("button_up", _nothing, socket), do: {:noreply, socket}

  # Who closes the card wants no phone to come any more. That gives nobody a right, so Home Assistant has to say nothing. The
  # page can also go because the person opens the link on this very phone, and then the code has to work.
  defp close(%{assigns: %{new: nil}} = socket), do: socket

  defp close(%{assigns: %{new: %{id: id}} = assigns} = socket) do
    :ok = Phones.remove(assigns.person, id, assigns.server)
    assign(socket, new: nil)
  end

  # The question before a phone goes, or `nil` when it is gone already.
  defp ask_first(id, phones) do
    with %{} = phone <- phone(id, phones) do
      %Question{
        about: {:phone, id},
        text: "Remove #{which(phone, phones)}?",
        answers: {"No, keep it", "Yes, remove it"}
      }
    end
  end

  defp answer(socket, _id, "no"), do: socket

  defp answer(socket, id, "yes"), do: remove(socket, id)

  defp remove(%{assigns: assigns} = socket, id) do
    with {:ok, person} <- Person.now(assigns.person, assigns.ask),
         :ok <- Phones.remove(person, id, assigns.server) do
      look(socket)
    else
      {:error, trouble} -> assign(socket, trouble: words(trouble))
    end
  end

  defp words(:not_allowed), do: Person.no_administrator()
  defp words(:name), do: "Give the phone a name."
  defp words(:not_kept), do: "Orac cannot write that down now."
  defp words(sentence), do: sentence

  @impl true
  def render(assigns) do
    ~H"""
    <div id="hands" phx-hook="Hands" data-codes={Buttons.taken(:phones)} hidden></div>
    <main id="screen" class="frame" data-screen="phones">
      <.made_up />
      <.name_key to={:settings} label="Trusted phones, back to the settings" asks?={true}>
        Trusted phones
      </.name_key>
      <section class="rows phones">
        <ul :if={@phones != []} role="list" class="things">
          <li :for={phone <- @phones} id={"phone-#{phone.id}"} class="phone">
            <span class="its-phone">
              {phone.name} <span :if={came = came(phone, @phones)}>{came}</span>
            </span>
            <button
              type="button"
              id={"remove-#{phone.id}"}
              aria-label={"Remove #{which(phone, @phones)}"}
              phx-click="remove"
              phx-value-phone={phone.id}
              class="tile bg-edge text-paper"
            >
              Remove
            </button>
          </li>
        </ul>
        <.form
          :if={@new == nil and @sign_in_first?}
          for={%{}}
          id="sign-in-first"
          action={~p"/sign-in/phones"}
          class="new-phone"
        >
          <button class="tile">Trust a phone</button>
        </.form>
        <form
          :if={@new == nil and not @sign_in_first?}
          id="new-phone"
          phx-hook="Field"
          phx-submit="trust"
          class="new-phone"
        >
          <input
            type="text"
            id="name-of-phone"
            name="name"
            class="its-name"
            placeholder="Name"
            aria-label="Name"
            required
            maxlength={Phones.longest_name()}
            enterkeyhint="done"
            autocapitalize="words"
            autocomplete="off"
            autocorrect="off"
            spellcheck="false"
          />
          <button id="trust" class="tile">Trust a phone</button>
        </form>
        <p :if={trouble = @trouble || @flash["error"]} role="alert" class="trouble">{trouble}</p>
      </section>
      <.code_card :if={@new} new={@new} />
      <.question_card :if={@question} question={@question} />
      <.pages page={:phones} rooms={@rooms} first_day?={@first_day?} screen={:phones} asks?={true} />
    </main>
    <.lost />
    """
  end

  defp which(%{name: name} = phone, phones),
    do: if(came = came(phone, phones), do: "#{name}, #{came}", else: name)

  # Two phones can have the same name, eg an old one and the new one. Then the day says which one is which. For two that came on
  # one day, it needs the time too. It is `nil` for a phone with a name of its own.
  defp came(%{id: id, name: name} = phone, phones) do
    days = for %{id: other, name: ^name} = one <- phones, other != id, do: day(one)

    cond do
      days == [] -> nil
      day(phone) in days -> "#{day(phone)}, #{time(phone)}"
      true -> day(phone)
    end
  end

  defp day(%{came: came}), do: came |> Clock.at() |> Calendar.strftime("%-d %B %Y")
  defp time(%{came: came}), do: came |> Clock.at() |> Calendar.strftime("%H:%M")

  attr :new, :map, required: true

  defp code_card(assigns) do
    ~H"""
    <div
      id={"code-#{@new.id}"}
      class="over-page"
      phx-mounted={JS.dispatch("question") |> JS.focus_first()}
      phx-remove={JS.dispatch("question") |> JS.dispatch("back", to: "#trust")}
    >
      <div
        role="dialog"
        aria-labelledby="whose-code"
        tabindex="-1"
        phx-click-away="close"
        class="ask code"
      >
        <p id="whose-code">{@new.name}</p>
        <svg viewBox={QrCode.view()} role="img" aria-label="QR code">
          <path d={QrCode.path(@new.link)} />
        </svg>
        <a id="this-one" href={@new.link} target="_blank" class="tile bg-edge text-paper">
          <span class="on-a-phone">This phone</span><span class="on-a-tablet">This tablet</span>
        </a>
      </div>
    </div>
    """
  end
end
