defmodule Orac.Files.Activity do
  @moduledoc """
  An activity as its file describes it, or the one that a player or a TV brings by itself, eg Watch Roku.

  - `hub`: the entity of the hub that knows its steps, and the hub's name for it. The hub then does all of them.
  - `remote`: the device that gets the keys of the remote.
  - `input`: the key that switches the TV to an activity of a hub.
  - `start` and `stop`: its steps, in their order, for an activity with no hub. With no step to start it, Orac starts the
    device in `remote` in the way that it knows.
  - `before_off`: the key of that device that goes out before the hub turns the activity off.
  - `rows`: the rows of its panel. The standard one is the whole remote.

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
    input: nil,
    start: [],
    stop: [],
    before_off: nil,
    rows: @standard,
    standard: @standard
  ]

  @typedoc "One step: this thing gets this key."
  @type step :: %{thing: String.t(), key: Key.t() | String.t()}

  @type t :: %__MODULE__{
          id: String.t(),
          folder: String.t(),
          name: String.t(),
          hub: Entities.hub() | nil,
          remote: String.t() | nil,
          input: Key.t() | String.t() | nil,
          start: [step()],
          stop: [step()],
          before_off: Key.t() | String.t() | nil,
          rows: [[Panel.draft()]],
          standard: [[Panel.draft()]]
        }

  @doc """
  The activity of a file, and what is wrong in it. `things` are the devices and the rooms of all houses.

  In place of the activity comes `:lost` when a line is wrong that it needs.
  """
  @spec new(Source.t(), Fields.t(), [Index.thing()], Entities.names()) ::
          {t() | :lost, [Fields.wrong()]}
  def new(source, fields, things, names) do
    with {:ok, hub, no_hub} <- Entities.hub(fields, names),
         :ok <- does_something(fields) do
      starts? = hub != nil or is_map_key(fields, :start)
      {remote, wrong_remote} = remote(fields[:remote], things, source.folder, starts?)
      {input, wrong_input} = input(fields[:input], hub, remote, things, source.folder)
      {start, wrong_start} = steps(fields[:start], hub, things, source.folder)
      {stop, wrong_stop} = steps(fields[:stop], hub, things, source.folder)
      {before_off, wrong_key} = before_off(fields[:before_off], hub, remote)

      activity = %__MODULE__{
        id: source.id,
        folder: source.folder,
        name: name(source, fields, hub),
        hub: hub,
        remote: remote && remote.id,
        input: input,
        start: start,
        stop: stop,
        before_off: before_off
      }

      wrong = wrong_remote ++ wrong_input ++ wrong_start ++ wrong_stop ++ wrong_key
      {activity, no_hub ++ wrong}
    else
      {:error, wrong} -> {:lost, [wrong]}
    end
  end

  @doc "The activity that a player or a TV brings by itself."
  @spec watch(Device.t()) :: t()
  def watch(device) do
    %__MODULE__{
      id: device.folder <> "/watch-" <> Path.basename(device.id),
      folder: device.folder,
      name: "Watch " <> device.name,
      remote: device.id
    }
  end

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

  defp does_something(fields) do
    if Enum.any?([:hub, :start, :remote], &is_map_key(fields, &1)),
      do: :ok,
      else: {:error, {nil, "write what it does, eg start: and below it a line   - tv: On"}}
  end

  defp name(_source, %{name: {name, _line}}, _hub), do: name
  defp name(_source, _fields, %{name: name}), do: name
  defp name(source, _fields, nil), do: Word.title(source.name)

  defp remote(nil, _things, _folder, _starts?), do: {nil, []}

  defp remote({text, line}, things, folder, starts?) do
    case Index.find(things, text, folder) do
      {:ok, %Device{type: type} = device} ->
        case no_remote(type, starts?) do
          nil -> {device, []}
          why -> {nil, [{line, "#{text} has #{why}"}]}
        end

      {:ok, %{lost?: true}} ->
        {nil, []}

      {:ok, _room} ->
        {nil, [{line, "#{text} is a room. Name a device of it, eg #{text}/tv"}]}

      {:error, text} ->
        {nil, [{line, text}]}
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

  # The keys of an activity can go to a TV itself. Then it is that one.
  defp input(input, _hub, remote, things, folder) do
    if remote && Device.is?(remote, "tv"),
      do: Device.input(input, remote),
      else: Device.input(input, Device.tv(things, folder))
  end

  defp steps(nil, _hub, _things, _folder), do: {[], []}

  defp steps([{_step, line} | _more], %{}, _things, _folder),
    do: {[], [{line, "the hub knows the steps of this activity, so take them out here"}]}

  defp steps(steps, nil, things, folder) do
    Enum.flat_map_reduce(steps, [], fn {{text, word}, line}, wrong ->
      with {:ok, thing} <- Index.find(things, text, folder),
           {:ok, key} <- key(thing, word, text) do
        {[%{thing: thing.id, key: key}], wrong}
      else
        :lost -> {[], wrong}
        {:error, text} -> {[], wrong ++ [{line, text}]}
      end
    end)
  end

  # Orac sets the level of a speaker itself. In a step, nobody knows from which level that goes on.
  defp key(%Device{type: type}, word, text) do
    with {:ok, key} <- Type.key(type, word) do
      if key in Key.sound() and not Type.command?(type, key),
        do: {:error, "a step cannot change the volume of #{text}, so take this line out"},
        else: {:ok, key}
    end
  end

  defp key(%{lost?: true}, _word, _text), do: :lost

  defp key(_room, word, text) do
    if Word.plain(word) == "off",
      do: {:ok, :power_off},
      else: {:error, "#{text} is a room, and a room only goes off, like this: - #{text}: Off"}
  end

  defp before_off(nil, _hub, _remote), do: {nil, []}

  defp before_off({word, line}, nil, _remote),
    do: {nil, [{line, "with no hub, this key is a step under stop:, like this: - tv: #{word}"}]}

  defp before_off({_word, line}, _hub, nil),
    do: {nil, [{line, "write the line remote: too, because this key goes to that device"}]}

  defp before_off({word, line}, _hub, remote) do
    case Type.key(remote.type, word) do
      {:ok, key} -> {key, []}
      {:error, text} -> {nil, [{line, text}]}
    end
  end
end
