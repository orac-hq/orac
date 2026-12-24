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
  Lets this many milliseconds pass for a process.

  `settle` is a call that the process answers after everything that came before. So all timers that it has set are in
  the mailbox of the test then.
  """
  def pass(name, process, time, settle) do
    settle.()
    {now, timers} = Process.get({__MODULE__, name}, {0, []})
    timers = timers ++ new_timers(name, now)
    until = now + time

    case Enum.min_by(timers, &elem(&1, 0), fn -> :none end) do
      {due, message} = timer when due <= until ->
        Process.put({__MODULE__, name}, {due, List.delete(timers, timer)})
        send(process, message)
        pass(name, process, until - due, settle)

      _nothing_before_then ->
        Process.put({__MODULE__, name}, {until, timers})
        :ok
    end
  end

  defp new_timers(name, now) do
    receive do
      {:timer, ^name, message, time} -> [{now + time, message} | new_timers(name, now)]
    after
      0 -> []
    end
  end
end
