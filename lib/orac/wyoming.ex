defmodule Orac.Wyoming do
  @moduledoc """
  The protocol in which Home Assistant talks to a service for the voice (<https://github.com/OHF-Voice/wyoming>).

  Both sides send events over one connection. An event has a type, and it can have data. On the wire, it is a line of JSON
  with the type. That line also says how many bytes come behind it: first more of the data, as JSON too, and then a payload,
  eg a piece of a sound.
  """

  @typedoc "Only an event that brings a payload has a third part. Orac sends none like that."
  @type event ::
          {type :: String.t(), data :: map()}
          | {type :: String.t(), data :: map(), payload :: binary()}

  # In bytes, for one event. Nobody says so much in one go.
  @longest 65_536

  @doc "What Home Assistant calls its integration for the services with this protocol."
  @spec integration() :: String.t()
  def integration, do: "wyoming"

  @doc """
  Reads the events in these bytes. `rest` is the beginning of the next one. It goes in front of the bytes that come later.

  It gives `:error` for something else than an event, and for one that is too long.
  """
  @spec read(binary()) :: {:ok, [event()], rest :: binary()} | :error
  def read(bytes), do: read(bytes, [])

  defp read(bytes, events) do
    case first(bytes) do
      {:ok, event, rest} -> read(rest, [event | events])
      :more when byte_size(bytes) <= @longest -> {:ok, Enum.reverse(events), bytes}
      _wrong_or_too_long -> :error
    end
  end

  defp first(bytes) do
    with [line, behind] <- :binary.split(bytes, "\n"),
         {:ok, %{"type" => "" <> type} = line} <- Jason.decode(line),
         {:ok, more, behind} <- take(behind, line["data_length"] || 0),
         {:ok, payload, rest} <- take(behind, line["payload_length"] || 0),
         {:ok, data} <- data(line["data"] || %{}, more) do
      {:ok, if(payload == "", do: {type, data}, else: {type, data, payload}), rest}
    else
      # The end of it is still on its way.
      [_a_part_of_the_line] -> :more
      :more -> :more
      _something_else -> :error
    end
  end

  defp take(bytes, size) when is_integer(size) and size >= 0 do
    case bytes do
      <<taken::binary-size(^size), rest::binary>> -> {:ok, taken, rest}
      _a_part_of_it -> :more
    end
  end

  defp take(_bytes, _no_size), do: :error

  defp data(%{} = data, ""), do: {:ok, data}

  defp data(%{} = data, more) do
    case Jason.decode(more) do
      {:ok, %{} = more} -> {:ok, Map.merge(data, more)}
      _something_else -> :error
    end
  end

  defp data(_something_else, _more), do: :error

  @doc "An event, as it goes out."
  @spec write({type :: String.t(), data :: map()}) :: iodata()
  def write({type, data}) do
    data = Jason.encode!(data)
    [Jason.encode!(%{type: type, data_length: byte_size(data)}), "\n", data]
  end
end
