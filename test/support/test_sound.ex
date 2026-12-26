defmodule Orac.TestSound do
  @moduledoc """
  Made-up sounds for the tests, as Home Assistant brings a sound: 16,000 samples of 16 bits in each second, and one channel.
  They are waves with a certain height, and nobody can hear a voice in them.
  """

  # The room is 60 dB below the person, and a television 10 dB.
  @room 10
  @person 10_000
  @television 3_162

  @doc "A quiet room."
  @spec quiet(seconds :: number()) :: binary()
  def quiet(seconds), do: tone(@room, seconds)

  @doc "A television that is always as loud, eg with music. A fan is like that too."
  @spec television(seconds :: number()) :: binary()
  def television(seconds), do: tone(@television, seconds)

  @doc "A television on which somebody speaks. In each pause, it is as quiet as the room."
  @spec news(seconds :: number()) :: binary()
  def news(seconds) do
    for step <- 1..round(seconds * 100), into: "" do
      tone(if(rem(step, 52) < 40, do: @television, else: @room), 0.01)
    end
  end

  @doc "A person who speaks. The voice goes up and down, and it is never quiet for long."
  @spec speech(seconds :: number()) :: binary()
  def speech(seconds) do
    for step <- 1..round(seconds * 100), into: "" do
      tone(if(rem(step, 20) < 14, do: @person, else: @person / 5), 0.01)
    end
  end

  @doc "A microphone that is not on yet."
  @spec nothing(seconds :: number()) :: binary()
  def nothing(seconds), do: tone(0, seconds)

  @doc "A knock on the table, or a door that bangs. It is 0.2 seconds long."
  @spec knock() :: binary()
  def knock, do: tone(@person, 0.05) <> tone(@person / 3, 0.05) <> tone(@person / 12, 0.1)

  @doc "The same person `times` softer, for so many seconds."
  @spec softer(times :: number(), seconds :: number()) :: binary()
  def softer(times, seconds), do: tone(@person / times, seconds)

  @doc "Two sounds of the same length at the same time."
  @spec together(binary(), binary()) :: binary()
  def together(one, two) do
    samples =
      Enum.zip(
        for(<<a::little-signed-16 <- one>>, do: a),
        for(<<b::little-signed-16 <- two>>, do: b)
      )

    for {a, b} <- samples, into: "", do: <<a + b::little-signed-16>>
  end

  @doc "How long a sound is, in seconds."
  @spec seconds(binary()) :: float()
  def seconds(sound), do: byte_size(sound) / 32_000

  @doc "The same sound in pieces of so many bytes. The last one can be shorter."
  @spec pieces(binary(), pos_integer()) :: [binary()]
  def pieces(sound, size) when byte_size(sound) <= size, do: [sound]

  def pieces(sound, size) do
    <<piece::binary-size(^size), rest::binary>> = sound
    [piece | pieces(rest, size)]
  end

  defp tone(height, seconds) do
    height = round(height)
    up_and_down = <<height::little-signed-16, -height::little-signed-16>>
    :binary.copy(up_and_down, round(seconds * 8_000))
  end
end
