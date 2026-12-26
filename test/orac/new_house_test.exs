defmodule Orac.NewHouseTest do
  @moduledoc "A person starts Orac for the first time and has written no file. Home Assistant has all that Orac needs."

  use ExUnit.Case, async: true

  alias Orac.{Files, House, HouseCase, TestClock, TestFolder}
  alias Orac.Files.{Entities, Folder}
  alias Orac.HomeAssistant.{Inventory, Link, StandIn}
  alias Orac.HomeAssistantServer, as: HomeAssistant

  @moduletag :tmp_dir
  @moduletag :capture_log

  @areas [
    %{"area_id" => "loft", "name" => "Loft"},
    %{"area_id" => "den", "name" => "Dad's Den"},
    %{"area_id" => "stairs", "name" => "Stairs"}
  ]

  @devices [%{"id" => "tv", "area_id" => "den"}, %{"id" => "plug", "area_id" => "loft"}]

  @entities [
    %{"id" => "1", "entity_id" => "light.lamp", "platform" => "hue", "area_id" => "loft"},
    %{"id" => "2", "entity_id" => "switch.fan", "platform" => "tuya", "device_id" => "plug"},
    %{"id" => "3", "entity_id" => "switch.gate", "platform" => "shelly", "area_id" => "loft"},
    %{"id" => "4", "entity_id" => "media_player.tv", "platform" => "roku", "device_id" => "tv"},
    %{"id" => "5", "entity_id" => "remote.tv", "platform" => "roku", "device_id" => "tv"},
    %{"id" => "6", "entity_id" => "light.nowhere", "platform" => "hue"},
    %{"id" => "7", "entity_id" => "scene.night", "platform" => "hue", "area_id" => "loft"},
    %{"id" => "8", "entity_id" => "script.gate", "platform" => "script", "area_id" => "loft"},
    %{
      "id" => "9",
      "entity_id" => "light.old",
      "platform" => "hue",
      "area_id" => "loft",
      "hidden_by" => "user"
    }
  ]

  @says %{
    "light.lamp" => %{"friendly_name" => "Loft Lamp"},
    "switch.fan" => %{"friendly_name" => "Fan", "device_class" => "outlet"},
    "switch.gate" => %{"friendly_name" => "Gate"},
    "media_player.tv" => %{"friendly_name" => "Den TV", "device_class" => "tv"},
    "remote.tv" => %{"friendly_name" => "Den TV"},
    "light.nowhere" => %{"friendly_name" => "Lamp"},
    "scene.night" => %{"friendly_name" => "Night"},
    "script.gate" => %{"friendly_name" => "Open the Gate"},
    "light.old" => %{"friendly_name" => "Old Lamp"}
  }

  @files %{
    "home/loft/lamp.device" => "type: light\nentity: light.lamp\n",
    "home/loft/fan.device" => "entity: switch.fan\n",
    "home/loft/gate.device" => "entity: switch.gate\n",
    "home/dad-s-den/den-tv.device" => "type: roku-tv\nentity: media_player.tv\n",
    "home/stairs/stairs.room" => "area: Stairs\n"
  }

  setup %{tmp_dir: tmp} do
    states =
      for {entity, says} <- @says, do: %{entity_id: entity, state: "on", attributes: says}

    lists = %{"area" => @areas, "device" => @devices, "entity" => @entities}
    %{folder: Path.join(tmp, "config"), url: HomeAssistant.start(states, :port, lists)}
  end

  # Orac as the app starts it. The test hears of its files and of its rooms.
  defp start(%{tmp_dir: tmp, folder: folder, url: url}) do
    [files, house, link] =
      for part <- [Files, House, Link],
          do: Module.concat([__MODULE__, part, "No#{System.unique_integer([:positive])}"])

    memory = Path.join(tmp, "files.json")
    clock = TestClock.new(files)
    start_supervised!({Files.Server, folder: folder, memory: memory, name: files, clock: clock})
    start_supervised!({House.Server, name: house, files: files, link: {Link, link}})
    :ok = House.subscribe(house)

    options = [
      name: link,
      owner: house,
      plans: fn -> House.Server.plans(house) end,
      url: url,
      token: fn -> {:ok, HomeAssistant.token()} end
    ]

    start_supervised!({Link, options})
    %{files: files, house: house}
  end

  defp stop, do: for(part <- [Link, House.Server, Files.Server], do: :ok = stop_supervised(part))

  defp on_the_disk(folder) do
    {:ok, files} = Folder.read(folder)
    files
  end

  # Nobody has said yet that it is safe to push the gate.
  defp all_there do
    assert_receive {:rooms,
                    [
                      %{name: "Dad's Den", devices: [%{name: "Den TV"}]},
                      %{
                        name: "Loft",
                        devices: [
                          %{name: "Lights", state: :on},
                          %{name: "Lamp", state: :on, push: :acts},
                          %{name: "Fan", state: :on, push: :asks},
                          %{name: "Gate", state: nil, push: :names}
                        ]
                      },
                      %{name: "Stairs", devices: []}
                    ]},
                   30_000
  end

  test "success: each thing with an area has a file, each area is a room, and it all works at once",
       context do
    %{files: files} = start(context)
    all_there()
    assert on_the_disk(context.folder) == @files
    assert Files.Server.mistakes(files) == []
  end

  test "success: a second start changes no file, and one that a person deleted comes back",
       context do
    start(context)
    all_there()
    stop()
    stats = for {path, _text} <- @files, do: TestFolder.stat(context.folder, path)

    %{files: files} = start(context)
    all_there()
    assert stats == for({path, _text} <- @files, do: TestFolder.stat(context.folder, path))

    File.rm!(Path.join(context.folder, "home/loft/lamp.device"))
    TestClock.pass(files, files, 15_000, fn -> Files.Server.houses(files) end)
    assert on_the_disk(context.folder) == @files
  end

  test "invariant: of all that the made-up house has, each thing has one file, and each area is a room",
       %{tmp_dir: tmp, folder: folder} do
    start_supervised!(
      {StandIn, name: __MODULE__.StandIn, owner: self(), plans: &HouseCase.made_up/0}
    )

    assert_receive {:home_assistant, {:inventory, %{things: things} = inventory}}

    files =
      start_supervised!(
        {Files.Server,
         folder: folder, memory: Path.join(tmp, "files.json"), name: __MODULE__.MadeUp}
      )

    :ok = Files.Server.hear(files, {:names, Map.new(things, &{&1.entity, &1.name})})
    :ok = Files.Server.hear(files, {:inventory, inventory})

    assert [%{rooms: rooms}] = Files.Server.houses(files)

    assert Enum.sort(Enum.map(rooms, & &1.name)) ==
             Enum.sort(Enum.map(inventory.areas, & &1.name))

    assert Files.Server.mistakes(files) == []

    in_files =
      for {_path, text} <- on_the_disk(folder), entity <- Entities.named(text), do: entity

    # A voice device has only parts for a remote, and only a person writes the file of a camera.
    of_a_room =
      for %{area: "" <> _, part?: false} = one <- things,
          Inventory.kind(one) not in ["remote", "camera"],
          do: one.entity

    assert Enum.sort(in_files) == Enum.sort(of_a_room)
  end
end
