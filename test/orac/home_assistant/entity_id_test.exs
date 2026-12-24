defmodule Orac.HomeAssistant.EntityIdTest do
  use ExUnit.Case, async: true

  alias Orac.HomeAssistant.EntityId

  test "success: an id counts when it ends with the name, in the same domain" do
    ids = ["media_player.upstairs_den", "remote.upstairs_den", "remote.upstairs_den_2"]
    assert EntityId.find("remote.den", ids) == {:ok, "remote.upstairs_den"}
  end

  test "success: an id that is the name itself wins over a longer one" do
    assert EntityId.find("remote.den", ["remote.upstairs_den", "remote.den"]) ==
             {:ok, "remote.den"}
  end

  test "failure: with two longer ones, none of them counts" do
    ids = ["remote.upstairs_den", "remote.downstairs_den"]

    assert EntityId.find("remote.den", ids) ==
             {:error, {:several, ["remote.downstairs_den", "remote.upstairs_den"]}}
  end

  test "failure: a word that only ends with the same letters does not count" do
    assert EntityId.find("remote.den", ["remote.garden", "light.den"]) == {:error, :none}
  end
end
