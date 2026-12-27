defmodule Orac.House.Heard do
  @moduledoc """
  What Home Assistant says of an entity now.

  It says nothing while there is no link to it, while the entity is away, and before the first report. `Orac.House.State` also keeps the
  last report of an entity that is away, because some of that still counts.
  """

  alias Orac.House.State

  @typedoc "What this needs of `Orac.House.State`."
  @type known :: %{
          :linked? => boolean(),
          :heard => %{(entity :: String.t()) => State.heard()},
          optional(atom()) => term()
        }

  @doc "The report of an entity that answers now, or `nil`."
  @spec now(known(), entity :: String.t()) :: State.heard() | nil
  def now(%{linked?: true, heard: heard}, entity) do
    case heard[entity] do
      %{away?: false} = report -> report
      _away_or_never_heard -> nil
    end
  end

  def now(_no_link, _entity), do: nil
end
