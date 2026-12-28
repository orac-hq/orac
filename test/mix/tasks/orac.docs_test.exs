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
    blocks = for {block, word} <- Panel.blocks(), Panel.in_use?(block), do: "`#{word}`"
    assert @page =~ "\n#{Enum.join(blocks, ", ")}\n"
  end

  # Who writes it waits for something that does not come.
  test "success: it says nothing of a word that does nothing yet" do
    refute @page =~ ~r/\bmodes\b/i
  end

  test "success: the first sentence of a type says what it is, also over two lines" do
    text = "# A box from Acme, with\n# channels. It has no Home.\ntype: tv-box\n"
    assert Docs.about("acme-box", text) == "A box from Acme, with channels."
  end

  # Somebody who adds a type sees this before all else.
  test "failure: with no such sentence, a message names the file" do
    for text <- ["# acme\ntype: tv\n# Its keys.\n", "type: tv\n"] do
      assert_raise Mix.Error, ~r"^priv/types/acme-tv\.device: say in the first line", fn ->
        Docs.about("acme-tv", text)
      end
    end
  end

  test "success: a type cannot do what its line `without` takes away" do
    row = fn type -> @page |> String.split("\n") |> Enum.find(&(&1 =~ "| [`#{type}`]")) end
    assert row.("roku") =~ ~r/\| `player` +\| keys, play +\| `roku`/
    assert row.("xbox") =~ ~r/\| `player` +\| power, keys, play +\| `xbox`/
    assert row.("apple-tv") =~ ~r/\| `player` +\| power, keys, play, volume +\| `apple_tv`/
  end

  test "success: a line of the code that has changed comes into the page, and the rest stays" do
    [start, "\n\n| Line" <> _table] = String.split(@page, ~r/(?=\n\n\| Line)/, parts: 2)
    old = String.replace(@page, "| `area` ", "| `aera` ")
    assert old != @page
    assert Docs.fresh(old) == @page
    assert String.starts_with?(Docs.fresh(old), start)
  end
end
