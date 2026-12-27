defmodule Orac.TimersTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Orac.HouseCase, only: [log_from: 2]
  import Orac.TestTimers

  alias Orac.Timers

  @puck %{device: "puck", rings?: true}
  @phone %{device: "phone", rings?: false}

  describe "a new timer" do
    test "success: it runs on the device that heard the person, with its name, or else with its length" do
      for {name, seconds, sent, called} <- [
            {nil, 600, "Ten minutes", nil},
            {nil, 900, "15 minutes", nil},
            {nil, 5_400, "One hour and 30 minutes", nil},
            {"pasta", 480, "Pasta", "Pasta"},
            {"BBQ timer", 480, "BBQ", "BBQ"},
            {"the rice timer", 600, "Rice", "Rice"},
            {"A", 600, "A", "A"},
            {"10 minutes", 600, "Ten minutes", nil},
            {"half an hour", 1_800, "30 minutes", nil},
            {"timer", 90, "One minute and 30 seconds", nil}
          ] do
        assert {:started, timer, :rings, []} = carry_out(:start, name, seconds, @puck, home([]))
        assert %{called: ^called, length: ^seconds, left: ^seconds, device: "puck"} = timer
        assert_received {"HassStartTimer", %{name: ^sent, seconds: ^seconds}, "puck"}
      end
    end

    # The app of Home Assistant on a phone shows a message at the end.
    test "success: a phone does not ring" do
      assert {:started, _timer, :message, []} = carry_out(:start, nil, 600, @phone, home([]))
    end

    # "Set the rice timer to ten minutes" can also mean the one that runs.
    test "success: with a name, it says which others of that name this device has" do
      home =
        home([
          timer("Rice", 1_200, 720),
          timer("Pasta", 480, 95),
          timer("Rice", 900, 300, device: "phone")
        ])

      assert {:started, %{length: 600}, :rings, [%{called: "Rice", left: 720}]} =
               carry_out(:start, "the rice timer", 600, @puck, home)

      assert {:started, %{called: nil}, :rings, []} = carry_out(:start, nil, 480, @puck, home)
    end

    @tag :capture_log
    test "failure: when Home Assistant does not say which ones it has, the new one runs all the same" do
      home = home([], HassTimerStatus: {:error, {:unexpected, "status 500"}})

      assert {:started, %{called: "Rice"}, :rings, []} =
               carry_out(:start, "rice", 600, @puck, home)
    end

    test "failure: without a device, nothing goes out, and one that has no timers says so" do
      nothing = %{device: nil, rings?: false}
      assert carry_out(:start, nil, 600, nothing, home([])) == {:error, :cannot}
      refute_received {"HassStartTimer", _fields, _device}

      cannot = home([], HassStartTimer: {:error, "failed_to_handle"})
      assert carry_out(:start, nil, 600, @phone, cannot) == {:error, :cannot}
    end

    test "failure: with any other answer, it did not start" do
      for trouble <- [:down, {:unexpected, "status 500"}] do
        away = home([], HassStartTimer: {:error, trouble})

        log =
          capture_log(fn ->
            assert carry_out(:start, "pasta", 600, @puck, away) == {:error, :not_started}
          end)

        assert log =~ "Home Assistant did not do that with a timer: #{inspect(trouble)}"
      end
    end
  end

  describe "the time that is left" do
    test "success: the timers of the person's own device come first, and the next one to end" do
      home =
        home([
          timer("Rice", 1_200, 700),
          timer("Oven", 3_600, 30, device: "phone"),
          timer("Pasta", 480, 95),
          timer("", 600, 300, device: "phone", paused?: true)
        ])

      assert {:left, timers} = carry_out(:time_left, nil, 0, @puck, home)

      assert for(timer <- timers, do: {timer.called, timer.left, timer.runs?}) == [
               {"Pasta", 95, true},
               {"Rice", 700, true},
               {"Oven", 30, true},
               {nil, 300, false}
             ]
    end

    test "success: for somebody who can think of another one, they come in the same order" do
      home = home([timer("Oven", 3_600, 30, device: "phone"), timer("Pasta", 480, 95)])
      assert {:there, timers} = carry_out(:list, nil, 0, @puck, home)
      assert for(timer <- timers, do: {timer.called, timer.left}) == [{"Pasta", 95}, {"Oven", 30}]
      assert carry_out(:list, nil, 0, @puck, home([])) == :none
    end

    test "success: with a name, it is that one alone" do
      home = home([timer("Rice", 1_200, 700), timer("pasta ", 480, 95, device: "phone")])

      for name <- ["pasta", "Pasta timer", "the pasta timer", "8 minutes"],
          do: assert({:left, [%{left: 95}]} = carry_out(:time_left, name, 0, @puck, home))
    end

    test "success: a name is the same in each way in which people say it" do
      home =
        home([
          timer("Eggs", 480, 95),
          timer("Potatoes", 1_200, 700),
          timer("Kids' bath", 900, 80),
          timer("James", 600, 300)
        ])

      for {said, called} <- [
            {"egg", "Eggs"},
            {"my egg timer", "Eggs"},
            {"the eggs", "Eggs"},
            {"potato", "Potatoes"},
            {"kids bath", "Kids' bath"},
            {"the timer for the kids’ bath", "Kids' bath"},
            {"James's timer", "James"}
          ] do
        assert {^said, {:left, [%{called: ^called}]}} =
                 {said, carry_out(:time_left, said, 0, @puck, home)}
      end
    end

    # People name a timer after a child too.
    test "failure: a name that only begins like that of a timer is not there" do
      home = home([timer("James", 480, 95), timer("Kat", 1_200, 700), timer("Rosie", 900, 800)])

      for said <- ["Jamie", "Jamie's timer", "Kate", "the timer for Rose"] do
        assert {^said, {:not_there, [_james, _kat, _rosie]}} =
                 {said, carry_out(:stop, said, 0, @puck, home)}
      end

      refute_received {_intent, _fields, _device}
    end

    test "success: of two names that are nearly the same, it is the one that the person says" do
      home = home([timer("Egg", 480, 95), timer("Eggs", 480, 200)])
      assert {:which, [_egg, _eggs]} = carry_out(:stop, nil, 0, @puck, home)

      for {said, called} <- [{"the egg timer", "Egg"}, {"eggs", "Eggs"}] do
        assert {^said, {:left, [%{called: ^called}]}} =
                 {said, carry_out(:time_left, said, 0, @puck, home)}
      end
    end

    # In "a pasta timer", the same word says nothing.
    test "invariant: a timer can have the name A" do
      home = home([timer("A", 480, 95), timer("B", 1_200, 700), timer("", 600, 300)])

      for said <- ["A", "timer A", "the A timer", "my timer A"] do
        assert {^said, {:left, [%{called: "A"}]}} =
                 {said, carry_out(:time_left, said, 0, @puck, home)}
      end
    end

    # Nobody can say a picture, but a person can type one.
    test "invariant: a name that is only a picture is the name of one timer" do
      home = home([timer("🍕", 480, 95), timer("☕", 1_200, 700), timer("", 600, 300)])

      assert {:left, [%{called: "☕"}]} = carry_out(:time_left, "☕", 0, @puck, home)
      assert {:not_there, [_pizza, _no_name, _coffee]} = carry_out(:stop, "🥚", 0, @puck, home)
    end

    test "success: with no timer, there is none" do
      assert carry_out(:time_left, nil, 0, @puck, home([])) == :none
      assert carry_out(:stop, nil, 0, @puck, home([])) == :none
    end

    # It can be over before the next word of Orac gets there. For a pause, Home Assistant then takes any other one.
    test "invariant: one that ends in this moment does not count" do
      ends = timer("Pasta", 480, 1)
      assert carry_out(:pause, nil, 0, @puck, home([ends])) == :none

      assert {:paused, %{called: "Rice"}} =
               carry_out(:pause, nil, 0, @puck, home([ends, timer("Rice", 1_200, 700)]))
    end
  end

  describe "which timer it is" do
    test "success: Home Assistant gets the name, the first length and the device of that one" do
      home = home([timer("Oven", 5_400, 3_000, device: "phone")])

      for {what, intent} <- [
            stop: "HassCancelTimer",
            pause: "HassPauseTimer"
          ] do
        carry_out(what, nil, 0, @puck, home)
        assert_received {^intent, %{name: "Oven", start_seconds: 5_400}, "phone"}
      end

      paused = home([timer("", 600, 300, paused?: true)])
      assert {:goes_on, %{runs?: true}} = carry_out(:go_on, nil, 0, @phone, paused)
      assert_received {"HassUnpauseTimer", %{name: "", start_seconds: 600}, "puck"}
    end

    test "success: the one of the person's own device counts first, by its name and by its length" do
      home =
        home([
          timer("Pasta", 480, 95),
          timer("Pasta", 480, 200, device: "phone"),
          timer("Ten minutes", 600, 300, device: "phone")
        ])

      for {name, device, length} <- [
            {nil, "puck", 480},
            {"pasta", "puck", 480},
            {"8 minutes", "puck", 480},
            {"ten minutes", "phone", 600}
          ] do
        assert {:stopped, %{timers: [_one]}} = carry_out(:stop, name, 0, @puck, home)
        assert_received {"HassCancelTimer", %{start_seconds: ^length}, ^device}
      end
    end

    test "success: a length means the timer with no name of its own, before one that has a name" do
      home = home([timer("Pasta", 600, 95), timer("Ten minutes", 600, 300)])

      for name <- ["10 minutes", "ten minutes", "the ten-minute timer", "600 seconds"] do
        assert {:stopped, %{timers: [%{left: 300}]}} = carry_out(:stop, name, 0, @puck, home)
        assert_received {"HassCancelTimer", %{name: "Ten minutes", start_seconds: 600}, "puck"}
      end

      only = home([timer("Pasta", 600, 95), timer("Rice", 1_200, 700)])

      assert {:stopped, %{timers: [%{called: "Pasta"}]}} =
               carry_out(:stop, "10 minutes", 0, @puck, only)
    end

    test "success: a length is the same in each way in which people say it" do
      home =
        home([timer("", 900, 95), timer("30 minutes", 1_800, 700), timer("Roast", 5_400, 900)])

      for {said, length} <- [
            {"fifteen minutes", 900},
            {"the fifteen-minute timer", 900},
            {"half an hour", 1_800},
            {"the half-hour timer", 1_800},
            {"ninety minutes", 5_400},
            {"an hour and thirty minutes", 5_400}
          ] do
        assert {^said, {:left, [%{length: ^length}]}} =
                 {said, carry_out(:time_left, said, 0, @puck, home)}
      end
    end

    # The name of the second one says no more than its length.
    test "failure: when two began with this length, and none has a name of its own, nothing changes" do
      home = home([timer("", 600, 95), timer("Ten minutes", 600, 200)])

      for said <- ["ten minutes", "10 minutes", "the ten-minute timer"] do
        assert {^said, {:alike, [_one, _another]}} =
                 {said, carry_out(:stop, said, 0, @puck, home)}
      end

      refute_received {_intent, _fields, _device}
    end

    test "invariant: Orac understands each length that it says" do
      for seconds <- [1, 59, 60, 61, 600, 780, 3_600, 3_661, 5_400, 86_400] do
        home = home([timer("Pasta", seconds, 50), timer("Rice", seconds + 1, 50)])
        name = Timers.in_words(seconds)

        assert {^name, {:left, [%{called: "Pasta"}]}} =
                 {name, carry_out(:time_left, name, 0, @puck, home)}
      end
    end

    test "failure: when it can be several, nothing changes, and it says which ones" do
      home = home([timer("Rice", 1_200, 700), timer("Pasta", 480, 95)])

      for what <- [:stop, :pause, :add] do
        assert {:which, [%{called: "Pasta"}, %{called: "Rice"}]} =
                 carry_out(what, nil, 60, @puck, home)
      end

      assert {:not_there, [%{called: "Pasta"}, %{called: "Rice"}]} =
               carry_out(:stop, "eggs", 0, @puck, home)

      refute_received {_intent, _fields, _device}
    end

    test "failure: when two have the same name and the same length, nothing changes either" do
      for name <- ["Pasta", "Eight minutes", ""] do
        home = home([timer(name, 480, 95), timer(name, 480, 200)])
        assert {:alike, [_one, _another]} = carry_out(:stop, nil, 0, @puck, home)
      end

      refute_received {_intent, _fields, _device}
    end

    test "success: of two that are alike, a pause finds the one that runs" do
      home = home([timer("Pasta", 480, 95, paused?: true), timer("Pasta", 480, 200)])
      assert {:paused, %{left: 200}} = carry_out(:pause, "pasta", 0, @puck, home)
      assert {:goes_on, %{left: 95}} = carry_out(:go_on, "pasta", 0, @puck, home)
    end

    test "failure: one that is paused already, or runs already, stays as it is" do
      paused = timer("Pasta", 480, 95, paused?: true)
      home = home([paused, timer("Rice", 1_200, 700, device: "phone")])
      assert {:already, [%{runs?: false}]} = carry_out(:pause, nil, 0, @puck, home)
      assert {:already, [%{runs?: true}]} = carry_out(:go_on, "rice", 0, @puck, home)
      refute_received {_intent, _fields, _device}
    end
  end

  describe "another time" do
    test "success: Home Assistant hears how much more or less it is" do
      home = home([timer("Pasta", 480, 95)])

      for {what, seconds, left, intent, by} <- [
            {:add, 300, 395, "HassIncreaseTimer", 300},
            {:take_off, 60, 35, "HassDecreaseTimer", 60},
            {:change_to, 600, 600, "HassIncreaseTimer", 505},
            {:change_to, 60, 60, "HassDecreaseTimer", 35}
          ] do
        assert {:changed, %{called: "Pasta", left: ^left}} =
                 carry_out(what, nil, seconds, @puck, home)

        assert_received {^intent, %{name: "Pasta", start_seconds: 480, seconds: ^by}, "puck"}
      end
    end

    # "Set the pasta timer to ten minutes."
    test "success: with no timer in the house, it is a new one" do
      assert {:started, %{called: "Pasta", left: 600}, :message, []} =
               carry_out(:change_to, "pasta", 600, @phone, home([]))

      assert_received {"HassStartTimer", %{name: "Pasta", seconds: 600}, "phone"}
    end

    test "success: with the same time as before, nothing goes out" do
      home = home([timer("Pasta", 480, 95)])
      assert {:changed, %{left: 95}} = carry_out(:change_to, nil, 95, @puck, home)
      refute_received {_intent, _fields, _device}
    end

    # Home Assistant would let it ring at once.
    test "failure: nobody can take off all that is left" do
      home = home([timer("Pasta", 480, 95)])

      for seconds <- [95, 300],
          do: assert({:too_much, %{left: 95}} = carry_out(:take_off, nil, seconds, @puck, home))

      refute_received {_intent, _fields, _device}
    end
  end

  describe "all timers" do
    test "success: those of the person's own device stop, and the others go on" do
      home =
        home([
          timer("Pasta", 480, 95),
          timer("Rice", 1_200, 700),
          timer("Oven", 5_400, 3_000, device: "phone")
        ])

      assert {:stopped, %{timers: [_pasta, _rice], failed: 0, others: 1}} =
               carry_out(:stop_all, nil, 0, @puck, home)

      assert_received {"HassCancelTimer", %{name: "Pasta", start_seconds: 480}, "puck"}
      assert_received {"HassCancelTimer", %{name: "Rice", start_seconds: 1_200}, "puck"}
      refute_received {_intent, _fields, _device}
    end

    # That is the only way to stop two that are alike.
    test "success: when these are all of the house, one word is enough" do
      home = home([timer("Pasta", 480, 95), timer("Pasta", 480, 200)])

      for heard_by <- [@puck, @phone] do
        assert {:stopped, %{timers: [_one, _another], failed: 0, others: 0}} =
                 carry_out(:stop_all, nil, 0, heard_by, home)

        assert_received {"HassCancelAllTimers", fields, nil} when fields == %{}
      end

      refute_received {_intent, _fields, _device}
    end
  end

  test "success: a name can be only a length, or say nothing" do
    for {name, says} <- [
          {nil, nil},
          {"", nil},
          {"timer", nil},
          {"the timer", nil},
          {"my timer", nil},
          {"a timer", nil},
          {"10 minutes", {:length, 600}},
          {"the ten-minute timer", {:length, 600}},
          {"the half-hour timer", {:length, 1_800}},
          {"0 minutes", {:name, "0 minutes"}},
          {"Pasta", {:name, "Pasta"}},
          {"the pasta timer", {:name, "pasta"}}
        ],
        do: assert({name, Timers.named(name)} == {name, says})
  end

  test "success: some more minutes are for a timer only when one is there, on the person's own device" do
    for {timers, here?} <- [
          {[], false},
          {[timer("Rice", 900, 300, device: "phone")], false},
          {[timer("Rice", 900, 300)], true},
          {[timer("Rice", 900, 300, paused?: true)], true}
        ],
        do: assert({timers, Timers.here?(@puck, home(timers))} == {timers, here?})
  end

  # Claude reads the names in a result, and anybody can have given them.
  test "success: a result has each timer that it tells of" do
    both = home([timer("Rice", 1_200, 700), timer("Pasta", 480, 95)])

    for {what, name, home, called} <- [
          {:start, "rice", both, ["Rice", "Rice"]},
          {:time_left, nil, both, ["Pasta", "Rice"]},
          {:list, nil, both, ["Pasta", "Rice"]},
          {:add, "pasta", both, ["Pasta"]},
          {:stop, "pasta", both, ["Pasta"]},
          {:stop, nil, both, ["Pasta", "Rice"]},
          {:stop, "eggs", both, ["Pasta", "Rice"]},
          {:stop_all, nil, both, ["Pasta", "Rice"]},
          {:stop, nil, home([]), []}
        ] do
      timers = Timers.in_result(carry_out(what, name, 60, @puck, home))

      assert {what, name, Enum.sort(for timer <- timers, do: timer.called)} ==
               {what, name, called}
    end

    assert Timers.in_result({:error, :cannot}) == []
  end

  # An alarm has just rung there, and one ring too many is better than one too few.
  @tag :capture_log
  test "failure: when nobody knows the timers, some more minutes are for the alarm" do
    refute Timers.here?(@puck, home([], HassTimerStatus: {:error, {:unexpected, "status 500"}}))
  end

  # A name can say what somebody does at home.
  test "invariant: the log says what happened to a timer, and never its name" do
    log_from(Timers, :info)
    home = home([timer("Casablanca", 480, 95)])
    paused = home([timer("Casablanca", 480, 95, paused?: true)])

    for {what, home, line} <- [
          {:start, home, "A timer began, for 60 seconds"},
          {:add, home, "A timer has 155 seconds left now"},
          {:pause, home, "A timer is paused"},
          {:go_on, paused, "A timer goes on"},
          {:stop, home, "Timers stopped: 1"},
          {:stop_all, home, "Timers stopped: 1"}
        ] do
      log = capture_log([level: :info], fn -> carry_out(what, "Casablanca", 60, @puck, home) end)
      assert log =~ line
      refute log =~ "Casablanca"
    end
  end

  describe "a Home Assistant that does not do it" do
    @describetag :capture_log

    test "failure: when it does not give its timers, nothing changes" do
      away = home([], HassTimerStatus: {:error, :down})

      for what <- [:time_left, :list, :stop, :stop_all, :add],
          do: assert(carry_out(what, nil, 60, @puck, away) == {:error, :no_answer})

      refute_received {_intent, _fields, _device}
    end

    test "failure: when it refuses a change, the log says so, and has no name" do
      for {what, intent} <- [
            add: :HassIncreaseTimer,
            take_off: :HassDecreaseTimer,
            pause: :HassPauseTimer,
            stop: :HassCancelTimer
          ] do
        home =
          home(
            [timer("Casablanca", 480, 95), timer("Rice", 1_200, 700, device: "phone")],
            [{intent, {:error, "failed_to_handle"}}]
          )

        log =
          capture_log(fn ->
            assert carry_out(what, nil, 60, @puck, home) == {:error, :not_changed}
          end)

        assert log =~ ~s(Home Assistant did not do that with a timer: "failed_to_handle")
        refute log =~ "Casablanca"
      end
    end

    test "failure: one of several can go on, and so can all" do
      timers = [timer("Pasta", 480, 95), timer("Rice", 1_200, 700)]
      oven = timer("Oven", 5_400, 3_000, device: "phone")

      not_the_pasta = fn fields ->
        if fields.name == "Pasta", do: {:error, "failed_to_handle"}, else: {:ok, %{}}
      end

      home = home([oven | timers], HassCancelTimer: not_the_pasta)

      assert {:stopped, %{timers: [%{called: "Rice"}], failed: 1, others: 1}} =
               carry_out(:stop_all, nil, 0, @puck, home)

      home = home(timers, HassCancelAllTimers: {:error, :down})
      assert carry_out(:stop_all, nil, 0, @puck, home) == {:error, :not_changed}
    end

    test "failure: when it hangs, nobody knows what came of it" do
      assert Timers.no_answer(wish(:start, nil, 600)) == {:error, :perhaps_not_started}
      assert Timers.no_answer(wish(:stop, nil, 0)) == {:error, :perhaps_not_changed}

      for what <- [:time_left, :list],
          do: assert(Timers.no_answer(wish(what, nil, 0)) == {:error, :no_answer})
    end
  end

  defp carry_out(what, name, seconds, heard_by, home),
    do: Timers.carry_out(wish(what, name, seconds), heard_by, home)

  defp wish(what, name, seconds), do: %{do: what, name: name, seconds: seconds}

  # Home Assistant with these timers. The test hears of each intent but the one that only reads.
  defp home(timers, answers \\ []) do
    test = self()

    fn
      "HassTimerStatus", fields, _device when fields == %{} ->
        Keyword.get(answers, :HassTimerStatus, {:ok, %{"timers" => timers}})

      intent, fields, device ->
        fields = fields(fields)
        send(test, {intent, fields, device})
        answer = Keyword.get(answers, String.to_atom(intent), {:ok, %{}})
        if is_function(answer), do: answer.(fields), else: answer
    end
  end
end
