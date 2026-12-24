defmodule Orac.House.Playing do
  @moduledoc """
  What a TV, a player or a speaker says that it plays.

  - `title`: the film, the episode, the song or the video, eg `"Chapter One"`.
  - `series`: the series that the episode is from.
  - `artist`: who made the song.
  - `channel`: the channel of a radio or of a TV.
  - `app`: the app in front, eg `"Films"`. It can be open and play nothing.
  - `paused?`: whether a person has paused it.

  Each word is `nil` when the device does not say it. Many apps say only a part of it.

  Strangers write these words, eg the title of a video. So they are for a person to read, and nothing may act on them.
  """

  alias Orac.HomeAssistant

  defstruct [:title, :series, :artist, :channel, :app, paused?: false]

  @type t :: %__MODULE__{
          title: String.t() | nil,
          series: String.t() | nil,
          artist: String.t() | nil,
          channel: String.t() | nil,
          app: String.t() | nil,
          paused?: boolean()
        }

  # The attribute of a `media_player` that has each one.
  @attributes [
    title: "media_title",
    series: "media_series_title",
    artist: "media_artist",
    channel: "media_channel",
    app: "app_name"
  ]

  # A longer one is no title that a person reads.
  @longest 200

  @doc "What the report of a `media_player` says of it, or `nil` when it says nothing."
  @spec read(HomeAssistant.report()) :: t() | nil
  def read(%{state: state, attributes: attributes}) do
    case for({what, name} <- @attributes, words = words(attributes[name]), do: {what, words}) do
      [] -> nil
      said -> struct!(%__MODULE__{paused?: state == "paused"}, said)
    end
  end

  # One line, also when somebody has put more into it.
  defp words("" <> text) do
    case text |> String.slice(0, @longest) |> String.split() |> Enum.join(" ") do
      "" -> nil
      words -> words
    end
  end

  defp words(_nobody_says_it), do: nil
end
