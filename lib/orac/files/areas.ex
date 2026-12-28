defmodule Orac.Files.Areas do
  @moduledoc """
  Says which area of Home Assistant is which room of a house. The two can have different names. So `folders/2` has several
  ways to find the folder of an area, the surest one first: the line `area` that a person has written, then the folder that
  the area had before, and at the end the things in the folder. Each area has one folder, and each folder one area.
  `Orac.Files.Follow.rooms/3` gives a new folder to an area that has none.

  `areas` has every area that Home Assistant has, each with its room. It is `nil` when nobody has asked for them, and then
  nobody checks the line `area` in the file of a room.
  """

  alias Orac.Files.{Fields, Fix, Follow, Place, Source, Word}
  alias Orac.HomeAssistant.Inventory

  @typedoc "What `Orac.Files.Follow.rooms/3` gives."
  @type areas :: [{Inventory.area(), Follow.room()}] | nil

  @typedoc """
  The folder of a room: its name, the area and the name that a person has written into the file of the room, or `nil`, the ids
  of the areas that it was before, and the id of the area of each thing in it.
  """
  @type folder :: %{
          :name => String.t(),
          :area => String.t() | nil,
          :called => String.t() | nil,
          :before => [String.t()],
          :things => [String.t()],
          optional(atom()) => term()
        }

  @doc """
  The area whose room has this id. When there is none, it is the one that `word` means, or `nil`: a second room can have the
  name of an area too, in its file or as its folder.
  """
  @spec of_room(room_id :: String.t(), word :: String.t(), areas()) :: Inventory.area() | nil
  def of_room(_id, _word, nil), do: nil

  def of_room(id, word, areas) do
    its_own = Enum.find_value(areas, fn {area, room} -> if room.id == id, do: area end)
    its_own || find(word, all(areas))
  end

  defp all(areas), do: for({area, _room} <- areas, do: area)

  # The area that this word means, or `nil`. It is the one with this name, or else the one with this id, because an area keeps its
  # id when it gets another name.
  defp find(word, areas) do
    signs = Word.signs(word)

    # Two names can differ in a sign alone, eg `Den 1` and `Den-1`.
    Enum.find(areas, &(&1.name == word)) || Enum.find(areas, &(Word.signs(&1.name) == signs)) ||
      Enum.find(areas, &(Word.signs(&1.id) == signs))
  end

  @doc """
  The area that a person means with the name of a room, or `nil`. A space or another sign more or less makes no difference
  here, so `Livingroom` is the area `Living Room`. Home Assistant takes no second area whose name differs only in spaces. Of
  two that differ in another sign, the one with the very name comes first.
  """
  @spec named(name :: String.t(), [Inventory.area()]) :: Inventory.area() | nil
  def named(name, areas) do
    Enum.find(areas, &(&1.name == name)) ||
      Enum.find(areas, &(letters(&1.name) == letters(name)))
  end

  defp letters(name), do: name |> Word.signs() |> String.replace(["-", " "], "")

  @doc """
  What is wrong with the area of this line, when Home Assistant does not have it. `others` has the ids of the other rooms of the
  house. It never asks for the area of one of these, because then two rooms would be the same one.
  """
  @spec check(Fields.value(), areas(), others :: [room_id :: String.t()]) :: [Fields.wrong()]
  def check(_value, nil, _others), do: []

  def check({word, line}, areas, others) do
    free = for {area, room} <- areas, room.id not in others, do: area.name
    said = Fix.near("Home Assistant has no area #{word}", word, free)
    if find(word, all(areas)), do: [], else: [{line, said}]
  end

  @doc """
  The folder of each area, by the id of the area. An area that has none yet is not there.

  An area keeps its folder when it gets another name. A person can give a folder a name of its own, and forget the line
  `area`. Then the name of the room in its file says which area it is, or the things in it, if they are all of one.
  """
  @spec folders([folder()], [Inventory.area()]) :: %{(area_id :: String.t()) => folder()}
  def folders(folders, areas) do
    {said, others} = Enum.split_with(folders, &(&1.area != nil and find(&1.area, areas) != nil))
    fullest_first = Enum.sort_by(others, &length(&1.things), :desc)

    ways = [
      {said, &(find(&1.area, areas) == &2)},
      {others, &(&2.id in &1.before)},
      {others, &(&1.name == &2.name)},
      {others, &(Word.signs(&1.name) == Word.signs(&2.name))},
      {others, &(Word.signs(&1.name) == Word.signs(&2.id))},
      {others, &(&1.called != nil and Word.signs(&1.called) == Word.signs(&2.name))},
      {fullest_first, &(Enum.uniq(&1.things) == [&2.id])}
    ]

    for {folders, same?} <- ways, area <- areas, reduce: %{} do
      found ->
        free = folders -- Map.values(found)

        case not is_map_key(found, area.id) && Enum.find(free, &same?.(&1, area)) do
          %{} = folder -> Map.put(found, area.id, folder)
          _has_one_or_none_fits -> found
        end
    end
  end

  @doc "The area for a room that has none in Home Assistant yet. It has the name by which Orac finds this room."
  @spec new(Place.t()) :: %{id: nil, name: String.t()}
  def new(%{area: area, name: name}), do: %{id: nil, name: area || name}

  @doc "The name of a new folder for this area. `taken` has the names that nothing else can get any more."
  @spec new_folder(Inventory.area(), taken :: [String.t()]) :: String.t()
  def new_folder(%{name: name, id: id}, taken) do
    name = Enum.find([Word.slug(name), Word.slug(id)], "room", &(&1 != ""))
    name = if Source.keeps?(name), do: name <> "-room", else: name
    Word.free(name, taken)
  end
end
