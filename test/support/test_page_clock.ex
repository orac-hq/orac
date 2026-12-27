defmodule OracWeb.TestPageClock do
  @moduledoc "The clock of a live page, for a test (`Orac.TestClock`). It goes on only when the test says so."

  alias Orac.TestClock

  @doc "Each page that this browser opens has such a clock."
  def with_a_clock(conn),
    do: Plug.Test.init_test_session(conn, %{"clock" => TestClock.new(:page)})

  @doc "Lets this many milliseconds pass for the page."
  def pass(page, time), do: TestClock.pass(:page, page.pid, time)
end
