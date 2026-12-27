defmodule Orac.Files.Overview do
  @moduledoc """
  The files of a house, as a page lists them for the person who looks after them.

  The whole house comes first, and then each room in its order. Each has its own files, eg its panel, and its things with the
  files of each. What Orac makes by itself, eg the group with all lights of a room, has no file and is not here.

  A person can miss a thing on the pages of the house. So `place` says where it is:

  - `:on_page`: on the page of its room, or on that of its group.
  - `:no_page`: the panel of its room names other things, and it has no line with `...`.
  - `:hidden`: its file or that of its room has `show: no`.
  - `:unused`: Orac does not use it yet, eg a blind.
  - `:gone`: Home Assistant does not have it.
  - `:lost`: its file has a mistake in a line that it needs.

  `show_it` is the file that brings it back, with its whole new text. Nothing changes before a person saves that. It is `nil`
  where no change of one file does it.
  """

  alias Orac.Files
  alias Orac.Files.{Activity, Device, Entities, Fields, Folder, Mistake, Panel, Place, Source}
  alias Orac.Files.{Text, Word}
  alias Orac.House.Plan

  @typedoc "Another text for a file. `mark` is that of the text that it has now."
  @type change :: %{path: String.t(), text: String.t(), mark: Folder.mark()}

  @typedoc """
  A device, a group or an activity. The first one of its `files` is its own, and the other one is its panel. `type` is that of a
  device, eg `"samsung-tv"`, and `nil` for an activity and for a device whose file has a mistake that it cannot do without.
  """
  @type thing :: %{
          id: String.t(),
          name: String.t(),
          kind: :device | :group | :activity,
          type: String.t() | nil,
          files: [path :: String.t()],
          place: :on_page | :no_page | :hidden | :unused | :gone | :lost,
          show_it: change() | nil
        }

  @typedoc "A room, or the whole house. The file of the room or of the house comes first, and then its panel."
  @type place :: %{
          id: String.t(),
          name: String.t(),
          files: [path :: String.t()],
          things: [thing()],
          show_it: change() | nil
        }

  @typedoc "A type that a person has made or changed."
  @type type :: %{id: String.t(), files: [path :: String.t()]}

  @typedoc """
  What is wrong. `fix` is the whole right line, where Orac knows it. `about` is the id of the thing, the room or the house that
  has this file, or `nil`.
  """
  @type mistake :: %{
          path: String.t(),
          line: pos_integer() | nil,
          text: String.t(),
          fix: String.t() | nil,
          about: String.t() | nil
        }

  @type t :: %{places: [place()], types: [type()], mistakes: [mistake()]}

  # The files that each of these can have, in their order.
  @kinds %{
    device: [:device, :panel],
    activity: [:activity, :activity_panel],
    place: [:room, :location, :panel],
    type: [:type, :type_panel]
  }

  @doc """
  The list. `houses` and `mistakes` are what `Orac.Files.read/5` says of these files with these names. Orac runs the first
  house, so no other one is here.
  """
  @spec new(Files.files(), [Place.t()], [Mistake.t()], Entities.names()) :: t()
  def new(files, houses, mistakes, names) do
    {sources, misplaced, _mistakes} = Source.all(files)

    %{
      places: houses |> Enum.take(1) |> Enum.flat_map(&places(&1, sources, names)),
      types: types(sources),
      mistakes: mistakes(mistakes, sources ++ misplaced)
    }
  end

  @doc "These mistakes with what each one is about. `sources` has the files, also those in a wrong folder."
  @spec mistakes([Mistake.t()], [Source.t()]) :: [mistake()]
  def mistakes(mistakes, sources), do: for(mistake <- mistakes, do: mistake(mistake, sources))

  defp types(sources) do
    ids = for %{kind: kind, id: id} <- sources, kind in @kinds.type, uniq: true, do: id
    for id <- ids, do: %{id: id, files: files(sources, :type, id)}
  end

  defp files(sources, whose, id) do
    for wanted <- @kinds[whose],
        %{kind: ^wanted, id: ^id} = source <- sources,
        do: Source.path(source)
  end

  # A type belongs to no room.
  defp mistake(mistake, sources) do
    path = Mistake.path(mistake)
    source = Enum.find(sources, &(Source.path(&1) == path and &1.folder != ""))
    said = Map.take(mistake, [:line, :text, :fix])
    Map.merge(said, %{path: path, about: source && source.id})
  end

  defp places(house, sources, names) do
    places = [house | house.rooms]
    plans = Plan.all(house)

    about = %{
      sources: sources,
      names: names,
      all: Enum.flat_map(places, &things/1),
      tiles: Plan.tiles_on_a_page(plans),
      with_a_tile: Plan.with_a_tile(plans),
      nowhere: Plan.on_no_page(plans),
      unused: Plan.not_yet(house)
    }

    for place <- places do
      %{
        id: place.id,
        name: place.name,
        files: files(sources, :place, place.id),
        things: things(place, about),
        show_it: sources |> Enum.find(&(&1.kind == :room and &1.id == place.id)) |> with_show()
      }
    end
  end

  defp things(place), do: place.activities ++ place.devices

  # A thing whose file has a mistake is not in the house, so it comes last.
  defp things(place, about) do
    order = Enum.map(things(place), & &1.id)

    about.sources
    |> Enum.filter(&(&1.kind in [:device, :activity] and &1.folder == place.id))
    |> Enum.sort_by(fn %{id: id} -> Enum.find_index(order, &(&1 == id)) || length(order) end)
    |> Enum.map(&thing(&1, place, about))
  end

  defp thing(source, place, about) do
    one = Enum.find(about.all, &(&1.id == source.id))
    where = where(one, place, about)

    %{
      id: source.id,
      name: if(one, do: one.name, else: Word.title(source.name)),
      kind: kind(one, source),
      type: type(one),
      files: files(about.sources, source.kind, source.id),
      place: where,
      show_it: show_it(where, source, place, about)
    }
  end

  defp kind(%Device{} = device, _source),
    do: if(Device.is?(device, "group"), do: :group, else: :device)

  defp kind(_activity_or_lost, source), do: source.kind

  defp type(%Device{type: %{id: id}}), do: id
  defp type(_activity_or_lost), do: nil

  defp where(nil, _place, _about), do: :lost

  defp where(%{id: id} = one, place, about) do
    cond do
      gone?(reached_by(one), about.names) -> :gone
      not place.show? or match?(%{show?: false}, one) -> :hidden
      id in about.unused -> :unused
      nowhere?(one, about) -> :no_page
      true -> :on_page
    end
  end

  defp nowhere?(%Activity{id: id}, about), do: id not in about.tiles
  defp nowhere?(%Device{id: id}, about), do: id in about.nowhere

  # What stands for the thing in Home Assistant. One way to it is enough. A group has none, and neither have the steps of an
  # activity with no hub.
  defp reached_by(%Device{entities: entities, hub: hub}), do: entities ++ hub(hub)
  defp reached_by(%Activity{hub: hub}), do: hub(hub)

  defp hub(nil), do: []
  defp hub(%{entity: entity}), do: [entity]

  # Before Home Assistant has answered for the first time, nobody knows.
  defp gone?(entities, names),
    do: entities != [] and not Enum.any?(entities, &Entities.there?(names, &1))

  # In a hidden room, only the file of the room brings something back.
  defp show_it(:hidden, source, %{show?: true}, _about), do: with_show(source)

  defp show_it(:no_page, %{id: id}, place, about) do
    words = Place.words(place, about.all)
    word = Panel.word({:tile, id, nil}, words)
    panel = Enum.find(about.sources, &(&1.kind == :panel and &1.id == place.id))

    with true <- id in about.with_a_tile and panel != nil and word != nil,
         "" <> text <- with_word(place, panel.text, word, words) do
      change(panel, text)
    else
      _no_change_brings_it_back -> nil
    end
  end

  defp show_it(_where, _source, _place, _about), do: nil

  # A person looks on the page Rooms for what is for the whole house. Its row there is the first one that names a thing. With no
  # such row, everything that has a tile is on that page already. So no word brings back what is not there.
  defp with_word(%{folder: ""}, text, word, words) do
    rows = Panel.read(text)
    {parts, _wrong} = Panel.parts(rows, words, "a panel")

    row_of_things =
      rows
      |> Enum.zip(parts)
      |> Enum.find(fn {_row, parts} -> Enum.any?(parts, &(not match?({:room, _id}, &1))) end)

    with {[%{line: line} | _more], _parts} <- row_of_things do
      row = text |> Text.at(line) |> String.replace(~r/[\s,]*\z/, "")
      Text.with_line(text, line, "#{row}, #{word}")
    end
  end

  defp with_word(_room, text, word, _words), do: Text.add_line(text, word)

  # The text without its line `show: no`.
  defp with_show(nil), do: nil

  defp with_show(source) do
    case Fields.read(source.kind, source.text) do
      {%{show: {false, line}}, _wrong} -> change(source, Text.without_line(source.text, line))
      _it_shows -> nil
    end
  end

  defp change(source, text),
    do: %{path: Source.path(source), text: text, mark: Folder.mark(source.text)}
end
