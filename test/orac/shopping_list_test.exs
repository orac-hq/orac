defmodule Orac.ShoppingListTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Orac.HouseCase, only: [log_from: 2]

  alias Orac.House.TypedText
  alias Orac.ShoppingList

  # A person has given the list another name, and there is one more list, which belongs to somebody.
  @list "todo.what_to_buy"
  @entries [
    %{"entity_id" => "todo.chores", "platform" => "todoist", "disabled_by" => nil},
    %{"entity_id" => @list, "platform" => "shopping_list", "disabled_by" => nil}
  ]

  @items [
    %{"uid" => "a1", "summary" => "Oat Milk", "status" => "needs_action"},
    %{"uid" => "b2", "summary" => "6 eggs", "status" => "needs_action"},
    %{"uid" => "c3", "summary" => "Bread", "status" => "completed"}
  ]

  # Home Assistant, as far as Orac asks it here. No clause takes another list. The test hears of each change.
  defp house(answers \\ []) do
    test = self()

    fn
      "config/entity_registry/list", %{} ->
        Keyword.get(answers, :entries, {:ok, @entries})

      "todo/item/list", %{entity_id: @list} ->
        Keyword.get(answers, :items, {:ok, %{"items" => @items}})

      "call_service", %{domain: "todo", target: %{entity_id: @list}} = fields ->
        send(test, {fields.service, fields.service_data.item})
        Keyword.get(answers, String.to_atom(fields.service), {:ok, %{"context" => %{}}})
    end
  end

  defp change(changes) do
    unchanged = %{added: [], there: [], taken_off: [], not_there: [], still_on: [], failed: []}
    {:ok, Map.merge(unchanged, Map.new(changes))}
  end

  test "success: it has what nobody has ticked off, of the list that the integration made" do
    assert ShoppingList.read(house()) == {:ok, ["Oat Milk", "6 eggs"]}
    assert ShoppingList.read(house(items: {:ok, %{"items" => []}})) == {:ok, []}
  end

  # The detailed log shows each question with `inspect/1`, and that one does not show such a text.
  test "success: each thing goes on the list by itself, and stays out of the log" do
    log_from(ShoppingList, :info)

    log =
      capture_log([level: :info], fn ->
        assert ShoppingList.change(["cardamom", "washing powder"], ["6 eggs"], house()) ==
                 change(added: ["cardamom", "washing powder"], taken_off: ["6 eggs"])
      end)

    assert log =~ "The shopping list: 2 put on, 1 taken off"
    for name <- ["cardamom", "powder", "eggs"], do: refute(log =~ name)

    assert_received {"add_item", %TypedText{text: "cardamom"} = text}
    refute inspect(text) =~ "cardamom"
    assert_received {"add_item", %TypedText{text: "washing powder"}}
  end

  test "success: what is on the list does not come twice, and what somebody has ticked off comes again" do
    assert ShoppingList.change(["oat  milk", "bread", "Bread"], [], house()) ==
             change(there: ["oat  milk"], added: ["bread"])

    assert_received {"add_item", %TypedText{text: "bread"}}
    refute_received {"add_item", _another_one}
  end

  test "success: things go off together, by their ids, also with other capital letters" do
    assert ShoppingList.change([], ["oat milk", "6 Eggs"], house()) ==
             change(taken_off: ["Oat Milk", "6 eggs"])

    assert_received {"remove_item", ["a1", "b2"]}
  end

  # Such a space comes with a text that somebody has copied, eg from a web page. An iPhone writes another apostrophe than most
  # keyboards. And in a name, Claude reads "‹" for "<".
  for {what, on_the_list, said} <- [
        {"a space at which no line breaks", "Oat\u00A0Milk", "oat milk"},
        {"another kind of apostrophe", "Baker’s Yeast", "baker's yeast"},
        {"another sign for less", "Salt <5%>", "salt ‹5%›"}
      ] do
    test "success: #{what} makes no other thing" do
      items = [%{"uid" => "d4", "summary" => unquote(on_the_list), "status" => "needs_action"}]
      house = house(items: {:ok, %{"items" => items}})
      said = unquote(said)

      assert ShoppingList.change([said], [], house) == change(there: [said])

      assert ShoppingList.change([], [said], house) == change(taken_off: [unquote(on_the_list)])
      assert_received {"remove_item", ["d4"]}
      refute_received {"add_item", _a_second_one}
    end
  end

  test "success: one thing takes the place of another one" do
    assert ShoppingList.change(["Rice Milk"], ["Oat Milk"], house()) ==
             change(taken_off: ["Oat Milk"], added: ["Rice Milk"])

    assert_received {"remove_item", ["a1"]}
    assert_received {"add_item", %TypedText{text: "Rice Milk"}}
  end

  test "failure: with a name that is not on the list, it says what is" do
    assert ShoppingList.change(["tea"], ["eggs", "Oat Milk", "bread"], house()) ==
             change(
               added: ["tea"],
               taken_off: ["Oat Milk"],
               not_there: ["eggs", "bread"],
               still_on: ["6 eggs", "tea"]
             )
  end

  test "failure: a house can have no such list, or one that somebody has turned off" do
    off = %{List.last(@entries) | "disabled_by" => "user"}

    for entries <- [[], [List.first(@entries)], [off]] do
      assert ShoppingList.read(house(entries: {:ok, entries})) == {:error, :none}
      assert ShoppingList.change(["tea"], [], house(entries: {:ok, entries})) == {:error, :none}
    end

    refute_received {"add_item", _nothing}
  end

  test "failure: with no answer, nothing goes out" do
    for answers <- [[entries: {:error, :down}], [items: {:error, "Entity not found"}]] do
      log =
        capture_log(fn ->
          assert ShoppingList.change(["tea"], [], house(answers)) == {:error, :no_answer}
        end)

      assert log =~ "Home Assistant does not give the shopping list: "
    end

    refute_received {"add_item", _nothing}
  end

  # A change can be on the list by the time at which nobody waits for its answer any more.
  test "failure: when Home Assistant hangs, nobody knows what came of a change" do
    assert ShoppingList.no_answer(["tea"], []) == {:error, :perhaps_not_changed}
    assert ShoppingList.no_answer([], ["bread"]) == {:error, :perhaps_not_changed}
    assert ShoppingList.no_answer([], []) == {:error, :no_answer}
  end

  # The words of Home Assistant can name the thing.
  test "failure: what Home Assistant refuses has its name there, and not in the log" do
    log_from(ShoppingList, :info)
    refused = {:error, "Unable to add cardamom"}
    new = ["cardamom"]

    log =
      capture_log([level: :info], fn ->
        assert ShoppingList.change(new, ["6 eggs"], house(add_item: refused)) ==
                 change(taken_off: ["6 eggs"], failed: new)

        assert ShoppingList.change(new, ["eggs", "6 eggs"], house(remove_item: refused)) ==
                 change(
                   added: new,
                   not_there: ["eggs"],
                   still_on: ["Oat Milk", "6 eggs", "cardamom"],
                   failed: ["6 eggs"]
                 )
      end)

    assert log =~
             "The shopping list did not change, because Home Assistant refused it. Its own log says why"

    refute log =~ "cardamom"
    refute log =~ "eggs"
  end
end
