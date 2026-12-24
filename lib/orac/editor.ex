defmodule Orac.Editor do
  @moduledoc """
  The contract between the files of the house and the page on which a person changes them.

  ## Read

  `all/0` gives the house and its rooms with their things, the files of each, and every mistake. `read/1` gives the text of one
  file, and a mark that stands for this text.

  After `subscribe/0`, the calling process gets `:files_changed` each time a text or a mistake is new, whoever changed it.

  ## Change

  `save/4` writes a text, and `delete/3` takes a file away. When the answer comes, the change counts already.

  Both take the person first, and only an administrator of Home Assistant changes something. So a page asks who the person is
  at each change, and not only when it opens.

  Nobody writes over a text that they have not seen. So a change needs the mark of the text that the person had. It gives
  `{:error, :changed}` when the file has another one by now, or when it is gone.

  A text with a mistake counts too, as in every file: only the wrong line is left out.
  """

  alias Orac.Files.{Fields, Folder, Overview, Server, Source, Step, Text, Word}

  @typedoc "Who wants the change."
  @type person :: %{required(:administrator?) => boolean(), optional(atom()) => term()}

  @typedoc """
  Why nothing has changed:

  - `:not_allowed`: the person is no administrator.
  - `:changed`: the file has another text by now, or it is gone.
  - `:exists`: something has this name already.
  - `:read_only`: Orac may not write there.
  - Everything else is a sentence for the person, eg when the disk is full.
  """
  @type trouble :: :not_allowed | :changed | :exists | :read_only | String.t()

  @typedoc "A file with its text. `mark` is `nil` for one that Orac could not write, because its folder is read-only."
  @type file :: %{path: String.t(), text: String.t(), mark: Folder.mark() | nil}

  @typedoc """
  A file that is not there yet:

  - A group or an activity for the room or the house with this id. The person types its name, and Orac makes that of the file.
  - The panel of the thing, the room or the house with this id, or that of a type.
  """
  @type new ::
          {:group | :activity, place_id :: String.t(), name :: String.t()}
          | {:panel, id :: String.t()}
          | {:type_panel, type :: String.t()}

  @doc "Every file, by the room and the thing that it belongs to, and every mistake."
  @spec all(GenServer.server()) :: Overview.t()
  def all(files \\ Server), do: files |> Server.now() |> overview()

  defp overview(now), do: Overview.new(all_files(now), now.houses, now.mistakes, now.names)

  # The house has a file that Orac could not write all the same.
  defp all_files(now), do: Map.merge(now.missing, now.files)

  @doc "Sends the calling process `:files_changed` each time `all/0` or a text is new."
  @spec subscribe(GenServer.name()) :: :ok | {:error, term()}
  def subscribe(files \\ Server), do: Server.subscribe_to_files(files)

  @doc "The text of the file with this path."
  @spec read(path :: String.t(), GenServer.server()) :: {:ok, file()} | {:error, trouble()}
  def read(path, files \\ Server) do
    now = Server.now(files)

    case all_files(now) do
      %{^path => {:error, reason}} ->
        {:error, "Orac cannot read this file: #{Step.why(reason)}"}

      %{^path => text} ->
        cond do
          not String.valid?(text) -> {:error, "Orac cannot read this file. Save it as UTF-8"}
          is_map_key(now.files, path) -> {:ok, file(path, text)}
          true -> {:ok, %{file(path, text) | mark: nil}}
        end

      _gone ->
        {:error, :changed}
    end
  end

  defp file(path, text), do: %{path: path, text: text, mark: Folder.mark(text)}

  @doc """
  Writes the text of a file, and gives the file as it is then.

  `what` is the path of a file that is there, with the mark of the text that the person had. A new file has no mark. Its text
  gets a line with the name that the person typed, if the name of the file alone does not say it, eg `Film & Popcorn`.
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
         :ok <- write([{:change, path, text, mark}], files),
         do: {:ok, file(path, text)}
  end

  def save(%{administrator?: true}, new, text, nil, files) do
    with {:ok, path} <- new_path(new, Server.now(files)),
         text = with_name(new, Text.with_ends_of(text, "")),
         :ok <- write([{:create, path, text}], files),
         do: {:ok, file(path, text)}
  end

  def save(_nobody_with_that_right, _what, _text, _mark, _files), do: {:error, :not_allowed}

  defp write(steps, files) do
    case Server.write(files, steps) do
      :ok -> :ok
      {:error, reason} when reason in [:changed, :exists, :read_only] -> {:error, reason}
      {:error, reason} -> {:error, "Orac cannot write this file: #{Step.why(reason)}"}
    end
  end

  # ---- The path of a new file

  defp new_path({:type_panel, type}, _now), do: {:ok, Source.path(:type, type) <> ".orac"}

  # A panel stands beside the file of its thing. One for a room or a house has the name of its folder.
  defp new_path({:panel, id}, now) do
    {sources, _misplaced, _mistakes} = Source.all(all_files(now))
    thing = Enum.find(sources, &(&1.id == id and &1.kind in [:device, :activity]))

    if thing do
      {:ok, Path.rootname(Source.path(thing)) <> ".orac"}
    else
      with {:ok, folder} <- folder(id, sources),
           do: {:ok, "#{folder}/#{Path.basename(folder)}.orac"}
    end
  end

  defp new_path({kind, place, name}, now) when kind in [:group, :activity] do
    {sources, misplaced, _mistakes} = Source.all(all_files(now))

    things =
      for %{kind: kind, id: id} <- sources ++ misplaced, kind in [:device, :activity], do: id

    rooms = for %{folder: folder} <- sources, do: folder
    slug = Word.slug(name)
    id = place <> "/" <> slug

    with :ok <- check_name(slug),
         {:ok, folder} <- folder(place, sources),
         false <- id in things or id in rooms or slug == Path.basename(place) do
      {of, ending} =
        if kind == :group, do: {:device, ".device"}, else: {:activity, ".activity"}

      {:ok, String.replace_prefix(Source.path(of, id), place, folder) <> ending}
    else
      true -> {:error, :exists}
      error -> error
    end
  end

  defp check_name(""), do: {:error, "Give it a name with letters."}

  defp check_name("off"),
    do: {:error, "Off is the tile that turns the room off. Give it another name."}

  defp check_name(_slug), do: :ok

  # The folder of the room or the house with this id, as a person has written it.
  defp folder(id, sources) do
    Enum.find_value(sources, {:error, :changed}, fn
      %{folder: ^id, folders: folders} -> {:ok, Path.join(folders)}
      %{folders: [house | _room]} -> if Word.slug(house) == id, do: {:ok, house}
      _in_no_house -> nil
    end)
  end

  # Capitals inside a word do not come back from the name of a file, and neither does a sign.
  defp with_name({kind, _place, name}, text) when kind in [:group, :activity] do
    {fields, _wrong} = Fields.read(if(kind == :group, do: :device, else: :activity), text)

    if match?(%{name: _own}, fields) or Word.title(Word.slug(name)) == String.trim(name),
      do: text,
      else: Text.line("name", name) <> text
  end

  defp with_name(_panel, text), do: text

  @doc """
  Takes a file away. The panel of a group or of an activity goes along, because nothing else can use it.

  A thing that Home Assistant has gets a new file from Orac then, and for a panel the standard one comes back.
  """
  @spec delete(person(), path :: String.t(), Folder.mark() | nil, GenServer.server()) ::
          :ok | {:error, trouble()}
  def delete(person, path, mark, files \\ Server)
  def delete(%{administrator?: true}, _path, nil, _files), do: {:error, :read_only}

  def delete(%{administrator?: true}, path, mark, files) do
    now = Server.now(files)
    panel = for panel <- its_panel(path, now), do: {:delete, panel, Folder.mark(now.files[panel])}
    write([{:delete, path, mark} | panel], files)
  end

  def delete(_nobody_with_that_right, _path, _mark, _files), do: {:error, :not_allowed}

  defp its_panel(path, now) do
    for %{things: things} <- overview(now).places,
        %{kind: kind, files: [^path | panel]} when kind != :device <- things,
        panel <- panel,
        is_binary(now.files[panel]),
        do: panel
  end
end
