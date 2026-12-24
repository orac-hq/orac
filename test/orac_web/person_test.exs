defmodule OracWeb.PersonTest do
  use ExUnit.Case, async: true

  alias OracWeb.Person

  @anna %{id: "anna", administrator?: true}

  defp headers(id, groups), do: [{"x-remote-user-id", id}, {"x-remote-user-groups", groups}]

  test "success: a person of the administrators has their right" do
    assert Person.from_home_assistant(headers("anna", "system-users,system-admin")) == @anna
  end

  for groups <- ["", "system-users", "system-read-only", "not-system-admin"] do
    test "failure: a person in the groups #{inspect(groups)} has no such right" do
      assert Person.from_home_assistant(headers("anna", unquote(groups))) ==
               %{@anna | administrator?: false}
    end
  end

  test "failure: without an id, nobody knows whose right that is" do
    nobody = %{id: nil, administrator?: false}
    assert Person.from_home_assistant([]) == nobody
    assert Person.from_home_assistant([{"x-remote-user-groups", "system-admin"}]) == nobody
  end

  test "success: only in the made-up house, everybody at the port may change the files" do
    assert Person.at_the_port(true) == %{id: nil, administrator?: true}
    assert Person.at_the_port(false) == %{id: nil, administrator?: false}
  end

  describe "at a change" do
    # What Home Assistant says of Anna.
    defp now(person, words) do
      anna = Map.merge(%{"id" => "anna", "is_owner" => false, "is_active" => true}, words)
      Person.now(person, fn "config/auth/list", %{} -> {:ok, [anna]} end)
    end

    test "success: the right is the one that Home Assistant knows now" do
      nobody = %{@anna | administrator?: false}
      assert now(@anna, %{"group_ids" => ["system-users"]}) == {:ok, nobody}
      assert now(nobody, %{"group_ids" => ["system-admin"]}) == {:ok, @anna}
    end

    test "failure: without its answer, nobody has the right" do
      assert Person.now(@anna, fn _type, _fields -> {:error, :down} end) ==
               {:error, "Home Assistant does not answer."}
    end

    test "success: Home Assistant has no word on somebody who has not signed in" do
      nobody = Person.at_the_port(true)
      assert Person.now(nobody, fn _type, _fields -> flunk("It asked") end) == {:ok, nobody}
    end
  end
end
