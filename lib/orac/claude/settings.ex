defmodule Orac.Claude.Settings do
  @moduledoc """
  What a person sets for Claude: the key, and how much Claude may cost in one day (`Orac.Settings`).

  Orac reads them at each use, and keeps the key nowhere. So a key that a person types later works with no new start.
  """

  alias Orac.Settings

  @spec key() :: {:ok, String.t()} | :error
  def key, do: Settings.read("claude_key")

  @spec limit() :: {:ok, String.t() | number()} | :error
  def limit, do: Settings.read("claude_limit")
end
