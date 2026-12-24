defmodule Orac.Files.Areas do
  @moduledoc """
  The areas of Home Assistant that the rooms of a house are.

  A folder has the name of its area, or the line `area` in the file of the room says which one it is. `areas` has every area
  that Home Assistant has. It is `nil` when nobody has asked for them, and then nobody checks such a line.
  """

  alias Orac.Files.{Fields, Word}
  alias Orac.HomeAssistant.Inventory

  @type areas :: [Inventory.area()] | nil

  @doc """
  The area that this word means, or `nil`. It is the one with this name, or else the one with this id, because an area
  keeps its id when it gets another name.
  """
  @spec find(String.t(), [Inventory.area()]) :: Inventory.area() | nil
  def find(word, areas) do
    word = plain(word)

    Enum.find(areas, &(plain(&1.name) == word)) || Enum.find(areas, &(plain(&1.id) == word))
  end

  # As with the name of a folder, only letters and digits count. A name can also have none, eg a picture of a sofa.
  defp plain(word) do
    case Word.slug(word) do
      "" -> Word.plain(word)
      slug -> slug
    end
  end

  @doc "What is wrong with the area of this line, when Home Assistant does not have it."
  @spec check(Fields.value(), areas()) :: [Fields.wrong()]
  def check(_value, nil), do: []

  def check({word, line}, areas) do
    hint = Word.hint(word, Enum.map(areas, & &1.name))
    if find(word, areas), do: [], else: [{line, "Home Assistant has no area #{word}#{hint}"}]
  end
end
