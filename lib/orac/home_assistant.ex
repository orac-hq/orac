defmodule Orac.HomeAssistant do
  @moduledoc """
  The link to Home Assistant, as `Orac.House.Server` sees it.

  A link takes one action at a time and does not wait for its result. It tells its owner what it
  hears, as `{:home_assistant, event}`:

  - `{:state, entity, report}`: the state of an entity. The link gives each one before `:up`, and
    then after each change.
  - `{:missing, entity}`: Home Assistant does not have this entity, or not yet, or no more.
  - `:up`: Home Assistant answers, and the owner has heard every state.
  - `:down`: Home Assistant does not answer. The link tries again by itself.
  - `{:done, action}`: Home Assistant is done with the action, and it has no error.
  - `{:refused, action, reason}`: Home Assistant did not take the action. For an error that it did not expect,
    `reason` is `{:unexpected, words}`, and those words can repeat a part of the action.

  Each action brings `:done` or `:refused`, unless the link goes down first.
  """

  @type action :: %{service: String.t(), entity: String.t(), data: map()}
  @type report :: %{state: String.t(), attributes: %{String.t() => term()}}

  @type event ::
          :up
          | :down
          | {:state, String.t(), report()}
          | {:missing, String.t()}
          | {:done, action()}
          | {:refused, action(), term()}

  @doc "Starts the link. The options are `:owner`, the process to tell, and `:plans`, the rooms."
  @callback start_link(keyword()) :: GenServer.on_start()

  @doc "Sends an action to Home Assistant."
  @callback send_action(GenServer.server(), action()) :: :ok
end
