defmodule Orac.GuidesTest do
  use ExUnit.Case, async: true

  # What a person reads on GitHub and in Home Assistant.
  @pages ~w(README.md CONTRIBUTING.md SECURITY.md PRIVACY.md CHANGELOG.md native/apple/Orac/README.md) ++
           Path.wildcard("docs/*.md") ++
           Path.wildcard("design/**/*.md") ++
           Path.wildcard("packaging/app/*.md") ++ Path.wildcard(".github/ISSUE_TEMPLATE/*.yml")

  # The help in Home Assistant is not beside the other pages, so it has whole addresses.
  @on_github "https://github.com/orac-hq/orac/blob/main/"

  for page <- @pages do
    test "invariant: each link in #{page} to this repo goes to a file and a heading that are there" do
      assert broken(unquote(page)) == []
    end
  end

  test "failure: a link to a file or to a heading that is not there counts as broken" do
    refute there?("docs/files.md", "no-such-page.md")
    refute there?("docs/files.md", "../README.md#no-such-heading")
    refute there?("docs/files.md", "#no-such-heading")
  end

  defp broken(page) do
    # What stands in backticks is no link, eg the pattern of a line.
    words = page |> text() |> String.replace(~r/`[^`\n]*`/, "")

    for [_all, link] <- Regex.scan(~r/(?:\]\(|src(?:set)?=")([^)"\s]+)/, words),
        link = String.replace_prefix(link, @on_github, "/"),
        not String.contains?(link, "://"),
        not String.starts_with?(link, "mailto:"),
        not there?(page, link),
        do: link
  end

  defp there?(page, link) do
    [file | heading] = String.split(link, "#")
    file = file(page, file)
    File.exists?(file) and Enum.all?(heading, &(&1 in headings(file)))
  end

  defp file(page, ""), do: page
  defp file(_page, "/" <> file), do: file
  defp file(page, file), do: Path.join(Path.dirname(page), file)

  # GitHub makes the address of a heading out of its letters, its digits and its hyphens.
  defp headings(file) do
    for [_all, heading] <- Regex.scan(~r/^#+ (.+)$/m, text(file)) do
      heading
      |> String.downcase()
      |> String.replace(~r/[^\p{L}\p{N}_ -]/u, "")
      |> String.replace(" ", "-")
    end
  end

  # Without the examples: a line there that begins with # is no heading.
  defp text(file), do: file |> File.read!() |> String.replace(~r/^ *```.*?^ *```$/ms, "")
end
