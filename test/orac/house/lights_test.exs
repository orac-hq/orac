defmodule Orac.House.LightsTest do
  @moduledoc "What a screen gets of a light, a plug and a group, and what goes out to them. `Orac.HouseTest` has the rest."

  use Orac.HouseCase, async: true

  alias Orac.TestClock

  @barn "home/the-barn"
  @ceiling "home/the-barn/ceiling"
  @lamp "home/the-barn/reading-lamp"
  @stairs "home/the-barn/stairs"
  @coffee "home/the-barn/coffee-machine"
  @freezer "home/the-barn/freezer"
  @evening "home/the-barn/evening"
  @lights "home/the-barn/lights"

  # In milliseconds.
  @first_repeat 400
  @brighter 400
  @light_answer 3_000
  @tile_answer 10_000

  @timing [
    first_repeat: @first_repeat,
    brighter: @brighter,
    light_answer: @light_answer,
    tile_answer: @tile_answer,
    longest_hold: 4_000
  ]

  describe "the screens" do
    test "success: a wall switch and another app show on every open page", %{test: test} do
      house = barn_house(test)
      :ok = House.subscribe(house)
      switches(house, "light.barn_ceiling", "on", %{"brightness" => 153})
      assert_receive {:rooms, [_den, %{id: @barn, devices: devices}]}
      assert %{state: :on, levels: %{brightness: 60}} = Enum.find(devices, &(&1.id == @ceiling))
      assert %{state: :on} = Enum.find(devices, &(&1.id == @lights))
      switches(house, "light.barn_ceiling", "off")
      assert_receive {:rooms, [_den, %{id: @barn, devices: devices}]}
      assert %{state: :off, levels: %{}} = Enum.find(devices, &(&1.id == @ceiling))
    end

    test "success: a room with only such things answers while Home Assistant does", %{test: test} do
      house = barn_house(test)
      assert %{answering?: true, tiles: [], remote: nil, volume: nil} = barn_room(house)
      say(house, :down)
      assert %{answering?: false} = barn_room(house)
      assert device(house, @ceiling).state == :no_answer
    end

    # A hub or a television can be away, and a lamp has nothing to do with that.
    test "success: a light works while the rest of its room does not answer", %{test: test} do
      rooms =
        plans(%{
          "home/The Loft/tv.device" => "type: samsung-tv\nentity: media_player.loft_tv",
          "home/The Loft/lamp.device" => "type: light\nentity: light.loft"
        })

      house = start_house(test, rooms: rooms)
      say(house, {:state, "media_player.loft_tv", %{state: "unavailable", attributes: %{}}})
      say(house, {:state, "light.loft", switched("light.loft", "off")})

      assert [_den, %{answering?: false}] = House.rooms(house)
      assert House.push("home/the-loft", "home/the-loft/lamp", house) == :ok
      assert [%{service: "light.turn_on", entity: "light.loft"}] = sent()
    end
  end

  describe "a push" do
    test "success: it goes out at once, and its tile waits for the light itself", %{test: test} do
      house = barn_house(test)
      assert House.push(@barn, @ceiling, house) == :ok
      assert [%{service: "light.turn_on", entity: "light.barn_ceiling", data: %{}}] = sent()
      assert device(house, @ceiling).state == :changing
      switches(house, "light.barn_ceiling", "on")
      assert device(house, @ceiling).state == :on
    end

    @tag :capture_log
    test "failure: a light that refuses it, or that never says so, fails on its tile alone", %{
      test: test
    } do
      house = barn_house(test, answers: :by_hand)
      :ok = House.push(@barn, @ceiling, house)
      [action] = sent()
      say(house, {:refused, action, "It does not answer"})
      assert device(house, @ceiling).state == :failed

      :ok = House.push(@barn, @stairs, house)
      pass(house, @tile_answer - 1)
      assert device(house, @stairs).state == :changing
      pass(house, 1)
      assert device(house, @stairs).state == :failed
      assert not_taken() == []
    end

    test "failure: a light that is gone, or that has no power, says which of the two", %{
      test: test
    } do
      house = barn_house(test)
      switches(house, "light.barn_ceiling", "unavailable")
      assert House.push(@barn, @ceiling, house) == {:error, :no_answer}
      assert House.press({@barn, @ceiling}, :brightness_up, house) == {:error, :no_answer}
      assert House.push(@barn, "home/the-barn/chandelier", house) == {:error, :unknown_tile}
      assert sent() == []
    end
  end

  # An action can overtake another one on its way to a light. The light would then end at the wrong one.
  describe "one action at a time for each light" do
    test "success: the next one waits until the light has answered", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      tap(house, @stairs, :power_on)
      tap(house, @stairs, :power_off)
      assert [%{service: "light.turn_on"} = on] = sent()
      say(house, {:done, on})
      pass(house, 0)
      assert [%{service: "light.turn_off"}] = sent()
    end

    test "success: what waits becomes one action with what comes after it", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      switches(house, "light.barn_reading_lamp", "on", %{"brightness" => 153})
      for _time <- 1..3, do: tap(house, @lamp, :brightness_up)
      tap(house, @lamp, :colour_red)
      assert [%{data: %{brightness_pct: 70}} = first] = sent()
      assert %{levels: %{brightness: 90}, chosen: [:colour_red]} = device(house, @lamp)
      say(house, {:done, first})
      pass(house, 0)
      assert [%{service: "light.turn_on", data: data} = second] = sent()
      assert data == %{brightness_pct: 90, hs_color: [0, 100]}
      say(house, {:done, second})
      pass(house, 0)
      assert sent() == []
    end

    # A person who taps on, off and on again wants it on.
    test "success: the newest word on on and off is the one that counts", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      for key <- [:power_on, :power_off, :power_on], do: tap(house, @stairs, key)
      [first] = sent()
      say(house, {:done, first})
      pass(house, 0)
      assert [%{service: "light.turn_on"}] = sent()
      assert device(house, @stairs).state == :changing
    end

    test "success: two lights do not wait for each other", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      for id <- [@ceiling, @stairs, @coffee], do: :ok = House.push(@barn, id, house)

      assert Enum.map(sent(), & &1.entity) ==
               ["light.barn_ceiling", "light.barn_stairs", "switch.barn_coffee_machine"]
    end

    test "failure: with no answer, the next one goes out after some seconds", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      tap(house, @stairs, :power_on)
      tap(house, @stairs, :power_off)
      [on] = sent()
      pass(house, @light_answer - 1)
      assert sent() == []
      pass(house, 1)
      assert [%{service: "light.turn_off"} = off] = sent()

      # The late word on the first one says nothing about the second.
      say(house, {:done, on})
      tap(house, @stairs, :power_on)
      pass(house, 0)
      assert sent() == []
      say(house, {:done, off})
      pass(house, 0)
      assert [%{service: "light.turn_on"}] = sent()
    end

    # Orac counts the next step from the level that a person wants, and not from the one that the light had.
    test "success: a wish that waited has the whole time from the moment at which it goes out", %{
      test: test
    } do
      house = barn_house(test, answers: :by_hand)
      switches(house, "light.barn_ceiling", "on", %{"brightness" => 128})
      tap(house, @ceiling, :brightness_up)
      pass(house, 500)
      tap(house, @ceiling, :brightness_up)
      pass(house, @light_answer - 500)
      assert levels(sent()) == [60, 70]
      pass(house, @light_answer - 1)
      assert device(house, @ceiling).levels == %{brightness: 70}
      tap(house, @ceiling, :brightness_up)
      pass(house, 1)
      assert levels(sent()) == [80]
    end

    test "failure: a wish with no answer ends, and the light shows what it says", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      switches(house, "light.barn_ceiling", "on", %{"brightness" => 128})
      for _step <- 1..2, do: tap(house, @ceiling, :brightness_up)
      pass(house, 2 * @light_answer - 1)
      assert device(house, @ceiling).levels == %{brightness: 70}
      pass(house, 1)
      assert device(house, @ceiling).levels == %{brightness: 50}
    end

    @tag :capture_log
    test "failure: when a light refuses an older action, its tile waits for the newer one", %{
      test: test
    } do
      house = barn_house(test, answers: :by_hand)
      :ok = House.push(@barn, @ceiling, house)
      :ok = House.push(@barn, @ceiling, house)
      [first] = sent()
      say(house, {:refused, first, "It does not answer"})
      assert device(house, @ceiling).state == :changing
      [second] = sent()
      say(house, {:refused, second, "It does not answer"})
      assert device(house, @ceiling).state == :failed
    end
  end

  describe "a held key" do
    test "success: the light gets brighter step by step, until the finger goes", %{test: test} do
      house = barn_house(test)
      switches(house, "light.barn_ceiling", "on", %{"brightness" => 26})
      :ok = House.press({@barn, @ceiling}, :brightness_up, house)
      hold(house, @ceiling, :brightness_up, @first_repeat + @brighter)
      assert levels(sent()) == [20, 30, 40]
      :ok = House.release({@barn, @ceiling}, :brightness_up, house)
      pass(house, 10 * @brighter)
      assert sent() == []
    end

    test "invariant: darker ends at the lowest level, and the light stays on", %{test: test} do
      house = barn_house(test)
      switches(house, "light.barn_ceiling", "on", %{"brightness" => 64})
      :ok = House.press({@barn, @ceiling}, :brightness_down, house)
      hold(house, @ceiling, :brightness_down, @first_repeat + 6 * @brighter)
      sent = sent()
      assert levels(sent) == [15, 5, 1]
      assert Enum.all?(sent, &(&1.service == "light.turn_on"))
    end

    # A slow light gets fewer steps, and not a row of them that goes on after the finger.
    test "success: a slow light ends where the finger stopped", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      switches(house, "light.barn_ceiling", "on", %{"brightness" => 26})
      :ok = House.press({@barn, @ceiling}, :brightness_up, house)
      hold(house, @ceiling, :brightness_up, @first_repeat + 2 * @brighter)
      :ok = House.release({@barn, @ceiling}, :brightness_up, house)
      [first] = sent()
      assert levels([first]) == [20]
      assert device(house, @ceiling).levels == %{brightness: 50}
      say(house, {:done, first})
      pass(house, 0)
      assert [last] = sent()
      assert levels([last]) == [50]
      say(house, {:done, last})
      pass(house, 0)
      assert sent() == []
    end

    @tag :capture_log
    test "failure: a light that refuses it tells the finger once, and the key ends", %{test: test} do
      house = barn_house(test, answers: {:refused, 100})
      switches(house, "light.barn_ceiling", "on", %{"brightness" => 26})
      :ok = House.press({@barn, @ceiling}, :brightness_up, house)
      hold(house, @ceiling, :brightness_up, @first_repeat + 4 * @brighter)
      assert levels(sent()) == [20]
      assert not_taken() == [{{@barn, @ceiling}, :brightness_up, "Ceiling"}]
      assert device(house, @ceiling).levels == %{brightness: 10}
    end
  end

  describe "a tap, eg by Claude" do
    test "success: it is taken when the light has answered", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      ref = tap(house, @ceiling, :power_on)
      [action] = sent()
      pass(house, 0)
      refute_received {:tapped, ^ref, _result}
      say(house, {:done, action})
      pass(house, 0)
      assert_received {:tapped, ^ref, :taken}
    end

    test "success: with nothing to do, it is taken at once", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      switches(house, "light.barn_stairs", "on")
      ref = tap(house, @stairs, :power_on)
      assert sent() == []
      assert_received {:tapped, ^ref, :taken}
    end

    test "success: a group has taken it when the last of its things has", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      ref = tap(house, @evening, :power_on)
      [lamp, coffee] = sent()
      say(house, {:done, lamp})
      pass(house, 0)
      refute_received {:tapped, ^ref, _result}
      say(house, {:done, coffee})
      pass(house, 0)
      assert_received {:tapped, ^ref, :taken}
    end

    test "success: so has one whose action went out with a newer one", %{test: test} do
      house = barn_house(test, answers: :by_hand)
      switches(house, "light.barn_ceiling", "on", %{"brightness" => 153})
      refs = for _time <- 1..3, do: tap(house, @ceiling, :brightness_up)
      [first] = sent()
      say(house, {:done, first})
      pass(house, 0)
      assert [{_first, :taken}] = tapped()
      [second] = sent()
      say(house, {:done, second})
      pass(house, 0)
      assert Enum.sort(tapped()) == refs |> tl() |> Enum.map(&{&1, :taken}) |> Enum.sort()
    end

    @tag :capture_log
    test "failure: one thing of a group that refuses it ends the tap, with its name", %{
      test: test
    } do
      house = barn_house(test, answers: :by_hand)
      ref = tap(house, @evening, :power_on)
      [lamp, coffee] = sent()
      say(house, {:refused, coffee, "It does not answer"})
      say(house, {:done, lamp})
      pass(house, 0)
      assert tapped() == [{ref, {:not_taken, "Coffee Machine"}}]
      assert device(house, @coffee).state == :failed
    end

    @tag :capture_log
    test "failure: it says so too when a file hides that thing", %{test: test} do
      hidden = "type: switch\nentity: switch.barn_coffee_machine\nshow: no"
      rooms = barn(%{"home/The Barn/coffee-machine.device" => hidden})
      house = barn_house(test, rooms: rooms, answers: :by_hand)
      ref = tap(house, @evening, :power_on)
      [_lamp, coffee] = sent()
      say(house, {:refused, coffee, "It does not answer"})
      pass(house, 0)
      assert tapped() == [{ref, {:not_taken, {:hidden, "Coffee Machine"}}}]
    end

    @tag :capture_log
    test "failure: when the link breaks, each tap hears of it once, and nothing goes out later",
         %{
           test: test
         } do
      house = barn_house(test, answers: :by_hand)
      switches(house, "light.barn_ceiling", "on", %{"brightness" => 153})
      group = tap(house, @evening, :power_on)
      first = tap(house, @ceiling, :brightness_up)
      waits = tap(house, @ceiling, :brightness_up)

      assert Enum.map(sent(), & &1.entity) == [
               "light.barn_reading_lamp",
               "switch.barn_coffee_machine",
               "light.barn_ceiling"
             ]

      say(house, :down)
      pass(house, 0)

      assert Enum.sort(tapped()) ==
               Enum.sort([
                 {group, {:not_taken, "Reading Lamp"}},
                 {first, {:not_taken, "Ceiling"}},
                 {waits, {:not_taken, "Ceiling"}}
               ])

      say(house, :up)
      pass(house, 2 * @light_answer)
      assert sent() == []
    end
  end

  describe "a thing that asks first" do
    setup %{test: test} do
      house = barn_house(test)
      switches(house, "switch.barn_freezer", "on")
      %{house: house}
    end

    test "invariant: with no yes, no push and no key turns it off", %{house: house} do
      asks = {:error, :asks}
      assert House.push(@barn, @freezer, house) == asks
      assert House.press({@barn, @freezer}, :power_off, house) == asks
      assert House.tap({@barn, @freezer}, :power_off, house) == asks
      assert House.push(@barn, @evening, house) == :ok
      refute "switch.barn_freezer" in Enum.map(sent(), & &1.entity)
      assert device(house, @freezer).state == :on
    end

    test "success: after a yes, the same push turns it off", %{house: house} do
      assert House.confirm_push(@barn, @freezer, house) == :ok
      assert [%{service: "switch.turn_off", entity: "switch.barn_freezer"}] = sent()
      assert device(house, @freezer).state == :changing
    end

    test "success: after a yes, the key goes out, and the caller hears that it was taken", %{
      house: house
    } do
      assert {:ok, ref} = House.confirm_tap({@barn, @freezer}, :power_off, house)
      assert [%{service: "switch.turn_off", entity: "switch.barn_freezer"}] = sent()
      pass(house, 0)
      assert tapped() == [{ref, :taken}]
    end

    test "failure: a yes makes nothing work that does not work", %{house: house} do
      assert House.confirm_push(@barn, "home/the-barn/gate", house) == {:error, :not_named}
      say(house, :down)
      assert House.confirm_push(@barn, @freezer, house) == {:error, :no_answer}

      assert House.confirm_tap({@barn, @freezer}, :power_off, house) == {:error, :no_answer}
      assert sent() == []
    end
  end

  describe "a thing with a time" do
    @now ~U[2026-02-03 19:00:00Z]
    @minute 60_000
    @blanket "home/the-barn/blanket"
    @blanket_file "type: blanket\nentity: switch.barn_blanket\noff after: 90 minutes"

    # The blanket came on 30 minutes ago, so it has an hour left.
    setup %{test: test} = context do
      barn = barn(%{"home/The Barn/blanket.device" => @blanket_file})
      house = barn_house(test, rooms: barn, now: @now)
      warm(house, "on", Map.get(context, :on_since, -30))
      %{house: house}
    end

    test "success: it goes off when its time is over, and not before", %{house: house} do
      pass(house, 60 * @minute - 1)
      assert sent() == []

      pass(house, 1)
      assert [%{service: "switch.turn_off", entity: "switch.barn_blanket"}] = sent()
      assert %{state: :changing, off_at: nil} = device(house, @blanket)
      warm(house, "off", 60)
      assert device(house, @blanket).state == :off
    end

    @tag :capture_log
    test "failure: one Off goes out, and then its tile says that it failed", %{house: house} do
      pass(house, 60 * @minute)
      assert [_off] = sent()
      pass(house, 600 * @minute)
      assert sent() == []
      assert device(house, @blanket).state == :failed
    end

    test "success: a person who turns it off and on again has the whole time", %{house: house} do
      warm(house, "off", 10)
      warm(house, "on", 20)
      pass(house, 110 * @minute - 1)
      assert sent() == []
      pass(house, 1)
      assert [%{service: "switch.turn_off", entity: "switch.barn_blanket"}] = sent()
    end

    @tag on_since: -500
    test "success: when Orac starts after the end of the time, it goes off at once", %{
      house: house
    } do
      pass(house, 0)
      assert [%{service: "switch.turn_off", entity: "switch.barn_blanket"}] = sent()
    end

    # Its timers stand still then. So it looks at the clock again and again.
    test "success: it goes off a minute at most after the computer woke up", %{house: house} do
      pass(house, 5 * @minute)
      TestClock.sleep(:house, 300 * @minute)
      assert sent() == []
      pass(house, @minute)
      assert [%{service: "switch.turn_off", entity: "switch.barn_blanket"}] = sent()
    end

    test "failure: with no link, it goes off as soon as the link is back", %{house: house} do
      say(house, :down)
      pass(house, 100 * @minute)
      assert sent() == []
      warm(house, "on", -30)
      say(house, :up)
      pass(house, 0)
      assert [%{service: "switch.turn_off", entity: "switch.barn_blanket"}] = sent()
    end

    test "success: a new start of Home Assistant gives it no more time", %{house: house} do
      say(house, :down)
      pass(house, 20 * @minute)
      warm(house, "on", 20)
      say(house, :up)
      pass(house, 40 * @minute - 1)
      assert sent() == []
      pass(house, 1)
      assert [%{service: "switch.turn_off", entity: "switch.barn_blanket"}] = sent()
    end

    @tag :tmp_dir
    test "success: a new start of Orac and of Home Assistant gives it no more time", context do
      warm(start_again(context), "on", -30)
      house = start_again(context)
      warm(house, "on", 0)
      pass(house, 60 * @minute - 1)
      assert sent() == []
      pass(house, 1)
      assert [%{service: "switch.turn_off", entity: "switch.barn_blanket"}] = sent()

      warm(house, "off", 60)
      house = start_again(context)
      warm(house, "on", 70)
      assert device(house, @blanket).off_at == by_the_clock(DateTime.add(@now, 160, :minute))
    end

    test "success: a new file with another time counts at once, also for what is on", %{
      house: house
    } do
      shorter = String.replace(@blanket_file, "90", "40")
      [barn] = barn(%{"home/The Barn/blanket.device" => shorter})
      send(house, {:files, [den(), barn]})
      pass(house, 10 * @minute - 1)
      assert sent() == []
      pass(house, 1)
      assert [%{service: "switch.turn_off", entity: "switch.barn_blanket"}] = sent()
    end

    defp start_again(context) do
      barn = barn(%{"home/The Barn/blanket.device" => @blanket_file})
      barn_house(context.test, rooms: barn, now: @now, since: since_again(context))
    end

    # The blanket goes on or off so many minutes from the start.
    defp warm(house, state, minutes) do
      since = DateTime.add(@now, minutes, :minute)
      say(house, {:state, "switch.barn_blanket", %{state: state, attributes: %{}, since: since}})
      _rooms = House.rooms(house)
      :ok
    end
  end

  # The file of a lamp can go while an action for it waits.
  test "success: what a file of the house takes away gets nothing more", %{test: test} do
    house = barn_house(test, answers: :by_hand)
    :ok = House.push(@barn, @ceiling, house)
    send(house, {:files, [den()]})
    assert [%{id: "home/the-den"}] = House.rooms(house)
    assert House.push(@barn, @ceiling, house) == {:error, :unknown_room}
    pass(house, 2 * @tile_answer)
    assert [%{entity: "light.barn_ceiling"}] = sent()
  end

  # The Den, which has no such thing, and then the Barn, where each thing is off.
  defp barn_house(test, opts \\ []) do
    house = start_house(test, Keyword.merge([rooms: barn(), timing: @timing], opts))
    for {entity, report} <- barn_reports(), do: say(house, {:state, entity, report})
    _rooms = House.rooms(house)
    house
  end

  defp switches(house, entity, state, says \\ %{}) do
    say(house, {:state, entity, switched(entity, state, says)})
    _rooms = House.rooms(house)
    :ok
  end

  defp barn_room(house), do: Enum.find(House.rooms(house), &(&1.id == @barn))
  defp device(house, id), do: Enum.find(barn_room(house).devices, &(&1.id == id))

  defp tap(house, id, key) do
    {:ok, ref} = House.tap({@barn, id}, key, house)
    ref
  end

  # What the taps of this test came to, since the last time that it asked.
  defp tapped do
    receive do
      {:tapped, ref, result} -> [{ref, result} | tapped()]
    after
      0 -> []
    end
  end

  # A finger stays down for so long, and the page says so every 0.3 seconds.
  defp hold(house, id, key, time) when time > 0 do
    step = min(time, 300)
    pass(house, step)
    :ok = House.still_down({@barn, id}, key, house)
    hold(house, id, key, time - step)
  end

  defp hold(house, _id, _key, _no_time_left), do: pass(house, 0)

  defp levels(actions), do: for(%{data: %{brightness_pct: level}} <- actions, do: level)
end
