defmodule Orac.Claude.Settings do
  @moduledoc """
  What a person sets for Claude: the key, how much Claude may cost in one day, and which Claude answers the voice
  (`Orac.Settings`).

  Orac reads them at each use, and keeps the key nowhere. So a key that a person types later works with no new start.
  """

  alias Orac.Settings

  @spec key() :: {:ok, String.t()} | :error
  def key, do: Settings.read("claude_key")

  @doc "As `key/0`, and `:not_known` while Home Assistant does not give the settings."
  @spec look_up_key() :: {:ok, String.t()} | :not_set | :not_known
  def look_up_key, do: Settings.look_up("claude_key")

  @spec limit() :: {:ok, String.t() | number()} | :error
  def limit, do: Settings.read("claude_limit")

  @spec voice_model() :: {:ok, String.t()} | :error
  def voice_model, do: Settings.read("voice_model")
end
