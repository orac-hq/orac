defmodule Orac.EditorCheckTest do
  use Orac.HouseCase, async: true

  import Orac.TestFiles, only: [hear: 3, on_the_disk: 1]
  import Orac.TestFolder
  import Orac.TestInventory

  alias Orac.{Editor, TestFiles}
  alias Orac.House.Remote

  @moduletag :tmp_dir
  @moduletag :capture_log

  @lamp "home/loft/lamp.device"
  @tv "home/loft/tv.device"
  @watch "home/loft/activities/watch-tv.activity"
  @files %{
    @lamp => "type: light\nentity: light.loft\n",
    @tv => "type: samsung-tv\nentity: media_player.loft\n",
    @watch => "remote: tv\nstart:\n  - tv: On\n",
    "home/loft/loft.orac" => "Watch TV, Off\n...\n",
    "home/attic/heater.device" => "type: switch\nentity: switch.attic\n"
  }

  # The lamp is on, and everything else is off.
  @reports %{
    "light.loft" => %{state: "on", attributes: %{"supported_color_modes" => ["brightness"]}},
    "remote.loft" => %{state: "off", attributes: %{}},
    "media_player.loft" => %{state: "off", attributes: %{}},
    "switch.attic" => %{state: "off", attributes: %{}}
  }

  setup %{test: test, tmp_dir: tmp} = context do
    folder = Path.join(tmp, "config")
    write(folder, @files)
    memory = if context[:follows], do: Path.join(tmp, "files.json")
    files = TestFiles.start(folder, memory: memory)
    house = Module.concat(test, House)
    start_supervised!({House.Server, name: house, files: files, link: {Orac.HouseCase, self()}})
    for {entity, report} <- @reports, do: say(house, {:state, entity, report})
    say(house, :up)
    %{files: files, folder: folder, house: house}
  end

  defp check(context, what, text, ask \\ &no_answer/1),
    do: Editor.check(what, text, context.files, context.house, ask)

  defp no_answer(_plans), do: {:error, :down}

  # Home Assistant with these states. It tells the test for which rooms somebody asks.
  defp answers(states) do
    test = self()

    fn plans ->
      send(test, {:asked, Enum.map(plans, & &1.id)})
      {:ok, states}
    end
  end

  defp room(check, id), do: Enum.find(check.rooms, &(&1.id == id))
  defp ids(check, room), do: for(device <- room(check, room).devices, do: device.id)

  defp lines(mistakes), do: for(%{path: path, line: line} <- mistakes, do: {path, line})

  defp shown(%{shows: {:device, room, id}} = check),
    do: Enum.find(room(check, room).devices, &(&1.id == id))

  # What Home Assistant has. Before that, nobody knows whether an entity is wrong.
  defp hear_names(files) do
    hear(
      files,
      [{"loft", "Loft"}, {"attic", "Attic"}],
      [
        thing("light.loft", "Paper Lamp", "loft"),
        thing("media_player.loft", "TV", "loft"),
        thing("remote.loft", "TV", "loft", used?: false),
        thing("switch.attic", "Heater", "attic")
      ]
    )
  end

  describe "a text for a file that is there" do
    test "success: with no mistake, the thing is there as it is now", context do
      assert {:ok, check} = check(context, @lamp, @files[@lamp] <> "name: Lantern\n")
      assert %{mistakes: [], others: [], shows: {:device, "home/loft", "home/loft/lamp"}} = check
      assert %{name: "Lantern", state: :on} = shown(check)

      assert %{name: "Attic", devices: [%{name: "Heater", state: :off}]} =
               room(check, "home/attic")
    end

    test "success: a camera has its tile there, and that is only for the page Files", context do
      ask = answers(%{"camera.loft" => %{state: "idle", attributes: %{}}})
      text = "type: camera\nentity: camera.loft\n"
      assert {:ok, check} = check(context, "home/loft/door.device", text, ask)
      assert %{id: "home/loft/door", push: :looks, state: nil} = shown(check)
    end

    test "invariant: nothing of it counts, in the files and in the house", context do
      %{files: files, folder: folder, house: house} = context
      :ok = Editor.subscribe(files)
      rooms = House.rooms(house)
      assert {:ok, %{mistakes: [_wrong | _more]}} = check(context, @lamp, "type: lamp\n")
      assert {:ok, _check} = check(context, @tv, nil)
      assert {:ok, _check} = check(context, {:group, "home/loft", "All"}, "type: group\n")
      assert on_the_disk(folder) == @files
      assert Editor.all(files).mistakes == []
      assert House.rooms(house) == rooms
      refute_received :files_changed
    end

    test "failure: a mistake has its line, and the rest of the text counts", context do
      text = "type: light\nentity: light.loft\nnam: Lantern\nshow: yes\n"
      assert {:ok, check} = check(context, @lamp, text)

      assert [%{path: @lamp, line: 3, fix: "name: Lantern", about: "home/loft/lamp"}] =
               check.mistakes

      assert %{name: "Lamp"} = shown(check)
    end

    test "failure: what a mistake costs is on no page, and neither is what nobody shall see",
         context do
      assert {:ok, %{mistakes: [%{line: 2}], shows: nil} = check} =
               check(context, @lamp, "type: light\nentity: loft\n")

      assert ids(check, "home/loft") == ["home/loft/tv"]
      assert {:ok, hidden} = check(context, @lamp, @files[@lamp] <> "show: no\n")
      assert %{mistakes: [], shows: nil} = hidden
    end

    test "failure: what gets wrong in another file by it is there too, and nothing older",
         context do
      %{files: files, folder: folder} = context
      write(folder, "home/attic/attic.orac", "Heating\n...\n")
      TestFiles.pass(files)
      assert [%{path: "home/attic/attic.orac"}] = Editor.all(files).mistakes

      # A speaker can take the keys of the remote, and it has no On.
      speaker = "type: speaker\nentity: media_player.loft\n"
      assert {:ok, %{mistakes: [], others: others}} = check(context, @tv, speaker)
      assert lines(others) == [{@watch, 3}, {"home/loft/loft.orac", 1}]
    end
  end

  describe "a delete" do
    test "success: the thing is on no page then, and what names it is wrong", context do
      assert {:ok, %{mistakes: [], others: others, shows: nil} = check} = check(context, @tv, nil)

      assert lines(others) == [{@watch, 1}, {@watch, 3}, {"home/loft/loft.orac", 1}]

      assert ids(check, "home/loft") == ["home/loft/lights", "home/loft/lamp"]
    end

    test "success: an activity goes with its panel", context do
      write(context.folder, "home/loft/activities/watch-tv.orac", "Off\n")
      TestFiles.pass(context.files)
      assert {:ok, %{mistakes: [], others: [], rooms: _rooms}} = check(context, @watch, nil)
    end

    @tag :follows
    test "success: the file that Orac then writes by itself counts too", context do
      hear_names(context.files)
      write(context.folder, "home/loft/evening.device", "type: group\ndevices: lamp\n")
      TestFiles.pass(context.files)

      assert {:ok, %{others: [other]} = check} = check(context, @lamp, nil)
      assert %{path: "home/loft/evening.device", line: 2, fix: nil} = other
      assert "home/loft/paper-lamp" in ids(check, "home/loft")
    end
  end

  describe "a thing that was in no room before" do
    @desk "type: light\nentity: light.desk\n"

    test "success: Home Assistant says how it is", context do
      ask = answers(%{"light.desk" => switched("light.desk", "on")})
      assert {:ok, check} = check(context, @lamp, @desk, ask)
      assert %{state: :on} = shown(check)
      assert_received {:asked, ["home/loft"]}
    end

    test "failure: with no answer, it is on no page", context do
      assert {:ok, %{mistakes: [], shows: nil}} = check(context, @lamp, @desk)
    end

    test "invariant: nobody asks for what the house knows, or for what is not there", context do
      hear_names(context.files)
      ask = answers(%{})
      assert {:ok, %{shows: {:device, _loft, _lamp}}} = check(context, @lamp, @files[@lamp], ask)
      assert {:ok, %{mistakes: [%{line: 2}], shows: nil}} = check(context, @lamp, @desk, ask)
      refute_received {:asked, _rooms}
    end
  end

  describe "a text for a new file" do
    test "success: a group is there before anybody has saved it", context do
      new = {:group, "home/loft", "Film: 1 & 2"}
      assert {:ok, %{mistakes: []} = check} = check(context, new, "type: group\ndevices: lamp\n")
      assert %{id: "home/loft/film-1-2", name: "Film: 1 & 2"} = shown(check)
      assert shown(check).members == ["home/loft/lamp"]
    end

    test "failure: its lines count as the person sees them, without the name that Orac adds",
         context do
      new = {:group, "home/loft", "Film: 1 & 2"}
      text = "type: group\ndevices: lamp, radio\nshow: yes\nshow: no\n"
      assert {:ok, %{mistakes: mistakes} = check} = check(context, new, text)
      assert [%{line: 2, about: "home/loft/film-1-2"}, %{line: 4, text: twice}] = mistakes
      assert twice =~ "show is in line 3 already"
      assert shown(check).name == "Film: 1 & 2"
    end

    test "success: an activity has its remote as if it ran", context do
      new = {:activity, "home/loft", "Films"}
      assert {:ok, %{mistakes: []} = check} = check(context, new, "remote: tv\n")
      assert {:activity, "home/loft", remote} = check.shows
      assert %Remote{id: "home/loft/films", name: "Films", state: :on} = remote
      assert remote.keys == remote.has
      assert :home in remote.keys
      assert %{remote: nil} = room(check, "home/loft")
    end

    test "success: one that only turns something off has no key", context do
      new = {:activity, "home/loft", "Good Night"}
      assert {:ok, %{shows: shows}} = check(context, new, "start:\n  - tv: Off\n")
      assert {:activity, "home/loft", %Remote{name: "Good Night", has: [], keys: []}} = shows
    end

    for {what, new, text, shows} <- [
          {"the panel of a thing", {:panel, "home/loft/lamp"}, "Brightness\n",
           {:device, "home/loft", "home/loft/lamp"}},
          {"the panel of another room", {:panel, "home/attic"}, "Heater\n",
           {:room, "home/attic"}},
          {"the panel of a type that nothing has", {:type_panel, "roku"}, "Remote\n", nil}
        ] do
      test "success: #{what} shows what has it", context do
        assert {:ok, %{mistakes: [], shows: unquote(Macro.escape(shows))}} =
                 check(context, unquote(Macro.escape(new)), unquote(text))
      end
    end

    test "success: the panel of a type shows the thing with the most on it", context do
      %{files: files, folder: folder} = context
      shows = fn text -> check(context, {:type_panel, "light"}, text) end
      lamp = {:device, "home/loft", "home/loft/lamp"}
      plug = {:device, "home/attic", "home/attic/fairy-lights"}

      # A lamp in a plug has no level, and the attic comes first.
      write(folder, "home/attic/fairy-lights.device", "type: light\nentity: switch.attic\n")
      TestFiles.pass(files)
      assert {:ok, %{shows: ^lamp}} = shows.("Brightness\n")
      assert {:ok, %{shows: ^plug}} = shows.("On, Off\n")

      # One with a panel of its own does not change.
      write(folder, "home/loft/lamp.orac", "Brightness\n")
      TestFiles.pass(files)
      assert {:ok, %{shows: ^plug}} = shows.("Brightness\n")
    end

    for {new, trouble} <- [
          {{:group, "home/loft", "Lamp"}, :exists},
          {{:panel, "home/loft"}, :exists},
          {{:group, "home/cellar", "Lamps"}, :changed},
          {{:group, "home/loft", ""}, "Give it a name with letters."}
        ] do
      test "failure: #{inspect(new)} gives #{inspect(trouble)}, as when a person saves it",
           context do
        assert check(context, unquote(Macro.escape(new)), "") == {:error, unquote(trouble)}
      end
    end
  end

  # Who takes the files out leaves a folder. With none, it is a drive that is away, and then the rooms stay.
  test "success: with no file at all, there is no room", context do
    File.rm_rf!(context.folder)
    File.mkdir_p!(Path.join(context.folder, "home"))
    TestFiles.pass(context.files)
    assert check(context, @lamp, nil) == {:ok, %{mistakes: [], others: [], rooms: [], shows: nil}}
  end
end
