defmodule OracWeb.Language do
  @moduledoc """
  The language of the names on the pages.

  The words of Orac are English, and each page says so. A person names rooms and things in the language of the home, and Home
  Assistant says which one that is. So what shows such a name has a `lang` of its own. A screen reader then knows how to read
  it, and the browser knows where a long one can have a hyphen.

  The `lang` stands on the button and not on the name in it, because VoiceOver looks at the button alone. A few words of Orac
  beside the name, eg `Not answering`, are in the same voice then. A whole sentence of Orac with a name in it has none.
  """

  alias Orac.Files.Word
  alias Orac.House.Room

  @doc "The language of the home, from any of its rooms, or `nil` in one with no room."
  @spec of_home([Room.t()]) :: String.t() | nil
  def of_home([%Room{language: language} | _others]), do: language
  def of_home([]), do: nil

  @doc "The `lang` for a text in the language of the home, or `nil` where that is the one of the pages, or nobody has said it."
  @spec other(language :: String.t() | nil) :: String.t() | nil
  def other("en" <> _where), do: nil
  def other(language), do: language

  @doc "The `lang` for a name in such a home. One that Orac makes itself is English in each home, eg `Lights`."
  @spec of_name(name :: String.t(), language :: String.t() | nil) :: String.t() | nil
  def of_name(name, language), do: if(not Word.own?(name), do: other(language))

  @doc "The `lang` for the name of a room."
  @spec of_room(Room.t()) :: String.t() | nil
  def of_room(%Room{name: name, language: language}), do: of_name(name, language)
end
