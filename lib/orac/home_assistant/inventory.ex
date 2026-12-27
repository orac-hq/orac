defmodule Orac.HomeAssistant.Inventory do
  @moduledoc """
  What Home Assistant has: its areas, and each entity with its place.

  Home Assistant keeps this in three lists, of its areas, its devices and its entities. An entity is in an area of its own,
  or else in that of its device. A device can be a part of another one. With no area of its own, it is in the area of that
  one.

  - `areas`: each area, in the order that a person gave them.
  - `things`: each entity.
  - `removed`: the ids of the areas and the entity IDs of the things that somebody has removed there since the last inventory.
    What is only missing can come back.
  - `asked`: when Orac asked for the lists, by `System.monotonic_time/0`, or `nil` when nobody knows.
  """

  alias Orac.HomeAssistant.Wire

  defstruct areas: [], things: [], removed: [], asked: nil

  @typedoc "An area. A person can give it another name, and `id` stays the same then."
  @type area :: %{id: String.t(), name: String.t()}

  @typedoc """
  An entity.

  - `id`: what it is in the list. It stays the same when a person gives the entity another entity ID.
  - `entity`: its entity ID, eg `"light.loft_lamp"`.
  - `name`: the name that a person sees, or `nil` until its device is there. After a start of Home Assistant that can take a
    minute, and one that is gone for good has none.
  - `device_name`: the name of its device, or `nil` when a person has given the entity a name of its own.
  - `own_name`: how its integration calls it beside the name of its device, eg `"Timer ringing"`, or `nil`. It stays the same when a
    person gives the entity another name.
  - `class`: what kind of a plug or a player it is, eg `"tv"`, or `nil` when it does not say so.
  - `inputs`: the names of what an LG TV can show, with its apps, or `nil` while nobody knows them.
  - `area`: the id of its area, or `nil`.
  - `own_area?`: whether it has that area itself. Then it stays there when its device gets another one.
  - `device`: the id of its device, or `nil`.
  - `main?`: whether it has no name of its own beside that of its device, eg the first outlet of some strips. Home Assistant
    then gives it no area of its own.
  - `maker`, `model`: what its device says of itself, eg `"Sony"` and `"BRAVIA 4K VH2"`, or `nil`.
  - `integration`: what brought it to Home Assistant, eg `"roku"`.
  - `used?`: whether it is there for a person. One that is hidden or turned off in Home Assistant is not, and neither is a
    setting of a device, or a part that only helps to find a fault.
  - `service?`: whether its device is no thing in a house, but a service or a program, eg one that blocks advertisements.
  - `part?`: whether it very probably is only a part of something else, and Home Assistant does not say so. That is a switch
    of a service, and one in a thing of another kind, eg `Do not disturb` in a speaker. It is also the player with which a
    voice assistant speaks.
  - `lesser?`: whether it is a lesser picture of a camera, as far as its word says so: a small one, a still one, or one of another
    time, eg the last recording.
  """
  @type thing :: %{
          id: String.t(),
          entity: String.t(),
          name: String.t() | nil,
          device_name: String.t() | nil,
          own_name: String.t() | nil,
          class: String.t() | nil,
          inputs: [String.t()] | nil,
          area: String.t() | nil,
          own_area?: boolean(),
          device: String.t() | nil,
          main?: boolean(),
          maker: String.t() | nil,
          model: String.t() | nil,
          integration: String.t() | nil,
          used?: boolean(),
          service?: boolean(),
          part?: boolean(),
          lesser?: boolean()
        }

  @type t :: %__MODULE__{
          areas: [area()],
          things: [thing()],
          removed: [String.t()],
          asked: integer() | nil
        }

  # What a device is for a person, whatever switches it has too. No light and no cover is here: a switch on the wall can have
  # a lamp on one key, and something else on the other one.
  @more_than_a_switch ~w(alarm_control_panel camera climate fan humidifier lawn_mower lock media_player vacuum water_heater)

  @typedoc """
  A device that hears a person, eg a voice assistant of Home Assistant, with the entity IDs that count for an alarm.

  - `device`: the id of the device.
  - `room`: the id of its room, or `nil` when nobody knows it.
  - `satellite`: what hears and answers. It is `"unavailable"` while Home Assistant does not reach the device.
  - `speakers`: what has the volume of its sound.
  - `timers`: the list of its timers, or `nil`. A device with one can ring. One without can perhaps ring too.
  - `ringing`: the switch that is on while a timer or an alarm rings there, or `nil`.
  - `steady`: what a person sets there, eg its lamp and the switch of its microphone. All of these go away together with the device,
    and come back with it.
  """
  @type voice_device :: %{
          device: String.t(),
          room: String.t() | nil,
          satellite: String.t(),
          speakers: [String.t()],
          timers: String.t() | nil,
          ringing: String.t() | nil,
          steady: [String.t()]
        }

  # What a firmware for ESPHome calls that switch.
  @ringing "Timer ringing"

  # The words of the integrations for such a picture.
  @lesser ~w(sub substream ext medium low small sd snapshot snapshots last)

  @typedoc "One of the three lists, as Home Assistant sends it."
  @type entries :: [map()]

  @typedoc "What each entity says of itself, once its device is there."
  @type said :: %{
          (entity :: String.t()) => %{
            name: String.t(),
            class: String.t() | nil,
            inputs: [String.t()] | nil
          }
        }

  @doc """
  What these three lists say. They have no names that a person sees, and no classes. `removed` has what
  Home Assistant has removed before them.

  An entry with no id is left out, and so is an area with no name. So a later version of Home Assistant with other words costs a thing,
  and not the link.
  """
  @spec new(
          %{areas: entries(), devices: entries(), entities: entries()},
          removed :: [String.t()]
        ) :: t()
  def new(%{areas: areas, devices: devices, entities: entities}, removed \\ []) do
    areas =
      for %{"area_id" => id, "name" => "" <> name} <- areas,
          do: %{id: id, name: Wire.in_one_line(name)}

    devices = for %{"id" => id} = device <- devices, into: %{}, do: {id, device}
    ids = Enum.map(areas, & &1.id)
    kinds = kinds(entities)

    things =
      for %{"id" => id, "entity_id" => entity} = entry <- entities do
        device = devices[entry["device_id"]]
        area = entry["area_id"] || area_of(device, devices)

        %{
          id: id,
          entity: entity,
          name: nil,
          device_name: if(entry["name"] == nil, do: name_of(device)),
          own_name: entry["original_name"],
          class: nil,
          inputs: nil,
          area: if(area in ids, do: area),
          own_area?: entry["area_id"] != nil,
          device: entry["device_id"],
          main?: main?(entry),
          maker: device["manufacturer"],
          # The integrations of Samsung and of Sony say it only here.
          model: device["model"] || device["model_id"],
          integration: entry["platform"],
          used?: Enum.all?(~w(hidden_by disabled_by entity_category), &(entry[&1] == nil)),
          service?: service?(device),
          part?: part?(entry, device, kinds),
          lesser?: lesser?(entry)
        }
      end

    with_removed(%__MODULE__{areas: areas, things: things}, removed)
  end

  # The name that a person has given it comes first.
  defp name_of(device) do
    with "" <> name <- device["name_by_user"] || device["name"],
         "" <- Wire.in_one_line(name),
         do: nil
  end

  # The device that another one is a part of is never a part itself.
  defp area_of(%{"area_id" => "" <> area}, _devices), do: area
  defp area_of(%{"parent_device_id" => id}, devices), do: devices[id]["area_id"]
  defp area_of(_no_device, _devices), do: nil

  # The name that a person has given it comes first, and then the one from its integration.
  defp main?(%{"device_id" => "" <> _device} = entry),
    do: (entry["name"] || entry["original_name"] || "") == ""

  defp main?(_with_no_device), do: false

  # Zigbee2MQTT is a program, and it does not say so. Its switch lets new things into its network.
  defp service?(%{"entry_type" => "service"}), do: true
  defp service?(%{"manufacturer" => "Zigbee2MQTT", "model" => "Bridge"}), do: true
  defp service?(_a_thing_or_none), do: false

  defp part?(%{"entity_id" => "switch." <> _name, "device_id" => id}, device, kinds),
    do: service?(device) or Enum.any?(@more_than_a_switch, &({id, &1} in kinds))

  defp part?(%{"entity_id" => "media_player." <> _name, "device_id" => id}, _device, kinds),
    do: {id, "assist_satellite"} in kinds

  defp part?(_a_thing, _device, _kinds), do: false

  # The key of an integration for it is the same in each language, eg `snapshots_sub`. Without one, its name says it.
  defp lesser?(%{"entity_id" => "camera." <> _name} = entry) do
    word = entry["translation_key"] || entry["original_name"] || ""
    word |> String.downcase() |> String.split(~r/[^a-z]+/) |> Enum.any?(&(&1 in @lesser))
  end

  defp lesser?(_no_picture), do: false

  # Each device with each kind of thing that a person has in it.
  defp kinds(entities) do
    for %{"entity_id" => entity, "device_id" => "" <> device} = entry <- entities,
        entry["entity_category"] == nil,
        into: MapSet.new(),
        do: {device, kind_of(entity)}
  end

  @doc "The same with what somebody has removed before. That counts until it is there again."
  @spec with_removed(t(), removed :: [String.t()]) :: t()
  def with_removed(%{areas: areas, things: things} = inventory, removed) do
    there = Enum.map(areas, & &1.id) ++ Enum.map(things, & &1.entity)
    %{inventory | removed: Enum.uniq(removed ++ inventory.removed) -- there}
  end

  @doc "Whether it is the same as the one before it. When Orac asked for the lists makes no difference."
  @spec same?(t(), before :: t() | nil) :: boolean()
  def same?(_inventory, nil), do: false
  def same?(inventory, before), do: %{inventory | asked: before.asked} == before

  @doc "Whether something that changed in Home Assistant before this time can still be missing here."
  @spec older?(t(), time :: integer()) :: boolean()
  def older?(%{asked: asked}, time), do: asked == nil or asked < time

  @doc "What kind of an entity it is for Home Assistant, eg `\"light\"`."
  @spec kind(thing()) :: String.t()
  def kind(%{entity: entity}), do: kind_of(entity)

  defp kind_of(entity), do: entity |> String.split(".") |> hd()

  @doc """
  The devices that hear a person. `room_of` gives the id of the room of an entity. Another integration can also have entities of the
  same device, and those do not count.
  """
  @spec voice_devices(t(), room_of :: (entity :: String.t() -> String.t() | nil)) :: [
          voice_device()
        ]
  def voice_devices(%{things: things}, room_of) do
    for %{entity: "assist_satellite." <> _name, device: "" <> device} = satellite <- things do
      parts =
        Enum.filter(things, &(&1.device == device and &1.integration == satellite.integration))

      kinds = Enum.group_by(parts, &kind/1)
      {ringing, switches} = Enum.split_with(kinds["switch"] || [], &(&1.own_name == @ringing))

      %{
        device: device,
        room: room_of.(satellite.entity),
        satellite: satellite.entity,
        speakers: entities(kinds["media_player"] || []),
        timers: List.first(entities(kinds["timer_list"] || [])),
        ringing: List.first(entities(ringing)),
        steady: entities(switches ++ (kinds["light"] || []) ++ (kinds["number"] || []))
      }
    end
  end

  defp entities(things), do: Enum.map(things, & &1.entity)

  @doc """
  The same with what each entity says of itself.

  A plug and a camera have the name of their device. Home Assistant can add another word to it, eg `"Desk Lamp Socket"`, or the word for
  a stream. That word counts only for a device with several outlets, or with several pictures.
  """
  @spec with_names(t(), said()) :: t()
  def with_names(inventory, said) do
    things =
      for %{entity: entity} = thing <- inventory.things do
        said = said[entity] || %{name: nil, class: nil, inputs: nil}
        thing |> Map.merge(said) |> inputs_of_lg()
      end

    alike = Enum.frequencies_by(things, &{&1.device, a_whole_device(&1)})
    %{inventory | things: Enum.map(things, &name_of_its_device(&1, alike))}
  end

  # Orac needs no such list of another player, and some change it all day, eg a speaker with its stations.
  defp inputs_of_lg(%{integration: "webostv"} = thing), do: thing
  defp inputs_of_lg(thing), do: %{thing | inputs: nil}

  # What a person takes for the whole device. A picture that is hidden or turned off is not there for them.
  defp a_whole_device(%{class: "outlet"}), do: :plug
  defp a_whole_device(%{entity: "camera." <> _name, used?: true}), do: :camera
  defp a_whole_device(_a_part_or_something_else), do: nil

  defp name_of_its_device(%{name: "" <> _with_a_word, device_name: "" <> name} = thing, alike) do
    what = a_whole_device(thing)
    if what && alike[{thing.device, what}] == 1, do: %{thing | name: name}, else: thing
  end

  defp name_of_its_device(thing, _alike), do: thing
end
