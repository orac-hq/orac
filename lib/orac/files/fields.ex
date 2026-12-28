defmodule Orac.Files.Fields do
  @moduledoc """
  The lines that each kind of file can have, and how Orac reads the value of each.

  A value keeps the number of its line, because a later check can still find that it is wrong, eg that Home Assistant has
  no such entity.

  A wrong line is left out, and the rest of the file counts. Where a line has more lines under it, only the wrong one of
  those is left out. But a thing can need a line: without it, Orac could do the wrong thing, eg turn off a freezer with no
  question. Then nothing of the file counts.
  """

  alias Orac.Files.{Fix, Text, Word}

  @typedoc "A kind of file with lines. A type is a `.device` file in `meta/types`."
  @type kind :: :device | :type | :activity | :room | :location

  @typedoc "A value and the number of its line. A field that can have several values has a list of these."
  @type value :: {term(), pos_integer()}

  @type t :: %{optional(atom()) => value() | [value()]}

  @typedoc "What is wrong in one line, and what to write. With `nil` for the line, it is about the whole file."
  @type wrong :: {number :: pos_integer() | nil, Fix.said()}

  # Each line: its name in the code, its word in the file, how to read its value, and what it says.
  @device [
    {:type, "type", :text, "What the thing is for a person."},
    {:entity, "entity", :entities,
     "The thing in Home Assistant. A chandelier with five bulbs names all five, with commas."},
    {:hub, "hub", :remote,
     "The hub that reaches the thing. Beside an `entity`, the hub gets On, Off and Power, and each other key only if the first way fails."},
    {:hub_name, "hub name", :text, "The hub's name for the thing."},
    {:name, "name", :text, "Another name than the one in Home Assistant."},
    {:rename, "rename", :pairs,
     "The name that a person uses for a key or an input. The old name still works in the files."},
    {:without, "without", :words, "What to leave out."},
    {:keys, "keys", :pairs,
     "Keys to add: first the word on the page, then the command that the device knows. Beside a `hub`, it is a command of the hub."},
    {:inputs, "inputs", :pairs, "Inputs to add, in the same way."},
    {:sound, "sound", :text,
     "The device that its sound comes from. The volume keys go there, and they ask first when its own file says so."},
    {:input, "input", :text, "For a player: the input of the TV that it is plugged into."},
    {:ask, "ask", :words,
     "The keys that ask first, for a hand, for Claude and for a voice, eg `Off` for a freezer. With `no`, a plug goes off with no question."},
    {:all, "all", :text, "For a group: everything of one type."},
    {:devices, "devices", :words, "For a group: its devices by name."},
    {:off_after, "off after", :time,
     "How long the thing may stay on, eg `2 hours` or `90 minutes`."},
    {:show, "show", :yes_or_no,
     "With `no`, the thing is only on the page Files, and Claude does not see it."},
    {:seen_by, "seen by", :text,
     "For a TV that is hard to wake: the speaker that shows if the TV is on."},
    {:wakes_by, "wakes by", :text,
     "The key that wakes the thing, if its On does not. For a TV with `seen by`, it is the last way to turn it on."}
  ]

  # A type holds nothing of a house, so that other people can use it.
  @in_a_type [:rename, :without, :keys, :inputs, :ask, :off_after, :wakes_by]

  # A type can come from a stranger, so it cannot have these.
  @of_a_house [:entity, :hub, :hub_name, :sound, :input, :all, :devices, :seen_by]

  @builds_on {:type, "type", :text, "The type that this one builds on."}

  @type_only [
    {:fits, "fits", :words,
     "The integrations of Home Assistant whose devices get this type by themselves."},
    {:can, "can", :words,
     "What such a thing can do. Beside `type`, it adds to what that type can do."},
    {:connect_first, "connect first", :yes_or_no,
     "With `yes`, a push first lets Home Assistant connect to the thing. It takes no key before that."},
    {:more_wakes, "more wakes", :count,
     "How many more times a push wakes the thing when it sleeps on, eg `3`."},
    {:keys_at_once, "keys at once", :yes_or_no,
     "With `yes`, a key does not wait until the thing is done with the one before it."},
    {:hold, "hold", :moment, "How long a hub holds each key, eg `0.2 seconds`."}
  ]

  @activity [
    {:name, "name", :text, "Its name on the page."},
    {:hub, "hub", :remote, "The hub that knows the steps of this activity."},
    {:hub_name, "hub name", :text, "The hub's name for the activity."},
    {:remote, "remote", :text, "The device that gets the keys of the remote."},
    {:input, "input", :text,
     "With a hub: the input of the TV that this activity needs. It counts before the `input` of the player. Orac sends it to a TV that missed the hub, if the file of the TV has `seen by`."},
    {:start, "start", :steps,
     "The steps that start it, in their order. Each is a device and a key of it. A light, a plug and a group have `On` and `Off`, and a room has `Off`."},
    {:stop, "stop", :steps, "The steps that end it, in the same way, but with no room there."},
    {:before_off, "before off", :text,
     "The key that goes out some seconds before the hub turns this activity off."}
  ]

  @room [
    {:area, "area", :text, "The area in Home Assistant, if the folder has another name."},
    {:name, "name", :text, "Another name than the one in Home Assistant."},
    {:show, "show", :yes_or_no,
     "With `no`, the room and its things are only on the page Files, and Claude does not see them."}
  ]

  @location [
    {:home_assistant, "home assistant", :address, "The address of Home Assistant in this house."},
    {:name, "name", :text, "The name of the house."}
  ]

  @lines %{
    device: @device,
    type: [@builds_on | Enum.filter(@device, &(elem(&1, 0) in @in_a_type))] ++ @type_only,
    activity: @activity,
    room: @room,
    location: @location
  }

  @needed %{
    device: [:type, :entity, :hub, :hub_name, :ask, :off_after],
    type: [:type, :can, :ask, :off_after],
    activity: [:hub, :hub_name],
    room: [],
    location: []
  }

  @several [:words, :entities, :pairs, :steps]
  @seconds %{"minute" => 60, "minutes" => 60, "hour" => 3600, "hours" => 3600}

  @doc "The lines that this kind of file can have: the name in the code, the word, how to read it, and what it says."
  @spec lines(kind()) :: [{atom(), String.t(), atom(), String.t()}]
  def lines(kind), do: Map.fetch!(@lines, kind)

  @doc "Whether a person sees the thing or the room with these lines. Only `show: no` hides it."
  @spec show?(t()) :: boolean()
  def show?(fields), do: not match?(%{show: {false, _line}}, fields)

  @doc """
  The fields of a file, and what is wrong in it.

  In place of the fields comes `:lost` if a line is wrong that the thing needs.
  """
  @spec read(kind(), String.t()) :: {t() | :lost, [wrong()]}
  def read(kind, text) do
    {fields, wrong} = every_line(kind, text)
    lost? = Enum.any?(wrong, fn {_number, _said, needed?} -> needed? end)
    wrong = for {number, said, _needed?} <- List.keysort(wrong, 0), do: {number, said}
    {if(lost?, do: :lost, else: fields), wrong}
  end

  @doc """
  The fields that somebody can read, also when `read/2` says `:lost`. Nothing may work with them. They only say what a person
  calls a lost thing.
  """
  @spec readable(kind(), String.t()) :: t()
  def readable(kind, text) do
    {fields, _wrong} = every_line(kind, text)
    fields
  end

  defp every_line(kind, text) do
    {lines, unreadable} = Text.read(text)
    unreadable = for one <- unreadable, do: {one.number, one.said, needed?(kind, one.about)}

    Enum.reduce(lines, {%{}, unreadable}, fn line, {fields, wrong} ->
      {field, more} =
        if of_a_house?(line, kind), do: not_in_a_type(line), else: field(line, kind)

      {Map.merge(fields, field), more ++ wrong}
    end)
  end

  # Whether a type has a line that names a thing, a hub, a service or an address, also deep in the line. Then nothing of the
  # type counts.
  defp of_a_house?(line, :type) do
    Enum.any?(@device, &(elem(&1, 0) in @of_a_house and elem(&1, 1) == Word.plain(line.word))) or
      Enum.any?(texts(line), &(entity?(String.downcase(&1)) or &1 =~ "://"))
  end

  defp of_a_house?(_line, _kind), do: false

  defp texts(%{value: lines}) when is_list(lines), do: Enum.flat_map(lines, &texts/1)
  defp texts(%{value: value}), do: for(text <- String.split(value, ","), do: String.trim(text))

  defp not_in_a_type(line),
    do: {%{}, [{line.number, "a type names nothing of a house, so take this line out", true}]}

  defp field(line, kind) do
    case Enum.find(lines(kind), &(elem(&1, 1) == Word.plain(line.word))) do
      nil ->
        {%{}, [unknown(line, kind)]}

      {name, _word, how, _says} ->
        results = read_value(how, line)
        values = for {:ok, value, number} <- results, do: {value, number}
        wrong = for {:error, said, number} <- results, do: {number, said, name in @needed[kind]}
        {keep(name, how, values), wrong}
    end
  end

  defp keep(_name, _how, []), do: %{}
  defp keep(name, how, values) when how in @several, do: %{name => values}
  defp keep(name, _how, [value]), do: %{name => value}

  defp unknown(line, kind) do
    said = Fix.near("#{a(kind)} has no line #{line.word}", line.word, words(kind))
    {line.number, said, needed?(kind, line.word)}
  end

  defp words(kind), do: Enum.map(lines(kind), &elem(&1, 1))

  defp a(:activity), do: "an activity"
  defp a(kind), do: "a #{kind}"

  # Whether a wrong line can be one that the thing needs, also when its word is not spelled right. The colon can be
  # missing too, eg in `ask Off`.
  defp needed?(kind, text) do
    [start | _value] = String.split(text, ":", parts: 2)
    tokens = String.split(start)

    Enum.any?(1..2, fn count ->
      near = tokens |> Enum.take(count) |> Enum.join(" ") |> Word.near(words(kind))
      Enum.any?(lines(kind), &(elem(&1, 1) == near and elem(&1, 0) in @needed[kind]))
    end)
  end

  # Each value of a line, or what is wrong with it. Most lines have one value.
  defp read_value(_how, %{value: []} = line),
    do: [{:error, "write a value after #{line.word}:, or take the line out", line.number}]

  defp read_value(:words, %{value: value} = line) when is_binary(value) do
    for word <- String.split(value, ","),
        word = String.trim(word),
        word != "",
        do: {:ok, word, line.number}
  end

  defp read_value(:words, line) do
    for one <- line.value do
      case one do
        %{item?: true, word: nil, value: value} when is_binary(value) ->
          {:ok, value, one.number}

        _another ->
          {:error, "write only a word here, or all words after #{line.word}: with commas",
           one.number}
      end
    end
  end

  defp read_value(how, %{value: value} = line) when how in [:pairs, :steps] and is_binary(value),
    do: [
      {:error, "write each one on a line of its own below this one, like this: #{example(how)}",
       line.number}
    ]

  defp read_value(how, line) when how in [:pairs, :steps] do
    for one <- line.value do
      if is_binary(one.word) and is_binary(one.value) and one.item? == (how == :steps),
        do: {:ok, {one.word, one.value}, one.number},
        else: {:error, "write this line like this: #{example(how)}", one.number}
    end
  end

  defp read_value(:entities, line) do
    for result <- read_value(:words, line) do
      with {:ok, text, number} <- result, do: single(:entity, text, line.word, number)
    end
  end

  defp read_value(how, %{value: value} = line) when is_binary(value),
    do: [single(how, value, line.word, line.number)]

  defp read_value(_how, line),
    do: [{:error, "write the value on the same line, after #{line.word}:", line.number}]

  defp example(:pairs), do: "HDMI 1: TV Box"
  defp example(:steps), do: "- tv: On"

  defp single(:text, text, _word, number), do: {:ok, text, number}

  defp single(:remote, text, word, number) do
    with {:ok, entity, number} <- single(:entity, text, word, number) do
      if String.starts_with?(entity, "remote."),
        do: {:ok, entity, number},
        else: {:error, "a hub is a remote in Home Assistant, eg remote.living_room", number}
    end
  end

  defp single(:entity, text, _word, number) do
    entity = String.downcase(text)

    cond do
      not entity?(entity) ->
        {:error, "write an entity ID from Home Assistant, eg light.living_room_lamp", number}

      entity != text ->
        said = "write the entity ID in small letters, like this: #{entity}"
        {:error, {said, {:word, text, entity}}, number}

      true ->
        {:ok, entity, number}
    end
  end

  defp single(:time, text, word, number) do
    with [_all, count, unit] <- Regex.run(~r/^([1-9][0-9]{0,3}) ?([a-z]+)$/, Word.plain(text)),
         {:ok, seconds} <- Map.fetch(@seconds, unit) do
      {:ok, String.to_integer(count) * seconds, number}
    else
      _no_time ->
        {:error, "write a number and minutes or hours, like this: #{word}: 90 minutes", number}
    end
  end

  defp single(:count, text, word, number) do
    if text =~ ~r/^[0-9]$/,
      do: {:ok, String.to_integer(text), number},
      else: {:error, "write a number from 0 to 9, like this: #{word}: 3", number}
  end

  defp single(:moment, text, word, number) do
    with [_all, seconds] <- Regex.run(~r/^([0-9](?:\.[0-9]+)?) ?seconds?$/, Word.plain(text)),
         {seconds, ""} <- Float.parse(seconds) do
      {:ok, seconds, number}
    else
      _no_moment -> {:error, "write a number of seconds, like this: #{word}: 0.2 seconds", number}
    end
  end

  defp single(:yes_or_no, text, _word, number) do
    case Word.plain(text) do
      "yes" -> {:ok, true, number}
      "no" -> {:ok, false, number}
      _another_word -> {:error, "write yes or no", number}
    end
  end

  defp single(:address, text, word, number) do
    case URI.new(text) do
      {:ok, %{scheme: scheme, host: "" <> host}}
      when scheme in ["http", "https"] and host != "" ->
        {:ok, text, number}

      _no_address ->
        {:error,
         "write the address that opens Home Assistant in a browser, like this: #{word}: http://homeassistant.local",
         number}
    end
  end

  defp entity?(text), do: text =~ ~r/^[a-z][a-z0-9_]*\.[a-z0-9_]+$/
end
