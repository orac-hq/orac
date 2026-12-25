defmodule Orac.House.TypedText do
  @moduledoc """
  A text that a person typed for the television, or a name for the shopping list.

  It can be a password. So `inspect/1` does not show it, and with that no line of the log and no crash report
  does. It does not show how long the text is either. Only the message to Home Assistant has the text itself.
  """

  @longest 100

  @enforce_keys [:text]
  defstruct [:text, deletes: []]

  @typedoc "`deletes` has the keys that go out before the text and take the last one away, one for each of its letters."
  @type t :: %__MODULE__{text: String.t(), deletes: [String.t()]}

  @doc "How many characters it can have."
  @spec longest() :: pos_integer()
  def longest, do: @longest

  @doc """
  The text as it can go out.

  No television has a use for a line break, and a paste can bring one. So a space takes its place, and at the ends
  nothing does. All the rest stays as the person typed it, also a space at the end.
  """
  @spec new(String.t()) :: {:ok, t()} | {:error, :empty | :too_long}
  def new(text) do
    text = text |> String.split(~r/[\p{Cc}\x{2028}\x{2029}]+/u, trim: true) |> Enum.join(" ")

    cond do
      String.trim(text) == "" -> {:error, :empty}
      String.length(text) > @longest -> {:error, :too_long}
      true -> {:ok, %__MODULE__{text: text}}
    end
  end

  @doc "The same text with these letters in front, as hidden as before."
  @spec behind(t(), String.t()) :: t()
  def behind(%__MODULE__{text: text}, letters), do: %__MODULE__{text: letters <> text}

  @doc "The same text, with the keys that take the last one away first."
  @spec in_place(t(), deletes :: [String.t()]) :: t()
  def in_place(%__MODULE__{} = text, deletes), do: %{text | deletes: deletes}

  defimpl Jason.Encoder do
    def encode(%{text: text, deletes: []}, options), do: Jason.Encode.string(text, options)

    def encode(%{text: text, deletes: deletes}, options),
      do: Jason.Encode.list(deletes ++ [text], options)
  end

  defimpl Inspect do
    def inspect(%{deletes: []}, _options), do: "#Orac.House.TypedText<...>"
    def inspect(_text, _options), do: "#Orac.House.TypedText<in place of the last one>"
  end
end
