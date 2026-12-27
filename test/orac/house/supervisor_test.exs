defmodule Orac.House.SupervisorTest do
  # It ends the house of the whole app, and its link to the made-up Home Assistant.
  use ExUnit.Case, async: false

  alias Orac.HomeAssistant.StandIn
  alias Orac.House

  @moduletag :capture_log

  setup do
    :ok = House.subscribe()
    %{house: Process.whereis(House.Server)}
  end

  # Only a link that begins says that Home Assistant answers. Without that word, each page says that it does not.
  test "success: when the house ends, the next one hears that Home Assistant answers", %{
    house: house
  } do
    ended = Process.monitor(house)
    Process.exit(house, :kill)
    wait_until_over(ended)
    assert_receive {:rooms, [%{linked?: true} | _others]}
  end

  test "success: when only the link ends, the house goes on with what it knows", %{house: house} do
    link = Process.whereis(StandIn)
    Process.exit(link, :kill)
    wait_for_the_next(StandIn, link)
    assert Process.whereis(House.Server) == house
  end

  # It begins again under the same name.
  defp wait_for_the_next(name, old) do
    case Process.whereis(name) do
      gone when gone in [nil, old] -> wait_for_the_next(name, old)
      _new -> :ok
    end
  end

  # What the old house has said comes before this.
  defp wait_until_over(ended) do
    receive do
      {:DOWN, ^ended, :process, _house, :killed} -> :ok
      {:rooms, _of_the_old_one} -> wait_until_over(ended)
    end
  end
end
