defmodule Orac.EditorExampleTest do
  @moduledoc "Each text that a new file starts with, for every thing, room and type of the made-up house."

  use Orac.HouseCase, async: true

  import Orac.TestFolder

  alias Orac.{Editor, TestFiles, TestInventory}
  alias Orac.Files.Folder

  @moduletag :tmp_dir
  @moduletag :capture_log

  @administrator %{administrator?: true}

  # The made-up house with no panels, so that each one is new there. Everything in it is on, and each light has colours.
  setup %{test: test, tmp_dir: tmp} do
    {:ok, files} = Folder.read("priv/made-up-house")
    folder = Path.join(tmp, "config")
    write(folder, Map.reject(files, fn {path, _text} -> Path.extname(path) == ".orac" end))

    files = TestFiles.start(folder)
    house = Module.concat(test, House)
    start_supervised!({House.Server, name: house, files: files, link: {Orac.HouseCase, self()}})
    attributes = %{"supported_color_modes" => ["hs"], "volume_level" => 0.3}

    for plan <- House.Server.plans(house), entity <- plan.entities do
      say(house, {:state, entity, %{state: "on", attributes: attributes}})
    end

    say(house, :up)
    %{files: files, house: house}
  end

  defp places(files), do: Editor.all(files).places

  defp check(context, what, text),
    do: Editor.check(what, text, context.files, context.house, &none/1)

  defp none(_plans), do: {:ok, %{}}

  # The text for each of these, where there is one.
  defp examples(all, files),
    do: for(what <- all, text = Editor.example(what, files), do: {what, text})

  test "invariant: a panel has no mistake, and it changes nothing on the pages", context do
    %{files: files, house: house} = context
    rooms = House.rooms_with_cameras(house)

    ids =
      for %{id: id, things: things} <- places(files),
          id <- [id | Enum.map(things, & &1.id)],
          do: id

    examples = ids |> Enum.map(&{:panel, &1}) |> examples(files)

    assert List.keymember?(examples, {:panel, "home"}, 0)
    assert List.keymember?(examples, {:panel, "home/kitchen"}, 0)
    assert List.keymember?(examples, {:panel, "home/blankets"}, 0)
    assert List.keymember?(examples, {:panel, "home/living-room/tv"}, 0)

    for {what, text} <- examples do
      assert {:ok, check} = check(context, what, text)
      assert {what, check.mistakes, check.others} == {what, [], []}
      assert {what, check.rooms} == {what, rooms}
      assert {what, check.shows != nil} == {what, true}
    end
  end

  test "invariant: the panel of a type has no mistake, and it changes nothing on the pages",
       context do
    %{files: files, house: house} = context

    types =
      for %{things: things} <- places(files), %{type: "" <> type} <- things, uniq: true, do: type

    examples = types |> Enum.map(&{:type_panel, &1}) |> examples(files)

    assert Enum.sort(for {{:type_panel, type}, _text} <- examples, do: type) ==
             Enum.sort(types -- ~w(blanket camera switch))

    for {what, text} <- examples do
      assert {:ok, check} = check(context, what, text)
      assert {what, check.mistakes, check.others} == {what, [], []}
      assert {what, check.rooms} == {what, House.rooms_with_cameras(house)}
    end
  end

  test "invariant: a new group and a new activity have no mistake, and they stand in their room",
       context do
    all = for %{id: id} <- places(context.files), kind <- [:group, :activity], do: {kind, id}
    examples = examples(all, context.files)
    assert List.keymember?(examples, {:group, "home"}, 0)
    assert List.keymember?(examples, {:activity, "home"}, 0)
    assert List.keymember?(examples, {:activity, "home/kitchen"}, 0)

    for {{kind, place}, text} <- examples do
      assert {:ok, check} = check(context, {kind, place, "Something New"}, text)
      assert {kind, place, check.mistakes, check.others} == {kind, place, [], []}
      assert {^place, "Something New"} = shown(check)
    end
  end

  defp shown(%{shows: {:activity, room, %{name: name}}}), do: {room, name}

  defp shown(%{shows: {:device, room, id}, rooms: rooms}) do
    %{devices: devices} = Enum.find(rooms, &(&1.id == room))
    {room, Enum.find(devices, &(&1.id == id)).name}
  end

  test "success: that of a new camera has no mistake, and its room shows it", context do
    window = TestInventory.thing("camera.window", "Kitchen Window", "kitchen")
    TestFiles.hear(context.files, [{"kitchen", "Kitchen"}], [window])
    assert {name, text} = Editor.example({:camera, "home/kitchen"}, context.files)
    new = {:camera, "home/kitchen", name}
    ask = fn _plans -> {:ok, %{"camera.window" => %{state: "idle", attributes: %{}}}} end
    assert {:ok, check} = Editor.check(new, text, context.files, context.house, ask)
    assert {check.mistakes, shown(check)} == {[], {"home/kitchen", "Kitchen Window"}}
  end

  test "success: once somebody has saved the file, there is no such text any more", context do
    %{files: files} = context
    what = {:panel, "home/kitchen/worktop"}
    text = Editor.example(what, files)
    assert text == "Brightness, Colours\n"
    assert {:ok, %{path: path}} = Editor.save(@administrator, what, text, nil, files)
    assert path == "home/kitchen/worktop.orac"
    assert Editor.example(what, files) == nil
  end
end
