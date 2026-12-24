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

  test "success: in the made-up house, everybody may change the files" do
    assert Person.made_up() == %{id: nil, administrator?: true}
  end

  test "success: at the port, a browser keeps an administrator for 30 days" do
    signed_in = System.os_time(:second)
    the_end = signed_in + 30 * 24 * 60 * 60
    kept = Person.keep(@anna, signed_in)
    nobody = %{id: nil, administrator?: false}

    assert Person.at_the_port(kept, the_end - 1) == @anna
    assert Person.at_the_port(kept, the_end) == nobody
    assert Person.at_the_port(nil, signed_in) == nobody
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
      anybody = Person.made_up()
      assert Person.now(anybody, fn _type, _fields -> flunk("It asked") end) == {:ok, anybody}
    end
  end
end
