defmodule Orac.Chat.CallTest do
  use Orac.HouseCase, async: true

  alias Orac.Chat.Call
  alias Orac.House.State

  # The files give two keys of this device other words, and one key is its own.
  @box """
  type: tv-box
  hub: remote.barn
  hub name: Box
  rename:
    List: Recordings
  keys:
    Shuffle: Random
  """

  setup do
    [barn] = plans(%{"home/barn/box.device" => @box})
    hub = %{state: "off", attributes: %{}}
    {[], house} = State.hear(%State{linked?: true}, "remote.barn", hub)
    %{rooms: [State.room(house, barn)]}
  end

  test "success: it says what it does in the words of the page, also in those of the files", %{
    rooms: rooms
  } do
    for {keys, text} <- [
          {["list", "Shuffle", "Shuffle"], "Recordings, Shuffle × 2"},
          {["volume_up", "ok"], "Volume up, OK"}
        ] do
      assert %{act: :press} = call = press(keys, rooms)
      assert Call.text(call) == text
    end
  end

  test "failure: the command that the hub has for a key is no name for it", %{rooms: rooms} do
    assert %{act: :wrong, why: why} = press(["ok", "Random"], rooms)
    assert why == ~s(["Random"]: no such key for Box.)
  end

  test "success: it looks at all rooms, or at the one that it names", %{rooms: [barn] = rooms} do
    assert %{act: :look, room: nil} = look(%{}, rooms)
    assert %{act: :look, room: ^barn} = look(%{"room" => "home/barn"}, rooms)
  end

  test "failure: it cannot look at a room that is not there", %{rooms: rooms} do
    assert %{act: :wrong, why: why} = look(%{"room" => "home/shed"}, rooms)
    assert why == ~s(There is no room "home/shed" there. There is: home/barn.)
  end

  # Claude acts at once, but not when a room or a device can go off.
  test "success: it asks first where the house says so" do
    [barn] =
      plans(%{
        "home/barn/box.device" => @box <> "  Good bye: Standby\nask: Record",
        "home/barn/activities/watch.activity" => "remote: box",
        "home/barn/activities/evening.activity" => "start:\n  - box: Off"
      })

    rooms = [State.room(%State{linked?: true}, barn)]

    for {keys, answer} <- [
          {["ok"], false},
          {["Shuffle"], false},
          {["ok", "power_off"], true},
          {["Good bye"], true},
          {["record"], true}
        ] do
      assert {keys, Call.asks?(press(keys, rooms))} == {keys, answer}
    end

    for {tile, answer} <- [{"watch", false}, {"evening", true}, {"off", true}] do
      input = %{"room" => "home/barn", "tile" => "home/barn/#{tile}"}
      call = Call.read(%{"id" => "call_1", "name" => "push_tile", "input" => input}, rooms)
      assert {tile, call.act, Call.asks?(call)} == {tile, :push, answer}
    end
  end

  # The card says what goes off, and for anything else it has the words of the page.
  test "success: it knows which calls turn something off" do
    [barn] =
      plans(%{
        "home/barn/box.device" => @box <> "  Good bye: Standby\nask: Record",
        "home/barn/activities/watch.activity" => "remote: box"
      })

    rooms = [State.room(%State{linked?: true}, barn)]

    for {keys, answer} <- [
          {["record"], false},
          {["Shuffle"], false},
          {["record", "power_off"], true},
          {["Good bye"], true}
        ] do
      assert {keys, Call.turns_off?(press(keys, rooms))} == {keys, answer}
    end

    for {tile, answer} <- [{"watch", false}, {"off", true}] do
      input = %{"room" => "home/barn", "tile" => "home/barn/#{tile}"}
      call = Call.read(%{"id" => "call_1", "name" => "push_tile", "input" => input}, rooms)
      assert {tile, Call.turns_off?(call)} == {tile, answer}
    end
  end

  # A push on their tiles asks nobody either. A file can say something else, eg for a freezer.
  test "success: a light, a plug and a group go off with no question, unless their file says so" do
    [barn] = barn()

    on = %{"switch.barn_freezer" => %{}, "switch.barn_coffee_machine" => %{}}

    state =
      for {entity, report} <- barn_reports(on), reduce: %State{linked?: true} do
        state -> state |> State.hear(entity, report) |> elem(1)
      end

    rooms = [State.room(state, barn)]

    for {device, key, answer} <- [
          {"ceiling", "power_off", false},
          {"coffee-machine", "power_off", false},
          {"evening", "power_off", false},
          {"lights", "power_off", false},
          {"freezer", "power_on", false},
          {"freezer", "power_off", true}
        ] do
      input = %{"room" => barn.id, "device" => "#{barn.id}/#{device}", "keys" => [key]}
      call = Call.read(%{"id" => "call_1", "name" => "press_keys", "input" => input}, rooms)
      assert {device, key, call.act, Call.asks?(call)} == {device, key, :press, answer}
    end
  end

  defp look(input, rooms), do: read("look", input, rooms)

  defp press(keys, rooms) do
    input = %{"room" => "home/barn", "device" => "home/barn/box", "keys" => keys}
    read("press_keys", input, rooms)
  end

  defp read(name, input, rooms),
    do: Call.read(%{"id" => "call_1", "name" => name, "input" => input}, rooms)
end
