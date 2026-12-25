defmodule Orac.Files.TextTest do
  use ExUnit.Case, async: true

  alias Orac.Files.Text

  # The lines as words and values. A line of a list has no word.
  defp lines(text) do
    {lines, []} = Text.read(text)
    plain(lines)
  end

  defp plain(lines) when is_list(lines),
    do: for(line <- lines, do: {line.word, plain(line.value)})

  defp plain(value), do: value

  # Each wrong line: its number, what to write, and the whole right line if Orac knows it.
  defp wrong(text) do
    {_lines, wrong} = Text.read(text)
    for one <- wrong, do: wrong(one.number, one.said)
  end

  defp wrong(number, {text, {:line, right}}), do: {number, text, right}
  defp wrong(number, text), do: {number, text, nil}

  describe "a line" do
    for {text, lines} <- [
          {"type: light", [{"type", "light"}]},
          {"type:   light  ", [{"type", "light"}]},
          {"hub name: Living Room TV", [{"hub name", "Living Room TV"}]},
          {"power: on\nask: Off\nkeys: no\nLast: 2",
           [{"power", "on"}, {"ask", "Off"}, {"keys", "no"}, {"Last", "2"}]},
          {"name: Lamp # by the window", [{"name", "Lamp"}]},
          {"name: Lamp#2", [{"name", "Lamp#2"}]},
          {"# a note\n\n  # another one\nname: Lamp", [{"name", "Lamp"}]},
          {"---\nname: Lamp", [{"name", "Lamp"}]},
          {"name: 10:30", [{"name", "10:30"}]},
          {"name: Rock & Roll!", [{"name", "Rock & Roll!"}]},
          {"name: \"Lamp: Big # 1\" # a note", [{"name", "Lamp: Big # 1"}]},
          {"name: 'The Cook''s Lamp'", [{"name", "The Cook's Lamp"}]},
          {"name: \"a \\\"b\\\" \\\\\"", [{"name", "a \"b\" \\"}]},
          {"\"HDMI 1\": TV", [{"HDMI 1", "TV"}]},
          {"name : Lamp", [{"name", "Lamp"}]},
          {"name: Küche 🛋", [{"name", "Küche 🛋"}]},
          {"name:", [{"name", []}]},
          {"name: # nothing yet", [{"name", []}]},
          {"without: []", [{"without", []}]},
          {"type: light\r\nname: Lamp\r\n", [{"type", "light"}, {"name", "Lamp"}]},
          {"type: light\t\n\t\n\t# a note", [{"type", "light"}]},
          {"", []}
        ] do
      test "success: every value is text: #{inspect(text)}" do
        assert lines(unquote(text)) == unquote(Macro.escape(lines))
      end
    end

    test "success: a word can have words under it, or a list" do
      text = """
      rename:
        HDMI 1: TV Box
        HDMI 2: Steam
      start:
        - tv: On
        - Lamp
      stop:
      - tv: Off
      """

      assert lines(text) == [
               {"rename", [{"HDMI 1", "TV Box"}, {"HDMI 2", "Steam"}]},
               {"start", [{"tv", "On"}, {nil, "Lamp"}]},
               {"stop", [{"tv", "Off"}]}
             ]
    end

    test "success: each line has its number, also after a note" do
      {[type, rename], []} = Text.read("type: tv\n# a note\nrename:\n\n  Red: Stop")

      assert {type.number, rename.number} == {1, 3}
      assert [%{number: 5, word: "Red", value: "Stop", item?: false}] = rename.value
    end

    test "success: what a person cannot see makes no difference" do
      assert lines("\uFEFFtype:\u00A0light\u200B") == [{"type", "light"}]
      assert lines("name: Ku\u0308che") == [{"name", "Küche"}]
    end
  end

  describe "a mistake" do
    for {text, line, says, right} <- [
          {"type:light", 1, "put a space after the colon, like this: type: light", "type: light"},
          {"type:light # big", 1, "put a space after the colon, like this: type: light # big",
           "type: light # big"},
          {~s("HDMI 1":TV), 1, ~s(put a space after the colon, like this: "HDMI 1": TV),
           ~s("HDMI 1": TV)},
          {"type:\tlight", 1, "use spaces in place of the tab", "type: light"},
          {"keys:\n\tOK: select", 2, "use spaces in place of the tab", "  OK: select"},
          {"keys:\n\tOK:select", 2, "use spaces in place of the tab", "  OK: select"},
          {"name: Big\tLamp", 1, "use spaces in place of the tab", "name: Big Lamp"},
          {"name\tLamp", 1, "use spaces in place of the tab", nil},
          {"type light", 1, "a colon is missing. A line is a word, a colon, a space and a value",
           nil},
          {"type #1: light", 1,
           "a colon is missing. A line is a word, a colon, a space and a value", nil},
          {": light", 1, "write a word in front of the colon", nil},
          {":light", 1, "write a word in front of the colon", nil},
          {"name: Lamp: Big", 1,
           ~s(put the value in quotation marks, like this: name: "Lamp: Big"),
           ~s(name: "Lamp: Big")},
          {"name: *lamp", 1, ~s(put the value in quotation marks, like this: name: "*lamp"),
           ~s(name: "*lamp")},
          {"name: &lamp # big", 1, ~s(put the value in quotation marks, like this: name: "&lamp"),
           ~s(name: "&lamp" # big)},
          {"name: !!str lamp", 1,
           ~s(put the value in quotation marks, like this: name: "!!str lamp"),
           ~s(name: "!!str lamp")},
          {"name: @lamp", 1, ~s(put the value in quotation marks, like this: name: "@lamp"),
           ~s(name: "@lamp")},
          {"name: {a: b}", 1, ~s(put the value in quotation marks, like this: name: "{a: b}"),
           ~s(name: "{a: b}")},
          {~S(name: Dad's "Den": \o/), 1,
           ~S(put the value in quotation marks, like this: name: 'Dad''s "Den": \o/'),
           ~S(name: 'Dad''s "Den": \o/')},
          {~s(name: "Lamp), 1, ~s(close the quotation marks, like this: name: "Lamp"),
           ~s(name: "Lamp")},
          {"name: 'Lamp", 1, ~s(close the quotation marks, like this: name: "Lamp"),
           ~s(name: "Lamp")},
          {~s(name: "Lamp" Big), 1, ~s(close the quotation marks, like this: name: 'Lamp" Big'),
           ~s(name: 'Lamp" Big')},
          {~s("HDMI 1: TV), 1, ~s(close the quotation marks, like this: "HDMI 1"),
           ~s("HDMI 1": TV)},
          {~s(name: "), 1, "write something between the quotation marks", nil},
          {"name: ' '", 1, "write something between the quotation marks", nil},
          {"without: [Off, On]", 1, "leave the brackets out, like this: without: Off, On",
           "without: Off, On"},
          {"without: [ Off ] # both", 1, "leave the brackets out, like this: without: Off",
           "without: Off # both"},
          {"name: |\n  Lamp", 1, "a value stays on its line. Write it after the colon", nil},
          {"name: >", 1, "a value stays on its line. Write it after the colon", nil},
          {"name: Lamp\n---", 2, "take this line out", nil},
          {"name: Lamp\nname: Tree", 2, "name is in line 1 already. Take one of the two out",
           nil},
          {"name: Lamp\nName: Tree", 2, "Name is in line 1 already. Take one of the two out",
           nil},
          {"name: Lamp\n  Big", 2, "a value stays on its line. Write this after name: Lamp", nil},
          {"name: Lamp\n  type: light", 2, "start this line at the left edge", "type: light"},
          {"name: Lamp\n  type:light", 2, "put a space after the colon, like this: type: light",
           "  type: light"},
          {"name: Lamp\n- tv: On", 2, "write the word of this list on a line above it, eg start:",
           nil},
          {"- tv: On", 1, "write the word of this list on a line above it, eg start:", nil},
          {"  name: Lamp", 1, "start this line at the left edge", "name: Lamp"},
          {"start:\n  -", 2, "write a value after the dash", nil},
          {"start:\n  - # nothing yet", 2, "write a value after the dash", nil},
          {"start:\n  -tv: On", 2, "put a space after the dash, like this: - tv: On",
           "  - tv: On"},
          {"start:\n  -tv:On", 2, "put a space after the dash, like this: - tv:On", "  - tv: On"},
          {"start:\n  - tv:On", 2, "put a space after the colon, like this: tv: On",
           "  - tv: On"},
          {"start:\n  - tv: On\n    tv: Off", 3, "start this line right under line 2",
           "  - tv: Off"},
          {"start:\n  - tv: On\n  tv: Off", 3, "start this line with a dash, as line 2",
           "  - tv: Off"},
          {"keys:\n  OK: a\n  - Up: b", 3, "take the dash out, as in line 2", "  Up: b"},
          {"keys:\n  OK: a\n  - Up", 3, "take the dash out, as in line 2", nil},
          {"keys:\n  OK:", 2, "write a value after OK:", nil},
          {"keys:\n  OK: a\n  ok: b", 3, "ok is in line 2 already. Take one of the two out", nil}
        ] do
      test "failure: it says what to write, and the right line where that is clear: #{inspect(text)}" do
        assert wrong(unquote(text)) == [{unquote(line), unquote(says), unquote(right)}]
      end
    end

    # A person can push once more for the next mistake of the same line.
    for {text, right} <- [
          {"\tname:Lamp", "name: Lamp"},
          {"name: Lamp\n\t type:[light] # big", "type: light # big"},
          {"start:\n  - tv: On\n\t\t-tv:'Off", "  - tv: \"Off\""}
        ] do
      test "success: the right line in the place of the wrong one, twice, puts it right: #{inspect(text)}" do
        once = put_right(unquote(text))
        twice = put_right(once)

        assert wrong(twice) == []
        assert twice |> Text.lines() |> List.last() |> elem(0) == unquote(right)
      end
    end

    defp put_right(text) do
      [{line, _says, right}] = wrong(text)
      Text.with_line(text, line, right)
    end

    test "invariant: a wrong line costs only itself, and what is under it" do
      text = """
      type light
        a: b
      name: Lamp
      keys: |
        OK: select
      rename:
        Up:Louder
        Down: Quieter
      """

      assert {lines, wrong} = Text.read(text)
      assert plain(lines) == [{"name", "Lamp"}, {"rename", [{"Down", "Quieter"}]}]
      assert Enum.map(wrong, & &1.number) == [1, 4, 7]
      assert Enum.map(wrong, & &1.about) == ["type light", "keys: |", "rename"]
    end

    test "invariant: a word with only wrong lines under it is not empty" do
      assert {[], [%{number: 2}]} = Text.read("rename:\n  Up:Louder")
    end
  end

  describe "a line that Orac writes" do
    test "success: it has quotation marks only where it needs them" do
      assert Text.line("area", "Dad's Den") == "area: Dad's Den\n"
      assert Text.line("area", "Den # 1") == "area: \"Den # 1\"\n"
      assert Text.line("area", ~S(The "Den" \o/)) == ~S(area: The "Den" \o/) <> "\n"
      assert Text.line("area", ~S("Den" \o/)) == ~S(area: '"Den" \o/') <> "\n"
    end

    for value <- [
          "Den: 1",
          "Den # 1",
          "\"Den\"",
          "'Den",
          "- Den",
          "[Den]",
          "|",
          "\\o/ \"",
          "Off",
          "2"
        ] do
      test "invariant: Orac reads the same value again: #{inspect(value)}" do
        line = Text.line("area", unquote(value))
        assert lines(line) == [{"area", unquote(value)}]
      end
    end

    test "success: a line break in a name is a space" do
      assert Text.line("area", " Dad's\n  Den ") == "area: Dad's Den\n"
    end
  end

  describe "a text that Orac changes" do
    test "success: a new line is the last one, also when the one before it had no end" do
      assert Text.add_line("On, Off\n", "Lamp") == "On, Off\nLamp\n"
      assert Text.add_line("On, Off", "Lamp") == "On, Off\nLamp\n"
      assert Text.add_line("", "Lamp") == "Lamp\n"
    end

    test "success: a new line can be the first one, and the start of a file in YAML stays above it" do
      for {before, now} <- [
            {"", "type: light\n"},
            {"entity: light.a\n", "type: light\nentity: light.a\n"},
            {"\uFEFF# A note\r\nentity: light.a",
             "type: light\r\n\uFEFF# A note\r\nentity: light.a"},
            {"# A note\n--- \nentity: light.a\n",
             "# A note\n--- \ntype: light\nentity: light.a\n"},
            {"---", "---\ntype: light\n"}
          ] do
        assert Text.add_first(before, "type: light") == now
      end
    end

    test "success: one line goes, and each other one stays as it is" do
      text = "# a note\r\nshow: no\r\n\r\n  name: Lamp"
      assert Text.without_line(text, 2) == "# a note\r\n\r\n  name: Lamp"
      assert Text.without_line("name: Lamp\nshow: no", 2) == "name: Lamp\n"
      assert Text.without_line("show: no", 1) == ""
    end

    test "success: another line comes in the place of one, and each other one stays as it is" do
      text = "# a note\r\ntyp: light\r\n\r\n  name: Lamp"

      assert Text.with_line(text, 2, "type: light") ==
               "# a note\r\ntype: light\r\n\r\n  name: Lamp"

      assert Text.with_line(text, 4, ~S(name: 'a\1')) ==
               "# a note\r\ntyp: light\r\n\r\nname: 'a\\1'"

      assert Text.with_line("name:Lamp", 1, "name: Lamp") == "name: Lamp"
    end

    test "invariant: the lines end as they did before" do
      assert Text.add_line("On\r\nOff\r\n", "Lamp") == "On\r\nOff\r\nLamp\r\n"
      assert Text.with_ends_of("On\nOff\r\nLamp", "Up\r\nDown") == "On\r\nOff\r\nLamp"
      assert Text.with_ends_of("On\r\nOff\rLamp", "Up\nDown") == "On\nOff\nLamp"
    end
  end
end
