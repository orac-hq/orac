defmodule Orac.Files.FixTest do
  use ExUnit.Case, async: true

  alias Orac.Files.{Fix, Source}

  test "success: a message about a word asks for the one that the person probably meant" do
    assert Fix.near("there is no type swich", "swich", ["switch", "light"]) ==
             {"there is no type swich. Is it switch?", {:word, "swich", "switch"}}

    assert Fix.near("there is no type heating", "heating", ["switch", "light"]) ==
             "there is no type heating"
  end

  # The right line in the place of the last one of this text.
  defp right_line(path, text, word, right) do
    {[source], [], []} = Source.all(%{path => text})
    Fix.line(source, length(String.split(text, "\n")), {:word, word, right})
  end

  for {text, word, right, line} <- [
        {"area: Den 1", "Den 1", "Den: 1", ~s(area: "Den: 1")},
        {~s(area: "Den 1"), "Den 1", "Den: 1", ~s(area: "Den: 1")},
        {"area: Dads Den", "Dads Den", "Dad's Den", "area: Dad's Den"},
        {"area: The Den", "The Den", ~s("The Den"), ~s(area: '"The Den"')},
        {"area: an area", "an area", "the area", "area: the area"},
        {"# a note\r\n\u00A0 are: Den", "are", "area", "  area: Den"}
      ] do
    test "success: another word comes in the place of one, in marks if it needs them: #{inspect(text)}" do
      right = right_line("home/a/a.room", unquote(text), unquote(word), unquote(right))
      assert right == unquote(line)
    end
  end

  test "success: in a panel, a word of a person's own stays" do
    path = "home/a/a.orac"
    assert right_line(path, "On, [Go](Offf), Off", "Offf", "Off") == "On, [Go](Off), Off"
    assert right_line(path, "On,Offf", "Offf", "Lamp 1") == "On,Lamp 1"
  end

  test "failure: with the wrong word there twice, nobody knows which one it is" do
    assert right_line("home/a/a.room", "area: area", "area", "name") == nil
    assert right_line("home/a/a.orac", "Offf, On, Offf", "Offf", "Off") == nil
  end

  test "failure: a word with a comma cannot stand beside others" do
    assert right_line("home/a/a.orac", "On, Lampp", "Lampp", "Lamp, big") == nil
  end

  test "failure: a message about the whole file has no line" do
    {[source], [], []} = Source.all(%{"home/a/lampp.orac" => "On"})
    assert Fix.line(source, nil, {:word, "lampp", "lamp"}) == nil
  end
end
