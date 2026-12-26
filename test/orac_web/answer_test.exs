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

    test "success: an address can have a port, a path, a question and a place in the page" do
      for address <- [
            "https://a.example:8080",
            "https://a.example/",
            "https://a-b.c_d.example/e/f.html?g=h&i=%20#j"
          ] do
        assert words("[more](#{address})") == [link("more", address)]
        assert words(address <> "?") == [link(address), "?"]
      end
    end

    # Each of them goes to another site than the one that a person reads there, or to none.
    test "invariant: an address is plain text when a person cannot read its site as a browser does" do
      for address <- [
            "https://bank.example@a.example/b",
            "https://bank.example:80@a.example/b",
            "https://a.example\\@bank.example/b",
            "https://b\u0430nk.example/b",
            "https://www.b\u0430nk.example/b",
            "https://bank\u200B.example/b",
            "https://Bank.example/b",
            "https://%62ank.example/b",
            "https://.example",
            "https://"
          ] do
        assert words("[more](#{address})") == ["[more](#{address})"]
        assert words("See #{address}.") == ["See #{address}."]
      end
    end

    # A browser takes it for a slash, so nobody could say which site stands behind the name of such a link.
    test "invariant: an address ends before a backslash" do
      for {address, begins, rest} <- [
            {"https://a.example/b\\c", "https://a.example/b", "\\c"},
            {"https://a.example/\\", "https://a.example/", "\\"},
            {"https://a.example?b=\\c", "https://a.example?b=", "\\c"},
            {"https://a.example/(b\\c)", "https://a.example/", "(b\\c)"}
          ] do
        assert words(address) == [link(begins), rest]
        assert words("[more](#{address})") == ["[more](", link(begins), rest <> ")"]
      end
    end

    test "invariant: an address ends before a sign that nobody can see" do
      assert words("https://a.example/b\u202Egnp.c") == [
               link("https://a.example/b"),
               "\u202Egnp.c"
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
