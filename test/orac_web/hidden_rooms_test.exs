defmodule OracWeb.HiddenRoomsTest do
  use ExUnit.Case, async: true

  alias Orac.House.Room
  alias OracWeb.HiddenRooms

  defp room(id, more \\ []) do
    room = %Room{id: id, name: id, answering?: true, tiles: [], remote: nil, volume: nil}
    struct!(room, more)
  end

  test "success: a cookie brings back the rooms that it got, whatever is in their names" do
    hidden = ["home/the-den", "home/küche", "home/a|b", "home/up & down; 100%", "home/1+1"]
    cookie = HiddenRooms.write(hidden)
    assert HiddenRooms.read(cookie) == hidden

    # A cookie ends at a semicolon, and it holds no space and no other letters.
    assert cookie =~ ~r/\A[!-~]+\z/
    refute cookie =~ ";"
  end

  test "success: a screen that hides nothing has none" do
    assert HiddenRooms.write([]) == ""
    for cookie <- ["", nil], do: assert(HiddenRooms.read(cookie) == [])
  end

  # Anybody can write anything into it, and a page must open with it.
  test "failure: what nobody can read in the cookie is left out, and the rest counts" do
    assert HiddenRooms.read("home%2Fthe-den|%|%zz|a b|%ff%fe|home%2Fthe-attic") ==
             ["home/the-den", "home/the-attic"]

    assert HiddenRooms.read(%{"0" => "home/the-den"}) == []
  end

  test "success: one push hides a room, and the next one shows it again" do
    assert HiddenRooms.switch(["home/the-den"], "home/the-attic") ==
             ["home/the-den", "home/the-attic"]

    assert HiddenRooms.switch(["home/the-den", "home/the-attic"], "home/the-den") ==
             ["home/the-attic"]
  end

  # Else its lights and its groups would be nowhere.
  test "invariant: nobody can hide the whole house" do
    [house, den, attic] = rooms = [room("home", house?: true), room("den"), room("attic")]
    assert HiddenRooms.shown(rooms, ["home", "den", "gone"]) == [house, attic]
    assert HiddenRooms.choice(rooms) == [den, attic]
  end
end
