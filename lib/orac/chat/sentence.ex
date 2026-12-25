defmodule Orac.Chat.Sentence do
  @moduledoc "How a sentence for the ear is put together."

  @doc "The same with a capital at its start."
  @spec capital(String.t()) :: String.t()
  def capital(words) do
    {first, rest} = String.split_at(words, 1)
    String.upcase(first) <> rest
  end

  @doc """
  Some words in a row, eg `"tea, coffee, or milk"` with the word `"or"`. The voice makes a short stop at each comma, so two of them
  have one too.
  """
  @spec in_a_row([String.t(), ...], word :: String.t()) :: String.t()
  def in_a_row([one], _word), do: one
  def in_a_row([one, another], word), do: "#{one}, #{word} #{another}"
  def in_a_row([one | others], word), do: "#{one}, #{in_a_row(others, word)}"
end
