defmodule Orac.Claude.SettingsTest do
  # The variables and the address of the Supervisor are settings of the whole app.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Orac.Claude.{Key, Limit}
  alias Orac.SupervisorServer

  @variables ~w(ORAC_CLAUDE_KEY ORAC_CLAUDE_LIMIT)

  setup do
    before = Map.new(@variables, &{&1, System.get_env(&1)})
    on_exit(fn -> System.put_env(before) end)
    Enum.each(@variables, &System.delete_env/1)
  end

  describe "inside Home Assistant OS" do
    test "success: the key and the limit are the ones on the page of the app" do
      SupervisorServer.use_for_test(%{
        settings: %{claude_key: "sk-ant-made-up", claude_limit: 0.5}
      })

      assert Key.read() == {:ok, "sk-ant-made-up"}
      assert Limit.of_a_day() == 0.5
    end

    test "failure: a variable of the system does not count there" do
      SupervisorServer.use_for_test(%{settings: %{claude_key: "sk-ant-made-up"}})
      System.put_env("ORAC_CLAUDE_KEY", "sk-ant-made-up-too")

      assert Key.read() == {:ok, "sk-ant-made-up"}
    end

    test "failure: when Home Assistant does not give the settings, the log says so" do
      SupervisorServer.use_for_test(%{settings: :broken})

      log = capture_log(fn -> assert Limit.of_a_day() == 2.0 end)
      assert log =~ "Invalid configuration data for the app"
    end
  end

  describe "on Docker" do
    test "success: the key and the limit are variables of the system" do
      System.put_env("ORAC_CLAUDE_KEY", "sk-ant-made-up")
      System.put_env("ORAC_CLAUDE_LIMIT", "0.50")

      assert Key.read() == {:ok, "sk-ant-made-up"}
      assert Limit.of_a_day() == 0.5
    end

    test "success: with 0, Claude may cost nothing" do
      System.put_env("ORAC_CLAUDE_LIMIT", "0")
      assert Limit.of_a_day() == 0.0
    end

    for empty <- [nil, ""] do
      test "success: a new house starts with 2 US dollars, with #{inspect(empty)} for the limit" do
        System.put_env(%{"ORAC_CLAUDE_LIMIT" => unquote(empty)})
        assert Limit.of_a_day() == 2.0
      end
    end

    for wrong <- ["two", "2,50", "2 dollars", "-1"] do
      test "failure: #{wrong} is no limit, so the one of a new house counts, and the log says so" do
        System.put_env("ORAC_CLAUDE_LIMIT", unquote(wrong))

        log = capture_log(fn -> assert Limit.of_a_day() == 2.0 end)
        assert log =~ ~s("#{unquote(wrong)}")
      end
    end
  end
end
