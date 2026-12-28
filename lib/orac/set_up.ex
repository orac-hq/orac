defmodule Orac.SetUp do
  @moduledoc """
  The contract between the things that wait for a person and the pages on which a person says more about them.

  `all/0` gives each of them, and everybody may read it. After `subscribe/0`, the calling process gets `:files_changed` each
  time the list is another one.

  Two things can be missing:

  - **Its room.** `put/3` takes the answer. Home Assistant gets it, because it has the rooms of all things, and the thing then
    gets a file in that room. What belongs to the whole house has its file in the folder `anywhere`, and so has a thing that
    nobody wants to see.
  - **What it is.** `say_what/3` takes the answer, and it goes into the file of the thing.

  Each takes the person first, and only an administrator of Home Assistant changes something. When the answer comes, the
  change counts already, and the list is the new one. Only after a change by hand in the folder, the new file of a thing in a
  room can come some seconds later, as `Orac.Files.Server` says.

  Several things can go in one call, and that takes about as long as one. It stops at the first one that does not work, and it
  says why. The ones before it are done, and the others still wait.
  """

  alias Orac.{Editor, HomeAssistant}
  alias Orac.Files.{Areas, Entities, Folder, Follow, Server, Source, Text, Waiting, Word}
  alias Orac.HomeAssistant.Registry

  @typedoc """
  Where a thing is: in the room with this id, or in a new room with this name. With the id of the house, it belongs to the
  whole house. With `:hidden`, only the page Files shows it, and Claude does not see it.
  """
  @type place :: (place_id :: String.t()) | {:new, name :: String.t()} | :hidden

  @typedoc "One thing of the list, by its `id`, or by its `entity`."
  @type thing :: (id :: String.t()) | {:entity, entity :: String.t()}

  @typedoc """
  What a plug or a switch is:

  - `:lamp`: a lamp is in it. It belongs to the lights of its room then.
  - `:heater`: it gets hot. So it goes off by itself after some time.
  - `:stays_on`: it must stay on, eg a freezer. Its Off asks first.
  - `:door`: it opens a door or a gate. Orac does not run these yet, so no page shows it.
  - `:other`: something else, eg a fountain.
  """
  @type what :: :lamp | :heater | :stays_on | :door | :other

  @typedoc """
  Why nothing has changed, as in `t:Orac.Editor.trouble/0`. With `:changed`, the thing does not wait for this answer any more,
  or the room is gone. With `:no_room`, a person has to say first where the thing is.
  """
  @type trouble :: Editor.trouble() | :no_room

  @doc "Each thing that waits for a person."
  @spec all(GenServer.server()) :: [Waiting.t()]
  def all(files \\ Server), do: Server.waiting(files)

  @doc "Sends the calling process `:files_changed` each time something of `all/0` is new."
  @spec subscribe(GenServer.name()) :: :ok | {:error, term()}
  def subscribe(files \\ Server), do: Server.subscribe_to_files(files)

  @doc """
  Says where these things are, each by its `entity`. It gives the id of their room, or that of the house. In a room, the
  light of a TV goes along with the TV. But each plug of a strip has an answer of its own. Only with the first plug of some
  strips, each other plug that is still in no room goes along, because Home Assistant then moves the whole strip.

  A new room is a new area in Home Assistant, and nothing makes it before this. When an area has this name already, that one
  is meant.
  """
  @spec put(
          Editor.person(),
          (entity :: String.t()) | [entity :: String.t(), ...],
          place(),
          GenServer.server(),
          Registry.ask()
        ) :: {:ok, place_id :: String.t()} | {:error, trouble()}
  def put(person, entities, place, files \\ Server, ask \\ &HomeAssistant.ask/2)

  def put(%{administrator?: true}, entities, place, files, ask) do
    now = Server.now(files)
    entities = List.wrap(entities)
    waiting = for %{room: nil, entity: entity} <- now.waiting, do: entity

    if entities != [] and entities -- waiting == [],
      do: put_there(place, entities, now, files, ask),
      else: {:error, :changed}
  end

  def put(_nobody_with_that_right, _entities, _place, _files, _ask), do: {:error, :not_allowed}

  defp put_there(:hidden, entities, now, files, _ask),
    do: for_the_house(entities, now, files, &Text.add_line(&1, "show: no"))

  defp put_there({:new, name}, entities, now, files, ask) do
    name = String.trim(name)
    area = Areas.named(name, now.inventory.areas) || %{id: nil, name: name}

    if name == "",
      do: {:error, "Give the room a name."},
      else: in_a_room(nil, area, entities, now, files, ask)
  end

  defp put_there(id, entities, now, files, ask) do
    rooms = for house <- Enum.take(now.houses, 1), room <- house.rooms, do: room

    case Enum.find(rooms, &(&1.id == id)) do
      nil ->
        if id == Follow.house(Server.all_files(now)).id,
          do: for_the_house(entities, now, files, & &1),
          else: {:error, :changed}

      room ->
        in_a_room(id, Areas.new(room), entities, now, files, ask)
    end
  end

  # `area` counts for a room that has none in Home Assistant yet.
  defp in_a_room(room, area, entities, now, files, ask) do
    change = Follow.to_room(Server.all_files(now), now.inventory, now.memory, entities, room)

    with {:ok, nil} <- Server.move(files, %{change | area: change.area || area}, ask),
         do: {:error, :changed}
  end

  # Home Assistant has no area for these, so only their files say it.
  defp for_the_house(entities, now, files, change) do
    there = Server.all_files(now)

    case Follow.for_the_house(there, now.inventory, now.memory, entities) do
      # When nobody can read one of the files, Orac makes none.
      [] ->
        {:error, :changed}

      new ->
        steps = for {:create, path, text} <- new, do: {:create, path, change.(text)}
        with :ok <- Server.write(files, steps), do: {:ok, Follow.house(there).id}
    end
  end

  @doc """
  Says what these plugs or switches are. A thing that has no file yet gets one with the answer in it.

  The answer counts only for a thing that still waits for it. So of two people who answer at the same time, the first one
  counts, and the other one hears that.
  """
  @spec say_what(Editor.person(), thing() | [thing(), ...], what(), GenServer.server()) ::
          :ok | {:error, trouble()}
  def say_what(person, things, what, files \\ Server)

  # One write is for all of them, because after each one Orac reads all files of the house again.
  def say_what(%{administrator?: true}, things, what, files) do
    now = files |> Server.now() |> with_their_files()

    {steps, answer} =
      things
      |> List.wrap()
      |> Enum.reduce_while({[], :ok}, fn thing, {steps, :ok} ->
        case its_step(thing, what, now) do
          {:ok, step} -> {:cont, {[step | steps], :ok}}
          trouble -> {:halt, {steps, trouble}}
        end
      end)

    with :ok <- Server.write(files, Enum.reverse(steps)), do: answer
  end

  def say_what(_nobody_with_that_right, _things, _what, _files), do: {:error, :not_allowed}

  defp its_step(thing, what, now) do
    case Enum.find(now.waiting, &(&1.what? and this_one?(&1, thing))) do
      nil -> {:error, :changed}
      %{room: nil} -> {:error, :no_room}
      %{id: nil, entity: entity} -> new_file(entity, what, now)
      %{id: id} -> its_file(id, what, now)
    end
  end

  defp this_one?(waiting, {:entity, entity}), do: waiting.entity == entity
  defp this_one?(waiting, "" <> id), do: waiting.id == id

  # `sources` has the files that are there, and `new` has those that Orac would write next by itself.
  defp with_their_files(now) do
    there = Server.all_files(now)
    {sources, _lost, _mistakes} = Source.all(there)
    no_file? = Enum.any?(now.waiting, &(&1.what? and &1.room != nil and &1.id == nil))
    new = if no_file?, do: Follow.steps(there, now.inventory, now.memory), else: []
    Map.merge(now, %{sources: sources, new: new})
  end

  # When nobody can read one of the files, Orac makes none.
  defp new_file(entity, what, now) do
    Enum.find_value(now.new, {:error, :changed}, fn
      {:create, path, text} ->
        if entity in Entities.named(text), do: {:ok, {:create, path, answer(text, what)}}

      _another_step ->
        nil
    end)
  end

  defp its_file(id, what, now) do
    source = Enum.find(now.sources, &(&1.kind == :device and &1.id == id))
    {:ok, step(Source.path(source), source.text, answer(source.text, what), now)}
  end

  # Perhaps Orac can write a file now that it could not write before.
  defp step(path, before, text, %{files: files}) do
    if is_map_key(files, path),
      do: {:change, path, text, Folder.mark(before)},
      else: {:create, path, text}
  end

  # The file has no line `type` yet, because the thing waits for this answer.
  defp answer(text, :lamp), do: Text.add_first(text, "type: light")
  defp answer(text, :heater), do: Text.add_first(text, "type: heater")
  defp answer(text, :other), do: Text.add_first(text, "type: switch")

  defp answer(text, :stays_on),
    do: text |> Text.add_first("type: switch") |> put_line("ask", "Off")

  defp answer(text, :door),
    do: text |> Text.add_line("# It opens a door or a gate.") |> put_line("show", "no")

  # In the place of such a line and of the list below it, or at the end.
  defp put_line(text, word, value) do
    {lines, _wrong} = Text.read(text)

    case Enum.find(lines, &(Word.plain(&1.word) == word)) do
      nil ->
        Text.add_line(text, "#{word}: #{value}")

      %{number: number, value: before} ->
        # From the last one up, so that each number is still right.
        below =
          if is_list(before), do: for(line <- Enum.reverse(before), do: line.number), else: []

        text = Enum.reduce(below, text, &Text.without_line(&2, &1))
        Text.with_line(text, number, "#{word}: #{value}")
    end
  end
end
