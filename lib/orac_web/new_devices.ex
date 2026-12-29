defmodule OracWeb.NewDevices do
  @moduledoc """
  The questions about the devices that are not set up yet, one after the other, on one screen.

  `Orac.SetUp` says which things wait for a person, and it takes each answer. This module says which question comes next, and
  which answers it has:

  1. `{:where, thing}`: where a thing is that has no room.
  2. `:lamps`: which ones of all the plugs and switches are lamps. In many homes, every light goes on and off by a switch in
     the wall. So one page has all of them, and a person ticks the lamps there.
  3. `{:what, thing}`: what one plug or switch is.

  Each struct is one run through them. A question that a person has passed comes no more in that run. Somebody else can answer
  meanwhile, and a thing can come or go. So `look/3` takes in what is so now.
  """

  alias Orac.Files.{Place, Waiting, Word}
  alias Orac.House.Room

  @enforce_keys [:only]
  defstruct [
    :only,
    :question,
    :ring,
    :busy,
    :trouble,
    waiting: [],
    rooms: [],
    names: %{},
    passed: [],
    ticks: %{},
    lamps?: true
  ]

  @type question :: {:where, Waiting.t()} | {:what, Waiting.t()} | :lamps

  @typedoc "A room that a thing can go into. A new one is not `there?` until the house has it."
  @type room :: %{id: String.t(), name: String.t(), there?: boolean()}

  @typedoc "What goes to `Orac.SetUp`."
  @type call ::
          {:put, entity :: String.t(), Orac.SetUp.place()}
          | {:say_what, [entity :: String.t(), ...], Orac.SetUp.what()}

  @typedoc """
  One key on a card. The name of the thing often says which answer is the right one, and that one is `likely?`. `call` is
  `nil` for the key that opens the field for the name of a new room.
  """
  @type answer :: %{
          id: String.t(),
          words: String.t(),
          likely?: boolean(),
          call: call() | nil
        }

  @typedoc """
  - `only`: the one thing that the card is about when a person has pushed its tile, or `nil` for all of them.
  - `ring`: the key to which a person has moved the ring.
  - `busy`: the answer that is on its way, with its `ref`.
  - `trouble`: why the last answer came to nothing.
  - `rooms`: the rooms in the order that they had at the first question. So each one has the same place on every card, also
    when it is not empty any more.
  - `names`: the name of each device that is in a room already, by its id.
  - `ticks`: what a person has changed on the page with the lamps, by entity.
  - `lamps?`: whether that page can still come. It comes once.
  """
  @type t :: %__MODULE__{
          only: String.t() | nil,
          question: question() | nil,
          ring: OracWeb.Tiles.place() | nil,
          busy: %{ref: reference(), answer: String.t(), call: call()} | nil,
          trouble: String.t() | nil,
          waiting: [Waiting.t()],
          rooms: [room()],
          names: %{(id :: String.t()) => String.t()},
          passed: [String.t()],
          ticks: %{String.t() => boolean()},
          lamps?: boolean()
        }

  # The key that opens the field for the name of a new room.
  @new_room "new-room"

  # The one key of the page with the lamps.
  @save "save"

  @whats [
    lamp: "A lamp",
    heater: "It gets hot",
    stays_on: "It stays on",
    door: "It opens a door or a gate",
    other: "Something else"
  ]

  # What a thing is, by its kind.
  @kinds %{
    tv: "TV",
    player: "Player",
    speaker: "Speaker",
    light: "Light",
    plug: "Plug",
    switch: "Switch"
  }

  # The kinds that belong together, in the order of the questions.
  @order [[:tv, :player], [:speaker], [:light], [:plug, :switch]]

  @doc """
  What waits, in the order of the questions: first what plays, then the lights, and then the plugs and the switches. Each of
  these is in the order of its names.
  """
  @spec in_order([Waiting.t()]) :: [Waiting.t()]
  def in_order(waiting) do
    Enum.sort_by(waiting, fn %{kind: kind, full_name: name, entity: entity} ->
      {Enum.find_index(@order, &(kind in &1)), Word.in_order(name), entity}
    end)
  end

  @doc """
  Whether nobody has set up anything in this house yet, and something waits. Every page of the rooms then says that, because it
  has nothing else to show.

  The files say it. The rooms cannot, because Home Assistant does not know each thing yet while it starts. Then a house with
  many files looks as empty as a new one.
  """
  @spec first_day?([Place.t()], [Waiting.t()]) :: boolean()
  def first_day?(_houses, []), do: false

  def first_day?(houses, _waiting) do
    places = Enum.flat_map(houses, &[&1 | &1.rooms])
    Enum.all?(places, &(&1.devices == [] and &1.activities == []))
  end

  @doc """
  Whether there is nothing in this house for a page, so that no room comes. A room that its file hides is nothing here. Before
  Home Assistant has said what it has (`heard?`), nobody knows that.
  """
  @spec nothing?([Place.t()], [Waiting.t()], heard? :: boolean()) :: boolean()
  def nothing?(houses, waiting, heard?) do
    heard? and waiting == [] and
      Enum.all?(houses, fn %{rooms: rooms, devices: devices, activities: activities} ->
        devices == [] and activities == [] and not Enum.any?(rooms, & &1.show?)
      end)
  end

  @doc "The place of the row that starts the questions on the page of the rooms, as for a tile of `OracWeb.Tiles`."
  @spec place() :: OracWeb.Tiles.place()
  def place, do: {"set-up", "all"}

  @doc "Begins with the first question. With `only`, it is about that thing alone. It gives `nil` when there is none."
  @spec start([Waiting.t()], [Room.t()], only :: String.t() | nil) :: t() | nil
  def start(waiting, rooms, only \\ nil), do: look(%__MODULE__{only: only}, waiting, rooms)

  @doc """
  Takes in what waits now, and which rooms there are. The question stays as long as nobody has answered it, or else the next
  one comes. It gives `nil` when that was the last one.

  While an answer is on its way, the question stays in any case. So one push moves one card.
  """
  @spec look(t(), [Waiting.t()], [Room.t()]) :: t() | nil
  def look(%__MODULE__{} = run, waiting, rooms) do
    run = %{run | waiting: in_order(waiting), rooms: rooms(run.rooms, rooms), names: names(rooms)}
    if run.busy, do: run, else: go_on(run, still(run))
  end

  defp names(rooms) do
    for %{devices: devices} <- rooms,
        %{id: id, name: name} <- devices,
        into: %{},
        do: {id, Word.plain(name)}
  end

  defp go_on(run, nil), do: next(run)
  defp go_on(run, question), do: %{run | question: question}

  # The places of the rooms stay, and one that is new to this screen comes last.
  defp rooms(before, now) do
    now =
      for %Room{house?: false} = room <- now, do: %{id: room.id, name: room.name, there?: true}

    kept =
      for room <- before,
          room = Enum.find(now, if(not room.there?, do: room), &(&1.id == room.id)),
          do: room

    kept ++ Enum.reject(now, fn room -> Enum.any?(kept, &(&1.id == room.id)) end)
  end

  # The same question about the same thing, or `nil` when nobody has to answer it any more.
  defp still(%{question: {about, %{entity: entity}}} = run) do
    thing = run |> open(about) |> Enum.find(&(&1.entity == entity))
    if thing, do: {about, thing}
  end

  defp still(%{question: :lamps, lamps?: true} = run), do: if(open(run, :what) != [], do: :lamps)
  defp still(_no_question_yet), do: nil

  # The things about which nobody has answered this question.
  defp open(run, :where), do: Enum.filter(run.waiting, &(&1.room == nil))
  defp open(run, :what), do: Enum.filter(run.waiting, &(&1.what? and &1.room != nil))

  defp next(run) do
    question = following(run)
    if question, do: %{run | question: question, ring: nil, trouble: nil}
  end

  defp following(run) do
    where = left(run, :where)
    what = left(run, :what)

    cond do
      where != [] -> {:where, hd(where)}
      run.lamps? and length(what) > 1 -> :lamps
      what != [] -> {:what, hd(what)}
      true -> nil
    end
  end

  defp left(%{only: only, passed: passed} = run, about) do
    for %{entity: entity} = thing <- open(run, about),
        entity not in passed and only in [nil, entity],
        do: thing
  end

  @doc "Goes on to the next question without an answer. It gives `nil` when this was the last one."
  @spec pass(t()) :: t() | nil
  def pass(%__MODULE__{question: {_about, %{entity: entity}}} = run),
    do: next(%{run | passed: [entity | run.passed]})

  @doc "Whether another question follows when a person leaves this one open."
  @spec more?(t()) :: boolean()
  def more?(%__MODULE__{question: :lamps}), do: false
  def more?(run), do: pass(run) != nil

  # ---- The cards

  @doc "Which question this is, eg `\"where-light.lamp\"`. Each card has another one."
  @spec id(t()) :: String.t()
  def id(%__MODULE__{question: {about, %{entity: entity}}}), do: "#{about}-#{entity}"

  @doc "The question on the card."
  @spec words(t()) :: String.t()
  def words(%__MODULE__{question: {:where, %{full_name: name}}}), do: "Where is #{name}?"
  def words(%__MODULE__{question: {:what, %{full_name: name}}}), do: "What is #{name}?"

  @doc """
  What the name of the thing leaves open: what it is, when it has only the name of a room, eg a speaker `Kitchen`. Or its room,
  when another one in the house has the same name.
  """
  @spec says(t()) :: String.t() | nil
  def says(%__MODULE__{question: {:where, %{full_name: name, kind: kind}}, rooms: rooms}) do
    if Enum.any?(rooms, &(Word.plain(&1.name) == Word.plain(name))), do: @kinds[kind]
  end

  def says(%__MODULE__{question: {:what, %{id: id, full_name: name} = thing}} = run) do
    others = run.names |> Map.delete(id) |> Map.values()
    if Word.plain(name) in others, do: name_of_room(run, thing)
  end

  defp name_of_room(run, %{room: id}),
    do: Enum.find_value(run.rooms, &if(&1.id == id, do: &1.name))

  @doc "The keys of the card."
  @spec answers(t()) :: [answer()]
  def answers(%__MODULE__{question: {:where, thing}, rooms: rooms}) do
    likely = likely_room(thing.full_name, rooms)

    rooms =
      for room <- rooms do
        place = if room.there?, do: room.id, else: {:new, room.name}
        key(room.id, room.name, room == likely, {:put, thing.entity, place})
      end

    rooms ++
      [
        key(@new_room, "New room", false, nil),
        key("hidden", "Hide it", false, {:put, thing.entity, :hidden})
      ]
  end

  # On the page with the lamps, a person has seen that name already, and said that it is no lamp.
  def answers(%__MODULE__{question: {:what, thing}} = run) do
    for {what, words} <- @whats do
      likely? = what == :lamp and run.lamps? and lamp?(thing.full_name)
      key(to_string(what), words, likely?, {:say_what, [thing.entity], what})
    end
  end

  defp key(id, words, likely?, call), do: %{id: id, words: words, likely?: likely?, call: call}

  # Of `Den` and `Guest Den`, the longer one is meant.
  defp likely_room(name, rooms) do
    rooms
    |> Enum.filter(&in_name?(name, &1.name))
    |> Enum.max_by(&String.length(&1.name), fn -> nil end)
  end

  # Whole words count. So `Den` is not in `Garden Light`.
  defp in_name?(name, words), do: String.contains?(dashes(name), dashes(words))
  defp dashes(words), do: "-#{Word.slug(words)}-"

  @doc """
  Whether a name says that this is a lamp. Only whole words count, because a wrong one can move something: a `Skylight` and a
  `Flood Lighting Gate` can open. A `Heat Lamp` gets hot.
  """
  @spec lamp?(name :: String.t()) :: boolean()
  def lamp?(name) do
    words = name |> Word.slug() |> String.split("-")

    Enum.any?(words, &(&1 in ~w(light lights lamp lamps))) and
      not Enum.any?(words, &String.starts_with?(&1, "heat"))
  end

  @doc "The places of the keys, as for a tile of `OracWeb.Tiles`. The page with the lamps has none."
  @spec places(t()) :: [OracWeb.Tiles.place()]
  def places(%__MODULE__{question: :lamps}), do: []

  def places(%__MODULE__{question: {_about, %{entity: entity}}} = run),
    do: for(%{id: id} <- answers(run), do: {entity, id})

  @doc "The key that is probably the right one, or `nil`."
  @spec likely(t()) :: OracWeb.Tiles.place() | nil
  def likely(%__MODULE__{question: :lamps}), do: nil

  def likely(%__MODULE__{question: {_about, %{entity: entity}}} = run),
    do: Enum.find_value(answers(run), &if(&1.likely?, do: {entity, &1.id}))

  @doc "Whether this is the key that opens the field for the name of a new room."
  @spec new_room?(answer_id :: String.t()) :: boolean()
  def new_room?(id), do: id == @new_room

  # ---- The page with the lamps

  @doc """
  Each plug and switch on the page with the lamps, whether it is ticked, and the name of its room if its own name does not say
  that. The tick is there already when the name says that it is a lamp (`lamp?/1`).
  """
  @spec lamps(t()) :: [%{thing: Waiting.t(), ticked?: boolean(), room: String.t() | nil}]
  def lamps(%__MODULE__{ticks: ticks} = run) do
    for %{entity: entity, full_name: name} = thing <- open(run, :what) do
      room = name_of_room(run, thing)

      %{
        thing: thing,
        ticked?: Map.get_lazy(ticks, entity, fn -> lamp?(name) end),
        room: if(room != nil and not in_name?(name, room), do: room)
      }
    end
  end

  @doc "Takes in what is ticked now, by entity, as `\"true\"` or `\"false\"`."
  @spec tick(t(), %{String.t() => String.t()}) :: t()
  def tick(%__MODULE__{} = run, ticks),
    do:
      update_in(run.ticks, &Map.merge(&1, Map.new(ticks, fn {id, on} -> {id, on == "true"} end)))

  @doc """
  What the key `Save` of that page does, or `nil` when nothing is ticked. `seen` has the entities that the person saw there.
  What came to the list at the last moment stays as it is, also when its name says that it is a lamp.
  """
  @spec save(t(), seen :: [entity :: String.t()]) :: answer() | nil
  def save(%__MODULE__{question: :lamps} = run, seen) do
    ticked = for %{thing: %{entity: entity}, ticked?: true} <- lamps(run), do: entity

    case Enum.filter(ticked, &(&1 in seen)) do
      [] -> nil
      lamps -> key(@save, "Save", true, {:say_what, lamps, :lamp})
    end
  end

  # ---- An answer

  @doc "The key that a person has pushed, or `nil` when the card is not about this thing any more."
  @spec answer(t() | nil, entity :: String.t(), answer_id :: String.t()) :: answer() | nil
  def answer(%__MODULE__{question: {_about, %{entity: entity}}} = run, entity, id),
    do: Enum.find(answers(run), &(&1.id == id))

  def answer(_another_question, _entity, _id), do: nil

  @doc "The answer that a new room with this name is. An empty name is none."
  @spec new_room(t() | nil, entity :: String.t(), name :: String.t()) :: answer() | nil
  def new_room(%__MODULE__{question: {:where, %{entity: entity}}}, entity, name) do
    name = String.trim(name)
    if name != "", do: key(@new_room, name, true, {:put, entity, {:new, name}})
  end

  def new_room(_another_question, _entity, _name), do: nil

  @doc "The answer goes out. Until `done/2`, this screen takes no other one."
  @spec busy(t(), answer(), reference()) :: t()
  def busy(%__MODULE__{busy: nil} = run, %{id: id, call: call}, ref),
    do: %{run | busy: %{ref: ref, answer: id, call: call}, trouble: nil}

  @doc "Whether the answer of this key is on its way."
  @spec busy?(t(), answer_id :: String.t()) :: boolean()
  def busy?(%__MODULE__{busy: busy}, id), do: busy != nil and busy.answer == id

  @doc "Whether the name of a new room is on its way."
  @spec names_room?(t()) :: boolean()
  def names_room?(run), do: busy?(run, @new_room)

  @doc "Whether the page with the lamps saves now."
  @spec saves?(t()) :: boolean()
  def saves?(run), do: busy?(run, @save)

  @doc """
  What became of the answer: what `Orac.SetUp` gave, or a sentence for the person. After this, `look/3` says which question
  comes.
  """
  @spec done(t(), :ok | {:ok, place_id :: String.t()} | {:error, sentence :: String.t()}) :: t()
  def done(%__MODULE__{} = run, {:error, sentence}), do: %{run | busy: nil, trouble: sentence}

  # The house can be some seconds late with a new room, and the next thing can be in there too.
  def done(%__MODULE__{busy: %{call: {:put, _entity, {:new, name}}}} = run, {:ok, id}) do
    made = %{id: id, name: name, there?: false}
    there? = Enum.any?(run.rooms, &(&1.id == id))
    %{run | busy: nil, rooms: if(there?, do: run.rooms, else: run.rooms ++ [made])}
  end

  def done(%__MODULE__{} = run, _ok), do: %{run | busy: nil} |> lamps_are_done()

  @doc "The page with the lamps is over. Each thing that is left there gets a card of its own."
  @spec lamps_are_done(t()) :: t()
  def lamps_are_done(%__MODULE__{question: :lamps} = run), do: %{run | lamps?: false}
  def lamps_are_done(run), do: run
end
