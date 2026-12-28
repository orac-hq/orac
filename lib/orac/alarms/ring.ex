defmodule Orac.Alarms.Ring do
  @moduledoc """
  An alarm on one voice device, from the moment at which it has to ring.

  Home Assistant also takes a timer for a device that is away, and then nobody hears its end. So Orac first looks whether the device
  is there. While it is not, the alarm waits for it, up to an hour.

  A device that loses its power forgets that it rings. So Orac looks at it for 15 minutes more, and it can ring once more. By then, a
  voice device stops by itself.

  - `id`: what no other ring and no alarm has. So a person can take away one that still waits for its device.
  - `device`: the voice device, by its ID in Home Assistant.
  - `room`: the id of its room, or `nil`.
  - `due`: when the alarm had to ring.
  - `rang`: when it rang last, or `nil`.
  - `seen`: when each entity of the device had changed last, before Orac asked for the ring, or while it rang. Home Assistant says
    that, and its clock can be another one. An entity that it did not reach then is not here.
  - `over?`: whether nothing more is to do, eg because somebody has stopped it.
  - `none_left?`: whether somebody there has taken all alarms away after it rang (`wanted?/2`).
  - `tried?`: whether it could not ring at the first try. So the log says that only once.
  - `missed`: why it never rang. A person has to hear of that, and until then the ring stays (`key/1`). For any other one it is `nil`.
  """

  alias Orac.Alarms.Alarm
  alias Orac.HomeAssistant.Inventory

  @enforce_keys [:id, :device, :due]
  defstruct [:id, :device, :room, :due, :rang, :missed, seen: %{}] ++
              [over?: false, none_left?: false, tried?: false]

  @type t :: %__MODULE__{
          id: String.t(),
          device: String.t(),
          room: String.t() | nil,
          due: DateTime.t(),
          rang: DateTime.t() | nil,
          seen: %{(entity :: String.t()) => String.t()},
          over?: boolean(),
          none_left?: boolean(),
          tried?: boolean(),
          missed: why() | nil
        }

  @typedoc """
  Why an alarm never rang.

  - `:away`: its voice device did not answer for an hour. `:cannot`: the device answers, and Home Assistant did not let it ring.
  - `:off`: Orac did not run at that time, or not for the whole hour after it.
  - `:clock`: the clock of the house has changed, and so the time was over at once.
  """
  @type why :: :away | :cannot | :off | :clock

  # All of them (`whys/0`).
  @whys [:away, :cannot, :off, :clock]

  @typedoc "What Home Assistant says of each entity now, by its entity ID."
  @type states :: %{(entity :: String.t()) => map()}

  @typedoc "What Orac keeps a ring by (`key/1`)."
  @type key :: (device :: String.t()) | {:missed, device :: String.t()}

  # In seconds.
  @waits 3_600
  @rings 900

  # Also in seconds: how long until the next look at one that waits for its device, at one that rings, and at one that is over
  # (`next_look/1`). Home Assistant can hang, so a look can be late. One that is this `@too_late` can only be the first one after a
  # new start of Orac.
  @look_for_the_device 10
  @look_at_the_ring 15
  @look_at_the_end 60
  @too_late 12 * @look_for_the_device

  @doc """
  What Orac keeps it by. Each device has one ring, and beside it the last one there that never rang. So the next ring does not hide that
  one from a person who has not heard of it yet.
  """
  @spec key(t()) :: key()
  def key(%{missed: nil, device: device}), do: device
  def key(%{device: device}), do: {:missed, device}

  @doc """
  Puts a ring to the others. Two alarms of one device can come at the same time, and it rings once. One that can still ring goes before one
  that has rung, and one that is over comes last. Of two such, the later one counts, because it can still ring for longer.
  """
  @spec put(%{key() => t()}, t(), now :: DateTime.t()) :: %{key() => t()}
  def put(rings, ring, now) do
    later = &Enum.max_by([ring, &1], fn one -> order(one, now) end)
    Map.update(rings, key(ring), ring, later)
  end

  defp order(%{due: due, over?: over?} = ring, now),
    do: {late?(ring) and can_still?(due, now), not over?, DateTime.to_unix(due, :microsecond)}

  @doc "The states as Home Assistant gives them, by entity ID."
  @spec states([map()]) :: states()
  def states(list), do: Map.new(list, &{&1["entity_id"], &1})

  @doc "Whether an alarm that had to ring at this moment can still ring now."
  @spec can_still?(due :: DateTime.t(), now :: DateTime.t()) :: boolean()
  def can_still?(due, now), do: DateTime.diff(now, due) < @waits

  @doc "Whether it has rung a short while ago. Then a person can ask for some more minutes."
  @spec just_now?(t(), now :: DateTime.t()) :: boolean()
  def just_now?(%{rang: nil}, _now), do: false

  # One from the time when the clock was ahead is over, although it rang later than now.
  def just_now?(%{rang: rang}, now), do: abs(DateTime.diff(now, rang)) < @rings

  @doc """
  Whether a person can want it once more. Who has stopped it and has taken all alarms away wants that only when they say so plainly
  (`plain?`).
  """
  @spec wanted?(t(), plain? :: boolean()) :: boolean()
  def wanted?(%{over?: over?, none_left?: none_left?}, plain?),
    do: plain? or not (over? and none_left?)

  @doc "Whether it is still to ring, because its device was not there at its time, or could not ring (`why_late/2`)."
  @spec late?(t()) :: boolean()
  def late?(%{rang: rang, over?: over?}), do: rang == nil and not over?

  @doc "Whether its time is still to come. Then the clock was ahead when it had to ring."
  @spec early?(t(), now :: DateTime.t()) :: boolean()
  def early?(%{rang: rang, due: due}, now), do: rang == nil and DateTime.after?(due, now)

  @doc "One that never rang. Nothing more is to do for it but to say so."
  @spec missed(t(), why()) :: t()
  def missed(ring, why), do: %{ring | over?: true, missed: why}

  @doc "Each reason why an alarm can never have rung."
  @spec whys() :: [why(), ...]
  def whys, do: @whys

  @doc "The same as an alarm. So a person can take away or change one that is still to ring, and hear of one that never rang."
  @spec as_alarm(t()) :: Alarm.t()
  def as_alarm(%{id: id, device: device, room: room, due: due}),
    do: %Alarm{
      id: id,
      rings: {:at, due},
      device: device,
      room: room,
      since: DateTime.add(due, -1)
    }

  @doc """
  The voice devices that can ring now, and the best one is the first: the one of the alarm, and then each other one in the same room, eg
  a new one beside a broken one. While that room has one that answers, one that is away is not among them.

  After its ring, an alarm stays with its device. It is the same for an `Orac.Alarms.Alarm`.
  """
  @spec devices(t() | Alarm.t(), [Inventory.voice_device()], states()) ::
          [Inventory.voice_device()]
  def devices(%{rang: %DateTime{}} = ring, devices, _states),
    do: ring |> Alarm.device(devices) |> List.wrap()

  def devices(alarm, devices, states) do
    own = Alarm.device(alarm, devices)
    %{room: room} = own || alarm

    others =
      for %{room: ^room} = device when room != nil <- devices,
          device != own and not away?(device, states),
          do: device

    if others != [] and away?(own, states), do: others, else: List.wrap(own) ++ others
  end

  @doc "The first one of these, or `nil`."
  @spec device(t() | Alarm.t(), [Inventory.voice_device()], states()) ::
          Inventory.voice_device() | nil
  def device(alarm, devices, states), do: alarm |> devices(devices, states) |> List.first()

  @doc """
  What to do about it now.

  - `:ring`: the device has to ring, for the first time or once more.
  - `:rings`: it rings.
  - `:wait`: it is not there yet, or nothing says whether it still rings.
  - `:stopped`: somebody has stopped it at the device.
  - `:over`: nothing more is to do.
  - `:too_late`: it has never rung, and an hour is over.

  `device` is the voice device of now, or `nil` when Home Assistant has none for it any more.
  """
  @spec what_now(t(), Inventory.voice_device() | nil, states(), now :: DateTime.t()) ::
          :ring | :rings | :wait | :stopped | :over | :too_late
  def what_now(%{over?: true}, _device, _states, _now), do: :over

  def what_now(%{rang: nil} = ring, device, states, now) do
    cond do
      not can_still?(ring.due, now) -> :too_late
      away?(device, states) -> :wait
      ring.seen == %{} -> :ring
      # Orac has asked for it, and no answer came. It can have rung all the same.
      rings?(device, states) -> :rings
      stopped?(device, states, ring) and since_then(device, states, ring) == :here -> :stopped
      true -> :ring
    end
  end

  def what_now(ring, device, states, now) do
    cond do
      not can_still?(ring.due, now) -> :over
      away?(device, states) -> :wait
      rings?(device, states) -> :rings
      since_then(device, states, ring) == :away -> :ring
      not just_now?(ring, now) -> :over
      stopped?(device, states, ring) -> :stopped
      true -> :wait
    end
  end

  @doc "How long until the next look at it, in seconds."
  @spec next_look(t()) :: pos_integer()
  def next_look(%{over?: true}), do: @look_at_the_end
  def next_look(%{rang: nil}), do: @look_for_the_device
  def next_look(_it_rang), do: @look_at_the_ring

  @doc """
  Why it has not rung in its hour (`:too_late`). When the look for that comes long after the hour, it is the first one after a new start
  of Orac. Then nobody knows what the device did in that hour.
  """
  @spec why_not(t(), Inventory.voice_device() | nil, states(), now :: DateTime.t()) :: why()
  def why_not(%{due: due}, device, states, now) do
    if can_still?(due, DateTime.add(now, -@too_late)),
      do: why_late(device, states),
      else: :off
  end

  @doc "Why one that is still to ring has not rung yet (`late?/1`). `device` and `states` are those of now."
  @spec why_late(Inventory.voice_device() | nil, states()) :: :away | :cannot
  def why_late(device, states), do: if(away?(device, states), do: :away, else: :cannot)

  @doc """
  The same after Orac has asked for the ring, or while it rings. `states` are those from before that. `rang` is when it rang, or `nil`
  when no answer came.
  """
  @spec asked(t(), Inventory.voice_device(), states(), rang :: DateTime.t() | nil) :: t()
  def asked(ring, device, states, rang) do
    seen =
      for entity <- [device.ringing | device.steady],
          %{"last_changed" => changed} <- [states[entity]],
          says(states, entity) != "unavailable",
          into: %{},
          do: {entity, changed}

    %{ring | device: device.device, room: device.room, rang: rang, seen: seen}
  end

  @doc "Whether Home Assistant does not reach the device now."
  @spec away?(Inventory.voice_device() | nil, states()) :: boolean()
  def away?(nil, _states), do: true
  def away?(%{satellite: satellite}, states), do: says(states, satellite) in [nil, "unavailable"]

  # ESPHome takes each volume below this one as none, because the last step down can leave one that is just above 0.
  @no_volume 0.001

  # A new voice device has 0.5, and this has to wake somebody. The loudest one can hurt their ears.
  @loud 0.6

  @doc "Whether nobody would hear it, because the volume of the device is 0, or because it is muted."
  @spec silent?(Inventory.voice_device(), states()) :: boolean()
  def silent?(device, states), do: sound_on(device, states) != []

  @doc """
  What turns the sound of a device on, each time as a service of Home Assistant for one of its speakers. When the sound is on, that is
  nothing, also when it is very low.
  """
  @spec sound_on(Inventory.voice_device(), states()) :: [
          {service :: String.t(), speaker :: String.t(), data :: map()}
        ]
  def sound_on(%{speakers: speakers}, states) do
    for speaker <- speakers,
        {service, data} <- unmute(states[speaker]) ++ turn_up(states[speaker]),
        do: {service, speaker, data}
  end

  defp unmute(%{"attributes" => %{"is_volume_muted" => true}}),
    do: [{"volume_mute", %{is_volume_muted: false}}]

  defp unmute(_it_is_not_muted), do: []

  defp turn_up(%{"attributes" => %{"volume_level" => level}})
       when is_number(level) and level < @no_volume,
       do: [{"volume_set", %{volume_level: @loud}}]

  defp turn_up(_it_has_a_volume), do: []

  defp rings?(%{ringing: switch}, states), do: says(states, switch) == "on"

  # While it rings, only a person turns this switch off.
  defp stopped?(%{ringing: switch}, states, %{seen: seen} = ring),
    do:
      is_map_key(seen, switch) and says(states, switch) == "off" and
        changed?(switch, states, ring)

  # Whether the device was away for a while. Then all of its parts have changed. A person changes one of them, eg its lamp.
  defp since_then(%{steady: steady}, states, ring) do
    case Enum.filter(steady, &(is_map_key(states, &1) and is_map_key(ring.seen, &1))) do
      [_one, _another | _more] = there ->
        if Enum.all?(there, &changed?(&1, states, ring)), do: :away, else: :here

      _too_few_to_know ->
        nil
    end
  end

  defp changed?(entity, states, %{seen: seen}),
    do: states[entity]["last_changed"] != seen[entity]

  defp says(states, entity), do: states[entity]["state"]
end
