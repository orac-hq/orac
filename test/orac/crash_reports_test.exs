defmodule Orac.CrashReportsTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  require Logger

  alias Orac.CrashReports

  # The log of a test also has the lines of the tests that run at the same moment. So no other test has these words.
  @words "my tulips"

  defmodule Server do
    @moduledoc "A server that has the words in its state, in its message, and in what it does with them."
    use GenServer

    def start_link(words), do: GenServer.start_link(__MODULE__, words)

    @impl true
    def init(words), do: {:ok, words}

    @impl true
    def handle_call({:no_clause, words}, _from, state), do: {:reply, number(words, state), state}
    def handle_call({:raise, words}, _from, _state), do: raise("I heard #{words}")
    def handle_call({:throw, words}, _from, _state), do: exit({:shut, words})
    def handle_call({:stop, words}, _from, state), do: {:stop, {:odd, words}, state}
    def handle_call({:stop_with, words}, _from, state), do: {:stop, words, state}

    defp number(number, _state) when is_number(number), do: number
  end

  defmodule Machine do
    @moduledoc "The same for a process that Elixir has no module for."
    @behaviour :gen_statem

    @impl true
    def callback_mode, do: :handle_event_function

    @impl true
    def init(words), do: {:ok, :on, words}

    @impl true
    def handle_event({:call, _from}, words, _state, _data), do: raise("I heard #{words}")
  end

  test "invariant: the report of a server says what broke and where, and nothing that it had" do
    for {way, what, where} <- [
          {:no_clause, "FunctionClauseError", "Server.number/2"},
          {:raise, "RuntimeError", "Server.handle_call/3"},
          {:throw, ":shut", "Server.handle_call/3"},
          {:stop, ":odd", ""},
          {:stop_with, "for a reason that is not in the log", ""}
        ] do
      server = start_supervised!({Server, @words}, id: way, restart: :temporary)
      log = capture_log(fn -> catch_exit(GenServer.call(server, {way, @words})) end)
      assert {way, log =~ "Orac.CrashReportsTest.Server crashed: #{what}"} == {way, true}
      assert {way, log =~ where} == {way, true}
      assert {way, log =~ "tulips"} == {way, false}
    end
  end

  test "invariant: neither has the report of the one that called it, of a task, or of a state machine" do
    server = start_supervised!({Server, @words}, restart: :temporary)
    {:ok, machine} = :gen_statem.start(Machine, @words, [])

    for {name, start} <- [
          caller: fn -> Task.start(fn -> GenServer.call(server, {:stop, @words}) end) end,
          task: fn -> Task.start(fn -> Integer.parse({@words}) end) end,
          machine: fn -> Task.start(fn -> :gen_statem.call(machine, @words) end) end
        ] do
      log = capture_log(fn -> ended(start.()) end)
      assert {name, log =~ "crashed"} == {name, true}
      assert {name, log =~ "tulips"} == {name, false}
    end
  end

  test "success: Erlang writes the report of a process with no parent, so that one has no name" do
    event = of_another({:string, "It raised my tulips"}, {%RuntimeError{message: @words}, []})
    %{pid: other} = event.meta
    assert %{msg: {:string, text}, meta: %{pid: ^other} = left} = CrashReports.filter(event, [])
    assert String.trim(text) == "A process crashed: RuntimeError"
    refute is_map_key(left, :crash_reason)
  end

  # A function with no name stands there in a form of its own.
  test "invariant: a call has the number of its arguments there, and none of the arguments" do
    calls = [{fn words -> words end, [@words], []}, {Orac.Chat, :say, ["a chat", @words], []}]
    event = of_another({:string, ""}, {:undef, calls})
    assert %{msg: {:string, text}} = CrashReports.filter(event, [])
    assert text =~ ~r"#Function<.+>/1\n.+ Orac.Chat.say/2"
    refute text =~ "tulips"
  end

  # Elixir finds the reason in the reports of its own processes, and in most of those from Erlang.
  test "invariant: of a report that Elixir does not know, the log only has that something crashed" do
    for what <- [:terminate, :terminating, :crash] do
      report = %{label: {:something_from_erlang, what}, reason: {:odd, @words}, state: @words}
      event = of_another({:report, report})
      assert CrashReports.filter(event, []) == %{event | msg: {:string, "A process crashed"}}
    end
  end

  test "success: another line of the log stays as it is" do
    assert capture_log(fn -> Logger.error("The hub is away") end) =~ "The hub is away"
  end

  # An event of the log that one process writes about another one.
  defp of_another(msg, reason \\ nil) do
    meta = %{pid: spawn(fn -> :ok end)}
    meta = if reason, do: Map.put(meta, :crash_reason, reason), else: meta
    %{level: :error, msg: msg, meta: meta}
  end

  defp ended({:ok, process}) do
    ref = Process.monitor(process)
    assert_receive {:DOWN, ^ref, :process, ^process, _reason}
  end
end
