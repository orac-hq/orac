defmodule Orac.Claude.Stream do
  @moduledoc """
  Puts an answer of the Claude API together from the bytes in which it comes.

  The API sends an answer as events with an empty line between them. The bytes can end anywhere, also in the middle
  of an event or of a letter. The events make up the blocks of the answer: its text, its calls of tools, and its
  thinking. The app sends the blocks back with the next message, and the API checks that nobody changed what Claude thought.
  So a block keeps all that it came with, also what this module does not know.

  When Claude has to decline a message, a second Claude can take over, also in the middle of the answer. A block of the type
  `fallback` stands at that place. The text before it stays, because the second one goes on from there. What the first one
  thought or began to call goes, because the API does not take that back.

  The events are those of version 2026-10-21 of the API. It can get new ones, and those change nothing here.
  """

  defstruct rest: "",
            blocks: %{},
            inputs: %{},
            stop_reason: nil,
            usage: %{},
            written: 0,
            result: nil

  # The blocks that count only for the Claude that wrote them.
  @its_own ~w(thinking redacted_thinking tool_use)

  # The input of these comes in pieces: a call of a tool, and a search of the web that the API does itself.
  @calls ~w(tool_use server_tool_use)

  # A token has three or four letters of English, as a rule.
  @bytes_in_a_token 3

  @type t :: %__MODULE__{}

  @typedoc "The answer, or what the API says is wrong, eg `%{\"type\" => \"overloaded_error\"}`."
  @type result :: {:ok, Orac.Claude.answer()} | {:error, map()}

  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "Takes in the next bytes. Gives the pieces of text in them, and an empty piece for a part of something else."
  @spec add(t(), binary()) :: {[String.t()], t()}
  def add(stream, bytes) do
    {events, [rest]} =
      (stream.rest <> bytes) |> :binary.split(["\n\n", "\r\n\r\n"], [:global]) |> Enum.split(-1)

    Enum.flat_map_reduce(events, %{stream | rest: rest}, fn event, stream ->
      case data(event) do
        "" -> {[], stream}
        data -> take(stream, Jason.decode!(data))
      end
    end)
  end

  @doc "The whole answer or the fault, and `nil` as long as neither is there."
  @spec result(t()) :: result() | nil
  def result(stream), do: stream.result

  @doc """
  How many tokens the answer has used until now, as the API counts them, eg `"output_tokens"`.

  The API says at the start how many it read, and only at the end how many Claude wrote. Until then, that number is an
  estimate from the length of what came. What Claude thinks comes without its words, so the estimate is too low by that.
  """
  @spec usage(t()) :: %{String.t() => term()}
  def usage(%{usage: usage, written: 0}), do: usage

  def usage(%{usage: usage, written: bytes}) do
    estimate = tokens(bytes)
    Map.update(usage, "output_tokens", estimate, &max(&1, estimate))
  end

  @doc "About how many tokens so many bytes of text are. It is too many rather than too few."
  @spec tokens(non_neg_integer()) :: pos_integer()
  def tokens(bytes), do: div(bytes, @bytes_in_a_token) + 1

  @doc "The Claude that took over from the first one, eg `\"claude-opus-5-5\"`, or `nil`."
  @spec second(t()) :: String.t() | nil
  def second(%{blocks: blocks}) do
    blocks
    |> Enum.sort(:desc)
    |> Enum.find_value(fn {_index, block} -> took_over?(block) && block["to"]["model"] end)
  end

  defp took_over?(block), do: block["type"] == "fallback"

  # An event has its name in a line of its own. The data has that name too, so only the data counts.
  defp data(event) do
    lines = :binary.split(event, ["\r\n", "\n"], [:global])
    Enum.join(for("data:" <> data <- lines, do: data), "\n")
  end

  defp take(stream, %{"type" => "message_start", "message" => message}),
    do: {[], %{stream | usage: Map.get(message, "usage", %{})}}

  defp take(stream, %{"type" => "content_block_start", "index" => index, "content_block" => block}),
       do: {[""], put_in(stream.blocks[index], block)}

  defp take(stream, %{"type" => "content_block_delta", "index" => index, "delta" => delta}),
    do: {[piece(delta)], grow(stream, index, delta)}

  defp take(stream, %{"type" => "message_delta", "delta" => delta} = event) do
    # Each number counts from the start of the answer. The API can say null for one that did not change.
    usage =
      Map.merge(stream.usage, event["usage"] || %{}, fn _name, before, now -> now || before end)

    stop_reason = delta["stop_reason"] || stream.stop_reason
    {[], %{stream | stop_reason: stop_reason, usage: usage, written: 0}}
  end

  defp take(stream, %{"type" => "message_stop"}) do
    content =
      for {index, block} <- Enum.sort(stream.blocks), do: with_input(stream, index, block)

    result = {:ok, %{content: to_send_back(content), stop_reason: stream.stop_reason}}
    {[], %{stream | result: result}}
  end

  defp take(stream, %{"type" => "error", "error" => error}),
    do: {[], %{stream | result: {:error, error}}}

  defp take(stream, _a_ping_or_a_new_event), do: {[], stream}

  defp piece(%{"type" => "text_delta", "text" => text}), do: text
  defp piece(_no_text), do: ""

  defp grow(stream, index, %{"type" => "text_delta", "text" => text}),
    do: stream |> append(index, "text", text) |> longer(text)

  defp grow(stream, index, %{"type" => "thinking_delta", "thinking" => text}),
    do: stream |> append(index, "thinking", text) |> longer(text)

  defp grow(stream, index, %{"type" => "signature_delta", "signature" => signature}),
    do: put_in(stream.blocks[index]["signature"], signature)

  # Each one names a page from which the text of this block is.
  defp grow(stream, index, %{"type" => "citations_delta", "citation" => citation}),
    do: update_in(stream.blocks[index]["citations"], &((&1 || []) ++ [citation]))

  defp grow(stream, index, %{"type" => "input_json_delta", "partial_json" => json}) do
    inputs = Map.update(stream.inputs, index, json, &(&1 <> json))
    longer(%{stream | inputs: inputs}, json)
  end

  defp grow(stream, _index, _a_new_kind), do: stream

  defp append(stream, index, field, text),
    do: update_in(stream.blocks[index], &Map.update(&1, field, text, fn old -> old <> text end))

  defp longer(stream, piece), do: %{stream | written: stream.written + byte_size(piece)}

  defp to_send_back(content) do
    {second, first} = content |> Enum.reverse() |> Enum.split_while(&(not took_over?(&1)))
    answered = for %{"tool_use_id" => id} <- content, do: id

    left_over? =
      &(&1["type"] in @its_own or
          (&1["type"] == "server_tool_use" and &1["id"] not in answered))

    Enum.reverse(second ++ Enum.reject(first, left_over?))
  end

  # The input of a call comes as pieces of JSON. It is whole unless the answer got too long in the middle of it, and a tool
  # with no input can have no piece at all. The reason for the end does not say that: the smaller Claude can also end its turn
  # with a whole call.
  defp with_input(%{inputs: inputs}, index, %{"type" => type} = block) when type in @calls do
    case inputs |> Map.get(index, "") |> Jason.decode() do
      {:ok, input} -> Map.put(block, "input", input)
      {:error, _nothing_or_a_part} -> block
    end
  end

  defp with_input(_stream, _index, block), do: block
end
