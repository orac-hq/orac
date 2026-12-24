defmodule OracWeb.OpenFile do
  @moduledoc """
  The file that a person has open on the page Files: its text on the disk, and what is in the field of the page.

  - `path`, `saved` and `mark`: the file as `Orac.Editor.read/1` gives it. Without a mark, nobody can change it.
  - `put`: what Orac itself has put into the field last.
  - `text`: what is in the field now.
  """

  alias Orac.Editor
  alias Orac.Files.{Folder, Text}

  @enforce_keys [:path, :saved, :mark, :put, :text]
  defstruct [:path, :saved, :mark, :put, :text]

  @type t :: %__MODULE__{
          path: String.t(),
          saved: String.t(),
          mark: Folder.mark() | nil,
          put: String.t(),
          text: String.t()
        }

  @doc "A file as it is on the disk."
  @spec new(Editor.file()) :: t()
  def new(%{path: path, text: text, mark: mark}),
    do: %__MODULE__{path: path, saved: text, mark: mark, put: text, text: text}

  @doc "The same after a person has typed."
  @spec type(t(), text :: String.t()) :: t()
  def type(open, text), do: %{open | text: text}

  @doc "Puts another text into the field, eg with a line that Orac has written. Only a person saves it."
  @spec put(t(), text :: String.t()) :: t()
  def put(open, text), do: %{open | put: text, text: text}

  @doc "The same after a save. A person can have typed more by now."
  @spec saved(t(), Editor.file()) :: t()
  def saved(open, %{text: text, mark: mark}), do: %{open | saved: text, mark: mark, put: text}

  @doc """
  What is in the field of a page that comes back, eg after the link was lost. `mark` is the one that the field had then.

  Somebody can have changed the file meanwhile. If the person had typed nothing, the file is as it is on the disk now. Else it
  keeps the mark of the field. So nobody writes over the other text without a question.
  """
  @spec come_back(t(), text :: String.t(), mark :: String.t()) :: t()
  def come_back(%{mark: nil} = open, _text, _mark), do: open

  def come_back(%{saved: saved} = open, text, mark) do
    if same?(text, saved) or Folder.mark(like(text, saved)) == mark,
      do: open,
      else: %{type(open, text) | mark: mark}
  end

  @doc "Whether the field has something that is not on the disk."
  @spec unsaved?(t()) :: boolean()
  def unsaved?(%{mark: nil}), do: false
  def unsaved?(%{saved: saved, text: text}), do: not same?(text, saved)

  @doc "Whether two texts say the same. A browser gives other ends of the lines than the disk has."
  @spec same?(String.t(), String.t()) :: boolean()
  def same?(text, other), do: like(text, other) == other

  defp like(text, other), do: Text.with_ends_of(text, other)

  @doc """
  Where a line of the file on the disk is in the field now, or `nil`. A line that the person has changed is nowhere, because
  nobody has looked at it yet.
  """
  @spec now(t(), line :: pos_integer()) :: pos_integer() | nil
  def now(%{saved: saved, text: text}, line), do: moved(line, saved, text)

  @doc "The lines in the field that Orac has written, and that the person has left as they are."
  @spec written(t()) :: [pos_integer()]
  def written(%{saved: saved, put: put, text: text}) do
    {start, ending, _before, count} = same_lines(saved, put)
    for line <- (start + 1)..(count - ending)//1, now = moved(line, put, text), do: now
  end

  defp moved(line, from, to) do
    {start, ending, before, count} = same_lines(from, to)

    cond do
      line <= start -> line
      line > before - ending -> line + count - before
      true -> nil
    end
  end

  # How many lines are the same at the start of both texts and at their end, and how many each one has.
  defp same_lines(from, to) do
    [from, to] = for text <- [from, to], do: for({line, _number} <- Text.lines(text), do: line)
    [before, count] = [length(from), length(to)]
    start = alike(from, to)
    ending = alike(Enum.reverse(from), Enum.reverse(to))
    {start, min(ending, min(before, count) - start), before, count}
  end

  defp alike(from, to),
    do: from |> Enum.zip(to) |> Enum.take_while(fn {one, other} -> one == other end) |> length()
end
