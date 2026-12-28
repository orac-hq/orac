defmodule Orac.EditorTest do
  use ExUnit.Case, async: true

  import Orac.TestFiles, except: [hear: 3]
  import Orac.TestFolder
  import Orac.TestInventory

  alias Orac.{Editor, TestFiles}
  alias Orac.Files.{Folder, Server}

  @moduletag :tmp_dir
  @moduletag :capture_log

  @admin %{administrator?: true}
  @lamp "type: light\nentity: light.loft\n"
  @files %{
    "home/Loft/lamp.device" => @lamp,
    "home/Loft/tv.device" => "type: samsung-tv\nentity: media_player.loft\n",
    "home/Loft/activities/watch.activity" => "remote: tv\nstart:\n  - tv: On\n",
    "home/Loft/activities/watch.orac" => "Off\n"
  }

  setup %{tmp_dir: tmp} = context do
    folder = Path.join(tmp, "config")
    write(folder, context[:files] || @files)
    if context[:read_only], do: read_only(Path.join(folder, "home/Loft"))
    memory = if context[:follows], do: Path.join(tmp, "files.json")
    %{files: start(folder, memory: memory), folder: folder}
  end

  defp mark(path), do: Folder.mark(@files[path])

  # The place of each thing, by its id.
  defp things(files) do
    for %{things: things} <- Editor.all(files).places, one <- things, do: {one.id, one.place}
  end

  describe "read" do
    test "success: all files, by their rooms, and the text of one with its mark", %{files: files} do
      assert things(files) == [
               {"home/loft/watch", :on_page},
               {"home/loft/lamp", :on_page},
               {"home/loft/tv", :on_page}
             ]

      assert Editor.read("home/Loft/lamp.device", files) ==
               {:ok,
                %{
                  path: "home/Loft/lamp.device",
                  text: @lamp,
                  mark: mark("home/Loft/lamp.device")
                }}
    end

    test "success: the text is that of the disk, also before the change counts", context do
      path = "home/Loft/lamp.device"
      text = @lamp <> "show: no\n"
      write(context.folder, path, text)

      assert Editor.read(path, context.files) ==
               {:ok, %{path: path, text: text, mark: Folder.mark(text)}}

      assert {"home/loft/lamp", :on_page} in things(context.files)
    end

    test "failure: a file that is gone, and one that nobody can read", context do
      assert Editor.read("home/Loft/fan.device", context.files) == {:error, :changed}

      # It is there, but outside of the folder.
      write(context.folder, "../secret.device", @lamp)
      assert Editor.read("../secret.device", context.files) == {:error, :changed}

      write(context.folder, "home/Loft/fan.device", <<"name: F", 0xFC>>)

      assert Editor.read("home/Loft/fan.device", context.files) ==
               {:error, "Orac cannot read this file. Save it as UTF-8."}
    end

    test "success: a file with a mistake shows, until a person puts it right", context do
      refute Editor.wrong?(context.files)
      write(context.folder, "home/Loft/lamp.device", @lamp <> "colour: red\n")
      pass(context.files)
      assert Editor.wrong?(context.files)
      write(context.folder, "home/Loft/lamp.device", @lamp)
      pass(context.files)
      refute Editor.wrong?(context.files)
    end

    test "success: a person can change the files", %{files: files} do
      refute Editor.all(files).read_only?
    end

    test "failure: a folder that is read-only says so before a person tries", context do
      read_only(context.folder)
      assert Editor.all(context.files).read_only?
    end

    @tag :read_only
    @tag :follows
    test "success: a file that Orac could not write has a text and no mark", %{files: files} do
      hear(files, [thing("light.desk", "Desk", "loft")])

      assert {:ok, %{text: "type: light\nentity: light.desk\n", mark: nil}} =
               Editor.read("home/Loft/desk.device", files)

      assert {"home/loft/desk", :on_page} in things(files)
      assert Editor.save(@admin, "home/Loft/desk.device", "", nil, files) == {:error, :read_only}
      assert Editor.delete(@admin, "home/Loft/desk.device", nil, files) == {:error, :read_only}
    end
  end

  defp hear(files, areas \\ [{"loft", "Loft"}], things), do: TestFiles.hear(files, areas, things)

  describe "save" do
    test "success: the text counts at once, and who subscribed hears of it", context do
      %{files: files, folder: folder} = context
      :ok = Editor.subscribe(files)
      text = @lamp <> "name: Lantern\nshow: no\n"

      assert {:ok, %{path: path, text: ^text, mark: mark}} =
               Editor.save(
                 @admin,
                 "home/Loft/lamp.device",
                 text,
                 mark("home/Loft/lamp.device"),
                 files
               )

      assert_received :files_changed
      refute_received :files_changed
      assert on_the_disk(folder)[path] == text
      assert {"home/loft/lamp", :hidden} in things(files)

      # The mark is good for the next change.
      assert {:ok, _file} = Editor.save(@admin, path, @lamp, mark, files)
      assert on_the_disk(folder) == @files
    end

    test "success: a text with a mistake counts too, and the mistake is there", %{files: files} do
      :ok = Editor.subscribe(files)
      path = "home/Loft/lamp.device"
      assert {:ok, _file} = Editor.save(@admin, path, @lamp <> "colour: red\n", mark(path), files)
      assert [%{path: ^path, line: 3}] = Editor.all(files).mistakes
    end

    test "success: the lines end as they did before", %{files: files, folder: folder} do
      path = "home/Loft/lamp.device"

      assert {:ok, %{text: "type: light\n"}} =
               Editor.save(@admin, path, "type: light\r\n", mark(path), files)

      assert on_the_disk(folder)[path] == "type: light\n"

      write(folder, path, "type: light\r\n")
      pass(files)
      {:ok, %{mark: mark}} = Editor.read(path, files)
      assert {:ok, _file} = Editor.save(@admin, path, "type: light\nask: Off\n", mark, files)
      assert on_the_disk(folder)[path] == "type: light\r\nask: Off\r\n"
    end

    test "failure: nobody writes over a text that they have not seen", context do
      path = "home/Loft/lamp.device"
      before = on_the_disk(context.folder)

      assert Editor.save(@admin, path, "", Folder.mark("another text"), context.files) ==
               {:error, :changed}

      assert Editor.save(@admin, "home/Loft/fan.device", "", mark(path), context.files) ==
               {:error, :changed}

      # Somebody has saved it a moment ago, and Orac has not looked since.
      write(context.folder, path, "type: tv\n")
      assert Editor.save(@admin, path, "", mark(path), context.files) == {:error, :changed}
      assert on_the_disk(context.folder) == Map.put(before, path, "type: tv\n")
    end

    @tag :read_only
    test "failure: Orac may not write there", %{files: files, folder: folder} do
      path = "home/Loft/lamp.device"
      assert Editor.save(@admin, path, "", mark(path), files) == {:error, :read_only}
      assert Editor.save(@admin, {:panel, "home/loft"}, "...", nil, files) == {:error, :read_only}
      assert Editor.delete(@admin, path, mark(path), files) == {:error, :read_only}
      assert on_the_disk(folder) == @files
    end
  end

  describe "the path of a new file" do
    test "success: it is there before anybody saves the file", %{files: files, folder: folder} do
      path = "home/Loft/film-night.device"
      assert Editor.path({:group, "home/loft", "Film night"}, files) == {:ok, path}
      assert on_the_disk(folder) == @files
    end

    test "failure: the trouble is that of a save", %{files: files} do
      assert Editor.path({:group, "home/loft", "Lamp"}, files) == {:error, :exists}

      assert Editor.path({:group, "home/loft", "!?"}, files) ==
               {:error, "Give it a name with letters."}
    end
  end

  describe "save a new file" do
    for {new, path} <- [
          {{:group, "home/loft", "Reading"}, "home/Loft/reading.device"},
          {{:group, "home", "Lamps"}, "home/anywhere/lamps.device"},
          {{:activity, "home/loft", "Watch TV"}, "home/Loft/activities/watch-tv.activity"},
          {{:activity, "home", "Off"}, "home/activities/off.activity"},
          {{:panel, "home/loft/lamp"}, "home/Loft/lamp.orac"},
          {{:panel, "home/loft"}, "home/Loft/Loft.orac"},
          {{:panel, "home"}, "home/home.orac"},
          {{:type_panel, "light"}, "meta/types/light.orac"}
        ] do
      test "success: #{inspect(new)} goes to #{path}", %{files: files, folder: folder} do
        assert {:ok, %{path: unquote(path), text: "...\n", mark: mark}} =
                 Editor.save(@admin, unquote(Macro.escape(new)), "...\r\n", nil, files)

        assert on_the_disk(folder) == Map.put(@files, unquote(path), "...\n")
        assert Folder.mark("...\n") == mark
      end
    end

    test "success: the file says the name that its own name cannot say", context do
      text = "type: group\ndevices: lamp\n"
      new = {:group, "home/loft", "Film: 1 & 2"}

      assert {:ok, %{path: path, text: with_name}} =
               Editor.save(@admin, new, text, nil, context.files)

      assert path == "home/Loft/film-1-2.device"
      assert with_name == "name: \"Film: 1 & 2\"\n" <> text

      assert [_house, %{things: things}] = Editor.all(context.files).places
      assert "Film: 1 & 2" in Enum.map(things, & &1.name)
      assert Editor.all(context.files).mistakes == []
    end

    test "success: the file of a camera says each name", %{files: files} do
      text = "type: camera\nentity: camera.loft_door\n"

      assert {:ok, %{path: "home/Loft/front-door.device", text: "name: Front Door\n" <> ^text}} =
               Editor.save(@admin, {:camera, "home/loft", "Front Door"}, text, nil, files)
    end

    test "success: a name that the person wrote into the text stays", %{files: files} do
      text = "name: Films\ntype: group\ndevices: lamp\n"

      assert {:ok, %{path: "home/Loft/film-night.device", text: ^text}} =
               Editor.save(@admin, {:group, "home/loft", "FILM night"}, text, nil, files)
    end

    for {new, trouble} <- [
          {{:group, "home/loft", "Lamp"}, :exists},
          {{:group, "home/loft", "watch"}, :exists},
          {{:camera, "home/loft", "Lamp"}, :exists},
          {{:camera, "home/loft", "!?"}, "Give it a name with letters."},
          {{:group, "home/loft", "Loft"}, :exists},
          {{:group, "home", "Loft"}, :exists},
          {{:panel, "home/loft/watch"}, :exists},
          {{:group, "home/attic", "Lamps"}, :changed},
          {{:panel, "home/loft/fan"}, :changed},
          {{:group, "home/loft", "!?"}, "Give it a name with letters."},
          {{:activity, "home/loft", "Off"},
           "Off is the tile that turns the room off. Give it another name."},
          {{:type_panel, "../../light"},
           "Orac cannot write this file: this is no place for a file of Orac."}
        ] do
      test "failure: #{inspect(new)} gives #{inspect(trouble)}", %{files: files, folder: folder} do
        assert Editor.save(@admin, unquote(Macro.escape(new)), "", nil, files) ==
                 {:error, unquote(trouble)}

        assert on_the_disk(folder) == @files
      end
    end
  end

  describe "a camera that no file names" do
    @rooms [{"loft", "Loft"}, {"den", "Den"}]
    @door [device: "door", device_name: "Loft Door"]
    @small thing("camera.door_small", "Loft Door Small", "loft", @door)
    @sharp thing("camera.door_sharp", "Loft Door Sharp", "loft", @door)

    # What the page of this room offers after Home Assistant has said that it has these.
    defp offers(files, things, room \\ "home/loft") do
      hear(files, @rooms, things)
      Editor.example({:camera, room}, files)
    end

    test "success: it has the name of its device, and its text has each of its pictures",
         context do
      text = "type: camera\nentity: camera.door_small\n# entity: camera.door_sharp\n"
      assert offers(context.files, [@small, @sharp]) == {"Loft Door", text}
    end

    test "success: one that is no stream of it comes first, and a hidden one is not there",
         context do
      whole = thing("camera.door", "Loft Door", "loft", [main?: true] ++ @door)
      text = "type: camera\nentity: camera.door\n# entity: camera.door_small\n"
      things = [@small, %{@sharp | used?: false}, whole]
      assert offers(context.files, things) == {"Loft Door", text}
    end

    test "success: the sharp one comes before a small one, whatever Home Assistant has first",
         context do
      text = "type: camera\nentity: camera.door_sharp\n# entity: camera.door_small\n"
      things = [%{@small | lesser?: true}, @sharp]
      assert offers(context.files, things) == {"Loft Door", text}
    end

    for {what, device, name} <- [
          {"that a person has given it", nil, "Loft Door Small"},
          {"with nothing but the name of the room", "Loft", "Camera"},
          {"with no letters", "!?", "Camera"},
          {"that something in the room has already", "Lamp", "Lamp 2"}
        ] do
      test "success: a name #{what} becomes #{name}", %{files: files} do
        assert {unquote(name), "type: camera\n" <> _entity} =
                 offers(files, [%{@small | device_name: unquote(device)}])
      end
    end

    test "success: the room can have another name than its area", context do
      write(context.folder, "home/Loft/Loft.room", "name: Up\narea: Loft\n")
      pass(context.files)

      for name <- ["Loft", "Up"],
          do: assert({"Camera", _} = offers(context.files, [%{@small | device_name: name}]))
    end

    test "success: once a file has one of its pictures, the next camera comes", %{files: files} do
      garden = thing("camera.garden", "Garden", "loft")
      desk = thing("light.desk", "Desk", "loft")
      text = "type: camera\nentity: camera.garden\n"
      assert {"Loft Door", of_the_door} = offers(files, [desk, @small, @sharp, garden])
      refute of_the_door =~ "garden"
      other = "type: camera\nentity: camera.door_sharp\n"
      door = {:camera, "home/loft", "Door"}
      assert {:ok, _file} = Editor.save(@admin, door, other, nil, files)
      assert Editor.example({:camera, "home/loft"}, files) == {"Garden", text}
      garden = {:camera, "home/loft", "Garden"}
      assert {:ok, _file} = Editor.save(@admin, garden, text, nil, files)
      assert Editor.example({:camera, "home/loft"}, files) == nil
    end

    # Its page shows the name of the device. With no line for it, the tile would have the one of the stream.
    test "success: its tile has the name that its page shows", %{files: files} do
      {name, text} = offers(files, [%{@small | device_name: "Way In"}])
      new = {:camera, "home/loft", name}
      assert {:ok, %{text: saved}} = Editor.save(@admin, new, text, nil, files)
      assert saved == "name: Way In\n" <> text
      names = for %{things: things} <- Editor.all(files).places, %{name: name} <- things, do: name
      assert "Way In" in names
    end

    test "success: one with an area is only for that room, and one with none is for each",
         context do
      %{files: files, folder: folder} = context
      write(folder, "home/Den/desk.device", "type: light\nentity: light.desk\n")
      pass(files)
      assert offers(files, [@small], "home/den") == nil
      assert {"Loft Door", _text} = offers(files, [%{@small | area: nil}], "home/den")
      assert {"Loft Door", _text} = offers(files, [%{@small | area: nil}], "home/loft")
    end

    # The page Files shows a room its own camera. So a push there opens that one.
    test "success: one of the room comes before one with no area", %{files: files} do
      tree = thing("camera.tree", "Tree", nil)
      assert {"Loft Door", _text} = offers(files, [tree, @small])
    end

    test "success: the list of all files says in which rooms one waits", %{files: files} do
      cameras = [thing("camera.tree", "Tree", nil), thing("camera.bed", "Bed", "den")]
      hear(files, @rooms, [@small, @sharp | cameras])
      assert Editor.all(files).new_cameras == ["home/loft", "home/den"]
    end

    for {what, more, files} <- [
          {"with no name yet", [name: nil], %{}},
          {"that somebody hides in Home Assistant", [used?: false], %{}},
          {"with a file", [], %{"home/Loft/door.device" => "entity: camera.door_small\n"}},
          {"that nobody wants to see", [],
           %{"home/Loft/door.device" => "entity: camera.door_small\nshow: no\n"}}
        ] do
      test "success: one #{what} waits in no room", %{files: files, folder: folder} do
        hear(files, @rooms, [@small])
        assert Editor.all(files).new_cameras == ["home/loft"]
        write(folder, unquote(Macro.escape(files)))
        pass(files)
        hear(files, @rooms, [Map.merge(@small, Map.new(unquote(more)))])
        assert Editor.all(files).new_cameras == []
      end
    end

    # Home Assistant sends its lists all day, and after each such message an open page reads all files again.
    test "success: who shows the files hears of it, and only when something of it is new", %{
      files: files
    } do
      hear(files, @rooms, [%{@small | name: nil}])
      :ok = Editor.subscribe(files)
      hear(files, @rooms, [@small])
      assert_received :files_changed
      hear(files, @rooms, [@small, thing("sensor.door", "Door", "loft", used?: false)])
      assert_received :files_changed
      hear(files, @rooms, [@small, thing("sensor.door", "Loft Door", "loft", used?: false)])
      refute_received :files_changed
      hear(files, @rooms, [%{@small | used?: false}])
      assert_received :files_changed
    end

    # The rooms and what waits are also for Claude, Siri, and everybody at home.
    test "invariant: only the list of the files has it", %{files: files} do
      houses = hear(files, @rooms, [])
      assert hear(files, @rooms, [@small, %{@sharp | area: nil}]) == houses
      assert Server.waiting(files) == []
    end

    test "failure: the whole house has none, and neither has a room that is not there", context do
      for room <- ["home", "home/attic", ""],
          do: assert({room, offers(context.files, [%{@small | area: nil}], room)} == {room, nil})
    end

    test "failure: nobody knows of one before Home Assistant has said its name", %{files: files} do
      assert Editor.example({:camera, "home/loft"}, files) == nil
      assert offers(files, [%{@small | name: nil}]) == nil
    end

    test "failure: while nobody can read a file, there is none, because it can name the camera",
         context do
      lamp = Path.join(context.folder, "home/Loft/lamp.device")
      File.chmod!(lamp, 0o000)
      on_exit(fn -> File.chmod!(lamp, 0o600) end)
      pass(context.files)
      assert offers(context.files, [@small]) == nil
      assert Editor.all(context.files).new_cameras == []
    end
  end

  describe "delete" do
    test "success: an activity goes with its panel", %{files: files, folder: folder} do
      path = "home/Loft/activities/watch.activity"
      :ok = Editor.subscribe(files)
      assert Editor.delete(@admin, path, mark(path), files) == :ok
      assert_received :files_changed
      refute_received :files_changed

      assert on_the_disk(folder) ==
               Map.take(@files, ["home/Loft/lamp.device", "home/Loft/tv.device"])

      assert Editor.all(files).mistakes == []
    end

    test "success: the panel of a group or of an activity goes along, and that of a device stays",
         context do
      group = "home/Loft/lights.device"
      write(context.folder, group, "type: group\ndevices: lamp\n")

      for name <- ~w(lamp lights),
          do: write(context.folder, "home/Loft/#{name}.orac", "On, Off\n")

      pass(context.files)
      goes = &Editor.goes(&1, context.files)

      assert goes.(group) == [group, "home/Loft/lights.orac"]

      assert goes.("home/Loft/activities/watch.activity") ==
               ["home/Loft/activities/watch.activity", "home/Loft/activities/watch.orac"]

      assert goes.("home/Loft/lamp.device") == ["home/Loft/lamp.device"]
    end

    test "success: a panel goes alone", %{files: files, folder: folder} do
      path = "home/Loft/activities/watch.orac"
      assert Editor.delete(@admin, path, mark(path), files) == :ok
      assert on_the_disk(folder) == Map.delete(@files, path)
    end

    test "failure: with another text by now, nothing goes", %{files: files, folder: folder} do
      path = "home/Loft/activities/watch.activity"
      assert Editor.delete(@admin, path, Folder.mark(""), files) == {:error, :changed}

      assert Editor.delete(@admin, "home/Loft/fan.device", Folder.mark(""), files) ==
               {:error, :changed}

      assert {:error, "Orac cannot write this file: " <> _why} =
               Editor.delete(@admin, "../config.device", Folder.mark(""), files)

      assert on_the_disk(folder) == @files
    end

    # Orac has not seen that change twice, so the text that it knows is still the old one.
    test "failure: when somebody has just changed its panel, the activity stays too", context do
      %{files: files, folder: folder} = context
      changed = Map.put(@files, "home/Loft/activities/watch.orac", "Up\nOff\n")
      write(folder, changed)
      path = "home/Loft/activities/watch.activity"
      assert Editor.delete(@admin, path, mark(path), files) == {:error, :changed}
      assert on_the_disk(folder) == changed
    end

    @tag :follows
    test "success: a thing that Home Assistant has gets a new file at once", context do
      %{files: files, folder: folder} = context
      lamp = "home/Loft/lamp.device"

      hear(files, [
        thing("light.loft", "Paper Lamp", "loft"),
        thing("media_player.loft", "TV", "loft")
      ])

      assert Editor.delete(@admin, lamp, mark(lamp), files) == :ok

      assert on_the_disk(folder) ==
               @files |> Map.delete(lamp) |> Map.put("home/Loft/paper-lamp.device", @lamp)
    end
  end

  describe "a file that comes back after a person has deleted it" do
    @lamp_file "home/Loft/lamp.device"
    @one_lamp [thing("light.loft", "Lamp", "loft")]

    @tag :follows
    test "success: that of a thing that Home Assistant has in the room", %{files: files} do
      hear(files, @one_lamp)
      assert Editor.comes_back?(@lamp_file, files)
    end

    @tag :follows
    test "failure: that of a thing which another file names too", %{files: files, folder: folder} do
      write(folder, "home/Loft/lantern.device", @lamp)
      pass(files)
      hear(files, @one_lamp)
      refute Editor.comes_back?(@lamp_file, files)
    end

    @tag :follows
    test "failure: an activity, and a thing that Home Assistant does not have", %{files: files} do
      hear(files, @one_lamp)
      refute Editor.comes_back?("home/Loft/activities/watch.activity", files)
      refute Editor.comes_back?("home/Loft/tv.device", files)
    end

    # After a change of a person, Orac waits a moment before it writes.
    @tag :follows
    test "failure: a file whose thing is gone, while another thing waits for its first file",
         context do
      %{files: files, folder: folder} = context
      write(folder, "home/Loft/tv.device", "type: samsung-tv\nentity: media_player.tv\n")
      pass(files)
      hear(files, [thing("light.lantern", "Lantern", "loft") | @one_lamp])
      refute Map.has_key?(on_the_disk(folder), "home/Loft/lantern.device")
      refute Editor.comes_back?("home/Loft/tv.device", files)
    end

    # The folder does not say which area it is, so only this file can.
    @tag :follows
    test "success: that of a room whose folder has another name than its area", context do
      %{files: files, folder: folder} = context
      room = "home/Loft/loft.room"
      write(folder, room, "area: Up There\n")
      pass(files)
      hear(files, [{"loft", "Up There"}], @one_lamp)
      assert Editor.comes_back?(room, files)
    end

    @tag :follows
    test "failure: that of a room whose folder has the name of its area", context do
      %{files: files, folder: folder} = context
      room = "home/Loft/loft.room"
      write(folder, room, "name: Up There\n")
      pass(files)
      hear(files, @one_lamp)
      refute Editor.comes_back?(room, files)
    end

    # Orac then writes only the file of the empty room.
    @tag files: %{"home/loft/fan.device" => "type: switch\nentity: switch.fan\n"}
    @tag :follows
    test "failure: that of the last thing in a room, when Home Assistant does not have it", %{
      files: files
    } do
      hear(files, [])
      refute Editor.comes_back?("home/loft/fan.device", files)
    end

    test "failure: with files that do not follow Home Assistant, nothing", %{files: files} do
      hear(files, @one_lamp)
      refute Editor.comes_back?(@lamp_file, files)
    end
  end

  describe "a thing that is in another room in Home Assistant" do
    @both [{"loft", "Loft"}, {"den", "Dad's Den"}]
    @in_the_den thing("light.loft", "Lamp", "den", device: "lamp")

    defp settle(room, files, answer \\ {:error, :down}),
      do: Editor.settle(@admin, "home/Loft/lamp.device", room, files, home_assistant(answer))

    test "success: it is a difference, with the name of the thing and of both rooms", context do
      %{files: files, folder: folder} = context
      assert Editor.all(files).differences == []
      hear(files, @both, [@in_the_den])
      room = %{id: "home/loft", name: "Loft"}
      lamp = %{path: "home/Loft/lamp.device", name: "Lamp", room: room}

      assert Editor.all(files).differences == [
               Map.put(lamp, :there, %{id: "home/dad-s-den", name: "Dad's Den"})
             ]

      write(folder, "home/dad-s-den/dad-s-den.room", "area: Dad's Den\nname: The Den\n")
      pass(files)

      assert Editor.all(files).differences == [
               Map.put(lamp, :there, %{id: "home/dad-s-den", name: "The Den"})
             ]
    end

    test "success: with the room of Home Assistant, the file goes there", context do
      %{files: files, folder: folder} = context
      hear(files, @both, [@in_the_den])
      assert settle("home/dad-s-den", files) == {:ok, "home/dad-s-den/lamp.device"}
      refute_received {_type, _fields}
      assert Editor.all(files).differences == []

      assert on_the_disk(folder) ==
               @files
               |> Map.delete("home/Loft/lamp.device")
               |> Map.put("home/dad-s-den/lamp.device", @lamp)
    end

    test "success: with the room of the file, Home Assistant puts the thing there", context do
      %{files: files, folder: folder} = context
      hear(files, @both, [@in_the_den])
      assert settle("home/loft", files, {:ok, %{}}) == {:ok, "home/Loft/lamp.device"}
      assert_received {"config/device_registry/update", %{device_id: "lamp", area_id: "loft"}}
      refute_received {_type, _fields}
      assert on_the_disk(folder) == @files
      assert Editor.all(files).differences == []

      # Home Assistant tells of it a moment later.
      hear(files, @both, [%{@in_the_den | area: "loft"}])
      assert Editor.all(files).differences == []
    end

    # Home Assistant moves a thing with no name of its own only with its whole device.
    test "success: another thing of the same device stays in its room", context do
      %{files: files, folder: folder} = context
      plug = "home/dad-s-den/plug.device"
      write(folder, plug, "type: switch
entity: switch.plug
")
      pass(files)
      other = thing("switch.plug", "Plug", "den", device: "lamp")
      hear(files, @both, [%{@in_the_den | main?: true}, other])
      assert settle("home/loft", files, {:ok, %{}}) == {:ok, "home/Loft/lamp.device"}
      stays = %{entity_id: "switch.plug", area_id: "den"}
      assert_received {"config/entity_registry/update", ^stays}
      assert_received {"config/device_registry/update", %{device_id: "lamp", area_id: "loft"}}
      refute_received {_type, _fields}
      assert Editor.all(files).differences == []
      assert Map.keys(on_the_disk(folder)) == Enum.sort([plug | Map.keys(@files)])
    end

    # Home Assistant has no area for the loft then. The den needs a file, or else Orac takes the loft for the den.
    defp only_the_den(files, folder) do
      write(folder, "home/den/den.room", "area: Den\n")
      pass(files)
      hear(files, [{"den", "Den"}], [@in_the_den])
    end

    for {text, name} <- [
          {"show: yes\n", "Loft"},
          {"name: Up There\n", "Up There"},
          {"area: Attic\nname: Up\n", "Attic"}
        ] do
      test "success: a room with #{inspect(text)} and no area gets #{name}", %{
        files: files,
        folder: folder
      } do
        write(folder, "home/Loft/loft.room", unquote(text))
        only_the_den(files, folder)
        assert {:ok, _path} = settle("home/loft", files, {:ok, %{"area_id" => "new"}})
        assert_received {"config/area_registry/create", %{name: unquote(name)}}
        assert_received {"config/device_registry/update", %{area_id: "new"}}
        assert Editor.all(files).differences == []

        # Orac finds the room by this name again.
        hear(files, [{"den", "Den"}, {"new", unquote(name)}], [%{@in_the_den | area: "new"}])
        assert Editor.all(files).differences == []
      end
    end

    for {reason, words} <- [
          {:down, "Home Assistant does not answer."},
          {"Name is taken.", "Home Assistant says: Name is taken."},
          {{:unexpected, "KeyError"}, "Home Assistant says: KeyError."}
        ] do
      test "failure: #{inspect(reason)} from Home Assistant is a sentence", context do
        %{files: files, folder: folder} = context
        no = {:error, unquote(reason)}
        hear(files, @both, [@in_the_den])
        assert settle("home/loft", files, no) == {:error, unquote(words)}

        # The same for a new area.
        only_the_den(files, folder)
        assert settle("home/loft", files, no) == {:error, unquote(words)}
        assert on_the_disk(folder) == Map.put(@files, "home/den/den.room", "area: Den\n")
      end
    end

    test "failure: an answer to an older question changes nothing", %{
      files: files,
      folder: folder
    } do
      assert settle("home/loft", files) == {:error, :changed}
      hear(files, @both ++ [{"attic", "Attic"}], [%{@in_the_den | area: "attic"}])
      assert settle("home/dad-s-den", files) == {:error, :changed}
      refute_received {_type, _fields}
      assert on_the_disk(folder) == @files
    end
  end

  # The page of everybody at home has no such right.
  for person <- [%{administrator?: false}, %{}, nil] do
    test "failure: #{inspect(person)} changes nothing", %{files: files, folder: folder} do
      person = unquote(Macro.escape(person))
      path = "home/Loft/lamp.device"
      assert Editor.save(person, path, "", mark(path), files) == {:error, :not_allowed}
      assert Editor.save(person, {:panel, "home"}, "", nil, files) == {:error, :not_allowed}
      assert Editor.delete(person, path, mark(path), files) == {:error, :not_allowed}
      assert Editor.delete(person, path, nil, files) == {:error, :not_allowed}
      assert Editor.settle(person, path, "home/loft", files) == {:error, :not_allowed}
      assert on_the_disk(folder) == @files
    end
  end
end
