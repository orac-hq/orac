defmodule Orac.Files.Index do
  @moduledoc """
  Finds the thing that a line names: a device or a room.

  A line can have the name of the file. `sonos` is a thing of the same room, or of the whole house. `kitchen/roku` is one of
  another room, and `home/kitchen/roku` one of another house. A room, and a thing of the same room or of the whole house, also
  go by the name that a person sees. The folders that Orac keeps for itself can be there or not: `anywhere/blankets` is
  `blankets`.
  """

  alias Orac.Files.{Fix, Source, Word}

  @typedoc """
  A thing. `folder` is the id of its room, or of its house. `name` is the one that a person sees. With `lost?`, nobody can
  read its file, or a line that it needs is wrong or missing there, or this is so for the thing that brings it. Then it is
  there only for the lines that name it, and it has a `kind` too.
  """
  @type thing :: %{
          :id => String.t(),
          :folder => String.t(),
          :name => String.t(),
          optional(atom()) => term()
        }

  @doc """
  What stands in the place of a lost thing, and of what Orac would make from that thing. So a line that names it is not wrong
  too, and a person reads about each mistake once. `name` is the one that the thing would have.
  """
  @spec lost(
          %{
            :kind => Source.kind(),
            :id => String.t(),
            :folder => String.t(),
            optional(atom()) => term()
          },
          name :: String.t()
        ) :: thing()
  def lost(%{kind: kind, id: id, folder: folder}, name),
    do: %{kind: kind, id: id, folder: folder, name: name, lost?: true}

  @doc "The thing with this name for a file in this folder, or what is wrong with the name."
  @spec find([thing()], String.t(), folder :: String.t()) :: {:ok, thing()} | {:error, Fix.said()}
  def find(things, text, folder) do
    path = text |> String.split("/") |> Enum.map_join("/", &Word.slug/1)
    [location | _room] = String.split(folder, "/")

    by_path =
      for start <- [folder <> "/", location <> "/", ""] do
        id = Source.id(start <> path)
        &(&1.id == id)
      end

    by_name =
      for near <- [folder, location],
          do: &(&1.folder == near and Word.signs(&1.name) == Word.signs(text))

    case Enum.find_value(by_path ++ by_name, &Enum.find(things, &1)) do
      nil -> {:error, Fix.is_it("there is no #{text} here", text, near(things, text, folder))}
      thing -> {:ok, thing}
    end
  end

  # What the line probably should say. A thing of another room goes by its path, also when it has the very name.
  defp near(things, text, folder) do
    {here, others} = Enum.split_with(things, &(&1.folder == folder))
    here = for one <- here, word <- [Path.basename(one.id), one.name], do: {word, word}

    others =
      for one <- others,
          path = path(one.id, folder),
          word <- [path, Path.basename(path), one.name],
          do: {word, path}

    near = Word.near(text, for({word, _says} <- here ++ others, do: word))
    Enum.find_value(here ++ others, fn {word, says} -> if word == near, do: says end)
  end

  @doc "The way to the thing of another room with this id, for a file in this folder, eg `\"kitchen/roku\"`."
  @spec path(id :: String.t(), folder :: String.t()) :: String.t()
  def path(id, folder) do
    [location | _room] = String.split(folder, "/")
    String.replace_prefix(id, location <> "/", "")
  end
end
