defmodule OracWeb.ChatTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias Orac.House.Room

  @room %Room{id: "den", name: "Den", answering?: true, tiles: [], remote: nil, volume: nil}
  @off %{
    id: "9",
    kind: :ask,
    room: "Den",
    device: nil,
    text: "Off",
    turns_off?: true,
    on?: true,
    answer: nil
  }

  test "success: an empty chat has the field alone, and nothing to begin again" do
    page = chat([])
    assert text(page, "#lines") == ""
    assert [_field] = find(page, "#words")
    assert find(page, "#again") == []
  end

  test "success: it shows what the person said and what Claude answers, in that order" do
    page =
      chat([%{id: "1", kind: :person, text: "Louder"}, %{id: "2", kind: :claude, text: "Yes."}])

    assert text(page, ".line-person") == "Louder"
    assert text(page, ".line-claude") == "Yes."
    assert ids(page, "#lines > p") == ["line-1", "line-2"]
    assert [_again] = find(page, "#again")
  end

  test "invariant: what a person or Claude writes is text, and never a part of the page" do
    page = chat([%{id: "1", kind: :claude, text: "<img src=x onerror=alert(1)>"}])
    assert find(page, "img") == []
    assert text(page, ".line-claude") == "<img src=x onerror=alert(1)>"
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
    record = %{@off | device: "Box", text: "Record", turns_off?: false}
    page = chat([record])
    assert text(page, "#ask-what") == "Den, Box: Record?"
    assert {text(page, "#ask-no"), text(page, "#ask-yes")} == {"NoA", "Yes"}

    for {answer, words} <- [
          {:yes, "Den, Box Record"},
          {:no, "Den, Box Nothing was sent"},
          {:dropped, "Den, Box Nothing was sent"}
        ] do
      assert text(chat([%{record | answer: answer}]), ".line-did") == words
    end
  end

  test "success: a question says what goes off: a room, or one device" do
    assert text(chat([@off]), "#ask-what") == "Turn off Den?"

    assert text(chat([%{@off | device: "Box"}]), "#ask-what") ==
             "Turn off Box in Den?"
  end

  test "success: a question that is over is a line, and says what came of it" do
    for {answer, says} <- [yes: "Off", no: "Left on", dropped: "Nothing was sent"] do
      page = chat([%{@off | answer: answer}])
      assert find(page, "#ask") == []
      assert text(page, ".line-did") == "Den #{says}"
    end
  end

  test "success: what is off already is not left on" do
    assert text(chat([@off]), "#ask-no") =~ "No, leave it on"
    refute text(chat([%{@off | on?: false}]), "#ask-no") =~ "leave it on"
    assert text(chat([%{@off | on?: false, answer: :no}]), ".line-did") == "Den Not turned off"
  end

  test "success: while Claude thinks there are lamps, and nothing can be sent" do
    page = chat([%{id: "1", kind: :person, text: "Louder"}], state: :thinking)
    assert [_lamps] = find(page, "#lines > .lamps")
    assert [_send] = find(page, "#send[disabled]")
    assert find(chat([]), "#send[disabled]") == []
  end

  test "failure: each trouble has words of its own" do
    reasons = [:no_key, :no_money, :limit, :no_internet, :too_much, :other]

    words =
      for reason <- reasons,
          do: text(chat([%{id: "1", kind: :trouble, reason: reason}]), ".line-trouble")

    assert Enum.uniq(words) == words
  end

  defp chat(lines, opts \\ []) do
    chat = %{state: opts[:state] || :ready, lines: lines}

    (&OracWeb.Chat.chat/1)
    |> render_component(chat: chat, room: @room, rooms: [], yes?: opts[:yes?] || false)
    |> LazyHTML.from_fragment()
  end

  defp did(result), do: chat([did_line(result)])

  defp did_line(result),
    do: %{id: "1", kind: :did, room: "Den", device: nil, text: "Watch TV", result: result}

  # How many lamps, ticks and red crosses the line has.
  defp mark(page) do
    count = fn selector -> page |> find(".line-did " <> selector) |> length() end
    {count.(".lamps"), count.(".bg-yellow"), count.(".bg-red")}
  end

  defp find(page, selector), do: page |> LazyHTML.query(selector) |> Enum.to_list()
  defp ids(page, selector), do: page |> LazyHTML.query(selector) |> LazyHTML.attribute("id")

  defp text(page, selector),
    do: page |> LazyHTML.query(selector) |> LazyHTML.text() |> String.split() |> Enum.join(" ")
end
