defmodule OracWeb.NewDevicesTest do
  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.Waiting
  alias Orac.House.{Device, Room}
  alias OracWeb.NewDevices

  # The rooms of a house in which nobody has set up anything yet.
  @bare for {id, name} <- [
              {"home/bedroom", "Bedroom"},
              {"home/den", "Den"},
              {"home/kitchen", "Kitchen"}
            ],
            do: %Room{
              id: id,
              name: name,
              answering?: true,
              tiles: [],
              remote: nil,
              volume: nil
            }

  # A thing that waits. It is in no room, or in this one, and then somebody has to say what it is.
  defp thing(name, kind, room \\ nil, more \\ []) do
    entity = "#{kind}.#{name |> String.downcase() |> String.replace(" ", "_")}"

    struct!(
      %Waiting{
        id: nil,
        entity: entity,
        name: name,
        full_name: name,
        kind: kind,
        room: room,
        what?: kind in [:plug, :switch]
      },
      more
    )
  end

  # What the screen shows: the question, or the name of the page with the lamps.
  defp shows(nil), do: nil
  defp shows(%{question: :lamps}), do: :lamps
  defp shows(run), do: NewDevices.words(run)

  # A person answers, and `waiting` is what waits then.
  defp answered(run, answer, result, waiting, rooms \\ @bare) do
    run
    |> NewDevices.busy(answer, make_ref())
    |> NewDevices.done(result)
    |> NewDevices.look(waiting, rooms)
  end

  defp entities(things), do: for(%{entity: entity} <- things, do: entity)

  defp key(run, id) do
    {_about, %{entity: entity}} = run.question
    NewDevices.answer(run, entity, id)
  end

  describe "the first day" do
    # The rooms are there, and nothing is in them.
    @bare_files %{"home/den/den.room" => "area: Den\n", "home/loft/loft.room" => "area: Loft\n"}

    defp houses(files) do
      {houses, []} = Files.read(files)
      houses
    end

    test "success: no room has anything, and something waits" do
      assert NewDevices.first_day?(houses(@bare_files), [thing("Lamp", :light)])
      assert NewDevices.first_day?([], [thing("Lamp", :light)])
    end

    test "failure: with nothing that waits, it is a house with empty rooms" do
      refute NewDevices.first_day?(houses(@bare_files), [])
    end

    test "failure: with one file of a device or of an activity, it is over" do
      for {path, text} <- [
            {"home/den/lamp.device", "type: light\nentity: light.lamp\n"},
            {"home/anywhere/lamp.device", "type: light\nentity: light.lamp\n"},
            {"home/den/activities/watch-tv.activity", "hub: remote.den\nhub name: Watch TV\n"}
          ] do
        houses = @bare_files |> Map.put(path, text) |> houses()
        refute NewDevices.first_day?(houses, [thing("Lamp", :light)]), path
      end
    end

    # No page has a room that its file hides.
    test "success: a house can also have nothing at all, or nothing that a person sees" do
      hidden = Map.new(@bare_files, fn {path, _area} -> {path, "show: no\n"} end)

      for files <- [%{}, %{"home/home.orac" => "...\n"}, hidden],
          do: assert(NewDevices.nothing?(houses(files), [], true))
    end

    test "failure: nobody knows that before Home Assistant has said what it has" do
      refute NewDevices.nothing?([], [], false)
    end

    test "failure: an empty room is something, and so is a thing that waits or that is in no room" do
      anywhere = %{"home/anywhere/lamp.device" => "type: light\nentity: light.lamp\n"}

      for files <- [@bare_files, anywhere],
          do: refute(NewDevices.nothing?(houses(files), [], true))

      refute NewDevices.nothing?([], [thing("Lamp", :light)], true)
    end
  end

  describe "the order of the questions" do
    test "success: first what plays, then the lights, and then the plugs and the switches" do
      waiting = [
        thing("Bathroom Light", :switch),
        thing("Zoe's TV", :tv),
        thing("apple TV", :player),
        thing("Bedside", :light),
        thing("Fan", :plug),
        thing("Radio", :speaker)
      ]

      names = for %{full_name: name} <- NewDevices.in_order(waiting), do: name
      assert names == ["apple TV", "Zoe's TV", "Radio", "Bedside", "Bathroom Light", "Fan"]
      assert waiting |> NewDevices.start(@bare) |> shows() == "Where is apple TV?"
    end

    test "success: of things that belong together, a number in a name goes by its size" do
      waiting = for name <- ["Lamp 10", "Lamp 9"], do: thing(name, :light)
      assert ["Lamp 9", "Lamp 10"] == for(one <- NewDevices.in_order(waiting), do: one.full_name)
    end

    test "success: a thing first gets its room, and then a person says what it is" do
      plug = thing("Fan", :plug)
      run = NewDevices.start([plug], @bare)
      assert shows(run) == "Where is Fan?"

      run =
        answered(run, key(run, "home/den"), {:ok, "home/den"}, [%{plug | room: "home/den"}])

      assert shows(run) == "What is Fan?"
      assert answered(run, key(run, "other"), :ok, []) == nil
    end

    test "success: two switches in their rooms are one page, and it comes once" do
      switches = [thing("Porch Light", :switch, "home/den"), thing("Pump", :switch, "home/den")]
      run = NewDevices.start(switches, @bare)
      assert shows(run) == :lamps

      run =
        answered(
          run,
          NewDevices.save(run, entities(switches)),
          :ok,
          tl(switches) ++ [thing("Fan", :plug, "x")]
        )

      assert shows(run) == "What is Fan?"
    end

    test "failure: with nothing that waits, no question comes" do
      assert NewDevices.start([], @bare) == nil
    end

    test "success: the tile of one thing asks about this thing alone" do
      others = [thing("Lamp", :light), thing("Pump", :switch, "home/den")]
      run = NewDevices.start([thing("Fan", :plug, "home/den") | others], @bare, "plug.fan")
      assert shows(run) == "What is Fan?"
      refute NewDevices.more?(run)
      assert answered(run, key(run, "heater"), :ok, others) == nil
    end
  end

  describe "a question that a person leaves open" do
    test "success: it comes no more in this run, and the next one does" do
      waiting = [thing("Bedside", :light), thing("Floor Lamp", :light)]
      run = NewDevices.start(waiting, @bare)
      assert NewDevices.more?(run)
      run = NewDevices.pass(run)
      assert shows(run) == "Where is Floor Lamp?"
      refute NewDevices.more?(run)
      assert run |> NewDevices.look(waiting, @bare) |> shows() == "Where is Floor Lamp?"
      assert NewDevices.pass(run) == nil
    end
  end

  describe "while a card is open" do
    test "success: the question stays while other things come and go" do
      lamp = thing("Lamp", :light)
      run = NewDevices.start([lamp], @bare)
      run = NewDevices.look(run, [thing("Apple TV", :tv), %{lamp | full_name: "Tall Lamp"}], [])
      assert shows(run) == "Where is Tall Lamp?"
    end

    test "success: when somebody else has answered, the next question comes" do
      waiting = [thing("Bedside", :light), thing("Floor Lamp", :light)]
      run = NewDevices.start(waiting, @bare)
      assert run |> NewDevices.look(tl(waiting), @bare) |> shows() == "Where is Floor Lamp?"
      assert NewDevices.look(run, [], @bare) == nil
    end

    test "invariant: while an answer is on its way, the card stays" do
      waiting = [thing("Bedside", :light), thing("Floor Lamp", :light)]
      run = NewDevices.start(waiting, @bare)
      run = NewDevices.busy(run, key(run, "home/den"), make_ref())
      assert NewDevices.busy?(run, "home/den")
      refute NewDevices.busy?(run, "hidden")
      assert run |> NewDevices.look(tl(waiting), @bare) |> shows() == "Where is Bedside?"
    end

    test "failure: when an answer comes to nothing, the card says why until the next one" do
      waiting = [thing("Bedside", :light)]
      run = NewDevices.start(waiting, @bare)
      run = answered(run, key(run, "home/den"), {:error, "That did not work."}, waiting)
      assert run.trouble == "That did not work."
      assert NewDevices.busy(run, key(run, "home/den"), make_ref()).trouble == nil
      assert NewDevices.look(run, [thing("Lamp", :light)], @bare).trouble == nil
    end

    test "failure: an answer for another thing is none" do
      run = NewDevices.start([thing("Bedside", :light)], @bare)
      assert NewDevices.answer(run, "light.floor_lamp", "home/den") == nil
      assert NewDevices.new_room(run, "light.floor_lamp", "Hall") == nil
      assert NewDevices.answer(nil, "light.bedside", "home/den") == nil
    end
  end

  describe "the card Where is it?" do
    defp where(name, rooms \\ @bare), do: NewDevices.start([thing(name, :light)], rooms)
    defp keys(run), do: for(key <- NewDevices.answers(run), do: {key.words, key.likely?})

    test "success: it has each room, and the one in the name of the thing is likely" do
      assert keys(where("Kitchen Table")) == [
               {"Bedroom", false},
               {"Den", false},
               {"Kitchen", true},
               {"New room", false},
               {"Hide it", false}
             ]
    end

    test "failure: a part of a word is no room" do
      refute Enum.any?(keys(where("Garden Light")), fn {_words, likely?} -> likely? end)
    end

    test "success: of two rooms in the name, the longer one is likely" do
      guests = %{hd(@bare) | id: "home/guest-den", name: "Guest Den"}
      run = where("Guest den lamp", @bare ++ [guests])
      assert NewDevices.likely(run) == {"light.guest_den_lamp", "home/guest-den"}
    end

    # Many people name a speaker after its room.
    test "success: when a thing has only the name of a room, the card says what it is" do
      says = &([thing(&1, &2)] |> NewDevices.start(@bare) |> NewDevices.says())
      assert says.("Kitchen", :speaker) == "Speaker"
      assert says.("den", :tv) == "TV"
      assert says.("Kitchen Speaker", :speaker) == nil
    end

    test "invariant: the whole house is no answer" do
      house = %{hd(@bare) | id: "home", name: "Home", house?: true}
      refute {"Home", false} in keys(where("Lamp", [house | @bare]))
    end

    test "success: what each key does" do
      calls =
        for key <- NewDevices.answers(where("Lamp")), do: {key.id, key.call}

      assert List.keyfind(calls, "home/den", 0) ==
               {"home/den", {:put, "light.lamp", "home/den"}}

      assert List.keyfind(calls, "hidden", 0) == {"hidden", {:put, "light.lamp", :hidden}}
      assert List.keyfind(calls, "new-room", 0) == {"new-room", nil}
      assert NewDevices.new_room?("new-room")
    end

    test "invariant: a room keeps its place on each card, also when it is not empty any more" do
      waiting = [thing("Bedside", :light), thing("Floor Lamp", :light)]
      run = NewDevices.start(waiting, @bare)
      # The house puts it before the empty ones then.
      now = Enum.reverse(@bare)
      run = answered(run, key(run, "home/kitchen"), {:ok, "home/kitchen"}, tl(waiting), now)
      assert keys(run) == keys(where("Floor Lamp"))
    end

    test "success: a new room is a key on the next card, also before the house has it" do
      waiting = [thing("Bedside", :light), thing("Hall Lamp", :light)]
      run = NewDevices.start(waiting, @bare)
      hall = NewDevices.new_room(run, "light.bedside", " Hall ")
      assert hall.call == {:put, "light.bedside", {:new, "Hall"}}

      run = answered(run, hall, {:ok, "home/hall"}, tl(waiting))
      assert %{call: {:put, _lamp, {:new, "Hall"}}, likely?: true} = key(run, "home/hall")

      rooms = [%{hd(@bare) | id: "home/hall", name: "Hall"} | @bare]
      run = NewDevices.look(run, tl(waiting), rooms)
      assert %{call: {:put, _lamp, "home/hall"}} = key(run, "home/hall")

      assert Enum.map(keys(run), &elem(&1, 0)) ==
               ["Bedroom", "Den", "Kitchen", "Hall", "New room", "Hide it"]
    end

    test "success: a new room with the name of one that is there is that one" do
      waiting = [thing("Bedside", :light), thing("Lamp", :light)]
      run = NewDevices.start(waiting, @bare)
      den = NewDevices.new_room(run, "light.bedside", "den")
      run = answered(run, den, {:ok, "home/den"}, tl(waiting))
      assert keys(run) == keys(where("Lamp"))
    end

    test "failure: a new room needs a name" do
      assert NewDevices.new_room(where("Lamp"), "light.lamp", "  ") == nil
    end
  end

  describe "the card What is it?" do
    defp what(name), do: NewDevices.start([thing(name, :switch, "home/den")], @bare)

    test "success: a name that says so makes the lamp the likely answer" do
      assert keys(what("Hall Light")) == [
               {"A lamp", true},
               {"It gets hot", false},
               {"It stays on", false},
               {"It opens a door or a gate", false},
               {"Something else", false}
             ]

      assert NewDevices.likely(what("Pump")) == nil
    end

    test "success: what each key does" do
      calls = for key <- NewDevices.answers(what("Pump")), do: key.call
      kinds = [:lamp, :heater, :stays_on, :door, :other]
      assert calls == for(kind <- kinds, do: {:say_what, ["switch.pump"], kind})
    end

    test "invariant: after the page with the lamps, no name says it any more" do
      waiting = [thing("Hall Light", :switch, "home/den"), thing("Pump", :switch, "home/den")]
      run = NewDevices.start(waiting, @bare)
      run = run |> NewDevices.lamps_are_done() |> NewDevices.look(waiting, @bare)
      assert shows(run) == "What is Hall Light?"
      assert NewDevices.likely(run) == nil
    end

    # Each of these rooms has a fan.
    defp with_fans(rooms) do
      fan = %Device{id: nil, name: "Fan", has: [], keys: [], off?: false, volume: nil}

      for %{id: id} = room <- @bare,
          do: %{room | devices: if(id in rooms, do: [%{fan | id: id <> "/fan"}], else: [])}
    end

    test "success: with another one of the same name in the house, the card says the room" do
      waiting = [thing("Fan", :plug, "home/den", id: "home/den/fan")]
      says = &(waiting |> NewDevices.start(with_fans(&1)) |> NewDevices.says())
      assert says.(["home/den"]) == nil
      assert says.(["home/den", "home/kitchen"]) == "Den"
    end
  end

  describe "the page with the lamps" do
    @switches [
      {"Kitchen Counter", "home/kitchen"},
      {"Hall Light", "home/den"},
      {"Fan", "home/bedroom"}
    ]

    defp lamps(run),
      do: for(one <- NewDevices.lamps(run), do: {one.thing.full_name, one.ticked?, one.room})

    setup do
      waiting = for {name, room} <- @switches, do: thing(name, :switch, room)
      %{waiting: waiting, run: NewDevices.start(waiting, @bare)}
    end

    test "success: it has each one, with a tick by its name, and with a room that its name leaves out",
         %{run: run} do
      assert lamps(run) == [
               {"Fan", false, "Bedroom"},
               {"Hall Light", true, "Den"},
               {"Kitchen Counter", false, nil}
             ]
    end

    # A wrong tick could move something.
    test "failure: only a whole word says that it is a lamp" do
      for name <- ["Hall Light", "LIGHTS", "Lamp 2", "table-lamps"],
          do: assert(NewDevices.lamp?(name), name)

      for name <- ["Skylight", "Flood Lighting Gate", "Heat Lamp", "Lamp Heater", "Pump", ""],
          do: refute(NewDevices.lamp?(name), name)
    end

    test "success: what a person ticks stays, and a new one still gets its tick by its name", %{
      run: run,
      waiting: waiting
    } do
      ticks = %{
        "switch.fan" => "true",
        "switch.hall_light" => "false",
        "switch.kitchen_counter" => "false"
      }

      later = thing("Porch Light", :switch, "home/den")
      run = run |> NewDevices.tick(ticks) |> NewDevices.look([later | waiting], @bare)

      assert lamps(run) == [
               {"Fan", true, "Bedroom"},
               {"Hall Light", false, "Den"},
               {"Kitchen Counter", false, nil},
               {"Porch Light", true, "Den"}
             ]

      seen = Map.keys(ticks)
      saved = {:say_what, ["switch.fan", "switch.porch_light"], :lamp}
      assert NewDevices.save(run, [later.entity | seen]).call == saved
      # The person has not seen the new one. Its name alone is no answer.
      assert NewDevices.save(run, seen).call == {:say_what, ["switch.fan"], :lamp}
    end

    test "success: with no tick, there is nothing to save, and each one gets its card", %{
      run: run,
      waiting: waiting
    } do
      run = NewDevices.tick(run, %{"switch.hall_light" => "false"})
      assert NewDevices.save(run, entities(waiting)) == nil
      run = run |> NewDevices.lamps_are_done() |> NewDevices.look(waiting, @bare)
      assert shows(run) == "What is Fan?"
    end

    test "failure: when the save comes to nothing, the page stays, with its ticks", %{
      run: run,
      waiting: waiting
    } do
      run = NewDevices.tick(run, %{"switch.fan" => "true"})
      saves = NewDevices.busy(run, NewDevices.save(run, ["switch.fan"]), make_ref())
      assert NewDevices.saves?(saves)

      run = saves |> NewDevices.done({:error, "No."}) |> NewDevices.look(waiting, @bare)
      assert {:lamps, "No.", false} == {shows(run), run.trouble, NewDevices.saves?(run)}
      assert {"Fan", true, "Bedroom"} in lamps(run)
    end

    test "invariant: it has no place for the ring", %{run: run} do
      assert NewDevices.places(run) == []
      refute NewDevices.more?(run)
    end
  end
end
