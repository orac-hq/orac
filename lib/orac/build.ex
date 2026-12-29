defmodule Orac.Build do
  @moduledoc "Which Orac runs."

  @doc "Its version, eg `0.1.3`."
  @spec version() :: String.t()
  def version, do: to_string(Application.spec(:orac, :vsn))

  @doc """
  The whole hash of the commit that it was built from. It is `nil` when the build did not know it, eg because its files came
  from a zip file (config/config.exs).
  """
  @spec commit() :: String.t() | nil
  def commit, do: Application.get_env(:orac, :commit)
end
