defmodule OracWeb.SettingsTest do
  # Some settings come from variables of the whole system.
  use ExUnit.Case, async: false

  import Orac.TestVariables

  # A person can have one of these in their own shell, eg for a try with a real house.
  @variables ~r/(?:get|fetch)_env!?\("(\w+)"/
             |> Regex.scan(File.read!("config/runtime.exs"), capture: :all_but_first)
             |> Map.new(fn [name] -> {name, nil} end)

  # A person at home can run the app with the settings for development, so they have to be as safe as the others. No other
  # test sees them.
  for env <- [:dev, :test, :prod], door <- [OracWeb.Endpoint, OracWeb.Sidebar] do
    test "invariant: the settings of #{inspect(door)} for #{env} open no way in from outside" do
      settings = settings(unquote(env))[unquote(door)]

      # The repo is public, so a key in it is no key.
      refute settings[:secret_key_base]
      # Its page runs commands on the computer of the app.
      refute settings[:debug_errors]
      # This sends the log to every open page.
      refute settings[:live_reload][:web_console_logger]
    end
  end

  for {address, url, api} <- [
        {"http://homeassistant.local:8123", "ws://homeassistant.local:8123/api/websocket",
         "http://homeassistant.local:8123/api"},
        {"http://homeassistant.local:8123/", "ws://homeassistant.local:8123/api/websocket",
         "http://homeassistant.local:8123/api"},
        {"https://house.example.org", "wss://house.example.org/api/websocket",
         "https://house.example.org/api"}
      ] do
    test "success: with #{address}, Orac signs in there and talks to its API" do
      settings = settings(:prod, %{"HOME_ASSISTANT" => unquote(address)})

      assert settings[:sign_in] == String.trim_trailing(unquote(address), "/")

      assert settings[:home_assistant] ==
               {Orac.HomeAssistant.Link, url: unquote(url), api: unquote(api)}

      assert settings[:voice] == [from: URI.parse(unquote(address)).host]
      assert settings[OracWeb.Endpoint][:server]
    end
  end

  for address <- ["homeassistant.local:8123", "ws://homeassistant.local/api/websocket", ""] do
    test "failure: #{inspect(address)} is no address of Home Assistant, and Orac says so" do
      assert_raise RuntimeError, ~r"like http://homeassistant.local:8123", fn ->
        settings(:prod, %{"HOME_ASSISTANT" => unquote(address)})
      end
    end
  end

  test "success: as an app of Home Assistant, Orac needs no address and no sign-in" do
    settings = settings(:prod, %{"SUPERVISOR_TOKEN" => "a-token"})

    assert {Orac.HomeAssistant.Link, options} = settings[:home_assistant]
    assert options[:url] == "ws://supervisor/core/websocket"
    assert options[:api] == "http://supervisor/core/api"
    # The one address from which Home Assistant itself comes there.
    assert settings[:voice] == [from: "172.30.32.1"]
    refute settings[:sign_in]
    # The app asks Home Assistant whether its own port is open.
    refute settings[OracWeb.Endpoint][:server]
  end

  test "success: the files of the house are where ORAC_CONFIG says, also with no Home Assistant" do
    settings = settings(:prod, %{"ORAC_CONFIG" => "/some/place"})

    assert settings[:files] == "/some/place"
    assert settings[:home_assistant] == {Orac.HomeAssistant.StandIn, []}
  end

  test "success: ORAC_CONFIG can start with the sign for a person's own folder" do
    settings = settings(:prod, %{"ORAC_CONFIG" => "~/my-house"})

    assert settings[:files] == Path.join(System.user_home!(), "my-house")
  end

  test "success: with a real Home Assistant, the files are in the folder of Orac's own data" do
    settings =
      settings(:prod, %{
        "ORAC_DATA" => "/some/data",
        "HOME_ASSISTANT" => "http://homeassistant.local"
      })

    assert settings[:data] == "/some/data"
    assert settings[:files] == "/some/data/config"
  end

  test "success: with nothing set, Orac runs the made-up house and reads no files of a person" do
    settings = settings(:prod)

    assert settings[:home_assistant] == {Orac.HomeAssistant.StandIn, []}
    refute Keyword.has_key?(settings, :files)
    # So it opens no port for a voice.
    refute Keyword.has_key?(settings, :voice)
  end

  test "success: the build says which commit Orac is made from, and with no build Orac knows none" do
    assert settings(:prod, %{"ORAC_COMMIT" => "0123abc"})[:commit] == "0123abc"
    refute settings(:prod, %{"ORAC_COMMIT" => nil})[:commit]
  end

  # The settings with these variables, and with no other one.
  defp settings(env, variables \\ %{}) do
    @variables |> Map.merge(variables) |> set_variables()

    ["config/config.exs", "config/runtime.exs"]
    |> Enum.map(&Config.Reader.read!(&1, env: env))
    |> Enum.reduce(&Config.Reader.merge(&2, &1))
    |> Keyword.fetch!(:orac)
  end
end
