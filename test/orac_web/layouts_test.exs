defmodule OracWeb.LayoutsTest do
  use ExUnit.Case, async: true

  alias Orac.HomeAssistant
  alias OracWeb.Layouts

  test "invariant: only the app on the stand-in shows the made-up house" do
    assert Layouts.made_up?({HomeAssistant.StandIn, []})
    refute Layouts.made_up?({HomeAssistant, []})
  end
end
