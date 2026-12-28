defmodule Orac.Files.Catalog do
  @moduledoc """
  The types that a house can use: those that come with Orac, and a person's own in `meta/types`.

  A person's own type counts before one of Orac with the same name, also where another type builds on it. It can build on
  that one itself, and so change only a part of it. A person's own panel for a type counts before the one of Orac too, and it
  takes the place of all of it.
  """

  alias Orac.Files.{Fields, Fix, Panel, Source, Type, Word}

  @enforce_keys [:types, :panels]
  defstruct [:types, :panels]

  @typedoc """
  Each type by its id, and the rows of each panel. A type is `:lost` when nobody can read its file, when a line that it needs is
  wrong or missing, or when the type that it builds on is lost.
  """
  @type t :: %__MODULE__{
          types: %{String.t() => Type.t() | :lost},
          panels: %{String.t() => [[Panel.word()]]}
        }

  @doc """
  The types from these files, and what is wrong in each file. `lost` has the files that nobody can read. When Orac has a type
  with the name of such a one, that one counts.
  """
  @spec read(own :: [Source.t()], by_orac :: [Source.t()], lost :: [Source.t()]) ::
          {t(), [{Source.t(), Fields.wrong()}]}
  def read(own, by_orac, lost \\ []) do
    files =
      for {whose, sources} <- [own: own, by_orac: by_orac, lost: lost],
          %{kind: :type} = source <- sources,
          into: %{} do
        {{whose, source.id}, {source, fields(whose, source)}}
      end

    built =
      for {at, {source, {_fields, unreadable}}} <- files do
        {type, wrong} = build(at, files, [])
        {at, source, type, unreadable ++ wrong}
      end

    # What a person has takes the place of what Orac has with the same name.
    types =
      for whose <- [:lost, :by_orac, :own],
          {{^whose, id}, _source, type, _wrong} <- built,
          into: %{},
          do: {id, type}

    panels =
      for %{kind: :type_panel, id: id} = source <- by_orac ++ own, into: %{}, do: {id, source}

    rows = Map.new(panels, fn {id, source} -> {id, Panel.read(source.text)} end)
    catalog = %__MODULE__{types: types, panels: rows}

    wrong = for {_at, source, _type, wrong} <- built, one <- wrong, do: {source, one}
    {catalog, wrong ++ Enum.flat_map(Map.values(panels), &panel(&1, catalog))}
  end

  defp fields(:lost, _source), do: {:lost, []}
  defp fields(_whose, source), do: Fields.read(:type, source.text)

  # The type of one file, and what is wrong in this file. `path` has the files that build on it.
  defp build({_whose, id} = at, files, path) do
    {_source, {fields, _wrong}} = files[at]

    with %{} <- fields,
         {:ok, type} <- below(id, fields, files, [at | path]),
         {:ok, type} <- Type.able(type, fields[:can] || []),
         type = %{type | is: Enum.uniq([id | type.is])},
         {%Type{} = type, wrong} <- Type.extend(type, fields) do
      fits = for {name, _line} <- fields[:fits] || [], do: name
      type = %{type | id: id, fits: fits}
      {type, wrong ++ Type.no_time(type, fields[:off_after])}
    else
      :lost -> {:lost, []}
      {:error, wrong} -> {:lost, wrong}
      {:lost, wrong} -> {:lost, wrong}
    end
  end

  # What the lines of a file change: the type that it builds on, or one that can do nothing yet.
  defp below(id, %{can: _can} = fields, _files, _path) when not is_map_key(fields, :type),
    do: {:ok, Type.new(id)}

  defp below(id, fields, files, path) do
    {name, line} = fields[:type] || {id, nil}
    at = file(Word.slug(name), files, path)

    case at && build(at, files, path) do
      {%Type{} = type, _its_own_mistakes} -> {:ok, type}
      _no_type -> {:error, [{line, no_type(name, line, files, hd(path))}]}
    end
  end

  # The file of the type `on` that counts for the last of these files. A type can build on the one of Orac with its own name.
  defp file(on, files, path),
    do: Enum.find([own: on, by_orac: on], &(is_map_key(files, &1) and &1 not in path))

  # Why the type in this line of the file `at` gives nothing to build on.
  defp no_type(_name, nil, _files, _at), do: "write what this type builds on, eg type: player"

  defp no_type(name, _line, files, at) do
    case circle(files, [at]) do
      [] ->
        ids = for {{_whose, id}, _file} <- files, uniq: true, do: id
        if Word.slug(name) in ids, do: lost(name), else: unknown(name, ids)

      [_itself] ->
        "this type builds on itself"

      [first | others] = ids ->
        steps =
          for {one, next} <- Enum.zip(ids, others ++ [first]), do: "#{one} builds on #{next}"

        {steps, [last]} = Enum.split(steps, -1)
        Enum.join(steps, ", ") <> ", and #{last}, so one of them needs another type"
    end
  end

  # The types that build on each other in a circle, from the first of these files on. It is empty when that one is in none.
  defp circle(files, [at | _more] = path) do
    with {_source, {%{type: {on, _line}}, _wrong}} <- files[at],
         on = Word.slug(on),
         nil <- file(on, files, path) do
      ids = for {_whose, id} <- Enum.reverse(path), do: id
      if hd(ids) == on, do: ids, else: []
    else
      {_whose, _id} = next when is_map_key(files, next) -> circle(files, [next | path])
      _no_type_line -> []
    end
  end

  defp panel(%{id: id} = source, catalog) do
    case catalog.types[id] do
      nil ->
        [{source, {nil, unknown(id, Map.keys(catalog.types))}}]

      :lost ->
        []

      type ->
        {_rows, wrong} = Panel.parts(catalog.panels[id], Type.words(type), Type.a(type))
        for one <- wrong, do: {source, one}
    end
  end

  defp lost(name), do: "the type #{Word.slug(name)} has a mistake in its own file"
  defp unknown(name, ids), do: Fix.near("there is no type #{name}", name, ids)

  @doc "The type with this name, or what is wrong with the name."
  @spec type(t(), String.t()) :: {:ok, Type.t()} | {:error, Fix.said()}
  def type(catalog, name) do
    id = Word.slug(name)

    case catalog.types do
      %{^id => :lost} -> {:error, lost(name)}
      %{^id => type} -> {:ok, type}
      _other_types -> {:error, unknown(name, Map.keys(catalog.types))}
    end
  end

  @doc "The nearest type that has a panel, for the things of this type, or `nil`."
  @spec with_panel(t(), Type.t()) :: (type_id :: String.t()) | nil
  def with_panel(catalog, type), do: Enum.find(type.is, &is_map_key(catalog.panels, &1))

  @doc """
  The rows of the standard panel for a thing of this type: the ones of the nearest type that has a panel.

  This panel can name a key that the thing is without, eg `Netflix`. The word is right for the type that has the panel. So the
  row has the key, and a page leaves it out, as each key that a thing does not have.
  """
  @spec standard(t(), Type.t()) :: [[Orac.House.Panel.draft()]]
  def standard(catalog, type) do
    id = with_panel(catalog, type)
    words = Type.words(type) ++ words(catalog.types[id])
    catalog.panels |> Map.get(id, []) |> Panel.parts(words, Type.a(type)) |> elem(0)
  end

  defp words(%Type{} = type), do: Type.words(type)
  defp words(_lost_or_none), do: []
end
