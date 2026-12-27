defmodule Orac.Claude.SpendingTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.Claude.Spending

  @moduletag :tmp_dir

  setup %{test: test, tmp_dir: folder} do
    day = start_supervised!({Agent, fn -> ~D[2031-02-28] end})

    count = [
      name: test,
      file: Path.join(folder, "spending.json"),
      date: fn -> Agent.get(day, & &1) end
    ]

    %{count: count, on_disk: count[:file], day: day, name: test}
  end

  describe "the sum of the day" do
    test "success: it grows with what each process says, also by less than nothing", %{
      count: count,
      name: name
    } do
      start_supervised!({Spending, count})
      assert Spending.today(name) == 0

      costs(name, [300, 50])
      costs(name, [1_000, -200])
      assert Spending.today(name) == 1_150
    end

    # It writes the sum when Orac stops, and a slow memory card can need a while for that.
    test "invariant: it has as much time for its last write as the alarms" do
      assert Spending.child_spec([]).shutdown == Orac.Alarms.Server.child_spec([]).shutdown
    end

    test "success: it is the same after a new start of Orac", %{count: count, name: name} do
      start_supervised!({Spending, count})
      costs(name, [300])
      start_again(count)
      assert Spending.today(name) == 300
    end

    # The test itself asks here, and it has not ended.
    test "success: so it is when Orac stops in the middle of an answer", %{
      count: count,
      name: name
    } do
      start_supervised!({Spending, count})
      :ok = Spending.add(name, 300)
      start_again(count)
      assert Spending.today(name) == 300
    end

    test "success: it is 0 after midnight, and the log has the sum of the day before", %{
      count: count,
      name: name,
      day: day
    } do
      log =
        info_log(fn ->
          start_supervised!({Spending, count})
          costs(name, [1_234_500_000])
          Agent.update(day, &Date.add(&1, 1))
          assert Spending.today(name) == 0
        end)

      assert log =~ "Claude cost US$1.2345 on 2031-02-28"
    end

    test "success: so it is when Orac was off at midnight", %{count: count, name: name, day: day} do
      start_supervised!({Spending, count})
      costs(name, [1_234_500_000])
      Agent.update(day, &Date.add(&1, 1))

      log =
        info_log(fn ->
          start_again(count)
          assert Spending.today(name) == 0
        end)

      assert log =~ "Claude cost US$1.2345 on 2031-02-28"
    end

    # What came after midnight can be less than what was too much before it.
    test "invariant: an answer over midnight never makes it less than nothing", %{
      count: count,
      name: name,
      day: day
    } do
      start_supervised!({Spending, count})
      :ok = Spending.add(name, 300)
      assert Spending.today(name) == 300
      Agent.update(day, &Date.add(&1, 1))
      :ok = Spending.add(name, -100)
      assert Spending.today(name) == 0
    end
  end

  # Here a text costs 10, the longest answer costs 40, and the limit is 100.
  describe "a request" do
    setup %{count: count} do
      start_supervised!({Spending, count})
      :ok
    end

    test "success: the cost of its text is in the sum at once", %{name: name} do
      assert {_asking, :ok} = begins(name)
      assert Spending.today(name) == 10
    end

    # Two texts cost 20, and the two answers can cost 80 more.
    test "invariant: many at the same moment cannot pass the limit together", %{name: name} do
      assert [{first, :ok}, {_second, :ok} | others] = for(_n <- 1..20, do: begins(name))
      assert Enum.all?(others, &match?({_asking, {:others, 20, 80}}, &1))

      :ok = Agent.get(first, fn _nothing -> Spending.done(name) end)
      assert {_asking, :ok} = begins(name)
      assert {_asking, {:others, 30, 80}} = begins(name)
    end

    test "success: one that somebody stops leaves room for the next one", %{name: name} do
      [{first, :ok}, {_second, :ok}] = for _n <- 1..2, do: begins(name)
      stops(first, name)
      assert {_asking, :ok} = begins(name)
      assert Spending.today(name) == 30
    end

    test "failure: at the limit none goes out, whatever is on its way", %{name: name} do
      assert {_asking, :ok} = begins(name)
      costs(name, [90])
      assert {_asking, {:limit, 100, 40}} = begins(name)
      assert Spending.today(name) == 100
    end

    test "success: the last one below the limit goes out", %{name: name} do
      costs(name, [99])
      assert {_asking, :ok} = begins(name)
      assert Spending.today(name) == 109
    end

    test "success: after midnight, the answers that are on their way still count", %{
      name: name,
      day: day
    } do
      for _n <- 1..2, do: assert({_asking, :ok} = begins(name))
      Agent.update(day, &Date.add(&1, 1))
      assert {_asking, :ok} = begins(name)
      assert {_asking, {:others, 10, 120}} = begins(name)
    end
  end

  describe "the file" do
    test "success: only Orac can read it", %{count: count, name: name, on_disk: file} do
      start_supervised!({Spending, count})
      costs(name, [300])
      stop_supervised!(Spending)
      assert Bitwise.band(File.stat!(file).mode, 0o777) == 0o600
    end

    for {what, text} <- [
          {"half a file", ~s({"day":"2031-02-28","billio)},
          {"no sum", ~s({"day":"2031-02-28"})},
          {"a sum below nothing", ~s({"day":"2031-02-28","billionths_of_a_dollar":-5})},
          {"no day", ~s({"day":"today","billionths_of_a_dollar":300})},
          {"nothing", ""}
        ] do
      test "failure: with #{what} in it, the log says so, and the sum begins at 0", %{
        count: count,
        name: name,
        on_disk: file
      } do
        File.write!(file, unquote(text))

        log =
          capture_log(fn ->
            start_supervised!({Spending, count})
            assert Spending.today(name) == 0
          end)

        assert log =~ "[error] Orac cannot read what Claude has cost today"
        assert File.read!(file <> ".old") == unquote(text)

        # The next answer puts it right.
        costs(name, [300])
        start_again(count)
        assert Spending.today(name) == 300
      end
    end

    test "failure: when the disk takes nothing, the log says so, and the sum goes on", %{
      count: count,
      name: name,
      on_disk: file
    } do
      # A folder is where the draft of the file has to go.
      File.mkdir_p!(file <> ".new")

      log =
        capture_log(fn ->
          start_supervised!({Spending, count})
          costs(name, [300])
          costs(name, [40])
          assert Spending.today(name) == 340
        end)

      assert log =~ "[error] Orac cannot write down what Claude has cost today"
    end
  end

  # The two places have 25 hours between them. So it is never the same day in both.
  test "invariant: the day is the one in the time zone of the house" do
    [first, last] =
      ["Pacific/Kiritimati", "Pacific/Niue"]
      |> Task.async_stream(&day_in/1, timeout: 30_000)
      |> Enum.map(fn {:ok, day} -> day end)

    assert Date.after?(first, last)
  end

  # Erlang reads the time zone when it starts.
  defp day_in(zone) do
    ebin = Application.app_dir(:orac, "ebin")
    code = "IO.write(Orac.Claude.Spending.date())"
    {day, 0} = System.cmd("elixir", ["-pa", ebin, "-e", code], env: [{"TZ", zone}])
    Date.from_iso8601!(day)
  end

  # A process that asks Claude and waits for the answer, and what the count has said to it.
  defp begins(name) do
    asking = start_supervised!({Agent, fn -> nil end}, id: make_ref())
    {asking, Agent.get(asking, fn _nothing -> Spending.begin(name, 10, 40, 100) end)}
  end

  # The count hears of the end by itself, and the test waits until it has.
  defp stops(asking, name) do
    count = Process.whereis(name)
    :erlang.trace(count, true, [:receive])
    Process.exit(asking, :kill)
    assert_receive {:trace, ^count, :receive, {:DOWN, _ref, :process, ^asking, :killed}}
  end

  # A process asks Claude, says what that costs, and ends. The sum is on the disk then.
  defp costs(name, costs) do
    {:ok, asking} = Task.start(fn -> for cost <- costs, do: Spending.add(name, cost) end)
    gone = Process.monitor(asking)
    assert_receive {:DOWN, ^gone, :process, ^asking, _reason}
    _sum = Spending.today(name)
  end

  defp start_again(count) do
    stop_supervised!(Spending)
    start_supervised!({Spending, count})
  end

  # The tests keep the log to warnings.
  defp info_log(run) do
    Logger.put_module_level(Spending, :info)
    on_exit(fn -> Logger.delete_module_level(Spending) end)
    capture_log([level: :info], run)
  end
end
