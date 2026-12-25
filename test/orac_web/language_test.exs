defmodule OracWeb.LanguageTest do
  use ExUnit.Case, async: true

  alias OracWeb.Language

  test "success: a name has the language of the home" do
    assert Language.of_name("Nachttischlampe", "de") == "de"
    assert Language.of_name("Abajur", "pt-BR") == "pt-BR"
  end

  test "success: a name that Orac makes itself has none, because the whole page is in English" do
    assert Language.of_name("Watch Fernseher", "de") == nil
  end

  test "invariant: in an English home no name has one, and neither before anybody has said the language" do
    for language <- ["en", "en-GB", nil],
        do: assert(Language.of_name("Bedside Lamp", language) == nil)
  end

  test "failure: a home with no room yet has no language" do
    assert Language.of_home([]) == nil
  end
end
