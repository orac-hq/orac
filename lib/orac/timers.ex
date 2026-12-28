defmodule Orac.Timers do
  @moduledoc """
  The timers of Home Assistant, for a person who speaks.

  A timer belongs to the device that heard the person. At its end, a voice device rings, and a phone gets a message. Not every
  device can take one. A new start of Home Assistant forgets them all.

  Home Assistant has the timers of the whole house in one list. To change one, it wants its name, its first length and its
  device. So Orac reads the list, finds the timer that the person means, and sends these three. The timers of the person's own
  device count first. When two have the same name and the same length, nobody can say which one, and Orac changes neither.

  A name can say what somebody does at home. So the log says what happened to a timer, and never its name.
  """

  require Logger

  alias Orac.Chat.Order.Lengths
  alias Orac.Chat.Sentence
  alias Orac.HomeAssistant
  alias Orac.House.TypedText

  @typedoc """
  What the person wants.

  - `do`: `:start` one, `:add` time or `:take_off` some, `:change_to` so long from now, and so on. When there is no timer to
    change, that one starts. `:stop_all` is for each timer of their own device. Only when that one has none, it is for those of
    the whole house. `:time_left` is for somebody who asks for it, and `:list` for somebody who can think of another timer than the
    one that is there.
  - `seconds`: how long, or how much. It is 0 where that means nothing.
  - `name`: of a new timer, what it is for, eg `"pasta"`. Of another one, its name or its length, eg `"10 minutes"`.
  """
  @type wish :: %{
          do:
            :start
            | :time_left
            | :list
            | :add
            | :take_off
            | :change_to
            | :pause
            | :go_on
            | :stop
            | :stop_all,
          seconds: non_neg_integer(),
          name: String.t() | nil
        }

  @typedoc "What heard the person: its device in Home Assistant, if it has one, and whether it can ring. A phone cannot."
  @type heard_by :: %{
          :device => String.t() | nil,
          :rings? => boolean(),
          optional(atom()) => term()
        }

  @typedoc """
  - `name`: the name that Home Assistant has. `called` is the one that a person gave it, or `nil` when it only says the length.
  - `length`: with how many seconds it began. `left` is how many it still has.
  """
  @type timer :: %{
          name: String.t(),
          called: String.t() | nil,
          length: pos_integer(),
          left: non_neg_integer(),
          runs?: boolean(),
          device: String.t()
        }

  @typedoc """
  What came of a wish. Each timer is as it is after that.

  - `{:started, timer, ending, beside}`: `ending` is `:rings`, or `:message` on a phone. `beside` are the others that this device
    has under the same name.
  - `{:left, timers}`: how long they still have is what the person asked for. `{:there, timers}`: these are there.
  - `{:stopped, stopped}`: `failed` says how many did not stop, and `others` how many go on, on another device.
  - `{:already, timers}`: they were paused already, or they went on already.
  - `{:too_much, timer}`: the person wants to take off all that is left, or more. So nothing changed.
  - `{:which, timers}`: it can be each of these. `{:alike, timers}`: it can be each of these, and nobody can say which one.
  - `{:not_there, timers}`: no timer goes by that name, and these are there. `:none`: there is no timer at all.
  - `{:error, trouble}`: `:cannot` is a device that takes no timer. After `:no_answer`, nothing changed.
  """
  @type result ::
          {:started, timer(), :rings | :message, beside :: [timer()]}
          | {:left | :there, [timer(), ...]}
          | {:changed | :paused | :goes_on | :too_much, timer()}
          | {:stopped, %{timers: [timer()], failed: non_neg_integer(), others: non_neg_integer()}}
          | {:already | :which | :alike | :not_there, [timer(), ...]}
          | :none
          | {:error, trouble()}

  @type trouble ::
          :cannot
          | :no_answer
          | :not_started
          | :not_changed
          | :perhaps_not_started
          | :perhaps_not_changed

  @typedoc "Uses an intent, as `Orac.HomeAssistant.intent/3` does."
  @type intent :: (String.t(), map(), String.t() | nil -> {:ok, map()} | {:error, term()})

  # One with less than this can be gone before Home Assistant hears what Orac wants. For a pause, it would then take another one.
  @ends_now 2

  @numbers ~w(one two three four five six seven eight nine ten eleven twelve)

  # In a name, these say nothing.
  @small_words ~w(the my our a an for timer timers)

  # But "a" is a name itself at the end, and behind one of these, eg in "timer A" and "the A timer".
  @before_a_name ~w(the my our timer timers)

  @doc "Does what the person wants."
  @spec carry_out(wish(), heard_by(), intent()) :: result()
  def carry_out(wish, heard_by, intent \\ &HomeAssistant.intent/3)

  def carry_out(%{do: :start}, %{device: nil}, _intent), do: {:error, :cannot}

  def carry_out(%{do: :start} = wish, %{device: device, rings?: rings?}, intent) do
    timer = new(wish, device)
    beside = beside(timer, intent)

    case intent.("HassStartTimer", %{name: hidden(timer), seconds: timer.length}, device) do
      {:ok, _it_runs} ->
        Logger.info("A timer began, for #{timer.length} seconds")
        {:started, timer, if(rings?, do: :rings, else: :message), beside}

      {:error, trouble} ->
        if HomeAssistant.takes_no_timer?(trouble) do
          Logger.info("The device that heard the person cannot take a timer")
          {:error, :cannot}
        else
          failed(trouble)
          {:error, :not_started}
        end
    end
  end

  def carry_out(wish, %{device: device} = heard_by, intent) do
    with {:ok, timers} <- read(device, intent) do
      {own, others} = Enum.split_with(timers, &(&1.device == device))

      cond do
        timers != [] -> carry_out(%{wish | name: name(wish.name)}, own, others, intent)
        wish.do == :change_to -> carry_out(%{wish | do: :start}, heard_by, intent)
        true -> :none
      end
    end
  end

  @doc "Whether a timer runs or waits on the device that heard the person, as far as anybody knows."
  @spec here?(heard_by(), intent()) :: boolean()
  def here?(%{device: device}, intent \\ &HomeAssistant.intent/3) do
    case read(device, intent) do
      {:ok, timers} -> Enum.any?(timers, &(&1.device == device))
      {:error, :no_answer} -> false
    end
  end

  @doc "What to say when nobody knows what came of it, because Home Assistant hangs."
  @spec no_answer(wish()) :: {:error, trouble()}
  def no_answer(%{do: :start}), do: {:error, :perhaps_not_started}
  def no_answer(%{do: what}) when what in [:time_left, :list], do: {:error, :no_answer}
  def no_answer(_a_change), do: {:error, :perhaps_not_changed}

  @doc "A length of time in words, eg `\"ten minutes\"` or `\"one hour and 30 minutes\"`."
  @spec in_words(seconds :: pos_integer()) :: String.t()
  def in_words(seconds) do
    minutes = div(seconds, 60)

    parts = [
      {div(minutes, 60), "hour"},
      {rem(minutes, 60), "minute"},
      {rem(seconds, 60), "second"}
    ]

    case for {count, unit} when count > 0 <- parts, do: in_words(count, unit) do
      [one] -> one
      [one, another] -> "#{one} and #{another}"
      [one, another, last] -> "#{one}, #{another}, and #{last}"
    end
  end

  defp in_words(1, unit), do: "one #{unit}"
  defp in_words(count, unit), do: "#{number(count)} #{unit}s"

  @doc "Each timer that a result tells of."
  @spec in_result(result()) :: [timer()]
  def in_result({:started, timer, _ending, beside}), do: [timer | beside]
  def in_result({:stopped, %{timers: timers}}), do: timers
  def in_result({:error, _trouble}), do: []
  def in_result({_what_came_of_it, timers}), do: List.wrap(timers)
  def in_result(:none), do: []

  @doc """
  What a name says of a timer: only its length, in seconds, or the name that a person gave it. It is `nil` when it says nothing, eg "the
  timer".
  """
  @spec named(name :: String.t() | nil) :: {:length, pos_integer()} | {:name, String.t()} | nil
  def named(name) do
    with "" <> name <- name(name) do
      if seconds = length_in(name), do: {:length, seconds}, else: {:name, bare(name)}
    end
  end

  @doc "Whether two names mean the same timer, eg \"Eggs\" and \"my egg timer\", or \"10 minutes\" and \"ten minutes\"."
  @spec same_name?(String.t(), String.t()) :: boolean()
  def same_name?(name, another), do: names?(name, another) and names?(another, name)

  @doc "Whether these words have this name in them, eg \"pasta\" in \"Can the pasta have two more minutes?\""
  @spec names?(said :: String.t(), name :: String.t()) :: boolean()
  def names?(said, name) do
    said = telling_words(said)
    name |> telling_words() |> Enum.all?(fn word -> Enum.any?(said, &same_word?(&1, word)) end)
  end

  # "Eggs" is the same as "egg", and "Rosie's" is the one of Rosie. But "Jamie" is not "James", and "Kate" is not "Kat".
  defp same_word?(word, another) do
    [short, long] = Enum.sort_by([word, another], &String.length/1)
    long == short or (String.length(short) > 2 and long in [short <> "s", short <> "es"])
  end

  # The words of a name that tell its timer from the others, eg ["pasta"] for "the pasta timer". A name can say nothing.
  defp telling_words(name) do
    case Sentence.words(name) do
      # A name can be only a picture.
      [] -> String.split(name)
      words -> words |> Lengths.with_signs() |> String.split() |> without_small_words()
    end
  end

  defp without_small_words([]), do: []
  defp without_small_words(["a"]), do: ["a"]

  defp without_small_words([word, "a" | words]) when word in @before_a_name,
    do: ["a" | without_small_words(words)]

  defp without_small_words([word | words]) when word in @small_words,
    do: without_small_words(words)

  defp without_small_words([word | words]), do: [word | without_small_words(words)]

  @doc "A number as a person hears it, eg `\"two\"`. From 13 on, it stays in digits."
  @spec number(pos_integer()) :: String.t()
  def number(count), do: Enum.at(@numbers, count - 1, "#{count}")

  @doc """
  Whether a person says the same again with the other wish. They can give the name only once. To stop all timers is for each single one
  too.
  """
  @spec same?(wish(), wish()) :: boolean()
  def same?(%{do: :stop}, %{do: :stop_all}), do: true

  def same?(wish, other) do
    {wish.do, wish.seconds} == {other.do, other.seconds} and
      (nil in [wish.name, other.name] or same_name?(wish.name, other.name))
  end

  # ---- The list of Home Assistant

  # The ones that end first come first.
  defp read(device, intent) do
    case intent.("HassTimerStatus", %{}, device) do
      {:ok, %{"timers" => timers}} ->
        timers = for timer <- timers, timer = timer(timer), not ends_now?(timer), do: timer
        {:ok, Enum.sort_by(timers, & &1.left)}

      {:error, trouble} ->
        Logger.warning("Home Assistant does not say which timers it has: #{inspect(trouble)}")
        {:error, :no_answer}
    end
  end

  defp timer(%{"name" => name, "device_id" => device, "is_active" => runs?} = timer) do
    %{"start_hours" => hours, "start_minutes" => minutes, "start_seconds" => seconds} = timer
    length = hours * 3_600 + minutes * 60 + seconds

    %{
      name: name,
      called: called(name, length),
      length: length,
      left: timer["total_seconds_left"],
      runs?: runs?,
      device: device
    }
  end

  defp ends_now?(%{runs?: runs?, left: left}), do: runs? and left < @ends_now

  # The name that a person gave a timer. One that only says its length is none.
  defp called(name, length) do
    name = name(name)
    if name && length_in(name) != length, do: name |> bare() |> Sentence.capital()
  end

  # "The timer" is no name.
  defp name(nil), do: nil
  defp name(name), do: if(telling_words(name) != [], do: name)

  # ---- A new one

  # The message on a phone has the name of the timer. So one that has none gets its length, eg "Ten minutes".
  defp new(%{seconds: seconds, name: name}, device) do
    called = if name && length_in(name) == nil, do: called(name, seconds)

    %{
      name: called || Sentence.capital(in_words(seconds)),
      called: called,
      length: seconds,
      left: seconds,
      runs?: true,
      device: device
    }
  end

  # "Set the pasta timer to ten minutes" can also mean the one that runs. So the person has to hear that there are two now.
  defp beside(%{called: nil}, _intent), do: []

  defp beside(%{called: name, device: device}, intent) do
    case read(device, intent) do
      {:ok, timers} ->
        Enum.filter(timers, &(&1.device == device and same_name?(&1.name, name)))

      {:error, :no_answer} ->
        []
    end
  end

  # Orac says "The Pasta timer", so the two other words are no part of the name.
  defp bare(name), do: String.replace(name, ~r/\Athe\s+|\s+timer\z/iu, "")

  # ---- The others

  # Somebody who asks for no single one hears of each timer in the house.
  defp carry_out(%{do: :list}, own, others, _intent), do: {:there, own ++ others}
  defp carry_out(%{do: :time_left, name: nil}, own, others, _intent), do: {:left, own ++ others}

  defp carry_out(%{do: :time_left, name: name}, own, others, _intent) do
    case meant(name, own, others) do
      [] -> {:not_there, own ++ others}
      timers -> {:left, timers}
    end
  end

  defp carry_out(%{do: :stop_all}, own, [], intent), do: stop_the_house(own, intent)
  defp carry_out(%{do: :stop_all}, [], others, intent), do: stop_the_house(others, intent)

  defp carry_out(%{do: :stop_all}, own, others, intent) do
    {stopped, left} = Enum.split_with(own, &change("HassCancelTimer", &1, %{}, intent))
    stopped(stopped, length(left), length(others))
  end

  defp carry_out(%{do: what, name: name} = wish, own, others, intent) do
    timers = meant(name, own, others)

    case Enum.filter(timers, &ready?(&1, what)) do
      [] when timers == [] -> {:not_there, own ++ others}
      [] -> {:already, timers}
      [timer] -> carry_out_on(wish, timer, intent)
      several -> if alike?(several), do: {:alike, several}, else: {:which, several}
    end
  end

  defp ready?(timer, :pause), do: timer.runs?
  defp ready?(timer, :go_on), do: not timer.runs?
  defp ready?(_timer, _another_wish), do: true

  # Nobody knows a timer by its device.
  defp alike?(timers) do
    ways = for timer <- timers, do: {timer.called && telling_words(timer.called), timer.length}
    match?([_one], Enum.uniq(ways))
  end

  # The timers that the person can mean. One on another device counts only when their own one has none that fits.
  defp meant(name, own, others) do
    case fitting(name, own) do
      [] -> fitting(name, others)
      timers -> timers
    end
  end

  defp fitting(nil, timers), do: timers

  # "Egg" can run beside "Eggs". "The ten minute timer" is the one that has no other name. With none, it is each one that began
  # with ten minutes.
  defp fitting(name, timers) do
    length = length_in(name)
    by_name = Enum.filter(timers, &(&1.called != nil and same_name?(&1.called, name)))
    exactly = Enum.filter(by_name, &(telling_words(&1.called) == telling_words(name)))
    by_length = Enum.filter(timers, &(&1.length == length))
    no_name = Enum.filter(by_length, &(&1.called == nil))
    Enum.find([exactly, by_name, no_name, by_length], [], &(&1 != []))
  end

  # The length that a name says, eg 600 for "10 minutes" or "the ten-minute timer". It is `nil` when the name has other words. "One hour,
  # one minute, and one second" has two signs.
  defp length_in(name) do
    words = Enum.reject(telling_words(name), &(&1 == "and"))
    lengths = for "L" <> seconds <- words, do: String.to_integer(seconds)
    if words != [] and length(lengths) == length(words), do: Enum.sum(lengths)
  end

  # ---- One change

  defp carry_out_on(%{do: :stop}, timer, intent) do
    if change("HassCancelTimer", timer, %{}, intent),
      do: stopped([timer], 0, 0),
      else: {:error, :not_changed}
  end

  defp carry_out_on(%{do: :pause}, timer, intent) do
    if change("HassPauseTimer", timer, %{}, intent),
      do: done("A timer is paused", {:paused, %{timer | runs?: false}}),
      else: {:error, :not_changed}
  end

  defp carry_out_on(%{do: :go_on}, timer, intent) do
    if change("HassUnpauseTimer", timer, %{}, intent),
      do: done("A timer goes on", {:goes_on, %{timer | runs?: true}}),
      else: {:error, :not_changed}
  end

  defp carry_out_on(%{do: :add, seconds: more}, timer, intent),
    do: change_time(timer, timer.left + more, intent)

  # Home Assistant would end the timer, and it would ring at once.
  defp carry_out_on(%{do: :take_off, seconds: less}, %{left: left} = timer, _intent)
       when less >= left,
       do: {:too_much, timer}

  defp carry_out_on(%{do: :take_off, seconds: less}, timer, intent),
    do: change_time(timer, timer.left - less, intent)

  defp carry_out_on(%{do: :change_to, seconds: left}, timer, intent),
    do: change_time(timer, left, intent)

  # Home Assistant only takes how much more or less it is.
  defp change_time(%{left: before} = timer, left, intent) do
    done? =
      cond do
        left > before -> change("HassIncreaseTimer", timer, %{seconds: left - before}, intent)
        left < before -> change("HassDecreaseTimer", timer, %{seconds: before - left}, intent)
        true -> true
      end

    if done?,
      do: done("A timer has #{left} seconds left now", {:changed, %{timer | left: left}}),
      else: {:error, :not_changed}
  end

  defp stop_the_house(timers, intent) do
    case intent.("HassCancelAllTimers", %{}, nil) do
      {:ok, _all_are_gone} ->
        stopped(timers, 0, 0)

      {:error, trouble} ->
        failed(trouble)
        {:error, :not_changed}
    end
  end

  defp stopped([], _failed, _others), do: {:error, :not_changed}

  defp stopped(timers, failed, others) do
    done(
      "Timers stopped: #{length(timers)}",
      {:stopped, %{timers: timers, failed: failed, others: others}}
    )
  end

  defp done(line, result) do
    Logger.info(line)
    result
  end

  # The three that make it this timer and no other one. The device is the one that the timer runs on.
  defp change(what, timer, fields, intent) do
    fields = Map.merge(fields, %{name: hidden(timer), start_seconds: timer.length})

    case intent.(what, fields, timer.device) do
      {:ok, _done} ->
        true

      {:error, trouble} ->
        failed(trouble)
        false
    end
  end

  # `inspect/1` does not show it, so no log does.
  defp hidden(%{name: name}), do: %TypedText{text: name}

  defp failed(trouble),
    do: Logger.warning("Home Assistant did not do that with a timer: #{inspect(trouble)}")
end
