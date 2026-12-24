defmodule Orac.House.TypedTextTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Line, TypedText}

  test "success: it goes out as the person typed it, also with spaces at its ends" do
    for text <- ["the news", " two  words ", "a@b.example", ~s(p?&%+\\"ss), "naïve café 日本 🎬"] do
      {:ok, typed} = TypedText.new(text)
      assert Jason.decode!(Jason.encode!(%{text: typed})) == %{"text" => text}
    end
  end

  test "success: a line break becomes one space, and at the ends it becomes nothing" do
    for {pasted, text} <- [
          {"the\nnews", "the news"},
          {"the\r\n\r\nnews\n", "the news"},
          {"\tthe\u2028news\u0000", "the news"},
          {"the \n news", "the   news"}
        ],
        do: assert({:ok, %{text: ^text}} = TypedText.new(pasted))
  end

  test "failure: one with nothing in it is refused, and so is one that is too long" do
    longest = String.duplicate("é", TypedText.longest())
    assert {:ok, %{text: ^longest}} = TypedText.new(longest)
    assert TypedText.new(longest <> "e") == {:error, :too_long}

    for nothing <- ["", "  ", "\n", " \r\n "],
        do: assert(TypedText.new(nothing) == {:error, :empty})
  end

  test "invariant: nobody sees it where the app shows what it has in its hands" do
    {:ok, typed} = TypedText.new("secret")
    behind = TypedText.behind(typed, "Lit_")
    assert Jason.encode!(behind) == ~s("Lit_secret")

    for shown <- [
          inspect(typed),
          inspect([%{data: %{command: behind}}], pretty: true),
          "#{inspect({typed, 1})}"
        ],
        do: refute(shown =~ "secret")
  end

  test "success: the keys that take the last text away go out in front of it" do
    {:ok, typed} = TypedText.new("films")
    typed = typed |> TypedText.behind("Lit_") |> TypedText.in_place(["backspace", "backspace"])
    assert Jason.encode!([typed]) == ~s([["backspace","backspace","Lit_films"]])
  end

  test "invariant: a short text and a long one look the same there, so nobody sees how long one is" do
    id = make_ref()

    [short, long] =
      for text <- ["a", "a long one"] do
        {:ok, typed} = TypedText.new(text)
        command = TypedText.behind(typed, "Lit_")
        action = %{service: "remote.send_command", entity: "remote.a", data: %{command: command}}
        {_steps, line} = Line.add(%Line{}, %{id: id, action: action, asker: :me, late?: false})
        inspect({line, TypedText.in_place(command, String.graphemes(text))})
      end

    assert short == long
    assert short =~ "#Orac.House.TypedText<in place of the last one>"
  end
end
