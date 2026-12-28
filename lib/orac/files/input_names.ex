defmodule Orac.Files.InputNames do
  @moduledoc """
  Checks the names that the files have for the inputs of an LG TV.

  Home Assistant changes the input of such a TV only by the very name that the TV has for it. For a socket, that can be
  `HDMI 2`, or the name of the box that is in it. The apps of the TV are in the same list. Home Assistant knows them all once
  the TV was on, and then a message says which names there are.

  It is only a message, and the line still counts. A person can give a socket another name on the TV at any time.
  """

  alias Orac.Files.{Device, Fields, Fix, Index, Source, Type, Word}

  @typedoc "The names of the inputs and the apps of each TV that has told them."
  @type inputs :: %{(entity :: String.t()) => [String.t(), ...]}

  @doc """
  What is wrong with the names in these files. `things` are the devices and the rooms.

  The file of the TV can have such a name. A player and an activity have only the word of an input, eg `HDMI 2`, and the type
  or the file of the TV has the name for it. With a hub, nobody checks the name, because the hub can change the input too.
  """
  @spec check([{Source.t(), {Fields.t() | :lost, [Fields.wrong()]}}], [Index.thing()], inputs()) ::
          [{Source.t(), Fields.wrong()}]
  def check(read, things, inputs) do
    tvs =
      for %Device{hub: nil} = tv <- things,
          Device.is?(tv, "lg-tv"),
          entity <- tv.entities,
          names = inputs[entity],
          into: %{},
          do: {tv.id, names}

    if tvs == %{}, do: [], else: wrong(read, things, tvs)
  end

  defp wrong(read, things, tvs) do
    wrong =
      for {source, {%{} = fields, _wrong}} <- read,
          %{tv: tv, name: name} = one <- named(source, fields, things),
          names = tvs[tv],
          name not in names,
          do: {source, one, names}

    # The file of the TV comes first, so that a person reads about each name once.
    {own, others} = Enum.split_with(wrong, fn {source, one, _names} -> own?(source, one) end)
    said = for {_source, one, _names} <- own, do: {one.tv, one.name}
    files = for {%{kind: :device, id: id, file: file}, _fields} <- read, into: %{}, do: {id, file}

    for({source, one, names} <- own, do: {source, {one.line, in_its_own_file(one, names)}}) ++
      for {source, one, names} <- others,
          {one.tv, one.name} not in said,
          do: {source, {one.line, in_another_file(one, names, files[one.tv])}}
  end

  defp own?(source, %{tv: tv}), do: source.kind == :device and source.id == tv

  # Each input that a file names: the TV, the word and the name of the input, and the line.
  defp named(%{kind: :device} = source, fields, things) do
    own =
      for {{word, name}, line} <- fields[:inputs] || [],
          do: %{tv: source.id, word: word, name: name, line: line}

    tv = things |> Enum.reject(&(&1.id == source.id)) |> Device.tv(source.folder)
    own ++ for {word, line} <- List.wrap(fields[:input]), one <- on(tv, word, line), do: one
  end

  defp named(%{kind: :activity} = source, fields, things) do
    for {{text, word}, line} <- (fields[:start] || []) ++ (fields[:stop] || []),
        {:ok, thing} <- [Index.find(things, text, source.folder)],
        one <- on(thing, word, line),
        do: one
  end

  defp named(_a_room_or_a_house, _fields, _things), do: []

  # The input with this word on that TV, if it is one that has it.
  defp on(%Device{id: tv, type: type}, word, line) do
    with {:ok, key} <- Type.input(type, word),
         %{command: "" <> name} <- Enum.find(type.keys, &(&1.key == key)) do
      [%{tv: tv, word: word, name: name, line: line}]
    else
      _no_input_or_no_name -> []
    end
  end

  defp on(_a_room_or_nothing, _word, _line), do: []

  # A real TV has all its apps in this list too. So nobody has to read it when one name is near.
  defp in_its_own_file(%{name: name}, names) do
    said = "this TV has no input #{name}"

    case near(name, names) do
      nil -> "#{said}. Write one of its names: #{Enum.join(names, ", ")}"
      near -> Fix.is_it(said, name, near)
    end
  end

  defp in_another_file(%{word: word, name: name}, names, file) do
    "the TV has no input #{name}. In #{file}, write inputs: and below it #{word}: with one of these names: " <>
      Enum.join(names, ", ")
  end

  # Of two sockets, only a person knows the right one.
  defp near(name, names) do
    near = Word.near(name, names)
    if near && digits(near) == digits(name), do: near
  end

  defp digits(name), do: String.replace(name, ~r/[^0-9]/, "")
end
