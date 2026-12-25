defmodule Orac.House.LgTvTest do
  @moduledoc "An LG TV. Home Assistant has no remote for it, so its player takes each key and each input."

  use Orac.HouseCase, async: true

  alias Orac.House.State

  @tv "media_player.attic_tv"
  @apple_tv "media_player.attic_apple_tv"

  # A person gave the second socket of this TV the name of the box that is in it.
  @inputs ["Disc Player", "HDMI 1", "Live TV", "Video App"]

  test "success: each key goes out as a button of its player" do
    for {key, button} <- [
          up: "UP",
          ok: "ENTER",
          back: "BACK",
          home: "HOME",
          volume_up: "VOLUMEUP",
          mute: "MUTE",
          channel_down: "CHANNELDOWN",
          digit_7: "7",
          red: "RED",
          play: "PLAY",
          pause: "PAUSE"
        ] do
      assert {:ok, [action], _state} = press(on(), key)
      assert action == %{service: "webostv.button", entity: @tv, data: %{button: button}}
    end
  end

  test "success: it takes them while something plays too" do
    for state <- ["playing", "paused", "idle"],
        do: assert({:ok, [_up], _state} = press(tv(state, @inputs), :up))
  end

  test "failure: while it is off or away, it has no key, and nothing goes out" do
    for state <- ["off", "unavailable"] do
      assert keys(tv(state, @inputs)) == []

      for key <- [:up, :mute, :input_hdmi_1],
          do: assert({:error, _} = press(tv(state, @inputs), key))
    end
  end

  test "success: an input goes out by the name that the TV has for it" do
    for {key, name} <- [input_hdmi_1: "HDMI 1", input_tv: "Live TV"] do
      assert {:ok, [action], _state} = press(on(), key)

      assert action == %{
               service: "media_player.select_source",
               entity: @tv,
               data: %{source: name}
             }
    end

    named = attic("inputs:\n  HDMI 2: Disc Player\n")
    assert {:ok, [%{data: %{source: "Disc Player"}}], _state} = press(on(), :input_hdmi_2, named)
  end

  test "failure: an input that the TV does not name has no key, and it comes back by itself" do
    assert {:error, _reason} = press(on(), :input_hdmi_2)
    refute :input_hdmi_2 in keys(on())
    assert :input_hdmi_1 in keys(on())
    assert :input_hdmi_2 in keys(tv("on", ["HDMI 2" | @inputs]))
  end

  # After a start of Home Assistant, the list is empty until the TV was on once.
  test "failure: while nobody knows its inputs, it has the other keys only" do
    for list <- [nil, []] do
      assert :up in keys(tv("on", list))
      refute :input_hdmi_1 in keys(tv("on", list))
    end
  end

  test "success: an activity turns it on, and changes its input when it is on" do
    {:ok, first, asked} = watch(tv("off", []))
    {none, awake} = hear(asked, @apple_tv, "idle")
    {second, on} = hear(awake, @tv, "on", %{"source_list" => @inputs})

    assert for(actions <- [first, none, second], do: services(actions)) == [
             [{"remote.attic_apple_tv", "remote.send_command"}, {@tv, "media_player.turn_on"}],
             [],
             [{@tv, "media_player.select_source"}]
           ]

    assert %{"watch-apple-tv" => :on} = tiles(State.room(on, attic()))
  end

  test "failure: an activity goes on without an input that the TV does not name" do
    {:ok, _first, asked} = watch(tv("off", []))
    {[], awake} = hear(asked, @apple_tv, "idle")
    assert {[], on} = hear(awake, @tv, "on", %{"source_list" => ["Live TV"]})
    assert %{"watch-apple-tv" => :on} = tiles(State.room(on, attic()))
  end

  # The TV takes a button only while it is on. So one button for both would only turn it off.
  test "invariant: no button turns it on, also when a person writes one into its file" do
    own = attic("keys:\n  On: POWER\n  Power: POWER\n")

    for state <- ["on", "off"],
        key <- [:power_on, :power],
        do: assert({:error, _reason} = press(tv(state, @inputs), key, own))

    assert {:ok, [%{service: "media_player.turn_on"}], _state} = press(tv("off", []), :power_on)
    assert {:ok, [%{service: "media_player.turn_off"}], _state} = press(on(), :power_off)
  end

  test "success: nobody looks for a remote of it" do
    assert [@tv, @apple_tv, "remote.attic_apple_tv" | _its_text_field] = attic().entities
  end

  defp attic(more \\ "") do
    entities = "entity: #{@apple_tv}, remote.attic_apple_tv\n"

    [attic] =
      plans(%{
        "home/attic/tv.device" => "type: lg-tv\nentity: #{@tv}\n" <> more,
        "home/attic/apple-tv.device" => "type: apple-tv\n#{entities}input: HDMI 1\n"
      })

    attic
  end

  defp on, do: tv("on", @inputs)

  # What the house knows when the TV says this, and the Apple TV sleeps.
  defp tv(state, inputs) do
    {[], house} = hear(%State{linked?: true}, @apple_tv, "off")
    {[], house} = hear(house, "remote.attic_apple_tv", "on")
    {[], house} = hear(house, @tv, state, %{"source_list" => inputs})
    house
  end

  # Somebody has an automation in Home Assistant that turns the TV on. Without it, nothing can.
  defp hear(house, entity, state, more \\ %{}) do
    attributes = Map.merge(%{"supported_features" => 128 + 256}, more)
    State.hear(house, entity, %{state: state, attributes: attributes})
  end

  defp press(house, key, attic \\ attic()), do: State.key(house, attic, "home/attic/tv", key)
  defp watch(house), do: State.push(house, attic(), "home/attic/watch-apple-tv")

  defp keys(house) do
    [tv, _apple_tv] = State.room(house, attic()).devices
    tv.keys -- [:power_on, :power_off]
  end

  defp services(actions), do: for(action <- actions, do: {action.entity, action.service})
end
