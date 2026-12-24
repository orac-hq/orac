defmodule Orac.Claude.PricesTest do
  use ExUnit.Case, async: true

  alias Orac.Claude.Prices

  @opus "claude-opus-5-6"
  @sonnet "claude-sonnet-5-6"
  @haiku "claude-haiku-5-5"

  # A million of each kind, in US dollars.
  for {kind, usage, opus, sonnet} <- [
        {"new tokens", %{"input_tokens" => 1_000_000}, 4, 2},
        {"tokens into the cache for an hour",
         %{
           "cache_creation_input_tokens" => 1_000_000,
           "cache_creation" => %{
             "ephemeral_5m_input_tokens" => 0,
             "ephemeral_1h_input_tokens" => 1_000_000
           }
         }, 8, 4},
        {"tokens into the cache for five minutes",
         %{
           "cache_creation_input_tokens" => 1_000_000,
           "cache_creation" => %{
             "ephemeral_5m_input_tokens" => 1_000_000,
             "ephemeral_1h_input_tokens" => 0
           }
         }, 5, 2.5},
        {"tokens from the cache", %{"cache_read_input_tokens" => 1_000_000}, 0.2, 0.1},
        {"written tokens", %{"output_tokens" => 1_000_000}, 20, 10},
        {"a thousand searches", %{"server_tool_use" => %{"web_search_requests" => 1_000}}, 10, 10}
      ] do
    test "success: #{kind} have a price of their own" do
      usage = unquote(Macro.escape(usage))
      assert Prices.of(@opus, usage) == Prices.of_dollars(unquote(opus))
      assert Prices.of(@sonnet, usage) == Prices.of_dollars(unquote(sonnet))
    end
  end

  test "success: an answer costs the sum of them, and what the API does not name costs nothing" do
    usage = %{
      "input_tokens" => 3,
      "cache_creation_input_tokens" => 30,
      "cache_creation" => %{
        "ephemeral_5m_input_tokens" => 10,
        "ephemeral_1h_input_tokens" => 20
      },
      "cache_read_input_tokens" => 500,
      "output_tokens" => 7,
      "server_tool_use" => %{"web_search_requests" => 2, "web_fetch_requests" => 4},
      "service_tier" => "standard"
    }

    assert Prices.of(@opus, usage) ==
             3 * 4_000 + 10 * 5_000 + 20 * 8_000 + 500 * 200 + 7 * 20_000 + 2 * 10_000_000

    assert Prices.of(@opus, %{"input_tokens" => 3, "server_tool_use" => nil}) == 12_000
    assert Prices.of(@opus, %{}) == 0
  end

  describe "Haiku" do
    # These are 100,000 tokens in, because what comes from the cache counts too.
    @prompt %{
      "input_tokens" => 10_000,
      "cache_creation_input_tokens" => 20_000,
      "cache_creation" => %{
        "ephemeral_5m_input_tokens" => 5_000,
        "ephemeral_1h_input_tokens" => 15_000
      },
      "cache_read_input_tokens" => 70_000,
      "output_tokens" => 2_000
    }
    @cost 10_000 * 100 + 5_000 * 125 + 15_000 * 200 + 70_000 * 10 + 2_000 * 500

    test "success: up to 100,000 tokens in, it has its low prices" do
      assert Prices.of(@haiku, @prompt) == @cost
      assert Prices.of(@haiku, %{"input_tokens" => 100_000}) == Prices.of_dollars(0.01)
    end

    test "success: with one token more, each of them costs five times as much, and a search does not" do
      long = Map.put(@prompt, "cache_read_input_tokens", 70_001)
      assert Prices.of(@haiku, long) == 5 * (@cost + 10)

      search = Map.put(long, "server_tool_use", %{"web_search_requests" => 1})
      assert Prices.of(@haiku, search) == 5 * (@cost + 10) + 10_000_000
    end

    test "success: a long prompt changes no price of the others" do
      assert Prices.of(@sonnet, %{"input_tokens" => 100_001}) == 100_001 * 2_000
    end
  end

  test "success: when the API does not say for how long, a token stays in the cache for an hour" do
    assert Prices.of(@opus, %{"cache_creation_input_tokens" => 10}) == 10 * 8_000
  end

  # The later events of an answer give the new number, and no word on how long.
  test "success: what comes into the cache later in an answer stays there for five minutes" do
    usage = %{
      "cache_creation_input_tokens" => 50,
      "cache_creation" => %{
        "ephemeral_5m_input_tokens" => 0,
        "ephemeral_1h_input_tokens" => 20
      }
    }

    assert Prices.of(@opus, usage) == 20 * 8_000 + 30 * 5_000
  end

  test "success: a cost reads as US dollars" do
    assert Prices.words(13_249_000) == "US$0.0132"
    assert Prices.words(Prices.of_dollars(2)) == "US$2.0000"
  end
end
