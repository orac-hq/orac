defmodule Orac.TestPhone do
  @moduledoc """
  A phone with the app of Orac on it, for a test. It has a key of its own, and it sends and signs what the app does.
  The phone and the house in `trust.json` are made up.
  """

  alias Orac.Phones.Signed

  @doc "A phone with a new key."
  def new do
    {public, secret} = :crypto.generate_key(:ecdh, :secp256r1)
    %{key: public, secret: secret}
  end

  @doc "What it sends when it has read a code. `was` is the id that it had before."
  def trust(phone, house, code, was \\ nil) do
    key = Base.encode64(phone.key)
    {:ok, words} = Signed.trust(house, key, was)
    proof = Base.encode64(:crypto.mac(:hmac, :sha256, code, words))

    request = %{
      "house" => house,
      "key" => key,
      "proof" => proof,
      "signature" => sign(phone, words)
    }

    if was, do: Map.put(request, "was", was), else: request
  end

  @doc """
  What it sends when the person wants this order. `order` has the id of the house, the number, the order, and the name of the thing.
  `more` is the text that the order brings, if it brings one.
  """
  def answer(phone, order, more \\ nil) do
    {:ok, signed_too} = Signed.more(more)
    words = Signed.order(order, signed_too)

    answer = %{
      "house" => order.house,
      "number" => order.number,
      "signature" => sign(phone, words)
    }

    if more, do: Map.put(answer, "with", more), else: answer
  end

  defp sign(phone, words),
    do: Base.encode64(:crypto.sign(:ecdsa, :sha256, words, [phone.secret, :secp256r1]))

  @doc """
  Two trusts and two orders of one phone, with the signatures that Apple's own code has made, and two links of its house. The tests
  of the app read the same file (native/apple). The half of the key that signs is not in it.
  """
  def by_apple, do: __DIR__ |> Path.join("trust.json") |> File.read!() |> Jason.decode!()
end
