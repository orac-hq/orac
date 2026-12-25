defmodule OracWeb.AnswerTest do
  use ExUnit.Case, async: true

  import OracWeb.Answer, only: [blocks: 1]

  describe "the blocks of an answer" do
    test "success: a gap begins a new paragraph, and a line keeps its end" do
      assert blocks("Dear neighbours,\n\nWe have a party.\n\n\nWarm wishes,\nYour neighbours") ==
               [
                 paragraph: ["Dear neighbours,"],
                 paragraph: ["We have a party."],
                 paragraph: ["Warm wishes,\nYour neighbours"]
               ]
    end

    test "success: a list has its points, and the line above it is a paragraph" do
      assert blocks("Clothes\n- Coat\n- Hat\n\nShoes\n- Boots") == [
               paragraph: ["Clothes"],
               marks: [{"-", ["Coat"]}, {"-", ["Hat"]}],
               paragraph: ["Shoes"],
               marks: [{"-", ["Boots"]}]
             ]
    end

    test "success: a list goes on after a gap, and a point in a line further in" do
      assert blocks("1. Heat the oven.\n\n2. Put it in\n   for 5 minutes.") == [
               numbers: [{"1.", ["Heat the oven."]}, {"2.", ["Put it in for 5 minutes."]}]
             ]
    end

    test "success: points with numbers are a list of their own" do
      assert blocks("- Coat\n\n1. Pack.\n2. Go.\n- Hat") == [
               marks: [{"-", ["Coat"]}],
               numbers: [{"1.", ["Pack."]}, {"2.", ["Go."]}],
               marks: [{"-", ["Hat"]}]
             ]
    end

    test "invariant: a number is no mark by itself" do
      for text <- ["-5 °C tonight", "2026. A good year", "3.5 metres"],
          do: assert(blocks(text) == [paragraph: [text]])
    end

    test "success: a text that has only begun has its parts too" do
      assert blocks("") == []
      assert blocks("- Coat\n-") == [marks: [{"-", ["Coat"]}, {"-", []}]]
      assert blocks("Take **two") == [paragraph: ["Take **two"]]

      for begun <- ["**What you", "**What you ", "**What you*", "**What you**"] do
        assert blocks("Two eggs.\n\n" <> begun) == [
                 paragraph: ["Two eggs."],
                 paragraph: [bold: ["What you"]]
               ]

        assert blocks("1. " <> begun) == [numbers: [{"1.", [bold: ["What you"]]}]]
      end

      assert blocks("**Shoes**\nBoots") == [paragraph: [{:bold, ["Shoes"]}, "\nBoots"]]
    end
  end

  describe "the words of an answer" do
    test "success: words in bold, also with a link in them" do
      assert words("Take **two**, or **[more](https://a.example)**.") ==
               [
                 "Take ",
                 {:bold, ["two"]},
                 ", or ",
                 {:bold, [link("more", "https://a.example")]},
                 "."
               ]
    end

    test "success: an address is a link, without the full stop of the sentence" do
      assert words("See https://a.example/b?c=d. Or (https://a.example/e_(f)).") == [
               "See ",
               link("https://a.example/b?c=d"),
               ". Or (",
               link("https://a.example/e_(f)"),
               ")."
             ]
    end

    test "invariant: a link with the name of another site has its own address as its name" do
      assert words("[www.bank.example](https://a.example/b)") == [link("https://a.example/b")]

      assert words("[Tide times, p. 2](https://a.example)") == [
               link("Tide times, p. 2", "https://a.example")
             ]
    end

    test "invariant: a script, a picture and a link that is not https are plain text" do
      for text <- [
            "<script>alert(1)</script>",
            "![a cat](https://a.example/cat.png)",
            "[a page](http://a.example)",
            "[a page](javascript:alert(1))",
            "[a page](data:text/html,x)",
            "http://a.example",
            "2 ** 3 ** 4"
          ],
          do: assert(Enum.join(words(text)) == text)
    end
  end

  defp words(text) do
    [paragraph: words] = blocks(text)
    words
  end

  defp link(name, address \\ nil), do: {:link, name, address || name}
end
