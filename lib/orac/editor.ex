defmodule Orac.Editor do
  @moduledoc """
  The contract between the files of the house and the page on which a person changes them.

  ## Read

  `all/0` gives the house and its rooms with their things, the files of each, every mistake, each thing that is in another
  room in Home Assistant, and each room in which a new camera waits for its file. `read/1` gives the text of one file, and a mark
  that stands for this text.

  After `subscribe/0`, the calling process gets `:files_changed` each time something of that is new, whoever changed it.

  ## Change

  `save/4` writes a text, and `delete/3` takes a file away. When the answer comes, the change counts already. `settle/3` says
  in which of its two rooms a thing is.

  Each takes the person first, and only an administrator of Home Assistant changes something. So a page asks who the person is
  at each change, and not only when it opens.

  Nobody writes over a text that they have not seen. So a change needs the mark of the text that the person had. It gives
  `{:error, :changed}` when the file has another one by now, or when it is gone.

  A text with a mistake counts too, as in every file: the wrong line is left out, and the whole thing only when it needs that
  line.

  A new file starts with the text of `example/1`, so a person types little. `path/1` says where it goes.

  ## Check

  `check/2` says what a text would do that nobody has saved yet, while a person types: its mistakes, and what the pages would
  show. It works for a new file too, and it says what a delete would do.

  It changes nothing. But a text can name everything that Home Assistant has, and the answer says whether it is on. So a page
  asks only for a person who may change the files.
  """

  alias Orac.Files.{
    Areas,
    Example,
    Fields,
    Folder,
    Follow,
    Mistake,
    Overview,
    Server,
    Source,
    Step
  }

  alias Orac.Files.{Text, Word}
  alias Orac.{HomeAssistant, House}
  alias Orac.HomeAssistant.Registry
  alias Orac.House.Preview

  @typedoc "Who wants the change."
  @type person :: %{required(:administrator?) => boolean(), optional(atom()) => term()}

  @typedoc """
  Why nothing has changed:

  - `:not_allowed`: the person is no administrator.
  - `:changed`: the file has another text by now, or it is gone.
  - `:exists`: something has this name already.
  - `:read_only`: Orac may not write there.
  - Everything else is a sentence for the person, eg when the disk is full or Home Assistant does not answer.
  """
  @type trouble :: :not_allowed | :changed | :exists | :read_only | String.t()

  @typedoc "A file with its text. `mark` is `nil` for one that Orac could not write, eg because its folder is read-only."
  @type file :: %{path: String.t(), text: String.t(), mark: Folder.mark() | nil}

  @typedoc """
  A file that is not there yet:

  - A group, an activity or a camera for the room or the house with this id. The person types its name, and Orac makes that of the
    file.
  - The panel of the thing, the room or the house with this id, or that of a type.
  """
  @type new ::
          {:group | :activity | :camera, place_id :: String.t(), name :: String.t()}
          | {:panel, id :: String.t()}
          | {:type_panel, type :: String.t()}

  @typedoc """
  A thing whose file is in one room, and that is in another one in Home Assistant. `room` is the one of the file, and `there`
  is the other one.
  """
  @type difference :: %{path: String.t(), name: String.t(), room: room(), there: room()}

  @type room :: %{id: String.t(), name: String.t()}

  @typedoc """
  `new_cameras` has the id of each room in whose area Home Assistant has a camera that no file names. One in no area is in none of them.
  `example/1` has the text for the file.

  `read_only?` says that Orac may not write into the folder. A page needs that before a person tries.
  """
  @type t :: %{
          places: [Overview.place()],
          types: [Overview.type()],
          mistakes: [Overview.mistake()],
          differences: [difference()],
          new_cameras: [room_id :: String.t()],
          read_only?: boolean()
        }

  @typedoc """
  What a text would do.

  - `mistakes`: those in the text itself. The number of a line counts there.
  - `others`: the new ones that it makes in other files.
  - `rooms`: every room as `Orac.House.rooms_with_cameras/1` would give it, with the states of now.
  - `shows`: what the pages show of the thing or the room with this file. It is `nil` when no page has it, eg with `show: no`,
    or while a mistake costs the whole thing. An activity has its remote here as if it ran. The file of a type shows the
    device of this type with the most on its panel. One that has a panel of its own comes only when there is no other.
  """
  @type check :: %{
          mistakes: [Overview.mistake()],
          others: [Overview.mistake()],
          rooms: [House.Room.t()],
          shows: Preview.shown() | nil
        }

  @doc "Every file, by the room and the thing that it belongs to, every mistake, and every difference."
  @spec all(GenServer.server()) :: t()
  def all(files \\ Server) do
    now = Server.now(files)
    overview = overview(now)

    Map.merge(overview, %{
      differences: differences(now, overview),
      new_cameras: for({_camera, "" <> room} <- now.new_cameras, uniq: true, do: room),
      read_only?: not now.writable?
    })
  end

  @doc "Whether there is a mistake in a file now."
  @spec wrong?(GenServer.server()) :: boolean()
  def wrong?(files \\ Server), do: Server.mistakes(files) != []

  defp overview(now), do: Overview.new(Server.all_files(now), now.houses, now.mistakes, now.names)

  # Before Home Assistant has said what it has, nobody knows.
  defp differences(%{inventory: nil}, _overview), do: []

  defp differences(now, %{places: places}) do
    names = for place <- places, one <- [place | place.things], into: %{}, do: {one.id, one.name}

    # A file of another house has no name here.
    for one <- Follow.differences(Server.all_files(now), now.inventory, now.memory),
        name = names[one.id] do
      %{
        path: one.path,
        name: name,
        room: %{id: one.room, name: names[one.room]},
        there: %{id: one.there, name: names[one.there] || one.area.name}
      }
    end
  end

  @doc "Sends the calling process `:files_changed` each time something of `all/0` or a text is new."
  @spec subscribe(GenServer.name()) :: :ok | {:error, term()}
  def subscribe(files \\ Server), do: Server.subscribe_to_files(files)

  @doc "The text of the file with this path, as it is on the disk now."
  @spec read(path :: String.t(), GenServer.server()) :: {:ok, file()} | {:error, trouble()}
  def read(path, files \\ Server) do
    case Server.text(files, path) do
      {:ok, text} ->
        if String.valid?(text),
          do: {:ok, file(path, text)},
          else: {:error, "Orac cannot read this file. Save it as UTF-8."}

      {:error, reason} when reason in [:enoent, :outside] ->
        read_missing(path, files)

      {:error, reason} ->
        {:error, "Orac cannot read this file: #{Step.why(reason)}."}
    end
  end

  # Orac has the text of a file that it could not write.
  defp read_missing(path, files) do
    case Server.missing(files) do
      %{^path => text} -> {:ok, %{file(path, text) | mark: nil}}
      _gone -> {:error, :changed}
    end
  end

  defp file(path, text), do: %{path: path, text: text, mark: Folder.mark(text)}

  @doc """
  Writes the text of a file, and gives the file as it is then.

  `what` is the path of a file that is there, with the mark of the text that the person had. A new file has no mark. Its text
  gets a line with the name that the person typed, if the name of the file alone does not say it, eg `Film & Popcorn`. A
  camera gets this line each time.
  """
  @spec save(
          person(),
          what :: (path :: String.t()) | new(),
          text :: String.t(),
          Folder.mark() | nil,
          GenServer.server()
        ) :: {:ok, file()} | {:error, trouble()}
  def save(person, what, text, mark, files \\ Server)

  def save(%{administrator?: true}, path, _text, nil, _files) when is_binary(path),
    do: {:error, :read_only}

  # A browser can send other ends of the lines than the file has.
  def save(%{administrator?: true}, path, text, mark, files) when is_binary(path) do
    with {:ok, before} <- read(path, files),
         text = Text.with_ends_of(text, before.text),
         :ok <- Server.write(files, [{:change, path, text, mark}]),
         do: {:ok, file(path, text)}
  end

  def save(%{administrator?: true}, new, text, nil, files) do
    with {:ok, path} <- new_path(new, Server.now(files)),
         text = with_name(new, Text.with_ends_of(text, "")),
         :ok <- Server.write(files, [{:create, path, text}]),
         do: {:ok, file(path, text)}
  end

  def save(_nobody_with_that_right, _what, _text, _mark, _files), do: {:error, :not_allowed}

  @doc """
  The text that a new file starts with, as `Orac.Files.Example` makes it. A group and an activity have no name yet, so `what`
  has only their room or the house.

  For a camera in this room, it is the name of the next one that Home Assistant has and no file names, with the text. A camera with no
  area is there for each room, after those of the room, and none is there for the whole house.

  It is `nil` where there is nothing for such a file, and when it is there already.
  """
  @spec example(Example.what() | {:camera, room_id :: String.t()}, GenServer.server()) ::
          String.t() | {name :: String.t(), text :: String.t()} | nil
  def example(what, files \\ Server)

  def example({:camera, id}, files) do
    now = Server.now(files)

    with %{houses: [%{rooms: rooms} | _others], inventory: %{} = inventory} <- now,
         %{} = room <- Enum.find(rooms, &(&1.id == id)),
         %{} = camera <- Follow.new_camera(Server.all_files(now), inventory, now.memory, room) do
      {camera.name, Example.camera(camera.entities)}
    else
      _nobody_knows_or_none -> nil
    end
  end

  def example(what, files) do
    now = Server.now(files)

    case now.houses do
      [house | _others] -> Example.text(what, Server.all_files(now), house)
      [] -> nil
    end
  end

  @doc """
  Where a new file goes. The trouble is as in `save/4`, eg because the name has no letters. So a page can say that before the
  person saves.
  """
  @spec path(new(), GenServer.server()) :: {:ok, path :: String.t()} | {:error, trouble()}
  def path(new, files \\ Server), do: new_path(new, Server.now(files))

  @doc """
  Says what this text would do in the file, together with what Orac then writes by itself. `what` is as in `save/4`, and so is
  the trouble with a new file. With `nil` for the text, it is about a delete.

  It runs in the calling process. For a thing that is in no room yet, it asks Home Assistant for the state.
  """
  @spec check(
          what :: (path :: String.t()) | new(),
          text :: String.t() | nil,
          GenServer.server(),
          GenServer.server(),
          Preview.ask()
        ) :: {:ok, check()} | {:error, trouble()}
  def check(what, text, files \\ Server, house \\ House.Server, ask \\ &HomeAssistant.states/1)

  def check(path, text, files, house, ask) when is_binary(path) do
    now = Server.now(files)
    there = Server.all_files(now)

    changed =
      if text,
        do: Map.put(there, path, text),
        else: Map.drop(there, [path | its_panel(path, now)])

    {:ok, look(changed, path, now, {house, ask})}
  end

  def check(new, text, files, house, ask) do
    now = Server.now(files)
    there = Server.all_files(now)

    with {:ok, path} <- new_path(new, now),
         :ok <- if(is_map_key(there, path), do: {:error, :exists}, else: :ok) do
      named = with_name(new, text)
      check = there |> Map.put(path, named) |> look(path, now, {house, ask})

      # A line with the name comes on top when Orac saves the text. The numbers count without it.
      if named == text,
        do: {:ok, check},
        else: {:ok, %{check | mistakes: there |> Map.put(path, text) |> own_mistakes(path, now)}}
    end
  end

  defp look(files, path, now, {house, ask}) do
    files = follow(files, now)
    {houses, mistakes} = Server.read(files, now)
    {own, others} = Enum.split_with(mistakes, &(Mistake.path(&1) == path))
    {sources, _lost, _mistakes} = Source.all(files)
    preview = Preview.new(houses, now.names, house, ask)

    %{
      mistakes: Overview.mistakes(own),
      others: Overview.mistakes(others -- now.mistakes),
      rooms: preview.rooms,
      shows: sources |> about(path, houses) |> Enum.find_value(&Preview.fullest(preview, &1))
    }
  end

  defp own_mistakes(files, path, now) do
    {_houses, mistakes} = Server.read(files, now)
    Overview.mistakes(for mistake <- mistakes, Mistake.path(mistake) == path, do: mistake)
  end

  # Orac writes a file by itself for what Home Assistant has and no file names, eg after a delete.
  defp follow(files, %{follows?: true, inventory: %{} = inventory, memory: memory}),
    do: files |> Follow.steps(inventory, memory) |> Enum.reduce(files, &Step.files/2)

  defp follow(files, _now), do: files

  # The ids of what a file is about, in one list or in two. The second one counts only when no page shows a thing of the first
  # one: a thing with a panel of its own shows nothing of the panel of its type.
  defp about(sources, path, houses) do
    case Enum.find(sources, &(Source.path(&1) == path)) do
      nil ->
        []

      %{kind: kind, id: type} when kind in [:type, :type_panel] ->
        with_their_own = for %{kind: :panel, id: id} <- sources, do: id

        {by_type, others} =
          houses |> of_type(type) |> Enum.split_with(&(&1 not in with_their_own))

        [by_type, others]

      %{id: id} ->
        [[id]]
    end
  end

  defp of_type(houses, type) do
    for house <- houses,
        place <- [house | house.rooms],
        %{id: id, type: %{is: is}} <- place.devices,
        type in is,
        do: id
  end

  # ---- The path of a new file

  defp new_path({:type_panel, type}, _now), do: {:ok, Source.path(:type, type) <> ".orac"}

  # A panel stands beside the file of its thing. One for a room or a house has the name of its folder.
  defp new_path({:panel, id}, now) do
    {sources, _lost, _mistakes} = Source.all(Server.all_files(now))
    thing = Enum.find(sources, &(&1.id == id and &1.kind in [:device, :activity]))

    if thing do
      {:ok, Path.rootname(Source.path(thing)) <> ".orac"}
    else
      with {:ok, folder} <- folder(id, sources),
           do: {:ok, "#{folder}/#{Path.basename(folder)}.orac"}
    end
  end

  defp new_path({kind, place, name}, now) when kind in [:group, :activity, :camera] do
    files = Server.all_files(now)
    {sources, _lost, _mistakes} = Source.all(files)
    rooms = for %{folder: folder} <- sources, do: folder
    slug = Word.slug(name)
    id = place <> "/" <> slug
    taken? = id in Source.taken(files) or id in rooms or slug == Path.basename(place)

    with :ok <- check_name(slug, place),
         {:ok, folder} <- folder(place, sources),
         :ok <- if(taken?, do: {:error, :exists}, else: :ok) do
      {of, ending} =
        if kind == :activity, do: {:activity, ".activity"}, else: {:device, ".device"}

      {:ok, String.replace_prefix(Source.path(of, id), place, folder) <> ending}
    end
  end

  defp check_name("", _place), do: {:error, "Give it a name with letters."}

  defp check_name(slug, place) do
    if "#{place}/#{slug}" == Word.off(place),
      do: {:error, "Off is the tile that turns the room off. Give it another name."},
      else: :ok
  end

  # The folder of the room or the house with this id, as a person has written it.
  defp folder(id, sources) do
    Enum.find_value(sources, {:error, :changed}, fn
      %{folder: ^id, folders: folders} -> {:ok, Path.join(folders)}
      %{folders: [house | _room]} -> if Word.slug(house) == id, do: {:ok, house}
      _in_no_house -> nil
    end)
  end

  # Capitals inside a word do not come back from the name of a file, and neither does a sign. And with no such line, a camera has the name of
  # its entity in Home Assistant, eg with the word for a stream in it.
  defp with_name({kind, _place, name}, text) when kind in [:group, :activity, :camera] do
    {fields, _wrong} = Fields.read(if(kind == :activity, do: :activity, else: :device), text)
    comes_back? = kind != :camera and Word.title(Word.slug(name)) == String.trim(name)

    if match?(%{name: _own}, fields) or comes_back?,
      do: text,
      else: Text.line("name", name) <> text
  end

  defp with_name(_panel, text), do: text

  @doc """
  The files that go when somebody deletes this one, and this one comes first. The panel of a group or of an activity goes along,
  because nothing else can use it.
  """
  @spec goes(path :: String.t(), GenServer.server()) :: [path :: String.t(), ...]
  def goes(path, files \\ Server), do: [path | its_panel(path, Server.now(files))]

  @doc """
  Takes a file away, with each one that goes along (`goes/2`).

  A thing in an area gets a new file from Orac then, if it is one that gets its file by itself (`Orac.Files.FirstFile`). For a
  panel, the one of the type comes back, or the standard one.
  """
  @spec delete(person(), path :: String.t(), Folder.mark() | nil, GenServer.server()) ::
          :ok | {:error, trouble()}
  def delete(person, path, mark, files \\ Server)
  def delete(%{administrator?: true}, _path, nil, _files), do: {:error, :read_only}

  def delete(%{administrator?: true}, path, mark, files) do
    now = Server.now(files)
    panel = for panel <- its_panel(path, now), do: {:delete, panel, Folder.mark(now.files[panel])}
    Server.write(files, [{:delete, path, mark} | panel])
  end

  def delete(_nobody_with_that_right, _path, _mark, _files), do: {:error, :not_allowed}

  defp its_panel(path, now) do
    for %{things: things} <- overview(now).places,
        %{kind: kind, files: [^path | panel]} when kind != :device <- things,
        panel <- panel,
        is_binary(now.files[panel]),
        do: panel
  end

  @doc """
  Whether Orac writes a new file once somebody has deleted this one. It does that for a thing in an area that gets its file by
  itself (`Orac.Files.FirstFile`), eg a lamp, unless another file names the thing too. The file of a room comes back when the room
  needs one (`Orac.Files.Follow`), eg because its folder has another name than the area.
  """
  @spec comes_back?(path :: String.t(), GenServer.server()) :: boolean()
  def comes_back?(path, files \\ Server) do
    now = Server.now(files)
    there = Server.all_files(now)
    kind = Source.by_ending(path)

    now.follows? and now.inventory != nil and
      new_files(kind, Map.delete(there, path), now) -- new_files(kind, there, now) != []
  end

  # A room can get a file when its last thing goes away. That is another one, and not the file of that thing.
  defp new_files(kind, files, now) do
    for {:create, path, _text} <- Follow.steps(files, now.inventory, now.memory),
        Source.by_ending(path) == kind,
        do: path
  end

  @doc """
  Says in which room a thing is, and gives the path of its file then. `room` is the id of one of the two rooms of its
  difference.

  - The one that Home Assistant has: the file goes there, with its panel.
  - The one of the file: Orac puts the thing there in Home Assistant, and it makes an area for this room if there is none.
  """
  @spec settle(
          person(),
          path :: String.t(),
          room_id :: String.t(),
          GenServer.server(),
          Registry.ask()
        ) :: {:ok, path :: String.t()} | {:error, trouble()}
  def settle(person, path, room, files \\ Server, ask \\ &HomeAssistant.ask/2)

  def settle(%{administrator?: true}, path, room, files, ask) do
    now = Server.now(files)

    case Enum.find(differences(now, overview(now)), &(&1.path == path)) do
      %{there: %{id: ^room}} -> move_file(now, path, files)
      %{room: %{id: ^room}} -> move_thing(now, path, room, files, ask)
      _another_one_by_now -> {:error, :changed}
    end
  end

  def settle(_nobody_with_that_right, _path, _room, _files, _ask), do: {:error, :not_allowed}

  defp move_file(now, path, files) do
    steps = Follow.to_its_area(Server.all_files(now), now.inventory, now.memory, path)
    [{:move, ^path, there} | _its_panel] = steps
    with :ok <- Server.write(files, steps), do: {:ok, there}
  end

  defp move_thing(%{houses: [house | _others]} = now, path, room, files, ask) do
    change = Follow.to_its_file(Server.all_files(now), now.inventory, now.memory, path)
    area = change.area || Areas.new(Enum.find(house.rooms, &(&1.id == room)))

    with {:ok, _room} <- Server.move(files, %{change | area: area}, ask), do: {:ok, path}
  end
end
