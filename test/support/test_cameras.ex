defmodule Orac.TestCameras do
  @moduledoc """
  A house with cameras, for a test. It has a real link to a made-up Home Assistant (`Orac.HomeAssistantServer`), and from that one the
  test gets each offer of a phone.

  The Hut has a lamp and four cameras. Those at the door and in the garden answer, `asleep` is away, and nobody sees the one in the
  kennel. The Attic has one on its roof, and nobody sees that room.
  """

  import ExUnit.Assertions, only: [assert_receive: 2]
  import ExUnit.Callbacks, only: [start_supervised!: 1, start_supervised!: 2]

  alias Orac.{House, HouseCase}
  alias Orac.HomeAssistant.Link
  alias Orac.HomeAssistantServer, as: Server

  @door "home/the-hut/door"
  @files %{
    "home/The Hut/lamp.device" => "type: light\nentity: light.hut",
    "home/The Hut/door.device" => "type: camera\nentity: camera.hut_door",
    "home/The Hut/garden.device" => "type: camera\nentity: camera.hut_garden",
    "home/The Hut/asleep.device" => "type: camera\nentity: camera.hut_asleep",
    "home/The Hut/kennel.device" => "type: camera\nentity: camera.hut_kennel\nshow: no",
    "home/The Attic/The Attic.room" => "show: no",
    "home/The Attic/roof.device" => "type: camera\nentity: camera.attic"
  }
  @states %{
    "light.hut" => "off",
    "camera.hut_door" => "idle",
    "camera.hut_garden" => "idle",
    "camera.hut_asleep" => "unavailable",
    "camera.hut_kennel" => "idle",
    "camera.attic" => "idle"
  }
  @silence 7_000

  @doc "The id of the camera at the door."
  def door, do: @door

  @doc "After how many milliseconds with no answer Orac gives up a picture there."
  def silence, do: @silence

  @doc "The plan of each room."
  def plans, do: HouseCase.plans(@files)

  @doc """
  Starts the house, and gives its name as soon as it knows its cameras.

  - `:lists`: what else this Home Assistant has, as `Orac.HomeAssistantServer` says it.
  - `:for_a_picture`: what Orac gets when it wants a token for a picture. Without it, that is the good one.
  """
  def start(name, opts \\ []) do
    {link, tester} = {:"link of #{name}", self()}
    start_supervised!({House.Server, name: name, plans: plans(), link: {Link, link}}, id: name)
    states = for {id, state} <- @states, do: %{entity_id: id, state: state, attributes: %{}}

    start_supervised!({
      Link,
      # Time passes only when the test says so. Beside many other tests, the server can take some seconds.
      name: link,
      owner: Process.whereis(name),
      plans: fn -> House.Server.plans(name) end,
      url: Server.start(states, :port, Keyword.get(opts, :lists, %{})),
      token: fn ->
        if self() == Process.whereis(link),
          do: {:ok, Server.token()},
          else: Keyword.get(opts, :for_a_picture, {:ok, Server.token()})
      end,
      clock: fn message, time -> send(tester, {:timer, self(), message, time}) end,
      timing: [connect: 30_000, picture: @silence]
    })

    heard(name)
  end

  @doc "Waits until this house knows its cameras, and gives its name. By then, Home Assistant has said all its states."
  def heard(house) do
    :ok = House.subscribe_with_cameras(house)
    rooms = House.rooms_with_cameras(house)
    if answers?(rooms), do: house, else: hears(house)
  end

  defp hears(house) do
    assert_receive {:rooms, rooms}, 30_000
    if answers?(rooms), do: house, else: hears(house)
  end

  defp answers?(rooms) do
    devices = Enum.flat_map(rooms, & &1.devices)
    Enum.any?(devices, &(&1.id == @door and &1.state == nil))
  end
end
