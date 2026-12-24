defmodule Orac.Chat.Turn do
  @moduledoc """
  One message of the person, and all that Claude does about it.

  Claude can answer with calls of its tools. The app does them, and Claude answers again. This module keeps what goes
  to Claude in the shape that its API wants:

  - The conversation only grows. Each answer goes back whole, as it came.
  - The results of all calls of an answer go back together, in the order of the calls, whatever the app did first.

  It also counts. So one message of the person cannot run on for ever, press key after key, or make a room very loud.

  A person who speaks hears what was done, in one answer or with a question of the app. Until then, this module keeps it.
  """

  alias Orac.Chat.{Aloud, Call, Prompt}
  alias Orac.House.{Room, State}

  @most_answers 8
  @most_keys 30

  # As many as one long press on the page gives.
  @most_louder State.repeats(:volume_up) + 1

  @enforce_keys [:before, :person, :messages]
  defstruct [
    :before,
    :person,
    :messages,
    content: [],
    calls: [],
    results: %{},
    did: [],
    text: "",
    goes_on?: false,
    answers: 0,
    keys: 0,
    louder: 0
  ]

  @typedoc """
  - `before`: the conversation before this message.
  - `person`: who said it, and in which room.
  - `messages`: the conversation as it goes to Claude.
  - `content`: the answer whose calls the app does now, with the `calls` that wait, and the `results` that are there.
  - `did`: what became of each call since the person last heard of it.
  - `text`: what Claude said in its last answer, if the person has not heard it. It is empty when that has no words.
  - `goes_on?`: whether Claude has to see the results of this answer. Without that, the app can say itself what came of them.
  - `answers`, `keys`, `louder`: how many answers with calls, keys and presses for louder this message had so far.
  """
  @type t :: %__MODULE__{
          before: [map()],
          person: Call.person(),
          messages: [map()],
          content: [map()],
          calls: [Call.t()],
          results: %{String.t() => map()},
          did: Aloud.did(),
          text: String.t(),
          goes_on?: boolean(),
          answers: non_neg_integer(),
          keys: non_neg_integer(),
          louder: non_neg_integer()
        }

  @doc "Begins a turn: what was said before, and the message of this person."
  @spec new([map()], Call.person(), [map()]) :: t()
  def new(before, person, content) do
    messages = before ++ [%{role: "user", content: content}]
    %__MODULE__{before: before, person: person, messages: messages}
  end

  @doc "Takes in an answer that has calls."
  @spec take(t(), [map()], [Room.t()]) :: t()
  def take(turn, content, rooms) do
    calls = for %{"type" => "tool_use"} = block <- content, do: Call.read(block, rooms)

    %{
      turn
      | content: content,
        calls: Call.in_order(calls, turn.person),
        results: %{},
        text: text(content),
        goes_on?: false,
        answers: turn.answers + 1
    }
  end

  # A dash alone is no word. With that, Claude says that nobody spoke to it.
  defp text(content) do
    text = for %{"type" => "text", "text" => text} <- content, into: "", do: text
    if text =~ ~r/[\p{L}\p{N}]/u, do: String.trim(text), else: ""
  end

  @doc "The next call to do."
  @spec next(t()) :: {Call.t(), t()} | :none
  def next(%{calls: []}), do: :none
  def next(%{calls: [call | calls]} = turn), do: {call, %{turn | calls: calls}}

  @doc """
  The calls that one question can be about, with this one first. The others still wait.

  Nobody wants to hear a question for each room after "Turn everything off". So by voice, all rooms that can only go off
  after a yes come together.
  """
  @spec together(t(), Call.t()) :: {[Call.t()], t()}
  def together(%{person: {:page, _room_id}} = turn, call), do: {[call], turn}

  def together(turn, call) do
    also? = &(Call.room_off?(&1) and Call.asks?(&1, turn.person))

    if Call.room_off?(call) do
      {same, others} = Enum.split_with(turn.calls, also?)
      {[call | same], %{turn | calls: others}}
    else
      {[call], turn}
    end
  end

  @doc "Puts these calls in front again. The person said yes to them."
  @spec confirm(t(), [Call.t()]) :: t()
  def confirm(turn, calls),
    do: %{turn | calls: for(call <- calls, do: %{call | yes?: true}) ++ turn.calls}

  @doc "Whether the person has to say yes to one of the calls that still wait."
  @spec asks_later?(t()) :: boolean()
  def asks_later?(turn), do: Enum.any?(turn.calls, &Call.asks?(&1, turn.person))

  @doc "Counts the keys of a call, or says that they are too many for one message."
  @spec count(t(), Call.t()) :: {:ok, t()} | {:error, Prompt.outcome()}
  # They were counted before the question.
  def count(turn, %{yes?: true}), do: {:ok, turn}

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
  def result(%{person: {medium, _room_id}} = turn, %{id: id} = call, outcome) do
    %{
      turn
      | results: Map.put(turn.results, id, Prompt.result(id, outcome, medium)),
        did: turn.did ++ [{call, outcome}],
        goes_on?: turn.goes_on? or not Aloud.knows?(outcome)
    }
  end

  @doc "The person has heard what was done, and what Claude said."
  @spec told(t()) :: t()
  def told(turn), do: %{turn | did: [], text: ""}

  @doc "Gives each of these calls the same end."
  @spec results(t(), [Call.t()], Prompt.outcome()) :: t()
  def results(turn, calls, outcome), do: Enum.reduce(calls, turn, &result(&2, &1, outcome))

  @doc "Gives each call that still waits this same end."
  @spec leave(t(), Prompt.outcome()) :: t()
  def leave(turn, outcome), do: results(%{turn | calls: []}, turn.calls, outcome)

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

  @doc "Takes in the last answer of the turn. It can have nothing in it to keep."
  @spec finish(t(), [map()]) :: t()
  def finish(turn, content) do
    turn = %{turn | text: text(content)}

    case answer(content) do
      %{content: []} -> turn
      answer -> %{turn | messages: turn.messages ++ [answer]}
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
