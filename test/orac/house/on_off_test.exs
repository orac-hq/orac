defmodule Orac.House.OnOffTest do
  use Orac.HouseCase, async: true

  import Orac.TestState

  alias Orac.House.{Key, Panel, State}

  @lamp "home/the-barn/reading-lamp"
  @ceiling "home/the-barn/ceiling"
  @stairs "home/the-barn/stairs"
  @tree "home/the-barn/christmas-tree"
  @coffee "home/the-barn/coffee-machine"
  @freezer "home/the-barn/freezer"
  @evening "home/the-barn/evening"
  @lights "home/the-barn/lights"

  describe "a push on a light or a plug" do
    test "success: it turns on what is off, and off what is on" do
      off = barn_with()
      on = barn_with(%{"light.barn_ceiling" => %{}, "switch.barn_coffee_machine" => %{}})

      assert sent(off, @ceiling) == [{"light.barn_ceiling", "turn_on", %{}}]
      assert sent(on, @ceiling) == [{"light.barn_ceiling", "turn_off", %{}}]
      assert sent(off, @coffee) == [{"switch.barn_coffee_machine", "turn_on", %{}}]
      assert sent(on, @coffee) == [{"switch.barn_coffee_machine", "turn_off", %{}}]
    end

    test "success: its tile says that it is on its way, until Home Assistant says that it is so" do
      state = barn_with()
      assert %{state: :off, off?: true, push: :acts} = device(state, @ceiling)
      pushed = push(state, @ceiling)
      assert %{state: :changing, off?: false} = device(pushed, @ceiling)
      assert %{state: :on, off?: false} = device(turns(pushed, "light.barn_ceiling"), @ceiling)
    end

    test "success: another push on that way sends the same once more, and never the opposite" do
      for {state, turn} <- [
            {barn_with(), "turn_on"},
            {barn_with(%{"light.barn_stairs" => %{}}), "turn_off"}
          ] do
        pushed = push(state, @stairs)
        assert sent(pushed, @stairs) == [{"light.barn_stairs", turn, %{}}]
        assert device(push(pushed, @stairs), @stairs).state == :changing
      end
    end

    test "success: a word of the light that says nothing new leaves the push on its way" do
      pushed = push(barn_with(), @ceiling)
      same = hear(pushed, "light.barn_ceiling", switched("light.barn_ceiling", "off"))
      assert device(same, @ceiling).state == :changing
    end

    test "failure: with no such word in time, the tile says so, and the next push does it again" do
      failed = give_up(push(barn_with(), @ceiling), "light.barn_ceiling")
      assert %{state: :failed, off?: false} = device(failed, @ceiling)
      assert sent(failed, @ceiling) == [{"light.barn_ceiling", "turn_on", %{}}]
      assert device(push(failed, @ceiling), @ceiling).state == :changing
      assert device(turns(failed, "light.barn_ceiling"), @ceiling).state == :on
    end

    # So a question can say it first.
    test "invariant: a light says what the next push does, also while one is on its way and after one failed" do
      off = barn_with()
      on = barn_with(%{"light.barn_ceiling" => %{}})
      failed = &give_up(push(&1, @ceiling), "light.barn_ceiling")

      for {state, way} <- [
            {off, :on},
            {on, :off},
            {push(off, @ceiling), :on},
            {push(on, @ceiling), :off},
            {failed.(off), :on},
            {failed.(on), :off}
          ] do
        assert device(state, @ceiling).turns == way
        assert sent(state, @ceiling) == [{"light.barn_ceiling", "turn_#{way}", %{}}]
      end
    end

    test "failure: when Home Assistant refuses it, the tile says so at once" do
      {:ok, [action], pushed} = State.push(barn_with(), plan(), @coffee)
      assert device(State.refuse(pushed, action) |> elem(1), @coffee).state == :failed
    end

    # Somebody turned it on with the wall switch a moment before, and the word of it was still on its way.
    test "success: a light that is so already takes a push back with a key" do
      on = barn_with(%{"light.barn_stairs" => %{}})
      assert {:ok, [], ^on} = State.key(on, plan(), @stairs, :power_on)
    end

    test "success: another app and a wall switch count like a push" do
      off = barn_with()
      on = turns(off, "light.barn_ceiling")
      assert device(on, @ceiling).state == :on
      assert device(turns(on, "light.barn_ceiling", "off"), @ceiling).state == :off
    end

    test "failure: a light with no power does not answer, and the others go on" do
      state = hear(barn_with(), "light.barn_ceiling", away())
      assert %{state: :no_answer, off?: false, turns: nil, keys: []} = device(state, @ceiling)
      assert State.push(state, plan(), @ceiling) == {:error, :no_answer}
      assert State.key(state, plan(), @ceiling, :power_on) == {:error, :no_answer}
      assert device(state, @stairs).state == :off
      assert sent(state, @stairs) == [{"light.barn_stairs", "turn_on", %{}}]
    end

    test "failure: one that goes away while a push is on its way has no push left when it comes back" do
      gone = barn_with() |> push(@ceiling) |> hear("light.barn_ceiling", away())
      assert device(gone, @ceiling).state == :no_answer
      back = hear(gone, "light.barn_ceiling", switched("light.barn_ceiling", "off"))
      assert device(back, @ceiling).state == :off
      assert State.waits(back) == %{}
    end

    test "failure: while Home Assistant does not answer, no light does" do
      {[], state} = State.link(push(barn_with(), @ceiling), false)

      for id <- [@ceiling, @coffee, @evening, @lights] do
        assert device(state, id).state == :no_answer
        assert State.push(state, plan(), id) == {:error, :no_answer}
      end
    end

    # A chandelier has several lights in Home Assistant, and it is one thing for a person.
    test "success: one thing with several entities is one tile" do
      chandelier = "type: light\nentity: light.one, light.two"
      [barn] = plans(%{"home/The Barn/chandelier.device" => chandelier})
      one = %{state: "on", attributes: %{"supported_color_modes" => ["brightness"]}}
      state = %State{linked?: true} |> hear("light.one", one) |> hear("light.two", away())
      id = "home/the-barn/chandelier"

      assert %{state: :on, push: :acts} = device(state, id, barn)
      assert sent(state, id, barn) == [{"light.one", "turn_off", %{}}]
      both = hear(state, "light.two", %{one | state: "off"})
      assert sent(both, id, barn) == [{"light.one", "turn_off", %{}}]

      assert sent(turns(both, "light.one", "off"), id, barn) ==
               [{"light.one", "turn_on", %{}}, {"light.two", "turn_on", %{}}]
    end
  end

  describe "a thing whose tile only opens its panel" do
    # Eg a plug that gets its orders by radio, and that sends no answer.
    test "success: one that cannot say whether it is on has On and Off there" do
      guess = %{state: "on", attributes: %{"assumed_state" => true}}
      state = hear(barn_with(), "switch.barn_coffee_machine", guess)

      assert %{state: nil, push: :opens, off?: false, turns: nil, has: has, keys: has} =
               device = device(state, @coffee)

      assert has == [:power_on, :power_off]
      assert keys_on(device.panel) == [:power_on, :power_off]
      assert State.push(state, plan(), @coffee) == {:error, :unknown_tile}
      assert sent(state, @coffee, :power_on) == [{"switch.barn_coffee_machine", "turn_on", %{}}]
      assert sent(state, @coffee, :power_off) == [{"switch.barn_coffee_machine", "turn_off", %{}}]
      assert State.key(state, plan(), @coffee, :power) == {:error, :no_such_key}
    end

    # It says "on" for as long as nobody presses Off, also when it is off. So only the end of the action counts.
    test "success: a key there ends when Home Assistant is done with it" do
      guess = %{state: "on", attributes: %{"assumed_state" => true}}
      state = hear(barn_with(), "switch.barn_coffee_machine", guess)
      {:ok, [action], pressed} = State.key(state, plan(), @coffee, :power_on)
      assert device(pressed, @coffee).state == :changing
      assert device(State.done(pressed, action), @coffee).state == nil
    end

    test "success: a plug that has not said yet whether it is on is such a thing too" do
      state =
        hear(barn_with(), "switch.barn_coffee_machine", %{state: "unknown", attributes: %{}})

      assert %{state: nil, push: :opens} = device(state, @coffee)
      assert State.push(state, plan(), @coffee) == {:error, :unknown_tile}
    end

    test "success: a light has them there too, before its level and its colours" do
      guess = %{"assumed_state" => true, "supported_color_modes" => ["color_temp"]}
      state = hear(barn_with(), "light.barn_reading_lamp", %{state: "on", attributes: guess})

      assert device(state, @lamp).panel.rows == [
               [{:key, :power_on, "On"}, {:key, :power_off, "Off"}],
               [{:block, :brightness}, {:block, :colours}]
             ]
    end

    test "success: in a panel of a person's own, they stand where its file has them" do
      own = &%{"home/The Barn/coffee-machine.orac" => &1}
      guess = %{state: "on", attributes: %{"assumed_state" => true}}
      state = hear(barn_with(), "switch.barn_coffee_machine", guess)
      on = {:key, :power_on, "On"}
      off = {:key, :power_off, "Off"}

      for {text, rows} <- [{"Off\nOn", [[off], [on]]}, {"Off, ...", [[off, on]]}, {"On", [[on]]}] do
        [barn] = barn(own.(text))
        assert device(state, @coffee, barn).panel.rows == rows
      end

      # A tile that turns its thing on and off can have a panel with the two as well.
      [barn] = barn(own.("On, Off"))
      assert %{push: :acts, panel: %{rows: [[^on, ^off]]}} = device(barn_with(), @coffee, barn)
    end
  end

  describe "a thing that asks first" do
    test "success: a freezer asks before its Off, and never before its On" do
      off = barn_with()
      assert %{state: :off, push: :acts, asks: [], panel: %{rows: []}} = device(off, @freezer)
      assert sent(off, @freezer) == [{"switch.barn_freezer", "turn_on", %{}}]
      assert {:ok, [], _state} = State.key(off, plan(), @freezer, :power_off)

      on = barn_with(%{"switch.barn_freezer" => %{}})
      assert %{state: :on, push: :asks, asks: [:power_off]} = device = device(on, @freezer)
      assert device.keys == [:power_on, :power_off]
      assert State.push(on, plan(), @freezer) == {:error, :asks}
      assert State.key(on, plan(), @freezer, :power_off) == {:error, :asks}
    end

    test "success: with the yes of a person, it goes off" do
      on = barn_with(%{"switch.barn_freezer" => %{}})
      {:ok, [action], pushed} = State.push(on, plan(), @freezer, true)
      assert %{service: "switch.turn_off", entity: "switch.barn_freezer"} = action
      assert {:ok, [^action], ^pushed} = State.key(on, plan(), @freezer, :power_off, true)
      assert %{state: :changing} = device(pushed, @freezer)
      assert device(turns(pushed, "switch.barn_freezer", "off"), @freezer).state == :off
    end

    # An impatient person pushes twice, and has said yes already.
    test "success: one yes is enough while the Off is on its way, and after it failed the next push asks" do
      on = barn_with(%{"switch.barn_freezer" => %{}})
      {:ok, [action], pushed} = State.push(on, plan(), @freezer, true)
      assert %{push: :acts, asks: []} = device(pushed, @freezer)
      assert {:ok, [^action], _state} = State.push(pushed, plan(), @freezer)
      failed = give_up(pushed, "switch.barn_freezer")
      assert %{state: :failed, push: :asks} = device(failed, @freezer)
      assert State.push(failed, plan(), @freezer) == {:error, :asks}
    end

    test "failure: nobody has to answer for a thing that does not answer itself" do
      state = barn_with(%{"switch.barn_freezer" => %{}}, %{"switch.barn_freezer" => away()})
      assert %{state: :no_answer, push: :acts, asks: []} = device(state, @freezer)
      assert State.push(state, plan(), @freezer) == {:error, :no_answer}
      assert State.key(state, plan(), @freezer, :power_off) == {:error, :no_answer}
    end

    test "success: a file can name any key, and the other ones of that thing ask nobody" do
      [barn] = barn(%{"home/The Barn/reading-lamp.device" => lamp("ask: On, Red")})
      off = barn_with()
      assert %{push: :asks, asks: asks} = asks(off, @lamp, barn)
      assert [:power, :power_on, :colour_red] -- asks == []
      assert State.key(off, barn, @lamp, :power) == {:error, :asks}
      on = barn_with(%{"light.barn_reading_lamp" => %{"brightness" => 153}})
      assert %{push: :acts, asks: [:colour_red]} = asks(on, @lamp, barn)
      assert sent(on, @lamp, barn) == [{"light.barn_reading_lamp", "turn_off", %{}}]
    end

    # Brighter and each colour turn a light on that is off.
    test "invariant: what asks before its On comes on by no other key without a yes" do
      [barn] = barn(%{"home/The Barn/reading-lamp.device" => lamp("ask: On")})
      off = barn_with()

      for key <- device(off, @lamp, barn).keys -- [:power_off],
          do: assert({key, State.key(off, barn, @lamp, key)} == {key, {:error, :asks}})

      on = barn_with(%{"light.barn_reading_lamp" => %{}})
      assert %{push: :acts, asks: []} = asks(on, @lamp, barn)
    end

    # The key between brighter and darker does what the tile does.
    test "success: with Power after ask, both ways ask" do
      [barn] = barn(%{"home/The Barn/reading-lamp.device" => lamp("ask: Power")})
      on = barn_with(%{"light.barn_reading_lamp" => %{}})
      assert %{push: :asks, asks: [:power, :power_on | _more]} = asks(barn_with(), @lamp, barn)
      assert %{push: :asks, asks: [:power, :power_off]} = asks(on, @lamp, barn)
    end

    test "success: a group asks when its own file says so" do
      group = "type: group\ndevices: reading-lamp, coffee-machine\nask: Off"
      [barn] = barn(%{"home/The Barn/evening.device" => group})
      on = barn_with(%{"switch.barn_coffee_machine" => %{}})
      assert %{push: :asks, asks: [:power, :power_off]} = asks(on, @evening, barn)
      assert State.push(on, barn, @evening) == {:error, :asks}
      assert sent(on, @coffee, barn) == [{"switch.barn_coffee_machine", "turn_off", %{}}]

      assert {:ok, [%{entity: "switch.barn_coffee_machine"}], _state} =
               State.push(on, barn, @evening, true)
    end

    defp lamp(line), do: "type: light\nentity: light.barn_reading_lamp\n" <> line
    defp asks(state, id, barn), do: state |> device(id, barn) |> Map.take([:push, :asks])
  end

  describe "a thing with a time" do
    @blanket "home/the-barn/blanket"
    @heater "home/the-barn/heater"
    @warm "home/the-barn/warm"

    # The blanket may stay on for 90 minutes. The time of the group is shorter, and it does not count for the freezer.
    @with_time %{
      "home/The Barn/blanket.device" =>
        "type: blanket\nentity: switch.barn_blanket\noff after: 90 minutes",
      "home/The Barn/heater.device" => "type: heater\nentity: switch.barn_heater",
      "home/The Barn/warm.device" =>
        "type: group\ndevices: heater, freezer\noff after: 30 minutes"
    }

    @on_since ~U[2026-02-03 19:00:00Z]

    test "success: its tile says until when it stays on, by the clock of the house" do
      state = with_time(["switch.barn_blanket"])
      assert device(state, @blanket, timed()).off_at == by_the_clock(after_minutes(90))
      assert device(state, @heater, timed()).off_at == nil
      off = hear(state, "switch.barn_blanket", since("off", 45))
      assert device(off, @blanket, timed()).off_at == nil
    end

    test "success: the shorter time counts, of the thing and of a group with it" do
      state = with_time(["switch.barn_heater", "switch.barn_blanket"])
      assert device(state, @heater, timed()).off_at == by_the_clock(after_minutes(30))
      assert device(state, @warm, timed()).off_at == by_the_clock(after_minutes(30))
    end

    test "success: a group says when its last thing goes off, if each one that is on has a time" do
      heat = "type: group\ndevices: heater, blanket, coffee-machine"
      [barn] = barn(Map.put(@with_time, "home/The Barn/heat.device", heat))
      heat = "home/the-barn/heat"
      state = with_time(["switch.barn_heater", "switch.barn_blanket"])
      assert device(state, heat, barn).off_at == by_the_clock(after_minutes(90))
      with_coffee = turns(state, "switch.barn_coffee_machine")
      assert device(with_coffee, heat, barn).off_at == nil
    end

    test "invariant: a freezer that asks first has no time from its group" do
      state = with_time(["switch.barn_freezer"])
      assert device(state, @freezer, timed()).off_at == nil
      assert State.next_off(state, [timed()]) == nil
      assert {[], ^state} = State.time_over(state, [timed()], after_minutes(5_000))
    end

    test "success: the time of a group counts for a thing that asks only before its On" do
      heater = "type: heater\nentity: switch.barn_heater\nask: On"
      [barn] = barn(Map.put(@with_time, "home/The Barn/heater.device", heater))
      state = with_time(["switch.barn_heater"])
      assert device(state, @heater, barn).off_at == by_the_clock(after_minutes(30))
    end

    test "success: at the end of its time, each thing goes off once, whoever turned it on" do
      state = with_time(["switch.barn_heater", "switch.barn_blanket"])
      assert State.next_off(state, [timed()]) == after_minutes(30)
      assert {[], ^state} = State.time_over(state, [timed()], after_minutes(29))

      {actions, state} = State.time_over(state, [timed()], after_minutes(30))
      assert in_short(actions) == [{"switch.barn_heater", "turn_off", %{}}]
      assert %{state: :changing, off_at: nil} = device(state, @heater, timed())
      assert State.next_off(state, [timed()]) == after_minutes(90)
      assert {[], ^state} = State.time_over(state, [timed()], after_minutes(31))

      state = hear(state, "switch.barn_heater", since("off", 30))
      assert device(state, @heater, timed()).state == :off
      again = hear(state, "switch.barn_heater", since("on", 40))
      assert State.next_off(again, [timed()]) == after_minutes(70)
    end

    # Nobody sees it on a page, so nobody turns it off there.
    test "success: a thing that a file hides goes off too" do
      hidden = "type: blanket\nentity: switch.barn_blanket\nshow: no\noff after: 90 minutes"
      barn = barn(%{"home/The Barn/blanket.device" => hidden})
      state = with_time(["switch.barn_blanket"])
      assert State.next_off(state, barn) == after_minutes(90)
      {actions, _state} = State.time_over(state, barn, after_minutes(90))
      assert in_short(actions) == [{"switch.barn_blanket", "turn_off", %{}}]
    end

    test "success: a thing goes off too when Home Assistant only guesses that it is on" do
      guess = put_in(since("on", 0), [:attributes, "assumed_state"], true)
      state = hear(with_time([]), "switch.barn_blanket", guess)
      assert State.next_off(state, [timed()]) == after_minutes(90)
      {actions, _state} = State.time_over(state, [timed()], after_minutes(90))
      assert in_short(actions) == [{"switch.barn_blanket", "turn_off", %{}}]
    end

    test "failure: a thing that stays on says so on its tile, and gets no other Off" do
      state = with_time(["switch.barn_blanket"])
      {[_off], state} = State.time_over(state, [timed()], after_minutes(90))
      failed = give_up(state, "switch.barn_blanket")
      assert %{state: :failed, off_at: nil} = device(failed, @blanket, timed())
      assert State.next_off(failed, [timed()]) == nil
      assert {[], ^failed} = State.time_over(failed, [timed()], after_minutes(200))
    end

    test "failure: while nobody can reach it, it has no time, and then it goes off at once" do
      state = with_time(["switch.barn_blanket"])
      {[], down} = State.link(state, false)
      gone = hear(state, "switch.barn_blanket", away())

      for state <- [down, gone] do
        assert device(state, @blanket, timed()).off_at == nil
        assert {[], ^state} = State.time_over(state, [timed()], after_minutes(100))
      end

      {[], up} = State.link(down, true)
      assert State.next_off(up, [timed()]) == after_minutes(90)

      assert {[%{service: "switch.turn_off"}], _state} =
               State.time_over(up, [timed()], after_minutes(100))
    end

    # Home Assistant gives it a new moment each time.
    test "success: its time goes on while it is away, and while Home Assistant starts again" do
      state = with_time(["switch.barn_blanket"])
      {[], down} = State.link(state, false)
      {[], up} = down |> hear("switch.barn_blanket", since("on", 40)) |> State.link(true)

      for back <- [
            up,
            says(state, [away(), since("on", 40)]),
            says(state, [away(), since("unknown", 39), since("on", 40), away(), since("on", 70)]),
            state |> miss("switch.barn_blanket") |> says([since("on", 40)])
          ] do
        assert State.next_off(back, [timed()]) == after_minutes(90)
        assert device(back, @blanket, timed()).off_at == by_the_clock(after_minutes(90))
      end
    end

    test "success: only an off ends its time, also when it was away" do
      state = with_time(["switch.barn_blanket"])
      again = says(state, [away(), since("off", 40), away(), since("on", 50)])
      assert State.next_off(again, [timed()]) == after_minutes(140)
      new = says(with_time([]), [away(), since("unknown", 39), since("on", 40)])
      assert State.next_off(new, [timed()]) == after_minutes(130)
    end

    test "failure: when its Off did nothing, it gets another one after it was away" do
      state = with_time(["switch.barn_blanket"])
      {[_off], state} = State.time_over(state, [timed()], after_minutes(90))
      failed = give_up(state, "switch.barn_blanket")
      {[], down} = State.link(failed, false)
      {[], up} = State.link(down, true)

      for back <- [
            up,
            says(failed, [away(), since("on", 100)]),
            failed |> miss("switch.barn_blanket") |> says([since("on", 100)])
          ] do
        assert {[%{service: "switch.turn_off", entity: "switch.barn_blanket"}], after_it} =
                 State.time_over(back, [timed()], after_minutes(100))

        assert {[], _the_same} = State.time_over(after_it, [timed()], after_minutes(200))
      end
    end

    # Home Assistant says every minute how much power a plug takes, and another level of a lamp.
    test "success: only another state begins its time again" do
      state = with_time(["switch.barn_blanket"])
      same = put_in(since("on", 0), [:attributes, "power"], 80)

      assert State.next_off(hear(state, "switch.barn_blanket", same), [timed()]) ==
               after_minutes(90)
    end

    test "failure: with no moment from Home Assistant, there is nothing to count from" do
      state = turns(with_time([]), "switch.barn_blanket")
      assert %{state: :on, off_at: nil} = device(state, @blanket, timed())
      assert State.next_off(state, [timed()]) == nil
    end

    test "success: a thing whose file goes has no time any more" do
      state = with_time(["switch.barn_blanket"])
      {[_off], state} = State.time_over(state, [timed()], after_minutes(90))
      assert State.keep(state, [plan()]).over == %{}
    end

    defp timed do
      [barn] = barn(@with_time)
      barn
    end

    # The Barn with a blanket and a heater. What is on there came on at the same moment.
    defp with_time(on) do
      for entity <- ["switch.barn_blanket", "switch.barn_heater", "switch.barn_freezer"],
          reduce: barn_with() do
        state -> hear(state, entity, since(if(entity in on, do: "on", else: "off"), 0))
      end
    end

    # What the blanket says, one after the other.
    defp says(state, reports),
      do: Enum.reduce(reports, state, &hear(&2, "switch.barn_blanket", &1))

    defp since(state, minutes),
      do: %{state: state, attributes: %{}, since: after_minutes(minutes)}

    defp after_minutes(minutes), do: DateTime.add(@on_since, minutes, :minute)
  end

  describe "a group" do
    test "success: a push turns all of it off when anything in it is on, and else all of it on" do
      assert sent(barn_with(), @evening) == [
               {"light.barn_reading_lamp", "turn_on", %{}},
               {"switch.barn_coffee_machine", "turn_on", %{}}
             ]

      one_on = barn_with(%{"switch.barn_coffee_machine" => %{}})
      assert %{state: :on, turns: :off} = device(one_on, @evening)
      assert sent(one_on, @evening) == [{"switch.barn_coffee_machine", "turn_off", %{}}]
    end

    test "success: its tile and the ones of its things say that they are on their way" do
      pushed = push(barn_with(), @evening)
      for id <- [@evening, @lamp, @coffee], do: assert(device(pushed, id).state == :changing)
      assert device(pushed, @ceiling).state == :off
    end

    # A person can turn it off again at once, also when one lamp in it never answers.
    test "success: it is on as soon as one of its things is, and the next push turns it off" do
      half = barn_with() |> push(@evening) |> turns("switch.barn_coffee_machine")
      assert device(half, @evening).state == :on
      assert device(half, @lamp).state == :changing

      assert sent(half, @evening) == [
               {"light.barn_reading_lamp", "turn_off", %{}},
               {"switch.barn_coffee_machine", "turn_off", %{}}
             ]
    end

    test "success: it is off only when each of its things is" do
      both = barn_with(%{"light.barn_reading_lamp" => %{}, "switch.barn_coffee_machine" => %{}})
      half = both |> push(@evening) |> turns("light.barn_reading_lamp", "off")
      assert device(half, @evening).state == :changing
      done = turns(half, "switch.barn_coffee_machine", "off")
      assert device(done, @evening).state == :off
    end

    test "failure: it says so when nothing in it did what the push wanted" do
      pushed = push(barn_with(), @evening)
      half = give_up(pushed, "light.barn_reading_lamp")
      assert device(half, @evening).state == :changing
      assert device(half, @lamp).state == :failed
      assert device(give_up(half, "switch.barn_coffee_machine"), @evening).state == :failed
      done = turns(half, "switch.barn_coffee_machine")
      assert device(done, @evening).state == :on
      assert device(done, @lamp).state == :failed
    end

    test "success: a push on one of its things says nothing on the tile of the group" do
      pushed = push(barn_with(), @coffee)
      assert device(pushed, @coffee).state == :changing
      assert device(pushed, @evening).state == :off
    end

    # A fan heater gets hot, so only its own push turns it on.
    test "success: what asks before its On goes off with the group, and never comes on with it" do
      heater = "type: heater\nentity: switch.barn_heater\nask: On"
      warm = "type: group\ndevices: heater, coffee-machine"

      [barn] =
        barn(%{"home/The Barn/heater.device" => heater, "home/The Barn/warm.device" => warm})

      off = barn_with(%{}, off(["switch.barn_heater"]))
      assert sent(off, @warm, barn) == [{"switch.barn_coffee_machine", "turn_on", %{}}]

      hot = turns(off, "switch.barn_heater")
      assert %{state: :on, push: :acts, asks: []} = device(hot, @warm, barn)
      assert sent(hot, @warm, barn) == [{"switch.barn_heater", "turn_off", %{}}]
      coffee = [{"switch.barn_coffee_machine", "turn_on", %{}}]
      assert sent(hot, @warm, barn, :power_on) == coffee
    end

    test "success: when each thing in it asks before its On, a push turns it off, or else opens its page" do
      files = %{
        "home/The Barn/blanket.device" => "type: blanket\nentity: switch.barn_blanket\nask: On",
        "home/The Barn/heater.device" => "type: heater\nentity: switch.barn_heater\nask: On",
        "home/The Barn/warm.device" => "type: group\ndevices: blanket, heater"
      }

      [barn] = barn(files)
      off = barn_with(%{}, off(["switch.barn_blanket", "switch.barn_heater"]))
      assert %{state: :off, push: :opens, has: [:power_off]} = device(off, @warm, barn)
      assert State.push(off, barn, @warm) == {:error, :unknown_tile}

      hot = turns(off, "switch.barn_heater")
      assert %{state: :on, push: :acts} = device(hot, @warm, barn)

      assert {:ok, [%{entity: "switch.barn_heater"}] = actions, pushed} =
               State.push(hot, barn, @warm)

      assert %{state: :changing, push: :acts} = device(pushed, @warm, barn)
      assert {:ok, ^actions, _state} = State.push(pushed, barn, @warm)
    end

    test "invariant: all that a group does with a lamp that asks before its On is to turn it off" do
      [barn] = barn(%{"home/The Barn/reading-lamp.device" => lamp("ask: On")})
      bright = %{"brightness" => 153}
      on = barn_with(%{"light.barn_reading_lamp" => bright, "light.barn_ceiling" => bright})

      for state <- [barn_with(), on], key <- device(state, @lights, barn).keys do
        actions = sent(state, @lights, barn, key)
        turns = for {"light.barn_reading_lamp", turn, _data} <- actions, do: turn
        assert {key, turns -- ["turn_off"]} == {key, []}
      end

      assert {"light.barn_reading_lamp", "turn_off", %{}} in sent(on, @lights, barn, :power_off)
    end

    test "invariant: a group with a lamp that asks before one colour leaves that colour of the lamp alone" do
      [barn] = barn(%{"home/The Barn/reading-lamp.device" => lamp("ask: Red")})
      colours = %{"supported_color_modes" => ["xy"], "brightness" => 153}
      on = barn_with(%{"light.barn_reading_lamp" => colours, "light.barn_ceiling" => colours})
      gets = fn key -> for {entity, _turn, _data} <- sent(on, @lights, barn, key), do: entity end

      assert State.key(on, barn, @lamp, :colour_red) == {:error, :asks}
      assert gets.(:colour_red) == ["light.barn_ceiling"]
      assert Enum.sort(gets.(:colour_green)) == ["light.barn_ceiling", "light.barn_reading_lamp"]
      assert "light.barn_reading_lamp" in gets.(:power_off)
    end

    # A push turns the coffee machine off then. The lamp comes on with Brighter and with a colour.
    test "invariant: a group that asks before its On turns nothing in it on by another key without a yes" do
      group = "type: group\ndevices: reading-lamp, coffee-machine\nask: On"
      [barn] = barn(%{"home/The Barn/evening.device" => group})
      coffee = %{"switch.barn_coffee_machine" => %{}}
      wake = [:power_on, :brightness_up, :colour_red]

      off = barn_with(coffee)
      assert wake -- device(off, @evening, barn).asks == []

      for key <- wake,
          do: assert({key, State.key(off, barn, @evening, key)} == {key, {:error, :asks}})

      assert State.key(off, barn, @evening, :brightness_down) == {:error, :no_answer}

      on = barn_with(Map.put(coffee, "light.barn_reading_lamp", %{"brightness" => 153}))
      assert device(on, @evening, barn).asks == []

      assert [{"light.barn_reading_lamp", "turn_on", _brighter}] =
               sent(on, @evening, barn, :brightness_up)
    end

    test "invariant: with Power after ask, the group leaves the thing alone both ways" do
      [barn] = barn(%{"home/The Barn/reading-lamp.device" => lamp("ask: Power")})
      on = barn_with(%{"light.barn_reading_lamp" => %{}})
      assert device(on, @evening, barn).state == :off
      assert sent(on, @evening, barn) == [{"switch.barn_coffee_machine", "turn_on", %{}}]
    end

    test "invariant: a thing that asks before its Off stays as it is" do
      frozen = barn_with(%{"switch.barn_freezer" => %{}})
      assert device(frozen, @evening).state == :off
      all_on = turns(frozen, "switch.barn_coffee_machine")

      for state <- [frozen, all_on], {entity, _turn, _data} <- sent(state, @evening) do
        assert entity in ["light.barn_reading_lamp", "switch.barn_coffee_machine"]
      end

      for key <- device(all_on, @evening).keys,
          {entity, _turn, _data} <- sent(all_on, @evening, key),
          do: assert(entity != "switch.barn_freezer")
    end

    test "success: a thing with no answer stays out, and the group goes on without it" do
      state = hear(barn_with(), "light.barn_reading_lamp", away())
      assert device(state, @evening).state == :off
      assert sent(state, @evening) == [{"switch.barn_coffee_machine", "turn_on", %{}}]
      none = hear(state, "switch.barn_coffee_machine", away())
      assert device(none, @evening).state == :no_answer
      assert State.push(none, plan(), @evening) == {:error, :no_answer}
    end

    test "success: its panel has a tile for each of its things, and what any of its lights can do" do
      device = device(barn_with(), @evening)
      assert tiles_on(device.panel) == [@lamp, @coffee, @freezer]
      assert {:block, :brightness} in List.flatten(device.panel.rows)
      assert {:block, :colours} in List.flatten(device.panel.rows)
      assert device.asks == []
    end

    test "success: it says what is in it, in the order of its file, and nothing that is hidden" do
      [barn] =
        barn(%{
          "home/The Barn/work.device" =>
            "type: group\ndevices: coffee machine, hall, reading lamp",
          "home/The Barn/hall.device" => "type: light\nentity: light.barn_stairs\nshow: no"
        })

      assert device(barn_with(), "home/the-barn/work", barn).members == [@coffee, @lamp]
      assert device(barn_with(), @lamp, barn).members == []
    end

    # The group of the whole house can hold things of each room.
    test "success: one of the whole house holds things of several rooms" do
      lamp = "type: light\nentity: light.cellar"

      [house, _barn, _cellar] =
        plans =
        barn(%{
          "home/anywhere/all-lights.device" => "type: group\nall: light",
          "home/The Cellar/lamp.device" => lamp
        })

      assert %{house?: true, id: "home", devices: [%{id: "home/all-lights"}]} = house
      cellar = %{"light.cellar" => %{state: "on", attributes: %{}}}
      state = barn_with(%{"light.barn_stairs" => %{}}, cellar)
      room = State.room(state, house)
      assert %{house?: true, tiles: [], lights: nil, remote: nil, volume: nil} = room
      assert [%{name: "All Lights", state: :on, push: :acts, members: lights}] = room.devices

      assert Enum.sort(lights) ==
               Enum.sort(["home/the-cellar/lamp", @ceiling, @lamp, @stairs, @tree])

      assert sent(state, "home/all-lights", house) == [
               {"light.barn_stairs", "turn_off", %{}},
               {"light.cellar", "turn_off", %{}}
             ]

      refute Enum.any?(tl(plans), & &1.house?)
    end
  end

  describe "all lights of a room" do
    test "success: they are a group that nobody has to write, and the room says which one it is" do
      room = State.room(barn_with(), plan())
      assert room.lights == @lights
      assert %{name: "Lights", push: :acts, panel: panel} = device(barn_with(), @lights)
      assert Enum.sort(tiles_on(panel)) == Enum.sort([@lamp, @ceiling, @stairs, @tree])
    end

    # A lamp in a plug is a lamp for a person.
    test "success: a plug whose file says that it is a light belongs to them, and another one does not" do
      state =
        barn_with(%{"switch.barn_christmas_tree" => %{}, "switch.barn_coffee_machine" => %{}})

      assert device(state, @lights).state == :on
      assert sent(state, @lights) == [{"switch.barn_christmas_tree", "turn_off", %{}}]
    end

    test "failure: a room with no light has no such group" do
      [shed] = plans(%{"home/The Shed/fan.device" => "type: switch\nentity: switch.fan"})
      off = %{state: "off", attributes: %{}}
      state = hear(%State{linked?: true}, "switch.fan", off)
      assert %{lights: nil, devices: [%{name: "Fan"}]} = State.room(state, shed)
    end
  end

  # The native app has a picture for some of these words (OracWeb.AppKeys).
  describe "what a thing is" do
    test "success: it is its type, and then the types that this one builds on" do
      [barn] =
        barn(%{
          "meta/types/lava-lamp.device" => "type: light",
          "home/The Barn/lava.device" => "type: lava-lamp\nentity: light.barn_lava"
        })

      state = barn_with(%{}, off(["light.barn_lava"]))
      assert device(state, "home/the-barn/lava", barn).is == ["lava-lamp", "light"]
    end

    test "success: a group is a group, and then what all its things are, also the hidden ones" do
      [barn] =
        barn(%{
          "home/The Barn/bed.device" => "type: blanket\nentity: switch.barn_bed",
          "home/The Barn/oven.device" => "type: heater\nentity: switch.barn_oven\nshow: no",
          "home/The Barn/warm.device" => "type: group\ndevices: bed, oven"
        })

      state = barn_with(%{}, off(["switch.barn_bed", "switch.barn_oven"]))
      assert device(state, "home/the-barn/warm", barn).is == ["group", "heater", "switch"]
      assert device(barn_with(), @lights).is == ["group", "light"]
      assert device(barn_with(), @evening).is == ["group"]
    end
  end

  # A person who speaks and does not name such a plug hears a question first (`Orac.Chat.Call`). No screen shows these keys.
  describe "a plug whose file says only that it is a switch" do
    test "success: its Off needs a yes by voice, and nobody at a screen has to answer" do
      on = barn_with(%{"switch.barn_coffee_machine" => %{}})
      assert %{voice_asks: [:power_off], asks: [], push: :acts} = device(on, @coffee)
      assert device(barn_with(), @coffee).voice_asks == []
    end

    test "success: a group with it is the same while the plug is on" do
      on = barn_with(%{"switch.barn_coffee_machine" => %{}})
      assert %{voice_asks: [:power, :power_off], asks: []} = device(on, @evening)

      # The lamp of the group alone is on. The freezer is no part of it, because it asks before its own Off.
      lamp_on = %{"light.barn_reading_lamp" => %{}, "switch.barn_freezer" => %{}}
      assert %{state: :on, voice_asks: []} = device(barn_with(lamp_on), @evening)
    end

    test "success: a lamp, a heater and a blanket do not need it, and a type of one's own counts as what it builds on" do
      types = [
        tree: "light",
        fan: "heater",
        throw: "blanket",
        oven: "kiln",
        pump: "my-plug",
        clock: "quiet-plug"
      ]

      own = [
        kiln: "type: heater",
        "my-plug": "type: switch",
        "quiet-plug": "type: switch\nask: no"
      ]

      files =
        for {name, type} <- types,
            into: Map.new(own, fn {type, text} -> {"meta/types/#{type}.device", text} end),
            do: {"home/The Loft/#{name}.device", "type: #{type}\nentity: switch.loft_#{name}"}

      [loft] = plans(files)

      on =
        for {name, _type} <- types,
            into: %{},
            do: {"switch.loft_#{name}", switched("switch.loft_#{name}", "on")}

      state = barn_with(%{}, on)

      asks =
        for {name, _type} <- types,
            do: {name, device(state, "home/the-loft/#{name}", loft).voice_asks}

      assert asks == [tree: [], fan: [], throw: [], oven: [], pump: [:power_off], clock: []]
    end

    test "success: the question that a file wants takes its place" do
      on = barn_with(%{"switch.barn_freezer" => %{}})
      assert %{asks: [:power_off], voice_asks: []} = device(on, @freezer)
    end

    test "success: with ask: no in its file, or in the one of its group, nobody asks" do
      quiet = %{
        "home/The Barn/coffee-machine.device" =>
          "type: switch\nentity: switch.barn_coffee_machine\nask: no"
      }

      on = barn_with(%{"switch.barn_coffee_machine" => %{}})
      [barn] = barn(quiet)

      for id <- [@coffee, @evening],
          do: assert(%{voice_asks: [], asks: []} = device(on, id, barn))

      group = "type: group\ndevices: reading-lamp, coffee-machine\nask: no"
      [barn] = barn(%{"home/The Barn/evening.device" => group})
      assert device(on, @evening, barn).voice_asks == []
      assert device(on, @coffee, barn).voice_asks == [:power_off]
    end

    # Nobody knows whether it is off.
    test "success: one that cannot say whether it is on needs it too" do
      guess = %{
        switched("switch.barn_coffee_machine", "off")
        | attributes: %{"assumed_state" => true}
      }

      state = barn_with(%{}, %{"switch.barn_coffee_machine" => guess})
      assert %{push: :opens, voice_asks: [:power_off]} = device(state, @coffee)
    end

    test "success: nobody answers twice while its Off is on the way, or for one that is away" do
      on = barn_with(%{"switch.barn_coffee_machine" => %{}})
      assert device(push(on, @coffee), @coffee).voice_asks == []
      gone = barn_with(%{}, %{"switch.barn_coffee_machine" => away()})
      assert %{state: :no_answer, voice_asks: []} = device(gone, @coffee)
    end
  end

  # Through Siri, a person hears a question first (`Orac.Chat.Call`). No screen shows these keys.
  describe "something that gets hot" do
    @bed "home/the-barn/bed"
    @warm "home/the-barn/warm"

    # A group with an oven that nobody sees, and with a lamp.
    defp hot_barn(more \\ %{}) do
      [barn] =
        %{
          "home/The Barn/bed.device" => "type: blanket\nentity: switch.barn_bed",
          "home/The Barn/oven.device" => "type: kiln\nentity: switch.barn_oven\nshow: no",
          "meta/types/kiln.device" => "type: heater",
          "home/The Barn/warm.device" => "type: group\ndevices: reading-lamp, oven"
        }
        |> Map.merge(more)
        |> barn()

      barn
    end

    defp heats(id, barn, says) do
      ovens = off(["switch.barn_bed", "switch.barn_oven"])
      device(barn_with(%{}, Map.merge(ovens, says)), id, barn).heats
    end

    test "success: the device names the keys that turn it on, while it is off" do
      on = %{"switch.barn_bed" => switched("switch.barn_bed", "on")}
      assert {heats(@bed, hot_barn(), %{}), heats(@bed, hot_barn(), on)} == {[:power_on], []}
    end

    test "success: so does a group with such a thing, also while something else in it is on" do
      bright = %{"supported_color_modes" => ["brightness"], "brightness" => 153}
      lamp = %{"light.barn_reading_lamp" => %{state: "on", attributes: bright}}
      oven = %{"switch.barn_oven" => switched("switch.barn_oven", "on")}
      assert heats(@warm, hot_barn(), %{}) == [:power, :power_on]
      assert heats(@warm, hot_barn(), lamp) == [:power_on]
      assert heats(@warm, hot_barn(), oven) == []
    end

    test "success: a lamp and a plug have no such key" do
      for id <- [@lamp, @coffee], do: assert({id, heats(id, hot_barn(), %{})} == {id, []})
    end

    # The group never turns it on.
    test "success: neither has a group whose thing asks before its On" do
      oven = "type: kiln\nentity: switch.barn_oven\nshow: no\nask: On"
      assert heats(@warm, hot_barn(%{"home/The Barn/oven.device" => oven}), %{}) == []
    end

    # Nobody knows whether it is on.
    test "success: one that cannot say whether it is on has it" do
      guess = %{switched("switch.barn_bed", "on") | attributes: %{"assumed_state" => true}}
      assert heats(@bed, hot_barn(), %{"switch.barn_bed" => guess}) == [:power_on]
    end

    test "success: one that is on its way, or away, has none" do
      state = barn_with(%{}, off(["switch.barn_bed"]))
      {:ok, _actions, state} = State.push(state, hot_barn(), @bed)
      assert device(state, @bed, hot_barn()).heats == []
      assert heats(@bed, hot_barn(), %{"switch.barn_bed" => away()}) == []
    end

    # It still says that it is on.
    test "success: one whose Off is on its way has it again" do
      state = barn_with(%{}, %{"switch.barn_bed" => switched("switch.barn_bed", "on")})
      {:ok, _actions, state} = State.push(state, hot_barn(), @bed)
      assert device(state, @bed, hot_barn()).heats == [:power_on]
    end

    # The lamp has not answered yet, and somebody has turned the oven off again.
    test "success: in a group, what else is on its way does not count" do
      state = barn_with(%{}, off(["switch.barn_bed", "switch.barn_oven"]))
      {:ok, _actions, state} = State.push(state, hot_barn(), @warm)
      assert device(state, @warm, hot_barn()).heats == []

      state = state |> turns("switch.barn_oven") |> turns("switch.barn_oven", "off")
      assert %{state: :changing, heats: [:power, :power_on]} = device(state, @warm, hot_barn())
    end
  end

  describe "a plug or a switch whose file does not say what it is" do
    test "success: an outlet goes on at once, it asks before its Off, and a group leaves it alone" do
      files = %{
        "home/The Loft/plug.device" => "entity: switch.loft_plug\n",
        "home/The Loft/fan.device" => "type: switch\nentity: switch.loft_fan\n",
        "home/The Loft/all.device" => "type: group\nall: switch\n"
      }

      {[house], []} = Orac.Files.read(files, nil, nil, ["switch.loft_plug"])
      loft = Enum.find(Orac.House.Plan.all(house), &(&1.id == "home/the-loft"))
      plug = "home/the-loft/plug"

      off = barn_with(%{}, off(["switch.loft_plug", "switch.loft_fan"]))
      assert %{state: :off, push: :acts, asks: []} = device(off, plug, loft)
      assert sent(off, plug, loft) == [{"switch.loft_plug", "turn_on", %{}}]

      on = turns(off, "switch.loft_plug")

      assert %{push: :asks, asks: [:power_off]} = device(on, plug, loft)

      assert State.push(on, loft, plug) == {:error, :asks}
      assert {:ok, [%{service: "switch.turn_off"}], _state} = State.push(on, loft, plug, true)

      assert sent(off, "home/the-loft/all", loft) == [{"switch.loft_fan", "turn_on", %{}}]
    end

    test "invariant: it is in no group, and no push and no key turns it on, also after a yes" do
      [barn] =
        barn(%{
          "home/The Barn/all.device" => "type: group\nall: switch",
          "home/The Barn/named.device" => "type: group\ndevices: gate"
        })

      state = barn_with()
      gate = "home/the-barn/gate"

      assert %{
               push: :names,
               name: "Gate",
               state: nil,
               has: [],
               keys: [],
               asks: []
             } =
               device(state, gate, barn)

      refute "home/the-barn/named" in Enum.map(State.room(state, barn).devices, & &1.id)

      assert device(state, "home/the-barn/all", barn).members ==
               ["home/the-barn/coffee-machine", "home/the-barn/freezer"]

      for yes? <- [false, true] do
        assert State.push(state, barn, gate, yes?) == {:error, :not_named}
        assert State.key(state, barn, gate, :power_on, yes?) == {:error, :not_named}
      end

      assert sent(state, "home/the-barn/all", barn) ==
               [{"switch.barn_coffee_machine", "turn_on", %{}}]
    end
  end

  describe "brighter and darker" do
    test "success: each press goes one step from where the light is" do
      state = barn_with(%{"light.barn_ceiling" => %{"brightness" => 153}})
      assert device(state, @ceiling).levels == %{brightness: 60}

      assert sent(state, @ceiling, :brightness_up) ==
               [{"light.barn_ceiling", "turn_on", %{brightness_pct: 70}}]

      assert sent(state, @ceiling, :brightness_down) ==
               [{"light.barn_ceiling", "turn_on", %{brightness_pct: 50}}]
    end

    # The light says it a moment later. The next press counts from what it gets, and so does the screen.
    test "success: the next press counts from the level that the light gets" do
      state = barn_with(%{"light.barn_ceiling" => %{"brightness" => 153}})
      once = press(state, @ceiling, :brightness_up)
      assert %{state: :on, levels: %{brightness: 70}} = device(once, @ceiling)

      assert sent(once, @ceiling, :brightness_up) ==
               [{"light.barn_ceiling", "turn_on", %{brightness_pct: 80}}]
    end

    test "success: a level that nobody saw goes, and the light has the one that it says" do
      state = barn_with(%{"light.barn_ceiling" => %{"brightness" => 153}})
      given_up = state |> press(@ceiling, :brightness_up) |> give_up("light.barn_ceiling")
      assert %{state: :on, levels: %{brightness: 60}} = device(given_up, @ceiling)
    end

    test "invariant: darker stops at the lowest level, and it turns no light off" do
      state = barn_with(%{"light.barn_ceiling" => %{"brightness" => 26}})
      low = press(state, @ceiling, :brightness_down)
      assert device(low, @ceiling).levels == %{brightness: 1}
      assert {:ok, [], _state} = State.key(low, plan(), @ceiling, :brightness_down)
    end

    test "success: brighter turns a light on at the lowest level, and darker does nothing there" do
      off = barn_with()
      assert %{levels: levels, keys: keys, has: has} = device(off, @ceiling)
      assert levels == %{}
      assert :brightness_down in has
      refute :brightness_down in keys

      assert sent(off, @ceiling, :brightness_up) ==
               [{"light.barn_ceiling", "turn_on", %{brightness_pct: 1}}]

      assert State.key(off, plan(), @ceiling, :brightness_down) == {:error, :no_answer}
      on = press(off, @ceiling, :brightness_up)
      assert %{state: :changing, levels: %{brightness: 1}} = device(on, @ceiling)
    end

    test "success: in a group, each light that is on goes from its own level" do
      state =
        barn_with(%{
          "light.barn_ceiling" => %{"brightness" => 51},
          "light.barn_reading_lamp" => %{"brightness" => 153}
        })

      assert device(state, @lights).levels == %{brightness: 40}

      assert sent(state, @lights, :brightness_up) == [
               {"light.barn_ceiling", "turn_on", %{brightness_pct: 30}},
               {"light.barn_reading_lamp", "turn_on", %{brightness_pct: 70}}
             ]

      one_on = turns(state, "light.barn_ceiling", "off")

      assert sent(one_on, @lights, :brightness_down) ==
               [{"light.barn_reading_lamp", "turn_on", %{brightness_pct: 50}}]
    end

    test "success: with all lights off, brighter turns on those that have a level, at the lowest one" do
      assert sent(barn_with(), @lights, :brightness_up) == [
               {"light.barn_ceiling", "turn_on", %{brightness_pct: 1}},
               {"light.barn_reading_lamp", "turn_on", %{brightness_pct: 1}}
             ]
    end

    test "failure: a light that only goes on and off has no such key" do
      state = barn_with(%{"light.barn_stairs" => %{}, "switch.barn_christmas_tree" => %{}})

      for id <- [@stairs, @tree] do
        assert %{has: [:power_on, :power_off], levels: levels} = device(state, id)
        assert levels == %{}
        assert State.key(state, plan(), id, :brightness_up) == {:error, :no_such_key}
      end
    end

    # Orac cannot count from a level that it does not know. A light that is on is at the highest one then.
    test "failure: a light that is on and says no level goes down from the highest one" do
      state = barn_with(%{"light.barn_ceiling" => %{}})

      assert sent(state, @ceiling, :brightness_down) ==
               [{"light.barn_ceiling", "turn_on", %{brightness_pct: 90}}]
    end
  end

  describe "a colour" do
    test "success: the light says which one it has, and a press gives it another one" do
      state = barn_with(%{"light.barn_reading_lamp" => %{"color_temp_kelvin" => 2_700}})
      assert device(state, @lamp).chosen == [:colour_warm]

      assert sent(state, @lamp, :colour_blue) ==
               [{"light.barn_reading_lamp", "turn_on", %{hs_color: [240, 100]}}]

      assert {:ok, [], _state} = State.key(state, plan(), @lamp, :colour_warm)
      blue = press(state, @lamp, :colour_blue)
      assert %{chosen: [:colour_blue], state: :on} = device(blue, @lamp)
    end

    test "success: it turns a light on that is off" do
      pressed = press(barn_with(), @lamp, :colour_red)
      assert %{state: :changing, chosen: [:colour_red]} = device(pressed, @lamp)
      red = %{"hs_color" => [0, 100], "brightness" => 153}

      on =
        hear(pressed, "light.barn_reading_lamp", switched("light.barn_reading_lamp", "on", red))

      assert %{state: :on, chosen: [:colour_red]} = device(on, @lamp)
      assert State.waits(on) == %{}
    end

    # A light that comes on says first that it is on, as it was the last time.
    test "success: a light that is on and does not have its colour yet waits for that one" do
      pressed = press(barn_with(), @lamp, :colour_red)
      warm = %{"color_temp_kelvin" => 2_700}

      on =
        hear(pressed, "light.barn_reading_lamp", switched("light.barn_reading_lamp", "on", warm))

      assert %{state: :on, chosen: [:colour_red]} = device(on, @lamp)
      assert device(give_up(on, "light.barn_reading_lamp"), @lamp).chosen == [:colour_warm]
    end

    # At night, a lamp that is off stays off beside one that is on.
    test "success: in a group, it goes to the lights that are on and have it, or else to all that have it" do
      {ceiling, lamp} = {"light.barn_ceiling", "light.barn_reading_lamp"}
      has_it = %{"supported_color_modes" => ["xy"]}
      all_off = barn_with(%{}, %{ceiling => switched(ceiling, "off", has_it)})

      for {state, lights} <- [
            {barn_with(%{ceiling => has_it}), [ceiling]},
            {barn_with(%{ceiling => %{}}), [lamp]},
            {all_off, [ceiling, lamp]}
          ] do
        green = for light <- lights, do: {light, "turn_on", %{hs_color: [120, 100]}}
        assert sent(state, @lights, :colour_green) == green
      end
    end

    test "success: a group has a colour while all its lights that are on have the same one" do
      two = %{
        "home/The Barn/other.device" => "type: light\nentity: light.other"
      }

      [barn] = barn(two)
      warm = %{"color_temp_kelvin" => 2_700, "supported_color_modes" => ["color_temp"]}
      cold = %{warm | "color_temp_kelvin" => 6_500}
      lamp = %{"light.barn_reading_lamp" => %{"color_temp_kelvin" => 2_700}}
      same = barn_with(lamp, %{"light.other" => %{state: "on", attributes: warm}})
      other = barn_with(lamp, %{"light.other" => %{state: "on", attributes: cold}})
      assert device(same, @lights, barn).chosen == [:colour_warm]
      assert device(other, @lights, barn).chosen == []
    end
  end

  describe "what a file takes away" do
    test "success: a light keeps what its file leaves in" do
      [barn] =
        barn(%{
          "home/The Barn/reading-lamp.device" =>
            "type: light\nentity: light.barn_reading_lamp\nwithout: Red, Brighter, Darker"
        })

      has = device(barn_with(), @lamp, barn).has
      refute Enum.any?([:colour_red, :brightness_up, :brightness_down], &(&1 in has))
      assert :colour_blue in has

      assert State.key(barn_with(), barn, @lamp, :colour_red) == {:error, :no_such_key}
      # Its group is no way around that.
      assert sent(barn_with(), @lights, barn, :brightness_up) ==
               [{"light.barn_ceiling", "turn_on", %{brightness_pct: 1}}]
    end

    test "success: another word for a key is on the screen" do
      [barn] =
        barn(%{
          "home/The Barn/reading-lamp.device" =>
            "type: light\nentity: light.barn_reading_lamp\nrename:\n  Warm: Cosy"
        })

      assert device(barn_with(), @lamp, barn).words == %{colour_warm: "Cosy"}
    end
  end

  # Some keys need the yes of a person first. They are on the screen too.
  test "invariant: a key is on the screen when a press of it is accepted, and only then" do
    lit = %{
      "light.barn_reading_lamp" => %{"brightness" => 153, "color_temp_kelvin" => 2_700},
      "light.barn_ceiling" => %{"brightness" => 26},
      "switch.barn_freezer" => %{}
    }

    guess = %{state: "on", attributes: %{"assumed_state" => true}}
    on = barn_with(lit)
    {[], not_linked} = State.link(on, false)

    states = [
      barn_with(),
      on,
      push(on, @lights),
      push(barn_with(), @evening),
      press(on, @lights, :brightness_down),
      hear(on, "light.barn_ceiling", away()),
      hear(on, "switch.barn_coffee_machine", guess),
      not_linked
    ]

    for state <- states, device <- State.room(state, plan()).devices do
      accepted =
        for key <- Key.all(),
            match?({:ok, _actions, _state}, State.key(state, plan(), device.id, key, true)),
            do: key

      assert Enum.sort(accepted) == Enum.sort(device.keys)
      assert device.asks -- device.keys == []
      assert device.keys -- device.has == []
      assert keys_on(device.panel) -- device.has == []
    end
  end

  # The chat asks before such a key when nobody has ordered it, and it goes by `starts`. So a press can turn on no light without that.
  test "invariant: `starts` has each key that goes to a light that is not surely on" do
    {ceiling, lamp} = {"light.barn_ceiling", "light.barn_reading_lamp"}
    {level, guess} = {%{"brightness" => 51}, %{"assumed_state" => true}}

    says = fn entity ->
      %{
        on: switched(entity, "on", level),
        perhaps_on: switched(entity, "on", Map.merge(level, guess)),
        off: switched(entity, "off"),
        perhaps_off: switched(entity, "off", guess),
        away: away()
      }
    end

    # The light on the stairs is on, and so the group is too.
    for {of_ceiling, first} <- says.(ceiling), {of_lamp, second} <- says.(lamp) do
      state = barn_with(%{"light.barn_stairs" => %{}}, %{ceiling => first, lamp => second})
      on = for {entity, :on} <- [{ceiling, of_ceiling}, {lamp, of_lamp}], do: entity
      gets = fn key -> for {entity, "turn_on", _data} <- sent(state, @lights, key), do: entity end

      group = device(state, @lights)
      starts = for key <- group.keys -- Key.power(), gets.(key) -- on != [], do: key
      assert group.state == :on
      assert {of_ceiling, of_lamp, group.starts} == {of_ceiling, of_lamp, starts}
    end
  end

  # One push has to be enough for a screen: it waits, and then it says on, off or failed.
  test "invariant: each push comes to its end" do
    for before <- [barn_with(), barn_with(%{"light.barn_stairs" => %{}})],
        device <- State.room(before, plan()).devices,
        device.push == :acts do
      {:ok, actions, pushed} = State.push(before, plan(), device.id)
      assert actions != []

      done =
        for %{service: service, entity: entity} <- actions, reduce: pushed do
          state -> turns(state, entity, String.replace(service, ~r/.*_/, ""))
        end

      failed =
        for %{entity: entity} <- actions, reduce: pushed, do: (state -> give_up(state, entity))

      assert device(pushed, device.id).state == :changing
      assert device(done, device.id).state in ([:on, :off] -- [device.state])
      assert device(failed, device.id).state == :failed
      assert State.waits(done) == %{}
      assert State.waits(failed) == %{}
    end
  end

  defp plan do
    [barn] = barn()
    barn
  end

  # The Barn, where everything answers. `on` has what is on there, and `more` has the reports of other things.
  defp barn_with(on \\ %{}, more \\ %{}),
    do: on |> barn_reports() |> Map.merge(more) |> house_that_heard()

  # Somebody or something turned it on or off, and it says so.
  defp turns(state, entity, on_or_off \\ "on"),
    do: hear(state, entity, switched(entity, on_or_off))

  defp off(entities), do: Map.new(entities, &{&1, switched(&1, "off")})

  defp give_up(state, entity) do
    {[], state} = State.give_up(state, {:wanted, entity})
    state
  end

  defp push(state, id) do
    {:ok, _actions, state} = State.push(state, plan(), id)
    state
  end

  defp press(state, id, key) do
    {:ok, _actions, state} = State.key(state, plan(), id, key)
    state
  end

  defp device(state, id, plan \\ plan()),
    do: Enum.find(State.room(state, plan).devices, &(&1.id == id))

  # What goes out by a push on a thing, or by a key of it: the entity, what it does, and what it gets with that.
  defp sent(state, id), do: sent(state, id, plan())
  defp sent(state, id, key) when is_atom(key), do: sent(state, id, plan(), key)

  defp sent(state, id, plan) do
    {:ok, actions, _state} = State.push(state, plan, id)
    in_short(actions)
  end

  defp sent(state, id, plan, key) do
    {:ok, actions, _state} = State.key(state, plan, id, key)
    in_short(actions)
  end

  defp in_short(actions) do
    for %{service: service, entity: entity, data: data} <- actions do
      [kind, turn] = String.split(service, ".")
      assert String.starts_with?(entity, kind <> ".")
      {entity, turn, data}
    end
  end

  defp keys_on(%Panel{rows: rows}), do: for({:key, key, _word} <- List.flatten(rows), do: key)
  defp tiles_on(%Panel{rows: rows}), do: for({:tile, id, _word} <- List.flatten(rows), do: id)
end
