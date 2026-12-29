defmodule OracWeb.HouseLiveTest do
  use OracWeb.ConnCase, async: true

  import OracWeb.TestPage
  import OracWeb.TestPageClock
  import Phoenix.LiveViewTest

  alias Orac.{Chat, House, HouseCase, TestFiles}
  alias Orac.House.Key
  alias OracWeb.{HiddenRooms, Ring, TestHouse, ThisHouse, Tiles}
  alias Phoenix.Socket.{Message, Reply}

  # Home Assistant can turn this television off, and not on.
  @no_turn_on %{"supported_features" => 256}
  @by_hand "Home Assistant cannot turn on Telly."

  describe "the home page, by touch alone" do
    test "success: one push starts an activity, its keys light, and every page shows it", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      handheld = open(conn, house, "/")
      phone = open(conn, house, "/")
      assert keys_that_work(handheld) == []

      push_tile(handheld, "home/the-den/watch-tv")
      assert_received {:action, %{service: "remote.turn_on", data: %{activity: "Watch TV"}}}
      assert has_element?(phone, tile("home/the-den/watch-tv", "[data-state=changing]"))

      TestHouse.runs(house, "home/the-den", "Watch TV")
      assert has_element?(handheld, tile("home/the-den/watch-tv", "[data-state=on]"))
      assert has_element?(phone, tile("home/the-den/watch-tv", "[data-state=on]"))
      assert "ok" in keys_that_work(handheld)
      assert "ok" in keys_that_work(phone)
    end

    test "success: a push on what runs turns only the television on once more", %{
      conn: conn,
      test: test
    } do
      page = watch_tv(conn, test)
      push_tile(page, "home/the-den/watch-tv")
      assert_received {:action, %{data: %{device: "Television", command: "PowerOn"}}}
      refute_received {:action, _action}
    end

    test "success: Off turns the room off, and the keys go dim", %{conn: conn, test: test} do
      page = watch_tv(conn, test)
      push_tile(page, "home/the-den/off")
      assert_received {:action, %{service: "remote.turn_off", entity: "remote.the_den"}}
      assert keys_that_work(page) == []
    end

    test "success: what runs shines, and the Off of a room at rest does not", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/")
      assert has_element?(page, tile("home/the-den/off", "[data-state=on]:not(.bg-yellow)"))

      TestHouse.runs(house, "home/the-den", "Watch TV")
      assert has_element?(page, tile("home/the-den/watch-tv", "[data-state=on].bg-yellow"))
    end

    test "success: a screen reader says On for what runs, and Now for the Off of a room at rest",
         %{conn: conn, test: test} do
      house = TestHouse.start(test)
      page = open(conn, house, "/")
      assert has_element?(page, tile("home/the-den/off", " [aria-label=Now]"))

      TestHouse.runs(house, "home/the-den", "Watch TV")
      assert has_element?(page, tile("home/the-den/watch-tv", " [aria-label=On]"))
    end

    # No key works then. The card with these words comes when a person tries one (assets/js/hands.js).
    test "success: while nothing runs, the page can say where to start", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/")
      assert has_element?(page, "#start-here[hidden]", "Push an activity first.")
      assert has_element?(page, "#start-here svg")

      push_tile(page, "home/the-den/watch-tv")
      refute has_element?(page, "#start-here")
    end

    test "success: while the room turns off, the card says so, and points to nothing", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/")

      push_tile(page, "home/the-den/off")
      assert has_element?(page, "#start-here[hidden]", "This room is turning off.")
      refute has_element?(page, "#start-here svg")

      TestHouse.runs(house, "home/the-den", "PowerOff")
      assert has_element?(page, "#start-here", "Push an activity first.")
      assert has_element?(page, "#start-here svg")
    end

    test "success: two pushes change the room", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/")
      assert room(page) == "The Den"
      page |> element("#to-rooms") |> render_click()
      assert_patched(page, "/rooms")
      page |> element(room_key("home/the-attic")) |> render_click()
      assert_patched(page, "/")
      assert room(page) == "The Attic"
      assert has_element?(page, tile("home/the-attic/watch-tv"))
    end

    # The first line of the file of a room is its row among all rooms.
    test "success: a room keeps its remote when the first line of its file has only a lamp", %{
      conn: conn,
      test: test
    } do
      page = open(conn, start_with_a_lamp_first(test), "/rooms")
      page |> element(room_key("home/the-den")) |> render_click()
      assert_patched(page, "/")
      assert has_element?(page, tile("home/the-den/watch-tv"))
    end

    test "success: there, an activity on the page of the devices opens the remote", %{
      conn: conn,
      test: test
    } do
      page = open(conn, start_with_a_lamp_first(test), "/devices/home/the-den")
      push_tile(page, "home/the-den/watch-tv")
      assert_patched(page, "/")
      assert room(page) == "The Den"
    end

    defp start_with_a_lamp_first(test) do
      house = TestHouse.start(test)

      more = %{
        "home/The Den/lamp.device" => "type: light\nentity: light.den",
        "home/The Den/The Den.orac" => "Lamp\n..."
      }

      TestHouse.change_files(house, &Map.merge(&1, more))
      house
    end

    # The code of the screens does not know this activity.
    test "success: an activity that a person adds shows, and its tile works", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, by_hand: true)

      TestHouse.change_files(house, fn files ->
        Map.merge(files, %{
          "home/The Den/The Den.orac" => "Watch TV, Play Music, Off",
          "home/The Den/activities/play-music.activity" =>
            "hub: remote.the_den\nhub name: Play Music\nremote: radio"
        })
      end)

      page = open(conn, house, "/")
      assert page |> element(tile("home/the-den/play-music")) |> render() =~ "Play Music"

      push_tile(page, "home/the-den/play-music")
      assert_receive {:action, %{service: "remote.turn_on", data: %{activity: "Play Music"}}}
      TestHouse.runs(house, "home/the-den", "Play Music")
      assert has_element?(page, tile("home/the-den/play-music", "[data-state=on]"))
    end

    @tag :capture_log
    test "failure: a push that the device does not take marks a tile that runs already", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, by_hand: true)
      TestHouse.set_up_the_cellar(house)
      page = open(conn, house, "/rooms")
      push_tile(page, "home/the-cellar/watch-roku")
      assert_receive {:action, action}
      TestHouse.refuse(house, action)

      assert_patched(page, "/")
      assert has_element?(page, tile("home/the-cellar/watch-roku", "[data-state=failed]"))
    end

    @tag :capture_log
    test "failure: a tile that is refused says that it did not work", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      TestHouse.set_up_the_loft(house, "off")
      roku = %{"home/The Loft/roku.device" => "type: roku\nentity: media_player.loft_roku"}
      TestHouse.change_files(house, &Map.merge(&1, roku))
      idle = %{state: "idle", attributes: %{}}
      TestHouse.report(house, {:state, "media_player.loft_roku", idle})
      TestHouse.report(house, silent("remote.loft_apple_tv"))

      page = conn |> last_used("home/the-loft") |> open(house, "/")
      assert has_element?(page, tile("home/the-loft/watch-apple-tv", "[data-state=no_answer]"))
      push_tile(page, "home/the-loft/watch-apple-tv")
      watch_apple_tv = tile("home/the-loft/watch-apple-tv", "[data-state=failed]")
      assert page |> element(watch_apple_tv) |> render() =~ "Did not work"
    end

    test "invariant: every key of a classic remote is there, and works", %{conn: conn, test: test} do
      page = watch_tv(conn, test)
      keys = keys_that_work(page)

      for key <- keys do
        finger(page, key)
        assert_received {:action, _action}
      end

      assert Enum.sort(keys) == Enum.sort(on_the_page(Key.remote()))
    end

    test "success: a key that the activity does not have is dim, and keeps its place", %{
      conn: conn,
      test: test
    } do
      page = watch(conn, test, "Watch Films")
      assert has_element?(page, "[data-key=ok]:not([disabled])")
      assert has_element?(page, "[data-key=channel_up][disabled]")
      assert has_element?(page, "[data-key=digit_5][disabled]")
    end

    test "success: a held key repeats while the page says that it is down", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, timing: [first_repeat: 1, louder: 1])
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/")

      render_hook(page, "press", %{"key" => "volume_up"})
      assert_receive {:action, %{service: "media_player.volume_set"}}
      refute_receive {:action, _action}, 20

      for _word <- 1..2 do
        render_hook(page, "still", %{"key" => "volume_up"})
        for _repeat <- 1..2, do: assert_receive({:action, %{service: "media_player.volume_set"}})
        refute_receive {:action, _action}, 20
      end

      render_hook(page, "release", %{"key" => "volume_up"})
      render_hook(page, "still", %{"key" => "volume_up"})
      refute_receive {:action, _action}, 20
    end

    @tag :capture_log
    test "failure: after each key that a device does not take, the page says which device", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, by_hand: true)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/")
      another = open(conn, house, "/")

      press_and_refuse(page, house, "ok")
      assert_push_event(page, "card", %{id: "not-taken"})
      assert has_element?(page, "#not-taken[hidden]", "Box did not take that.")
      assert "ok" in keys_that_work(page)
      refute has_element?(another, "#not-taken")
    end

    @tag :capture_log
    test "failure: after the second key in a row, the page says that the device is not answering",
         %{conn: conn, test: test} do
      house = TestHouse.start(test, by_hand: true)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/")

      for key <- ["ok", "up"] do
        press_and_refuse(page, house, key)
        assert_push_event(page, "card", %{id: "not-taken"})
        assert key in keys_that_work(page)
      end

      assert has_element?(page, "#not-taken[hidden]", "Box is not answering.")
    end

    @tag :capture_log
    test "failure: a key that is not taken says nothing on a page that has moved on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, by_hand: true)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      TestHouse.runs(house, "home/the-attic", "Watch TV")
      page = open(conn, house, "/")

      render_hook(page, "press", %{"key" => "ok"})
      assert_receive {:action, action}
      button(page, "Tab")
      button(page, "Digit2")
      assert room(page) == "The Attic"
      TestHouse.refuse(house, action)
      refute has_element?(page, "#not-taken")
    end

    @tag :capture_log
    test "failure: a key that does not exist is refused, and the page stays", %{
      conn: conn,
      test: test
    } do
      page = watch_tv(conn, test)
      assert render_hook(page, "press", %{"key" => "warp"}) =~ "The Den"
      refute_received {:action, _action}
    end
  end

  describe "the home page, by the buttons alone" do
    test "success: while nothing runs, the arrows move the ring, and A pushes its tile", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/")
      assert ring(page) == [dom_id("home/the-den/watch-tv")]
      button(page, "ArrowRight")
      button(page, "ArrowRight")
      assert ring(page) == [dom_id("home/the-den/off")]
      button(page, "ArrowLeft")
      assert ring(page) == [dom_id("home/the-den/watch-films")]

      button(page, "KeyA")
      assert_received {:action, %{service: "remote.turn_on", data: %{activity: "Watch Films"}}}
    end

    test "success: while nothing runs, a button of the remote points to the tiles", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/")
      button(page, "KeyR")
      assert_push_event(page, "point", %{})
      refute_received {:action, _action}
    end

    for {button, code, command} <- [
          {"the arrow up", "ArrowUp", "DirectionUp"},
          {"the arrow down", "ArrowDown", "DirectionDown"},
          {"the arrow left", "ArrowLeft", "DirectionLeft"},
          {"the arrow right", "ArrowRight", "DirectionRight"},
          {"A", "KeyA", "Select"},
          {"Enter", "Enter", "Select"},
          {"B", "KeyB", "Back"},
          {"Backspace", "Backspace", "Back"},
          {"Escape", "Escape", "Back"},
          {"X", "KeyX", "Home"},
          {"Y", "KeyY", "Pause"},
          {"the space bar", "Space", "Pause"},
          {"Start", "Pause", "ChannelUp"},
          {"Select", "PrintScreen", "ChannelDown"},
          {"<", "Comma", "Rewind"},
          {">", "Period", "FastForward"},
          {"?", "Slash", "Info"},
          {"U", "KeyU", "Red"},
          {"the number 0", "Digit0", "0"},
          {"the number 7", "Digit7", "7"}
        ] do
      test "success: while something runs, #{button} sends #{command}", %{conn: conn, test: test} do
        page = watch_tv(conn, test)
        assert ring(page) == []
        button(page, unquote(code))
        assert_received {:action, %{service: "remote.send_command", data: data}}
        assert data.command == unquote(command)
        refute_received {:action, _action}
      end
    end

    test "success: R is louder and L is quieter, and the page shows the level", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/")

      button(page, "KeyR")
      assert_received {:action, %{service: "media_player.volume_set", data: louder}}
      assert louder.volume_level == 0.32
      set_speaker(house, 32)
      assert page |> element(".level span") |> render() =~ "32"

      button(page, "KeyL")
      assert_received {:action, %{service: "media_player.volume_set", data: quieter}}
      assert quieter.volume_level == 0.3
    end

    test "success: M mutes, and the key then turns the sound on", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/")

      button(page, "KeyM")
      assert_received {:action, %{service: "media_player.volume_mute", data: data}}
      assert data == %{is_volume_muted: true}
      set_speaker(house, 30, true)
      assert has_element?(page, "[data-key=mute][aria-label='Sound on']")
    end

    test "success: Tab and a number change the room, while the activity runs on", %{
      conn: conn,
      test: test
    } do
      page = watch_tv(conn, test)
      button(page, "Tab")
      assert_patched(page, "/rooms")
      assert has_element?(page, room_key("home/the-attic", "[data-codes=Digit2]"), "2")
      button(page, "Digit2")
      assert_patched(page, "/")
      assert room(page) == "The Attic"
      refute_received {:action, _action}
    end

    test "invariant: a held button lets its key go, also when the page has moved on", %{
      conn: conn,
      test: test
    } do
      page = watch_tv(conn, test)
      down(page, "ArrowUp")
      assert_received {:action, %{data: %{command: "DirectionUp"}}}
      for code <- ["Tab", "Digit2"], do: button(page, code)
      up(page, "ArrowUp")

      # A key that is still down sends nothing when it goes down once more.
      for code <- ["Tab", "Digit1"], do: button(page, code)
      down(page, "ArrowUp")
      assert_received {:action, %{data: %{command: "DirectionUp"}}}
    end

    test "failure: a button does nothing in an activity that does not have its key", %{
      conn: conn,
      test: test
    } do
      page = watch(conn, test, "Watch Films")
      button(page, "Pause")
      button(page, "Digit7")
      refute_received {:action, _action}
    end
  end

  describe "the rooms" do
    test "success: each room has its own tiles, and shows what runs there", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-attic", "Watch TV")
      page = open(conn, house, "/rooms")
      assert page |> element(row("home/the-den")) |> render() =~ "The Den"

      assert has_element?(
               page,
               row("home/the-den", tile("home/the-den/watch-tv", "[data-state=off]"))
             )

      assert has_element?(
               page,
               row("home/the-attic", tile("home/the-attic/watch-tv", "[data-state=on]"))
             )
    end

    # On a computer, the parts stand in this order from left to right, and Tab goes from one to the next.
    test "success: the name of a room comes first, then its activities, and then what goes on and off",
         %{conn: conn, test: test} do
      house = TestHouse.start(test)

      in_the_den = %{
        "home/The Den/lamp.device" => "type: light\nentity: light.den",
        "home/The Den/The Den.orac" => "Lights, Watch TV, Off\n..."
      }

      TestHouse.change_files(house, &Map.merge(&1, in_the_den))
      TestHouse.switched(house, "light.den", "on")
      page = open(conn, house, "/rooms")

      assert attributes(page, row("home/the-den", "button"), "id") == [
               "remote-home/the-den",
               "tile-home/the-den-home/the-den/watch-tv",
               "tile-home/the-den-home/the-den/off",
               "tile-home/the-den-home/the-den/lights"
             ]
    end

    # By this name the style sheet gives them a shade of their own (assets/css/app.css).
    test "success: the activities and the Off of a room look alike, and what has a switch does not",
         %{conn: conn, test: test} do
      page = open(conn, TestHouse.start_with_the_barn(test), "/rooms")

      for id <- ["home/the-den/watch-tv", "home/the-den/off"],
          do: assert(has_element?(page, tile(id, ".activity")))

      assert has_element?(page, tile("home/the-barn/lights", ":not(.activity)"))
    end

    test "success: one push starts an activity in its room, and opens the remote there", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/rooms")
      push_tile(page, "home/the-attic/watch-films")
      assert_received {:action, %{service: "remote.turn_on", entity: "remote.the_attic"}}
      assert_patched(page, "/")
      assert room(page) == "The Attic"

      TestHouse.runs(house, "home/the-attic", "Watch Films")
      assert "ok" in keys_that_work(page)
    end

    test "success: a push on what runs opens its remote, and turns only the television on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-attic", "Watch TV")
      page = open(conn, house, "/rooms")
      push_tile(page, "home/the-attic/watch-tv")
      assert_patched(page, "/")
      assert room(page) == "The Attic"
      assert_received {:action, %{data: %{device: "Television", command: "PowerOn"}}}
      refute_received {:action, _action}
    end

    test "success: the room of the remote is marked", %{conn: conn, test: test} do
      page = conn |> last_used("home/the-attic") |> open(TestHouse.start(test), "/rooms")
      assert attributes(page, ".room-key[aria-current]", "id") == ["remote-home/the-attic"]
    end

    test "success: a room with nothing to watch opens its devices, and the remote stays where it was",
         %{
           conn: conn,
           test: test
         } do
      page = open(conn, TestHouse.start(test), "/rooms")
      page |> element(room_key("home/the-shed")) |> render_click()
      assert_patched(page, "/devices/home/the-shed")
      assert room(page) == "The Shed"
      button(page, "KeyB")
      assert_patched(page, "/")
      assert room(page) == "The Den"
    end

    test "success: Off turns its room off and opens nothing", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-attic", "Watch TV")
      page = open(conn, house, "/rooms")
      push_tile(page, "home/the-attic/off")
      assert_received {:action, %{service: "remote.turn_off", entity: "remote.the_attic"}}
      assert has_element?(page, "#rooms " <> tile("home/the-attic/off", "[data-state=changing]"))
    end

    test "success: 0 opens what is for the whole house", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start_made_up(test), "/rooms")
      button(page, "Digit0")
      assert_patched(page, "/devices/home")

      assert attributes(page, "#devices .wide", "id") ==
               for(name <- ~w(outside-lights blankets), do: dom_id("home/" <> name))
    end

    test "success: a room with nothing in it is a small name after the others, and opens its page",
         %{
           conn: conn,
           test: test
         } do
      page = open(conn, TestHouse.start(test), "/rooms")

      assert attributes(page, "#rooms > .row", "id") ==
               for(name <- ~w(den attic shed), do: "room-home/the-" <> name)

      assert attributes(page, "#rooms > .row ~ #empty-rooms > *", "aria-label") ==
               ["The Cellar, empty", "The Loft, empty"]

      page |> element("#empty-rooms " <> room_key("home/the-loft")) |> render_click()
      assert_patched(page, "/devices/home/the-loft")
    end

    test "success: a group has one switch there for all that is in it", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      blanket = &"type: heater\nentity: switch.#{&1}_blanket"

      in_the_den = %{
        "home/The Den/left.device" => blanket.("left"),
        "home/The Den/right.device" => blanket.("right"),
        "home/The Den/blankets.device" => "type: group\ndevices: left, right",
        "home/The Den/The Den.orac" => "Watch TV, Off, Blankets\n..."
      }

      TestHouse.change_files(house, &Map.merge(&1, in_the_den))
      blankets = for side <- ~w(left right), do: "switch.#{side}_blanket"
      for blanket <- blankets, do: TestHouse.switched(house, blanket, "off")
      page = open(conn, house, "/rooms")

      push_tile(page, "home/the-den/blankets")
      assert turned("turn_on") == blankets
      for blanket <- blankets, do: TestHouse.switched(house, blanket, "on")

      assert has_element?(
               page,
               ".switches > " <> tile("home/the-den/blankets", "[aria-checked=true]")
             )

      push_tile(page, "home/the-den/blankets")
      assert turned("turn_off") == blankets
      assert has_element?(page, "#rooms")
    end

    test "success: an activity for the whole house stands in the first row, and one push does all of it",
         %{
           conn: conn,
           test: test
         } do
      page = open(conn, TestHouse.start_made_up(test), "/rooms")
      night = tile("home/good-night")
      assert has_element?(page, "#rooms > .row:first-child " <> night, "Good Night")

      push_tile(page, "home/good-night")
      assert_received {:action, %{service: "remote.turn_off", entity: "remote.living_room"}}
      assert_received {:action, %{service: "light.turn_off", entity: "light.kitchen_worktop"}}
      assert_received {:action, %{service: "light.turn_off", entity: "light.garden"}}
      refute has_element?(page, "#ask")
      assert has_element?(page, "#rooms " <> tile("home/good-night", "[data-state=changing]"))
    end

    # If it moved while the page is open, a finger could come down on another one.
    test "failure: what does not answer goes after the last room when the page opens, and not before",
         %{
           conn: conn,
           test: test
         } do
      house = TestHouse.start(test)
      lamp = %{"home/anywhere/lamp.device" => "type: light\nentity: light.lost"}
      TestHouse.change_files(house, &Map.merge(&1, lamp))
      TestHouse.switched(house, "light.lost", "on")
      page = open(conn, house, "/rooms")
      assert has_element?(page, ".switches > " <> tile("home/lamp", "[data-state=on]"))

      TestHouse.report(house, silent("light.lost"))
      assert has_element?(page, ".switches > " <> tile("home/lamp"), "Not answering")

      for tab <- ["#page-devices", "#page-rooms"], do: page |> element(tab) |> render_click()
      assert has_element?(page, ".row ~ #silent > " <> tile("home/lamp"), "Not answering")
      refute has_element?(page, ".switches > " <> tile("home/lamp"))

      TestHouse.switched(house, "light.lost", "on")
      assert has_element?(page, "#silent > " <> tile("home/lamp", "[data-state=on]"))
    end

    # While it is away, everything is silent.
    test "success: when Home Assistant comes back, everything has its place again", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_made_up(test)
      page = open(conn, house, "/rooms")
      before = attributes(page, "#rooms [id]", "id")
      TestHouse.report(house, :down)
      refute has_element?(page, "#rooms")
      page |> element("#page-devices") |> render_click()
      page |> element("#page-rooms") |> render_click()
      TestHouse.report(house, :up)
      assert attributes(page, "#rooms [id]", "id") == before
    end

    test "failure: a number that no room has does nothing", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/rooms")
      button(page, "Digit9")
      assert has_element?(page, "#rooms")
      assert has_element?(page, ~s(#screen[data-room="home/the-den"]))
    end

    test "success: the ring goes from room to room, and A pushes its tile", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/rooms")
      assert ring(page) == [dom_id("home/the-den/watch-tv")]
      button(page, "ArrowDown")
      button(page, "ArrowRight")
      assert ring(page) == [dom_id("home/the-attic/watch-films")]
      button(page, "KeyA")
      assert_received {:action, %{entity: "remote.the_attic", data: %{activity: "Watch Films"}}}
      assert_patched(page, "/")
    end
  end

  describe "the devices of a room" do
    test "success: the page has these, and no device of another room", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/devices/home/the-attic")
      assert room(page) == "The Attic"

      assert attributes(page, "#devices .tile", "id") ==
               for(
                 name <- ~w(television box player radio speaker),
                 do: dom_id("home/the-attic/" <> name)
               )
    end

    test "success: lights come first, then plugs, then what plays, or all in the order of the file",
         %{
           conn: conn,
           test: test
         } do
      house = TestHouse.start(test)

      more = %{
        "home/The Shed/heater.device" => "type: heater\nentity: switch.shed_heater",
        "home/The Shed/lamp.device" => "type: light\nentity: light.shed_lamp"
      }

      TestHouse.change_files(house, &Map.merge(&1, more))

      for entity <- ["switch.shed_heater", "light.shed_lamp"],
          do: TestHouse.switched(house, entity, "off")

      page = open(conn, house, "/devices/home/the-shed")
      assert names(page) == ["Lamp", "Heater", "Telly"]

      in_order = Map.put(more, "home/The Shed/The Shed.orac", "Lights\nTelly, Heater\n...")
      TestHouse.change_files(house, &Map.merge(&1, in_order))
      assert names(page) == ["Telly", "Heater", "Lamp"]
    end

    # So a person with the handheld gets to all of them. `OracWeb.RingTest` has how the arrows move.
    test "invariant: the ring goes to each tile that a person sees, and to nothing else", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_made_up(test)
      rooms = House.rooms(house)
      devices = for room <- rooms, do: {"/devices/#{room.id}", Ring.devices(rooms, room, [])}
      settings = rooms |> HiddenRooms.choice() |> Ring.settings()
      pages = [{"/rooms", Ring.among_rooms(rooms, rooms, [])}, {"/settings", settings} | devices]

      for {path, rows} <- pages do
        places = rows |> Enum.concat() |> Enum.map(&Tiles.dom_id/1)
        pushes = ".tile, [role=switch], #" <> Tiles.dom_id(Ring.info())
        sees = conn |> open(house, path) |> attributes(pushes, "id")
        assert Enum.sort(sees) == Enum.sort(places)
      end
    end

    test "failure: what a strange link has behind an address counts for nothing", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)

      for {path, title} <- [{"/rooms", "Rooms"}, {"/settings", "Settings"}, {"/info", "Info"}],
          strange <- ["id[][a]=b", "id[]=home&id[]=the-attic"] do
        page = open(conn, house, "#{path}?#{strange}")
        assert page_title(page) == "Made-up house: #{title}"
      end
    end

    test "success: an address with no room gives those of the room of the remote", %{
      conn: conn,
      test: test
    } do
      page = conn |> last_used("home/the-attic") |> open(TestHouse.start(test), "/devices")
      assert room(page) == "The Attic"
      assert ring(page) == [dom_id("home/the-attic/television")]
    end

    test "success: a television can report a level, and only its own page shows it", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.telly(house, "on", %{"volume_level" => 0.42, "is_volume_muted" => false})
      page = open(conn, house, "/devices/home/the-shed")
      refute page |> element(tile("home/the-shed/telly")) |> render() =~ "42"
      push_tile(page, "home/the-shed/telly")
      assert page |> element(".level span") |> render() =~ "42"
    end

    test "success: one push opens a device, and one push goes back to it in its room", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-attic")
      push_tile(page, "home/the-attic/player")
      assert_patched(page, "/devices/home/the-attic/player")
      name = page |> element("#to-devices") |> render()
      assert name =~ "Player"
      assert name =~ "The Attic"

      page |> element("#to-devices") |> render_click()
      assert_patched(page, "/devices/home/the-attic")
      assert ring(page) == [dom_id("home/the-attic/player")]
    end

    test "success: the ring goes from device to device, A opens one, and D goes back", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-den")
      assert ring(page) == [dom_id("home/the-den/television")]
      button(page, "ArrowRight")
      button(page, "KeyA")
      assert_patched(page, "/devices/home/the-den/box")
      button(page, "KeyD")
      assert_patched(page, "/devices/home/the-den")
      assert ring(page) == [dom_id("home/the-den/box")]
      refute_received {:action, _action}
    end

    test "success: X opens the one that has the ring too", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/devices/home/the-den")
      button(page, "KeyX")
      assert_patched(page, "/devices/home/the-den/television")
    end

    test "success: in a room with nothing to watch, D goes back to the devices of that room", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-shed/telly")
      button(page, "KeyD")
      assert_patched(page, "/devices/home/the-shed")
    end

    test "success: from the rooms, D opens the devices of the room of the remote", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-den/box")
      button(page, "Tab")
      button(page, "Digit2")
      button(page, "KeyD")
      assert_patched(page, "/devices/home/the-attic")
      assert ring(page) == [dom_id("home/the-attic/television")]
    end

    test "success: the name of the room goes to the other rooms", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/devices/home/the-attic")
      page |> element("#to-rooms") |> render_click()
      assert_patched(page, "/rooms")
    end

    test "failure: a room that is silent says so", %{conn: conn, test: test} do
      house = TestHouse.start(test)

      for kit <- ["remote.the_den", "media_player.the_den"],
          do: TestHouse.report(house, silent(kit))

      page = open(conn, house, "/devices/home/the-den")
      says = texts(page, "#devices .says")
      assert Enum.uniq(says) == ["Not answering"]
      assert length(says) == length(names(page))
    end

    test "success: a speaker answers for itself, also while the hub of its room is silent", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.report(house, silent("remote.the_den"))
      page = open(conn, house, "/devices/home/the-den")
      refute has_element?(page, "#nothing")
      assert page |> element(tile("home/the-den/box")) |> render() =~ "Not answering"
      refute page |> element(tile("home/the-den/speaker")) |> render() =~ "Not answering"

      push_tile(page, "home/the-den/speaker")
      assert has_element?(page, "[data-key=volume_up]:not([disabled])")
    end
  end

  # The Barn has a ceiling light with a level, a reading lamp with a level and colours, and two lights that just go on and
  # off: the one for the stairs, and a Christmas tree in a plug. The file of its freezer says that it asks before its Off.
  describe "the lights" do
    @lights ~w(light.barn_ceiling light.barn_reading_lamp light.barn_stairs switch.barn_christmas_tree)
    @just_on_and_off ~w(home/the-barn/stairs home/the-barn/christmas-tree)
    @with_more ~w(home/the-barn/ceiling home/the-barn/reading-lamp)

    test "success: one push turns all lights of a room on, and the next one turns them off", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_with_the_barn(test)
      page = open(conn, house, "/rooms")
      another = open(conn, house, "/devices/home/the-barn")

      push_tile(page, "home/the-barn/lights")
      assert turned("turn_on") == @lights
      assert has_element?(another, tile("home/the-barn/lights", "[data-state=changing]"))

      for light <- @lights, do: TestHouse.switched(house, light, "on")
      assert has_element?(another, tile("home/the-barn/lights", "[data-state=on].bg-yellow"))
      assert has_element?(another, tile("home/the-barn/stairs", "[data-state=on].bg-yellow"))

      push_tile(page, "home/the-barn/lights")
      assert turned("turn_off") == @lights
      assert has_element?(page, "#rooms")
    end

    test "success: a held plus makes the lights that are on brighter, until the finger goes", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_with_the_barn(test, timing: [first_repeat: 1, brighter: 1])
      TestHouse.switched(house, "light.barn_ceiling", "on", %{"brightness" => 51})
      page = open(conn, house, "/devices/home/the-barn")

      render_hook(page, "press", %{"key" => "brightness_up"})
      assert_receive {:action, %{entity: "light.barn_ceiling", data: %{brightness_pct: 30}}}
      refute_receive {:action, _action}, 20

      render_hook(page, "still", %{"key" => "brightness_up"})
      for level <- [40, 50], do: assert_receive({:action, %{data: %{brightness_pct: ^level}}})
      refute_receive {:action, _action}, 20

      render_hook(page, "release", %{"key" => "brightness_up"})
      render_hook(page, "still", %{"key" => "brightness_up"})
      refute_receive {:action, _action}, 20
    end

    for page <- ["the-barn", "the-barn/ceiling"] do
      test "success: on the page #{page}, minus stops at the lowest level, and the light stays on",
           %{conn: conn, test: test} do
        house = TestHouse.start_with_the_barn(test)
        TestHouse.switched(house, "light.barn_ceiling", "on", %{"brightness" => 51})
        page = open(conn, house, "/devices/home/#{unquote(page)}")
        for _time <- 1..4, do: finger(page, "brightness_down")

        assert for(action <- HouseCase.sent(), do: {action.service, action.data}) == [
                 {"light.turn_on", %{brightness_pct: 10}},
                 {"light.turn_on", %{brightness_pct: 1}}
               ]
      end
    end

    test "success: a light shows the keys for what it can do, and no others", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_with_the_barn(test)
      page = open(conn, house, "/devices/home/the-barn")

      assert for(
               light <- @just_on_and_off ++ @with_more,
               has_element?(page, more(light)),
               do: light
             ) ==
               @with_more

      [ceiling, reading_lamp] =
        for light <- @with_more, do: conn |> open(house, "/devices/#{light}") |> keys()

      assert ceiling == ~w(brightness_up power brightness_down)

      assert reading_lamp ==
               ceiling ++
                 ~w(colour_warm colour_white colour_cold colour_red colour_orange) ++
                 ~w(colour_yellow colour_green colour_blue colour_purple)
    end

    test "success: a colour turns the light on, and its key is then marked", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_with_the_barn(test)
      page = open(conn, house, "/devices/home/the-barn/reading-lamp")
      finger(page, "colour_red")

      assert [%{service: "light.turn_on", entity: lamp, data: %{hs_color: red}}] =
               HouseCase.sent()

      TestHouse.switched(house, lamp, "on", %{"hs_color" => red})
      assert attributes(page, "[aria-pressed=true]", "data-key") == ["colour_red"]
    end

    test "success: A turns the light that has the ring on, and X opens its page", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start_with_the_barn(test), "/devices/home/the-barn/ceiling")
      button(page, "KeyD")
      assert ring(page) == [dom_id("home/the-barn/ceiling")]
      button(page, "KeyA")
      assert turned("turn_on") == ["light.barn_ceiling"]
      assert has_element?(page, "#devices")
      button(page, "KeyX")
      assert_patched(page, "/devices/home/the-barn/ceiling")
      assert HouseCase.sent() == []
    end

    test "success: X does nothing where a push is all that there is", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start_with_the_barn(test), "/devices/home/the-barn")

      for id <- ["home/the-barn/lights" | @just_on_and_off] do
        push_tile(page, id)
        assert ring(page) == [dom_id(id)]
        assert [_ | _] = turned("turn_on")
        button(page, "KeyX")
        assert has_element?(page, "#devices")
        assert HouseCase.sent() == []
      end
    end

    test "success: R and L change all lights of the room, and A their tile", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_with_the_barn(test)
      TestHouse.switched(house, "light.barn_ceiling", "on", %{"brightness" => 153})
      page = open(conn, house, "/devices/home/the-barn")
      assert ring(page) == [dom_id("home/the-barn/lights")]

      for {code, level} <- [{"KeyR", 70}, {"KeyL", 60}] do
        button(page, code)

        assert [%{entity: "light.barn_ceiling", data: %{brightness_pct: ^level}}] =
                 HouseCase.sent()
      end

      button(page, "KeyA")
      assert turned("turn_off") == ["light.barn_ceiling"]
    end

    test "success: the page of a group has its things, and each one works there", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start_with_the_barn(test), "/devices/home/the-barn/evening")

      assert attributes(page, "#panel .tile", "id") ==
               for(
                 name <- ~w(reading-lamp coffee-machine freezer),
                 do: dom_id("home/the-barn/" <> name)
               )

      push_tile(page, "home/the-barn/coffee-machine")
      assert turned("turn_on") == ["switch.barn_coffee_machine"]
      button(page, "ArrowLeft")
      button(page, "KeyX")
      assert_patched(page, "/devices/home/the-barn/reading-lamp")
    end

    @tag :capture_log
    test "failure: a light that refuses a push says so on its tile, and the next push tries again",
         %{
           conn: conn,
           test: test
         } do
      house = TestHouse.start_with_the_barn(test, by_hand: true)
      page = open(conn, house, "/devices/home/the-barn")
      push_tile(page, "home/the-barn/stairs")
      assert_received {:action, action}
      TestHouse.refuse(house, action)

      assert attributes(page, "#devices [data-state=failed]", "id") == [
               dom_id("home/the-barn/stairs")
             ]

      button(page, "KeyA")
      assert_received {:action, ^action}
    end

    test "failure: a light that does not answer says so, and the others work", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_with_the_barn(test)
      TestHouse.report(house, silent("light.barn_ceiling"))
      page = open(conn, house, "/devices/home/the-barn")
      assert has_element?(page, tile("home/the-barn/ceiling", "[disabled]"), "Not answering")
      push_tile(page, "home/the-barn/lights")
      assert turned("turn_on") == @lights -- ["light.barn_ceiling"]
    end

    test "failure: while the hub of a room is silent, its lights work", %{conn: conn, test: test} do
      house = TestHouse.start(test)

      TestHouse.change_files(
        house,
        &Map.merge(&1, %{
          "home/The Den/lamp.device" => "type: light\nentity: light.den",
          "home/The Den/The Den.orac" => "Watch TV, Lights\n..."
        })
      )

      TestHouse.switched(house, "light.den", "on")
      TestHouse.report(house, silent("remote.the_den"))
      page = open(conn, house, "/rooms")
      assert has_element?(page, tile("home/the-den/watch-tv", "[data-state=no_answer]"))
      push_tile(page, "home/the-den/lights")
      assert turned("turn_off") == ["light.den"]
    end
  end

  # The file of the freezer in the Barn says `ask: Off`.
  describe "a thing that asks first" do
    @freezer "home/the-barn/freezer"
    @question "Turn off Freezer?"

    test "success: a push that turns it on asks nobody", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start_with_the_barn(test), "/devices/home/the-barn")
      push_tile(page, @freezer)
      assert turned("turn_on") == ["switch.barn_freezer"]
      refute has_element?(page, "#ask")
    end

    test "invariant: a push that turns it off asks, and nothing goes out before the answer", %{
      conn: conn,
      test: test
    } do
      {_house, page} = asked(conn, test)
      assert has_element?(page, "#ask-what", @question)
      assert has_element?(page, "#ask-no", "No, leave it on")
      assert has_element?(page, "#ask-yes", "Yes, turn it off")
      assert has_element?(page, tile(@freezer, "[data-state=on]"))
      refute_received {:action, _action}
    end

    test "success: a yes turns it off", %{conn: conn, test: test} do
      {_house, page} = asked(conn, test)
      page |> element("#ask-yes") |> render_click()
      assert turned("turn_off") == ["switch.barn_freezer"]
      assert has_element?(page, tile(@freezer, "[data-state=changing]"))
      refute has_element?(page, "#ask")
    end

    test "success: a no leaves it on", %{conn: conn, test: test} do
      {_house, page} = asked(conn, test)
      page |> element("#ask-no") |> render_click()
      assert has_element?(page, tile(@freezer, "[data-state=on]"))
      refute has_element?(page, "#ask")
      refute_received {:action, _action}
    end

    @tag :capture_log
    test "failure: a thing that does not take its Off says so, and the next push asks again", %{
      conn: conn,
      test: test
    } do
      {house, page} = asked(conn, test, by_hand: true)
      page |> element("#ask-yes") |> render_click()
      assert_received {:action, action}
      TestHouse.refuse(house, action)
      assert has_element?(page, tile(@freezer, "[data-state=failed]"))

      push_tile(page, @freezer)
      assert has_element?(page, "#ask-what", @question)
      refute_received {:action, _action}
    end

    test "success: a push on anything else takes the question back", %{conn: conn, test: test} do
      {_house, page} = asked(conn, test)
      push_tile(page, "home/the-barn/stairs")
      assert turned("turn_on") == ["light.barn_stairs"]
      refute has_element?(page, "#ask")
    end

    test "success: another page takes the question back", %{conn: conn, test: test} do
      {_house, page} = asked(conn, test)
      button(page, "Tab")
      assert_patched(page, "/rooms")
      refute has_element?(page, "#ask")
      render_patch(page, "/devices/home/the-barn")
      refute has_element?(page, "#ask")
    end

    # A push turns it the other way. So a late yes would turn it on.
    test "invariant: the question goes when somebody else turned the thing off, and a late yes does nothing",
         %{conn: conn, test: test} do
      {house, page} = asked(conn, test)
      TestHouse.switched(house, "switch.barn_freezer", "off")
      refute has_element?(page, "#ask")

      render_hook(page, "answer", %{"to" => @question, "answer" => "yes"})
      refute_received {:action, _action}
    end

    # Else one tap would be enough, hours later.
    test "invariant: a question that nobody answers goes, and a late yes does nothing", %{
      conn: conn,
      test: test
    } do
      {_house, page} = conn |> with_a_clock() |> asked(test)
      time = Chat.time_to_answer(:page)
      pass(page, time - 1)
      assert has_element?(page, "#ask-what", @question)
      pass(page, 1)
      refute has_element?(page, "#ask")

      render_hook(page, "answer", %{"to" => @question, "answer" => "yes"})
      refute_received {:action, _action}
    end

    # On a slow network, a finger can still find the yes of a card that is over.
    test "invariant: a late yes to another question does not answer this one", context do
      {_house, page} = asked(context.conn, context.test)
      render_hook(page, "answer", %{"to" => "Turn off Heater?", "answer" => "yes"})
      refute_received {:action, _action}
      assert has_element?(page, "#ask-what", @question)
    end

    test "success: the time of an older question takes no new one away", %{conn: conn, test: test} do
      {_house, page} = conn |> with_a_clock() |> asked(test)
      half = div(Chat.time_to_answer(:page), 2)
      pass(page, half)
      push_tile(page, @freezer)
      pass(page, half)
      assert has_element?(page, "#ask-what", @question)
    end

    test "invariant: by the buttons, A alone leaves the thing on, and so does B", %{
      conn: conn,
      test: test
    } do
      {_house, page} = asked(conn, test)
      assert ring(page) == ["ask-no"]
      button(page, "KeyA")
      refute has_element?(page, "#ask")
      assert ring(page) == [dom_id(@freezer)]

      for no <- ["KeyA", "KeyB"] do
        button(page, "KeyA")
        button(page, "ArrowRight")
        button(page, "ArrowLeft")
        button(page, no)
        refute has_element?(page, "#ask")
      end

      refute_received {:action, _action}
    end

    test "success: by the buttons, Right and then A turn it off", %{conn: conn, test: test} do
      {_house, page} = asked(conn, test)
      button(page, "ArrowRight")
      assert ring(page) == ["ask-yes"]
      button(page, "KeyA")
      assert turned("turn_off") == ["switch.barn_freezer"]
    end

    # With nothing set, Orac runs this house. So everybody can see the question there.
    test "success: the made-up house has a freezer that asks", %{conn: conn, test: test} do
      house = TestHouse.start_made_up(test)
      TestHouse.switched(house, "switch.kitchen_freezer", "on")
      page = open(conn, house, "/devices/home/kitchen")
      push_tile(page, "home/kitchen/freezer")
      assert has_element?(page, "#ask-what", @question)
    end

    test "success: the Off of a room asks when the file of one of its things says so", %{
      conn: conn,
      test: test
    } do
      {_house, page} = watch_with(conn, test, "/", "box", "ask: Off")
      push_tile(page, "home/the-den/off")
      assert has_element?(page, "#ask-what", "Turn off The Den?")
      refute_received {:action, _action}

      page |> element("#ask-yes") |> render_click()
      assert_received {:action, %{service: "remote.turn_off", entity: "remote.the_den"}}
    end

    test "success: a key of the remote asks, and after a yes it goes out once", %{
      conn: conn,
      test: test
    } do
      {_house, page} = watch_with(conn, test, "/", "box", "ask: Record")
      finger(page, "record")
      assert has_element?(page, "#ask-what", "The Den: Record?")
      refute_received {:action, _action}

      page |> element("#ask-yes") |> render_click()
      assert_received {:action, %{data: %{device: "Box", command: "Record"}}}
      refute_received {:action, _action}
      refute has_element?(page, "#ask")
    end

    test "invariant: while a question is open, no button works a key", %{conn: conn, test: test} do
      {_house, page} = watch_with(conn, test, "/", "box", "ask: Record")
      button(page, "KeyC")
      assert has_element?(page, "#ask")

      for code <- ~w(ArrowUp ArrowDown KeyR KeyL Space Digit1), do: button(page, code)
      assert has_element?(page, "#ask")
      refute_received {:action, _action}
    end

    test "success: a key of one device asks by the name of the device", %{conn: conn, test: test} do
      path = "/devices/home/the-den/television"
      {_house, page} = watch_with(conn, test, path, "television", "ask: Off")
      finger(page, "power_off")
      assert has_element?(page, "#ask-what", "Turn off Television?")
      page |> element("#ask-yes") |> render_click()
      assert_received {:action, %{data: %{device: "Television", command: "PowerOff"}}}
    end

    @tag :capture_log
    test "failure: a card says so when the device does not take the key after a yes", %{
      conn: conn,
      test: test
    } do
      {house, page} = watch_with(conn, test, "/", "box", "ask: Record", by_hand: true)
      finger(page, "record")
      page |> element("#ask-yes") |> render_click()
      assert_received {:action, action}
      TestHouse.refuse(house, action)
      assert has_element?(page, "#not-taken", "Box")
      assert_push_event(page, "card", %{id: "not-taken"})
    end

    # The answer of a device can take many seconds.
    @tag :capture_log
    test "failure: that card does not come on the page of another room", %{conn: conn, test: test} do
      {house, page} = watch_with(conn, test, "/", "box", "ask: Record", by_hand: true)
      TestHouse.runs(house, "home/the-attic", "Watch TV")
      finger(page, "record")
      page |> element("#ask-yes") |> render_click()
      assert_received {:action, action}
      button(page, "Tab")
      button(page, "Digit2")
      assert room(page) == "The Attic"
      TestHouse.refuse(house, action)
      refute has_element?(page, "#not-taken")
    end

    # The freezer is on, and a push asks.
    defp asked(conn, test, opts \\ []) do
      house = TestHouse.start_with_the_barn(test, opts)
      TestHouse.switched(house, "switch.barn_freezer", "on")
      page = open(conn, house, "/devices/home/the-barn")
      push_tile(page, @freezer)
      {house, page}
    end

    # In the Den, `Watch TV` runs, and the file of this device has one more line.
    defp watch_with(conn, test, path, device, line, opts \\ []) do
      house = TestHouse.start(test, opts)

      TestHouse.change_files(
        house,
        &Map.update!(&1, "home/The Den/#{device}.device", fn text -> text <> "\n" <> line end)
      )

      TestHouse.runs(house, "home/the-den", "Watch TV")
      {house, open(conn, house, path)}
    end
  end

  # A person pushed a key on the Lock Screen, and the native app opened a page for the question (OracWeb.AppKeys).
  describe "a key of the phone that needs a yes" do
    test "success: the page with the thing asks, and nothing goes out before the answer",
         context do
      page = freezer_on(context, "/chat")
      render_hook(page, "ask", %{"id" => @freezer, "turn" => "off"})
      assert_patched(page, "/devices/home/the-barn")
      assert has_element?(page, "#ask-what", @question)
      refute_received {:action, _action}
    end

    test "success: a yes turns it off", context do
      page = freezer_on(context, "/devices/home/the-barn")
      render_hook(page, "ask", %{"id" => @freezer, "turn" => "off"})
      page |> element("#ask-yes") |> render_click()
      assert turned("turn_off") == ["switch.barn_freezer"]
      assert has_element?(page, tile(@freezer, "[data-state=changing]"))
    end

    @tag :capture_log
    test "failure: the page with the thing says so when it does not take the key", context do
      house = TestHouse.start_with_the_barn(context.test, by_hand: true)
      TestHouse.switched(house, "switch.barn_freezer", "on")
      page = open(context.conn, house, "/")
      render_hook(page, "ask", %{"id" => @freezer, "turn" => "off"})
      page |> element("#ask-yes") |> render_click()
      assert_received {:action, action}
      TestHouse.refuse(house, action)
      assert has_element?(page, "#not-taken", "Freezer did not take that.")
    end

    @tag :capture_log
    test "failure: it names also a thing of a group that no page shows", context do
      barn = %{
        "home/The Barn/evening.device" =>
          "type: group\ndevices: reading-lamp, coffee-machine\nask: On",
        "home/The Barn/reading-lamp.device" =>
          "type: light\nentity: light.barn_reading_lamp\nshow: no"
      }

      house = TestHouse.start_with_the_barn(context.test, by_hand: true, barn: barn)
      page = open(context.conn, house, "/")
      render_hook(page, "ask", %{"id" => "home/the-barn/evening", "turn" => "on"})
      page |> element("#ask-yes") |> render_click()
      assert_received {:action, %{entity: "light.barn_reading_lamp"} = action}
      TestHouse.refuse(house, action)
      assert has_element?(page, "#not-taken", "Reading Lamp did not take that.")
    end

    # Then nobody has its name any more, also not the second time in a row.
    @tag :capture_log
    test "failure: when its file has gone in the meantime, each page says so with no name",
         context do
      house = TestHouse.start(context.test, by_hand: true)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      freezer = "type: switch\nentity: switch.den_freezer\nask: Off"

      for path <- ["/", "/devices/home/the-den"],
          page = open(context.conn, house, path),
          time <- [:first, :second] do
        TestHouse.change_files(house, &Map.put(&1, "home/The Den/freezer.device", freezer))
        TestHouse.switched(house, "switch.den_freezer", "on")
        render_hook(page, "ask", %{"id" => "home/the-den/freezer", "turn" => "off"})
        page |> element("#ask-yes") |> render_click()
        assert_received {:action, action}
        TestHouse.change_files(house, & &1)
        TestHouse.refuse(house, action)

        assert {path, time, has_element?(page, "#not-taken", "That did not work.")} ==
                 {path, time, true}
      end
    end

    test "success: a key that says no turn asks what a push on the tile asks", context do
      page = freezer_on(context, "/")
      render_hook(page, "ask", %{"id" => @freezer})
      page |> element("#ask-yes") |> render_click()
      assert turned("turn_off") == ["switch.barn_freezer"]
    end

    # Somebody can turn it off while the phone opens the app.
    test "invariant: a thing that is off already asks nobody, and stays off", context do
      house = TestHouse.start_with_the_barn(context.test)
      page = open(context.conn, house, "/")
      render_hook(page, "ask", %{"id" => @freezer, "turn" => "off"})
      assert_patched(page, "/devices/home/the-barn")
      refute has_element?(page, "#ask")
      refute_received {:action, _action}
    end

    test "success: the Off of a room asks on the remote of that room", context do
      {_house, page} = watch_with(context.conn, context.test, "/rooms", "box", "ask: Off")
      render_hook(page, "ask", %{"id" => "home/the-den/off"})
      assert_patched(page, "/")
      assert has_element?(page, "#ask-what", "Turn off The Den?")
      assert room(page) == "The Den"
    end

    @tag :capture_log
    test "failure: a key that this house does not have any more opens nothing", context do
      page = freezer_on(context, "/rooms")
      render_hook(page, "ask", %{"id" => "home/the-barn/gate", "turn" => "off"})
      assert has_element?(page, "#rooms")
      refute has_element?(page, "#ask")
    end

    defp freezer_on(%{conn: conn, test: test}, path) do
      house = TestHouse.start_with_the_barn(test)
      TestHouse.switched(house, "switch.barn_freezer", "on")
      open(conn, house, path)
    end
  end

  # Only the app has a page for its picture (`OracWeb.AppCameras`).
  describe "a camera" do
    @camera "home/the-attic/front-door"
    @its_room "/devices/home/the-attic"

    setup %{test: test}, do: %{house: test |> TestHouse.start() |> TestHouse.with_a_camera()}

    test "success: in the app it has a tile, and a push tells the app which one it is",
         %{conn: conn, house: house} do
      page = conn |> in_browser("Mobile/15E148 Orac (camera)") |> open(house, @its_room)
      assert has_element?(page, tile(@camera), "Front Door")
      assert has_element?(page, tile(@camera, " [role=img][aria-label=Camera]"))

      push_tile(page, @camera)
      assert_push_event(page, "camera", %{id: @camera})
    end

    test "success: the ring is then on it, and A does the same", %{conn: conn, house: house} do
      page = conn |> in_browser("Mobile/15E148 Orac (camera)") |> open(house, @its_room)
      push_tile(page, @camera)
      assert_push_event(page, "camera", _which)
      assert ring(page) == [dom_id(@camera)]
      button(page, "KeyA")
      assert_push_event(page, "camera", %{id: @camera})
    end

    # The page of the app tries again by itself.
    test "failure: one that does not answer says so, and a push still opens its page",
         %{conn: conn, house: house} do
      TestHouse.report(house, silent("camera.front_door"))
      page = conn |> in_browser("Mobile/15E148 Orac (camera)") |> open(house, @its_room)
      assert has_element?(page, tile(@camera), "Not answering")
      push_tile(page, @camera)
      assert_push_event(page, "camera", %{id: @camera})
    end

    test "success: the tile follows the house while the page is open",
         %{conn: conn, house: house} do
      page = conn |> in_browser("Mobile/15E148 Orac (camera)") |> open(house, @its_room)
      TestHouse.report(house, silent("camera.front_door"))
      assert has_element?(page, tile(@camera), "Not answering")
    end

    # A tile that nobody can push there. The one of the app is a push too.
    @quiet "#devices .tile[disabled]"

    test "success: in any other browser, a quiet tile has its name", %{conn: conn, house: house} do
      for browser <- ["Version/18.0 Safari/605.1.15", "Orac (chat)", "Orac", "Orac(camera)"] do
        page = conn |> in_browser(browser) |> open(house, @its_room)
        assert has_element?(page, @quiet, "Front Door")
        assert has_element?(page, @quiet <> " .says", "Only in the iPhone app")
        assert has_element?(page, @quiet <> " [role=img][aria-label=Camera]")
      end
    end

    test "success: there, it stays quiet when something in the house changes",
         %{conn: conn, house: house} do
      page = open(conn, house, @its_room)
      TestHouse.set_up_the_cellar(house)
      assert has_element?(page, @quiet, "Front Door")
    end

    # That page has no room for the picture of a camera at the right.
    test "success: there, it is among the rooms where the file of its room names it first",
         %{conn: conn, house: house} do
      page = house |> name_it_first() |> then(&open(conn, &1, "/rooms"))
      its_tile = row("home/the-attic", ".tiles > .tile[disabled]")
      assert has_element?(page, its_tile, "Front Door")
      assert has_element?(page, its_tile <> " .says", "Only in the iPhone app")
      refute has_element?(page, its_tile <> " [aria-label=Camera]")
    end

    test "success: there, a room with only a camera stands among the others, and its page has the name",
         %{conn: conn, house: house} do
      with_another_one(house, "home/The Cellar/stairs.device")
      page = open(conn, house, "/rooms")
      page |> element(row("home/the-cellar", room_key("home/the-cellar"))) |> render_click()
      assert_patched(page, "/devices/home/the-cellar")
      assert has_element?(page, @quiet, "Stairs")
      refute has_element?(page, "#nothing")
    end

    test "failure: in such a room, the buttons of a handheld have nothing to push",
         %{conn: conn, house: house} do
      with_another_one(house, "home/The Cellar/stairs.device")
      page = open(conn, house, "/devices/home/the-cellar")
      for code <- ~w(ArrowRight KeyA), do: button(page, code)
      assert ring(page) == []
      assert has_element?(page, @quiet, "Stairs")
    end

    # The other camera has the same name and nothing else of the first one, and it does not answer. What LiveView puts around a
    # page has a new id each time.
    test "invariant: there, no page has more of it than its name", %{conn: conn, house: house} do
      pages = fn ->
        for path <- ["/", "/rooms", @its_room, "/settings"],
            do: conn |> open(house, path) |> render() |> String.replace(~r/\A<div [^>]*>/, "")
      end

      before = pages.()
      with_another_one(house, "home/The Attic/side.device", "name: Front Door\n")
      assert pages.() == before
    end

    test "invariant: there, the source of a page has neither its file nor what it is in Home Assistant",
         %{conn: conn, house: house} do
      conn = init_test_session(conn, %{"house" => name_it_first(house)})

      for report <- [%{state: "idle", attributes: %{}}, %{state: "unavailable", attributes: %{}}],
          path <- ["/rooms", @its_room] do
        TestHouse.report(house, {:state, "camera.front_door", report})
        source = conn |> get(path) |> html_response(200)
        assert source =~ "Front Door"
        refute source =~ ~r/front.door/
      end
    end

    test "failure: there, a push on it all the same does nothing", %{conn: conn, house: house} do
      page = open(conn, house, @its_room)
      render_click(page, "push", %{"room" => "home/the-attic", "tile" => @camera})
      refute_push_event(page, "camera", _which)
      refute_received {:action, _action}
    end

    test "invariant: one that its file hides is on no page, also not in the app",
         %{conn: conn, house: house} do
      with_another_one(house, "home/The Attic/side.device", "name: Side Gate\nshow: no\n")

      for browser <- ["Version/18.0 Safari/605.1.15", "Mobile/15E148 Orac (camera)"] do
        page = conn |> in_browser(browser) |> open(house, @its_room)
        assert has_element?(page, "#devices .tile")
        refute render(page) =~ "Side Gate"
      end
    end

    defp in_browser(conn, name),
      do: put_req_header(conn, "user-agent", "Mozilla/5.0 (KHTML, like Gecko) " <> name)

    defp name_it_first(house) do
      in_the_attic = %{
        "home/The Attic/front-door.device" => "type: camera\nentity: camera.front_door",
        "home/The Attic/The Attic.orac" => "Watch TV, Front Door\n..."
      }

      TestHouse.change_files(house, &Map.merge(&1, in_the_attic))
      house
    end

    # A house that has this camera in the place of that one.
    defp with_another_one(house, file, more \\ "") do
      text = "type: camera\nentity: camera.side\n" <> more
      TestHouse.change_files(house, &Map.put(&1, file, text))
      TestHouse.report(house, silent("camera.side"))
    end
  end

  # It passes the volume on to a television that the house does not know. It cannot mute that one.
  describe "a room with one Apple TV" do
    test "success: louder and quieter go to it, and there is no key between them", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.set_up_the_loft(house, "idle")

      for path <- ["/", "/devices/home/the-loft/apple-tv"] do
        page = conn |> last_used("home/the-loft") |> open(house, path)
        refute "mute" in keys(page)
        assert has_element?(page, ".rocker-name svg")
        refute has_element?(page, ".level span")

        for key <- ~w(volume_up volume_down) do
          finger(page, key)
          assert_received {:action, %{entity: "remote.loft_apple_tv", data: %{command: ^key}}}
        end
      end
    end

    test "success: while it sleeps, the room is off, and its remote has the place of each key", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.set_up_the_loft(house, "off")
      page = conn |> last_used("home/the-loft") |> open(house, "/")
      assert keys_that_work(page) == []
      assert Enum.sort(keys(page)) == Enum.sort(on_the_page(Key.remote()))
      assert has_element?(page, "#start-here", "Push an activity first.")

      push_tile(page, "home/the-loft/watch-apple-tv")
      assert_received {:action, %{entity: "remote.loft_apple_tv", data: %{command: "wakeup"}}}
    end
  end

  describe "one device" do
    # On every page of a room with a speaker, these go to that speaker.
    @volume ~w(volume_up mute volume_down)

    # By this name the style sheet gives it other colours than the remote (assets/css/app.css).
    test "invariant: the page of one device has a name of its own", %{conn: conn, test: test} do
      house = TestHouse.start(test)

      paths = [
        "/",
        "/rooms",
        "/devices",
        "/devices/home/the-den/box",
        "/devices/home/the-shed/telly"
      ]

      screens =
        for path <- paths,
            do: conn |> open(house, path) |> attributes("#screen", "data-screen") |> hd()

      assert screens == ["idle", "rooms", "devices", "device", "device"]
    end

    test "invariant: a key reaches this device alone, and the activity runs on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch Films")
      page = open(conn, house, "/devices/home/the-den/television")

      assert [_ | _] = keys = keys_that_work(page) -- @volume

      for key <- keys do
        finger(page, key)
        assert_received {:action, %{service: "remote.send_command", data: data}}
        assert data.device == "Television"
      end

      refute_received {:action, _action}
      assert [%{remote: %{name: "Watch Films", state: :on}} | _rooms] = House.rooms(house)
    end

    test "success: the page of a television has the volume of the speaker", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-den/television")
      assert page |> element(".level span") |> render() =~ "30"
      finger(page, "volume_down")
      assert_received {:action, %{entity: "media_player.the_den", data: %{volume_level: level}}}
      assert level == 0.28
    end

    # A tile that turns its thing on and off is the key for both.
    @on_and_off [:power_on, :power_off]
    @on_its_tile %{acts: @on_and_off, asks: @on_and_off, opens: []}

    test "invariant: each made-up device has all its keys on its page, with a button", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_made_up(test)

      for room <- House.rooms(house), %{panel: %{rows: [_ | _]}} = device <- room.devices do
        page = open(conn, house, "/devices/#{device.id}")
        [has, work] = for keys <- [device.has, device.keys], do: keys -- @on_its_tile[device.push]
        assert on_the_page(has) -- keys(page) == []
        assert page |> keys_that_work() |> Enum.sort() == Enum.sort(on_the_page(work))
        assert keys_without_button(page) == []
      end
    end

    test "success: the page has the whole remote, and what the device does not have is dim", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-den/player")
      assert has_element?(page, "[data-key=ok]:not([disabled])")
      assert has_element?(page, "[data-key=skip_forward]", "Skip forward")

      for key <- ~w(guide channel_up digit_1 record),
          do: assert(has_element?(page, "[data-key=#{key}][disabled]"))

      assert has_element?(page, "[data-key=volume_up]:not([disabled])")
    end

    test "success: a device without arrows has a picture on its Play, and the word on its Power",
         %{
           conn: conn,
           test: test
         } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-den/radio")
      assert keys_that_work(page) == @volume ++ ["play", "power"]
      assert has_element?(page, "[data-key=play][aria-label=Play] > svg")
      assert has_element?(page, "[data-key=power]", "Power")
      button(page, "Space")
      assert_received {:action, %{data: %{device: "Radio", command: "Play"}}}
    end

    test "invariant: the button that stands on a key does the same as a finger on it", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-den/television")

      # The one key for play and pause takes turns, and the volume moves on. So there the second press is
      # another one.
      others = ~w(play_pause volume_up volume_down)

      assert [_ | _] =
               same =
               for({key, codes} <- keys_with_buttons(page), key not in others, do: {key, codes})

      for {key, codes} <- same, code <- codes do
        finger(page, key)
        assert_received {:action, by_finger}
        button(page, code)
        assert_received {:action, ^by_finger}
      end
    end

    test "success: the page of a speaker shows its level, and changes it", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/devices/home/the-den/speaker")
      assert page |> element(".level span") |> render() =~ "30"

      button(page, "KeyL")
      assert_received {:action, %{entity: "media_player.the_den", data: %{volume_level: level}}}
      assert level == 0.28
      set_speaker(house, 28, true)
      assert page |> element(".level span") |> render() =~ "28"
      assert has_element?(page, "[data-key=mute][aria-label='Sound on']")
    end

    test "failure: the page of a television says when Home Assistant cannot turn it on", %{
      conn: conn,
      test: test
    } do
      house = start_with_a_telly_by_hand(test)
      page = open(conn, house, "/devices/home/the-shed/telly")
      assert says(page, "#nothing") == [@by_hand]
      TestHouse.telly(house, "on", @no_turn_on)
      refute has_element?(page, "#nothing")
    end

    test "success: a television with no hub has its keys while it is on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/devices/home/the-shed/telly")
      assert page |> element("#nothing") |> render() =~ ">Off, or not answering."
      assert keys(page) == []

      TestHouse.telly(house, "on")
      refute has_element?(page, "#nothing")
      button(page, "KeyM")
      assert_received {:action, %{entity: "remote.shed_telly", data: %{command: "KEY_MUTE"}}}
    end

    test "success: Tab opens the rooms, and the home page is then in the room of the device", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-attic/box")
      assert has_element?(page, ~s(#screen[data-room="home/the-attic"]))
      button(page, "Tab")
      assert_patched(page, "/rooms")
      button(page, "KeyB")
      assert_patched(page, "/")
      assert room(page) == "The Attic"
    end

    test "invariant: while an activity starts the keys are dim, and the page says why", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/devices/home/the-den/television")
      one_moment = "#list-key [aria-label='One moment']"
      refute has_element?(page, one_moment)

      :ok = House.push("home/the-den", "home/the-den/watch-tv", house)
      assert_received {:action, %{service: "remote.turn_on"}}
      assert has_element?(page, one_moment)
      assert "up" in keys(page)
      assert keys_that_work(page) == @volume
      button(page, "ArrowUp")
      refute_received {:action, _action}

      TestHouse.runs(house, "home/the-den", "Watch TV")
      refute has_element?(page, one_moment)
      assert "up" in keys_that_work(page)
    end

    test "invariant: a held key lets go, also when the page has moved on", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/home/the-den/television")
      down(page, "ArrowUp")
      assert_received {:action, %{data: %{device: "Television", command: "DirectionUp"}}}
      button(page, "KeyD")
      up(page, "ArrowUp")

      # A key that is still down sends nothing when it goes down once more.
      render_patch(page, "/devices/home/the-den/television")
      down(page, "ArrowUp")
      assert_received {:action, %{data: %{device: "Television", command: "DirectionUp"}}}
    end

    @tag :capture_log
    test "failure: a key that the device does not take says so, until the page changes", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, by_hand: true)
      page = open(conn, house, "/devices/home/the-den/television")

      press_and_refuse(page, house, "ok")
      assert has_element?(page, "#not-taken", "Television did not take that.")

      button(page, "KeyD")
      render_patch(page, "/devices/home/the-den/television")
      refute has_element?(page, "#not-taken")
    end

    # Such a key is a word, as the id of a tile is. The page has to know the two apart.
    @tag :capture_log
    test "failure: so does a key that only the file of the device has", %{conn: conn, test: test} do
      house = TestHouse.start(test, by_hand: true)

      TestHouse.change_files(house, fn files ->
        Map.update!(files, "home/The Den/box.device", &(&1 <> "\nkeys:\n  Shuffle: Random"))
      end)

      page = open(conn, house, "/devices/home/the-den/box")
      press_and_refuse(page, house, "Shuffle")
      assert has_element?(page, "#not-taken", "Box did not take that.")
    end

    test "failure: a device that is silent, or whose room is, says so", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      page = open(conn, house, "/devices/home/the-den/speaker")
      before = keys(page)

      for entity <- ["media_player.the_den", "remote.the_den"] do
        TestHouse.report(house, silent(entity))
        assert has_element?(page, "#away", "Not answering.")
        assert keys(page) == before
        assert keys_that_work(page) == []
      end

      button(page, "KeyD")
      assert_patched(page, "/devices/home/the-den")
    end

    # Mostly it is back after some seconds. So no finger may find another key at the place of the old one.
    test "invariant: the keys of a device stay where they are while it is away", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/devices/home/the-den/box")
      before = keys(page)
      TestHouse.report(house, silent("remote.the_den"))
      assert keys(page) == before
      assert keys_that_work(page) == []
      TestHouse.runs(house, "home/the-den", "Watch TV")
      refute has_element?(page, "#away")
      assert "ok" in keys_that_work(page)
    end

    test "failure: a device or a room that does not exist gives the devices of the room of the remote",
         %{
           conn: conn,
           test: test
         } do
      house = TestHouse.start(test)

      for path <- ["/devices/home/the-den/toaster", "/devices/home/the-moon"] do
        conn = init_test_session(conn, %{"house" => house})
        assert {:error, {:live_redirect, %{to: "/devices"}}} = live(conn, path)
      end
    end
  end

  describe "the language of the names" do
    setup %{conn: conn, test: test} do
      house = TestHouse.start_with_the_barn(test)
      %{house: house, open: &open(conn, house, &1)}
    end

    test "success: each name has the one of the home, and a word of Orac has none", %{
      house: house,
      open: open
    } do
      speaks(house, "de")
      page = open.("/devices/home/the-barn")
      assert has_element?(page, "#list-key[lang=de]", "The Barn")
      assert open.("/chat") |> has_element?("#list-key[lang=de]", "The Den")
      html = render(page)
      assert "Reading Lamp" in texts(html, "button[lang=de] .tile-text")
      assert texts(html, "button:not([lang]) .tile-text") == ["Lights"]
    end

    test "success: a page that is open hears of it", %{house: house, open: open} do
      page = open.("/rooms")
      refute has_element?(page, "[lang]")
      speaks(house, "de")
      assert has_element?(page, room_key("home/the-den", "[lang=de]"), "The Den")
    end

    test "invariant: in an English home, no page says anything of it", %{house: house, open: open} do
      speaks(house, "en-GB")

      for path <- ["/", "/rooms", "/devices/home/the-barn", "/settings", "/info", "/chat"],
          do: refute(path |> open.() |> has_element?("[lang]"))
    end

    # Home Assistant says it when Orac asks for its settings.
    defp speaks(house, language),
      do: TestHouse.report(house, {:region, %{country: nil, time_zone: nil, language: language}})
  end

  describe "the way from page to page" do
    for {from, tab, button, to} <- [
          {"/", "#page-rooms", "Tab", "/rooms"},
          {"/", "#page-devices", "KeyD", "/devices/home/the-den"},
          {"/rooms", "#page-home", "KeyB", "/"},
          {"/rooms", "#page-devices", "KeyD", "/devices/home/the-den"},
          {"/devices/home/the-den", "#page-home", "KeyB", "/"},
          {"/devices/home/the-den", "#page-rooms", "Tab", "/rooms"}
        ] do
      test "success: one push goes from #{from} to #{to}, by touch and by a button", %{
        conn: conn,
        test: test
      } do
        page = watch_tv(conn, test, unquote(from))
        assert has_element?(page, unquote(tab) <> "[data-codes~=" <> unquote(button) <> "]")
        page |> element(unquote(tab)) |> render_click()
        assert_patched(page, unquote(to))
        assert has_element?(page, unquote(tab) <> "[aria-current=page]")

        page = open(conn, test, unquote(from))
        button(page, unquote(button))
        assert_patched(page, unquote(to))
        refute_received {:action, _action}
      end
    end
  end

  describe "the room that this screen used last" do
    test "success: the home page opens in it, from the first picture on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")

      picture =
        conn
        |> init_test_session(%{"house" => house})
        |> put_req_cookie("room", "home%2Fthe-attic")
        |> get("/")
        |> html_response(200)

      assert picture =~ dom_id("home/the-attic/watch-tv")
      refute picture =~ dom_id("home/the-den/watch-tv")
      assert conn |> last_used("home/the-attic") |> open(house, "/") |> room() == "The Attic"
    end

    test "success: a screen that used no room opens where something runs", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-attic", "Watch TV")
      assert conn |> open(house, "/") |> room() == "The Attic"
    end

    # Something always runs there, eg because a Roku never sleeps.
    test "success: a room with no Off is not where such a screen opens", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.set_up_the_cellar(house)

      assert "ok" in (conn
                      |> last_used("home/the-cellar")
                      |> open(house, "/")
                      |> keys_that_work())

      assert conn |> open(house, "/") |> room() == "The Den"
    end

    test "success: the page tells the browser which room it is", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/")
      assert has_element?(page, ~s(#screen[data-room="home/the-den"]))
      button(page, "Tab")
      button(page, "Digit2")
      assert has_element?(page, ~s(#screen[data-room="home/the-attic"]))
    end

    test "failure: a room that is gone gives the first one", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      assert conn |> last_used("home/the-moon") |> open(house, "/") |> room() == "The Den"
    end

    test "failure: so does a cookie that nobody can read", %{conn: conn, test: test} do
      conn = init_test_session(conn, %{"house" => TestHouse.start(test)})

      for broken <- ["home%2", "%ff%fe", ""] do
        picture = conn |> put_req_cookie("room", broken) |> get("/") |> html_response(200)
        assert picture =~ dom_id("home/the-den/watch-tv")
      end
    end
  end

  describe "the settings, with the rooms that this screen shows" do
    test "success: the cog opens them. Each room has a switch, and an empty one says so", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/rooms")
      page |> element("#page-settings") |> render_click()
      assert_patched(page, "/settings")

      assert for(room <- ~w(den attic shed cellar loft), do: setting("home/the-" <> room)) ==
               attributes(page, "#settings [role=switch][aria-checked=true]", "id")

      assert texts(page, "#settings [role=switch]:has(.says) .tile-text") ==
               ["The Cellar", "The Loft"]
    end

    test "success: one push hides a room on this screen alone, and the next one shows it again",
         %{
           conn: conn,
           test: test
         } do
      house = TestHouse.start(test)
      [another, page] = for path <- ["/rooms", "/settings"], do: open(conn, house, path)

      for {row_of_the_attic, checked, the_second} <- [
            {false, "false", "home/the-shed"},
            {true, "true", "home/the-attic"}
          ] do
        page |> element(~s([id="#{setting("home/the-attic")}"])) |> render_click()

        assert has_element?(
                 page,
                 ~s([id="#{setting("home/the-attic")}"][aria-checked=#{checked}])
               )

        page |> element("#page-rooms") |> render_click()
        assert has_element?(page, row("home/the-attic")) == row_of_the_attic

        # So the numbers have no gap.
        assert has_element?(page, room_key(the_second, "[data-codes=Digit2]"))
        page |> element("#page-settings") |> render_click()
      end

      assert has_element?(another, row("home/the-attic"))
    end

    test "success: S opens them, the arrows and A show and hide a room, and Tab goes back", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/rooms")
      button(page, "KeyS")
      assert_patched(page, "/settings")
      assert ring(page) == [setting("home/the-den")]
      for code <- ["ArrowDown", "KeyA"], do: button(page, code)
      assert ring(page) == [setting("home/the-shed")]
      button(page, "Tab")
      assert_patched(page, "/rooms")
      refute has_element?(page, row("home/the-shed"))
      assert has_element?(page, row("home/the-attic"))
    end

    # The browser takes them from there (assets/js/kept_rooms.js).
    test "success: the page tells the browser what to keep, and the browser brings it back", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/settings")
      page |> element(~s([id="#{setting("home/the-attic")}"])) |> render_click()
      assert [kept] = attributes(page, "#settings", "data-hidden")

      answer =
        conn
        |> init_test_session(%{"house" => house})
        |> put_req_cookie("hidden", kept)
        |> get("/rooms")

      # Safari forgets a cookie of a script after a week, and none of the app.
      assert %{value: ^kept, max_age: age, http_only: false} = answer.resp_cookies["hidden"]
      assert age > 7 * 24 * 60 * 60

      # The first picture, and then the page.
      refute html_response(answer, 200) =~ "The Attic"
      page = conn |> put_connect_params(%{"hidden" => kept}) |> open(house, "/rooms")
      refute has_element?(page, room_key("home/the-attic"))
    end

    test "success: a browser that hides nothing gets no cookie for that", %{
      conn: conn,
      test: test
    } do
      conn = conn |> init_test_session(%{"house" => TestHouse.start(test)}) |> get("/rooms")
      assert html_response(conn, 200) =~ "The Attic"
      refute Map.has_key?(conn.resp_cookies, "hidden")
    end

    test "success: the remote leaves a room that a person hides, and keeps the last one", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/settings")
      assert has_element?(page, ~s(#screen[data-room="home/the-den"]))

      # With no other room left, there is still a remote.
      for {hide, remote} <- [
            {"home/the-den", "home/the-attic"},
            {"home/the-attic", "home/the-den"}
          ] do
        page |> element(~s([id="#{setting(hide)}"])) |> render_click()
        assert has_element?(page, ~s(#screen[data-room="#{remote}"]))
      end
    end

    test "success: a screen that used no room yet begins in one that it shows", %{
      conn: conn,
      test: test
    } do
      hidden = put_connect_params(conn, %{"hidden" => HiddenRooms.write(["home/the-den"])})
      assert hidden |> open(TestHouse.start(test), "/") |> room() == "The Attic"
    end

    defp setting(room_id), do: room_id |> HiddenRooms.place() |> Tiles.dom_id()
  end

  describe "the settings, with the order of the rooms" do
    @moved ["home/the-shed", "home/the-den", "home/the-attic", "home/the-cellar", "home/the-loft"]

    # What the browser says when a finger lets go (assets/js/room_order.js).
    defp drop(page, room_id, there),
      do:
        page |> element("#own-rooms") |> render_hook("drop_room", %{room: room_id, there: there})

    defp handle(room_id, rest \\ ""), do: ~s([id="move-#{room_id}"]) <> rest
    defp settings(page), do: attributes(page, "#own-rooms > *", "data-place")
    defp click(page, selector), do: page |> element(selector) |> render_click()

    test "success: a finger drags a room to another place, and the page of the rooms follows", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/settings")
      drop(page, "home/the-shed", "home/the-den")
      assert settings(page) == @moved

      click(page, "#page-rooms")

      assert attributes(page, "#rooms > .row", "id") ==
               Enum.map(Enum.take(@moved, 3), &"room-#{&1}")

      # The number of a room is its place on the page.
      assert has_element?(page, room_key("home/the-shed", "[data-codes=Digit1]"))
      button(page, "Digit2")
      assert room(page) == "The Den"
    end

    test "success: an empty room that a person has moved up has a row, and the last ones are small names",
         %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/settings")
      drop(page, "home/the-loft", "home/the-attic")
      click(page, "#page-rooms")
      assert has_element?(page, row("home/the-loft", room_key("home/the-loft")))
      assert attributes(page, "#empty-rooms > *", "id") == ["remote-home/the-cellar"]
    end

    test "success: the browser keeps the order for the next page, and for a change in the house",
         %{
           conn: conn,
           test: test
         } do
      house = TestHouse.start(test)
      page = open(conn, house, "/settings")
      drop(page, "home/the-shed", "home/the-den")
      assert [kept] = attributes(page, "#settings", "data-room-order")

      # The first picture, and then the page.
      answer =
        conn
        |> init_test_session(%{"house" => house})
        |> put_req_cookie("room_order", kept)
        |> get("/settings")

      assert %{value: ^kept, http_only: false} = answer.resp_cookies["room_order"]
      assert answer |> html_response(200) |> settings() == @moved

      page = conn |> put_connect_params(%{"room_order" => kept}) |> open(house, "/settings")
      assert settings(page) == @moved
      TestHouse.runs(house, "home/the-den", "Watch TV")
      assert settings(page) == @moved
    end

    test "success: a screen that used no room yet begins in the first one of its order", %{
      conn: conn,
      test: test
    } do
      order = HiddenRooms.write(["home/the-attic", "home/the-den"])
      conn = put_connect_params(conn, %{"room_order" => order})
      assert conn |> open(TestHouse.start(test), "/") |> room() == "The Attic"
    end

    test "success: a push on the handle opens a card, whose keys move the room until Done", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/settings")
      click(page, handle("home/the-attic"))
      assert has_element?(page, "#move-what", "The Attic")
      assert has_element?(page, handle("home/the-attic", "[aria-pressed=true]"))
      assert has_element?(page, "#move [role=status]", "2 of 5")

      click(page, "#move-up")
      assert ["home/the-attic", "home/the-den" | _others] = settings(page)
      assert has_element?(page, "#move-up:disabled")
      for _twice <- 1..2, do: click(page, "#move-down")
      assert ["home/the-den", "home/the-shed", "home/the-attic" | _others] = settings(page)

      click(page, "#move-done")
      refute has_element?(page, "#move")
      assert has_element?(page, handle("home/the-attic", "[aria-pressed=false]"))
    end

    # The page has two columns on the handheld.
    test "success: X takes the room that has the ring, the arrows move it, and A puts it down", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/settings")
      for code <- ["ArrowRight", "KeyX", "ArrowDown"], do: button(page, code)

      assert ["home/the-den", "home/the-shed", "home/the-cellar", "home/the-attic" | _] =
               settings(page)

      button(page, "ArrowLeft")
      assert ["home/the-den", "home/the-shed", "home/the-attic" | _] = settings(page)
      assert ring(page) == [setting("home/the-attic")]

      button(page, "KeyA")
      refute has_element?(page, "#move")
      button(page, "ArrowUp")
      assert ring(page) == [setting("home/the-den")]
      assert ["home/the-den", "home/the-shed", "home/the-attic" | _] = settings(page)
    end

    test "success: B puts the room down too, and any other push of a finger takes the card away",
         %{
           conn: conn,
           test: test
         } do
      page = open(conn, TestHouse.start(test), "/settings")

      for away <- [
            fn -> button(page, "KeyB") end,
            fn -> click(page, handle("home/the-den")) end,
            fn -> click(page, ~s([id="#{setting("home/the-shed")}"])) end,
            fn -> drop(page, "home/the-shed", "home/the-den") end
          ] do
        click(page, handle("home/the-den"))
        assert has_element?(page, "#move")
        away.()
        refute has_element?(page, "#move")
        assert has_element?(page, "#own-rooms")
      end
    end

    test "success: the card goes when somebody takes the room out of the house", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/settings")
      click(page, handle("home/the-shed"))
      TestHouse.change_files(house, &Map.delete(&1, "home/The Shed/telly.device"))
      refute "home/the-shed" in settings(page)
      refute has_element?(page, "#move")
    end

    test "failure: a room that is gone by now moves nothing", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/settings")
      before = settings(page)
      drop(page, "home/the-moon", "home/the-den")

      assert render_hook(element(page, "#own-rooms"), "take_room", %{room: "home/the-moon"}) =~
               "The Den"

      refute has_element?(page, "#move")
      assert settings(page) == before
      assert attributes(page, "#settings", "data-room-order") == [""]
    end
  end

  describe "the page Info" do
    @hash "5657b3b9d0c1e2f3a4b5c6d7e8f90a1b2c3d4e5f"

    defp built_from(conn, commit), do: init_test_session(conn, %{"commit" => commit})
    defp info_key(rest \\ ""), do: "#" <> Tiles.dom_id(Ring.info()) <> rest

    test "success: the settings lead each person to it, and it says which Orac runs", %{
      conn: conn,
      test: test
    } do
      page = conn |> built_from(@hash) |> open(TestHouse.start(test), "/settings")
      page |> element(info_key(), "Info") |> render_click()
      assert_patched(page, "/info")
      assert page_title(page) == "Info"
      assert texts(page, "#info dt") == ["Version", "Commit"]
      assert texts(page, "#info dd") == [Orac.Build.version(), "5657b3b"]

      page |> element("#to-settings") |> render_click()
      assert_patched(page, "/settings")
    end

    test "success: an Orac that does not know its commit says only its version", %{
      conn: conn,
      test: test
    } do
      page = conn |> built_from(nil) |> open(TestHouse.start(test), "/info")
      assert texts(page, "#info dt") == ["Version"]
      assert texts(page, "#info dd") == [Orac.Build.version()]
    end

    test "success: the arrows go below the last room to it, A opens it, and S goes back", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/settings")
      for _row <- 1..3, do: button(page, "ArrowDown")
      assert has_element?(page, info_key("[data-ring]"))
      button(page, "KeyA")
      assert_patched(page, "/info")
      button(page, "KeyS")
      assert_patched(page, "/settings")
    end

    # Info is no place for a room.
    test "success: a room that the arrows move stays above it", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/settings")
      page |> element(~s([id="move-home/the-loft"])) |> render_click()
      before = attributes(page, "#own-rooms > *", "data-place")
      button(page, "ArrowDown")
      assert attributes(page, "#own-rooms > *", "data-place") == before
      assert has_element?(page, "#move")
    end
  end

  describe "when somebody changes the files of the house" do
    test "success: an open page shows a new room, and an activity runs on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/rooms")
      roku = "type: roku\nentity: media_player.porch_roku"
      TestHouse.change_files(house, &Map.put(&1, "home/The Porch/roku.device", roku))
      assert has_element?(page, room_key("home/the-porch"))
      page |> element(room_key("home/the-den")) |> render_click()
      assert "channel_up" in keys_that_work(page)
    end

    test "success: the remote of a room that is gone shows another room, one where something runs",
         %{
           conn: conn,
           test: test
         } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      TestHouse.set_up_the_loft(house, "idle")
      page = conn |> last_used("home/the-den") |> open(house, "/")
      down(page, "ArrowRight")
      TestHouse.change_files(house, &without(&1, "home/The Den/"))
      assert room(page) == "The Loft"
      up(page, "ArrowRight")
      assert has_element?(page, ~s(#screen[data-room="home/the-loft"]))
    end

    test "success: the page of a device or of a room that is gone gives the devices that are left",
         %{
           conn: conn,
           test: test
         } do
      house = TestHouse.start(test)

      for {path, gone, left} <- [
            {"/devices/home/the-den/box", "home/The Den/box.device", "/devices/home/the-den"},
            {"/devices/home/the-den/box", "home/The Den/", "/devices/home/the-attic"},
            {"/devices/home/the-den", "home/The Den/", "/devices/home/the-attic"}
          ] do
        TestHouse.change_files(house, & &1)
        page = open(conn, house, path)
        TestHouse.change_files(house, &without(&1, gone))
        assert_patch(page, left)
        assert has_element?(page, "#devices")
        refute has_element?(page, tile("home/the-den/box"))
      end
    end

    @tag :tmp_dir
    test "failure: a house with no room says so on each page, until the first room is there", %{
      conn: conn,
      test: test,
      tmp_dir: tmp
    } do
      files = TestFiles.start(tmp)
      TestFiles.hear(files, [], [])
      conn = init_test_session(conn, %{"files" => files})
      house = TestHouse.start(test)
      TestHouse.change_files(house, fn _files -> %{} end)
      pages = for path <- ["/", "/rooms", "/devices"], do: open(conn, house, path)
      [home, rooms, _devices] = pages

      for page <- pages,
          do: assert(page |> element("#nothing") |> render() =~ ">Orac is not set up yet.")

      refute has_element?(home, "#panel")
      for page <- pages, code <- ["KeyA", "ArrowRight", "Digit1"], do: button(page, code)

      TestHouse.change_files(house, & &1)
      for page <- [home, rooms], do: assert(has_element?(page, tile("home/the-den/watch-tv")))
      refute_received {:action, _action}
    end

    defp without(files, start),
      do: Map.reject(files, fn {path, _text} -> String.starts_with?(path, start) end)
  end

  describe "what others do" do
    test "success: the remote follows the activity that another remote starts and ends", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/")
      assert "channel_up" in keys_that_work(page)

      TestHouse.runs(house, "home/the-den", "Watch Films")
      assert has_element?(page, tile("home/the-den/watch-films", "[data-state=on]"))
      refute "channel_up" in keys_that_work(page)

      TestHouse.runs(house, "home/the-den", "PowerOff")
      assert keys_that_work(page) == []
    end

    test "failure: an activity that does not start says so, and A tries it again", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, timing: [tile_answer: 1])
      :ok = House.subscribe(house)
      page = open(conn, house, "/")
      push_tile(page, "home/the-den/watch-films")
      assert_received {:action, %{data: %{activity: "Watch Films"}}}

      assert_receive {:rooms, [%{tiles: [_watch_tv, %{state: :failed} | _others]} | _rooms]}
      # When the house answers this call, every page has heard it too.
      _rooms = House.rooms(house)
      assert keys_that_work(page) == []
      assert ring(page) == [dom_id("home/the-den/watch-films")]

      button(page, "KeyA")
      assert_received {:action, %{data: %{activity: "Watch Films"}}}
    end

    # A house can have some hundred devices. If each change brought all their tiles again, a phone would have much to draw.
    for {path, tiles} <- [
          {"/devices/home/the-barn", ["the-barn/lights", "the-barn/christmas-tree"]},
          {"/rooms", ["the-barn/lights"]}
        ] do
      test "invariant: when one lamp goes on, the page #{path} sends only the tiles that change",
           %{conn: conn, test: test} do
        house = TestHouse.start_with_the_barn(test)
        page = open(conn, house, unquote(path))
        lamp_goes_on = fn -> TestHouse.switched(house, "switch.barn_christmas_tree", "on") end
        assert sent_tiles(page, lamp_goes_on) == Enum.map(unquote(tiles), &dom_id("home/#{&1}"))
      end
    end

    # On a screen with buttons, the ring goes on with each push.
    for path <- ["/devices/home/the-barn", "/rooms"] do
      test "invariant: when the ring goes to another tile, the page #{path} sends only these two",
           %{conn: conn, test: test} do
        page = open(conn, TestHouse.start_with_the_barn(test), unquote(path))
        before = attributes(page, "[data-ring]", "id")
        sent = sent_tiles(page, fn -> down(page, "ArrowDown") end)
        assert Enum.sort(sent) == Enum.sort(before ++ attributes(page, "[data-ring]", "id"))
      end
    end

    # The tiles in what the page sends to the browser because of this change, as news or as the answer to a push.
    defp sent_tiles(page, change) do
      {_ref, _topic, browser} = page.proxy
      :erlang.trace(browser, true, [:receive])
      change.()

      assert_receive {:trace, ^browser, :receive, %kind{payload: sent}}
                     when kind in [Message, Reply]

      text = inspect(sent, limit: :infinity, printable_limit: :infinity)
      ~r/id=\\"(tile-[^"\\]+)/ |> Regex.scan(text, capture: :all_but_first) |> Enum.concat()
    end
  end

  describe "a room that is not ready" do
    test "success: the list has its name, and nothing to push beside it", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/rooms")
      assert has_element?(page, "#empty-rooms " <> room_key("home/the-cellar"), "The Cellar")
      refute has_element?(page, row("home/the-cellar"))
    end

    test "success: its own page says so too, and the way to the other rooms works", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/rooms")
      page |> element(room_key("home/the-cellar")) |> render_click()
      assert_patched(page, "/devices/home/the-cellar")
      assert says(page, "#nothing") == ["The Cellar has no devices yet."]
      refute has_element?(page, "#devices")
      button(page, "KeyA")
      button(page, "ArrowRight")
      button(page, "Tab")
      assert_patched(page, "/rooms")
      assert ring(page) == [dom_id("home/the-den/watch-tv")]
      refute_received {:action, _action}
    end

    test "success: a room can have devices before it has an activity", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/rooms")
      assert page |> element(row("home/the-shed")) |> render() =~ "No activities yet"
      button(page, "Digit3")
      assert_patched(page, "/devices/home/the-shed")
      assert ring(page) == [dom_id("home/the-shed/telly")]
    end

    test "failure: a room that lost its last activity is not the room of the remote", %{
      conn: conn,
      test: test
    } do
      page = conn |> last_used("home/the-shed") |> open(TestHouse.start(test), "/")
      assert room(page) == "The Den"
    end

    test "failure: a remote that does not answer does not say where to start", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.report(house, silent("remote.the_den"))
      page = open(conn, house, "/")
      assert has_element?(page, "#away", "The Den is not answering.")
      refute has_element?(page, "#start-here")
    end

    # Such a house begins with one lamp or one television.
    test "success: a house with nothing to watch begins with the rooms, and has no remote", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/")
      only_the_shed = &Map.filter(&1, fn {path, _text} -> path =~ "The Shed" end)
      TestHouse.change_files(house, only_the_shed)
      assert_patch(page, "/rooms")

      page = open(conn, house, "/rooms")
      assert attributes(page, "#pages button", "id") == ["page-rooms", "page-devices"]
      assert attributes(page, ".room-key[aria-current]", "id") == []
      button(page, "KeyD")
      assert ring(page) == [dom_id("home/the-shed/telly")]
      button(page, "KeyB")
      assert_patched(page, "/rooms")

      conn = init_test_session(conn, %{"house" => house})
      assert {:error, {:live_redirect, %{to: "/rooms"}}} = live(conn, "/")
    end

    test "success: when somebody sets it up, an open page shows what it has", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/rooms")
      TestHouse.set_up_the_cellar(house)
      assert has_element?(page, row("home/the-cellar", tile("home/the-cellar/watch-roku")))
      button(page, "Digit4")
      assert "ok" in keys_that_work(page)
    end
  end

  describe "no answer" do
    @no_link ["Reconnecting…", "The connection is down."]

    test "failure: the page says so, and comes back by itself", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/")

      TestHouse.report(house, :down)
      assert says(page, "#nothing") == @no_link
      refute has_element?(page, "#panel")

      TestHouse.report(house, :up)
      assert has_element?(page, "#panel")
    end

    # The browser shows each line at its time (`.in-turn` in assets/css/app.css).
    test "success: a short gap is over before the page says a word" do
      css = File.read!("assets/css/app.css")
      assert css =~ "--until-reconnecting: 300ms;"

      first_line = ~r/\.in-turn \{.*?:first-child:not\(:last-child\) \{([^}]*)\}/s
      assert [_all, rule] = Regex.run(first_line, css)
      assert rule =~ "not-shown var(--until-reconnecting),"
    end

    test "failure: a page that loses the app says first that it is coming back", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/")
      assert says(page, "#lost") == @no_link

      # The words are always in the page. Only these two commands of the browser show them and hide them again.
      comes_and_goes = ~s([phx-disconnected*="remove_attr"][phx-connected*="set_attr"])
      assert has_element?(page, "#lost[hidden]" <> comes_and_goes)
    end

    # Else a person who cannot see the page pushes keys that do nothing, and nothing says why. A short gap is no alert.
    test "failure: a screen reader says that the connection is down", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/")
      assert has_element?(page, "#lost [role=alert]", ~r/^\s*The connection is down\.\s*$/)
    end

    # The native app then looks for the house, eg at a new address (native/apple).
    test "success: a page tells the app which house it is of, and when it has lost Orac", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/")
      assert has_element?(page, ~s(#lost[phx-disconnected*="lost"][phx-connected*="ready"]))

      [house] =
        conn
        |> get("/")
        |> html_response(200)
        |> attributes("meta[name=house]", "content")

      assert Jason.decode!(house, keys: :atoms!) == ThisHouse.about()
    end

    # Only the native app shows it, to a person who has two houses (`.can-houses` in assets/css/app.css).
    test "success: the page of the rooms has the name of the house from its files", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.change_files(house, &Map.put(&1, "home/home.location", "name: Our House"))
      page = open(conn, house, "/rooms")
      assert texts(page, "#to-houses") == ["Our House"]
    end

    test "failure: when only one room is silent, each page names it, and the other works", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.report(house, silent("remote.the_den"))

      page = open(conn, house, "/")
      assert has_element?(page, "#away", "The Den is not answering.")
      button(page, "Tab")
      assert has_element?(page, tile("home/the-den/watch-tv", "[data-state=no_answer]"))
      push_tile(page, "home/the-attic/watch-tv")
      assert_received {:action, %{entity: "remote.the_attic", data: %{activity: "Watch TV"}}}
    end

    # Mostly it is back after some seconds. So no finger may find another key at the place of the old one.
    test "invariant: a remote keeps its tiles and its keys while its room is away", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      page = open(conn, house, "/")
      before = {keys(page), attributes(page, "#tiles .tile", "id")}
      TestHouse.report(house, silent("remote.the_den"))
      assert {keys(page), attributes(page, "#tiles .tile", "id")} == before
      assert keys_that_work(page) == []
      TestHouse.runs(house, "home/the-den", "Watch TV")
      refute has_element?(page, "#away")
      assert "ok" in keys_that_work(page)
    end

    # The television still answers, and so the keys for its sound still work.
    test "invariant: it also keeps them while only its player is away", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      roku = %{"home/The Shed/roku.device" => "type: roku\nentity: media_player.shed_roku"}
      TestHouse.change_files(house, &Map.merge(&1, roku))
      TestHouse.telly(house, "on")
      idle = %{state: "idle", attributes: %{}}
      both = ["remote.shed_roku", "media_player.shed_roku"]
      for entity <- both, do: TestHouse.report(house, {:state, entity, idle})
      page = open(conn, house, "/rooms")
      page |> element(room_key("home/the-shed")) |> render_click()
      before = {keys(page), attributes(page, "#tiles .tile", "id")}
      for entity <- both, do: TestHouse.report(house, silent(entity))
      assert {keys(page), attributes(page, "#tiles .tile", "id")} == before
      assert keys_that_work(page) == ["volume_up", "mute", "volume_down"]
      assert has_element?(page, "#away-now[hidden]", "Roku is not answering.")
      assert has_element?(page, tile("home/the-shed/watch-roku", "[data-state=no_answer]"))
    end

    test "failure: a push on the tile of a silent room opens its remote, and that says what is away",
         %{conn: conn, test: test} do
      house = TestHouse.start(test)
      TestHouse.set_up_the_cellar(house)

      for entity <- ["remote.cellar_roku", "media_player.cellar_roku"],
          do: TestHouse.report(house, silent(entity))

      page = open(conn, house, "/rooms")
      push_tile(page, "home/the-cellar/watch-roku")
      assert_patched(page, "/")
      assert room(page) == "The Cellar"
      assert has_element?(page, "#away", "Roku is not answering.")
      refute_received {:action, _action}
    end

    # Such a TV needs an automation of a person in Home Assistant.
    test "failure: the card says when Home Assistant cannot turn on the TV of the room", %{
      conn: conn,
      test: test
    } do
      house = start_with_a_telly_by_hand(test)
      page = conn |> last_used("home/the-shed") |> open(house, "/")
      assert has_element?(page, "#away[role=alert]", @by_hand)
      assert has_element?(page, tile("home/the-shed/watch-telly", ".dim .sr-only"), @by_hand)
      TestHouse.telly(house, "on", @no_turn_on)
      refute has_element?(page, "#away")
    end

    test "failure: while something else can start, that card comes after a push on the tile", %{
      conn: conn,
      test: test
    } do
      lamp = %{
        "home/The Shed/lamp.device" => "type: light\nentity: light.shed_lamp",
        "home/The Shed/activities/read.activity" => "start:\n  - lamp: On"
      }

      house = start_with_a_telly_by_hand(test, lamp)
      TestHouse.switched(house, "light.shed_lamp", "off")
      page = conn |> last_used("home/the-shed") |> open(house, "/")
      refute has_element?(page, "#away")
      push_tile(page, "home/the-shed/watch-telly")
      assert_push_event(page, "card", %{id: card})
      assert has_element?(page, ~s([id="#{card}"][hidden]), @by_hand)

      rooms = open(conn, house, "/rooms")
      push_tile(rooms, "home/the-shed/watch-telly")
      assert_patched(rooms, "/")
      assert room(rooms) == "The Shed"
      assert_push_event(rooms, "card", %{id: ^card})
      assert has_element?(rooms, ~s([id="#{card}"][hidden]), @by_hand)
      refute_received {:action, _action}
    end

    # The Apple TV wakes, and the television does not come on with it.
    @tag :capture_log
    test "failure: that card comes too when the television stayed off after a push", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, timing: [room_answer: 1])

      telly = %{
        "home/The Loft/telly.device" => "type: samsung-tv\nentity: media_player.loft_telly"
      }

      TestHouse.change_files(house, &Map.merge(&1, telly))
      TestHouse.set_up_the_loft(house, "off")

      TestHouse.report(
        house,
        {:state, "media_player.loft_telly", %{state: "off", attributes: @no_turn_on}}
      )

      page = conn |> last_used("home/the-loft") |> open(house, "/")
      push_tile(page, "home/the-loft/watch-apple-tv")
      TestHouse.set_up_the_loft(house, "idle")
      assert_push_event(page, "card", %{id: card})
      assert has_element?(page, ~s([id="#{card}"][hidden]), @by_hand)

      cross =
        tile("home/the-loft/watch-apple-tv", ~s([data-state=failed] [aria-label="#{@by_hand}"]))

      assert has_element?(page, cross)
    end

    test "failure: on a silent remote, a push on a tile or on a button points to what is away", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      TestHouse.report(house, silent("remote.the_den"))
      page = open(conn, house, "/")
      push_tile(page, "home/the-den/watch-tv")
      assert_push_event(page, "point", %{})
      button(page, "KeyA")
      assert_push_event(page, "point", %{})
      assert has_element?(page, tile("home/the-den/watch-tv", "[data-state=no_answer]"))
      refute_received {:action, _action}
    end

    test "failure: the buttons of the tiles do nothing while no room answers", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.report(house, :down)
      page = open(conn, house, "/rooms")
      assert says(page, "#nothing") == @no_link
      button(page, "ArrowDown")
      button(page, "KeyA")
      refute_received {:action, _action}
    end

    test "failure: while Home Assistant is away, a room without kit does not say what it has", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.report(house, :down)

      for path <- ["/", "/rooms", "/devices/home/the-cellar"],
          do: assert(conn |> open(house, path) |> says("#nothing") == @no_link)
    end

    # Else a person whose hub is off looks for the mistake in the network.
    test "failure: while Home Assistant answers, each room speaks for itself, also if no kit does",
         %{
           conn: conn,
           test: test
         } do
      house = TestHouse.start(test)

      for kit <-
            ~w(remote.the_den media_player.the_den remote.the_attic media_player.shed_telly),
          do: TestHouse.report(house, silent(kit))

      page = open(conn, house, "/rooms")
      refute has_element?(page, "#nothing")

      for tile <- ["home/the-den/watch-tv", "home/the-attic/watch-tv"],
          do: assert(has_element?(page, tile(tile, "[data-state=no_answer]")))

      page = open(conn, house, "/devices/home/the-shed")
      assert has_element?(page, tile("home/the-shed/telly"), "Not answering")

      page = open(conn, house, "/devices/home/the-cellar")
      assert says(page, "#nothing") == ["The Cellar has no devices yet."]

      page = open(conn, house, "/")
      assert has_element?(page, "#away", "The Den is not answering.")
    end

    test "failure: a speaker that is silent leaves the volume dim, without a level", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "home/the-den", "Watch TV")
      TestHouse.report(house, silent("media_player.the_den"))

      page = open(conn, house, "/")
      refute has_element?(page, ".level span")
      assert has_element?(page, "[data-key=volume_up][disabled]")
      assert has_element?(page, "[data-key=mute][disabled]")
      assert has_element?(page, "[data-key=ok]:not([disabled])")
    end
  end

  defp open(conn, house, path) do
    {:ok, page, _html} = conn |> init_test_session(%{"house" => house}) |> live(path)
    page
  end

  # As the browser says it, when its page connects.
  defp last_used(conn, room_id), do: put_connect_params(conn, %{"last_room" => room_id})

  defp watch_tv(conn, test, path \\ "/"), do: watch(conn, test, "Watch TV", path)

  defp watch(conn, test, activity, path \\ "/") do
    house = TestHouse.start(test)
    TestHouse.runs(house, "home/the-den", activity)
    open(conn, house, path)
  end

  # What Home Assistant says about something that does not answer.
  defp silent(entity), do: {:state, entity, %{state: "unavailable", attributes: %{}}}

  # The television of the Shed is off, and Home Assistant cannot turn it on.
  defp start_with_a_telly_by_hand(test, files \\ %{}) do
    house = TestHouse.start(test)
    telly = %{"home/The Shed/telly.device" => "type: samsung-tv\nentity: media_player.shed_telly"}
    TestHouse.change_files(house, &(&1 |> Map.merge(telly) |> Map.merge(files)))
    TestHouse.telly(house, "off", @no_turn_on)
    house
  end

  defp room(page), do: text(page, "#room-name")

  # The words on the tiles of the devices.
  defp names(page), do: texts(page, "#devices .tile-text")

  defp push_tile(page, id), do: page |> element(tile(id)) |> render_click()

  defp down(page, code), do: render_hook(page, "button_down", %{"code" => code})
  defp up(page, code), do: render_hook(page, "button_up", %{"code" => code})

  defp button(page, code) do
    down(page, code)
    up(page, code)
  end

  # The entities that went on, or off, since the last time that the test asked. Nothing else may have gone out in that time.
  defp turned(on_or_off) do
    sent = HouseCase.sent()
    assert Enum.reject(sent, &String.ends_with?(&1.service, "." <> on_or_off)) == []
    sent |> Enum.map(& &1.entity) |> Enum.sort()
  end

  defp press_and_refuse(page, house, key) do
    render_hook(page, "press", %{"key" => key})
    assert_receive {:action, action}
    TestHouse.refuse(house, action)
    render_hook(page, "release", %{"key" => key})
  end

  # As the page sends them, with its times for the log.
  defp finger(page, key) do
    render_hook(page, "press", %{"key" => key, "late" => 3})
    render_hook(page, "release", %{"key" => key, "held" => 80})
  end

  # The names that a page has for these keys. A key for both Play and Pause takes the place of the two.
  defp on_the_page(keys) do
    keys = if :play_pause in keys, do: keys -- [:play, :pause], else: keys
    Enum.map(keys, &to_string/1)
  end

  defp keys(page), do: attributes(page, "[data-key]", "data-key")
  defp keys_that_work(page), do: attributes(page, "[data-key]:not([disabled])", "data-key")
  defp keys_without_button(page), do: attributes(page, "[data-key][data-codes='']", "data-key")

  # Each key, with the codes of its buttons. A key that has no button is not among them.
  defp keys_with_buttons(page) do
    with_button = "[data-key]:not([data-codes=''])"
    codes = page |> attributes(with_button, "data-codes") |> Enum.map(&String.split/1)
    page |> attributes(with_button, "data-key") |> Enum.zip(codes)
  end

  defp ring(page), do: attributes(page, "[data-ring]", "id")

  defp says(page, selector), do: texts(page, "#{selector} h1 > span")

  defp set_speaker(house, level, muted? \\ false) do
    report = HouseCase.speaker_report(level, muted?)
    TestHouse.report(house, {:state, "media_player.the_den", report})
  end
end
