defmodule Mix.Tasks.Orac.Docs do
  @shortdoc "Brings docs/files.md in line with the code"

  @moduledoc """
  Brings `docs/files.md` in line with the code. That page has each line, each word and each type that the files of a house
  can have.

      mix orac.docs

  Each part of the page between `<!-- from the code: ... -->` and `<!-- end -->` comes from here. A person writes the rest.
  `mix precommit` runs this task, and a test fails when the page is old.
  """

  use Mix.Task

  alias Orac.Files.{Catalog, Fields, Panel, Source, Standard, Type}
  alias Orac.House.Key

  @requirements ["compile"]

  @page "docs/files.md"
  @part ~r/(<!-- from the code: (.+?) -->\n\n).*?(\n\n<!-- end -->)/s

  @lines %{
    "lines of a device" => :device,
    "lines of an activity" => :activity,
    "lines of a room" => :room,
    "lines of a house" => :location,
    "lines of a type" => :type
  }

  # What a person writes after the colon.
  @values %{
    text: "a word or a name",
    entities: "an entity ID, or several with commas",
    remote: "the entity ID of a hub",
    pairs: "lines below it, eg `HDMI 1: TV Box`",
    words: "one word, or several with commas",
    steps: "a list below it, eg `- tv: On`",
    time: "a number with `minutes` or `hours`",
    moment: "a number with `seconds`",
    count: "a number from 0 to 9",
    yes_or_no: "`yes` or `no`"
  }

  @impl true
  def run(_no_arguments), do: File.write!(@page, @page |> File.read!() |> fresh())

  @doc "The page with each part as the code has it now."
  @spec fresh(String.t()) :: String.t()
  def fresh(page) do
    Regex.replace(@part, page, fn _all, start, name, stop -> start <> part(name) <> stop end)
  end

  @doc "What the file of a type says that it is: its first sentence."
  @spec about(id :: String.t(), text :: String.t()) :: String.t()
  def about(id, text) do
    case Regex.run(~r/\A# ((?:.|\n# )+?\.)\s/, text) do
      [_all, sentence] ->
        String.replace(sentence, "\n# ", " ")

      nil ->
        Mix.raise(
          "priv/types/#{id}.device: say in the first line what it is, with a full stop, eg: # A TV from Acme."
        )
    end
  end

  defp part("types") do
    {sources, [], []} = Source.all(Standard.files())
    {catalog, []} = Catalog.read([], sources)

    # Each type comes after the one that it builds on.
    types = Enum.sort_by(catalog.types, fn {_id, type} -> Enum.reverse(type.is) end)

    rows =
      for {id, type} <- types do
        on = with [_id, on | _more] <- type.is, do: "`#{on}`", else: (_none -> "")
        about = about(id, Standard.files()["meta/types/#{id}.device"])
        [link(id), about, on, Enum.join(can(type), ", "), marked(type.fits)]
      end

    table(["Type", "What it is", "Builds on", "Can do", "Integration"], rows)
  end

  defp part("words after can") do
    rows =
      for word <- Type.abilities() do
        {:ok, type} = Type.able(Type.new(word), [{word, 1}])
        blocks = for block <- type.blocks, do: Panel.blocks()[block]
        [marked([word]), Enum.map_join(Type.keys_of([word]), ", ", &Key.label/1), marked(blocks)]
      end

    table(["Word", "Its buttons", "Its block"], rows)
  end

  defp part("blocks of a panel"),
    do: marked(for {block, word} <- Panel.blocks(), Panel.in_use?(block), do: word)

  defp part(lines) do
    rows =
      for {_name, word, how, says} <- Fields.lines(Map.fetch!(@lines, lines)),
          do: [marked([word]), Map.fetch!(@values, how), says]

    table(["Line", "What you write", "What it says"], rows)
  end

  defp link(id), do: "[`#{id}`](../priv/types/#{id}.device)"

  # A line `without` can take each key of a word away. Then the type cannot do that.
  defp can(type) do
    there = for %{key: key} <- type.keys, do: key

    for word <- type.can,
        keys = Type.keys_of([word]),
        keys -- type.left_out == keys or Enum.any?(keys, &(&1 in there)),
        do: word
  end

  defp marked(words), do: Enum.map_join(words, ", ", &"`#{&1}`")

  # Each column is as wide as its widest text, as the formatter for Markdown makes it.
  defp table(head, rows) do
    widths =
      Enum.zip_with([head | rows], fn column ->
        column |> Enum.map(&String.length/1) |> Enum.max()
      end)

    under = for width <- widths, do: String.duplicate("-", width)

    Enum.map_join([head, under | rows], "\n", fn row ->
      cells = Enum.zip_with(row, widths, &String.pad_trailing/2)
      "| #{Enum.join(cells, " | ")} |"
    end)
  end
end
