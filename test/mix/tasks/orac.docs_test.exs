defmodule Mix.Tasks.Orac.DocsTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Orac.Docs
  alias Orac.Files.{Fields, Panel, Standard, Type}

  @page File.read!("docs/files.md")

  test "invariant: the page for people is as the code has it now" do
    assert Docs.fresh(@page) == @page
  end

  # Somebody can take a part out of the page, and then nothing brings it in line.
  test "invariant: it has each line, each type, each word after can and each block" do
    for kind <- [:device, :activity, :room, :location, :type],
        {_name, word, _how, says} <- Fields.lines(kind) do
      assert @page =~ ~r/^\| `#{word}` +\| .+ \| #{Regex.escape(says)} +\|$/m
    end

    for "meta/types/" <> file <- Map.keys(Standard.files()), Path.extname(file) == ".device" do
      assert @page =~ "| [`#{Path.rootname(file)}`](../priv/types/#{file})"
    end

    for word <- Type.abilities(), do: assert(@page =~ ~r/^\| `#{word}` +\|/m)
    assert @page =~ Enum.map_join(Panel.blocks(), ", ", fn {_block, word} -> "`#{word}`" end)
  end

  test "success: a line of the code that has changed comes into the page, and the rest stays" do
    [start, "\n\n| Line" <> _table] = String.split(@page, ~r/(?=\n\n\| Line)/, parts: 2)
    old = String.replace(@page, "| `area` ", "| `aera` ")
    assert old != @page
    assert Docs.fresh(old) == @page
    assert String.starts_with?(Docs.fresh(old), start)
  end
end
