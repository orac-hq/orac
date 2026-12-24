defmodule Orac.Harmony do
  @moduledoc "What every Harmony Hub calls the same."

  @doc "The activity that a hub runs while its room is off."
  @spec power_off() :: String.t()
  def power_off, do: "PowerOff"
end
