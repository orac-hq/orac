defmodule Orac.Claude.Limit do
  @moduledoc """
  How much Claude may cost in one day, for the whole house, in US dollars.

  It is in the settings of Orac (`Orac.Claude.Settings`), because the key belongs to one person, and everybody at home
  uses it. With 0, Claude is off.

  A value that is no number does not count. Then the limit of a new house holds, and the log says so.
  """

  require Logger

  alias Orac.Claude.Settings

  # What each new house starts with.
  @new_house 2.0

  @spec of_a_day() :: float()
  def of_a_day do
    case Settings.limit() do
      {:ok, limit} -> dollars(limit)
      :error -> @new_house
    end
  end

  defp dollars(number) when is_number(number) and number >= 0, do: number / 1

  defp dollars(text) when is_binary(text) do
    case Float.parse(text) do
      {number, ""} when number >= 0 -> number
      _another_text -> no_limit(text)
    end
  end

  defp dollars(other), do: no_limit(other)

  defp no_limit(value) do
    Logger.warning(
      "The limit for Claude is a number of US dollars for one day, eg 2 or 0.50, and not #{inspect(value)}. " <>
        "So it is #{@new_house}"
    )

    @new_house
  end
end
