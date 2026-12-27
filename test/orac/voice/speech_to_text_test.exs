defmodule Orac.Voice.SpeechToTextTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Orac.HouseCase, only: [log_from: 2]

  alias Orac.Voice.SpeechToText

  # As Home Assistant 2026.12 gives them.
  @orac %{
    "entity_id" => "stt.orac",
    "platform" => "wyoming",
    "original_name" => "Orac",
    "config_entry_id" => "its card"
  }
  @whisper %{"entity_id" => "stt.faster_whisper", "platform" => "wyoming"}
  @cloud %{"entity_id" => "stt.a_cloud", "platform" => "cloud"}

  @whispers {:ok, {"stt.faster_whisper", "en"}}
  @clouds {:ok, {"stt.a_cloud", "en"}}

  @moduletag :tmp_dir

  setup %{tmp_dir: folder} do
    home = %{
      entries: [@orac, @whisper, @cloud],
      loaded: ["stt.orac", "stt.faster_whisper", "stt.a_cloud"],
      cards: [%{"entry_id" => "its card", "state" => "loaded"}],
      loads: {:ok, nil}
    }

    home = Map.put(home, :assistants, [assistant("stt.faster_whisper")])
    home = start_supervised!({Agent, fn -> home end}, id: :home)
    clock = start_supervised!({Agent, fn -> 0 end}, id: :clock)
    %{home: home, clock: clock, kept: Path.join(folder, "speech_to_text.json")}
  end

  test "success: a person chooses Orac, and the one of before finds the words", context do
    log_from(SpeechToText, :info)

    log =
      capture_log(fn ->
        server = start(context)
        assert SpeechToText.languages(server) == ["en"]

        for before <- ["stt.a_cloud", "stt.faster_whisper"] do
          choose(context, server, [before, "stt.orac"])
          assert SpeechToText.find(server, "en") == {:ok, {before, "en"}}
        end

        # Another look sees nothing new.
        look(server)
        assert SpeechToText.find(server, "en") == @whispers
      end)

    assert ["goes to stt.a_cloud, which", "goes to stt.faster_whisper, which"] ==
             ~r/goes to stt\.\w+, which/ |> Regex.scan(log) |> List.flatten()
  end

  # Home Assistant is slow when it starts, and it waits only some seconds to hear what Orac is.
  @tag :capture_log
  test "success: Orac answers while it waits for Home Assistant", context do
    server = start(context, begin: later())
    assert_receive {:begin, look}
    assert SpeechToText.languages(server) == []
    look.()
    assert SpeechToText.languages(server) == ["en"]
  end

  # It was asked before the person changed something, and its answer comes after that.
  @tag :capture_log
  test "invariant: an old answer of Home Assistant does not count", context do
    become(context, assistants: [assistant("stt.a_cloud")])
    server = start(context, begin: later())
    assert_receive {:begin, first}
    first.()

    for entity <- ["stt.faster_whisper", "stt.orac"] do
      send(server, {:assistants, [{"updated", assistant(entity)}]})
      first.()
    end

    assert SpeechToText.find(server, "en") == @whispers
  end

  # Orac and Home Assistant start at the same moment, eg after a power cut.
  @tag :capture_log
  test "success: after a new start, it is still known while Home Assistant does not have it yet",
       context do
    context |> start() |> then(&choose(context, &1, ["stt.a_cloud", "stt.orac"]))

    for early <- [:down, [loaded: []]] do
      become(context, early)
      server = start(context)
      assert {early, SpeechToText.languages(server)} == {early, ["en"]}
      assert {early, SpeechToText.find(server, "en")} == {early, @clouds}
      become(context, assistants: [assistant("stt.orac")])
    end
  end

  # Home Assistant loads one thing after the other, and tells of each. It asks what Orac can hear only when it loads Orac's card.
  @tag :capture_log
  test "success: somebody adds Whisper, and Orac looks again a moment later, and lets Home Assistant load its card, all once",
       context do
    become(context, entries: [@orac], loaded: [])
    server = start(context)
    become(context, entries: [@orac, @whisper], loaded: ["stt.faster_whisper"])
    for _ <- 1..3, do: send(server, {:assistants, []})
    assert SpeechToText.languages(server) == []
    look(server)
    assert SpeechToText.languages(server) == ["en"]
    assert_received {:loads, "its card"}

    # It did not help, eg because that card is of an older Orac.
    send(server, {:assistants, []})
    assert SpeechToText.languages(server) == ["en"]
    look(server)
    refute_received {:loads, _card}
  end

  # It also asks only then who says when a command is over. A person changes that with a setting, and then Orac starts again.
  @tag :capture_log
  test "success: after each change of the setting, Home Assistant loads the card once", context do
    for {measures?, cards} <- [
          {false, []},
          {true, ["its card"]},
          {true, []},
          {false, ["its card"]}
        ] do
      server = start(context, measures?: measures?)
      assert SpeechToText.languages(server) == ["en"]
      assert {measures?, loads()} == {measures?, cards}
    end
  end

  test "failure: when Home Assistant does not load the card, the log says what a person can do",
       context do
    become(context, loaded: ["stt.faster_whisper"])
    says = "Load the card Orac again there, under Wyoming Protocol. Orac itself is not signed in"

    # When Home Assistant starts, it loads each card anyway.
    for {answer, says?} <- [{{:error, "Unauthorized"}, true}, {{:error, :down}, false}] do
      become(context, loads: answer)
      {_server, log} = with_log(fn -> context |> start() |> tap(&SpeechToText.languages/1) end)
      assert_received {:loads, "its card"}
      assert {answer, log =~ says} == {answer, says?}
      assert log =~ "Load the card" == says?
    end
  end

  # Without this, nothing says why Orac hears nobody.
  test "failure: when Home Assistant does not say what it has, the log says why", context do
    for {trouble, why} <- [
          {{:error, "Unauthorized"}, "Orac itself is not signed in as an administrator"},
          {{:ok, %{}}, "Its answer has none of what Orac needs."}
        ] do
      become(context, trouble: trouble)
      {server, log} = with_log(fn -> start(context) end)
      assert SpeechToText.languages(server) == []
      assert log =~ "Orac cannot see which speech-to-text Home Assistant has. " <> why
    end
  end

  # It is away at each start of its own, and it tells of itself when it is back.
  test "success: while Home Assistant does not answer, the log says nothing of it", context do
    become(context, :down)
    {_server, log} = with_log(fn -> context |> start() |> tap(&SpeechToText.languages/1) end)
    refute log =~ "Orac cannot see"
  end

  test "failure: a file that nobody can read counts as none, and the log says so", context do
    become(context, :down)

    for text <- ["{", "null"] do
      File.write!(context.kept, text)
      {server, log} = with_log(fn -> start(context) end)
      assert SpeechToText.languages(server) == []
      assert log =~ "Orac cannot read the voice assistants and their speech-to-text"
      assert File.read!(context.kept <> ".old") == text
    end
  end

  test "failure: a disk that takes nothing changes nothing until the next start", context do
    File.mkdir_p!(context.kept <> ".new")

    log =
      capture_log(fn ->
        server = start(context)
        choose(context, server, ["stt.a_cloud", "stt.orac"])
        assert SpeechToText.find(server, "en") == @clouds
      end)

    assert log =~ "Orac cannot write down which speech-to-text the voice assistants had."
  end

  @tag :capture_log
  test "success: for half a minute after a question, somebody can answer it", context do
    server = start(context)
    refute SpeechToText.answer?(server)
    SpeechToText.asked(server)
    assert SpeechToText.answer?(server)
    pass(context, 29_999)
    assert SpeechToText.answer?(server)
    pass(context, 1)
    refute SpeechToText.answer?(server)
  end

  @tag :capture_log
  test "success: it knows how long each one took for the last words, until one finds none",
       context do
    server = start(context)

    for time <- [nil, 180, 2_400, nil] do
      SpeechToText.took(server, "stt.a_cloud", time)
      assert SpeechToText.takes(server, "stt.a_cloud") == time
      assert SpeechToText.takes(server, "stt.faster_whisper") == nil
    end
  end

  # Home Assistant has all changes at once, and tells of each one.
  defp choose(context, server, entities) do
    become(context, assistants: [assistant(List.last(entities))])
    for entity <- entities, do: send(server, {:assistants, [{"updated", assistant(entity)}]})
    # It answers after it has taken them.
    SpeechToText.languages(server)
  end

  # What Orac has seen comes back to it as a message. The second answer comes after that.
  defp look(server) do
    assert_received {:timer, :look, 2_000}
    refute_received {:timer, _message, _time}
    send(server, :look)
    for _ <- 1..2, do: SpeechToText.languages(server)
  end

  # Each card that Home Assistant had to load again since the last look.
  defp loads do
    receive do
      {:loads, card} -> [card | loads()]
    after
      0 -> []
    end
  end

  defp assistant(entity) do
    %{"id" => "den", "language" => "en", "stt_engine" => entity, "stt_language" => "en"}
  end

  defp become(context, :down), do: Agent.update(context.home, &Map.put(&1, :down?, true))

  defp become(context, changes),
    do: Agent.update(context.home, &(&1 |> Map.delete(:down?) |> Map.merge(Map.new(changes))))

  defp pass(context, time), do: Agent.update(context.clock, &(&1 + time))

  # Each call is a new start of Orac. What it asks Home Assistant is there at once, unless a test wants it later.
  defp start(%{home: home, clock: clock, kept: kept}, more \\ []) do
    test = self()

    ask = fn
      "call_service", %{service: "reload_config_entry", service_data: %{entry_id: card}} ->
        send(test, {:loads, card})
        Agent.get(home, & &1.loads)

      type, %{} ->
        home |> Agent.get(& &1) |> says(type)
    end

    times = [now: fn -> Agent.get(clock, & &1) end, clock: &send(test, {:timer, &1, &2})]
    options = [file: kept, name: nil, ask: ask, follow: fn -> :ok end, begin: & &1.()]
    options = Keyword.merge(options ++ times, more)
    start_supervised!({SpeechToText, options}, id: make_ref())
  end

  # The test gets the function, and runs it when it wants.
  defp later do
    test = self()
    &send(test, {:begin, &1})
  end

  defp says(%{down?: true}, _type), do: {:error, :down}
  defp says(%{trouble: trouble}, "stt/engine/list"), do: trouble
  defp says(home, "config_entries/get"), do: {:ok, home.cards}
  defp says(home, "config/entity_registry/list"), do: {:ok, home.entries}

  defp says(home, "stt/engine/list") do
    providers = for one <- home.loaded, do: %{"engine_id" => one, "supported_languages" => ["en"]}
    {:ok, %{"providers" => providers}}
  end

  defp says(home, "assist_pipeline/pipeline/list"),
    do: {:ok, %{"pipelines" => home.assistants, "preferred_pipeline" => "den"}}
end
