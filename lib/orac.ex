defmodule Orac do
  @moduledoc """
  Orac is one remote control for the whole house. Home Assistant knows the devices and switches them. Orac has the rooms, the
  tiles and the keys. A person pushes one, or says in their own words what they want, and Orac tells Home Assistant what to
  switch.

  `Orac.House` is the way to the rooms. Each push goes through it, whoever makes it: a page, the native app, Siri or Claude.
  `Orac.Chat` is the way to a chat with Claude. `Orac.Application` starts all of it.

  The functions here are for the processes of Orac: how long one waits for another, and how long it has to end.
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
