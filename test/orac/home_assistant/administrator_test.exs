defmodule Orac.HomeAssistant.AdministratorTest do
  use ExUnit.Case, async: true

  alias Orac.HomeAssistant

  # In the words of Home Assistant.
  @nobody %{"is_owner" => false, "is_active" => true, "group_ids" => ["system-users"]}
  @people [
    Map.merge(@nobody, %{"id" => "the owner", "is_owner" => true}),
    Map.merge(@nobody, %{"id" => "an administrator", "group_ids" => ["system-admin"]}),
    Map.merge(@nobody, %{"id" => "a guest"}),
    Map.merge(@nobody, %{
      "id" => "an administrator with no login any more",
      "group_ids" => ["system-admin"],
      "is_active" => false
    })
  ]

  defp administrator(id, answer),
    do: HomeAssistant.administrator(id, fn "config/auth/list", %{} -> answer end)

  for id <- ["the owner", "an administrator"] do
    test "success: #{id} is one" do
      assert administrator(unquote(id), {:ok, @people}) == {:ok, true}
    end
  end

  for id <- ["a guest", "an administrator with no login any more", "somebody else"] do
    test "failure: #{id} is none" do
      assert administrator(unquote(id), {:ok, @people}) == {:ok, false}
    end
  end

  for trouble <- [:down, "Unauthorized"] do
    test "failure: after #{inspect(trouble)}, nobody knows" do
      assert administrator("the owner", {:error, unquote(trouble)}) == {:error, unquote(trouble)}
    end
  end
end
