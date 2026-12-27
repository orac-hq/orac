defmodule OracWeb.PreviewTest do
  use ExUnit.Case, async: true

  import OracWeb.TestPage
  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Orac.House
  alias OracWeb.{Preview, TestHouse}

  # The Barn has lights, plugs and a group. The Den has a hub, and what to watch.
  setup %{test: test} do
    house = TestHouse.start_with_the_barn(test)
    %{house: house, rooms: House.rooms(house)}
  end

  test "success: a thing shows its panel, and each of its keys looks as if it worked", %{
    rooms: rooms
  } do
    page = preview(rooms, {:device, "home/the-barn", "home/the-barn/reading-lamp"})
    assert labels(page, "#panel .rocker") == ["Brightness"]
    assert "Warm" in labels(page, ".colours .key")
    assert labels(page, ".key:disabled") == []
  end

  test "success: a thing with no panel shows its tile", %{rooms: rooms} do
    page = preview(rooms, {:device, "home/the-barn", "home/the-barn/coffee-machine"})
    assert texts(page, ".things .tile") == ["Coffee Machine"]
    assert labels(page, "#panel") == []
  end

  # By this name the style sheet makes it as wide as on a page, so a long name has its room (assets/css/app.css).
  test "success: the tile of a thing with no panel stands alone, and those of a group do not", %{
    rooms: rooms
  } do
    alone =
      for name <- ~w(coffee-machine evening) do
        page = preview(rooms, {:device, "home/the-barn", "home/the-barn/#{name}"})
        {name, texts(page, ".only-one .tile")}
      end

    assert alone == [{"coffee-machine", ["Coffee Machine"]}, {"evening", []}]
  end

  test "success: a group shows the tile of each of its things", %{rooms: rooms} do
    page = preview(rooms, {:device, "home/the-barn", "home/the-barn/evening"})
    assert texts(page, "#panel .tile") == ["Reading Lamp", "Coffee Machine", "Freezer"]
  end

  # By this name the style sheet gives it the colours that the page of a device has (assets/css/app.css).
  test "success: the panel of a device has the colours of its page, and a tile and a group do not",
       %{rooms: rooms} do
    looks =
      for name <- ~w(reading-lamp coffee-machine evening) do
        page = preview(rooms, {:device, "home/the-barn", "home/the-barn/#{name}"})
        {name, Enum.count(parts(page, "#preview > .of-a-device"))}
      end

    assert looks == [{"reading-lamp", 1}, {"coffee-machine", 0}, {"evening", 0}]
  end

  test "success: an activity shows its remote", %{house: house} do
    TestHouse.runs(house, "home/the-den", "Watch TV")
    rooms = House.rooms(house)
    %{remote: remote} = Enum.find(rooms, &(&1.id == "home/the-den"))
    page = preview(rooms, {:activity, "home/the-den", remote})
    assert labels(page, "#panel .remote .rocker") == ["Volume", "Channels"]
  end

  test "success: an activity with no key shows its tile", %{house: house} do
    TestHouse.runs(house, "home/the-den", "Watch TV")
    rooms = House.rooms(house)
    %{remote: remote} = Enum.find(rooms, &(&1.id == "home/the-den"))
    remote = %{remote | panel: %{remote.panel | rows: []}}
    page = preview(rooms, {:activity, "home/the-den", remote})
    assert texts(page, ".things .tile") == ["Watch TV"]
  end

  test "success: a room shows its line and its things, and no id twice", %{rooms: rooms} do
    page = preview(rooms, {:room, "home/the-barn"})
    assert texts(page, ".row .room-key .line-clamp-2") == ["The Barn"]
    assert "Freezer" in texts(page, "#devices .tile")
    ids = attributes(page, "[id]", "id")
    assert ids == Enum.uniq(ids)
  end

  test "success: in the line of a room, the key for its lights is the last one, as on the page of the rooms",
       %{
         rooms: rooms
       } do
    row = for name <- ~w(evening freezer), do: {:tile, "home/the-barn/#{name}", nil}
    barn = Enum.find(rooms, &(&1.id == "home/the-barn"))
    barn = %{barn | lights: "home/the-barn/evening", panel: %House.Panel{rows: [row]}}
    page = preview([barn], {:room, "home/the-barn"})
    assert labels(page, ".row .switches [role=switch]") == ["Freezer", "Evening"]
  end

  test "invariant: nobody can push a part of it", %{rooms: rooms} do
    for shows <- [
          {:room, "home/the-barn"},
          {:device, "home/the-barn", "home/the-barn/freezer"}
        ] do
      page = preview(rooms, shows)

      assert Enum.count(parts(page, "#preview > [inert], #preview > [inert] *")) ==
               Enum.count(parts(page, "#preview *"))
    end
  end

  defp preview(rooms, shows) do
    (&Preview.preview/1)
    |> render_component(rooms: rooms, shows: shows)
    |> LazyHTML.from_fragment()
  end

  # A part with a picture has its name for a screen reader only.
  defp labels(page, selector) do
    for part <- parts(page, selector) do
      case LazyHTML.attribute(part, "aria-label") do
        [label] -> label
        [] -> text(part)
      end
    end
  end
end
