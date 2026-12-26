defmodule Orac.Chat.Sentence do
  @moduledoc "How a sentence for the ear is put together, and how one of a person is taken apart."

  @doc "The same with a capital at its start."
  @spec capital(String.t()) :: String.t()
  def capital(words) do
    {first, rest} = String.split_at(words, 1)
    String.upcase(first) <> rest
  end

  @doc "The same with a small letter at its start, for the middle of a sentence."
  @spec small(String.t()) :: String.t()
  def small(words) do
    {first, rest} = String.split_at(words, 1)
    String.downcase(first) <> rest
  end

  @doc """
  Some words in a row, eg `"tea, coffee, or milk"` with the word `"or"`. The voice makes a short stop at each comma, so two of them
  have one too.
  """
  @spec in_a_row([String.t(), ...], word :: String.t()) :: String.t()
  def in_a_row([one], _word), do: one
  def in_a_row([one, another], word), do: "#{one}, #{word} #{another}"
  def in_a_row([one | others], word), do: "#{one}, #{in_a_row(others, word)}"

  @doc "The same in small letters. `\"don't\"` is one word there, with each kind of apostrophe."
  @spec plain(String.t()) :: String.t()
  def plain(text), do: text |> String.downcase() |> String.replace(["'", "’"], "")

  @doc "The words of a text, eg `[\"dont\", \"wake\", \"me\"]`."
  @spec words(String.t()) :: [String.t()]
  def words(text), do: text |> plain() |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)
end
