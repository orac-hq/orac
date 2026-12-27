defmodule Orac.ShoppingList do
  @moduledoc """
  The shopping list of Home Assistant.

  Each new Home Assistant sets one up, with its integration `shopping_list`, and shows it on its page `To-do lists`. Orac finds
  the list by that integration, so a person can give it any name. Orac reads and changes no other list, because a list can
  belong to one person, eg one from Todoist.

  Home Assistant takes a thing off by its id, or by its exact name. So Orac reads the list first, and sends the id. A thing that
  somebody has ticked off is no longer on the list for Orac.

  What people write on a list is private. So the log says how many things came and went, and never which ones.
  """

  require Logger

  alias Orac.Files.Word
  alias Orac.HomeAssistant
  alias Orac.House.TypedText

  @typedoc """
  What became of a change:

  - `added`: the list has these now. `there` were on it already.
  - `taken_off`: these are gone, by the names that they had on the list. `not_there` were not on it by that name. Then `still_on`
    has what is on the list, because a person often says a thing in other words. Else it is empty.
  - `failed`: Home Assistant did not do it for these.
  """
  @type change :: %{
          added: [String.t()],
          there: [String.t()],
          taken_off: [String.t()],
          not_there: [String.t()],
          still_on: [String.t()],
          failed: [String.t()]
        }

  @typedoc """
  `:none` is a house with no shopping list, and `:no_answer` is one that does not answer now, so nothing has changed. With
  `:perhaps_not_changed`, nobody knows what came of a change (`no_answer/2`).
  """
  @type trouble :: :none | :no_answer | :perhaps_not_changed

  @doc "The things on the list. `ask` sends one question, as `Orac.HomeAssistant.ask/2` does."
  @spec read(HomeAssistant.Registry.ask()) :: {:ok, [String.t()]} | {:error, trouble()}
  def read(ask \\ &HomeAssistant.ask/2) do
    with {:ok, _list, things} <- open(ask), do: {:ok, names(things)}
  end

  @doc """
  Takes the things in `take_off` off the list, and then puts those in `add` on it. A thing that is on it already does not come
  twice. Capital letters and spaces make no other thing.
  """
  @spec change(add :: [String.t()], take_off :: [String.t()], HomeAssistant.Registry.ask()) ::
          {:ok, change()} | {:error, trouble()}
  def change(add, take_off, ask \\ &HomeAssistant.ask/2) do
    with {:ok, list, things} <- open(ask) do
      wanted = MapSet.new(take_off, &plain/1)
      {gone, stay} = Enum.split_with(things, &(plain(&1.name) in wanted))
      {there, new} = add |> Enum.uniq_by(&plain/1) |> Enum.split_with(&on?(stay, &1))

      {taken_off, left_on} = if take_off(gone, list, ask), do: {gone, []}, else: {[], gone}
      {added, not_added} = Enum.split_with(new, &add(&1, list, ask))
      not_there = Enum.reject(take_off, &on?(things, &1))

      log(length(added), length(taken_off))

      {:ok,
       %{
         added: added,
         there: there,
         taken_off: names(taken_off),
         not_there: not_there,
         still_on: if(not_there == [], do: [], else: names(stay ++ left_on) ++ added),
         failed: names(left_on) ++ not_added
       }}
    end
  end

  @doc "What to say of these calls when nobody knows what came of them, because Home Assistant hangs."
  @spec no_answer(add :: [String.t()], take_off :: [String.t()]) :: {:error, trouble()}
  def no_answer([], []), do: {:error, :no_answer}
  def no_answer(_add, _take_off), do: {:error, :perhaps_not_changed}

  defp log(0, 0), do: :ok

  defp log(added, taken_off),
    do: Logger.info("The shopping list: #{added} put on, #{taken_off} taken off")

  # The list, and what is open on it.
  defp open(ask) do
    with {:ok, entries} <- answer(ask.("config/entity_registry/list", %{})),
         {:ok, list} <- find(entries),
         {:ok, %{"items" => items}} <- answer(ask.("todo/item/list", %{entity_id: list})) do
      things =
        for %{"uid" => "" <> id, "summary" => "" <> name, "status" => "needs_action"} <- items,
            do: %{id: id, name: name}

      {:ok, list, things}
    end
  end

  defp find(entries) do
    lists =
      for %{"platform" => "shopping_list", "entity_id" => "todo." <> _name = list} = entry <-
            entries,
          entry["disabled_by"] == nil,
          do: list

    case lists do
      [list | _more] -> {:ok, list}
      [] -> {:error, :none}
    end
  end

  defp answer({:ok, _result} = answer), do: answer

  defp answer({:error, trouble}) do
    Logger.warning("Home Assistant does not give the shopping list: #{inspect(trouble)}")
    {:error, :no_answer}
  end

  defp take_off([], _list, _ask), do: true

  defp take_off(things, list, ask),
    do: change_it("remove_item", for(%{id: id} <- things, do: id), list, ask)

  # `inspect/1` does not show the text, so the detailed log does not have it.
  defp add(name, list, ask) do
    {:ok, text} = TypedText.new(name)
    change_it("add_item", text, list, ask)
  end

  defp change_it(action, item, list, ask) do
    fields = %{
      domain: "todo",
      service: action,
      service_data: %{item: item},
      target: %{entity_id: list}
    }

    case ask.("call_service", fields) do
      {:ok, _done} ->
        true

      {:error, trouble} ->
        Logger.warning("The shopping list did not change, because Home Assistant #{why(trouble)}")
        false
    end
  end

  # The words of Home Assistant can have the name of the thing in them.
  defp why(:down), do: "does not answer"
  defp why(_its_words), do: "refused it. Its own log says why"

  defp on?(things, name), do: Enum.any?(things, &(plain(&1.name) == plain(name)))
  defp names(things), do: for(%{name: name} <- things, do: name)

  # Claude reads each "<" and ">" in a name as "‹" and "›" (`Orac.Chat.Call.names_for_claude/1`), and it gives the name back like that.
  defp plain(name),
    do: name |> Word.plain() |> String.replace("‹", "<") |> String.replace("›", ">")
end
