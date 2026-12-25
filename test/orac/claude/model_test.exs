defmodule Orac.Claude.ModelTest do
  # The link to Claude is a setting of the whole app, and so is the Claude for the voice.
  use ExUnit.Case, async: false

  alias Orac.Chat

  @behaviour Orac.Claude

  # Stands in for the link to Claude, and tells the test which one the chat asks.
  @impl Orac.Claude
  def there?(_opts), do: true

  @impl Orac.Claude
  def answer(_request, _tell, options) do
    send(options[:test], {:asked, options[:model]})
    {:ok, %{content: [%{"type" => "text", "text" => "Yes."}], stop_reason: "end_turn"}}
  end

  setup do
    link = Application.fetch_env!(:orac, :claude)
    voice = System.get_env("ORAC_VOICE_MODEL")

    on_exit(fn ->
      Application.put_env(:orac, :claude, link)
      System.put_env(%{"ORAC_VOICE_MODEL" => voice})
    end)

    Application.put_env(:orac, :claude, {__MODULE__, test: self()})
    System.put_env("ORAC_VOICE_MODEL", "sonnet")
  end

  test "success: the choice for the voice counts there, and changes nothing for a page",
       context do
    ask({:voice, "#{context.test}"})
    assert_receive {:asked, "claude-sonnet-5-6"}

    # The link then takes the Claude of the page.
    ask("#{context.test}")
    assert_receive {:asked, nil}
  end

  # Another Claude cannot read what the first one thought.
  test "success: a new choice counts from the next conversation on", context do
    ask({:voice, "#{context.test}"})
    assert_receive {:asked, "claude-sonnet-5-6"}
    System.put_env("ORAC_VOICE_MODEL", "haiku")

    ask({:voice, "#{context.test}"})
    assert_receive {:asked, "claude-sonnet-5-6"}

    ask({:voice, "#{context.test}, the next one"})
    assert_receive {:asked, "claude-haiku-5-5"}
  end

  # Asks, and waits for the answer.
  defp ask(chat) do
    Chat.open(chat)
    :ok = Chat.say(chat, "Hello", nil)
    assert_receive {:chat, %{state: :ready, lines: [_ | _]}}
  end
end
