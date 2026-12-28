defmodule OracWeb.FitTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]
  import Phoenix.Component, only: [sigil_H: 2]
  import OracWeb.Parts, only: [tile_name: 1]

  alias OracWeb.Fit

  describe "a name that fits" do
    test "success: two short lines keep their letters, with the mark beside the first one" do
      assert Fit.name("Watch Apple TV", :name) == nil
    end

    test "success: a tile with an arrow has more room than one with only a name" do
      assert Fit.name("Samsung TV", :arrow) == nil
      assert %{two: 4.44} = Fit.name("Samsung TV", :name)
    end

    test "success: an answer on a card has less room than a tile with an arrow" do
      assert Fit.name("Something else", :answer) == nil
      assert Fit.name("It opens a door or a gate", :arrow) == nil
      assert %{two: 6.85} = Fit.name("It opens a door or a gate", :answer)
    end

    test "invariant: no name at all needs nothing" do
      assert Fit.name("", :name) == nil
    end
  end

  describe "a long name" do
    test "success: the longest line is the one of the best way to break it" do
      # "Watch" and "Samsung TV", and then "Watch", "Samsung", and "TV" with the mark beside "Watch".
      assert Fit.name("Watch Samsung TV", :name) ==
               %{two: 5.89, three: 4.44, mark: :first, breaks?: false}
    end

    test "success: after a long first word, the mark stands beside the last line" do
      assert %{two: 4.86, three: 4.86, mark: :last} = Fit.name("Christmas Tree", :name)
    end

    test "success: the mark goes below a single long word, so it takes nothing from it" do
      assert %{two: word, mark: :last} = Fit.name("Soundbar", :name)
      assert %{two: ^word} = Fit.name("Soundbar", :switch)
    end

    test "success: a switch stands beside the name and is its mark" do
      assert %{two: 6.95, three: 3.79, mark: :first} = Fit.name("Under Cabinet Lights", :switch)
    end

    test "success: a room in the settings has more room, and there the word stays whole" do
      assert %{breaks?: true} = Fit.name("Grandmother's Bedroom", :switch)
      assert %{two: 7.22, breaks?: false} = Fit.name("Grandmother's Bedroom", :setting)
    end

    test "invariant: an accent makes a letter no wider" do
      assert %{two: 4.88} = Fit.name("Television", :name)
      assert %{two: 4.88} = Fit.name("Télévision", :name)
    end
  end

  describe "a long word" do
    # A line ends at a syllable, so these are more than a half and a third of the word.
    test "success: one that is too long for the smallest letters breaks, with room for a hyphen" do
      assert %{two: 9.39, three: 6.81, breaks?: true} =
               Fit.name("Weihnachtsbaumbeleuchtung", :switch)
    end

    test "invariant: after the first eighty signs, the rest makes no difference" do
      assert Fit.name(String.duplicate("a", 80), :name) ==
               Fit.name(String.duplicate("a", 5000), :name)
    end

    test "success: one that fits with small letters stays whole" do
      assert %{two: 6.54, three: 6.54, breaks?: false} = Fit.name("Deckenlampe", :switch)
    end

    test "success: Chinese and Japanese have no spaces, so a line ends after any sign" do
      assert Fit.name("映画の夜", :name) == nil

      assert %{two: 6.0, three: 4.44, breaks?: false} =
               Fit.name("Watch リビングテレビ", :name)
    end
  end

  describe "on a tile" do
    test "success: a long name gives the style sheet its two numbers" do
      assert name("Watch Samsung TV") =~
               ~s|class="tile-text long-name" style="--two: 5.89; --three: 4.44"|
    end

    test "success: a name that fits has none" do
      refute name("Watch Apple TV") =~ "long-name"
    end

    test "success: the tile knows when the mark stands at the end" do
      assert name("Christmas Tree") =~ ~s|class="tile-text long-name mark-last"|
    end

    test "success: the tile knows when a word breaks" do
      assert name("Weihnachtsbaumbeleuchtung") =~ ~s|class="tile-text long-name breaks"|
    end

    # On a wide page, the picture of the mark is as high as a line. Safari on iPadOS 26 draws each line at a whole pixel, so the
    # mark then reaches into the second line, and "Watch Apple TV" loses its last word.
    test "failure: the mark takes no room from the second line, also where a browser rounds the height of a line" do
      css = File.read!("assets/css/app.css")
      assert [_all, rule] = Regex.run(~r/\n  \.tile-mark \{([^}]*)\}/, css)
      assert rule =~ "max-height: calc(1lh - 1px);"
    end
  end

  defp name(name) do
    assigns = %{name: name}
    rendered_to_string(~H"<.tile_name name={@name} mark={:on} />")
  end
end
