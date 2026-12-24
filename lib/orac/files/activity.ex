defmodule Orac.Files.Activity do
  @moduledoc """
  An activity as its file describes it, or the one that a player brings by itself, eg Watch Roku.

  - `hub`: the entity of the hub that knows its steps, and the hub's name for it. The hub then does all of them.
  - `remote`: the device that gets the keys of the remote.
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
    with {:ok, hub} <- Entities.hub(fields, names),
         :ok <- does_something(fields) do
      {remote, wrong_remote} = remote(fields[:remote], things, source.folder)
      {start, wrong_start} = steps(fields[:start], hub, things, source.folder)
      {stop, wrong_stop} = steps(fields[:stop], hub, things, source.folder)
      {before_off, wrong_key} = before_off(fields[:before_off], hub, remote)

      activity = %__MODULE__{
        id: source.id,
        folder: source.folder,
        name: name(source, fields, hub),
        hub: hub,
        remote: remote && remote.id,
        start: start,
        stop: stop,
        before_off: before_off
      }

      {activity, wrong_remote ++ wrong_start ++ wrong_stop ++ wrong_key}
    else
      {:error, wrong} -> {:lost, [wrong]}
    end
  end

  @doc "The activity that a player brings by itself."
  @spec watch(Device.t()) :: t()
  def watch(player) do
    %__MODULE__{
      id: player.folder <> "/watch-" <> Path.basename(player.id),
      folder: player.folder,
      name: "Watch " <> player.name,
      remote: player.id
    }
  end

  defp does_something(fields) do
    if Enum.any?([:hub, :start, :remote], &is_map_key(fields, &1)),
      do: :ok,
      else: {:error, {nil, "write what it does, eg start: and below it a line   - tv: On"}}
  end

  defp name(_source, %{name: {name, _line}}, _hub), do: name
  defp name(_source, _fields, %{name: name}), do: name
  defp name(source, _fields, nil), do: Word.title(source.name)

  defp remote(nil, _things, _folder), do: {nil, []}

  defp remote({text, line}, things, folder) do
    case Index.find(things, text, folder) do
      {:ok, %Device{type: %{blocks: blocks}} = device} ->
        if :remote in blocks, do: {device, []}, else: {nil, [{line, "#{text} has no remote"}]}

      {:ok, %{lost?: true}} ->
        {nil, []}

      {:ok, _room} ->
        {nil, [{line, "#{text} is a room. Name a device of it, eg #{text}/tv"}]}

      {:error, text} ->
        {nil, [{line, text}]}
    end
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

  defp key(%Device{type: type}, word, _text), do: Type.key(type, word)
  defp key(%{lost?: true}, _word, _text), do: :lost

  defp key(_room, word, text) do
    if Word.plain(word) == "off",
      do: {:ok, :power_off},
      else: {:error, "#{text} is a room, and a room only goes off, so: - #{text}: Off"}
  end

  defp before_off(nil, _hub, _remote), do: {nil, []}

  defp before_off({word, line}, nil, _remote),
    do: {nil, [{line, "with no hub, this key is a step under stop:, so: - tv: #{word}"}]}

  defp before_off({_word, line}, _hub, nil),
    do: {nil, [{line, "write the line remote: too, because this key goes to that device"}]}

  defp before_off({word, line}, _hub, remote) do
    case Type.key(remote.type, word) do
      {:ok, key} -> {key, []}
      {:error, text} -> {nil, [{line, text}]}
    end
  end
end
