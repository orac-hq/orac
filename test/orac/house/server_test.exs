defmodule Orac.House.ServerTest do
  @moduledoc "A person changes the files of the house while it runs. `Orac.HouseTest` has everything else that it does."

  use Orac.HouseCase, async: true

  import ExUnit.CaptureLog
  import Orac.TestFolder

  alias Orac.{Files, HomeAssistant.Inventory, TestClock}
  alias Orac.House.Server

  @moduletag :tmp_dir

  # Two looks have to see a file before it counts.
  @saved 2_200

  @tv "type: samsung-tv\nentity: media_player.loft_tv\n"
  @apple_tv "type: apple-tv\nentity: media_player.loft_apple_tv\n"

  setup %{test: test, tmp_dir: folder} = context do
    write(folder, "home/loft/tv.device", @tv)
    write(folder, "home/loft/apple-tv.device", @apple_tv)
    files = Module.concat(test, Files)
    start_supervised!({Files.Server, folder: folder, name: files, clock: TestClock.new(:files)})
    house = Module.concat(test, House)
    link = if answers = context[:answers], do: {answers, self()}, else: self()
    options = [name: house, files: files, link: {Orac.HouseCase, link}]
    start_supervised!({Server, [clock: TestClock.new(:house)] ++ options})
    :ok = House.subscribe(house)

    for entity <- ["remote.loft_tv", "media_player.loft_tv", "remote.loft_apple_tv"],
        do: say(house, {:state, entity, on()})

    say(house, {:state, "media_player.loft_apple_tv", on("playing")})
    say(house, :up)
    [%{answering?: true}] = House.rooms(house)
    forget_rooms()
    %{house: house, files: files}
  end

  test "success: a new room is there soon after somebody saves its file, and the link hears of it",
       context do
    save(context, "home/kitchen/roku.device", "type: roku\nentity: media_player.kitchen_roku\n")
    # Until its Roku reports, nothing is in it.
    assert_received {:rooms, [%{name: "Loft"}, %{name: "Kitchen", devices: []}]}
    assert_received {:follow, [%{id: "home/kitchen", entities: entities}, _loft]}
    assert Enum.sort(entities) == ["media_player.kitchen_roku", "remote.kitchen_roku"]

    for entity <- entities, do: say(context.house, {:state, entity, on("idle")})
    assert [%{tiles: [%{name: "Watch Roku", state: :on}]}, _loft] = House.rooms(context.house)
  end

  test "success: a room with nothing in it comes last, also when a file names it first",
       context do
    save(context, "home/attic/attic.room", "name: Attic\n")
    save(context, "home/home.orac", "Attic\nLoft\n")
    assert Enum.map(House.rooms(context.house), & &1.name) == ["Loft", "Attic"]
    assert_received {:follow, [%{id: "home/attic"}, %{id: "home/loft"}]}
  end

  test "success: nobody sees a room with show: no, and a group elsewhere still has its things",
       context do
    save(context, "home/cellar/heater.device", "type: heater\nentity: switch.cellar_heater\n")
    save(context, "home/cellar/cellar.room", "show: no\n")
    save(context, "home/anywhere/heat.device", "type: group\ndevices: cellar/heater\n")
    say(context.house, {:state, "switch.cellar_heater", on("off")})

    assert [%{house?: true, devices: [heat]}, %{id: "home/loft"}] = House.rooms(context.house)

    assert %{id: "home/heat", state: :off, panel: %{rows: []}} = heat

    assert House.push("home", "home/heat", context.house) == :ok
    assert [%{service: "switch.turn_on", entity: "switch.cellar_heater"}] = sent()
  end

  test "invariant: a room with show: no takes nothing, and a key that was down there ends",
       context do
    %{house: house} = context
    :ok = House.press("home/loft", :up, house)
    :ok = House.still_down("home/loft", :up, house)
    [%{entity: "remote.loft_apple_tv"}] = sent()
    save(context, "home/loft/loft.room", "show: no\n")
    assert_received {:rooms, []}
    pass(house, 1_000)

    refused = {:error, :unknown_room}
    assert House.push("home/loft", "home/loft/off", house) == refused
    assert House.confirm_push("home/loft", "home/loft/watch-tv", house) == refused
    assert House.press("home/loft", :down, house) == refused
    assert House.tap({"home/loft", "home/loft/tv"}, :power_on, house) == refused
    assert House.confirm_tap({"home/loft", "home/loft/tv"}, :power_off, house) == refused
    assert House.send_text("home/loft", "the news", house) == refused
    assert sent() == []
  end

  test "invariant: a thing with show: no takes no key in a room that a person sees", context do
    %{house: house} = context
    save(context, "home/loft/fan.device", "type: switch\nentity: switch.loft_fan\nshow: no\n")
    say(house, {:state, "switch.loft_fan", on("off")})
    fan = "home/loft/fan"
    assert House.tap({"home/loft", fan}, :power_on, house) == {:error, :unknown_device}
    assert House.confirm_tap({"home/loft", fan}, :power_on, house) == {:error, :unknown_device}
    assert House.push("home/loft", fan, house) == {:error, :unknown_tile}
    assert sent() == []
  end

  test "success: a file with another name for a device changes that alone", context do
    [%{devices: [tv, apple_tv]} = before] = House.rooms(context.house)
    save(context, "home/loft/tv.device", @tv <> "name: The Big One\n")
    assert_received {:rooms, [now]}
    assert now == %{before | devices: [%{tv | name: "The Big One"}, apple_tv]}
  end

  test "success: with the names of Home Assistant, a device has its name from there", context do
    names = %{
      "media_player.loft_tv" => "Projector",
      "remote.loft_tv" => "Projector",
      "media_player.loft_apple_tv" => "Loft Cinema"
    }

    say(context.house, {:names, names})
    settle(context)
    assert_received {:rooms, [%{devices: devices}]}
    assert Enum.map(devices, & &1.name) == ["Projector", "Cinema"]
  end

  test "failure: with its inventory, a room whose area is not there is a mistake", context do
    save(context, "home/loft/loft.room", "area: Attic\n")
    areas = [%{id: "loft", name: "Loft"}]

    log =
      capture_log(fn ->
        say(context.house, {:inventory, %Inventory{areas: areas}})
        settle(context)
      end)

    assert log =~ "loft/loft.room, line 1: Home Assistant has no area Attic"
  end

  test "success: the house has the name of its folder, or the one that a file gives it",
       context do
    assert House.name(context.house) == "Home"
    save(context, "home/home.location", "name: The Lighthouse\n")
    assert House.name(context.house) == "The Lighthouse"
    remove(context, "home/home.location")
    assert House.name(context.house) == "Home"
  end

  test "failure: a mistake costs its device, and everything else goes on", context do
    log = capture_log(fn -> save(context, "home/loft/tv.device", "tipe: samsung-tv\n") end)
    assert log =~ "loft/tv.device, line 1: a device has no line tipe. Is it type?"
    assert [%{devices: [%{name: "Apple TV"}], remote: %{state: :on}}] = House.rooms(context.house)
    assert House.press("home/loft", :up, context.house) == :ok
    assert [%{entity: "remote.loft_apple_tv"}] = sent()
  end

  # Somebody adds a device, and does not think of the panel that they wrote before. The log also has the lines of every other
  # test that runs in this moment. So no other test has a room with this name.
  test "failure: for a device on no page, the log names the panel that could have it, and says so once",
       context do
    log_from(Server, :info)

    log =
      capture_log([level: :info], fn ->
        save(context, "home/boathouse/tv.device", "type: tv\nentity: media_player.boathouse\n")
        save(context, "home/boathouse/boathouse.orac", "TV\n")
        save(context, "home/boathouse/lamp.device", "type: light\nentity: light.boathouse\n")
        save(context, "home/boathouse/heater.device", "type: heater\nentity: switch.boathouse\n")
      end)

    for thing <- ["lamp", "heater"] do
      line =
        "home/boathouse/#{thing} is on no page. Name it in boathouse.orac, or add a line with ... there"

      assert {thing, length(String.split(log, line))} == {thing, 2}
    end

    refute log =~ "home/boathouse/lights is on no page"
    refute log =~ "home/boathouse/tv is on no page"

    quiet =
      capture_log([level: :info], fn ->
        save(context, "home/boathouse/boathouse.orac", "TV\n...\n")
      end)

    refute quiet =~ "home/boathouse/"
  end

  test "success: a room that is gone takes nothing, and a key that was down there ends",
       context do
    %{house: house} = context
    :ok = House.press("home/loft", :up, house)
    :ok = House.still_down("home/loft", :up, house)
    [%{entity: "remote.loft_apple_tv"}] = sent()
    remove(context, "home/loft")
    assert_received {:rooms, []}
    pass(house, 1_000)
    assert sent() == []

    assert House.press("home/loft", :down, house) == {:error, :unknown_room}
    assert House.push("home/loft", "home/loft/off", house) == {:error, :unknown_room}
    assert House.still_down("home/loft", :up, house) == :ok
    assert House.release("home/loft", :up, house) == :ok
    pass(house, 120_000)
    assert {sent(), not_taken(), House.rooms(house)} == {[], [], []}
  end

  test "success: a push that was on its way there sends nothing more", context do
    %{house: house} = context
    say(house, {:state, "media_player.loft_apple_tv", on("off")})
    :ok = House.push("home/loft", "home/loft/watch-apple-tv", house)
    assert [%{entity: "remote.loft_apple_tv", data: %{command: "wakeup"}} = wake] = sent()
    pass(house, 6_000)
    assert sent() == [wake]

    remove(context, "home/loft")
    pass(house, 120_000)
    assert sent() == []
  end

  # The first key has no answer yet, so the second one waits behind it.
  @tag :capture_log
  @tag answers: :by_hand
  test "success: a key that waits for a lamp goes out no more when the file of the lamp is gone",
       context do
    %{house: house} = context
    save(context, "home/loft/lamp.device", "type: light\nentity: light.loft\n")
    say(house, {:state, "light.loft", switched("light.loft", "off")})
    lamp = {"home/loft", "home/loft/lamp"}
    {:ok, _on} = House.tap(lamp, :power_on, house)
    {:ok, off} = House.tap(lamp, :power_off, house)
    assert [%{service: "light.turn_on"}] = sent()

    remove(context, "home/loft/lamp.device")
    pass(house, 120_000)
    assert sent() == []
    assert_received {:tapped, ^off, {:not_taken, _no_file_has_its_name}}
  end

  test "failure: Orac runs one house, and the log says which one it leaves out", context do
    log =
      capture_log(fn ->
        save(context, "beach-house/hall/roku.device", "type: roku\nentity: media_player.hall\n")
      end)

    assert log =~ "Orac runs one house for now, beach-house. So it leaves home out"
    assert [%{id: "beach-house/hall"}] = House.rooms(context.house)
    assert House.name(context.house) == "Beach House"
  end

  # The names do not come again by themselves. So the link has to hear of the rooms once more, and it then says them.
  test "success: when the files start again, the link hears of the rooms again", context do
    :ok = stop_supervised(Files.Server)

    options = [folder: context.tmp_dir, name: context.files, clock: TestClock.new(:files)]
    start_supervised!({Files.Server, options})
    [_loft] = House.rooms(context.house)
    assert_received {:follow, [%{id: "home/loft"}]}
    refute_received {:rooms, _rooms}
  end

  # The link does not say it twice, because nothing is new there.
  test "success: when the files start again, they hear once more what Home Assistant has",
       context do
    %{house: house, files: files} = context
    inventory = %Inventory{areas: [%{id: "loft", name: "Loft"}]}
    say(house, {:inventory, inventory})
    :ok = stop_supervised(Files.Server)

    # The house can hear of that a moment after the test does.
    assert_receive {:timer, :house, _hear_again, 10_000} = timer
    send(self(), timer)

    # Nobody is there yet, so the house tries it again.
    pass(house, 10_000)
    options = [folder: context.tmp_dir, name: files, clock: TestClock.new(:files)]
    start_supervised!({Files.Server, options})
    pass(house, 9_999)
    assert %{inventory: nil} = Files.Server.now(files)
    pass(house, 1)
    assert %{inventory: ^inventory} = Files.Server.now(files)
  end

  defp on(state \\ "on"), do: %{state: state, attributes: %{}}

  defp save(%{tmp_dir: folder} = context, path, text) do
    write(folder, path, text)
    settle(context)
  end

  defp remove(%{tmp_dir: folder} = context, path) do
    File.rm_rf!(Path.join(folder, path))
    settle(context)
  end

  # After this, the files count, and the house has them too.
  defp settle(%{files: files, house: house}) do
    House.rooms(house)
    TestClock.pass(:files, files, @saved, fn -> Files.Server.houses(files) end)
    House.rooms(house)
  end
end
