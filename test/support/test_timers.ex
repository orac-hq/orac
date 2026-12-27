defmodule Orac.TestTimers do
  @moduledoc "The timers of a Home Assistant that a test plays."

  alias Orac.House.TypedText

  @doc """
  A timer in the words of Home Assistant, eg `timer("Pasta", 480, 95)` for one that began with 480 seconds and still has 95.
  `:device` is where it runs, and `:paused?` says that it does not.
  """
  @spec timer(String.t(), pos_integer(), non_neg_integer(), keyword()) :: map()
  def timer(name, length, left, more \\ []) do
    %{
      "id" => "01HZ",
      "name" => name,
      "device_id" => Keyword.get(more, :device, "puck"),
      "language" => "en",
      "start_hours" => div(length, 3_600),
      "start_minutes" => rem(div(length, 60), 60),
      "start_seconds" => rem(length, 60),
      "is_active" => not Keyword.get(more, :paused?, false),
      "total_seconds_left" => left
    }
  end

  @doc """
  The fields of an intent, with the name in the open. It goes out hidden, because the detailed log shows the fields with
  `inspect/1`. A name that is not hidden ends the test.
  """
  @spec fields(map()) :: map()
  def fields(%{name: %TypedText{text: name}} = fields), do: %{fields | name: name}
  def fields(fields) when not is_map_key(fields, :name), do: fields
end
