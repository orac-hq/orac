defmodule Orac.Settings do
  @moduledoc """
  What a person sets for Orac.

  Inside Home Assistant OS, each setting is on the page `Configuration` of the app, eg as `claude_key`. Everywhere else, it
  is a variable of the system with the same name, eg `ORAC_CLAUDE_KEY` in `compose.yaml`.
  """

  require Logger

  alias Orac.HomeAssistant.App

  @type value :: String.t() | number() | boolean()

  @doc "The value of a setting now. With an empty one, it is as if nobody had set it."
  @spec read(String.t()) :: {:ok, value()} | :error
  def read(name) do
    with nothing when nothing in [:not_set, :not_known] <- look_up(name), do: :error
  end

  @doc "Whether a person has turned on a setting that is on or off, eg `detailed_log`. When nobody has set it, it is off."
  @spec on?(String.t()) :: boolean()
  def on?(name) do
    case read(name) do
      {:ok, on} when on in [true, "true"] ->
        true

      {:ok, off} when off in [false, "false"] ->
        false

      {:ok, other} ->
        Logger.warning("The setting #{name} is `true` or `false`, not #{inspect(other)}")
        false

      :error ->
        false
    end
  end

  @doc """
  As `read/1`, for a setting where the value of a new house could do harm in place of the one that a person has set. It says
  `:not_known` while Home Assistant does not give the settings.
  """
  @spec look_up(String.t()) :: {:ok, value()} | :not_set | :not_known
  def look_up(name) do
    case if(App.here?(), do: from_home_assistant(name), else: from_system(name)) do
      # An empty field, or an empty line in compose.yaml.
      {:ok, ""} -> :not_set
      :error -> :not_set
      found_or_not_known -> found_or_not_known
    end
  end

  defp from_home_assistant(name) do
    case App.settings() do
      {:ok, settings} ->
        Map.fetch(settings, name)

      {:error, reason} ->
        Logger.warning("Home Assistant does not give Orac its settings: #{inspect(reason)}")
        :not_known
    end
  end

  defp from_system(name), do: System.fetch_env("ORAC_" <> String.upcase(name))
end
