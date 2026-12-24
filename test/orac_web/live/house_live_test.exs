defmodule OracWeb.HouseLiveTest do
  use OracWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Orac.{House, HouseCase}
  alias Orac.House.Key
  alias OracWeb.TestHouse

  @lamp [name: "Lamp", entity: "light.den", push: "light.toggle", on: "on"]

  describe "the home page, by touch alone" do
    test "success: one push starts an activity, its keys light, and every page shows it", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      handheld = open(conn, house, "/")
      phone = open(conn, house, "/")
      assert keys_that_work(handheld) == []

      push_tile(handheld, "the_den", "watch_tv")
      assert_received {:action, %{service: "remote.turn_on", data: %{activity: "Watch TV"}}}
      assert has_element?(phone, "#tile-the_den-watch_tv[data-state=changing]")

      TestHouse.runs(house, "the_den", "Watch TV")
      assert has_element?(handheld, "#tile-the_den-watch_tv[data-state=on]")
      assert has_element?(phone, "#tile-the_den-watch_tv[data-state=on]")
      assert "ok" in keys_that_work(handheld)
      assert "ok" in keys_that_work(phone)
    end

    test "success: a push on what runs starts nothing", %{conn: conn, test: test} do
      page = watch_tv(conn, test)
      push_tile(page, "the_den", "watch_tv")
      refute_received {:action, _action}
    end

    test "success: Off turns the room off, and the keys go dim", %{conn: conn, test: test} do
      page = watch_tv(conn, test)
      push_tile(page, "the_den", "off")
      assert_received {:action, %{service: "remote.turn_off", entity: "remote.the_den"}}
      assert keys_that_work(page) == []
    end

    test "success: what runs shines, and the Off of a room at rest does not", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/")
      assert has_element?(page, "#tile-the_den-off[data-state=on]:not(.bg-yellow)")

      TestHouse.runs(house, "the_den", "Watch TV")
      assert has_element?(page, "#tile-the_den-watch_tv[data-state=on].bg-yellow")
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

      push_tile(page, "the_den", "watch_tv")
      refute has_element?(page, "#start-here")
    end

    test "success: while the room turns off, the card says so, and points to nothing", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "the_den", "Watch TV")
      page = open(conn, house, "/")

      push_tile(page, "the_den", "off")
      assert has_element?(page, "#start-here[hidden]", "This room is turning off.")
      refute has_element?(page, "#start-here svg")

      TestHouse.runs(house, "the_den", "PowerOff")
      assert has_element?(page, "#start-here", "Push an activity first.")
      assert has_element?(page, "#start-here svg")
    end

    test "success: two pushes change the room", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/")
      assert room(page) == "The Den"
      page |> element("#to-rooms") |> render_click()
      assert_patched(page, "/rooms")
      page |> element("#remote-the_attic") |> render_click()
      assert_patched(page, "/")
      assert room(page) == "The Attic"
      assert has_element?(page, "#tile-the_attic-watch_tv")
    end

    # The code of the screens does not know this tile.
    test "success: a tile that is added to the list of a room shows and works", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, tiles: [@lamp])
      TestHouse.report(house, {:state, "light.den", %{state: "off", attributes: %{}}})
      page = open(conn, house, "/")
      assert page |> element("#tile-the_den-lamp") |> render() =~ "Lamp"

      push_tile(page, "the_den", "lamp")
      assert_received {:action, %{service: "light.toggle", entity: "light.den"}}
      TestHouse.report(house, {:state, "light.den", %{state: "on", attributes: %{}}})
      assert has_element?(page, "#tile-the_den-lamp[data-state=on]")
    end

    @tag :capture_log
    test "failure: a push that the device does not take marks a tile that runs already", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, by_hand: true)
      TestHouse.set_up_the_cellar(house)
      page = open(conn, house, "/rooms")
      push_tile(page, "the_cellar", "watch_roku")
      assert_receive {:action, action}
      TestHouse.refuse(house, action)

      assert_patched(page, "/")
      assert has_element?(page, "#tile-the_cellar-watch_roku[data-state=failed]")
    end

    @tag :capture_log
    test "failure: a tile that is refused says that it did not work", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test, tiles: [@lamp]), "/")
      push_tile(page, "the_den", "lamp")

      assert page |> element("#tile-the_den-lamp[data-state=failed]") |> render() =~
               "Did not work"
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
      house = TestHouse.start(test, timing: [first_repeat: 1, repeat: 1])
      TestHouse.runs(house, "the_den", "Watch TV")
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
      TestHouse.runs(house, "the_den", "Watch TV")
      page = open(conn, house, "/")
      another = open(conn, house, "/")

      for key <- ["ok", "up"] do
        press_and_refuse(page, house, key)
        assert_push_event(page, "card", %{id: "not-taken"})

        assert page |> element("#not-taken[hidden]") |> render() =~
                 "Box did not take that key."

        assert key in keys_that_work(page)
      end

      refute has_element?(another, "#not-taken")
    end

    @tag :capture_log
    test "failure: a key that is not taken says nothing on a page that has moved on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, by_hand: true)
      TestHouse.runs(house, "the_den", "Watch TV")
      TestHouse.runs(house, "the_attic", "Watch TV")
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
      assert ring(page) == ["tile-the_den-watch_tv"]
      button(page, "ArrowRight")
      button(page, "ArrowRight")
      assert ring(page) == ["tile-the_den-off"]
      button(page, "ArrowLeft")
      assert ring(page) == ["tile-the_den-watch_films"]

      button(page, "KeyA")
      assert_received {:action, %{service: "remote.turn_on", data: %{activity: "Watch Films"}}}
    end

    test "success: while nothing runs, a button of the remote points to the tiles", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/")
      button(page, "KeyR")
      assert_push_event(page, "card", %{id: "start-here"})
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
          {"X", "KeyX", "Home"},
          {"Y", "KeyY", "Pause"},
          {"the space bar", "Space", "Pause"},
          {"Start", "Pause", "ChannelUp"},
          {"Select", "PrintScreen", "ChannelDown"},
          {"<", "Comma", "Rewind"},
          {">", "Period", "FastForward"},
          {"?", "Slash", "Info"},
          {"U", "KeyU", "Red"},
          {"the number 0", "Digit0", "Number0"},
          {"the number 7", "Digit7", "Number7"}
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
      TestHouse.runs(house, "the_den", "Watch TV")
      page = open(conn, house, "/")

      button(page, "KeyR")
      assert_received {:action, %{service: "media_player.volume_set", data: louder}}
      assert louder.volume_level > 0.3
      set_speaker(house, 32)
      assert page |> element(".level span") |> render() =~ "32"

      button(page, "KeyL")
      assert_received {:action, %{service: "media_player.volume_set", data: quieter}}
      assert quieter.volume_level < louder.volume_level
    end

    test "success: M mutes, and the key then turns the sound on", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      TestHouse.runs(house, "the_den", "Watch TV")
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
      assert has_element?(page, "#remote-the_attic[data-codes=Digit2]", "2")
      button(page, "Digit2")
      assert_patched(page, "/")
      assert room(page) == "The Attic"
      refute_received {:action, _action}
    end

    test "invariant: a held button lets its key go, also when the page has moved on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, timing: [first_repeat: 1, repeat: 1])
      TestHouse.runs(house, "the_den", "Watch TV")
      page = open(conn, house, "/")

      down(page, "ArrowUp")
      render_hook(page, "still", %{"code" => "ArrowUp"})
      for _step <- 1..3, do: assert_receive({:action, %{data: %{command: "DirectionUp"}}})
      button(page, "Tab")
      button(page, "Digit2")
      up(page, "ArrowUp")

      render_hook(page, "still", %{"code" => "ArrowUp"})
      refute_receive {:action, _action}, 20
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
      TestHouse.runs(house, "the_attic", "Watch TV")
      page = open(conn, house, "/rooms")
      assert page |> element("#room-the_den") |> render() =~ "The Den"
      assert has_element?(page, "#room-the_den #tile-the_den-watch_tv[data-state=off]")
      assert has_element?(page, "#room-the_attic #tile-the_attic-watch_tv[data-state=on]")
    end

    test "success: one push starts an activity in its room, and opens the remote there", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/rooms")
      push_tile(page, "the_attic", "watch_films")
      assert_received {:action, %{service: "remote.turn_on", entity: "remote.the_attic"}}
      assert_patched(page, "/")
      assert room(page) == "The Attic"

      TestHouse.runs(house, "the_attic", "Watch Films")
      assert "ok" in keys_that_work(page)
    end

    test "success: a push on what runs opens its remote, and starts nothing", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "the_attic", "Watch TV")
      page = open(conn, house, "/rooms")
      push_tile(page, "the_attic", "watch_tv")
      assert_patched(page, "/")
      assert room(page) == "The Attic"
      refute_received {:action, _action}
    end

    test "success: the room of the remote is marked in both lists", %{conn: conn, test: test} do
      house = TestHouse.start(test)

      for path <- ["/rooms", "/devices"] do
        page = conn |> last_used("the_attic") |> open(house, path)
        assert attributes(page, ".room-key[aria-current]", "id") == ["remote-the_attic"]
      end
    end

    test "success: Off turns its room off and opens nothing", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      TestHouse.runs(house, "the_attic", "Watch TV")
      page = open(conn, house, "/rooms")
      push_tile(page, "the_attic", "off")
      assert_received {:action, %{service: "remote.turn_off", entity: "remote.the_attic"}}
      assert has_element?(page, "#rooms #tile-the_attic-off[data-state=changing]")
    end

    test "failure: a number that no room has does nothing", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/rooms")
      button(page, "Digit9")
      assert has_element?(page, "#rooms")
      assert has_element?(page, "#screen[data-room=the_den]")
    end

    test "success: the ring goes from room to room, and A pushes its tile", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/rooms")
      assert ring(page) == ["tile-the_den-watch_tv"]
      button(page, "ArrowDown")
      button(page, "ArrowRight")
      assert ring(page) == ["tile-the_attic-watch_films"]
      button(page, "KeyA")
      assert_received {:action, %{entity: "remote.the_attic", data: %{activity: "Watch Films"}}}
      assert_patched(page, "/")
    end
  end

  describe "the devices" do
    test "success: each room has its own devices", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/devices")
      assert page |> element("#room-the_attic") |> render() =~ "The Attic"
      assert page |> element("#room-the_attic #tile-the_attic-player") |> render() =~ "Player"
      assert page |> element("#room-the_den #tile-the_den-speaker") |> render() =~ "Speaker"
    end

    test "success: a television can report a level, and only its own page shows it", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.telly(house, "on", %{"volume_level" => 0.42, "is_volume_muted" => false})
      page = open(conn, house, "/devices")
      refute page |> element("#tile-the_shed-telly") |> render() =~ "42"
      push_tile(page, "the_shed", "telly")
      assert page |> element(".level span") |> render() =~ "42"
    end

    test "success: one push opens a device, and one push goes back to it in the list", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices")
      push_tile(page, "the_attic", "player")
      assert_patched(page, "/devices/the_attic/player")
      name = page |> element("#to-devices") |> render()
      assert name =~ "Player"
      assert name =~ "The Attic"

      page |> element("#to-devices") |> render_click()
      assert_patched(page, "/devices")
      assert ring(page) == ["tile-the_attic-player"]
    end

    test "success: the ring goes from device to device, A opens one, and D goes back", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices")
      assert ring(page) == ["tile-the_den-television"]
      button(page, "ArrowRight")
      button(page, "KeyA")
      assert_patched(page, "/devices/the_den/box")
      button(page, "KeyD")
      assert_patched(page, "/devices")
      assert ring(page) == ["tile-the_den-box"]
      refute_received {:action, _action}
    end

    test "success: the ring begins in the room that this screen used last", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/the_den/box")
      button(page, "Tab")
      button(page, "Digit2")
      button(page, "KeyD")
      assert ring(page) == ["tile-the_attic-television"]
    end

    test "success: the name of a room opens its remote", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/devices")
      button(page, "Digit2")
      assert_patched(page, "/")
      assert room(page) == "The Attic"
    end

    test "failure: a room that is silent says so, and the others keep their devices", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.report(house, silent("remote.the_den"))
      page = open(conn, house, "/devices")
      assert page |> element("#room-the_den") |> render() =~ "Not answering"
      assert ring(page) == ["tile-the_attic-television"]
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

      for path <- ["/", "/devices/the_loft/apple_tv"] do
        page = conn |> last_used("the_loft") |> open(house, path)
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
      page = conn |> last_used("the_loft") |> open(house, "/")
      assert keys_that_work(page) == []
      assert "mute" in keys(page)
      assert has_element?(page, "#start-here", "Push an activity first.")

      push_tile(page, "the_loft", "watch_apple_tv")
      assert_received {:action, %{entity: "remote.loft_apple_tv", data: %{command: "wakeup"}}}
    end
  end

  describe "one device" do
    # On every page of a room with a speaker, these go to that speaker.
    @volume ~w(volume_up mute volume_down)

    # By this name the style sheet gives it other colours than the remote (assets/css/app.css).
    test "invariant: the page of one device has a name of its own", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      paths = ["/", "/rooms", "/devices", "/devices/the_den/box", "/devices/the_shed/telly"]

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
      TestHouse.runs(house, "the_den", "Watch Films")
      page = open(conn, house, "/devices/the_den/television")

      for key <- keys_that_work(page) -- @volume do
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
      page = open(conn, TestHouse.start(test), "/devices/the_den/television")
      assert page |> element(".level span") |> render() =~ "30"
      finger(page, "volume_down")
      assert_received {:action, %{entity: "media_player.the_den", data: %{volume_level: level}}}
      assert level < 0.3
    end

    test "invariant: each made-up device has all its keys on its page, with a button", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start_made_up(test)

      for room <- House.rooms(house), device <- room.devices do
        page = open(conn, house, "/devices/#{room.id}/#{device.id}")
        assert on_the_page(device.has) -- keys(page) == []
        assert page |> keys_that_work() |> Enum.sort() == Enum.sort(on_the_page(device.keys))
        assert keys_without_button(page) == []
      end
    end

    test "success: the page has the whole remote, and what the device does not have is dim", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/the_den/player")
      assert has_element?(page, "[data-key=ok]:not([disabled])")
      assert has_element?(page, "[data-key=skip_forward]", "Skip forward")

      for key <- ~w(info channel_up digit_1 record),
          do: assert(has_element?(page, "[data-key=#{key}][disabled]"))

      assert has_element?(page, "[data-key=volume_up]:not([disabled])")
    end

    test "success: a device without arrows has its keys by their names", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/devices/the_den/radio")
      assert keys_that_work(page) == ["power", "play" | @volume]
      assert has_element?(page, "[data-key=play]", "Play")
      assert has_element?(page, "[data-key=power]", "Power")
      button(page, "KeyW")
      assert_received {:action, %{data: %{device: "Radio", command: "PowerToggle"}}}
    end

    test "invariant: the button that stands on a key does the same as a finger on it", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/devices/the_den/television")

      # The one key for play and pause takes turns, and the volume moves on. So there the second press is
      # another one.
      others = ~w(play_pause volume_up volume_down)

      for {key, codes} <- keys_with_buttons(page), key not in others, code <- codes do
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
      page = open(conn, house, "/devices/the_den/speaker")
      assert page |> element(".level span") |> render() =~ "30"

      button(page, "KeyL")
      assert_received {:action, %{entity: "media_player.the_den", data: %{volume_level: level}}}
      assert level < 0.3
      set_speaker(house, 28, true)
      assert page |> element(".level span") |> render() =~ "28"
      assert has_element?(page, "[data-key=mute][aria-label='Sound on']")
    end

    test "success: a television with no hub has its keys while it is on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/devices/the_shed/telly")
      assert page |> element("#nothing") |> render() =~ ">Telly is off, or not answering."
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
      page = open(conn, TestHouse.start(test), "/devices/the_attic/box")
      assert has_element?(page, "#screen[data-room=the_attic]")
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
      page = open(conn, house, "/devices/the_den/television")
      one_moment = "#to-devices [aria-label='One moment']"
      refute has_element?(page, one_moment)

      :ok = House.push("the_den", "watch_tv", house)
      assert_received {:action, %{service: "remote.turn_on"}}
      assert has_element?(page, one_moment)
      assert "up" in keys(page)
      assert keys_that_work(page) == @volume
      button(page, "ArrowUp")
      refute_received {:action, _action}

      TestHouse.runs(house, "the_den", "Watch TV")
      refute has_element?(page, one_moment)
      assert "up" in keys_that_work(page)
    end

    test "invariant: a held key lets go, also when the page has moved on", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, timing: [first_repeat: 1, repeat: 1])
      page = open(conn, house, "/devices/the_den/television")

      down(page, "ArrowUp")
      render_hook(page, "still", %{"code" => "ArrowUp"})
      for _step <- 1..3, do: assert_receive({:action, %{data: %{device: "Television"}}})
      button(page, "KeyD")
      up(page, "ArrowUp")

      render_hook(page, "still", %{"code" => "ArrowUp"})
      refute_receive {:action, _action}, 20
    end

    @tag :capture_log
    test "failure: a key that the device does not take says so, until the page changes", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, by_hand: true)
      page = open(conn, house, "/devices/the_den/television")

      press_and_refuse(page, house, "ok")
      assert has_element?(page, "#not-taken", "Television did not take that key.")

      button(page, "KeyD")
      render_patch(page, "/devices/the_den/television")
      refute has_element?(page, "#not-taken")
    end

    test "failure: a device that is silent, or whose room is, says so", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      page = open(conn, house, "/devices/the_den/speaker")
      TestHouse.report(house, silent("media_player.the_den"))
      assert page |> element("#nothing") |> render() =~ ">Speaker is off, or not answering."
      assert keys(page) == []

      TestHouse.report(house, silent("remote.the_den"))
      assert page |> element("#nothing") |> render() =~ ">The Den is not answering."
      button(page, "KeyD")
      assert_patched(page, "/devices")
    end

    test "failure: a device that does not exist gives the list of the devices", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)

      for path <- ["/devices/the_den/toaster", "/devices/the_moon/box"] do
        conn = init_test_session(conn, %{"house" => house})
        assert {:error, {:live_redirect, %{to: "/devices"}}} = live(conn, path)
      end
    end
  end

  describe "the way from page to page" do
    for {from, tab, button, to} <- [
          {"/", "#page-rooms", "Tab", "/rooms"},
          {"/", "#page-devices", "KeyD", "/devices"},
          {"/rooms", "#page-home", "KeyB", "/"},
          {"/rooms", "#page-devices", "KeyD", "/devices"},
          {"/devices", "#page-home", "KeyB", "/"},
          {"/devices", "#page-rooms", "Tab", "/rooms"}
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
      TestHouse.runs(house, "the_den", "Watch TV")

      picture =
        conn
        |> init_test_session(%{"house" => house})
        |> put_req_cookie("room", "the_attic")
        |> get("/")
        |> html_response(200)

      assert picture =~ "tile-the_attic-watch_tv"
      refute picture =~ "tile-the_den-watch_tv"
      assert conn |> last_used("the_attic") |> open(house, "/") |> room() == "The Attic"
    end

    test "success: a screen that used no room opens where something runs", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "the_attic", "Watch TV")
      assert conn |> open(house, "/") |> room() == "The Attic"
    end

    # Something always runs there, eg because a Roku never sleeps.
    test "success: a room with no Off is not where such a screen opens", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.set_up_the_cellar(house)
      assert "ok" in (conn |> last_used("the_cellar") |> open(house, "/") |> keys_that_work())
      assert conn |> open(house, "/") |> room() == "The Den"
    end

    test "success: the page tells the browser which room it is", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/")
      assert has_element?(page, "#screen[data-room=the_den]")
      button(page, "Tab")
      button(page, "Digit2")
      assert has_element?(page, "#screen[data-room=the_attic]")
    end

    test "failure: a room that is gone gives the first one", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      assert conn |> last_used("the_moon") |> open(house, "/") |> room() == "The Den"
    end
  end

  describe "what others do" do
    test "success: the remote follows the activity that another remote starts and ends", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "the_den", "Watch TV")
      page = open(conn, house, "/")
      assert "channel_up" in keys_that_work(page)

      TestHouse.runs(house, "the_den", "Watch Films")
      assert has_element?(page, "#tile-the_den-watch_films[data-state=on]")
      refute "channel_up" in keys_that_work(page)

      TestHouse.runs(house, "the_den", "PowerOff")
      assert keys_that_work(page) == []
    end

    test "failure: an activity that does not start says so, and A tries it again", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test, timing: [tile_answer: 1])
      :ok = House.subscribe(house)
      page = open(conn, house, "/")
      push_tile(page, "the_den", "watch_films")
      assert_received {:action, %{data: %{activity: "Watch Films"}}}

      assert_receive {:rooms, [%{tiles: [_watch_tv, %{state: :failed} | _others]} | _rooms]}
      # When the house answers this call, every page has heard it too.
      _rooms = House.rooms(house)
      assert keys_that_work(page) == []
      assert ring(page) == ["tile-the_den-watch_films"]

      button(page, "KeyA")
      assert_received {:action, %{data: %{activity: "Watch Films"}}}
    end
  end

  describe "a room that is not ready" do
    test "success: each list has it, and says that it is not set up", %{conn: conn, test: test} do
      house = TestHouse.start(test)

      for path <- ["/rooms", "/devices"] do
        row = conn |> open(house, path) |> element("#room-the_cellar") |> render()
        assert row =~ "The Cellar"
        assert row =~ "Not set up yet"
      end
    end

    test "success: its remote says so too, and the way to the other rooms works", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/rooms")
      page |> element("#remote-the_cellar") |> render_click()
      assert_patched(page, "/")
      assert page |> element("#nothing") |> render() =~ ">The Cellar is not set up yet."
      refute has_element?(page, "#panel")
      button(page, "KeyA")
      button(page, "ArrowRight")
      button(page, "Tab")
      assert_patched(page, "/rooms")
      assert ring(page) == ["tile-the_den-watch_tv"]
      refute_received {:action, _action}
    end

    test "success: a room can have devices before it has an activity", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/rooms")
      assert page |> element("#room-the_shed") |> render() =~ "No activities yet"
      button(page, "Digit3")
      assert page |> element("#nothing") |> render() =~ ">The Shed has no activities yet."
      button(page, "KeyD")
      assert ring(page) == ["tile-the_shed-telly"]
    end

    test "failure: a room with nothing to start does not say where to start", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.report(house, silent("remote.the_den"))

      for room <- ["the_den", "the_shed", "the_cellar"] do
        page = conn |> last_used(room) |> open(house, "/")
        assert has_element?(page, "#nothing")
        refute has_element?(page, "#start-here")
      end
    end

    test "success: when somebody sets it up, an open page shows what it has", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      page = open(conn, house, "/rooms")
      TestHouse.set_up_the_cellar(house)
      assert has_element?(page, "#room-the_cellar #tile-the_cellar-watch_roku")
      button(page, "Digit4")
      assert "ok" in keys_that_work(page)
    end
  end

  describe "no answer" do
    @no_link ["Reconnecting…", "The connection is down."]

    test "failure: the page says so, and comes back by itself", %{conn: conn, test: test} do
      house = TestHouse.start(test)
      TestHouse.runs(house, "the_den", "Watch TV")
      page = open(conn, house, "/")

      TestHouse.report(house, :down)
      assert says(page, "#nothing") == @no_link
      refute has_element?(page, "#panel")

      TestHouse.report(house, :up)
      assert has_element?(page, "#panel")
    end

    # A browser shows the second line three seconds after the first (`.in-turn` in assets/css/app.css).
    test "failure: a page that loses the app says first that it is coming back", %{
      conn: conn,
      test: test
    } do
      page = open(conn, TestHouse.start(test), "/")
      assert says(page, "#lost") == @no_link
    end

    # The script of an open page loads it again when another app answers (assets/js/same_app.js).
    test "invariant: the page says which app drew it", %{conn: conn, test: test} do
      page = open(conn, TestHouse.start(test), "/")
      assert has_element?(page, ~s(#lost[phx-hook="SameApp"][data-app="#{System.pid()}"]))
    end

    test "failure: when only one room is silent, each page names it, and the other works", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.report(house, silent("remote.the_den"))

      page = open(conn, house, "/")
      assert page |> element("#nothing") |> render() =~ ">The Den is not answering."
      button(page, "Tab")
      assert page |> element("#room-the_den") |> render() =~ "Not answering"
      assert ring(page) == ["tile-the_attic-watch_tv"]
      button(page, "KeyA")
      assert_received {:action, %{entity: "remote.the_attic", data: %{activity: "Watch TV"}}}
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

    test "failure: a room without kit does not count as an answer of the house", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)

      for kit <- ["remote.the_den", "remote.the_attic", "media_player.shed_telly"],
          do: TestHouse.report(house, silent(kit))

      for path <- ["/", "/rooms", "/devices"] do
        page = conn |> last_used("the_cellar") |> open(house, path)
        assert says(page, "#nothing") == @no_link
      end
    end

    test "failure: a speaker that is silent leaves the volume dim, without a level", %{
      conn: conn,
      test: test
    } do
      house = TestHouse.start(test)
      TestHouse.runs(house, "the_den", "Watch TV")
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
    TestHouse.runs(house, "the_den", activity)
    open(conn, house, path)
  end

  # What Home Assistant says about something that does not answer.
  defp silent(entity), do: {:state, entity, %{state: "unavailable", attributes: %{}}}

  defp room(page), do: page |> render() |> texts("#room-name") |> Enum.join()

  defp push_tile(page, room, tile),
    do: page |> element("#tile-#{room}-#{tile}") |> render_click()

  defp down(page, code), do: render_hook(page, "button_down", %{"code" => code})
  defp up(page, code), do: render_hook(page, "button_up", %{"code" => code})

  defp button(page, code) do
    down(page, code)
    up(page, code)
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

  defp says(page, selector), do: page |> render() |> texts("#{selector} h1 > span")

  defp attributes(page, selector, name),
    do: page |> render() |> select(selector) |> LazyHTML.attribute(name)

  defp texts(html, selector),
    do: html |> select(selector) |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))

  defp select(html, selector), do: html |> LazyHTML.from_fragment() |> LazyHTML.query(selector)

  defp set_speaker(house, level, muted? \\ false) do
    report = HouseCase.speaker_report(level, muted?)
    TestHouse.report(house, {:state, "media_player.the_den", report})
  end
end
