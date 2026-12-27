defmodule OracWeb.SetUpScreens do
  @moduledoc """
  What a person sees of the devices that are not set up yet:

  - the first page of a house where nobody has set up anything yet;
  - the last row on the page of the rooms;
  - a card with one question about one device;
  - the page with all plugs and switches, where a person ticks the lamps.

  `OracWeb.NewDevices` says which question comes and which answers it has, and `OracWeb.SettingUp` takes the answer.
  """

  use OracWeb, :html

  import OracWeb.Parts, except: [lamps: 1]
  import OracWeb.Screens, only: [houses_key: 1, logo: 1, message: 1, name_key: 1, settings_key: 1]

  alias OracWeb.{Language, NewDevices, Tiles}

  # In letters. The name of a room is also the name of its folder.
  @longest_name 50

  # ---- The first page

  @doc """
  The first page of a house where nobody has set up anything yet. Everybody sees how many devices wait. The key is for a person
  who can set them up, or who can still say at Home Assistant that they are one.

  While nothing waits, only its head is there, because Orac still reads what Home Assistant has.
  """
  attr :house, :string, required: true, doc: "the name of the house"
  attr :language, :string, required: true, doc: "of the home, as `OracWeb.Language` has it"
  attr :waiting, :list, required: true, doc: "as `Orac.SetUp` gives it"
  attr :way, :atom, required: true, doc: "as `OracWeb.SettingUp.way/1` gives it"
  attr :sign_in?, :boolean, required: true, doc: "whether the browser sends the form now"
  attr :trouble, :string, default: nil, doc: "why the sign-in did not work"
  attr :wrong?, :boolean, required: true, doc: "as for `OracWeb.Screens.rooms/1`"

  def first_day(assigns) do
    ~H"""
    <header class="top-rooms">
      <.logo />
      <.houses_key house={@house} lang={Language.of_name(@house, @language)} />
      <.settings_key wrong?={@wrong?} />
    </header>
    <.message :if={@waiting == []} id="nothing" why={:reading} />
    <section :if={@waiting != []} id="first-day" class="first-day">
      <h1>{not_set_up(@waiting)}</h1>
      <p :if={@trouble} role="alert" class="trouble">{@trouble}</p>
      <button
        :if={@way == :here}
        type="button"
        id="set-them-up"
        phx-click={JS.patch(~p"/set-up")}
        data-ring
        data-codes={Buttons.codes(:push)}
        class="tile light bg-yellow text-ink"
      >
        {set_up(@waiting)}<span class="ring-name">{Buttons.name(:push)}</span>
      </button>
      <.form
        :if={@way == :sign_in}
        for={%{}}
        id="sign-in-first"
        action={~p"/sign-in/set-up"}
        phx-trigger-action={@sign_in?}
      >
        <button
          id="set-them-up"
          data-ring
          data-codes={Buttons.codes(:push)}
          class="tile light bg-yellow text-ink"
        >
          {set_up(@waiting)}<span class="ring-name">{Buttons.name(:push)}</span>
        </button>
      </.form>
    </section>
    """
  end

  defp not_set_up([%{full_name: name}]), do: "#{name} is not set up yet."
  defp not_set_up(waiting), do: "#{length(waiting)} devices are not set up yet."

  defp set_up([_only_one]), do: "Set it up"
  defp set_up(_waiting), do: "Set them up"

  # ---- The last row on the page of the rooms

  @doc "The names of all devices that are not set up yet, as one key to the questions about them."
  attr :waiting, :list, required: true, doc: "as `Orac.SetUp` gives it"
  attr :ring?, :boolean, required: true

  def not_yet(assigns) do
    names = for %{full_name: name} <- NewDevices.in_order(assigns.waiting), do: name
    {names, [last]} = Enum.split(names, -1)
    assigns = assign(assigns, names: names, last: last)

    ~H"""
    <button
      type="button"
      id={Tiles.dom_id(NewDevices.place())}
      phx-click={JS.patch(~p"/set-up")}
      data-ring={@ring?}
      data-codes={@ring? && Buttons.codes(:push)}
      class="not-yet"
    >
      <span class="room-key">Not set up yet</span>
      <span class="which">
        <span :for={name <- @names}>{name <> ", "}</span><span>{@last}</span>
      </span>
      <span :if={@ring?} class="ring-name">{Buttons.name(:push)}</span>
    </button>
    """
  end

  # ---- The cards

  @doc """
  One question about one device, over the lower end of its page. A push beside the card closes it.

  The page says when the card comes and goes, as for `OracWeb.Screens.question_card/1`. Each question is a card of its own, and
  a push of a button says which one the page showed (`data-question`). So the second one of two quick pushes answers no question
  that came after the first one.

  The key `New room` opens a field in the place of the answers, and only the browser knows that (`assets/js/new_room.js`). An
  iPhone opens its keyboard only for the push itself.
  """
  attr :run, NewDevices, required: true
  attr :language, :string, required: true, doc: "as for `first_day/1`"
  attr :ring, :any, required: true, doc: "the place of the key that the button A pushes"
  attr :close, :any, required: true, doc: "what a push beside the card does"
  attr :from, :any, required: true, doc: "the place of what a person pushed for this card"

  def card(%{run: %{question: {_about, %{entity: entity}}} = run} = assigns) do
    answers = NewDevices.answers(run)

    assigns =
      assign(assigns,
        id: NewDevices.id(run),
        device: entity,
        answers: answers,
        new_room?: Enum.any?(answers, &NewDevices.new_room?(&1.id)),
        says: NewDevices.says(run),
        longest_name: @longest_name
      )

    ~H"""
    <div
      id={"card-#{@id}"}
      class="over-page"
      phx-mounted={JS.dispatch("question") |> JS.focus_first()}
      phx-remove={
        JS.dispatch("question")
        |> JS.dispatch("back", to: "[id=#{inspect(Tiles.dom_id(@from))}]")
      }
    >
      <div
        role="dialog"
        aria-labelledby={"asks-#{@id}"}
        data-question={@id}
        phx-click-away={@close}
        class="ask one-of"
      >
        <p id={"asks-#{@id}"}>
          {NewDevices.words(@run)} <span :if={@says}>{@says}</span>
          <span :if={@run.trouble} role="alert">{@run.trouble}</span>
        </p>
        <div>
          <.answer
            :for={answer <- @answers}
            place={{@device, answer.id}}
            answer={answer}
            lang={if room?(answer), do: Language.of_name(answer.words, @language)}
            form={"new-room-#{@id}"}
            busy?={NewDevices.busy?(@run, answer.id)}
            ring?={{@device, answer.id} == @ring}
          />
        </div>
        <button
          :if={NewDevices.more?(@run)}
          type="button"
          id={"next-#{@id}"}
          aria-label="The next device"
          phx-click="next_device"
          phx-value-device={@device}
          data-codes={Buttons.codes(:more)}
          class="next-one"
        >
          <.icon name="more" class="h-6" />
          <.button_name action={:more} />
        </button>
        <form
          :if={@new_room?}
          id={"new-room-#{@id}"}
          phx-hook="NewRoom"
          data-device={@device}
          class="new-room"
        >
          <input
            type="text"
            id={"name-#{@id}"}
            phx-update="ignore"
            aria-label="New room"
            maxlength={@longest_name}
            enterkeyhint="done"
            autocapitalize="words"
            autocomplete="off"
            autocorrect="off"
            spellcheck="false"
            class="its-name"
          />
          <button
            id={"save-#{@id}"}
            aria-busy={NewDevices.names_room?(@run) && "true"}
            class="tile light bg-yellow text-ink"
          >
            Save
          </button>
        </form>
      </div>
    </div>
    """
  end

  attr :place, :any, required: true
  attr :answer, :map, required: true, doc: "as `OracWeb.NewDevices.answers/1` gives it"
  attr :lang, :string, required: true
  attr :form, :string, required: true, doc: "the id of the form for a new room"
  attr :busy?, :boolean, required: true
  attr :ring?, :boolean, required: true

  defp answer(assigns) do
    ~H"""
    <button
      type="button"
      id={Tiles.dom_id(@place)}
      lang={@lang}
      data-ring={@ring?}
      data-codes={@ring? && Buttons.codes(:push)}
      aria-busy={@busy? && "true"}
      class={["tile", shade(@answer)]}
      {push(@answer, @place, @form)}
    >
      <.tile_name name={@answer.words} tile={:answer} />
      <span :if={@ring?} class="ring-name">{Buttons.name(:push)}</span>
    </button>
    """
  end

  # A room has the shade of the rooms here too.
  defp shade(%{likely?: true}), do: "light bg-yellow text-ink"
  defp shade(answer), do: if(room?(answer), do: "bg-room text-paper", else: "bg-edge text-paper")

  # The others are words of Orac, eg `New room`.
  defp room?(%{call: {:put, _entity, place}}), do: place != :hidden
  defp room?(_answer), do: false

  defp push(%{call: nil}, _place, form),
    do: %{"phx-click": JS.dispatch("name_room", to: "[id=#{inspect(form)}]")}

  defp push(_answer, {device, id}, _form),
    do: %{"phx-click": "answer_about", "phx-value-device": device, "phx-value-answer": id}

  @doc "What everybody else reads for some seconds after a push on the tile of such a device (assets/js/hands.js)."
  def not_yours(assigns) do
    ~H"""
    <div role="status" class="over-page pointer-events-none">
      <p id="not-yours" class="card" hidden>
        <strong>An administrator first says what it is.</strong>
      </p>
    </div>
    """
  end

  # ---- The page with the lamps

  @doc """
  All plugs and switches that nobody has named, each with a box for a tick, and one key for all of them.

  The browser sends the state of each box that it shows. So a tick is still there after the phone has slept, and what comes to
  the list at the last moment stays as it is.
  """
  attr :run, NewDevices, required: true
  attr :language, :string, required: true, doc: "as for `first_day/1`"

  def lamps(assigns) do
    assigns = assign(assigns, lamps: NewDevices.lamps(assigns.run))

    ~H"""
    <.name_key to={:rooms} label="Which ones are lamps?">Which ones are lamps?</.name_key>
    <form
      id="lamps"
      aria-label="Which ones are lamps?"
      phx-mounted={JS.focus_first()}
      phx-change="tick_lamps"
      phx-submit="save_lamps"
      class="contents"
    >
      <section class="rows">
        <div class="things">
          <label
            :for={
              %{thing: %{entity: entity, full_name: name}, ticked?: ticked?, room: room} <- @lamps
            }
            id={"lamp-#{entity}"}
            lang={Language.of_name(name, @language)}
            class="tile pick"
          >
            <input type="hidden" name={"lamps[#{entity}]"} value="false" />
            <input
              type="checkbox"
              id={"tick-#{entity}"}
              name={"lamps[#{entity}]"}
              value="true"
              checked={ticked?}
              class="sr-only"
            />
            <.tile_name name={name} tile={:arrow} />
            <span :if={room} class="says">{room}</span>
            <span class="box"><.icon name="tick" stroke={3.4} class="h-(--picture)" /></span>
          </label>
        </div>
      </section>
      <p :if={@run.trouble} role="alert" class="trouble">{@run.trouble}</p>
      <button
        id="save-lamps"
        aria-busy={NewDevices.saves?(@run) && "true"}
        class="tile save-it light bg-yellow text-ink"
      >
        Save
      </button>
    </form>
    """
  end
end
