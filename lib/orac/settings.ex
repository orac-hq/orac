defmodule Orac.Settings do
  @moduledoc """
  What a person sets for Orac.

  Inside Home Assistant OS, each setting is on the page `Configuration` of the app, eg as `claude_key`. Everywhere else, it
  is a variable of the system with the same name, eg `ORAC_CLAUDE_KEY` in `compose.yaml`.
  """

  require Logger

  alias Orac.HomeAssistant.App

  @doc "The value of a setting now. With an empty one, it is as if nobody had set it."
  @spec read(String.t()) :: {:ok, String.t() | number() | boolean()} | :error
  def read(name) do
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
