defmodule Orac.Voice.Events do
  @moduledoc """
  What Home Assistant and Orac say to each other over a connection for the voice (`Orac.Voice.Connection`), as events of
  `Orac.Wyoming`.

  `read/1` says what Home Assistant wants with an event. Each other function gives an event that goes back.

  The names of these events and of their fields stand only here. So the connection knows only wishes and answers. Take care
  with `info/2`: Home Assistant asks for it only when it loads the card of Orac (`Orac.Voice.SpeechToText`), and it goes by
  that answer until it loads the card again. With no language there, it never brings a sound, and `hears_end?` says which of
  the two ends a command.
  """

  alias Orac.{Voice, Wyoming}
  alias Orac.Voice.Choice

  @typedoc """
  What Home Assistant wants.

  - `:what_are_you`: to know what Orac is and what it can do (`info/2`).
  - `{:back, event}`: this event, and nothing else.
  - `{:sentence, sentence}`: what the person gets for it.
  - `{:command, language}`: the words of a command. Its sound comes next, in pieces, until Orac says which words were in it.
  - `{:sound, sound}`: that Orac hears the next piece.
  - `:sound_ends`: the words now, because no more of the sound comes.
  - `:unknown`: something that Orac does not know, or a sound in a form that it does not take. Each service leaves that out.
  """
  @type wish ::
          :what_are_you
          | {:back, Wyoming.event()}
          | {:sentence, Voice.sentence()}
          | {:command, language :: String.t()}
          | {:sound, binary()}
          | :sound_ends
          | :unknown

  @doc "What Home Assistant wants with this event."
  @spec read(Wyoming.event()) :: wish()
  def read({"describe", _nothing}), do: :what_are_you
  def read({"ping", data}), do: {:back, {"pong", Map.take(data, ["text"])}}

  def read({"transcript", %{"text" => "" <> text} = data}) do
    context = data["context"] || %{}

    sentence = %{
      text: text,
      conversation: context["conversation_id"],
      satellite: context["satellite_id"],
      device: context["device_id"]
    }

    {:sentence, sentence}
  end

  def read({"transcribe", data}), do: {:command, data["language"] || "en"}

  # Home Assistant brings each sound like this.
  def read({"audio-chunk", %{"rate" => 16_000, "width" => 2, "channels" => 1}, sound}),
    do: {:sound, sound}

  def read({"audio-stop", _nothing}), do: :sound_ends
  def read(_another_one), do: :unknown

  @doc """
  What Orac is: a service that does what a text says, and one that hears in these languages. With none, nobody in this home finds
  the words, and so Orac does not say that it hears.

  `hears_end?` says whether Orac hears by itself when a command is over. Else Home Assistant has to find that out.
  """
  @spec info(languages :: [String.t()], hears_end? :: boolean()) :: Wyoming.event()
  def info(languages, hears_end?),
    do: {"info", Map.put(hears(languages, hears_end?), :handle, [handles()])}

  # With no languages, Home Assistant takes each one.
  defp handles, do: Map.merge(orac(), %{models: [model([])], supports_home_control: true})

  defp hears([], _hears_end?), do: %{}

  # Home Assistant does nothing to the sound.
  defp hears(languages, hears_end?) do
    ear = %{
      models: [model(languages)],
      requires_external_vad: not hears_end?,
      prefers_auto_gain_enabled: false,
      prefers_noise_reduction_enabled: false
    }

    %{asr: [Map.merge(orac(), ear)]}
  end

  defp model(languages), do: Map.put(orac(), :languages, languages)

  # Home Assistant wants each of these fields, for each service and for its one model.
  defp orac do
    %{
      name: Choice.name(),
      description: "One remote control for the whole house",
      attribution: %{name: "Orac", url: "https://github.com/orac-hq/orac"},
      installed: true,
      version: to_string(Application.spec(:orac, :vsn))
    }
  end

  @doc "The words of a command."
  @spec words(String.t()) :: Wyoming.event()
  def words(text), do: {"transcript", %{text: text}}

  @doc "Nobody found the words of a command. The log of Home Assistant says why."
  @spec not_heard(why :: String.t()) :: Wyoming.event()
  def not_heard(why), do: {"error", %{text: why, code: "not-heard"}}

  @doc "What the person hears. After a question, the voice device listens again, with no wake word."
  @spec answer(Voice.answer()) :: Wyoming.event()
  def answer({:says, text}), do: {"handled", %{text: text}}
  def answer({:asks, text}), do: {"handled", %{text: text, continue_conversation: true}}

  # Home Assistant also says this text.
  def answer({:trouble, text}), do: {"not-handled", %{text: text}}
end
