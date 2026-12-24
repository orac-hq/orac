defmodule OracWeb.Sidebar do
  @moduledoc """
  The page inside Home Assistant. `OracWeb.Doors` has what both doors share.

  Only Home Assistant OS has this door, and `Orac.Application` starts it there. A person has signed in to Home Assistant
  before the page opens, so this door needs no rule for names.
  """
  use OracWeb.Doors, guard: OracWeb.FromHomeAssistant
end
