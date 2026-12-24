defmodule Orac.Claude.Settings do
  @moduledoc """
  What a person sets for Claude: the key, and how much Claude may cost in one day.

  Inside Home Assistant OS, both are on the page `Configuration` of the app, as `claude_key` and `claude_limit`. Everywhere
  else, they are the variables `ORAC_CLAUDE_KEY` and `ORAC_CLAUDE_LIMIT`, eg in `compose.yaml`.

  Orac reads them at each use, and keeps the key nowhere. So a key that a person types later works with no new start.
  """

  require Logger

  alias Orac.HomeAssistant.App

  @spec key() :: {:ok, String.t()} | :error
  def key, do: read("claude_key")

  @spec limit() :: {:ok, String.t() | number()} | :error
  def limit, do: read("claude_limit")

  defp read(name) do
    case if(App.here?(), do: from_home_assistant(name), else: from_system(name)) do
      # An empty field, or an empty line in compose.yaml.
      {:ok, ""} -> :error
      found_or_not -> found_or_not
    end
  end

  defp from_home_assistant(name) do
    case App.settings() do
      {:ok, settings} ->
        Map.fetch(settings, name)

      {:error, reason} ->
        Logger.warning("Home Assistant does not give Orac its settings: #{inspect(reason)}")
        :error
    end
  end

  defp from_system(name), do: System.fetch_env("ORAC_" <> String.upcase(name))
end
