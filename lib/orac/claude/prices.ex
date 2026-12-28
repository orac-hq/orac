defmodule Orac.Claude.Prices do
  @moduledoc """
  What Claude costs, in billionths of a US dollar. In them, each price is a whole number, so a sum of costs is exact.

  They are the prices of Anthropic's own API, as <https://platform.claude.com/docs/en/about-claude/pricing> had them on
  25 December 2026. Anthropic can change them, and nothing tells Orac.

  The limit of a day has to hold (`Orac.Claude.Limit`). So where the price is not sure, the higher one counts: a Claude that
  is not in the list costs as much as the dearest one there. Who lets Orac ask another Claude (`Orac.Claude.Model`) writes its
  prices here too.
  """

  @typedoc "Billionths of a US dollar."
  @type cost :: integer()

  # For one token each. US$4 for a million tokens are 4,000 billionths for one.
  #
  # - `new`: a token that Claude reads for the first time.
  # - `kept_an_hour`, `kept_five_minutes`: the same, and it goes into the cache of the API for that long.
  # - `from_cache`: a token that was in the cache.
  # - `written`: a token of the answer, or of what Claude thinks.
  #
  # Orac asks only the first three. The others can take over when one of these has to decline a message.
  @prices %{
    "claude-opus-5-6" => %{
      new: 4_000,
      kept_an_hour: 8_000,
      kept_five_minutes: 5_000,
      from_cache: 200,
      written: 20_000
    },
    "claude-sonnet-5-6" => %{
      new: 2_000,
      kept_an_hour: 4_000,
      kept_five_minutes: 2_500,
      from_cache: 100,
      written: 10_000
    },
    "claude-haiku-5-5" => %{
      new: 100,
      kept_an_hour: 200,
      kept_five_minutes: 125,
      from_cache: 10,
      written: 500
    },
    "claude-opus-5-5" => %{
      new: 4_000,
      kept_an_hour: 8_000,
      kept_five_minutes: 5_000,
      from_cache: 200,
      written: 20_000
    },
    "claude-opus-5" => %{
      new: 5_000,
      kept_an_hour: 10_000,
      kept_five_minutes: 6_250,
      from_cache: 500,
      written: 25_000
    },
    "claude-opus-4-8" => %{
      new: 5_000,
      kept_an_hour: 10_000,
      kept_five_minutes: 6_250,
      from_cache: 500,
      written: 25_000
    },
    "claude-sonnet-5-5" => %{
      new: 2_000,
      kept_an_hour: 4_000,
      kept_five_minutes: 2_500,
      from_cache: 100,
      written: 10_000
    },
    "claude-sonnet-5" => %{
      new: 2_000,
      kept_an_hour: 4_000,
      kept_five_minutes: 2_500,
      from_cache: 200,
      written: 10_000
    }
  }

  # Anthropic can let another Claude take over than one of these. Then no cost is too low.
  @dearest @prices |> Map.values() |> Enum.max_by(& &1.written)

  # US$10 for a thousand searches of the web, with each model.
  @search 10_000_000

  @in_a_dollar 1_000_000_000

  @doc """
  The cost of an answer of this model. `usage` has its tokens and its searches, as the API counts them
  (`Orac.Claude.Stream.usage/1`).

  When a second Claude took over, `usage` has each try of the two in `"iterations"`. The API does not charge for every try
  that declined, and it does not say which ones. So the cost has all of them, and it can be a little too high.
  """
  @spec of(String.t(), %{String.t() => term()}) :: cost()
  def of(model, usage) do
    tries = for %{"input_tokens" => _} = one <- usage["iterations"] || [], do: one
    tries = if tries == [], do: [usage], else: tries

    Enum.sum(for one <- tries, do: of_the_tokens(one["model"] || model, one)) +
      count(get_in(usage, ["server_tool_use", "web_search_requests"])) * @search
  end

  defp of_the_tokens(model, usage) do
    price = Map.get(@prices, model, @dearest)
    new = count(usage["input_tokens"])
    into_cache = count(usage["cache_creation_input_tokens"])
    from_cache = count(usage["cache_read_input_tokens"])

    # The API says how long it keeps them. The web search puts its pages there by itself, for five minutes. Without a word
    # on that, it is the hour that Orac asks for.
    an_hour =
      min(
        get_in(usage, ["cache_creation", "ephemeral_1h_input_tokens"]) || into_cache,
        into_cache
      )

    tokens =
      new * price.new +
        an_hour * price.kept_an_hour +
        (into_cache - an_hour) * price.kept_five_minutes +
        from_cache * price.from_cache +
        count(usage["output_tokens"]) * price.written

    tokens * times(model, new + into_cache + from_cache)
  end

  # With a long prompt, each token of Haiku costs five times as much, also a written one. What comes from the cache is a part
  # of the prompt too.
  defp times("claude-haiku-5-5", prompt) when prompt > 100_000, do: 5
  defp times(_model, _prompt), do: 1

  @spec of_dollars(number()) :: cost()
  def of_dollars(dollars), do: round(dollars * @in_a_dollar)

  @doc "A cost for the log, eg `US$0.0132`."
  @spec words(cost()) :: String.t()
  def words(cost), do: "US$" <> :erlang.float_to_binary(cost / @in_a_dollar, decimals: 4)

  # The API leaves out what it did not use, or says null.
  defp count(nil), do: 0
  defp count(number), do: number
end
