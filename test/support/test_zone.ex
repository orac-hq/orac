defmodule Orac.TestZone do
  @moduledoc "Orac in a house with another time zone."

  @doc """
  What this code writes there. Erlang reads the time zone when it starts, so the code runs in an Elixir of its own. It has all modules of
  Orac, and no part of it has started.
  """
  def writes(zone, code) do
    ebin = Application.app_dir(:orac, "ebin")
    {text, 0} = System.cmd("elixir", ["-pa", ebin, "-e", code], env: [{"TZ", zone}])
    text
  end
end
