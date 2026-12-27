defmodule Orac.Files.WordTest do
  use ExUnit.Case, async: true

  alias Orac.Files.Word

  test "success: capitals, spaces and the kind of apostrophe make no difference" do
    assert Word.plain("  HDMI   1 ") == "hdmi 1"
    assert Word.plain("Anna’s Lamp") == "anna's lamp"
  end

  test "success: names are in the order of their letters, and a number goes by its size" do
    names = ["Lamp 10", "Porch", "10th Lamp", "lamp 2", "Lamp 1", "2nd Lamp", "Lamp", "Lamp 01"]

    assert Enum.sort_by(names, &Word.in_order/1) ==
             ["2nd Lamp", "10th Lamp", "Lamp", "Lamp 01", "Lamp 1", "lamp 2", "Lamp 10", "Porch"]
  end

  # So the pages of a house stay as they are, unless two of its names have a number at the same place.
  test "invariant: one number alone moves no name" do
    names = ["TVs", "TV2", "TV Corner", "TV: Attic", "TV", "TV-Box", "4 Lamps", "Lamps"]
    assert Enum.sort_by(names, &Word.in_order/1) == Enum.sort_by(names, &Word.plain/1)
  end

  test "success: a name in a path has small letters and lines between the words" do
    assert Word.slug("Guest Room") == "guest-room"
    assert Word.slug("guest_room ") == "guest-room"
    assert Word.slug("Tom's Room (2)") == "tom-s-room-2"
    assert Word.slug("...") == ""
  end

  test "success: a letter of another language stays, and it is one letter in each program" do
    assert Word.slug("Küche") == "küche"
    assert Word.slug("Ku\u0308che") == "küche"
  end

  # Without these marks, the rooms कमरा and कमरे would be one.
  test "success: a mark stays at its letter, eg a vowel of Hindi or Thai, and none stays at a picture" do
    assert Word.slug("कमरा") == "कमरा"
    assert Word.slug("ห้องที่ 1") == "ห้องที่-1"
    assert Word.slug("🛋\uFE0F Den") == "den"
    assert Word.slug("🛋\uFE0F") == ""
    assert Word.slug("1\uFE0F\u20E3 Den") == "1-den"
    assert Word.slug("#\uFE0F\u20E3") == ""
  end

  test "success: the name of a file is a name for a person" do
    assert Word.title("christmas-tree") == "Christmas Tree"
    assert Word.title("samsung-tv") == "Samsung TV"
    assert Word.title("The LEGO House") == "The LEGO House"
    assert Word.title("ku\u0308che") == "Küche"
  end

  test "success: the word that a person probably meant is near" do
    words = ["On", "Off", "HDMI 1", "HDMI 2", "Brightness"]

    assert Word.near("Of", words) == "Off"
    assert Word.near("HDM 2", words) == "HDMI 2"
    assert Word.near("brigthness", words) == "Brightness"
    assert Word.near("bright", words) == "Brightness"
    assert Word.near("HDMI", words) == "HDMI 1"
    assert Word.near("name", ["rename"]) == nil
    assert Word.near("Netflix", words) == nil
    assert Word.near("On", []) == nil
  end

  test "success: in its room, a thing needs no name of the room" do
    assert Word.without_room("Loft Lamp", "Loft") == "Lamp"
    assert Word.without_room("LOFT  Lamp", "Loft") == "Lamp"
    assert Word.without_room("Loft", "Loft") == ""
    assert Word.without_room("Lofty Lamp", "Loft") == "Lofty Lamp"
    assert Word.without_room("Livingroom", "Living Room") == ""
    assert Word.without_room("Living Room", "Livingroom") == ""
    assert Word.without_room("💡", "🛋") == "💡"
  end

  test "success: what is left begins with a capital, unless its first word has one already" do
    assert Word.without_room("Loft lamp by the sofa", "Loft") == "Lamp by the sofa"
    assert Word.without_room("Loft éclairage", "Loft") == "Éclairage"
    assert Word.without_room("Loft iPad", "Loft") == "iPad"
    assert Word.without_room("Loft 2nd TV", "Loft") == "2nd TV"
    assert Word.without_room("lofty lamp", "Loft") == "lofty lamp"
  end

  test "success: a thing shows the shortest name in its room, and never one of Orac's own two" do
    assert Word.in_room("Loft Lamp", ["Attic", "Loft"]) == "Lamp"
    assert Word.in_room("Loft Lamp", []) == "Loft Lamp"
    assert Word.in_room("Loft", ["Loft"]) == ""
    assert Word.in_room("", ["Loft"]) == ""

    for {name, shown} <- [
          {"Loft lights", "Loft lights"},
          {"Lights", "Loft Lights"},
          {"OFF", "Loft OFF"}
        ] do
      assert Word.in_room(name, ["Loft", "Attic"]) == shown
      assert Word.in_room(name, []) == name
    end
  end

  # So a page can say that the rest is in the language of the home.
  test "success: Orac makes these names itself, and in English" do
    for name <- ["Off", "Lights", "Home", "Watch Apple TV"], do: assert(Word.own?(name))
    for name <- ["Loft Lights", "Home Cinema", "Watches"], do: refute(Word.own?(name))
  end

  test "success: a name that is taken gets the first number that is free" do
    assert Word.free("lamp", ["lamp-2"]) == "lamp"
    assert Word.free("lamp", ["lamp"]) == "lamp-2"
    assert Word.free("lamp", ["lamp-2", "lamp", "lamp-4"]) == "lamp-3"
  end
end
