defmodule OracWeb.Endpoint do
  @moduledoc "The port that the phones and the tablets at home open. `OracWeb.Doors` has what both doors share."
  use OracWeb.Doors, guard: OracWeb.AtHome
end
