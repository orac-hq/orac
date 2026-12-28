defmodule Orac.Application do
  @moduledoc """
  Starts Orac, and says in which order.

  The log comes before everything else. From then on, it hides each secret, and what a process had in its hands when it
  crashed (`Orac.SecretFreeFormatter`, `Orac.CrashReports`).

  Then each process starts after those that it needs:

  1. `Phoenix.PubSub`, through which the processes tell each other what has changed, and `Orac.HomeAssistant.Codes`, which
     counts the tries to sign in there.
  2. What Orac knows from its disk: the files of the house (`Orac.Files.Server`), and since when each thing is on
     (`Orac.House.Since`).
  3. The house with its link to Home Assistant (`Orac.House.Supervisor`). It asks both of them when it starts.
  4. The alarms (`Orac.Alarms.Server`). One can be due at this moment, and it rings through that link.
  5. The trusted phones, what Claude has cost today, the chats, and the pictures of the cameras.
  6. The doors to the pages (`OracWeb.Doors`). So the first page that opens finds everything.
  7. The voice (`Orac.Voice.Door`), but only with a real Home Assistant, because nobody else brings what a person says.

  A process that fails starts again alone, and the others go on. When Orac stops, the last one ends first. So no voice and no
  page is there any more while the others write down what they have (`Orac.time_to_end/0`).

  `config/runtime.exs` says what a person can set. With no Home Assistant, a stand-in plays the devices, and nothing real
  moves. With no files either, the house is the made-up one in `priv/made-up-house`.
  """

  use Application

  alias Orac.HomeAssistant
  alias Orac.HomeAssistant.{App, Codes}
  alias OracWeb.{Closing, Endpoint, Sidebar, SigningKey}

  @impl true
  def start(_type, _args) do
    Orac.SecretFreeFormatter.install()
    Orac.CrashReports.install()
    Orac.DetailedLog.start()

    files = files(Application.fetch_env(:orac, :files), HomeAssistant.made_up?())

    children =
      [
        {Phoenix.PubSub, name: Orac.PubSub},
        Codes,
        {Orac.Files.Server, files},
        {Orac.House.Since, file: Path.join(data(), "on_since.json")},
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
  defp files(:error, _made_up?), do: [folder: Application.app_dir(:orac, "priv/made-up-house")]

  # The stand-in has only what the files name, so there is nothing to follow.
  defp files({:ok, folder}, true = _made_up), do: [folder: folder]
  defp files({:ok, folder}, false), do: [folder: folder, memory: Path.join(data(), "files.json")]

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
