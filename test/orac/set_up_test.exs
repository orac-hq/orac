defmodule Orac.SetUpTest do
  use ExUnit.Case, async: true

  import Orac.TestFiles, only: [on_the_disk: 1, pass: 1]
  import Orac.TestFolder
  import Orac.TestInventory

  alias Orac.{Files, SetUp, TestFiles}

  @moduletag :tmp_dir
  @moduletag :capture_log

  @admin %{administrator?: true}
  @areas [{"loft", "Loft"}, {"den", "Dad's Den"}]

  @lamp thing("light.lamp", "Lamp", nil, device: "lamp")
  @plugs for n <- 1..2, do: thing("switch.plug_#{n}", "Plug #{n}", nil, device: "strip")
  @fan thing("switch.fan", "Fan", "loft", class: "outlet")
  @fan_file "home/loft/fan.device"

  # Home Assistant has these things, and the first files are there.
  setup %{tmp_dir: tmp} = context do
    folder = Path.join(tmp, "config")
    write(folder, context[:files] || %{"home/loft/loft.room" => "area: Loft\n"})
    files = TestFiles.start(folder, memory: Path.join(tmp, "files.json"))
    TestFiles.hear(files, @areas, [@lamp, @fan | @plugs])
    %{files: files, folder: folder, before: on_the_disk(folder)}
  end

  # Home Assistant, as far as Orac asks it here. The test hears each question.
  defp ask(answer) do
    test = self()

    fn type, fields ->
      send(test, {type, fields})
      answer
    end
  end

  defp put(things, place, files, answer \\ {:ok, %{}}),
    do: SetUp.put(@admin, things, place, files, ask(answer))

  # What waits: the entity and the room of each thing.
  defp waiting(files), do: for(one <- SetUp.all(files), do: {one.entity, one.room})

  # The files that are new, or that have another text.
  defp new(%{folder: folder, before: before}),
    do:
      for({path, text} <- on_the_disk(folder), before[path] != text, into: %{}, do: {path, text})

  defp devices(files) do
    for house <- Files.Server.houses(files),
        place <- [house | house.rooms],
        device <- place.devices,
        do: device.id
  end

  test "success: a thing in no room waits for one, and a plug for a word on what it is", %{
    files: files
  } do
    assert waiting(files) == [
             {"light.lamp", nil},
             {"switch.plug_1", nil},
             {"switch.plug_2", nil},
             {"switch.fan", "home/loft"}
           ]
  end

  describe "where a thing is" do
    test "success: Home Assistant puts its device there, and it has its file at once", context do
      %{files: files} = context
      assert put("light.lamp", "home/loft", files) == {:ok, "home/loft"}
      assert_received {"config/device_registry/update", %{device_id: "lamp", area_id: "loft"}}
      refute_received {_type, _fields}

      assert new(context) == %{"home/loft/lamp.device" => "type: light\nentity: light.lamp\n"}
      assert "home/loft/lamp" in devices(files)
      refute {"light.lamp", nil} in waiting(files)

      # The news of Home Assistant come a moment later, and they say nothing new.
      :ok = SetUp.subscribe(files)
      TestFiles.hear(files, @areas, [%{@lamp | area: "loft"}, @fan | @plugs])
      refute_received :files_changed
    end

    test "success: a new room is a new area", context do
      %{files: files} = context

      assert put("light.lamp", {:new, " Attic "}, files, {:ok, %{"area_id" => "up"}}) ==
               {:ok, "home/attic"}

      assert_received {"config/area_registry/create", %{name: "Attic"}}
      assert_received {"config/device_registry/update", %{device_id: "lamp", area_id: "up"}}
      assert Map.keys(new(context)) == ["home/attic/lamp.device"]
    end

    test "success: the name of an area that is there means that one", %{files: files} do
      assert put("light.lamp", {:new, "dads den"}, files) == {:ok, "home/dad-s-den"}
      assert_received {"config/device_registry/update", %{area_id: "den"}}
      refute_received {_type, _fields}
    end

    @tag files: %{"home/attic/attic.room" => "name: Up There\n"}
    test "success: a room that only the files have gets an area with its name", context do
      %{files: files} = context
      answer = {:ok, %{"area_id" => "up"}}
      assert put("light.lamp", "home/attic", files, answer) == {:ok, "home/attic"}
      assert_received {"config/area_registry/create", %{name: "Up There"}}
      assert "home/attic/lamp" in devices(files)
    end

    test "success: one plug of a strip goes alone, and all of them go with their device", %{
      files: files
    } do
      assert put("switch.plug_1", "home/loft", files) == {:ok, "home/loft"}
      assert_received {"config/entity_registry/update", %{entity_id: "switch.plug_1"}}
      refute_received {_type, _fields}
      assert {"switch.plug_1", "home/loft"} in waiting(files)
      assert {"switch.plug_2", nil} in waiting(files)
    end

    # Such a plug has no name of its own, and Home Assistant moves it only with the whole strip.
    test "success: the first plug of some strips takes the others along that are in no room", %{
      files: files
    } do
      [one, two] = @plugs
      three = thing("switch.plug_3", "Plug 3", nil, device: "strip")
      TestFiles.hear(files, @areas, [%{one | main?: true}, two, three])
      assert put("switch.plug_2", "home/dad-s-den", files) == {:ok, "home/dad-s-den"}
      assert_received {"config/entity_registry/update", %{entity_id: "switch.plug_2"}}
      assert put("switch.plug_1", "home/loft", files) == {:ok, "home/loft"}
      assert_received {"config/device_registry/update", %{device_id: "strip", area_id: "loft"}}
      refute_received {_type, _fields}

      assert waiting(files) == [
               {"switch.plug_2", "home/dad-s-den"},
               {"switch.plug_1", "home/loft"},
               {"switch.plug_3", "home/loft"}
             ]
    end

    test "success: a TV takes its own light along", %{files: files} do
      tv = thing("media_player.tv", "TV", nil, class: "tv", device: "tv")
      glow = thing("light.tv_glow", "TV Glow", nil, device: "tv")
      TestFiles.hear(files, @areas, [tv, glow])
      assert put("media_player.tv", "home/loft", files) == {:ok, "home/loft"}
      assert_received {"config/device_registry/update", %{device_id: "tv", area_id: "loft"}}
      assert waiting(files) == []
      assert "home/loft/tv-glow" in devices(files)
    end

    test "success: several go in one call", %{files: files} do
      both = ["switch.plug_1", "switch.plug_2"]
      assert put(both, "home/loft", files) == {:ok, "home/loft"}
      assert_received {"config/device_registry/update", %{device_id: "strip"}}
      refute_received {_type, _fields}

      assert [{"light.lamp", nil}, {_, "home/loft"}, {_, "home/loft"}, {_, "home/loft"}] =
               waiting(files)
    end

    test "success: what belongs to the whole house has its file there, and no area", context do
      %{files: files} = context
      assert put(["light.lamp", "switch.plug_1"], "home", files) == {:ok, "home"}
      refute_received {_type, _fields}

      assert new(context) == %{
               "home/anywhere/lamp.device" => "type: light\nentity: light.lamp\n",
               "home/anywhere/plug-1.device" => "entity: switch.plug_1\n"
             }

      assert waiting(files) == [
               {"switch.plug_2", nil},
               {"switch.fan", "home/loft"},
               {"switch.plug_1", "home"}
             ]
    end

    test "success: one that nobody wants to see has a file that says so", context do
      %{files: files} = context
      assert put(["light.lamp", "switch.plug_1"], :hidden, files) == {:ok, "home"}
      refute_received {_type, _fields}

      assert new(context) == %{
               "home/anywhere/lamp.device" => "type: light\nentity: light.lamp\nshow: no\n",
               "home/anywhere/plug-1.device" => "entity: switch.plug_1\nshow: no\n"
             }

      assert waiting(files) == [{"switch.plug_2", nil}, {"switch.fan", "home/loft"}]
    end

    test "failure: a room that is gone and a thing that does not wait any more change nothing",
         context do
      for {things, place} <- [
            {"light.lamp", "home/attic"},
            {"light.lamp", "home/loft/fan"},
            {"switch.fan", "home/dad-s-den"},
            {["light.lamp", "light.gone"], "home/loft"},
            {"light.gone", {:new, "Attic"}},
            {[], "home/loft"}
          ],
          do: assert(put(things, place, context.files) == {:error, :changed})

      refute_received {_type, _fields}
      assert new(context) == %{}
    end

    test "failure: a new room needs a name", context do
      assert put("light.lamp", {:new, "  "}, context.files) == {:error, "Give the room a name."}
      refute_received {_type, _fields}
    end

    test "failure: when Home Assistant does not take it, the thing still waits", context do
      %{files: files} = context
      before = waiting(files)

      assert put("light.lamp", "home/loft", files, {:error, :down}) ==
               {:error, "Home Assistant does not answer."}

      assert put("light.lamp", {:new, "Attic"}, files, {:error, "Name is taken."}) ==
               {:error, "Home Assistant says: Name is taken."}

      assert {new(context), waiting(files)} == {%{}, before}
    end

    # The news of that are newer than the change of Orac.
    test "failure: a person can take it out again in the same moment", %{files: files} do
      later = System.monotonic_time() + System.convert_time_unit(60, :second, :native)

      ask = fn _type, _fields ->
        news = %{inventory(@areas, [@lamp, @fan | @plugs]) | asked: later}
        :ok = Files.Server.hear(files, {:inventory, news})
        {:ok, %{}}
      end

      assert SetUp.put(@admin, "light.lamp", "home/loft", files, ask) == {:error, :changed}
      assert {"light.lamp", nil} in waiting(files)
    end

    test "failure: with a folder that is read-only, the house can get no file", context do
      read_only(Path.join(context.folder, "home"))
      assert put("light.lamp", "home", context.files) == {:error, :read_only}
      assert put("light.lamp", :hidden, context.files) == {:error, :read_only}
      assert new(context) == %{}
    end
  end

  describe "what a thing is" do
    for {what, text} <- [
          lamp: "type: light\nentity: switch.fan\n",
          heater: "type: heater\nentity: switch.fan\n",
          stays_on: "type: switch\nentity: switch.fan\nask: Off\n",
          door: "entity: switch.fan\n# It opens a door or a gate.\nshow: no\n",
          other: "type: switch\nentity: switch.fan\n"
        ] do
      test "success: #{inspect(what)} goes into its file, and nobody asks again", context do
        %{files: files} = context
        :ok = SetUp.subscribe(files)
        assert SetUp.say_what(@admin, "home/loft/fan", unquote(what), files) == :ok
        assert_received :files_changed
        assert new(context) == %{@fan_file => unquote(text)}
        refute {"switch.fan", "home/loft"} in waiting(files)
        assert Files.Server.mistakes(files) == []
      end
    end

    @tag files: %{@fan_file => "# Mine\nask: On\nentity: switch.fan\nshow: yes # for now\n"}
    test "success: it takes the place of a line that says something else", context do
      %{files: files, folder: folder} = context
      assert SetUp.say_what(@admin, "home/loft/fan", :stays_on, files) == :ok

      assert on_the_disk(folder)[@fan_file] ==
               "type: switch\n# Mine\nask: Off\nentity: switch.fan\nshow: yes # for now\n"
    end

    @tag files: %{@fan_file => "ask:\n  - On\n  - Off\nentity: switch.fan\n"}
    test "success: a list below such a line goes with it", context do
      %{files: files, folder: folder} = context
      assert SetUp.say_what(@admin, "home/loft/fan", :stays_on, files) == :ok
      assert on_the_disk(folder)[@fan_file] == "type: switch\nask: Off\nentity: switch.fan\n"
      assert Files.Server.mistakes(files) == []
    end

    @tag files: %{@fan_file => "entity: switch.fan\nshow: yes\n"}
    test "success: a door is hidden, whatever its file said before", context do
      assert SetUp.say_what(@admin, "home/loft/fan", :door, context.files) == :ok

      assert on_the_disk(context.folder)[@fan_file] ==
               "entity: switch.fan\nshow: no\n# It opens a door or a gate.\n"
    end

    # A person is busy in the folder, so Orac waits with the files that it writes by itself.
    test "success: one with no file yet gets it with the answer", context do
      %{files: files, folder: folder} = context
      write(folder, "home/loft/loft.orac", "...\n")
      pass(files)
      pump = thing("switch.pump", "Loft Pump", "loft")
      bell = thing("switch.bell", "Bell", "loft")
      TestFiles.hear(files, @areas, [@lamp, @fan, pump, bell | @plugs])
      both = [{:entity, "switch.pump"}, {:entity, "switch.bell"}]
      assert [nil, nil] = for(one <- SetUp.all(files), {:entity, one.entity} in both, do: one.id)

      assert SetUp.say_what(@admin, both, :other, files) == :ok
      assert new(context)["home/loft/pump.device"] == "type: switch\nentity: switch.pump\n"
      assert new(context)["home/loft/bell.device"] == "type: switch\nentity: switch.bell\n"
      assert ["home/loft/bell", "home/loft/pump"] -- devices(files) == []
    end

    # After each write, Orac reads all files of the house again.
    test "success: the answers for many things are one change of the house", %{files: files} do
      {:ok, "home/loft"} = put(["switch.plug_1", "switch.plug_2"], "home/loft", files)
      :ok = SetUp.subscribe(files)
      things = ["home/loft/plug-1", "home/loft/plug-2", {:entity, "switch.fan"}]
      assert SetUp.say_what(@admin, things, :lamp, files) == :ok
      assert waiting(files) == [{"light.lamp", nil}]
      assert_received :files_changed
      refute_received :files_changed
    end

    test "success: several go in one call, and it stops at the first one that does not",
         context do
      %{files: files} = context
      {:ok, "home"} = put("switch.plug_1", "home", files)
      things = ["home/plug-1", {:entity, "switch.plug_2"}, "home/loft/fan"]
      assert SetUp.say_what(@admin, things, :lamp, files) == {:error, :no_room}

      assert new(context) == %{
               "home/anywhere/plug-1.device" => "type: light\nentity: switch.plug_1\n"
             }

      {:ok, _loft} = put("switch.plug_2", "home/loft", files)
      assert SetUp.say_what(@admin, tl(things), :lamp, files) == :ok
      assert waiting(files) == [{"light.lamp", nil}]
    end

    test "failure: only the first answer counts, and only for a thing that waits for it",
         context do
      %{files: files} = context
      assert SetUp.say_what(@admin, "home/loft/fan", :heater, files) == :ok

      for thing <- ["home/loft/fan", {:entity, "light.lamp"}, "home/loft/gone", {:entity, nil}],
          do: assert(SetUp.say_what(@admin, thing, :lamp, files) == {:error, :changed})

      assert new(context) == %{@fan_file => "type: heater\nentity: switch.fan\n"}
    end

    test "failure: with a folder that is read-only, nothing changes", context do
      read_only(Path.join(context.folder, "home/loft"))

      assert SetUp.say_what(@admin, "home/loft/fan", :lamp, context.files) ==
               {:error, :read_only}

      assert new(context) == %{}
    end
  end

  # The page of everybody at home has no such right.
  for person <- [%{administrator?: false}, %{}, nil] do
    test "failure: #{inspect(person)} changes nothing", context do
      person = unquote(Macro.escape(person))

      for place <- ["home/loft", "home", {:new, "Attic"}, :hidden] do
        assert SetUp.put(person, "light.lamp", place, context.files, ask({:ok, %{}})) ==
                 {:error, :not_allowed}
      end

      assert SetUp.say_what(person, "home/loft/fan", :lamp, context.files) ==
               {:error, :not_allowed}

      refute_received {_type, _fields}
      assert new(context) == %{}
    end
  end
end
