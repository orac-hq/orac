defmodule Orac.Chat.SearchTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orac.Chat.Search

  @behaviour Orac.Claude

  @question "When does the Science Museum in London close today?"
  @moment %{
    time: ~N[2026-02-03 20:00:00],
    zone: "Europe/London",
    country: "GB",
    stopped?: false,
    untold: [],
    not_set_up: 0
  }

  @museum %{
    "type" => "web_search_result",
    "url" => "https://www.sciencemuseum.org.uk/visit",
    "title" => "Opening times | Science Museum",
    "encrypted_content" => "Ab1="
  }
  @news %{@museum | "url" => "https://www.bbc.co.uk/news/1", "title" => "Late nights - BBC News"}

  # This test is its Claude, with the answers that are in the options.
  @impl Orac.Claude
  def there?(_opts), do: true

  @impl Orac.Claude
  def answer(request, tell, opts) do
    send(opts[:test], {:asked, request, opts[:model]})
    tell.("")
    Agent.get_and_update(opts[:answers], fn [answer | answers] -> {answer, answers} end)
  end

  describe "what goes out" do
    test "success: it has the question, the date, the time zone, the country and one tool, and nothing else" do
      search([{:ok, ends([text("At six.")])}])

      assert_received {:asked, request, "claude-sonnet-5-6"}

      assert request.messages == [
               %{role: "user", content: [%{type: "text", text: @question}]}
             ]

      assert request.system =~
               "It is Tuesday, 3 February 2026, 20:00, in the time zone Europe/London. The country is GB."

      assert request.tools == [
               %{
                 type: "web_search_20260318",
                 name: "web_search",
                 max_uses: 3,
                 allowed_callers: ["direct"],
                 user_location: %{type: "approximate", country: "GB", timezone: "Europe/London"}
               }
             ]
    end

    # Orac knows the name of its time zone only when a person or Home Assistant has set it.
    test "success: the tool gets what is known of the place, and with nothing it gets no place" do
      for {zone, country, place} <- [
            {"UTC+01:00", "GB", %{type: "approximate", country: "GB"}},
            {"Europe/London", nil, %{type: "approximate", timezone: "Europe/London"}},
            {"UTC+01:00", nil, nil},
            {nil, "GB", %{type: "approximate", country: "GB"}}
          ] do
        search([{:ok, ends([text("At six.")])}], %{@moment | zone: zone, country: country})
        assert_received {:asked, %{tools: [tool]}, _model}
        assert {zone, country, tool[:user_location]} == {zone, country, place}
      end
    end

    test "failure: for a country that the API does not know, it asks again with no place" do
      assert {:ok, %{answer: "At six."}} =
               search([{:error, :other}, {:ok, ends([text("At six.")])}])

      assert_received {:asked, %{tools: [%{user_location: _place}]}, _model}
      assert_received {:asked, %{tools: [tool]}, _model}
      refute is_map_key(tool, :user_location)
    end

    test "failure: any other trouble goes to the chat, and nothing more goes out" do
      for trouble <- [:limit, :no_key, :no_money, :no_internet, :too_much, :busy] do
        assert search([{:error, trouble}]) == {:error, trouble}
      end
    end
  end

  describe "what comes back" do
    test "success: the answer is what Claude says after its last search, with the pages that it names" do
      content = [
        text("I look that up."),
        found([@news]),
        text("One more."),
        found([@museum]),
        text("It closes "),
        text("at six", [@museum, @museum]),
        text(".")
      ]

      assert search([{:ok, ends(content)}]) ==
               {:ok,
                %{
                  answer: "It closes at six.",
                  cited?: true,
                  sources: [
                    %{
                      site: "sciencemuseum.org.uk",
                      title: "Opening times | Science Museum",
                      url: "https://www.sciencemuseum.org.uk/visit"
                    }
                  ]
                }}
    end

    # For the ear, Claude mostly says where the answer is from, and gives no citation.
    test "success: a page can also be named in the words alone" do
      content = [found([@museum, @news]), text("The BBC says that it closes at six.")]

      assert {:ok, %{sources: [%{site: "bbc.co.uk"}], cited?: true}} =
               search([{:ok, ends(content)}])
    end

    test "success: when it names no page, the first three that it found are the sources" do
      pages = for n <- 1..4, do: %{@museum | "url" => "https://example.org/#{n}"}
      content = [found(pages), text("At six.")]
      assert {:ok, %{sources: sources, cited?: false}} = search([{:ok, ends(content)}])

      assert for(%{url: url} <- sources, do: url) ==
               for(n <- 1..3, do: "https://example.org/#{n}")
    end

    # A page shows each of them as a link.
    test "invariant: each source is a page that the search has found, and its address begins with https" do
      bad = [
        "http://example.org/",
        "javascript:alert(1)",
        "https:///nowhere",
        "HTTPS://example.org/",
        nil
      ]

      pages = for url <- bad, do: %{@museum | "url" => url}
      made_up = %{@museum | "url" => "https://example.org/made-up"}
      content = [found(pages ++ [@news]), text("At six.", [made_up | pages])]
      assert {:ok, %{sources: [%{site: "bbc.co.uk"}]}} = search([{:ok, ends(content)}])
    end

    test "invariant: a page is no source when a browser would open another site there" do
      page = %{@museum | "url" => "https://example.org\\@museum.example/visit"}
      content = [found([page, @news]), text("At six.", [page])]
      assert {:ok, %{sources: [%{site: "bbc.co.uk"}]}} = search([{:ok, ends(content)}])
    end

    test "success: a long search goes on with its own words, and all its pages count" do
      first = [text("I look."), found([@news]), text("Late on Fridays.", [@news])]
      last = [found([@museum]), text("At six.", [@museum])]

      assert {:ok, %{answer: "At six.", sources: [%{site: "bbc.co.uk"}, %{site: "science" <> _}]}} =
               search([{:ok, %{content: first, stop_reason: "pause_turn"}}, {:ok, ends(last)}])

      assert_received {:asked, %{messages: [_question]}, _model}
      assert_received {:asked, %{messages: [_question, again]}, _model}
      assert again == %{role: "assistant", content: first}
    end

    test "failure: one that never ends goes on two times at most" do
      pause = {:ok, %{content: [found([@news])], stop_reason: "pause_turn"}}

      log =
        capture_log(fn -> assert search(List.duplicate(pause, 4)) == {:error, :other} end)

      assert log =~ ~s(A search of the web gave no answer: "pause_turn")
      for _each <- 1..3, do: assert_received({:asked, _request, _model})
      refute_received {:asked, _request, _model}
    end

    test "failure: an error of the search is no answer, whatever Claude says after it" do
      content = [failed("unavailable"), text("I think that it closes at six.")]
      log = capture_log(fn -> assert search([{:ok, ends(content)}]) == {:error, :other} end)
      assert log =~ "A search of the web did not work: unavailable"
    end

    test "success: with one search that worked, the answer counts" do
      content = [found([@museum]), failed("max_uses_exceeded"), text("At six.")]

      capture_log(fn ->
        assert {:ok, %{answer: "At six.", sources: [_museum]}} = search([{:ok, ends(content)}])
      end)
    end

    test "failure: an answer with no words, one that is too long, and one that Claude declines are none" do
      for {content, reason} <- [
            {[found([@museum])], "end_turn"},
            {[found([@museum]), text("It")], "max_tokens"},
            {[], "refusal"}
          ] do
        capture_log(fn ->
          assert search([{:ok, %{content: content, stop_reason: reason}}]) == {:error, :other}
        end)
      end
    end
  end

  describe "for somebody who hears it" do
    test "success: an answer that names its source stays as it is" do
      for words <- [
            "The museum's site says that it closes at six.",
            "According to the BBC, it closes at six.",
            "The Science Museum closes at six today.",
            "BBC News says that it closes at six.",
            "The Prime Minister's Office website says that it closes at six."
          ],
          do: assert(aloud(words) == words)
    end

    test "success: one that names none gets the name of the first site, as people say it" do
      for {url, title, name} <- [
            {"https://www.sciencemuseum.org.uk/visit", "Opening times | Science Museum",
             "Science Museum"},
            {"https://www.nhm.ac.uk/visit", "Plan your visit | Natural History Museum",
             "Natural History Museum"},
            {"https://www.theguardian.com/a", "The late nights of London | The Guardian",
             "The Guardian"},
            {"https://www.sainsburys.co.uk/a", "Opening times | Sainsbury's", "Sainsbury's"},
            {"https://en.wikipedia.org/wiki/Museum", "Museum - Wikipedia", "Wikipedia"},
            {"https://www.bbc.co.uk/news/1", "Museums open late", "BBC"},
            {"https://www.timeout.com/london", "10 things to do", "Timeout"},
            {"https://www.gov.uk/bank-holidays", "UK bank holidays - GOV.UK", "GOV.UK"}
          ] do
        page = %{@museum | "url" => url, "title" => title}
        assert aloud("At six.", [page]) == "At six. That is from #{name}."
      end
    end

    # Orac said "That is from Wikipedia" after such an answer, because that was the first page of the search.
    test "invariant: with no citation, Orac names no page of which nobody knows whether the answer is from it" do
      guide = %{@museum | "url" => "https://www.tvguide.co.uk/1", "title" => "Tonight on BBC One"}

      for {words, aloud} <- [
            {"TV Guide says that it begins at six.", "TV Guide says that it begins at six."},
            {"It begins at six.", "It begins at six. That is from the web."}
          ],
          do: assert(aloud(words, [@museum, guide], []) == aloud)
    end

    test "success: the word website alone is no name of a site" do
      assert aloud("The website says at six.") ==
               "The website says at six. That is from Science Museum."
    end

    test "success: a common word is no name of a site" do
      page = %{@museum | "url" => "https://time.com/1", "title" => "Museums | TIME"}
      assert aloud("It opens in time for lunch.", [page]) =~ "lunch. That is from TIME."
      assert aloud("Time says at ten.", [page]) == "Time says at ten."
    end

    test "invariant: no address and no sign of a list or a link is read aloud" do
      for {words, aloud} <- [
            {"It closes at six (https://www.sciencemuseum.org.uk/visit).",
             "It closes at six. That is from Science Museum."},
            {"According to sciencemuseum.org.uk, it closes at **six**.",
             "According to Science Museum, it closes at six."},
            {"See www.sciencemuseum.org.uk/visit for more.", "See Science Museum for more."},
            {"The [museum's site](https://www.sciencemuseum.org.uk/visit) says\n\nsix.",
             "The museum's site says six."}
          ],
          do: assert(aloud(words) == aloud)
    end

    test "success: with no page behind it, there is nothing to name" do
      assert aloud("Nobody knows that.", []) == "Nobody knows that."
    end
  end

  defp search(answers, moment \\ @moment) do
    answers = start_supervised!({Agent, fn -> answers end}, id: make_ref())
    link = {__MODULE__, test: self(), answers: answers}
    Search.ask(@question, :page, moment, link, fn _piece -> :ok end)
  end

  defp aloud(words, pages \\ [@museum, @news]), do: aloud(words, pages, pages)

  defp aloud(words, pages, cited) do
    {:ok, found} = search([{:ok, ends([found(pages), text(words, cited)])}])
    Search.aloud(found)
  end

  defp ends(content), do: %{content: content, stop_reason: "end_turn"}

  defp text(words, pages \\ []) do
    citations = for page <- pages, do: %{"url" => page["url"], "title" => page["title"]}
    %{"type" => "text", "text" => words, "citations" => citations}
  end

  defp found(pages),
    do: %{"type" => "web_search_tool_result", "tool_use_id" => "srvtoolu_1", "content" => pages}

  defp failed(code) do
    error = %{"type" => "web_search_tool_result_error", "error_code" => code}
    %{"type" => "web_search_tool_result", "tool_use_id" => "srvtoolu_1", "content" => error}
  end
end
