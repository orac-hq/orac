defmodule Orac.Files.ServerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Orac.TestFolder

  alias Orac.Files.{Folder, Mistake, Server}
  alias Orac.HomeAssistant.Inventory
  alias Orac.TestClock

  @moduletag :tmp_dir

  # The first look comes 2 seconds after the start. When it sees a change, the next one comes 0.2 seconds later.
  @look 2_000
  @look_again 200

  setup %{tmp_dir: folder} do
    write(folder, "home/loft/lamp.device", "type: light\nentity: light.loft\n")
    %{files: start(folder, :files)}
  end

  # A second server needs a clock of its own.
  defp start(folder, clock, name \\ nil) do
    start_supervised!({Server, folder: folder, name: name, clock: TestClock.new(clock)},
      id: make_ref()
    )
  end

  defp pass(files, time, clock \\ :files),
    do: TestClock.pass(clock, files, time, fn -> Server.houses(files) end)

  # The id of each device, by room.
  defp devices(files) do
    for house <- Server.houses(files), room <- house.rooms, into: %{} do
      {room.id, for(device <- room.devices, do: device.id)}
    end
  end

  test "success: what is there at the start counts at once", %{files: files} do
    assert devices(files) == %{"home/loft" => ["home/loft/lights", "home/loft/lamp"]}
    assert Server.mistakes(files) == []
  end

  test "success: a new file counts when two looks have seen it", %{files: files, tmp_dir: folder} do
    write(folder, "home/kitchen/roku.device", "type: roku\nentity: media_player.kitchen_roku\n")

    pass(files, @look)
    refute is_map_key(devices(files), "home/kitchen")

    pass(files, @look_again)
    assert devices(files)["home/kitchen"] == ["home/kitchen/roku"]
  end

  test "success: a file that a program saves in two steps counts only as a whole", context do
    %{files: files, tmp_dir: folder} = context
    write(folder, "home/loft/lamp.device", "")
    pass(files, @look)

    write(folder, "home/loft/lamp.device", "type: light\nentity: light.new_lamp\n")
    pass(files, @look_again)
    assert [%{entities: ["light.loft"]}] = lamps(files)

    pass(files, @look_again)
    assert [%{entities: ["light.new_lamp"]}] = lamps(files)
    assert Server.mistakes(files) == []
  end

  defp lamps(files) do
    for house <- Server.houses(files),
        room <- house.rooms,
        %{id: "home/loft/lamp"} = lamp <- room.devices,
        do: lamp
  end

  test "success: a folder that is not there yet is no mistake, and its first file counts",
       context do
    folder = Path.join(context.tmp_dir, "later")

    log =
      capture_log(fn ->
        files = start(folder, :later)
        assert Server.houses(files) == []

        write(folder, "home/loft/lamp.device", "type: light\nentity: light.loft\n")
        pass(files, @look + @look_again, :later)
        assert devices(files) == %{"home/loft" => ["home/loft/lights", "home/loft/lamp"]}
      end)

    refute log =~ folder
  end

  test "failure: the log has a mistake once, and it goes when a person puts it right", context do
    %{files: files, tmp_dir: folder} = context
    write(folder, "home/loft/lamp.device", "tipe: light\nentity: light.loft\n")

    log = capture_log(fn -> pass(files, 3 * @look) end)

    assert [mistake] = Server.mistakes(files)
    message = Mistake.message(mistake)
    assert message == "loft/lamp.device, line 1: a device has no line tipe. Is it type?"
    assert [_before, _after] = String.split(log, message)

    write(folder, "home/loft/lamp.device", "type: light\nentity: light.loft\n")
    pass(files, @look + @look_again)
    assert Server.mistakes(files) == []
  end

  test "success: who subscribed hears of each change, and of nothing else", %{tmp_dir: folder} do
    files = start(folder, :subscribed, __MODULE__.Subscribed)
    :ok = Server.subscribe(__MODULE__.Subscribed)
    pass(files, 3 * @look, :subscribed)
    write(folder, "home/loft/lamp.device", "type: light\nentity: light.loft\nname: Big Lamp\n")
    pass(files, @look + @look_again, :subscribed)

    assert_received {:files, [%{rooms: [%{devices: [_group, %{name: "Big Lamp"}]}]}]}
    refute_received {:files, _houses}
  end

  test "success: with the names of Home Assistant, a thing has its name from there", %{
    tmp_dir: folder
  } do
    files = start(folder, :names, __MODULE__.Names)
    :ok = Server.subscribe(__MODULE__.Names)
    names = %{"light.loft" => "Paper Lantern"}
    for _twice <- 1..2, do: :ok = Server.hear(files, {:names, names})

    assert [%{name: "Paper Lantern"}] = lamps(files)
    assert_received {:files, [_house]}
    refute_received {:files, _houses}
  end

  test "failure: with them, an entity that is not there is a mistake, until it is", %{
    files: files
  } do
    log =
      capture_log(fn ->
        :ok = Server.hear(files, {:names, %{"light.attic" => "Attic"}})
        assert [%{id: "home/loft/lamp"}] = lamps(files)
        assert [_mistake] = Server.mistakes(files)
      end)

    assert log =~ "Home Assistant has no light.loft"
    :ok = Server.hear(files, {:names, %{"light.attic" => "Attic", "light.loft" => "Loft"}})
    assert Server.mistakes(files) == []
  end

  test "failure: a room whose area is not in the inventory is a mistake, until it is", context do
    write(context.tmp_dir, "home/loft/loft.room", "area: Attic\n")
    pass(context.files, @look + @look_again)
    assert Server.mistakes(context.files) == []

    log = capture_log(fn -> assert [_mistake] = with_areas(context.files, ["Loft"]) end)
    assert log =~ "loft/loft.room, line 1: Home Assistant has no area Attic"
    assert with_areas(context.files, ["Loft", "Attic"]) == []
  end

  defp with_areas(files, names) do
    areas = for name <- names, do: %{id: String.downcase(name), name: name}
    :ok = Server.hear(files, {:inventory, %Inventory{areas: areas}})
    Server.mistakes(files)
  end

  describe "what Orac writes" do
    test "success: it counts at once, and all of it together", %{tmp_dir: folder} do
      files = start(folder, :writes, __MODULE__.Writes)
      :ok = Server.subscribe(__MODULE__.Writes)

      assert Server.write(files, [
               {:create, "home/attic/lamp.device", "type: light\nentity: light.attic\n"},
               {:move, "home/loft/lamp.device", "home/attic/old-lamp.device"}
             ]) == [:ok, :ok]

      assert_received {:files, [%{rooms: [%{id: "home/attic"}]}]}
      refute_received {:files, _houses}

      assert devices(files) == %{
               "home/attic" => ["home/attic/lights", "home/attic/lamp", "home/attic/old-lamp"]
             }

      assert folder |> Path.join("home/attic") |> File.ls!() |> Enum.sort() == [
               "lamp.device",
               "old-lamp.device"
             ]

      pass(files, @look + @look_again, :writes)
      refute_received {:files, _houses}
    end

    test "failure: a step that does not work says why, and it stops no other one", %{
      files: files,
      tmp_dir: folder
    } do
      lamp = "home/loft/lamp.device"
      text = File.read!(Path.join(folder, lamp))

      log =
        capture_log(fn ->
          assert Server.write(files, [
                   {:create, lamp, "type: tv\n"},
                   {:change, lamp, "type: tv\n", Folder.mark("another text")},
                   {:create, "../lamp.device", text},
                   {:change, lamp, text <> "name: Big Lamp\n", Folder.mark(text)}
                 ]) == [{:error, :exists}, {:error, :changed}, {:error, :outside}, :ok]
        end)

      assert [%{name: "Big Lamp"}] = lamps(files)
      assert log =~ "Orac left #{lamp} as it is: there is a file with this name already"
      assert log =~ "Orac left #{lamp} as it is: somebody has changed it meanwhile"
      assert log =~ "Orac left ../lamp.device as it is: this is no place for a file of Orac"
    end

    # A program of a person can be in the middle of a file while Orac writes another one.
    test "success: what a person saves at the same moment still needs two looks", %{
      files: files,
      tmp_dir: folder
    } do
      write(folder, "home/kitchen/roku.device", "")
      heater = {"home/loft/heater.device", "type: heater\nentity: switch.loft\n"}
      assert Server.write(files, [Tuple.insert_at(heater, 0, :create)]) == [:ok]
      refute is_map_key(devices(files), "home/kitchen")

      write(folder, "home/kitchen/roku.device", "type: roku\nentity: media_player.roku\n")
      pass(files, @look)
      refute is_map_key(devices(files), "home/kitchen")
      pass(files, @look_again)
      assert devices(files)["home/kitchen"] == ["home/kitchen/roku"]
      assert Server.mistakes(files) == []
    end

    test "success: a file that goes away counts no more", %{files: files, tmp_dir: folder} do
      lamp = "home/loft/lamp.device"
      mark = folder |> Path.join(lamp) |> File.read!() |> Folder.mark()
      assert Server.write(files, [{:delete, lamp, mark}]) == [:ok]
      assert devices(files) == %{}
      refute File.exists?(Path.join(folder, lamp))
    end
  end

  test "failure: when the folder goes away, the house stays as it was", context do
    %{files: files, tmp_dir: folder} = context
    away = folder <> "-away"
    File.rename!(folder, away)
    on_exit(fn -> File.rm_rf!(away) end)

    log = capture_log(fn -> pass(files, 3 * @look) end)

    assert devices(files) == %{"home/loft" => ["home/loft/lights", "home/loft/lamp"]}

    assert [_before, _after] =
             String.split(log, "Nobody can read the files of the house in #{folder}")

    File.rename!(away, folder)
    File.rm!(Path.join(folder, "home/loft/lamp.device"))
    pass(files, @look + @look_again)
    assert devices(files) == %{}
  end
end
