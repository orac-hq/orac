defmodule Orac.Claude.StandIn do
  @moduledoc """
  Stands in for Claude, so that the page of the chat can be built with no key, no money and no internet.

  It knows a few words. They count for the room whose page is open, or for the one of the person, unless they name another
  one:

  - a word from the name of a tile, eg "apple" or "games": it pushes that tile;
  - "off": it pushes the tile that turns the room off, and the app can ask first;
  - "louder", "quieter" and "mute";
  - "up", "down", "left", "right", "ok", "back" and "home", also in a row, eg "down down ok";
  - "what is on": it says what the app told it about the rooms;
  - "what time": it says what the app told it about the time;
  - "weather": it asks the app for the weather, and says how it is now;
  - "shopping list": it says what is on it. With eg "put milk and eggs on the shopping list" or "take milk off the shopping
    list", it changes the list;
  - "alarm": it says which ones are set. With eg "set an alarm for 7:30", "set an alarm in 2 minutes", "change the alarm to 8:00",
    "cancel the alarm", "snooze the alarm" or "stop the alarm", it does that;
  - "search" and "look up": it asks the app to search the web, and says what that found. It is the web too, with one page. With an
    alarm in the same message, eg "search for the museum, and set an alarm for 7:30", that comes after it, and the app asks first;
  - "story": a long answer;
  - "no key", "no money", "limit", "no internet", "too much", "busy" and "trouble": this goes wrong.

  It says one word after the other. The option `:word_time` is the time between two of them, in milliseconds. With
  `there?: false`, the house has no key for Claude.
  """

  @behaviour Orac.Claude

  alias Orac.Chat.Words

  @word_time 60

  @troubles %{
    "no key" => :no_key,
    "no money" => :no_money,
    "limit" => :limit,
    "no internet" => :no_internet,
    "too much" => :too_much,
    "busy" => :busy,
    "trouble" => :other
  }

  @sound %{
    "louder" => List.duplicate("volume_up", 3),
    "quieter" => List.duplicate("volume_down", 3),
    "mute" => ["mute"]
  }
  @keys ~w(up down left right ok back home)

  # The first word that is there counts.
  @wishes [
    {"snooze", "snooze"},
    {"cancel", "cancel"},
    {"stop", "stop"},
    {"change", "change"},
    {"set an alarm", "set"}
  ]

  @help "I am only a stand-in for Claude. Say the name of a tile, off, louder, quieter, mute, an arrow, what is on, " <>
          "what time, weather, shopping list, alarm, or search."
  @story String.duplicate(
           "Once upon a time there was a house with a remote control that could talk. ",
           12
         )

  @page "https://www.example.org/made-up"
  @found "This answer is made up, because a stand-in has no web."

  # How the app gives it what a search found, and the words about an alarm.
  @answer ~s({"answer":)
  @about_an_alarm [
    "Tell the person this in your own words: ",
    "Nothing changed yet. Ask the person this: "
  ]

  @impl true
  def there?(opts), do: Keyword.get(opts, :there?, true)

  @impl true
  def answer(%{tools: [%{type: "web_search" <> _version}]}, tell, opts) do
    {:ok, %{content: [text]} = answer} = say(@found, tell, word_time(opts))
    page = %{"type" => "web_search_result", "url" => @page, "title" => "A made-up page | Example"}
    result = %{"type" => "web_search_tool_result", "tool_use_id" => "search", "content" => [page]}
    {:ok, %{answer | content: [result, Map.put(text, "citations", [%{"url" => @page}])]}}
  end

  def answer(%{system: system, messages: messages}, tell, opts) do
    say = &say(&1, tell, word_time(opts))

    case Enum.reverse(messages) do
      [%{content: [%{type: "tool_result"} | _more] = results} | before] ->
        results |> closing() |> say.() |> and_an_alarm(results, before)

      [%{content: [%{text: house}, %{text: text}]} | _before] ->
        hear(String.downcase(text), house, rooms(system), say)
    end
  end

  # After a search, the app asks before it sets one.
  defp and_an_alarm(answer, results, [_the_search, %{content: [_house, %{text: text}]} | _before]) do
    text = String.downcase(text)

    if text =~ "alarm" and List.last(results).content =~ @answer,
      do: call(answer, "alarm", alarm(text)),
      else: answer
  end

  defp and_an_alarm(answer, _results, _before), do: answer

  defp word_time(opts), do: Keyword.get(opts, :word_time, @word_time)

  # Before it does something, it says a few words, as Claude can do at a page. By voice, a person would hear them.
  defp before_a_call(house),
    do: if(house =~ ~r/^(No|The) page /m, do: "One moment.", else: "")

  defp hear(text, house, rooms, say) do
    trouble = Enum.find_value(@troubles, fn {words, trouble} -> if text =~ words, do: trouble end)
    keys = for word <- String.split(text), word in @keys, do: word
    sound = Enum.find_value(@sound, fn {word, keys} -> if text =~ word, do: keys end)
    named = Enum.find(rooms, &(text =~ &1.name)) || Enum.find(rooms, &open?(&1, house))
    room = named || List.first(rooms)
    ["<house>", clock, _where_the_person_is | states] = String.split(house, "\n")

    cond do
      trouble ->
        {:error, trouble}

      text =~ "shopping list" ->
        house |> before_a_call() |> say.() |> call("shopping_list", shopping(text))

      text =~ "what is on" ->
        say.(states |> Enum.drop(-1) |> Enum.join(" "))

      text =~ "what time" ->
        say.(clock)

      text =~ "weather" ->
        house |> before_a_call() |> say.() |> call("weather", %{})

      text =~ ~r/search|look up/ ->
        house |> before_a_call() |> say.() |> call("search", %{"question" => text})

      text =~ "alarm" ->
        house |> before_a_call() |> say.() |> call("alarm", alarm(text))

      text =~ "story" ->
        say.(@story)

      room == nil ->
        say.("There is no room yet.")

      sound ->
        house
        |> before_a_call()
        |> say.()
        |> call("press_keys", %{"room" => room.id, "keys" => sound})

      keys != [] ->
        house
        |> before_a_call()
        |> say.()
        |> call("press_keys", %{"room" => room.id, "keys" => keys})

      tile = tile(room, text) ->
        house
        |> before_a_call()
        |> say.()
        |> call("push_tile", %{"room" => room.id, "tile" => tile})

      true ->
        say.(@help)
    end
  end

  defp shopping(text) do
    case Regex.run(~r/(put|add|take) (.+) (?:on|to|off|from) the shopping list/, text) do
      [_all, "take", things] -> %{"take_off" => things(things)}
      [_all, _put_or_add, things] -> %{"add" => things(things)}
      nil -> %{}
    end
  end

  defp things(words), do: String.split(words, ~r/, and |, | and /)

  defp alarm(text) do
    what =
      Enum.find_value(@wishes, "list", fn {words, what} -> if text =~ words, do: what end)

    time = Regex.run(~r/\b\d{1,2}:\d\d\b/, text)
    minutes = Regex.run(~r/\bin (\d+) minutes?\b/, text)

    cond do
      time -> %{"do" => what, "time" => hd(time)}
      minutes -> %{"do" => what, "minutes" => minutes |> List.last() |> String.to_integer()}
      true -> %{"do" => what}
    end
  end

  # The words of the prompt name each room and each tile with its id in brackets.
  defp rooms(system) do
    for [_line, name, id, tiles] <-
          Regex.scan(~r/^(\S.*) \((\S+)\)(?:, the whole house)?\n  tiles: (.*)$/m, system) do
      %{
        name: String.downcase(name),
        id: id,
        tiles: Regex.scan(~r/([^,()]+) \(([^\s()]+)\)/, tiles)
      }
    end
  end

  defp open?(room, house) do
    house = String.downcase(house)
    house =~ "the page of #{room.name} is open" or house =~ "the person is in #{room.name}."
  end

  defp tile(room, text) do
    Enum.find_value(room.tiles, fn [_all, name, id] ->
      words = name |> String.downcase() |> String.split() |> Enum.reject(&(&1 in ["watch", "tv"]))
      if Enum.any?(words, &(&1 in String.split(text, ~r/\W+/))), do: id
    end)
  end

  defp closing(results) do
    %{content: words} = List.last(results)

    cond do
      String.starts_with?(words, @about_an_alarm) -> quoted(words)
      Enum.any?(results, &Map.get(&1, :is_error, false)) -> "That did not work. " <> words
      words =~ "\nNow: " -> words |> String.split("\n") |> Enum.at(1)
      words =~ @answer -> Jason.decode!(words)["answer"]
      words =~ ~r/\bon it\b|hopping list|\ATaken off/ -> about_the_list(words)
      words =~ "There is no such alarm." -> "There is no such alarm."
      true -> "All right."
    end
  end

  # The app gives them in quotes. Claude would say the same in words of its own.
  defp quoted(words) do
    [quoted] = Regex.run(~r/"(?:\\.|[^\\"])*"/, words)
    Jason.decode!(quoted)
  end

  # What the app gives about the shopping list, eg `Taken off: ["Milk"].`, with its names as a person reads them. After that, the
  # app can say what Claude does next.
  defp about_the_list(words) do
    [words | _what_comes_next] = String.split(words, ["\n\n", " On it now: "])

    Regex.replace(~r/\["(?:\\.|[^\\])*?"\]/, words, fn names ->
      names |> Jason.decode!() |> Words.join()
    end)
  end

  defp say(text, tell, word_time) do
    for word <- String.split(text, ~r/(?<= )/) do
      :timer.sleep(word_time)
      tell.(word)
    end

    {:ok, %{content: [%{"type" => "text", "text" => text}], stop_reason: "end_turn"}}
  end

  defp call({:ok, %{content: text}}, name, input) do
    id = "stand_in_#{System.unique_integer([:positive])}"
    call = %{"type" => "tool_use", "id" => id, "name" => name, "input" => input}
    {:ok, %{content: text ++ [call], stop_reason: "tool_use"}}
  end
end
