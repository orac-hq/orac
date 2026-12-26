defmodule Orac.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  alias Orac.HomeAssistant.{App, Codes, StandIn}
  alias OracWeb.{Closing, Endpoint, Sidebar, SigningKey}

  @impl true
  def start(_type, _args) do
    Orac.SecretFreeFormatter.install()
    Orac.CrashReports.install()
    Orac.DetailedLog.start()

    files =
      files(Application.fetch_env(:orac, :files), Application.fetch_env!(:orac, :home_assistant))

    children =
      [
        OracWeb.Telemetry,
        {Phoenix.PubSub, name: Orac.PubSub},
        Codes,
        {Orac.Files.Server, files},
        {Orac.House.OnSince, file: Path.join(data(), "on_since.json")},
        Orac.House.Supervisor,
        {Orac.Alarms.Server, file: Path.join(data(), "alarms.json")},
        {Orac.Phones.Server, file: Path.join(data(), "phones.json")},
        {Orac.Claude.Spending, file: Path.join(data(), "claude_spending.json")},
        Orac.Chat.Supervisor,
        OracWeb.AppCameras
      ] ++ doors(App.here?()) ++ voice(Application.fetch_env(:orac, :voice))

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Orac.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # A person who tries Orac has no files yet. So the made-up house has its own.
  defp files(:error, _link), do: [folder: Application.app_dir(:orac, "priv/made-up-house")]

  # The stand-in has only what the files name, so there is nothing to follow.
  defp files({:ok, folder}, {StandIn, _options}), do: [folder: folder]
  defp files({:ok, folder}, _link), do: [folder: folder, memory: Path.join(data(), "files.json")]

  # Inside Home Assistant OS, Orac's page is in the sidebar. Its own port is then open only when an administrator says so.
  defp doors(true = _an_app) do
    about = about_orac()
    :ok = App.move_in(data())

    [
      {Endpoint, [server: about.port != nil, url: [port: about.port]] ++ key()},
      {Sidebar, [url: [path: about.path], http: [port: about.sidebar_port]] ++ key()},
      {Closing, [Endpoint, Sidebar]}
    ]
  end

  defp doors(false), do: [{Endpoint, key()}, {Closing, [Endpoint]}]

  # Only a real Home Assistant brings what somebody says, and keeps the sound of the answers.
  defp voice({:ok, options}) do
    measures? = Orac.Settings.on?("measure_voice")

    [
      {Orac.Voice.SpeechToText,
       file: Path.join(data(), "speech_to_text.json"), measures?: measures?},
      {Orac.Voice.Door, [measures?: measures?] ++ options},
      {Orac.Voice.OldSounds, file: Path.join(data(), "voice_days")}
    ]
  end

  defp voice(:error), do: []

  defp key, do: [secret_key_base: SigningKey.read!(data())]
  defp data, do: Application.fetch_env!(:orac, :data)

  # Without the Supervisor there is no page to open, so Orac ends with its words, and the Supervisor starts it again.
  defp about_orac do
    case App.about() do
      {:ok, about} ->
        about

      {:error, reason} ->
        raise "Home Assistant does not say how Orac's page is called: #{inspect(reason)}"
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    Endpoint.config_change(changed, removed)
    :ok
  end
end
