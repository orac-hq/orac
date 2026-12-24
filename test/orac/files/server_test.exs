defmodule Orac.Files.ServerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.Files.{Mistake, Server}
  alias Orac.TestClock

  @moduletag :tmp_dir

  # The first look comes 2 seconds after the start. When it sees a change, the next one comes 0.2 seconds later.
  @look 2_000
  @look_again 200

  setup %{tmp_dir: folder} do
    write(folder, "home/loft/lamp.device", "type: light\nentity: light.loft\n")
    %{files: start(folder)}
  end

  defp start(folder) do
    start_supervised!({Server, folder: folder, name: nil, clock: TestClock.new(:files)},
      id: make_ref()
    )
  end

  defp write(folder, path, text) do
    file = Path.join(folder, path)
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, text)
  end

  defp pass(files, time), do: TestClock.pass(:files, files, time, fn -> Server.houses(files) end)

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
        files = start(folder)
        assert Server.houses(files) == []

        write(folder, "home/loft/lamp.device", "type: light\nentity: light.loft\n")
        pass(files, @look + @look_again)
        assert devices(files) == %{"home/loft" => ["home/loft/lights", "home/loft/lamp"]}
      end)

    refute log =~ "later"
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
