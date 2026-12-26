defmodule Orac.Chat.Search do
  @moduledoc """
  One question to the web.

  It is a request of its own, to a Claude that searches the web and can do nothing else. It gets the question, the date, the
  time zone and the country. It gets no word of the chat, no name in the house and no button. So an order that hides in a web
  page finds nothing there to press.

  What comes back is a short answer with its sources. Each source is a page that the search has found, so Claude cannot make
  one up.
  """

  require Logger

  alias Orac.Chat.{Call, Prompt}
  alias Orac.Claude
  alias Orac.Claude.Model

  # For one question. An opening hour needs one search, and a comparison needs some more.
  @most_searches 3

  # The API can pause in the middle of a long search. It goes on when it gets its own words back.
  @most_parts 3

  # So many pages count as the sources when nobody knows which ones Claude used.
  @first_pages 3

  @typedoc "A page of the web: its site, eg `\"bbc.co.uk\"`, its title, as the site gives it, and its address."
  @type source :: %{site: String.t(), title: String.t(), url: String.t()}

  @typedoc "`cited?` says whether the answer is from these pages. Else they are only the first ones that the search found."
  @type found :: %{answer: String.t(), sources: [source()], cited?: boolean()}

  @doc """
  Asks the web, and gives the answer in words for a page or for the ear.

  `link` is the way to Claude, as the chat has it. `tell` gets each piece of the answer, and an empty one for something else of
  it. So the caller knows that something still happens.
  """
  @spec ask(
          String.t(),
          Call.medium(),
          Prompt.moment(),
          {module(), keyword()},
          tell :: (String.t() -> term())
        ) :: {:ok, found()} | {:error, Claude.trouble()}
  def ask(question, medium, moment, {module, opts}, tell) do
    request = %{
      system: Prompt.search(medium, moment),
      tools: [tool(moment)],
      messages: [%{role: "user", content: [%{type: "text", text: question}]}],
      once?: true
    }

    opts = Keyword.put(opts, :model, Model.of_the_search())
    go_on(request, &answer(&1, module, tell, opts), [], @most_parts)
  end

  # The API does not know every country, and then it refuses the whole request.
  defp answer(%{tools: [%{user_location: _place} = tool]} = request, module, tell, opts) do
    with {:error, :other} <- module.answer(request, tell, opts),
         do: module.answer(%{request | tools: [Map.delete(tool, :user_location)]}, tell, opts)
  end

  defp answer(request, module, tell, opts), do: module.answer(request, tell, opts)

  # With "direct", Claude reads the pages itself. Else it writes a program that reads them, and that takes four times as long.
  defp tool(moment) do
    %{
      type: "web_search_20260318",
      name: "web_search",
      max_uses: @most_searches,
      allowed_callers: ["direct"]
    }
    |> Map.merge(location(moment))
  end

  # The API takes a time zone only by its name. Without one, Orac knows how far its clock is from UTC, and no more.
  defp location(%{country: country, zone: zone}) do
    country = if country, do: %{country: country}, else: %{}
    zone = if zone && zone =~ "/", do: %{timezone: zone}, else: %{}

    case Map.merge(country, zone) do
      nothing when nothing == %{} -> %{}
      place -> %{user_location: Map.put(place, :type, "approximate")}
    end
  end

  defp go_on(request, ask, before, parts) do
    with {:ok, %{content: content, stop_reason: reason}} <- ask.(request) do
      case reason do
        "end_turn" ->
          read(before ++ content)

        "pause_turn" when parts > 1 ->
          messages = request.messages ++ [%{role: "assistant", content: content}]
          go_on(%{request | messages: messages}, ask, before ++ content, parts - 1)

        _it_did_not_get_to_an_end ->
          Logger.warning("A search of the web gave no answer: #{inspect(reason)}")
          {:error, :other}
      end
    end
  end

  # ---- The answer

  # The API says it in the answer when a search did not work. Claude then answers all the same, from what it knows.
  defp read(content) do
    results = for %{"type" => "web_search_tool_result", "content" => it} <- content, do: it

    for %{"error_code" => code} <- results,
        do: Logger.warning("A search of the web did not work: #{code}")

    answer = words(content)
    failed? = results != [] and not Enum.any?(results, &is_list/1)

    if failed? or answer == "",
      do: {:error, :other},
      else: {:ok, Map.put(sources(answer, content, results), :answer, answer)}
  end

  # Before its last search, Claude can say that it looks. That is no answer yet.
  defp words(content) do
    content
    |> Enum.reverse()
    |> Enum.take_while(&(&1["type"] != "web_search_tool_result"))
    |> Enum.reverse()
    |> Enum.map_join(&(&1["text"] || ""))
    |> String.trim()
  end

  # The pages from which the words of the answer are. For the ear, Claude often names one in its words and cites none.
  defp sources(answer, content, results) do
    pages =
      for [_ | _] = pages <- results,
          %{"url" => "https://" <> _ = url} = page <- pages,
          site = site(url),
          uniq: true,
          do: %{site: site, title: page["title"] || "", url: url}

    cited =
      for %{"citations" => [_ | _] = citations} <- content,
          %{"url" => url} <- citations,
          page <- pages,
          page.url == url,
          uniq: true,
          do: page

    case {cited, Enum.filter(pages, &names?(answer, &1))} do
      {[], []} -> %{sources: Enum.take(pages, @first_pages), cited?: false}
      {[], named} -> %{sources: named, cited?: true}
      {cited, _named} -> %{sources: cited, cited?: true}
    end
  end

  @doc """
  The site of an address, as people write it, eg `"bbc.co.uk"`. An address can have none. It also has none with a backslash in
  it, because a browser takes that for a slash, and then it opens another site than the one that stands here.
  """
  @spec site(address :: String.t()) :: String.t() | nil
  def site(address) do
    host = URI.parse(address).host

    if host not in [nil, ""] and not String.contains?(address, "\\"),
      do: String.replace_prefix(host, "www.", "")
  end

  # ---- For the ear

  @doc "The answer for somebody who hears it. It says where it is from, and it has no address in it."
  @spec aloud(found()) :: String.t()
  def aloud(%{answer: answer, sources: sources, cited?: cited?}) do
    words = Enum.reduce(sources, plain(answer), &without_site/2)

    cond do
      sources == [] or names_a_site?(words) or Enum.any?(sources, &names?(words, &1)) -> words
      cited? -> "#{words} That is from #{name(hd(sources))}."
      true -> "#{words} That is from the web."
    end
  end

  # Claude writes no markup and no address here, as a rule.
  defp plain(text) do
    text
    |> String.replace(~r/\[([^\]]*)\]\([^)]*\)/, "\\1")
    |> String.replace(~r{\s*\(?https?://[^\s)]*[^\s).,;:!?]\)?}, "")
    |> String.replace(["*", "`"], "")
    |> String.split()
    |> Enum.join(" ")
  end

  defp without_site(%{site: site} = source, text),
    do: String.replace(text, ~r{\b(www\.)?#{Regex.escape(site)}\b(/[^\s).,]*)?}i, name(source))

  # Eg "According to the BBC", "The museum's site" and "The NHS website", and not "The website".
  defp names_a_site?(words) do
    words =~ ~r/\baccording to\b|(['’]s|official) (web)?site\b/iu or
      words =~ ~r/\b(?!(The|This|That|One|No) )\p{Lu}[\p{L}\p{N}]* (web)?site\b/u
  end

  # A name has a capital letter somewhere. So the words "in time" do not name a site that is called "Time". A site has its name in
  # one word, eg tvguide.co.uk, and people write "TV Guide".
  defp names?(words, %{site: site} = source) do
    in_words = site |> word() |> String.graphemes() |> Enum.map_join(" ?", &Regex.escape/1)

    for(
      name <- [Regex.escape(name(source)), in_words],
      do: Regex.scan(~r/\b#{name}\b/iu, words)
    )
    |> List.flatten()
    |> Enum.any?(&(&1 != String.downcase(&1)))
  end

  # As people call it, eg "The Guardian" for theguardian.com. The title of a page often ends with that. A short name with no such
  # title is said letter by letter, eg "NHM".
  defp name(%{site: site, title: title}) do
    word = word(site)
    called = title |> String.split(~r/ [|:·–—-] /u) |> Enum.reverse() |> Enum.find(&is?(&1, word))
    called || if String.length(word) < 5, do: String.upcase(word), else: String.capitalize(word)
  end

  defp is?(part, word) do
    words = part |> String.downcase() |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)

    length(words) < 5 and
      (word in words or Enum.join(words) == word or Enum.map_join(words, &String.first/1) == word)
  end

  # The part of a site that is its name, eg "bbc" of bbc.co.uk and "wikipedia" of en.wikipedia.org.
  @endings ~w(co com org net ac gov edu or ne go)

  defp word(site) do
    parts = String.split(site, ".")

    parts
    |> Enum.drop(-1)
    |> Enum.reverse()
    |> Enum.find(Enum.join(parts), &(&1 not in @endings))
  end
end
