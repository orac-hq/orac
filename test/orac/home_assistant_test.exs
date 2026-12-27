defmodule Orac.HomeAssistantTest do
  use ExUnit.Case, async: true

  alias Orac.HomeAssistant

  test "invariant: only the app on the stand-in is the made-up house" do
    assert HomeAssistant.made_up?({HomeAssistant.StandIn, []})
    refute HomeAssistant.made_up?({HomeAssistant.Link, []})
  end
end
