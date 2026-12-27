defmodule OracWeb.TestPage do
  @moduledoc """
  What a person reads on a page, and what a browser finds in it.

  `page` is an open page, its HTML, or a part of a page that a test has already.
  """

  alias Phoenix.LiveViewTest
  alias Phoenix.LiveViewTest.View

  @doc "Each part of the page that this selector finds."
  def parts(page, selector), do: page |> tree() |> LazyHTML.query(selector)

  @doc "The text of each part that this selector finds."
  def texts(page, selector), do: for(part <- parts(page, selector), do: text(part))

  @doc "The text of all these parts together."
  def text(page, selector), do: page |> parts(selector) |> text()

  @doc """
  The text of a page or a part, with one space for all spaces and line ends that stand together. So a browser shows it, except in the lines
  of the chat, where a person sees each line end.
  """
  def text(page), do: page |> tree() |> LazyHTML.text() |> String.split() |> Enum.join(" ")

  @doc "What this attribute says, for each of these parts that has it."
  def attributes(page, selector, name), do: page |> parts(selector) |> LazyHTML.attribute(name)

  defp tree(%LazyHTML{} = tree), do: tree
  defp tree(%View{} = page), do: page |> LiveViewTest.render() |> tree()
  # Only so does it keep what stands outside the body.
  defp tree("<!DOCTYPE" <> _rest = html), do: LazyHTML.from_document(html)
  defp tree(html), do: LazyHTML.from_fragment(html)
end
