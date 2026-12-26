defmodule Orac.Phones.Signed do
  @moduledoc """
  The words that a phone signs, and whether a signature fits them.

  The app makes the same words by itself, so each letter of them counts. `test/support/trust.json` has some with their signatures, for the
  tests of both sides.

  The first line says what the words are for. So nobody can use the signature of a trust for an order, or the other way round. The second
  one is the id of the house, so a signature for another house does nothing here.

  Everybody at home can send something, so a text that is longer than it can be right is wrong at once.
  """

  # In letters. The longest signature has 96 of them, a key has 88, and an id has 22.
  @longest 100

  @typedoc "The public half of a key of a phone. It is a point on the curve P-256, with both of its coordinates (X9.63)."
  @type key :: binary()

  @typedoc "An order, as Orac has kept it with its number."
  @type order :: %{
          :house => String.t(),
          :number => String.t(),
          :order => String.t(),
          :name => String.t(),
          optional(atom()) => term()
        }

  @doc "The key in this text."
  @spec key(term()) :: {:ok, key()} | :error
  def key("" <> text) when byte_size(text) <= @longest do
    case Base.decode64(text) do
      {:ok, <<4, _coordinates::binary-size(64)>> = key} -> {:ok, key}
      _no_key -> :error
    end
  end

  def key(_no_text), do: :error

  @doc "The words of a phone that wants the trust of this house. `key` is the text that it has sent, and `was` the id that it had before."
  @spec trust(house :: String.t(), key :: String.t(), was :: term()) :: {:ok, String.t()} | :error
  def trust(house, key, nil), do: {:ok, lines(["orac trust 1", house, key, ""])}

  def trust(house, key, "" <> was) when byte_size(was) <= @longest,
    do: {:ok, lines(["orac trust 1", house, key, was])}

  def trust(_house, _key, _no_id), do: :error

  @doc "What stands for the text that an order brings, or for `nil`. That text can be long."
  @spec more(term()) :: {:ok, String.t()} | :error
  def more(nil), do: {:ok, ""}
  def more("" <> text), do: {:ok, Base.encode64(:crypto.hash(:sha256, text))}
  def more(_no_text), do: :error

  # The name comes last. A person has written it, and whatever it has in it, each other line stays what it is.
  @doc "The words of an order. `more` is what `more/1` gives."
  @spec order(order(), more :: String.t()) :: String.t()
  def order(%{house: house, number: number, order: order, name: name}, more),
    do: lines(["orac order 1", house, number, order, more, name])

  defp lines(lines), do: Enum.join(lines, "\n")

  @doc "Whether this is a signature for these words, by the phone with this key."
  @spec fits?(words :: String.t(), signature :: term(), key()) :: boolean()
  def fits?(words, "" <> signature, key) when byte_size(signature) <= @longest do
    case Base.decode64(signature) do
      {:ok, signature} ->
        :crypto.verify(:ecdsa, :sha256, words, signature, [key, :secp256r1])

      :error ->
        false
    end
  rescue
    # That is how Erlang says that the key is no point on the curve. Then no signature fits it.
    ErlangError -> false
  end

  def fits?(_words, _no_signature, _key), do: false

  @doc "Whether who has sent these words knows the code."
  @spec proves?(words :: String.t(), proof :: term(), code :: String.t()) :: boolean()
  def proves?(words, proof, code) do
    right = Base.encode64(:crypto.mac(:hmac, :sha256, code, words))

    is_binary(proof) and byte_size(proof) == byte_size(right) and
      :crypto.hash_equals(proof, right)
  end
end
