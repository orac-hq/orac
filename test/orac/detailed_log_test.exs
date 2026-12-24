defmodule Orac.DetailedLogTest do
  # The level of the log and the variable are settings of the whole app.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Orac.{DetailedLog, SupervisorServer}

  @variable "ORAC_DETAILED_LOG"

  setup do
    before = {Logger.level(), System.get_env(@variable)}
    System.delete_env(@variable)

    on_exit(fn ->
      {level, value} = before
      Logger.configure(level: level)
      System.put_env(%{@variable => value})
    end)

    Logger.configure(level: :info)
  end

  describe "inside Home Assistant OS" do
    test "success: a person turns it on on the page of the app" do
      SupervisorServer.use_for_test(%{settings: %{detailed_log: true}})
      assert DetailedLog.start() == :ok
      assert Logger.level() == :debug
    end

    for settings <- [%{detailed_log: false}, %{}] do
      test "success: with #{inspect(settings)}, the log stays as it is" do
        SupervisorServer.use_for_test(%{settings: unquote(Macro.escape(settings))})
        assert DetailedLog.start() == :ok
        assert Logger.level() == :info
      end
    end

    test "failure: when Home Assistant does not give the settings, Orac starts with the usual log" do
      SupervisorServer.use_for_test(%{settings: :broken})

      log = capture_log(fn -> assert DetailedLog.start() == :ok end)
      assert log =~ "Invalid configuration data for the app"
      assert Logger.level() == :info
    end
  end

  describe "on Docker" do
    for {value, level} <- [{"true", :debug}, {"false", :info}, {"", :info}] do
      test "success: with #{inspect(value)} in the variable, the log has the level #{level}" do
        System.put_env(@variable, unquote(value))
        assert DetailedLog.start() == :ok
        assert Logger.level() == unquote(level)
      end
    end

    test "failure: another word turns nothing on, and the log says so" do
      System.put_env(@variable, "yes")

      log = capture_log(fn -> assert DetailedLog.start() == :ok end)
      assert log =~ ~s(not "yes")
      assert Logger.level() == :info
    end
  end
end
