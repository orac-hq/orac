defmodule Orac.TestClock do
  @moduledoc """
  A clock that goes on only when the test says so. So a busy machine changes no result.

  A process of the app has an option `:clock`, a function that sends it a message after a time. With `new/1`, that
  message goes to the test in place of the process, and `pass/4` passes it on when its time has come. `name` tells the
  clocks of two processes apart.
  """

  def new(name) do
    test = self()
    &later(test, name, &1, &2)
  end

  @doc "Keeps a message for the process with this clock, until the time has passed there."
  def later(test, name, message, time) do
    send(test, {:timer, name, message, time})
    :ok
  end

  @doc """
  A function that says what time it is for the process with the clock `name`. It begins with `start`, and `pass/4` moves it.
  """
  def now(name, start) do
    passed = :atomics.new(1, [])
    Process.put({__MODULE__, name, :passed}, passed)
    fn -> DateTime.add(start, :atomics.get(passed, 1), :millisecond) end
  end

  @doc "The computer of the process sleeps for so long, in milliseconds. Its clock goes on, and its timers do not."
  def sleep(name, time), do: :atomics.add(Process.get({__MODULE__, name, :passed}), 1, time)

  @doc """
  The state of a process, after everything that came before. On a busy machine, that can take many seconds, eg when the process writes a
  file.
  """
  def settle(process), do: :sys.get_state(process, patience())

  @doc """
  How long a test waits for what has to come, in milliseconds of the real clock. `test_helper.exs` says it, and why it is so long.
  """
  def patience, do: ExUnit.configuration()[:assert_receive_timeout]

  @doc "Lets this many milliseconds pass for a process that has all its work from the test itself."
  def pass(name, process, time), do: pass(name, process, time, fn -> settle(process) end)

  @doc """
  The same for a process that also gets work from others.

  `settle` is a call that the process answers after everything that came before. So all timers that it has set are in the mailbox of
  the test then.
  """
  def pass(name, process, time, settle) do
    settle.()
    {now, timers} = Process.get({__MODULE__, name}, {0, []})
    timers = timers ++ new_timers(name, now)
    until = now + time

    case Enum.min_by(timers, &elem(&1, 0), fn -> :none end) do
      {due, message} = timer when due <= until ->
        go_on(name, now, due, List.delete(timers, timer))
        send(process, message)
        pass(name, process, until - due, settle)

      _nothing_before_then ->
        go_on(name, now, until, timers)
    end
  end

  defp go_on(name, now, later, timers) do
    if passed = Process.get({__MODULE__, name, :passed}), do: :atomics.add(passed, 1, later - now)
    Process.put({__MODULE__, name}, {later, timers})
    :ok
  end

  defp new_timers(name, now) do
    receive do
      {:timer, ^name, message, time} -> [{now + time, message} | new_timers(name, now)]
    after
      0 -> []
    end
  end
end
