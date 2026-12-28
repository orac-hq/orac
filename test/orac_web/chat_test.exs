defmodule OracWeb.ChatTest do
  use ExUnit.Case, async: true

  import OracWeb.TestPage
  import Phoenix.LiveViewTest

  alias Orac.House.Room

  @room %Room{id: "den", name: "Den", answering?: true, tiles: [], remote: nil, volume: nil}
  @off %{
    id: "9",
    kind: :ask,
    room: "Den",
    device: nil,
    goes_off: [],
    text: "Off",
    way: :off,
    on?: true,
    answer: nil
  }

  # The rules of Anthropic ask for that before the first message.
  test "success: an empty chat says who answers here, and there is nothing to begin again" do
    page = chat([])
    assert text(page, "#lines") == "Orac is an AI."
    assert attributes(page, "#words", "placeholder") == ["Ask Orac"]
    assert find(page, "#again") == []
  end

  test "success: it shows what the person said and what Claude answers, in that order" do
    page =
      chat([
        %{id: "1", kind: :person, text: "Louder"},
        %{id: "2", kind: :claude, text: "Yes.", sources: []}
      ])

    assert text(page, ".line-person") == "Louder"
    assert text(page, ".line-claude") == "Yes."
    assert ids(page, "#lines > *") == ["line-1", "line-2"]
    assert [_again] = find(page, "#again")
  end

  test "invariant: what a person or Claude writes is text, and never a part of the page" do
    page = claude("<img src=x onerror=alert(1)>")
    assert find(page, "img") == []
    assert text(page, ".line-claude") == "<img src=x onerror=alert(1)>"
  end

  test "success: what a person says and what Claude answers has the language of the home" do
    lines = [
      %{id: "1", kind: :person, text: "Lauter"},
      %{did_line(:ok) | id: "2"},
      %{id: "3", kind: :claude, text: "Ja.", sources: []}
    ]

    page = chat(lines, language: "de")
    assert ids(page, "#lines [lang=de]") == ["line-1", "line-3"]
    assert ids(chat(lines), "#lines [lang]") == []
  end

  # In an app, a link in the same window would take the page away, and there is no way back.
  test "success: an answer from the web has a link to each page that it is from, in a window of its own" do
    sources =
      for site <- ["bbc.co.uk", "example.org"],
          do: %{site: site, title: "Opening <times>", url: "https://#{site}/1"}

    page = claude("At six.", sources)
    assert text(page, ".line-claude") == "At six."
    links = LazyHTML.query(page, "#lines a")
    assert for(link <- links, do: text(link, "a")) == ["bbc.co.uk", "example.org"]
    assert LazyHTML.attribute(links, "href") == ["https://bbc.co.uk/1", "https://example.org/1"]
    assert LazyHTML.attribute(links, "title") == ["Opening <times>", "Opening <times>"]
    assert LazyHTML.attribute(links, "target") == ["_blank", "_blank"]
    assert LazyHTML.attribute(links, "rel") == ["noreferrer", "noreferrer"]
  end

  test "success: two pages of one site have their titles too" do
    sources = [
      %{site: "example.org", title: "Tides", url: "https://example.org/1"},
      %{site: "example.org", title: "Moon", url: "https://example.org/2"},
      %{site: "bbc.co.uk", title: "Sea", url: "https://bbc.co.uk/1"}
    ]

    page = claude("At six.", sources)

    assert for(link <- LazyHTML.query(page, "#sources-1 a"), do: text(link, "a")) ==
             ["example.org Tides", "example.org Moon", "bbc.co.uk"]
  end

  # It begins a part again from its first word, each time that the part changes.
  test "success: a screen reader gets each part of an answer when that part is whole" do
    page = claude("At six.\n\n- Boots\n- A co", [], state: :thinking)
    assert texts(page, ".line-claude > :not([aria-hidden=true])") == ["At six."]
    assert texts(page, ".line-claude > [aria-hidden=true]") == ["- Boots- A co"]

    page = claude("At six.\n\n- Boots\n- A coat", [], state: :ready)
    assert find(page, ".line-claude [aria-hidden=true]") == []
  end

  # Below an answer that still grows, they would move under the finger.
  test "invariant: the pages of an answer stand there as soon as it is whole" do
    source = %{site: "example.org", title: "Tides", url: "https://example.org/1"}
    assert find(claude("At six.", [source], state: :thinking), "#sources-1") == []
    assert [_pages] = find(claude("At six.", [source], state: :ready), "#sources-1")
  end

  test "success: a search has its question, and the mark of what came of it" do
    line = %{id: "1", kind: :searched, text: "Who won?", result: :doing}
    assert mark(chat([line])) == {1, 0, 0}
    assert mark(chat([%{line | result: :ok}])) == {0, 1, 0}
    assert text(chat([%{line | result: :ok}]), ".line-did") == "Web Who won?"
    failed = chat([%{line | result: :failed}])
    assert mark(failed) == {0, 0, 1}
    assert text(failed, ".line-did") == "Web Who won? The search did not work."
  end

  test "success: a question before a search has all that would go to the web" do
    text = "Search the web: How long do eggs keep"
    ask = %{@off | room: nil, device: "Web", text: text, way: nil}
    assert text(chat([ask]), "#ask-what") == "Search the web: How long do eggs keep?"
    assert text(chat([%{ask | answer: :no}]), ".line-did") == "Web Not done"
  end

  test "success: a change of the shopping list has a line, and so has the question before it" do
    line = %{id: "1", kind: :did, room: nil, device: nil, silent: []}
    page = chat([Map.merge(line, %{text: "Added milk and tea", result: :ok})])
    assert mark(page) == {0, 1, 0}
    assert text(page, ".line-did") == "Shopping list Added milk and tea"
    failed = chat([Map.merge(line, %{text: "milk", result: :failed})])
    assert text(failed, ".line-did") == "Shopping list milk. That did not work."

    ask = %{@off | room: nil, text: "Put milk on the shopping list", way: nil}
    assert text(chat([%{ask | answer: :no}]), ".line-did") == "Shopping list Not done"
  end

  test "success: a thing that Claude does has a lamp until the house took it, and then a tick" do
    assert mark(did(:doing)) == {1, 0, 0}
    assert mark(did(:ok)) == {0, 1, 0}
    assert text(did(:ok), ".line-did") == "Den Watch TV"
  end

  test "failure: a thing that the device did not take says so, with a mark of its own" do
    page = did(:failed)
    assert mark(page) == {0, 0, 1}
    assert text(page, ".line-did") == "Den Watch TV. That did not work."

    # The rest of an activity can have worked.
    page = chat([%{did_line(:failed) | silent: ["Kitchen", "Stairs Light"]}])
    assert text(page, ".line-did") == "Den Watch TV. No answer from Kitchen and Stairs Light."
  end

  test "success: a line about one device names it after the room" do
    page = chat([%{did_line(:ok) | device: "Box", text: "Pause"}])
    assert text(page, ".line-did") == "Den, Box Pause"
  end

  test "invariant: the ring of a question is on the answer that A gives" do
    for {yes?, answer} <- [{false, "ask-no"}, {true, "ask-yes"}] do
      page = chat([@off], state: :asking, yes?: yes?)
      assert ids(page, "#ask [data-ring]") == [answer]
      assert ids(page, "#ask [data-codes~=KeyA]") == [answer]
    end
  end

  # A file of the house can say that a key asks first, eg the one that records.
  test "success: a question about anything else has the words of the page" do
    record = %{@off | device: "Box", text: "Record", way: nil}
    page = chat([record])
    assert text(page, "#ask-what") == "Record on Box in Den?"
    assert {text(page, "#ask-no"), text(page, "#ask-yes")} == {"NoA", "Yes"}

    for {answer, words} <- [
          {:no, "Den, Box Not done"},
          {:dropped, "Den, Box Nothing was sent"}
        ] do
      assert text(chat([%{record | answer: answer}]), ".line-did") == words
    end
  end

  test "success: so does one about an On" do
    kettle = %{@off | device: "Kettle", text: "On", way: :on, on?: false}
    page = chat([kettle])
    assert text(page, "#ask-what") == "Turn on Kettle in Den?"
    assert text(page, "#ask-no") =~ "No, leave it off"

    for {on?, words} <- [
          {false, "Den, Kettle Left off"},
          {true, "Den, Kettle Not turned on"}
        ] do
      page = chat([%{kettle | answer: :no, on?: on?}])
      assert text(page, ".line-did") == words
    end
  end

  test "success: a question says what goes off: a room, or one device" do
    assert text(chat([@off]), "#ask-what") == "Turn off Den?"

    assert text(chat([%{@off | device: "Box"}]), "#ask-what") ==
             "Turn off Box in Den?"
  end

  test "success: the question before an activity that turns rooms off names all of them" do
    both = %{@off | room: "Home", text: "Good Night", goes_off: ["Den", "Loft"]}
    page = chat([both])
    assert text(page, "#ask-what") == "Turn off Den and Loft?"
    assert text(page, "#ask-no") =~ "No, leave them on"
    assert text(chat([%{both | answer: :no}]), ".line-did") == "Den and Loft Left on"
  end

  test "success: a question that is over is a line, and says what came of it" do
    for {answer, says} <- [no: "Left on", dropped: "Nothing was sent"] do
      page = chat([%{@off | answer: answer}])
      assert find(page, "#ask") == []
      assert text(page, ".line-did") == "Den #{says}"
    end
  end

  test "success: after a yes, the line of what Orac did is the only one" do
    page = chat([%{@off | id: "2", answer: :yes}, %{did_line(:ok) | text: "Off"}])
    assert find(page, "#ask") == []
    assert ids(page, "#lines > *") == ["line-1"]
    assert text(page, ".line-did") == "Den Off"
  end

  test "success: what is off already is not left on" do
    assert text(chat([@off]), "#ask-no") =~ "No, leave it on"
    refute text(chat([%{@off | on?: false}]), "#ask-no") =~ "leave it on"
    assert text(chat([%{@off | on?: false, answer: :no}]), ".line-did") == "Den Not turned off"
  end

  test "success: while Claude thinks there are lamps, and the key Send is Stop" do
    page = chat([%{id: "1", kind: :person, text: "Louder"}], state: :thinking)
    assert [_lamps] = find(page, "#lines > .lamps")
    assert ids(page, "#send, #stop") == ["stop"]

    for state <- [:ready, :asking],
        do: assert(ids(chat([], state: state), "#send, #stop") == ["send"])
  end

  test "success: an answer has paragraphs, lists, bold words and links" do
    page =
      claude(
        "Two days\nat the sea:\n\n**Shoes**\n- Boots\n- Slippers\n\n1. Pack.\n\nSee https://bbc.co.uk."
      )

    # A person sees each line end of an answer, eg in an address.
    assert page |> find(".line-claude > p") |> Enum.map(&LazyHTML.text/1) == [
             "Two days\nat the sea:",
             "Shoes",
             "See https://bbc.co.uk."
           ]

    assert texts(page, ".line-claude > ul > li") == ["- Boots", "- Slippers"]
    assert texts(page, ".line-claude > ol > li") == ["1. Pack."]
    assert texts(page, "strong") == ["Shoes"]
    assert attributes(page, "a", "href") == ["https://bbc.co.uk"]
  end

  # A handheld with buttons shows one page alone, and there is no way back from another site. So a link is only a name there.
  test "invariant: on a handheld with buttons, no push opens a link" do
    source = %{site: "example.org", title: "Tides", url: "https://example.org/1"}
    page = claude("See https://bbc.co.uk.", [source])
    in_an_answer = attributes(page, ".line-claude a", "href")
    assert in_an_answer == ["https://bbc.co.uk"]
    assert attributes(page, "a", "href") == in_an_answer ++ attributes(page, ".sources a", "href")

    css = File.read!("assets/css/app.css")

    for_buttons =
      Regex.scan(~r/\n  @variant buttons \{\n(.*?)\n  \}/s, css, capture: :all_but_first)

    assert to_string(for_buttons) =~
             ~r/:is\(\.line-claude, \.sources\) a \{[^}]*pointer-events: none;/
  end

  test "invariant: the site of a link stands behind its name" do
    page =
      claude("**[Weather](https://www.weather.example/today)**, or https://a.example/tides.")

    assert texts(page, "a") == ["Weather (weather.example)", "https://a.example/tides"]
    assert text(page, "p") == "Weather (weather.example), or https://a.example/tides."
  end

  test "invariant: another site opens beside Orac, and it does not hear where the person came from" do
    page = claude("[Weather](https://weather.example/today)")

    assert {attributes(page, "a", "target"), attributes(page, "a", "rel")} ==
             {["_blank"], ["noreferrer"]}
  end

  test "failure: words that are too many are not sent, and one line says so" do
    assert text(chat([], too_long?: true), "#too-long") == "That is too long. Send it in parts."
    assert find(chat([]), "#too-long") == []
  end

  test "failure: each trouble has words of its own" do
    reasons = [:no_key, :no_money, :limit, :no_internet, :too_much, :busy, :other]

    words =
      for reason <- reasons,
          do: text(chat([%{id: "1", kind: :trouble, reason: reason}]), ".line-trouble")

    assert Enum.uniq(words) == words
  end

  test "failure: at the limit of the day, one line says what still works" do
    assert text(chat([%{id: "1", kind: :trouble, reason: :limit}]), ".line-trouble") ==
             "Orac has done enough for today. All buttons still work."
  end

  defp chat(lines, opts \\ []) do
    chat = %Orac.Chat{state: opts[:state] || :ready, lines: lines}

    (&OracWeb.Chat.chat/1)
    |> render_component(
      chat: chat,
      room: %{@room | language: opts[:language]},
      rooms: [],
      yes?: opts[:yes?] || false,
      too_long?: opts[:too_long?] || false
    )
    |> LazyHTML.from_fragment()
  end

  defp claude(text, sources \\ [], opts \\ []),
    do: chat([%{id: "1", kind: :claude, text: text, sources: sources}], opts)

  defp did(result), do: chat([did_line(result)])

  defp did_line(result) do
    %{
      id: "1",
      kind: :did,
      room: "Den",
      device: nil,
      text: "Watch TV",
      result: result,
      silent: []
    }
  end

  # How many lamps, ticks and red crosses the line has.
  defp mark(page) do
    count = fn selector -> page |> find(".line-did " <> selector) |> length() end
    {count.(".lamps"), count.(".bg-yellow"), count.(".bg-red")}
  end

  defp find(page, selector), do: page |> parts(selector) |> Enum.to_list()
  defp ids(page, selector), do: attributes(page, selector, "id")
end
