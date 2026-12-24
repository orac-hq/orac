defmodule Orac.Chat.Supervisor do
  @moduledoc """
  Runs the chats with Claude: their names, their requests to Claude, and one process for each chat.

  A chat that fails does not start again. What was said in it is gone, and the next message begins a new one.
  """

  use Supervisor

  # A tab has one chat, and so has a conversation of the voice. The house has few of both. The limit is for a page that goes
  # wrong.
  @most_chats 100

  @spec start_link(keyword()) :: Supervisor.on_start()
  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    Supervisor.init(
      [
        {Registry, keys: :unique, name: Orac.Chat.Registry},
        {Task.Supervisor, name: Orac.Chat.Requests},
        {DynamicSupervisor, name: Orac.Chat.Chats, max_children: @most_chats}
      ],
      strategy: :one_for_all
    )
  end
end
