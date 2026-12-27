defmodule Orac.TestVariables do
  @moduledoc "Variables of the system for one test. They count for the whole app, so such a test runs alone."

  @doc "Sets these, and takes away each one that has `nil`. At the end of the test, all of them are as they were before."
  @spec set_variables(%{String.t() => String.t() | nil}) :: :ok
  def set_variables(variables) do
    before = Map.new(variables, fn {name, _value} -> {name, System.get_env(name)} end)
    ExUnit.Callbacks.on_exit(fn -> System.put_env(before) end)
    System.put_env(variables)
  end
end
