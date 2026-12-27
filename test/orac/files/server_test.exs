defmodule Orac.Files.ServerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Orac.TestFolder
  import Orac.TestInventory

  alias Orac.Files.{Folder, Mistake, Server, Step}
  alias Orac.HomeAssistant.Inventory
  alias Orac.{TestClock, TestFiles}

  @moduletag :tmp_dir

  # The first look comes 2 seconds after the start. When it sees a change, the next one comes 0.2 seconds later.
  @look 2_000
  @look_again 200

  # After a change by a person, the files have to stay the same for so long before Orac does something by itself.
  @quiet 10_000

  setup %{tmp_dir: folder} do
    write(folder, "home/loft/lamp.device", "type: light\nentity: light.loft\n")
    %{files: start(folder, :files)}
  end

  # A second server needs a clock of its own.
  defp start(folder, clock, name \\ nil, more \\ []) do
    options = [folder: folder, name: name, clock: TestClock.new(clock)] ++ more
    start_supervised!({Server, options}, id: clock)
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
             ]) == :ok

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

    test "invariant: when the answer comes, all files are on the disk, with their names", %{
      files: files,
      tmp_dir: folder
    } do
      steps = [
        {:create, "home/den/fan.device", "type: light\nentity: switch.fan\n"},
        {:create, "home/den/tree.device", "type: light\nentity: switch.tree\n"},
        {:delete, "home/loft/lamp.device", Folder.mark("type: light\nentity: light.loft\n")}
      ]

      write = fn -> assert Server.write(files, steps) == :ok end
      den = Path.join(folder, "home/den")

      # A file whose text is not on the disk could be empty after a power cut.
      new =
        for name <- ~w(fan.device tree.device),
            step <- [{:kept, "#{den}/.#{name}.new"}, {:named, "#{den}/#{name}"}],
            do: step

      # Each folder only once, after the last step.
      places = for one <- ["", "home", "home/den", "home/loft"], do: Path.join(folder, one)
      {first, last} = files |> on_disk([:kept, :named], write) |> Enum.split(length(new))
      assert first == new
      assert Enum.sort(last) == for(place <- places, do: {:kept, place})
    end

    test "failure: a step that does not work says why, and nothing comes after it", %{
      files: files,
      tmp_dir: folder
    } do
      lamp = "home/loft/lamp.device"
      text = File.read!(Path.join(folder, lamp))
      named = {:change, lamp, text <> "name: Big Lamp\n", Folder.mark(text)}

      log =
        capture_log(fn ->
          for {wrong, reason} <- [
                {{:create, lamp, "type: tv\n"}, :exists},
                {{:change, lamp, "type: tv\n", Folder.mark("another text")}, :changed},
                {{:create, "../lamp.device", text}, Step.trouble(:outside)}
              ] do
            assert Server.write(files, [wrong, named]) == {:error, reason}
          end

          assert [%{name: "Lamp"}] = lamps(files)
          assert Server.write(files, [named, {:create, lamp, text}]) == {:error, :exists}
          assert [%{name: "Big Lamp"}] = lamps(files)
        end)

      assert log =~ "Orac left #{lamp} as it is: there is a file with this name already"
      assert log =~ "Orac left #{lamp} as it is: somebody has changed it meanwhile"
      assert log =~ "Orac left ../lamp.device as it is: this is no place for a file of Orac"
    end

    test "failure: when one of the files has another text by now, Orac takes no step", context do
      %{files: files, tmp_dir: folder} = context
      new = {:create, "home/loft/fan.device", "type: light\nentity: switch.fan\n"}
      lamp = "home/loft/lamp.device"

      for old <- [{:delete, lamp, "an old mark"}, {:change, lamp, "type: tv\n", "an old mark"}] do
        log = capture_log(fn -> assert Server.write(files, [new, old]) == {:error, :changed} end)
        assert log =~ "Orac left #{lamp} as it is: somebody has changed it meanwhile"
        assert File.ls!(Path.join(folder, "home/loft")) == ["lamp.device"]
      end
    end

    # A program of a person can be in the middle of a file while Orac writes another one.
    test "success: what a person saves at the same moment still needs two looks", %{
      files: files,
      tmp_dir: folder
    } do
      write(folder, "home/kitchen/roku.device", "")
      heater = {"home/loft/heater.device", "type: heater\nentity: switch.loft\n"}
      assert Server.write(files, [Tuple.insert_at(heater, 0, :create)]) == :ok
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
      assert Server.write(files, [{:delete, lamp, mark}]) == :ok
      assert devices(files) == %{}
      refute File.exists?(Path.join(folder, lamp))
    end
  end

  describe "with a memory" do
    @describetag :capture_log
    @areas [{"loft", "Loft"}, {"attic", "Attic"}]
    @lamp thing("light.loft_lamp", "Loft Lamp", "loft")
    @lamp_file "type: light\nentity: light.loft_lamp\n"
    @first %{"home/loft/lamp.device" => @lamp_file, "home/attic/attic.room" => "area: Attic\n"}
    @moved %{"home/attic/lamp.device" => @lamp_file, "home/loft/loft.room" => "area: Loft\n"}

    setup %{tmp_dir: tmp} do
      %{config: Path.join(tmp, "config"), memory: Path.join(tmp, "data/files.json")}
    end

    defp follow(context, clock), do: start(context.config, clock, nil, memory: context.memory)

    defp hear(files, things, areas \\ @areas, removed \\ []),
      do: TestFiles.hear(files, areas, things, removed)

    defp on_the_disk(context), do: TestFiles.on_the_disk(context.config)

    test "success: a house with no file gets its first ones, and it is there at once", context do
      files = follow(context, :new)
      assert [%{name: "Home", rooms: [attic, loft]}] = hear(files, [@lamp])
      assert {attic.name, loft.name} == {"Attic", "Loft"}
      assert %{id: "home/loft/lamp", name: "Lamp"} = List.last(loft.devices)
      assert on_the_disk(context) == @first
      assert Server.mistakes(files) == []
      assert Server.missing(files) == %{}
    end

    # After a power cut between the two, Orac would take such a file for one that a person has deleted.
    test "invariant: a file that Orac writes by itself is on the disk before Orac remembers it",
         context do
      files = follow(context, :new)
      steps = on_disk(files, [:kept, :named], fn -> hear(files, [@lamp]) end)

      for path <- Map.keys(@first) do
        file = Path.join(context.config, path)
        order = [{:named, file}, {:kept, Path.dirname(file)}, {:named, context.memory}]
        assert Enum.filter(steps, &(&1 in order)) == order
      end
    end

    test "success: after a new start nothing changes, and what changed meanwhile counts",
         context do
      files = follow(context, :before)
      hear(files, [@lamp])
      stop_supervised!(:before)
      before = stat(context.config, "home/loft/lamp.device")

      files = follow(context, :again)
      hear(files, [@lamp])
      assert stat(context.config, "home/loft/lamp.device") == before
      stop_supervised!(:again)

      files = follow(context, :later)
      hear(files, [%{@lamp | area: "attic"}])
      assert on_the_disk(context) == Map.put(@moved, "home/attic/attic.room", "area: Attic\n")
    end

    test "success: before a stop, Orac finishes the files, and it knows them as its own after that",
         context do
      files = follow(context, :stops)
      :ok = Server.hear(files, {:names, %{"light.loft_lamp" => "Loft Lamp"}})
      :ok = Server.hear(files, {:inventory, inventory(@areas, [@lamp])})
      stop_supervised!(:stops)
      assert on_the_disk(context) == @first

      files = follow(context, :later)
      hear(files, [%{@lamp | used?: false}])
      refute is_map_key(on_the_disk(context), "home/loft/lamp.device")
    end

    test "success: Orac does nothing by itself until a person has been ready for a time",
         context do
      files = follow(context, :person)
      hear(files, [@lamp])
      File.rm!(Path.join(context.config, "home/loft/lamp.device"))
      pass(files, @look + @look_again, :person)

      # News from Home Assistant wait too.
      hear(files, [@lamp, thing("switch.loft_fan", "Loft Fan", "loft")])
      pass(files, @quiet - 1, :person)
      write(context.config, "home/loft/fan.device", "type: switch\nentity: switch.loft_fan\n")
      pass(files, @quiet - 1, :person)
      refute is_map_key(on_the_disk(context), "home/loft/lamp.device")

      pass(files, @look + @look_again, :person)
      assert on_the_disk(context)["home/loft/lamp.device"] == @lamp_file
      assert on_the_disk(context)["home/loft/fan.device"] =~ "type: switch"
    end

    test "success: Orac looks at the disk before it writes, because a person can be quicker",
         context do
      files = follow(context, :quick)
      own = "name: Lantern\n" <> @lamp_file
      write(context.config, "home/loft/lantern.device", own)
      hear(files, [@lamp])
      assert on_the_disk(context) == %{"home/loft/lantern.device" => own}

      pass(files, @look + @look_again + @quiet, :quick)

      assert on_the_disk(context) == %{
               "home/loft/lantern.device" => own,
               "home/attic/attic.room" => "area: Attic\n"
             }
    end

    test "success: after a change on a page, Orac follows at once", context do
      files = follow(context, :page)
      hear(files, [@lamp])
      delete = {:delete, "home/loft/lamp.device", Folder.mark(@lamp_file)}
      assert Server.write(files, [delete]) == :ok
      assert on_the_disk(context) == @first
      assert Server.houses(files) != []
    end

    test "success: it waits when a person is busy in the folder at the same time", context do
      files = follow(context, :both)
      hear(files, [@lamp])
      write(context.config, "home/attic/attic.orac", "Off\n")
      pass(files, @look + @look_again, :both)

      delete = {:delete, "home/loft/lamp.device", Folder.mark(@lamp_file)}
      assert Server.write(files, [delete]) == :ok
      refute is_map_key(on_the_disk(context), "home/loft/lamp.device")
      pass(files, @quiet, :both)
      assert on_the_disk(context)["home/loft/lamp.device"] == @lamp_file
    end

    test "success: a new plug works as soon as Home Assistant says that it is an outlet",
         context do
      files = follow(context, :outlet)
      plug = thing("switch.loft_plug", "Loft Plug", "loft")
      outlet? = fn houses -> List.last(List.last(hd(houses).rooms).devices).outlet? end

      refute outlet?.(hear(files, [plug]))
      assert outlet?.(hear(files, [%{plug | class: "outlet"}]))
      assert on_the_disk(context)["home/loft/plug.device"] == "entity: switch.loft_plug\n"
    end

    test "failure: a wrong name for an input of an LG TV has a message as soon as the TV says its names",
         context do
      input = "type: lg-tv\nentity: media_player.loft_tv\ninputs:\n  HDMI 1: Roku\n"
      write(context.config, "home/loft/tv.device", input)
      tv = thing("media_player.loft_tv", "Loft TV", "loft", integration: "webostv")
      files = follow(context, :lg)
      houses = hear(files, [tv])
      assert Server.mistakes(files) == []

      assert hear(files, [%{tv | inputs: ["HDMI 1", "Live TV"]}]) == houses

      assert Enum.map(Server.mistakes(files), &Mistake.message/1) == [
               "loft/tv.device, line 4: this TV has no input Roku. Write one of its names: HDMI 1, Live TV"
             ]
    end

    test "success: who shows the files hears when a thing gets another area, also with the same files",
         context do
      write(context.config, "home/loft/loft.room", "area: Loft\n")
      write(context.config, "home/den/lamp.device", @lamp_file)
      files = start(context.config, :rooms, __MODULE__.Rooms, memory: context.memory)
      hear(files, [@lamp])
      :ok = Server.subscribe_to_files(__MODULE__.Rooms)
      hear(files, [%{@lamp | integration: "hue"}])
      refute_received :files_changed

      hear(files, [%{@lamp | area: "attic"}])
      assert_received :files_changed

      assert %{inventory: %{things: [%{area: "attic"}]}, memory: %{things: %{}}} =
               Server.now(files)

      assert on_the_disk(context)["home/den/lamp.device"] == @lamp_file
    end

    test "invariant: a new name of an area is no mistake, also the second one", context do
      files = follow(context, :renamed)

      log =
        capture_log(fn ->
          for name <- ~w(Loft Studio Atelier), do: hear(files, [@lamp], [{"loft", name}])
        end)

      assert on_the_disk(context)["home/loft/loft.room"] == "area: Atelier\n"
      refute log =~ ~r/no area (Loft|Studio|Atelier)/
    end

    # Home Assistant can have just started, or somebody has connected another one.
    test "invariant: an empty list of areas, or a shorter one, takes no file away", context do
      files = follow(context, :areas)
      hear(files, [@lamp])
      hear(files, [], [])
      assert on_the_disk(context) == @first
      hear(files, [%{@lamp | area: nil}], [{"attic", "Attic"}])
      assert on_the_disk(context) == @first
    end

    test "success: after a person has removed an area, its files go, also when Orac has to wait",
         context do
      files = follow(context, :removed)
      hear(files, [@lamp])
      write(context.config, "home/attic/attic.room", "area: Attic\nname: Up There\n")
      pass(files, @look + @look_again, :removed)

      hear(files, [%{@lamp | area: nil}], [], ["loft"])
      hear(files, [%{@lamp | area: nil}], [], ["attic"])
      assert on_the_disk(context)["home/loft/lamp.device"] == @lamp_file
      pass(files, @quiet, :removed)
      assert on_the_disk(context) == %{"home/attic/attic.room" => "area: Attic\nname: Up There\n"}
    end

    # Home Assistant says only once that somebody has removed a thing.
    test "success: the file of a removed thing goes as soon as Orac can read all files again",
         context do
      files = follow(context, :unreadable)
      hear(files, [@lamp])
      write(context.config, "home/attic/notes.device", <<255>>)
      pass(files, @look + @look_again + @quiet, :unreadable)
      hear(files, [], @areas, [@lamp.entity])
      assert on_the_disk(context)["home/loft/lamp.device"] == @lamp_file

      File.rm!(Path.join(context.config, "home/attic/notes.device"))
      pass(files, @look + @look_again + @quiet, :unreadable)
      refute is_map_key(on_the_disk(context), "home/loft/lamp.device")
    end

    test "success: the file of a removed thing goes as soon as Orac may delete it", context do
      files = follow(context, :not_deleted)
      hear(files, [@lamp])
      loft = Path.join(context.config, "home/loft")
      read_only(loft)
      hear(files, [], @areas, [@lamp.entity])
      assert on_the_disk(context)["home/loft/lamp.device"] == @lamp_file

      File.chmod!(loft, 0o700)
      hear(files, [thing("sensor.loft", "Loft", "loft")])
      refute is_map_key(on_the_disk(context), "home/loft/lamp.device")
    end

    test "success: an area that is there again before Orac is ready keeps its files", context do
      files = follow(context, :again)
      hear(files, [@lamp])
      write(context.config, "home/attic/attic.orac", "Off\n")
      pass(files, @look + @look_again, :again)
      hear(files, [%{@lamp | area: nil}], [], ["loft"])
      hear(files, [@lamp], @areas)
      pass(files, @quiet, :again)
      assert on_the_disk(context) == Map.put(@first, "home/attic/attic.orac", "Off\n")
    end

    # The log also has the lines of every other test that runs in this moment. So no other test has a thing with this name.
    test "success: with a folder that is read-only, the house is there, and the text of each file",
         context do
      lantern = %{@lamp | name: "Storm Lantern"}
      {text, other} = Map.pop!(@first, "home/loft/lamp.device")
      first = Map.put(other, "home/loft/storm-lantern.device", text)
      File.mkdir_p!(context.config)
      File.chmod!(context.config, 0o500)
      on_exit(fn -> File.chmod!(context.config, 0o700) end)
      files = follow(context, :read_only)

      log = capture_log(fn -> assert [%{rooms: [_loft, _attic]}] = hear(files, [lantern]) end)
      assert log =~ "home/loft/storm-lantern.device"
      assert Server.missing(files) == first
      assert on_the_disk(context) == %{}
      assert Server.mistakes(files) == []

      # The next news say nothing new.
      sensor = thing("sensor.loft", "Loft", "loft")
      refute capture_log(fn -> hear(files, [lantern, sensor]) end) =~ "storm-lantern"

      File.chmod!(context.config, 0o700)
      hear(files, [lantern])
      assert on_the_disk(context) == first
      assert Server.missing(files) == %{}
    end

    # On Linux, a network drive that is away leaves its folder there, with nothing in it.
    test "failure: into the empty folder of a drive that is away, Orac writes no file", context do
      files = follow(context, :drive)
      hear(files, [@lamp])
      away = context.config <> "-away"
      File.rename!(context.config, away)
      File.mkdir!(context.config)

      desk = thing("light.desk", "Desk Lamp", "loft")
      pass(files, @quiet + 3 * @look, :drive)
      assert [%{rooms: [_attic, %{id: "home/loft"}]}] = hear(files, [@lamp, desk])
      pass(files, @quiet + 3 * @look, :drive)
      assert File.ls!(context.config) == []

      File.rmdir!(context.config)
      File.rename!(away, context.config)
      pass(files, @quiet + 3 * @look, :drive)

      assert on_the_disk(context) ==
               Map.put(@first, "home/loft/desk-lamp.device", "type: light\nentity: light.desk\n")
    end

    # A person can write there from another computer.
    test "invariant: what Orac could not write is there also while nobody can read one of the files",
         context do
      File.mkdir_p!(context.config)
      read_only(context.config)
      files = follow(context, :still_missing)
      hear(files, [@lamp])
      assert Server.missing(files) == @first

      File.chmod!(context.config, 0o700)
      write(context.config, "notes.device", <<255>>)
      File.chmod!(context.config, 0o500)
      pass(files, @look + @look_again + @quiet, :still_missing)
      assert Server.missing(files) == @first
    end

    test "success: who shows what waits for a person hears of each change", context do
      files = start(context.config, :waiting, __MODULE__.Waiting, memory: context.memory)
      hear(files, [@lamp])
      :ok = Server.subscribe_to_files(__MODULE__.Waiting)
      assert Server.waiting(files) == []

      hear(files, [@lamp, thing("light.new", "New One", nil)])
      assert_received :files_changed
      assert [%{entity: "light.new", name: "New One", room: nil}] = Server.waiting(files)
      assert Server.now(files).waiting == Server.waiting(files)

      hear(files, [%{@lamp | integration: "hue"}, thing("light.new", "New One", nil)])
      refute_received :files_changed

      hear(files, [@lamp, thing("light.new", "New One", "attic")])
      assert_received :files_changed
      assert Server.waiting(files) == []
    end

    test "success: what Orac changes in Home Assistant counts at once, and it says why it could not",
         context do
      files = follow(context, :moves)
      hear(files, [@lamp])
      change = %{things: [@lamp], others: [], area: %{id: "attic", name: "Attic"}}

      assert Server.move(files, change, fn _type, _fields -> {:error, :down} end) ==
               {:error, "Home Assistant does not answer."}

      assert on_the_disk(context) == @first

      assert Server.move(files, change, fn _type, _fields -> {:ok, %{}} end) ==
               {:ok, "home/attic"}

      assert on_the_disk(context) == Map.put(@moved, "home/attic/attic.room", "area: Attic\n")
      assert Server.room_of(files, @lamp.entity) == "home/attic"
    end

    # Home Assistant can still have older lists on their way.
    test "invariant: older news do not undo what Orac has changed, and newer ones count",
         context do
      files = follow(context, :older)
      fan = thing("light.fan", "Fan", nil)
      older = %{inventory(@areas, [@lamp, fan]) | asked: System.monotonic_time()}
      :ok = Server.hear(files, {:inventory, older})
      yes = fn _type, _fields -> {:ok, %{"area_id" => "den"}} end
      den = %{id: nil, name: "Den"}

      assert {:ok, "home/attic"} =
               Server.move(files, %{things: [@lamp], others: [], area: hd(tl(older.areas))}, yes)

      assert {:ok, "home/den"} =
               Server.move(files, %{things: [fan], others: [], area: den}, yes)

      there = on_the_disk(context)
      named = %{older | things: [%{@lamp | integration: "hue"}, fan]}
      for news <- [older, named], do: :ok = Server.hear(files, {:inventory, news})

      assert for(one <- [@lamp, fan], do: Server.room_of(files, one.entity)) ==
               ["home/attic", "home/den"]

      assert on_the_disk(context) == there

      # A person has put the lamp back meanwhile.
      newer = inventory(@areas ++ [{"den", "Den"}], [@lamp, %{fan | area: "den"}])
      :ok = Server.hear(files, {:inventory, %{newer | asked: System.monotonic_time()}})

      assert for(one <- [@lamp, fan], do: Server.room_of(files, one.entity)) ==
               ["home/loft", "home/den"]

      assert on_the_disk(context)["home/loft/lamp.device"] == @lamp_file
    end

    test "success: a plug has the name of its device, also on the page", context do
      files = follow(context, :plug)

      plug =
        thing("switch.desk_lamp_socket", "Desk Lamp Socket", "loft", device: "1", class: "outlet")

      named = %{plug | name: "Desk Lamp"}
      :ok = Server.hear(files, {:names, %{plug.entity => plug.name}})
      :ok = Server.hear(files, {:inventory, inventory([{"loft", "Loft"}], [named])})

      assert [%{rooms: [%{devices: [%{name: "Desk Lamp"}]}]}] = Server.houses(files)

      assert %{"home/loft/desk-lamp.device" => "entity: switch.desk_lamp_socket\n"} =
               on_the_disk(context)
    end
  end

  test "invariant: without a memory, Orac writes nothing by itself", %{
    files: files,
    tmp_dir: folder
  } do
    before = Folder.read(folder)
    names = %{"light.loft" => "Loft", "light.attic" => "Attic"}
    :ok = Server.hear(files, {:names, names})
    things = [thing("light.attic", "Attic", "attic")]
    :ok = Server.hear(files, {:inventory, inventory([{"attic", "Attic"}], things, ["loft"])})
    pass(files, @look + @quiet)
    assert Folder.read(folder) == before
  end

  # Then a lamp with no room gets no file, so nobody has to say where it is.
  test "success: without a memory, only a switch with a file waits for a person", context do
    %{files: files, tmp_dir: folder} = context
    write(folder, "home/loft/fan.device", "entity: switch.fan\n")
    pass(files, @look + @look_again)
    assert [%{id: "home/loft/fan", what?: true}] = Server.waiting(files)

    things = [thing("light.new", "New One", nil), thing("switch.fan", "Fan", nil)]
    :ok = Server.hear(files, {:inventory, inventory([], things)})
    assert [%{id: "home/loft/fan"}] = Server.waiting(files)
  end

  test "success: a thing of Home Assistant has the room of its area, and none before the news of it",
       %{files: files} do
    puck = "assist_satellite.puck"
    assert Server.room_of(files, puck) == nil

    news = inventory([{"loft", "Loft"}], [thing(puck, "Puck", "loft")])
    :ok = Server.hear(files, {:inventory, news})
    assert Server.room_of(files, puck) == "home/loft"
  end

  # The room has a name of its own, so only the lamp says which area it is.
  test "success: a thing loses the name of its area as soon as it is there in Home Assistant",
       %{files: files, tmp_dir: folder} do
    write(folder, "home/loft/loft.room", "name: Den\n")
    pass(files, @look + @look_again)
    :ok = Server.hear(files, {:names, %{"light.loft" => "Studio Lamp"}})

    for {area, name} <- [{nil, "Studio Lamp"}, {"studio", "Lamp"}] do
      news = inventory([{"studio", "Studio"}], [thing("light.loft", "Studio Lamp", area)])
      :ok = Server.hear(files, {:inventory, news})
      assert {^area, [%{name: ^name}]} = {area, lamps(files)}
    end
  end

  test "success: it says whether Home Assistant has told what it has, also when that is nothing",
       %{files: files} do
    refute Server.heard?(files)
    :ok = Server.hear(files, {:inventory, inventory([], [])})
    assert Server.heard?(files)
  end

  test "success: it knows the voice devices with their rooms, and none before the news of them",
       %{files: files} do
    assert Server.voice_devices(files) == {:error, :not_known}
    puck = thing("assist_satellite.puck", "Puck", "loft", device: "puck", integration: "esphome")
    :ok = Server.hear(files, {:inventory, inventory([{"loft", "Loft"}], [puck])})

    assert Server.voice_devices(files) ==
             {:ok,
              [
                %{
                  device: "puck",
                  room: "home/loft",
                  satellite: "assist_satellite.puck",
                  speakers: [],
                  timers: nil,
                  ringing: nil,
                  steady: []
                }
              ]}
  end

  test "success: who subscribed hears of the voice devices each time that they or their rooms change",
       %{tmp_dir: folder} do
    files = start(folder, :voice, __MODULE__.Voice)
    :ok = Server.subscribe(__MODULE__.Voice)
    puck = thing("assist_satellite.puck", "Puck", "loft", device: "puck", integration: "esphome")
    lamp = thing("light.new", "New Lamp", "den")

    # Another thing, and a file that has nothing to do with it, change nothing there. A file can also put it into another room.
    changes = [
      {"home/loft", fn -> Server.hear(files, {:inventory, in_two_areas([puck])}) end},
      {:the_same, fn -> Server.hear(files, {:inventory, in_two_areas([puck, lamp])}) end},
      {"home/den",
       fn -> Server.hear(files, {:inventory, in_two_areas([%{puck | area: "den"}])}) end},
      {:the_same, fn -> write_now(files, "home/loft/hall.device", "type: tv\nname: Hall\n") end},
      {"home/attic", fn -> write_now(files, "home/attic/attic.room", "area: Den\n") end}
    ]

    for {room, change} <- changes do
      change.()
      _until_then = Server.houses(files)
      assert rooms_told() == List.wrap(if room != :the_same, do: room)
    end
  end

  defp in_two_areas(things), do: inventory([{"loft", "Loft"}, {"den", "Den"}], things)
  defp write_now(files, path, text), do: :ok = Server.write(files, [{:create, path, text}])

  # The room of the one voice device, in each message since the last time.
  defp rooms_told do
    receive do
      {:voice_devices, [%{satellite: "assist_satellite.puck", room: room}]} ->
        [room | rooms_told()]
    after
      0 -> []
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

  test "failure: when nothing is left in the folder, the house stays as it was, and takes no new file",
       context do
    %{files: files, tmp_dir: folder} = context
    before = Server.houses(files)
    File.rm_rf!(Path.join(folder, "home"))
    write(folder, ".DS_Store", "")

    log = capture_log(fn -> pass(files, 3 * @look) end)
    reason = "the house in #{folder}: there is nothing in it now"
    assert [_before, _after] = String.split(log, reason)

    capture_log(fn ->
      new = {:create, "home/den/tv.device", "type: tv\nentity: media_player.den\n"}
      no_file = "Orac cannot write this file: no such file or directory."
      assert Server.write(files, [new]) == {:error, no_file}
    end)

    assert File.ls!(folder) == [".DS_Store"]
    assert Server.houses(files) == before
  end
end
