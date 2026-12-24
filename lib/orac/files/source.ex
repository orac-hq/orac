defmodule Orac.Files.Source do
  @moduledoc """
  One file of a house, and what its path says.

  The folder of a location holds the folders of its rooms, and the folder of a room holds a file for each thing. So
  `home/living-room/lamp.device` is the device `home/living-room/lamp`. The path is the id. Capitals, spaces and other signs in a
  name make no difference: `Guest Room` and `guest-room` are the same folder.
  """

  alias Orac.Files.{Mistake, Word}

  @enforce_keys [:kind, :id, :folder, :folders, :name, :location, :file, :text]
  defstruct [:kind, :id, :folder, :folders, :name, :location, :file, :text]

  @typedoc "What a file is about. `:type_panel` is the panel of a type, and `:panel` that of anything else."
  @type kind :: :device | :activity | :panel | :room | :location | :type | :type_panel

  @typedoc """
  `folder` is the id of the room or the location that the file is in, and `folders` has the names of its folders as the
  person wrote them. `name` is the name of the file with no ending. `location` and `file` are as in `Orac.Files.Mistake`.
  """
  @type t :: %__MODULE__{
          kind: kind(),
          id: String.t(),
          folder: String.t(),
          folders: [String.t()],
          name: String.t(),
          location: String.t() | nil,
          file: String.t(),
          text: String.t()
        }

  @types "types"
  @kinds %{
    ".device" => :device,
    ".activity" => :activity,
    ".orac" => :panel,
    ".room" => :room,
    ".location" => :location
  }

  @doc """
  The files that Orac knows, in the order of their paths, and what is wrong with the place of the others.

  A file with another ending is none of ours. One that begins with a dot is none either: macOS and network drives leave
  such files behind.
  """
  @spec all(Orac.Files.files()) :: {[t()], [Mistake.t()]}
  def all(files) do
    {sources, mistakes} =
      for {path, text} <- Enum.sort(files),
          parts = String.split(path, "/", trim: true),
          not Enum.any?(parts, &hidden?/1),
          source = source(kind(path), parts, text) do
        source
      end
      |> Enum.split_with(&is_struct(&1, __MODULE__))

    {sources, twice} = once(sources)
    {sources, mistakes ++ twice}
  end

  @doc "Whether the name of a file has an ending that Orac knows."
  @spec ours?(path :: String.t()) :: boolean()
  def ours?(path), do: kind(path) != nil

  @doc "Whether nobody looks at a file or a folder with this name, and at what is in it."
  @spec hidden?(name :: String.t()) :: boolean()
  def hidden?(name), do: String.starts_with?(name, ".")

  defp kind(path), do: @kinds[path |> Path.extname() |> String.downcase()]

  defp source(_kind, parts, {:error, reason}),
    do: mistake(parts, "Orac cannot read this: #{:file.format_error(reason)}")

  defp source(nil, _parts, _text), do: nil

  defp source(kind, parts, text) do
    {folders, [file]} = Enum.split(parts, -1)
    name = Path.basename(file, Path.extname(file))

    with :ok <- readable(parts, text),
         {:ok, kind, id} <- place(kind, Enum.map(folders ++ [name], &Word.slug/1)) do
      {location, file} = in_location(parts)

      %__MODULE__{
        kind: kind,
        id: id,
        folder: Enum.map_join(folders, "/", &Word.slug/1),
        folders: folders,
        name: name,
        location: location,
        file: file,
        text: text
      }
    else
      {:error, text} -> mistake(parts, text)
    end
  end

  defp readable(parts, text) do
    cond do
      not Enum.all?(parts, &String.valid?/1) ->
        {:error, "give this file and its folders a name in plain letters"}

      not String.valid?(text) ->
        {:error, "save this file as UTF-8"}

      true ->
        :ok
    end
  end

  # The kind and the id of a file, from the names of its folders and its own name.
  defp place(kind, path) do
    cond do
      "" in path -> {:error, "give this file and its folders a name with letters"}
      hd(path) == @types -> type(kind, path)
      true -> in_a_house(kind, path)
    end
  end

  defp type(:device, [@types, id]), do: {:ok, :type, id}
  defp type(:panel, [@types, id]), do: {:ok, :type_panel, id}

  defp type(_kind, _path),
    do: {:error, "the folder #{@types} has only types and their panels, and no other folders"}

  # The panel with the name of its folder is the one of the room or of the house.
  defp in_a_house(:panel, [location, room, room]), do: {:ok, :panel, location <> "/" <> room}
  defp in_a_house(:panel, [location, location]), do: {:ok, :panel, location}

  defp in_a_house(:room, [location, room, room]), do: {:ok, :room, location <> "/" <> room}

  defp in_a_house(:room, [_location, room, _name]),
    do: {:error, "call this file #{room}.room, as its folder"}

  defp in_a_house(:room, _path), do: {:error, "put this file into the folder of its room"}

  defp in_a_house(:location, [location, location]), do: {:ok, :location, location}

  defp in_a_house(:location, [location, _name]),
    do: {:error, "call this file #{location}.location, as its folder"}

  defp in_a_house(:location, _path), do: {:error, "put this file beside the folders of the rooms"}

  defp in_a_house(_kind, [_location, _room, "off"]),
    do: {:error, "Off is the tile that turns the room off, so give this file another name"}

  defp in_a_house(kind, [_location, _thing] = path), do: {:ok, kind, Enum.join(path, "/")}
  defp in_a_house(kind, [_location, _room, _thing] = path), do: {:ok, kind, Enum.join(path, "/")}

  defp in_a_house(_kind, [_name]),
    do: {:error, "put this file into the folder of a room, eg home/living-room"}

  defp in_a_house(_kind, _path),
    do: {:error, "the folder of a room has no folders in it, so put this file one folder up"}

  defp mistake(parts, text) do
    {location, file} = in_location(parts)
    %Mistake{location: location, file: file, line: nil, text: text}
  end

  # Where a person finds the file. What is not UTF-8 in its name cannot go on a page.
  defp in_location(parts) do
    [first | rest] = parts = Enum.map(parts, &String.replace_invalid/1)

    if rest == [] or Word.slug(first) == @types,
      do: {nil, Path.join(parts)},
      else: {first, Path.join(rest)}
  end

  # Two files can have one id, eg `Main Lamp.device` and `main-lamp.device`, or a device and an activity with one name. The
  # first one counts. A thing beside the rooms can also have the id of a room. Then the room counts.
  defp once(sources) do
    rooms =
      for %{folder: folder, folders: [_location, room]} <- sources,
          into: %{},
          do: {{:thing, folder}, "the room #{room}"}

    {sources, {_seen, mistakes}} =
      Enum.flat_map_reduce(sources, {rooms, []}, fn source, {seen, mistakes} ->
        key = {if(source.kind in [:device, :activity], do: :thing, else: source.kind), source.id}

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

    {sources, mistakes}
  end
end
