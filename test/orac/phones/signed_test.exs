defmodule Orac.Phones.SignedTest do
  use ExUnit.Case, async: true

  alias Orac.Phones.Signed
  alias Orac.TestPhone

  @order %{
    house: "this-house",
    number: "a-number",
    order: "look home/hall/camera",
    name: "Hall"
  }

  setup_all do
    %{"trusts" => trusts, "orders" => orders} = TestPhone.by_apple()
    {:ok, key} = Signed.key(hd(trusts)["key"])
    %{trusts: trusts, orders: orders, key: key}
  end

  describe "what the app has signed on a phone" do
    test "success: a trust has the same words here, and its proof and its signature fit them", %{
      trusts: trusts,
      key: key
    } do
      for trust <- trusts do
        assert {:ok, words} = Signed.trust(trust["house"], trust["key"], trust["was"])
        assert words == trust["words"]
        assert Signed.proves?(words, trust["proof"], trust["code"])
        assert Signed.fits?(words, trust["signature"], key)
      end
    end

    test "success: an order has the same words here, and its signature fits them", %{
      orders: orders,
      key: key
    } do
      for order <- orders do
        {:ok, more} = Signed.more(order["with"])
        words = Signed.order(kept(order), more)
        assert words == order["words"]
        assert Signed.fits?(words, order["signature"], key)
      end
    end

    test "failure: the signature of an order fits no other one", %{
      orders: [order | _others],
      key: key
    } do
      for {part, other} <- [
            house: "another-house",
            number: "another-number",
            order: "unlock home/hall/back-door",
            name: "Garage Door"
          ] do
        words = order |> kept() |> Map.put(part, other) |> Signed.order("")
        assert {part, Signed.fits?(words, order["signature"], key)} == {part, false}
      end

      {:ok, more} = Signed.more("an offer")
      words = order |> kept() |> Signed.order(more)
      refute Signed.fits?(words, order["signature"], key)
    end
  end

  # A line can stand only in its own place. So nobody makes one text out of the parts of another.
  test "invariant: the words of a trust and of an order never say the same" do
    {:ok, trust} = Signed.trust("this-house", "a-key", "an-id")
    assert trust == "orac trust 1\nthis-house\na-key\nan-id"

    assert Signed.order(@order, "") ==
             "orac order 1\nthis-house\na-number\nlook home/hall/camera\n\nHall"
  end

  test "invariant: a text that an order brings counts, also an empty one" do
    texts = for more <- [nil, "", "an offer"], do: Signed.more(more)
    assert Enum.uniq(texts) == texts
  end

  test "failure: what is no text belongs to no words" do
    assert Signed.trust("this-house", "a-key", %{"id" => 1}) == :error
    assert Signed.more(["an offer"]) == :error
  end

  # Everybody at home can send one.
  test "failure: a phone never had an id of a hundred letters and more" do
    longest = String.duplicate("a", 100)
    assert {:ok, _words} = Signed.trust("this-house", "a-key", longest)
    assert Signed.trust("this-house", "a-key", longest <> "a") == :error
  end

  describe "a key" do
    test "success: it has both of its coordinates" do
      %{key: key} = TestPhone.new()
      assert Signed.key(Base.encode64(key)) == {:ok, key}
    end

    test "failure: anything else is none" do
      %{key: <<4, x::binary-size(32), y::binary-size(32)>> = key} = TestPhone.new()

      for wrong <- [
            nil,
            7,
            "",
            "no key",
            Base.encode64(x <> y),
            Base.encode64(<<2, x::binary>>),
            Base.encode64(<<6, x::binary, y::binary>>),
            Base.encode64(key <> "1"),
            Base.url_encode64(key, padding: false)
          ],
          do: assert({wrong, Signed.key(wrong)} == {wrong, :error})
    end
  end

  describe "a signature" do
    test "failure: it fits no other key, also not one that is no point on the curve" do
      phone = TestPhone.new()
      %{"signature" => signature} = TestPhone.answer(phone, @order)
      words = Signed.order(@order, "")
      assert Signed.fits?(words, signature, phone.key)

      <<4, x::binary-size(32), _y::binary>> = phone.key

      for key <- [TestPhone.new().key, <<4, x::binary, 1::256>>, <<4, 0::512>>],
          do: refute(Signed.fits?(words, signature, key))
    end

    test "failure: what is no signature does not fit" do
      %{key: key} = TestPhone.new()

      for wrong <- [nil, 7, "", "no signature", Base.encode64("no signature")],
          do: assert({wrong, Signed.fits?("words", wrong, key)} == {wrong, false})
    end
  end

  test "failure: a proof fits only its own words and its own code" do
    proof = Base.encode64(:crypto.mac(:hmac, :sha256, "a code", "words"))
    assert Signed.proves?("words", proof, "a code")

    refute Signed.proves?("other words", proof, "a code")
    refute Signed.proves?("words", proof, "another code")
    for wrong <- [nil, 7, "", "no proof"], do: refute(Signed.proves?("words", wrong, "a code"))
  end

  defp kept(order) do
    %{
      house: order["house"],
      number: order["number"],
      order: order["order"],
      name: order["name"]
    }
  end
end
