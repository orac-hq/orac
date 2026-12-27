defmodule Orac.Claude.SettingsTest do
  # The variables and the address of the Supervisor are settings of the whole app.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Orac.Claude.{Api, Key, Limit, Model, Prices, Spending}
  alias Orac.{ClaudeServer, SupervisorServer}

  @variables ~w(ORAC_CLAUDE_KEY ORAC_CLAUDE_LIMIT ORAC_VOICE_MODEL)

  setup do
    before = Map.new(@variables, &{&1, System.get_env(&1)})
    on_exit(fn -> System.put_env(before) end)
    Enum.each(@variables, &System.delete_env/1)
  end

  describe "inside Home Assistant OS" do
    test "success: the key, the limit and the voice are the ones on the page of the app" do
      SupervisorServer.use_for_test(%{
        settings: %{claude_key: "sk-ant-made-up", claude_limit: 0.5, voice_model: "sonnet"}
      })

      assert Key.there?()
      assert Key.read() == {:ok, "sk-ant-made-up"}
      assert Limit.of_a_day() == 0.5
      assert Model.of_the_voice() == "claude-sonnet-5-6"
    end

    # An older version of Orac had no such setting, so the ones that a person saved there do not have it.
    test "success: with no word on the voice, it has the Claude of a new house" do
      SupervisorServer.use_for_test(%{settings: %{claude_key: "", claude_limit: 2}})
      log = capture_log(fn -> assert Model.of_the_voice() == "claude-haiku-5-5" end)
      refute log =~ "Claude for the voice"
    end

    test "invariant: a person can choose each Claude for the voice there, and no other one" do
      app = File.read!("packaging/app/app.yaml")
      assert [_line, names] = Regex.run(~r/^  voice_model: list\((.+)\)$/m, app)
      assert Enum.sort(String.split(names, "|")) == Enum.sort(Model.names_for_the_voice())
    end

    # On Docker, nobody has set anything in a new house.
    test "invariant: a new house begins there with the same limit and the same voice as on Docker" do
      app = File.read!("packaging/app/app.yaml")
      assert [_line, limit] = Regex.run(~r/^  claude_limit: ([\d.]+)$/m, app)
      assert [_line, voice] = Regex.run(~r/^  voice_model: (\w+)$/m, app)
      on_docker = {Limit.of_a_day(), Model.of_the_voice()}

      System.put_env(%{"ORAC_CLAUDE_LIMIT" => limit, "ORAC_VOICE_MODEL" => voice})
      assert {Limit.of_a_day(), Model.of_the_voice()} == on_docker
    end

    test "failure: a variable of the system does not count there" do
      SupervisorServer.use_for_test(%{settings: %{claude_key: "sk-ant-made-up"}})
      System.put_env("ORAC_CLAUDE_KEY", "sk-ant-made-up-too")

      assert Key.read() == {:ok, "sk-ant-made-up"}
    end

    # A page asks for that once, and the settings come back a moment later.
    test "success: while Home Assistant does not give the settings, it is as if there were a key" do
      SupervisorServer.use_for_test(%{settings: :broken})
      capture_log(fn -> assert Key.there?() end)
    end

    # "Claude is not set up yet" would send the person to the settings for nothing.
    test "failure: who asks Claude in that moment hears that Orac is busy" do
      SupervisorServer.use_for_test(%{settings: :broken})
      capture_log(fn -> assert Key.read() == {:error, :busy} end)
    end

    test "failure: when Home Assistant does not give the settings, the log says so" do
      SupervisorServer.use_for_test(%{settings: :broken})

      log = capture_log(fn -> assert Limit.of_a_day() == 2.0 end)
      assert log =~ "Invalid configuration data for the app"
    end
  end

  describe "a request to Claude" do
    @describetag :tmp_dir

    setup %{test: test, tmp_dir: folder} do
      start_supervised!({Spending, name: test, file: Path.join(folder, "spending.json")})
      %{claude: [url: ClaudeServer.start(), spending: test]}
    end

    test "success: it has the key of Home Assistant's page, and no keychain has to have one", %{
      claude: claude
    } do
      SupervisorServer.use_for_test(%{settings: %{claude_key: "sk-ant-made-up"}})
      assert key_of_a_request(claude) == "sk-ant-made-up"
    end

    test "success: on Docker, it has the one of the variable", %{claude: claude} do
      System.put_env("ORAC_CLAUDE_KEY", "sk-ant-made-up")
      assert key_of_a_request(claude) == "sk-ant-made-up"
    end

    test "failure: with no limit in the settings, the one of a new house stops it", %{
      claude: claude
    } do
      System.put_env("ORAC_CLAUDE_KEY", "sk-ant-made-up")
      :ok = Spending.add(claude[:spending], Prices.of_dollars(2))

      log = capture_log(fn -> assert ask(claude) == {:error, :limit} end)
      assert log =~ "the limit is US$2.0000"
      refute_received {:request, _server, _request}
    end

    # The answer comes, so Orac took the key.
    defp key_of_a_request(claude) do
      asking = Task.async(fn -> ask(claude) end)
      assert_receive {:request, server, %{headers: %{"x-api-key" => key}}}
      :ok = ClaudeServer.stream(server, ClaudeServer.says("Yes."))
      :ok = ClaudeServer.finish(server)
      assert {:ok, %{stop_reason: "end_turn"}} = Task.await(asking)
      key
    end

    defp ask(claude),
      do: Api.answer(%{system: "", tools: [], messages: []}, fn _piece -> :ok end, claude)
  end

  describe "the Claude of the voice" do
    for {name, model} <- [{"haiku", "claude-haiku-5-5"}, {"sonnet", "claude-sonnet-5-6"}] do
      test "success: a person can choose #{name}, and the page keeps its own" do
        System.put_env("ORAC_VOICE_MODEL", unquote(name))
        assert Model.of_the_voice() == unquote(model)
        assert Model.of_the_page() == "claude-opus-5-6"
      end
    end

    for empty <- [nil, ""] do
      test "success: a new house starts with Haiku, with #{inspect(empty)} for the voice" do
        System.put_env(%{"ORAC_VOICE_MODEL" => unquote(empty)})
        log = capture_log(fn -> assert Model.of_the_voice() == "claude-haiku-5-5" end)
        refute log =~ "Claude for the voice"
      end
    end

    test "failure: with another word it is Haiku, and the log says what a person can choose" do
      System.put_env("ORAC_VOICE_MODEL", "opus")

      log = capture_log(fn -> assert Model.of_the_voice() == "claude-haiku-5-5" end)
      assert log =~ ~s(one of haiku, sonnet, and not "opus". So it is haiku)
    end
  end

  # One with no price counts as the dearest one, and nothing says so. The limit of a day would then be there much too soon.
  test "invariant: each Claude that Orac asks has a price of its own" do
    of_the_voice =
      for name <- Model.names_for_the_voice() do
        System.put_env("ORAC_VOICE_MODEL", name)
        Model.of_the_voice()
      end

    cost = &Prices.of(&1, %{"input_tokens" => 1, "output_tokens" => 1})

    for model <- [Model.of_the_page(), Model.of_the_search() | of_the_voice],
        do: assert(cost.(model) < cost.("a Claude with no price"))
  end

  describe "on Docker" do
    test "success: the key and the limit are variables of the system" do
      System.put_env("ORAC_CLAUDE_KEY", "sk-ant-made-up")
      System.put_env("ORAC_CLAUDE_LIMIT", "0.50")

      assert Key.there?()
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
