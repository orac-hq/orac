defmodule Orac.Files.WordTest do
  use ExUnit.Case, async: true

  alias Orac.Files.Word

  test "success: capitals and spaces make no difference" do
    assert Word.plain("  HDMI   1 ") == "hdmi 1"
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

  test "success: the hint is the end of a message" do
    assert Word.hint("aks", ["ask", "all"]) == ". Is it ask?"
    assert Word.hint("Netflix", ["ask", "all"]) == ""
  end
end
