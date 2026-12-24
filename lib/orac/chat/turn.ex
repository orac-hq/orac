defmodule Orac.Chat.Turn do
  @moduledoc """
  One message of the person, and all that Claude does about it.

  Claude can answer with calls of its tools. The app does them, and Claude answers again. This module keeps what goes
  to Claude in the shape that its API wants:

  - The conversation only grows. Each answer goes back whole, as it came.
  - The results of all calls of an answer go back together, in the order of the calls, whatever the app did first.

  It also counts. So one message of the person cannot run on for ever, press key after key, or make a room very loud.
  """

  alias Orac.Chat.{Call, Prompt}
  alias Orac.House.{Room, State}

  @most_answers 8
  @most_keys 30

  # As many as one long press on the page gives.
  @most_louder State.repeats(:volume_up) + 1

  @enforce_keys [:before, :messages]
  defstruct [
    :before,
    :messages,
    content: [],
    calls: [],
    results: %{},
    answers: 0,
    keys: 0,
    louder: 0
  ]

  @typedoc """
  - `before`: the conversation before this message.
  - `messages`: the conversation as it goes to Claude.
  - `content`: the answer whose calls the app does now, with the `calls` that wait, and the `results` that are there.
  - `answers`, `keys`, `louder`: how many answers with calls, keys and presses for louder this message had so far.
  """
  @type t :: %__MODULE__{
          before: [map()],
          messages: [map()],
          content: [map()],
          calls: [Call.t()],
          results: %{String.t() => map()},
          answers: non_neg_integer(),
          keys: non_neg_integer(),
          louder: non_neg_integer()
        }

  @doc "Begins a turn: what was said before, and the message of the person."
  @spec new([map()], [map()]) :: t()
  def new(before, content),
    do: %__MODULE__{before: before, messages: before ++ [%{role: "user", content: content}]}

  @doc "Takes in an answer that has calls."
  @spec take(t(), [map()], [Room.t()]) :: t()
  def take(turn, content, rooms) do
    calls = for %{"type" => "tool_use"} = block <- content, do: Call.read(block, rooms)

    %{
      turn
      | content: content,
        calls: Call.in_order(calls),
        results: %{},
        answers: turn.answers + 1
    }
  end

  @doc "The next call to do."
  @spec next(t()) :: {Call.t(), t()} | :none
  def next(%{calls: []}), do: :none
  def next(%{calls: [call | calls]} = turn), do: {call, %{turn | calls: calls}}

  @doc "Counts the keys of a call, or says that they are too many for one message."
  @spec count(t(), Call.t()) :: {:ok, t()} | {:error, Prompt.outcome()}
  def count(turn, %{keys: keys}) do
    turn = %{
      turn
      | keys: turn.keys + length(keys),
        louder: turn.louder + Enum.count(keys, &(&1 == :volume_up))
    }

    cond do
      turn.keys > @most_keys -> {:error, {:limit, :all, @most_keys}}
      turn.louder > @most_louder -> {:error, {:limit, :volume_up, @most_louder}}
      true -> {:ok, turn}
    end
  end

  @doc "Keeps what became of a call."
  @spec result(t(), Call.t(), Prompt.outcome()) :: t()
  def result(turn, %{id: id}, outcome),
    do: put_in(turn.results[id], Prompt.result(id, outcome))

  @doc "Gives each call that still waits this same end."
  @spec leave(t(), Prompt.outcome()) :: t()
  def leave(turn, outcome),
    do: Enum.reduce(turn.calls, %{turn | calls: []}, &result(&2, &1, outcome))

  @doc "Puts the answer and the results of its calls into the conversation. Each call needs its result by then."
  @spec close(t()) :: t()
  def close(turn) do
    results =
      for %{"type" => "tool_use", "id" => id} <- turn.content, do: Map.fetch!(turn.results, id)

    %{turn | messages: turn.messages ++ [answer(turn.content), %{role: "user", content: results}]}
  end

  @doc "Whether Claude can go on after its calls."
  @spec more?(t()) :: boolean()
  def more?(turn), do: turn.answers < @most_answers

  @doc "The conversation after the last answer of the turn. An answer can have nothing in it to keep."
  @spec finish(t(), [map()]) :: [map()]
  def finish(turn, content) do
    case answer(content) do
      %{content: []} -> turn.messages
      answer -> turn.messages ++ [answer]
    end
  end

  @doc """
  The conversation after a turn that broke off.

  What the app did stays in it, so that Claude knows of it later. With nothing done, the message of the person goes
  too, and they can say it again.
  """
  @spec break_off(t()) :: [map()]
  def break_off(%{answers: 0} = turn), do: turn.before
  def break_off(turn), do: turn.messages

  # The API can give two things that it does not take back: a text with nothing in it, and thinking at the end.
  defp answer(content) do
    content =
      content
      |> Enum.reject(&match?({"text", ""}, {&1["type"], String.trim(&1["text"] || "")}))
      |> Enum.reverse()
      |> Enum.drop_while(&(&1["type"] in ["thinking", "redacted_thinking"]))
      |> Enum.reverse()

    %{role: "assistant", content: content}
  end
end
