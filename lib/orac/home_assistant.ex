defmodule Orac.HomeAssistant do
  @moduledoc """
  The link to Home Assistant, as `Orac.House.Server` sees it.

  A link takes one action at a time and does not wait for its result. It tells its owner what it
  hears, as `{:home_assistant, event}`:

  - `{:state, entity, report}`: the state of an entity, and `since` when it has that state. The link gives each one before
    `:up`, and then after each change.
  - `{:missing, entity}`: Home Assistant does not have this entity, or not yet, or no more.
  - `:up`: Home Assistant answers, and the owner has heard every state.
  - `:down`: Home Assistant does not answer. The link tries again by itself.
  - `{:done, action}`: Home Assistant is done with the action, and it has no error.
  - `{:refused, action, reason}`: Home Assistant did not take the action. For an error that it did not expect,
    `reason` is `{:unexpected, words}`, and those words can repeat a part of the action.
  - `{:names, names}`: every entity that Home Assistant has, also those of no use here, each with the name that a person
    sees. It comes with the states of all, eg before the first `:up`, and when one of them is new or has another name.
  - `{:inventory, inventory}`: its areas and what is in them, as `Orac.HomeAssistant.Inventory` says. It comes soon after the
    first `:up`, and when something there is new, has another name or another place, or is gone.

  Each action brings `:done` or `:refused`, unless the link goes down first.
  """

  @type action :: %{service: String.t(), entity: String.t(), data: map()}
  @type report :: %{
          required(:state) => String.t(),
          required(:attributes) => %{String.t() => term()},
          optional(:since) => DateTime.t() | nil
        }

  @type event ::
          :up
          | :down
          | {:state, String.t(), report()}
          | {:missing, String.t()}
          | {:done, action()}
          | {:refused, action(), term()}
          | {:names, %{String.t() => String.t()}}
          | {:inventory, Orac.HomeAssistant.Inventory.t()}

  @doc """
  Starts the link.

  The options are `:owner`, the process to tell, and `:plans`, a function that gives the rooms as they are now.
  """
  @callback start_link(keyword()) :: GenServer.on_start()

  @doc "Says that the rooms have changed. The link then tells the state of each entity that is new."
  @callback follow(GenServer.server(), [Orac.House.Plan.t()]) :: :ok

  @doc "Sends an action to Home Assistant."
  @callback send_action(GenServer.server(), action()) :: :ok
end
