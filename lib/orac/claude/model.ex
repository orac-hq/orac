defmodule Orac.Claude.Model do
  @moduledoc """
  Which Claude answers: one for the page of the chat, one for the voice, and one that searches the web for both.

  A command to the voice is short, and a person waits for its end. So the voice has a smaller Claude, and its owner can choose
  another one in the settings of Orac (`Orac.Claude.Settings`). A new choice counts from the next conversation on. One that
  has begun stays with its Claude, because no other one can read what that one thought.
  """

  require Logger

  alias Orac.Claude.Settings

  # Each of them has its price in `Orac.Claude.Prices`.
  @opus "claude-opus-5-6"
  @sonnet "claude-sonnet-5-6"
  @haiku "claude-haiku-5-5"

  @page @opus

  # It is as fast as the one of the page, it names its sources, and it costs half as much. The smallest one is slower at this, and
  # it often names no source.
  @search @sonnet

  # The page of the app in Home Assistant offers the same names (packaging/app/app.yaml).
  @voice %{"haiku" => @haiku, "sonnet" => @sonnet}

  # What each new house starts with.
  @new_house "haiku"

  # The API has no second Claude for the smallest one.
  @with_a_second [@opus, @sonnet]

  @spec of_the_page() :: String.t()
  def of_the_page, do: @page

  @spec of_the_search() :: String.t()
  def of_the_search, do: @search

  @spec of_the_voice() :: String.t()
  def of_the_voice do
    case Settings.voice_model() do
      {:ok, name} when is_map_key(@voice, name) -> @voice[name]
      {:ok, another_name} -> not_there(another_name)
      :error -> @voice[@new_house]
    end
  end

  defp not_there(name) do
    names = Enum.join(names_for_the_voice(), ", ")

    Logger.warning(
      "Claude for the voice is one of #{names}, and not #{inspect(name)}. So it is #{@new_house}"
    )

    @voice[@new_house]
  end

  @doc """
  Whether another Claude can answer when this one has to decline a message.

  The safety checks of Anthropic sometimes stop an answer to a harmless question, eg one about a poison under the sink. The
  API itself then asks the second Claude in the same request.
  """
  @spec second?(String.t()) :: boolean()
  def second?(model), do: model in @with_a_second

  @doc "The names that a person can choose for the voice."
  @spec names_for_the_voice() :: [String.t()]
  def names_for_the_voice, do: Map.keys(@voice)
end
