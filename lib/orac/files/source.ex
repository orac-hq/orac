defmodule Orac.Files.Source do
  @moduledoc """
  One file of a house, and what its path says.

  The folder of a house holds the folders of its rooms, and the folder of a room holds a file for each thing. So
  `home/living-room/lamp.device` is the device `home/living-room/lamp`. The path is the id. Capitals, spaces and other
  signs in a name make no difference: `Guest Room` and `guest-room` are the same folder.

  Orac keeps three names of folders for itself, and no id has them:

  - `activities`, in a house and in each room: its activities and their panels. So
    `home/living-room/activities/watch-tv.activity` is `home/living-room/watch-tv`.
  - `anywhere`, in a house: the devices of the whole house. So `home/anywhere/blankets.device` is `home/blankets`.
  - `meta`, beside the houses: what belongs to no house. A person's own types are in `meta/types`.
  """

  alias Orac.Files.{Mistake, Word}

  @enforce_keys [:kind, :id, :folder, :folders, :name, :location, :file, :text]
  defstruct [:kind, :id, :folder, :folders, :name, :location, :file, :text, readable?: true]

  @typedoc "What a file is about. An activity and a type have a kind of panel each. `:panel` is that of anything else."
  @type kind ::
          :device | :activity | :panel | :activity_panel | :room | :location | :type | :type_panel

  @typedoc """
  `folder` is the id of the room or the house that the file belongs to. `folders` has the names of that house and that room
  as the person wrote them. `name` is the name of the file with no ending. `location` and `file` are as in
  `Orac.Files.Mistake`. `readable?` is false when nobody can read the whole file. Then `text` is what is left of it.
  """
  @type t :: %__MODULE__{
          kind: kind(),
          id: String.t(),
          folder: String.t(),
          folders: [String.t()],
          name: String.t(),
          location: String.t() | nil,
          file: String.t(),
          text: String.t(),
          readable?: boolean()
        }

  # The folders that Orac keeps for itself. Each other one is a house, or a room in a house.
  @meta "meta"
  @types "types"
  @activities "activities"
  @anywhere "anywhere"

  @kinds %{
    ".device" => :device,
    ".activity" => :activity,
    ".orac" => :panel,
    ".room" => :room,
    ".location" => :location
  }

  @doc """
  The files that Orac knows, in the order of their paths, and what is wrong with the place of the others.

  `lost` has the files of things, rooms and types that count for nothing: a device or an activity in a wrong folder of its
  house, and each file that nobody can read. But another file can name one, and then that line is not wrong too.

  A file with another ending is none of ours. One that begins with a dot is none either: macOS and network drives leave
  such files behind.
  """
  @spec all(Orac.Files.files()) :: {[t()], lost :: [t()], [Mistake.t()]}
  def all(files) do
    read =
      for {path, text} <- Enum.sort(files),
          parts = String.split(path, "/", trim: true),
          not Enum.any?(parts, &hidden?/1),
          do: source(by_ending(path), parts, text)

    {sources, seen, twice} = once(for {%__MODULE__{} = source, nil} <- read, do: source)

    lost =
      for {%{kind: kind} = source, %Mistake{}} <- read,
          kind not in [:panel, :activity_panel, :type_panel],
          not is_map_key(seen, key(source)),
          do: source

    {sources, lost, for({_source, %Mistake{} = wrong} <- read, do: wrong) ++ twice}
  end

  @doc """
  The ids that the devices and the activities have, so that a new one gets another id. A lost file keeps its id. The ids of the
  rooms are not here, and a new thing of the whole house can have none of those either.
  """
  @spec taken(Orac.Files.files()) :: [String.t()]
  def taken(files) do
    {sources, lost, _mistakes} = all(files)
    for %{kind: kind, id: id} <- sources ++ lost, kind in [:device, :activity], do: id
  end

  @doc "Whether the name of a file has an ending that Orac knows."
  @spec ours?(path :: String.t()) :: boolean()
  def ours?(path), do: by_ending(path) != nil

  @doc """
  What a file is by the ending of its name, eg `:panel` for `"home/loft/lamp.orac"`, or `nil` when it is none of ours. Capitals
  make no difference there. `all/1` says more, because it looks at the folder too.
  """
  @spec by_ending(path :: String.t()) :: :device | :activity | :panel | :room | :location | nil
  def by_ending(path), do: @kinds[path |> Path.extname() |> String.downcase()]

  @doc "Whether this is the file of a panel, by its ending."
  @spec panel?(path :: String.t()) :: boolean()
  def panel?(path), do: by_ending(path) == :panel

  @doc """
  The id of what a path names, eg `"home/blankets"` for `"home/anywhere/blankets"`. The path of a thing can also be its id.
  """
  @spec id(path :: String.t()) :: String.t()
  def id(path) do
    {folders, [name]} = path |> String.split("/") |> Enum.split(-1)

    case folder(folders) do
      {kept, place} when kept in [:activities, :anywhere] -> Enum.join(place ++ [name], "/")
      _another_folder -> path
    end
  end

  @doc "The path of a file that `all/1` has read."
  @spec path(t()) :: String.t()
  def path(%__MODULE__{} = source), do: Mistake.path(source)

  @doc "The path of the file of a thing or a type, with no ending. For a thing, `id/1` makes the id of it again."
  @spec path(:device | :activity | :type, id :: String.t()) :: String.t()
  def path(:type, id), do: Enum.join([@meta, @types, id], "/")

  def path(kind, id) do
    case {kind, String.split(id, "/")} do
      {:activity, parts} -> parts |> List.insert_at(-2, @activities) |> Enum.join("/")
      {:device, [house, name]} -> Enum.join([house, @anywhere, name], "/")
      {:device, _in_a_room} -> id
    end
  end

  @doc "The folder of the file of a thing, as a person sees it in the house, eg `\"loft/activities\"`."
  @spec folder(:device | :activity, id :: String.t()) :: String.t()
  def folder(kind, id) do
    [_house | path] = kind |> path(id) |> Path.dirname() |> Path.split()
    Path.join(path)
  end

  @doc """
  The names of the house and the room in whose folders a file is, as the person wrote them. It is `nil` for a file that is in
  no room.
  """
  @spec room(path :: String.t()) :: {house :: String.t(), room :: String.t()} | nil
  def room(path) do
    with true <- String.valid?(path),
         [house, room | _more] <- path |> String.split("/") |> Enum.drop(-1),
         false <- Word.slug(house) in ["", @meta],
         false <- Word.slug(room) == "" or keeps?(Word.slug(room)) do
      {house, room}
    else
      _no_room -> nil
    end
  end

  @doc "Whether Orac keeps this name of a folder in a house for itself, so that no room can have it."
  @spec keeps?(name :: String.t()) :: boolean()
  def keeps?(name), do: name in [@activities, @anywhere]

  @doc "Whether nobody looks at a file or a folder with this name, and at what is in it."
  @spec hidden?(name :: String.t()) :: boolean()
  def hidden?(name), do: String.starts_with?(name, ".")

  # The source of a file, and what is wrong with it or with its place. The path says what a file is, also when nobody can read
  # it. A folder that nobody can read has no kind.
  defp source(nil, parts, {:error, _reason} = text), do: {nil, mistake(parts, unreadable(text))}
  defp source(nil, _parts, _text), do: {nil, nil}

  defp source(kind, parts, text) do
    {folders, [file]} = Enum.split(parts, -1)
    name = Path.basename(file, Path.extname(file))
    unreadable = unreadable(text)

    with :ok <- plain(parts),
         {:ok, path} <- slugs(folders ++ [name]),
         {folder, place} = folder(Enum.drop(path, -1)),
         {kind, id, wrong} <- about(kind, folder, place, List.last(path)),
         {id, place_id} = {Enum.join(id, "/"), Enum.join(place, "/")},
         :ok <- allowed(id, place_id) do
      {location, file} = in_location(parts)

      source = %__MODULE__{
        kind: kind,
        id: id,
        folder: place_id,
        folders: Enum.take(folders, length(place)),
        name: name,
        location: location,
        file: file,
        text: if(is_binary(text), do: String.replace_invalid(text), else: ""),
        readable?: unreadable == nil
      }

      wrong = unreadable || wrong
      {source, wrong && mistake(parts, wrong)}
    else
      {:error, wrong} -> {nil, mistake(parts, unreadable || wrong)}
    end
  end

  # Why nobody can read this text, or `nil`.
  defp unreadable({:error, reason}), do: "Orac cannot read this: #{:file.format_error(reason)}"
  defp unreadable(text), do: if(not String.valid?(text), do: "save this file as UTF-8")

  defp plain(parts) do
    if Enum.all?(parts, &String.valid?/1),
      do: :ok,
      else: {:error, "give this file and its folders a name in plain letters"}
  end

  defp slugs(names) do
    slugs = Enum.map(names, &Word.slug/1)

    if "" in slugs,
      do: {:error, "give this file and its folders a name with letters"},
      else: {:ok, slugs}
  end

  # What a folder is for, and the house and the room that it is in.
  defp folder([]), do: {:top, []}
  defp folder([@meta, @types]), do: {:types, []}
  defp folder([@meta | _more]), do: {:meta, []}
  defp folder([house]), do: {:house, [house]}
  defp folder([house, @activities]), do: {:activities, [house]}
  defp folder([house, @anywhere]), do: {:anywhere, [house]}
  defp folder([house, room]), do: {:room, [house, room]}

  defp folder([house, room, @activities]) when room not in [@activities, @anywhere],
    do: {:activities, [house, room]}

  defp folder(_deeper), do: {:nowhere, []}

  # What a file is about: its kind, the parts of its id, and what is wrong with its folder. One with the name of its folder
  # is about the room or the house.
  defp about(:device, :types, [], name), do: {:type, [name], nil}
  defp about(:panel, :types, [], name), do: {:type_panel, [name], nil}

  defp about(kind, :house, [house], house) when kind in [:location, :panel],
    do: {kind, [house], nil}

  defp about(kind, :room, [_house, room] = place, room) when kind in [:room, :panel],
    do: {kind, place, nil}

  defp about(kind, folder, place, name)
       when kind in [:device, :panel] and folder in [:room, :anywhere],
       do: {kind, place ++ [name], nil}

  defp about(:activity, :activities, place, name), do: {:activity, place ++ [name], nil}
  defp about(:panel, :activities, place, name), do: {:activity_panel, place ++ [name], nil}

  defp about(kind, folder, [_house | _room] = place, name) when kind in [:device, :activity],
    do: {kind, place ++ [name], goes(kind, folder, place, name)}

  defp about(kind, folder, place, name), do: {:error, goes(kind, folder, place, name)}

  defp allowed(id, place) do
    if id == Word.off(place),
      do: {:error, "Off is the tile that turns the room off, so give this file another name"},
      else: :ok
  end

  # Where a file goes that Orac does not look for in this folder.
  defp goes(_kind, folder, _place, _name) when folder in [:meta, :types],
    do: "put types and their panels into #{@meta}/#{@types}, and nothing else into #{@meta}"

  # It is easy to forget the folder around the types.
  defp goes(kind, :house, [@types], _name) when kind in [:device, :panel],
    do: "put types and their panels into #{@meta}/#{@types}"

  defp goes(:location, :house, [house], _name),
    do: "call this file #{house}.location, as its folder"

  defp goes(:location, _folder, _place, _name),
    do: "put this file beside the folders of the rooms"

  defp goes(:room, :room, [_house, room], _name), do: "call this file #{room}.room, as its folder"

  # An area of Home Assistant can have a name that Orac keeps.
  defp goes(:room, folder, _place, name)
       when folder in [:activities, :anywhere] and name in [@activities, @anywhere],
       do:
         "Orac keeps the name #{name} for itself. Give this folder and this file another name, and add the line area: #{Word.title(name)}"

  defp goes(:room, _folder, _place, _name), do: "put this file into the folder of its room"

  defp goes(:activity, :top, _place, _name),
    do:
      "put this file into the folder #{@activities} of a room, eg home/living-room/#{@activities}"

  defp goes(_device_or_panel, :top, _place, _name),
    do: "put this file into the folder of a room, eg home/living-room"

  defp goes(:activity, _folder, _place, _name),
    do: "put this file into the folder #{@activities} of its room or of the house"

  defp goes(:device, _folder, _place, _name),
    do:
      "put this file into the folder of its room, or into the folder #{@anywhere} if it belongs to the whole house"

  defp goes(:panel, _folder, _place, _name),
    do: "put this file beside its device or its activity, or into the folder of its room"

  defp mistake(parts, text) do
    {location, file} = in_location(parts)
    %Mistake{location: location, file: file, line: nil, text: text}
  end

  # Where a person finds the file. What is not UTF-8 in its name cannot go on a page.
  defp in_location(parts) do
    [first | rest] = parts = Enum.map(parts, &String.replace_invalid/1)

    if rest == [] or Word.slug(first) == @meta,
      do: {nil, Path.join(parts)},
      else: {first, Path.join(rest)}
  end

  # Two files can have one id, eg `Main Lamp.device` and `main-lamp.device`, or a device and an activity with one name. The
  # first one counts. A thing of the whole house can also have the id of a room. Then the room counts. It also gives what is
  # there now, by its key.
  defp once(sources) do
    rooms =
      for %{folder: folder, folders: [_location, room]} <- sources,
          into: %{},
          do: {{:thing, folder}, "the room #{room}"}

    {sources, {seen, mistakes}} =
      Enum.flat_map_reduce(sources, {rooms, []}, fn source, {seen, mistakes} ->
        key = key(source)

        case seen do
          %{^key => first} ->
            text = "#{first} has this name already, so give this file another one"

            mistake = %Mistake{
              location: source.location,
              file: source.file,
              line: nil,
              text: text
            }

            {[], {seen, [mistake | mistakes]}}

          _first_of_its_id ->
            {[source], {Map.put(seen, key, source.file), mistakes}}
        end
      end)

    {sources, seen, mistakes}
  end

  defp key(%{kind: kind, id: id}) when kind in [:device, :activity], do: {:thing, id}
  defp key(%{kind: kind, id: id}), do: {kind, id}
end
