defmodule Orac.House.Line do
  @moduledoc """
  The keys for one device that has a remote of its own in Home Assistant, eg a Roku or an Apple TV. They go out one at a time. A text
  that a person typed for that device goes out in the same line, and here it is a key like the others.

  A Roku can hang and take no key for a minute. Home Assistant gives each key 5 seconds, one after
  the other, and nobody can take back a key that waits there. When such a Roku wakes up, the old keys go out,
  and the menu moves by itself. So the next key waits here until Home Assistant is done with the one before it,
  and a key that waits too long goes out no more.

  A Roku adds a text to the last one, and a person wants the new one alone. So a new text goes out with the keys that take
  the last one away. One of those keys too many can leave the search. The line knows what went out, and in which order. So
  it counts the letters of the last text, and it forgets them as soon as anything else goes out, or when that text failed.
  `Orac.House.Server` says when they count no more for another reason.

  A line knows no time. `Orac.House.Server` sends the keys, and it says when a time is over.
  """

  alias Orac.{HomeAssistant, House.Keyboard}

  # A text can be a password. So `inspect/1` does not show how long the last one was.
  @derive {Inspect, except: [:typed]}
  defstruct out: nil, waiting: [], typed: nil

  @typedoc """
  A key. `id` is its own name, so that a time that is over finds it. `asker` is who wants to hear that the
  device did not take it. `late?` says that it had no answer in time.
  """
  @type key :: %{id: reference(), action: HomeAssistant.action(), asker: term(), late?: boolean()}

  @typedoc """
  The key that Home Assistant has now, and the ones behind it, in order. `typed` is there while a text is the last thing
  that went out: the `id` of that key, and how many letters it added.
  """
  @type t :: %__MODULE__{
          out: key() | nil,
          waiting: [key()],
          typed: %{id: reference(), letters: pos_integer()} | nil
        }

  @typedoc """
  What becomes of a key. It goes out, or it waits. It is done when Home Assistant is. It is late when it has no
  answer in time, and the device can still take it. It failed when Home Assistant refused it, when it waited too
  long, or when its answer does not come any more.
  """
  @type step :: {:goes_out | :waits | :done | :late | :failed, key()}

  @doc "Whether Home Assistant still has a key for this device."
  @spec busy?(t()) :: boolean()
  def busy?(line), do: line.out != nil

  @doc "Takes in a key."
  @spec add(t(), key()) :: {[step()], t()}
  def add(%{out: nil} = line, key), do: go_out(line, key)
  def add(line, key), do: {[{:waits, key}], %{line | waiting: line.waiting ++ [key]}}

  @doc "Takes in that Home Assistant is done with an action, or that it refused it."
  @spec answer(t(), HomeAssistant.action(), :done | :refused) :: {[step()], t()}
  def answer(%{out: %{action: action} = key} = line, action, :done) do
    {steps, line} = next(line)
    {[{:done, key} | steps], line}
  end

  def answer(%{out: %{action: action}} = line, action, :refused), do: fail(line)
  def answer(line, _an_older_action, _result), do: {[], line}

  @doc """
  Takes in that a time of a key is over:

  - `:key_waits`: a key that still waits goes out no more;
  - `:key_answer`: a key that is out and has no answer yet is late;
  - `:key_lost`: the answer of that key does not come any more, so the next one goes out;
  - `:text_counts`: a person can have used another remote since that text, so its letters count no more.
  """
  @spec time_over(t(), :key_waits | :key_answer | :key_lost | :text_counts, reference()) ::
          {[step()], t()}
  def time_over(%{out: %{id: id} = key} = line, :key_answer, id) do
    key = %{key | late?: true}
    {[{:late, key}], %{line | out: key}}
  end

  def time_over(%{out: %{id: id}} = line, :key_lost, id), do: fail(line)

  def time_over(line, :key_waits, id) do
    {too_long, waiting} = Enum.split_with(line.waiting, &(&1.id == id))
    {failed(too_long), %{line | waiting: waiting}}
  end

  def time_over(%{typed: %{id: id}} = line, :text_counts, id), do: {[], forget_text(line)}
  def time_over(line, _time, _a_key_that_is_done), do: {[], line}

  @doc "Takes in that the last text is probably not in front any more."
  @spec forget_text(t()) :: t()
  def forget_text(line), do: %{line | typed: nil}

  @doc "Takes in that no answer comes any more, because the link to Home Assistant ended."
  @spec clear(t()) :: {[step()], t()}
  def clear(line), do: {failed(List.wrap(line.out) ++ line.waiting), %__MODULE__{}}

  # Nobody knows how much of a text that failed is there.
  defp fail(%{out: key} = line) do
    {steps, line} = line |> forget_text() |> next()
    {failed([key]) ++ steps, line}
  end

  defp failed(keys), do: for(key <- keys, do: {:failed, key})

  defp next(%{waiting: []} = line), do: {[], %{line | out: nil}}

  defp next(%{waiting: [key | later]} = line), do: go_out(%{line | waiting: later}, key)

  defp go_out(%{typed: typed} = line, %{action: action} = key) do
    key = if typed, do: %{key | action: Keyboard.in_place(action, typed.letters)}, else: key
    letters = Keyboard.letters(action)
    {[{:goes_out, key}], %{line | out: key, typed: letters && %{id: key.id, letters: letters}}}
  end
end
