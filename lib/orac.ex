defmodule Orac do
  @moduledoc """
  The core of Orac. `Orac.House` is the way to the rooms, and `Orac.Chat` the way to a chat with Claude.
  """

  # How long a process of Orac waits for the answer of another one. The usual 5 seconds are too short on a computer that is
  # busy, eg while Home Assistant starts beside Orac. A page would go away then, and nothing is wrong.
  @patience :timer.seconds(30)

  # With the usual 5 seconds, a slow memory card can be too late with the last write.
  @time_to_end :timer.seconds(30)

  @doc "Asks another process of Orac, eg the house, and waits for its answer."
  @spec call(GenServer.server(), question :: term()) :: term()
  def call(server, question), do: GenServer.call(server, question, @patience)

  @doc "How many milliseconds a process that writes to the disk has for its end when Orac stops."
  @spec time_to_end() :: pos_integer()
  def time_to_end, do: @time_to_end
end
