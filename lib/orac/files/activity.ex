defmodule Orac.Files.Activity do
  @moduledoc """
  An activity as its file describes it, or the one that a player or a TV brings by itself, eg Watch Roku.

  - `hub`: the entity of the hub that knows the steps for the devices behind it, and the hub's name for the activity.
  - `remote`: the device that gets the keys of the remote. With `remote_lost?`, there is a line for it that gives no device yet,
    eg because the file of that device has a mistake.
  - `input`: the key that switches the TV to an activity of a hub.
  - `start` and `stop`: its steps, in their order. Beside a hub, they are for what that hub does not reach, eg a lamp. With no
    hub, and with no step for a TV, a player or a speaker, Orac starts the device in `remote` in the way that it knows. With
    `step_lost?`, there is a line under `start:` that gives no step yet, eg because it has a typo.
  - `before_off`: the key of that device that goes out before the hub turns the activity off.
  - `rows`: the rows of its panel. The standard one is the whole remote.
  - `beside_a_player?`: whether it is the one that a TV brings by itself in a room that has a player too. The room has it only
    when Home Assistant can turn that TV on.

  An activity for the whole house has only steps for its start, eg to turn every room off. It never ends, because nothing
  plays in a whole house.

  A device or a room stands here by its id.
  """

  alias Orac.Files.{Device, Entities, Fields, Index, Source, Type, Word}
  alias Orac.House.{Key, Panel}

  @standard [[{:block, :remote}]]

  @enforce_keys [:id, :folder, :name]
  defstruct [
    :id,
    :folder,
    :name,
    hub: nil,
    remote: nil,
    remote_lost?: false,
    input: nil,
    start: [],
    step_lost?: false,
    stop: [],
    before_off: nil,
    rows: @standard,
    standard: @standard,
    beside_a_player?: false
  ]

  @typedoc """
  One step: this thing gets this key. `plays?` says whether it is a TV, a player or a speaker. Each other thing goes on or off,
  and a room only goes off.
  """
  @type step :: %{thing: String.t(), key: Key.t() | String.t(), plays?: boolean()}

  @type t :: %__MODULE__{
          id: String.t(),
          folder: String.t(),
          name: String.t(),
          hub: Entities.hub() | nil,
          remote: String.t() | nil,
          remote_lost?: boolean(),
          input: Key.t() | String.t() | nil,
          start: [step()],
          step_lost?: boolean(),
          stop: [step()],
          before_off: Key.t() | String.t() | nil,
          rows: [[Panel.draft()]],
          standard: [[Panel.draft()]],
          beside_a_player?: boolean()
        }

  @doc """
  The activity of a file, and what is wrong in it. `things` are the devices and the rooms of all houses.

  In place of the activity comes the one of `Orac.Files.Index.lost/2` when a line that it needs is wrong or missing, or nobody
  can read its file.
  """
  @spec new(Source.t(), Fields.t() | :lost, [Index.thing()], Entities.known()) ::
          {t() | Index.thing(), [Fields.wrong()]}
  def new(source, :lost, _things, _known), do: {lost(source), []}

  def new(source, fields, things, known) do
    {fields, not_here} = for_the_place(fields, source.folder)

    with {:ok, hub, no_hub} <- Entities.hub(fields, known),
         :ok <- does_something(fields, source.folder) do
      start = steps(fields[:start], hub, things, source.folder)
      step_lost? = not Enum.all?(start, &match?({_line, {:ok, _step, _thing, _text}}, &1))
      starts? = hub != nil or Enum.any?(start, &plays_perhaps?/1)
      runs? = starts? or is_map_key(fields, :remote)
      stop = fields[:stop] |> steps(hub, things, source.folder) |> only_after_a_start(runs?)
      {remote, wrong_remote} = remote(fields[:remote], things, source.folder, starts?)
      {input, wrong_input} = input(fields[:input], hub, remote, things, source.folder)
      rooms = if(hub, do: [source.folder], else: []) ++ starts_in(remote, start)
      {start, wrong_start} = in_order(start, &off_below_start(&1, rooms))
      {stop, wrong_stop} = in_order(stop, &off_below_stop/1)
      {before_off, wrong_key} = before_off(fields[:before_off], hub, remote)

      activity = %__MODULE__{
        id: source.id,
        folder: source.folder,
        name: name(source, fields),
        hub: hub,
        remote: if(is_struct(remote), do: remote.id),
        remote_lost?: remote == :lost,
        input: input,
        start: start,
        step_lost?: step_lost?,
        stop: stop,
        before_off: before_off
      }

      wrong = wrong_remote ++ wrong_input ++ wrong_start ++ wrong_stop ++ wrong_key
      {activity, not_here ++ no_hub ++ wrong}
    else
      {:error, wrong} -> {lost(source), not_here ++ [wrong]}
    end
  end

  defp lost(source),
    do: Index.lost(source, name(source, Fields.readable(:activity, source.text)))

  @doc """
  The activity that a player or a TV brings by itself. Nobody knows what a lost device is, so it can bring one too, and that one
  is lost as well.
  """
  @spec watch(Index.thing()) :: t() | Index.thing()
  def watch(%{id: device, folder: folder, name: name} = thing) do
    id = folder <> "/watch-" <> Path.basename(device)
    name = "Watch " <> name

    case thing do
      %Device{} -> %__MODULE__{id: id, folder: folder, name: name, remote: device}
      %{lost?: true} -> Index.lost(%{kind: :activity, id: id, folder: folder}, name)
    end
  end

  @doc """
  The way that Orac knows to start a player or a TV: which thing gets which key, in their order. `tv` is the one that the player
  plays on, and `input` is the key that switches it to the player. An activity with no step for these goes this way, and the text
  for a new one has it too.
  """
  @spec known_way(one, tv :: one | nil, input :: Key.t() | String.t() | nil) ::
          [{one, Key.t() | String.t()}]
        when one: term()
  def known_way(one, nil, _input), do: [{one, :power_on}]

  def known_way(player, tv, input),
    do: [{player, :power_on}, {tv, :power_on} | for(key <- List.wrap(input), do: {tv, key})]

  @doc """
  Whether the activity has a hub, a device for the remote, or a step for a TV, a player or a speaker. One without all of these
  never runs: it only turns things on or off.
  """
  @spec plays?(t()) :: boolean()
  def plays?(%{hub: hub, remote: remote, start: start}),
    do: hub != nil or remote != nil or Enum.any?(start, & &1.plays?)

  @doc """
  The words that the panel of the activity can have: those of the device that gets its keys. `devices` are those of the whole
  house.
  """
  @spec words(t(), devices :: [Device.t()]) :: Orac.Files.Panel.parts()
  def words(%{remote: remote}, devices) do
    case Enum.find(devices, &(&1.id == remote)) do
      nil -> Orac.Files.Panel.words()
      device -> Type.words(device.type)
    end
  end

  # A room is in the folder of its house, and a house is in none.
  defp for_the_place(fields, folder) do
    if folder =~ "/" do
      {fields, []}
    else
      {of_a_room, fields} =
        Map.split(fields, [:hub, :hub_name, :remote, :input, :stop, :before_off])

      {fields, Enum.map(of_a_room, &only_in_a_room/1)}
    end
  end

  defp only_in_a_room({:stop, [{_step, line} | _more]}),
    do: {line, "only an activity of a room has stop:, so take it out with the steps below it"}

  defp only_in_a_room({_field, {_value, line}}),
    do: {line, "only an activity of a room has this line, so take it out"}

  defp does_something(fields, folder) do
    if Enum.any?([:hub, :start, :remote], &is_map_key(fields, &1)) do
      :ok
    else
      step = if folder =~ "/", do: "tv: On", else: "kitchen: Off"
      {:error, {nil, "write what it does, eg start: and below it a line   - #{step}"}}
    end
  end

  defp name(_source, %{name: {name, _line}}), do: name
  defp name(_source, %{hub_name: {name, _line}}), do: name
  defp name(source, _fields), do: Word.title(source.name)

  # The line can be there and give no device, because it has a mistake itself, or because the file of the device has one. A person
  # then reads about that one, and not about the lines that count on the device too.
  defp remote(nil, _things, _folder, _starts?), do: {nil, []}

  defp remote({text, line}, things, folder, starts?) do
    case Index.find(things, text, folder) do
      {:ok, %Device{type: type} = device} ->
        case no_remote(type, starts?) do
          nil -> {device, []}
          why -> {:lost, [{line, "#{text} has #{why}"}]}
        end

      {:ok, %{lost?: true}} ->
        {:lost, []}

      {:ok, _room} ->
        {:lost, [{line, "#{text} is a room. Name a device of it, eg #{text}/tv"}]}

      {:error, text} ->
        {:lost, [{line, text}]}
    end
  end

  # A speaker has no arrows, but it can have the keys for what plays. It is never off, so it cannot say whether an activity
  # runs that is only about itself.
  defp no_remote(%{blocks: blocks, keys: keys}, starts?) do
    plays? = Enum.any?(keys, &(&1.key in Key.playing()))
    on? = Enum.any?(keys, &(&1.key == :power_on))

    cond do
      :remote in blocks -> nil
      not plays? -> "no remote"
      starts? or on? -> nil
      true -> "no On, so write start: too, and below it a step, eg   - tv: On"
    end
  end

  defp input({word, line}, nil, _remote, _things, _folder),
    do:
      {nil, [{line, "with no hub, this input is a step under start:, like this: - tv: #{word}"}]}

  # The keys of an activity can go to a TV itself. Then it is that one, and with a lost device nobody knows that.
  defp input(input, _hub, :lost, things, folder) do
    {input, _perhaps_wrong} = Device.input(input, Device.tv(things, folder))
    {input, []}
  end

  defp input(input, _hub, remote, things, folder) do
    if remote && Device.is?(remote, "tv"),
      do: Device.input(input, remote),
      else: Device.input(input, Device.tv(things, folder))
  end

  # Each step with its line, its thing and the name that the line has for it, or what is wrong with the step.
  defp steps(nil, _hub, _things, _folder), do: []

  defp steps(steps, hub, things, folder) do
    for {{text, word}, line} <- steps do
      with {:ok, thing} <- Index.find(things, text, folder),
           :ok <- reached(thing, hub),
           {:ok, key} <- key(thing, word, text) do
        {line, {:ok, %{thing: thing.id, key: key, plays?: thing_plays?(thing)}, thing, text}}
      else
        :lost -> {line, :lost}
        {:error, said} -> {line, {:error, said}}
      end
    end
  end

  # The hub turns such a thing on, also one with a way of its own beside the hub.
  defp reached(%Device{hub: %{entity: hub}}, %{entity: hub}),
    do: {:error, "the hub knows the steps for this device, so take this line out"}

  defp reached(_thing, _hub), do: :ok

  defp thing_plays?(%Device{type: %{is: is}}), do: Type.plays?(is)
  defp thing_plays?(_room), do: false

  # A step with a mistake can be the one that something plays with.
  defp plays_perhaps?({_line, {:ok, step, _thing, _text}}), do: step.plays?
  defp plays_perhaps?({_line, _lost_or_wrong}), do: true

  # The rooms in which the activity starts something.
  defp starts_in(remote, start) do
    started =
      for {_line, {:ok, %{plays?: true, key: key}, thing, _text}} <- start,
          key != :power_off,
          do: thing

    for %{folder: folder} <- [remote | started], do: folder
  end

  # With only lamps, plugs and groups, nothing says that the activity is on. So no Off ends it.
  defp only_after_a_start([{line, _step} | _more], false) do
    said =
      "only an activity with a TV, a player or a speaker has an end, so take out stop: and the steps below it"

    [{line, {:error, said}}]
  end

  defp only_after_a_start(steps, _runs?), do: steps

  # The steps that count, and what is wrong in the others.
  defp in_order(steps, check) do
    Enum.flat_map_reduce(steps, [], fn {line, step}, wrong ->
      with {:ok, step, thing, text} <- step, :ok <- check.({thing, text}) do
        {[step], wrong}
      else
        :lost -> {[], wrong}
        {:error, said} -> {[], wrong ++ [{line, said}]}
      end
    end)
  end

  defp off_below_start({%Device{}, _text}, _rooms), do: :ok

  defp off_below_start({%{id: room}, text}, rooms) do
    if room in rooms,
      do: {:error, "this activity starts something in #{text}, so take this line out"},
      else: :ok
  end

  defp off_below_stop({%Device{}, _text}), do: :ok

  defp off_below_stop({_room, text}) do
    {:error,
     "#{text} is a room, and below stop: only its devices go off, like this: - #{text}/tv: Off"}
  end

  # Orac sets the level of a speaker itself. In a step, nobody knows from which level that goes on.
  defp key(%Device{type: type} = device, word, text) do
    with {:ok, key} <- Type.key(type, word) do
      cond do
        key in Key.sound() and not Type.command?(type, key) ->
          {:error, "a step cannot change the volume of #{text}, so take this line out"}

        key not in [:power_on, :power_off] and not thing_plays?(device) ->
          {:error, "a step only turns #{text} on or off, like this: - #{text}: Off"}

        true ->
          {:ok, key}
      end
    end
  end

  defp key(%{lost?: true}, _word, _text), do: :lost

  defp key(_room, word, text) do
    if Word.off?(word),
      do: {:ok, :power_off},
      else: {:error, "#{text} is a room, and a room only goes off, like this: - #{text}: Off"}
  end

  defp before_off(nil, _hub, _remote), do: {nil, []}

  defp before_off({word, line}, nil, _remote),
    do:
      {nil,
       [{line, "without a hub, this button is a step under stop:, like this: - tv: #{word}"}]}

  defp before_off({_word, line}, _hub, nil),
    do: {nil, [{line, "write the line remote: too, because this button goes to that device"}]}

  defp before_off(_line, _hub, :lost), do: {nil, []}

  defp before_off({word, line}, _hub, remote) do
    case Type.key(remote.type, word) do
      {:ok, key} -> {key, []}
      {:error, text} -> {nil, [{line, text}]}
    end
  end
end
