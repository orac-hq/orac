defmodule Orac.Files.PanelTest do
  use ExUnit.Case, async: true

  alias Orac.Files.Panel

  @words [
    {"Off", {:tile, "home/loft/off", nil}},
    {"The Loft", {:room, "home/loft"}} | Panel.words()
  ]

  defp parts(text), do: text |> Panel.read() |> Panel.parts(@words, "this thing")

  test "success: a line is a row, and a comma puts two things beside each other" do
    assert parts("Brightness, Colours\n\nOn,volume UP ,Remote") ==
             {[
                [{:block, :brightness}, {:block, :colours}],
                [{:key, :power_on, nil}, {:key, :volume_up, nil}, {:block, :remote}]
              ], []}
  end

  test "success: a word of the thing itself counts first" do
    assert parts("Off, The Loft") == {[[{:tile, "home/loft/off", nil}, {:room, "home/loft"}]], []}
  end

  test "success: three dots are the rest, also when a Mac makes one sign of them" do
    assert parts("On, ...\n…") == {[[{:key, :power_on, nil}, :rest], [:rest]], []}
  end

  test "success: a thing can have a word of a person's own, also with a comma in it" do
    assert parts("[PlayStation](HDMI 2), [Up, up](Up), [Good Night](Off)") ==
             {[
                [
                  {:key, :input_hdmi_2, "PlayStation"},
                  {:key, :up, "Up, up"},
                  {:tile, "home/loft/off", "Good Night"}
                ]
              ], []}
  end

  test "success: a line that starts with # is a note" do
    assert parts("# On, Off\n  # Up\n\uFEFFDown # 2") ==
             {[[{:unknown, "Down # 2"}]], [{3, "this thing has no Down # 2"}]}
  end

  for {text, says} <- [
        {"[Mine](Volume)", "Volume keeps its own words, so write only: Volume"},
        {"[Mine](The Loft)", "The Loft keeps its own words, so write only: The Loft"},
        {"[Mine]", "write a word of your own like this: [PlayStation](HDMI 2)"},
        {"[ ](On)", "write a word of your own like this: [PlayStation](HDMI 2)"},
        {"[Mine]( )", "write a word of your own like this: [PlayStation](HDMI 2)"},
        {"[Mine](Netflix)", "this thing has no Netflix"},
        {"Mode", "this thing has no Mode"},
        {"[Mine](Offf)", {"this thing has no Offf. Is it Off?", {:word, "Offf", "Off"}}}
      ] do
    test "failure: a word that does not fit says what to write: #{inspect(text)}" do
      assert {[[{:unknown, _word}]], [{1, said}]} = parts(unquote(text))
      assert said == unquote(Macro.escape(says))
    end
  end
end
