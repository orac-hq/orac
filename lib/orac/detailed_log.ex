defmodule Orac.DetailedLog do
  @moduledoc """
  A log that also has each push of a person and each command to Home Assistant, for a search after a fault.

  A person turns it on with the setting `detailed_log` (`Orac.Settings`), and it counts from the next start of Orac. What a
  person types for a television, writes to Claude or says to a voice assistant is not in it either.
  `Orac.House.TypedText`, and the list `:filter_parameters` in config/config.exs, keep that out of each line.
  """

  alias Orac.Settings

  @doc "Starts the detailed log when a person wants it. Without that, the log stays as it is."
  @spec start() :: :ok
  def start, do: if(Settings.on?("detailed_log"), do: Logger.configure(level: :debug), else: :ok)
end
